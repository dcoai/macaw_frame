defmodule Macaw.Frame.Layers.Line do
  @moduledoc """
  The `line` kind (spec/04 §4.1), copied from visualize's `Visualize.Chart.Mark.Shapes`
  line.

  | Channel | Role, family | Types | |
  |---|---|---|---|
  | `x` | position, `x` | time, number, category | req |
  | `y` | position, `y` | number | req |
  | `series` | series | category, text, number | |

  Options: `closed` (boolean; `true` by default on a full turn over a categorical angle).
  Parts: `stroke`, `curve`. Paint: `stroke` (`fill: none`). One path per series through
  `Macaw.Draw.Shape.Line` in the style's curve. A row whose `x` or `y` is unplaced, or
  where gap breaking breaks (`Macaw.Frame.Gaps`), breaks the path; a series none of whose
  rows is placed draws no element. With `closed` in a polar frame the first row is
  appended after the last at its angle plus the sweep; a closed curve closes itself. A
  linear cartesian line of more than `4 × w` points draws M4 of its device pixel columns;
  with a delivery's claim it is cut into a settled and a provisional part. Anchor: the
  series' last placed point. Extent: `:none`. Budget: `4 × w`. Summary: "line chart",
  "radar chart" in a polar frame.
  """

  use Macaw.Frame.Layer

  alias Macaw.Data.Operations.Option
  alias Macaw.Draw.Shape.Line
  alias Macaw.Frame.Gaps
  alias Macaw.Frame.Layer.{Budget, Channel, Device, Draw, Read, Summary}
  alias Macaw.Frame.Layers.Paths

  @impl true
  def name, do: :line

  @impl true
  def channels,
    do: [
      Channel.new("x", required: true, family: "x", types: [:time, :number, :category]),
      Channel.new("y", required: true, family: "y", types: [:number]),
      Channel.new("series", role: :series)
    ]

  @impl true
  def options, do: [{"closed", %Option{type: :boolean, default: nil, doc: "close the line"}}]

  @impl true
  def models, do: :any

  @impl true
  def parts, do: [:stroke, :curve]

  @impl true
  def paint, do: :stroke

  @impl true
  def budget(_layer, width), do: Budget.hint(:continuous, width)

  @impl true
  def extent(_element, _at), do: :none

  @impl true
  def summary(layer, table, model) do
    word = if model.name == :polar, do: "radar chart", else: "line chart"
    Summary.of(layer, table, model, word, "y", ["x", "y"])
  end

  @impl true
  def draw(%{} = layer, %Macaw.Data.Table{} = table, %Macaw.Frame.Coordinates.Model{} = model) do
    ctx = Draw.context(layer, table, model)
    read = Read.pixels(layer, table, model)
    gaps = Gaps.of(layer, table, ["y"])
    placed? = fn {_i, x, y} -> is_number(x) and is_number(y) end
    shape = Paths.line(layer)
    cut = Paths.cut_at(layer, table, model)
    at = if Paths.reduces?(layer, model), do: Device.at(layer, model)

    children =
      case packed(layer, read, gaps, cut, model) do
        {:ok, xs, ys} ->
          packed_children(shape, xs, ys, Gaps.breaks(gaps), at, read.count)

        :unpacked ->
          for {value, points, runs} <- Paths.series(layer, read, gaps, ["x", "y"], placed?),
              runs = Paths.closed(runs, points, layer, model, &advance/1),
              xy = Enum.map(runs, fn run -> Enum.map(run, &{elem(&1, 1), elem(&1, 2)}) end),
              child <- children(ctx, shape, xy, cut, at, value, hd(points), runs) do
            child
          end
      end

    Draw.group(ctx, children)
  end

  def draw(_layer, _table, _model), do: {:error, [{[], {:type, :layer}}]}

  defp advance({{i, x, y}, turn}), do: {i, x + turn, y}

  # A line of one series in a cartesian frame, in its rows' order, with no claim to cut at,
  # draws straight from its pixel binaries (spec/04 §1.12, macaw_frame#62): its runs found
  # in one pass, each reduced by M4 over the binaries when over the limit, so it builds
  # terms for the points it draws, not for the rows it reads.
  defp packed(layer, read, gaps, nil, %Macaw.Frame.Coordinates.Model{name: :cartesian}) do
    closed? = layer |> Map.get("options", %{}) |> Map.get("closed") == true

    with false <- closed? or Read.has?(read, "series") or gaps.order != nil,
         xs when is_binary(xs) <- Read.binary(read, "x"),
         ys when is_binary(ys) <- Read.binary(read, "y") do
      {:ok, xs, ys}
    else
      _other -> :unpacked
    end
  end

  defp packed(_layer, _read, _gaps, _cut, _model), do: :unpacked

  defp packed_children(_shape, _xs, _ys, _breaks, _at, 0), do: []

  defp packed_children(shape, xs, ys, breaks, at, _count) do
    case Device.runs(xs, ys, breaks) do
      [] ->
        []

      runs ->
        {_first, last} = List.last(runs)
        [anchor] = Device.points(xs, ys, last, last)

        reduced? = at != nil and Enum.any?(runs, fn {a, b} -> b - a + 1 > elem(at, 2) end)

        xy =
          for {a, b} <- runs,
              do:
                if(reduced?,
                  do: Device.m4_slots(xs, ys, a, b, at),
                  else: Device.points(xs, ys, a, b)
                )

        path = Macaw.Draw.IR.Element.path(Line.runs_path(shape, xy))
        [%{element: path, row: 0, series: nil, anchor: anchor}]
    end
  end

  defp children(ctx, shape, runs, cut, at, value, {first, _x, _y}, point_runs) do
    anchor = Paths.last(point_runs, fn {_i, x, y} -> {x, y} end)
    base = %{element: nil, row: first, series: value, anchor: anchor}

    case cut do
      nil ->
        runs = if at && Device.over?(runs, at), do: Device.m4(runs, at), else: runs
        [%{base | element: Macaw.Draw.IR.Element.path(Line.runs_path(shape, runs))}]

      cut_at ->
        {settled, tail} = Device.cut(Line.runs_path(shape, runs), cut_at)
        {settled, tail} = {reduced(settled, shape, at), reduced(tail, shape, at)}
        Paths.parts(base, {settled, tail}, Draw.provisional(ctx))
    end
  end

  # Each part of a cut straight line reduces on its own.
  defp reduced(path, _shape, nil), do: path

  defp reduced(%{commands: commands} = path, shape, at) do
    runs =
      commands
      |> Enum.chunk_while([], &chunk/2, &after_chunk/1)
      |> Enum.map(fn run -> for {_c, x, y} <- run, do: {x, y} end)

    if Enum.all?(commands, &match?({c, _, _} when c in [:M, :L], &1)) and Device.over?(runs, at),
      do: Line.runs_path(shape, Device.m4(runs, at)),
      else: path
  end

  defp chunk({:M, _, _} = move, []), do: {:cont, [move]}
  defp chunk({:M, _, _} = move, acc), do: {:cont, :lists.reverse(acc), [move]}
  defp chunk(command, acc), do: {:cont, [command | acc]}
  defp after_chunk([]), do: {:cont, []}
  defp after_chunk(acc), do: {:cont, :lists.reverse(acc), []}
end
