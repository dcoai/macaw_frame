defmodule Macaw.Frame.Layers.Line do
  @moduledoc """
  The `line` kind (spec/04 §4.1), copied from visualize's `Visualize.Chart.Mark.Shapes`
  line.

  | Channel | Role, family | Types | |
  |---|---|---|---|
  | `x` | position, `x` | time, number, category | req |
  | `y` | position, `y` | number, category | req |
  | `series` | series | category, text, number | |

  A category `y` is placed at its band's center, so a step line over an ordinal field's
  states draws its steps between them. Options: `closed` (boolean; `true` by default on a full turn over a categorical angle).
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
      Channel.new("y", required: true, family: "y", types: [:number, :category]),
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
          shape
          |> packed_children(xs, ys, Gaps.breaks(gaps), at, read.count, cut)
          |> provisional(ctx)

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

  # A line of one series in a cartesian frame, in its rows' order, draws straight from its
  # pixel binaries (spec/04 §1.12, macaw_frame#62): its runs found in one pass, each
  # reduced by M4 over the binaries when over the limit, so it builds terms for the points
  # it draws, not for the rows it reads. A claim cuts a straight line's runs where they
  # cross the boundary, each part reduced on its own; a curve with a claim is cut as a
  # path, by value.
  defp packed(layer, read, gaps, cut, %Macaw.Frame.Coordinates.Model{name: :cartesian}) do
    closed? = layer |> Map.get("options", %{}) |> Map.get("closed") == true
    curved? = cut != nil and Paths.line(layer).curve != :linear

    with false <- closed? or curved? or Read.has?(read, "series") or gaps.order != nil,
         xs when is_binary(xs) <- Read.binary(read, "x"),
         ys when is_binary(ys) <- Read.binary(read, "y") do
      {:ok, xs, ys}
    else
      _other -> :unpacked
    end
  end

  defp packed(_layer, _read, _gaps, _cut, _model), do: :unpacked

  defp packed_children(_shape, _xs, _ys, _breaks, _at, 0, _cut), do: []

  defp packed_children(_shape, xs, ys, breaks, at, _count, {_boundary, _sign} = cut) do
    case Device.runs(xs, ys, breaks) do
      [] ->
        []

      runs ->
        {_first, last} = List.last(runs)
        [anchor] = Device.points(xs, ys, last, last)
        {settled, tail} = runs |> Enum.map(&cut_run(xs, ys, &1, cut, at)) |> Enum.unzip()
        path = &Macaw.Draw.IR.Path.from_commands(Enum.concat(&1))

        {:cut, %{element: nil, row: 0, series: nil, anchor: anchor},
         {path.(settled), path.(tail)}}
    end
  end

  defp packed_children(shape, xs, ys, breaks, at, _count, nil) do
    case Device.runs(xs, ys, breaks) do
      [] ->
        []

      runs ->
        {_first, last} = List.last(runs)
        [anchor] = Device.points(xs, ys, last, last)

        path =
          if shape.curve == :linear do
            # Written straight from the binaries: M4's points where a run is over the limit.
            Macaw.Draw.IR.Path.from_commands(Device.commands(xs, ys, runs, at))
          else
            Line.runs_path(shape, for({a, b} <- runs, do: Device.points(xs, ys, a, b)))
          end

        path = Macaw.Draw.IR.Element.path(path)
        [%{element: path, row: 0, series: nil, anchor: anchor}]
    end
  end

  # The cut parts of a packed line take the provisional style, as a cut path's do.
  defp provisional({:cut, base, parts}, ctx), do: Paths.parts(base, parts, Draw.provisional(ctx))
  defp provisional(children, _ctx), do: children

  # One run of rows `a` to `b` cut where it first crosses the claim's `x`, as
  # `Device.cut_run/2` cuts its path: the rows before the crossing and the boundary's join
  # point, then the join and the rows after, each part's rows reduced by M4 over the
  # binaries on their own; `{settled, provisional}` commands, the part the run starts in
  # first unless it starts past the boundary.
  defp cut_run(_xs, _ys, {a, a}, _cut, _at), do: {[], []}

  defp cut_run(xs, ys, {a, b}, {boundary, _sign} = cut, at) do
    tail? = after?(slot(xs, a), cut)

    case crossing(xs, a + 1, b, tail?, cut) do
      nil ->
        commands = Device.commands(xs, ys, [{a, b}], at)
        if tail?, do: {[], commands}, else: {commands, []}

      k ->
        {x0, y0} = {slot(xs, k - 1), slot(ys, k - 1)}
        {x1, y1} = {slot(xs, k), slot(ys, k)}

        {before, later} = parts(xs, ys, {a, k, b}, {x0, y0}, {x1, y1}, boundary, at)

        if tail?,
          do: {written(later), written(before)},
          else: {written(before), written(later)}
    end
  end

  # The two parts of a run crossing at row `k`: at a row on the boundary, the parts share
  # it; else both end at the join, where the segment into `k` meets the boundary.
  defp parts(xs, ys, {a, k, b}, _from, {x1, _y1}, boundary, at) when x1 == boundary,
    do: {points(xs, ys, a, k, at), points(xs, ys, k, b, at)}

  defp parts(xs, ys, {a, k, b}, {x0, y0}, {x1, y1}, boundary, at) do
    join = {boundary, y0 + (y1 - y0) * (boundary - x0) / (x1 - x0)}
    {points(xs, ys, a, k - 1, at) ++ [join], [join | points(xs, ys, k, b, at)]}
  end

  # The first row past `a` on the other side of the boundary from the run's start.
  defp crossing(_xs, i, b, _tail?, _cut) when i > b, do: nil

  defp crossing(xs, i, b, tail?, cut) do
    if after?(slot(xs, i), cut) == tail?, do: crossing(xs, i + 1, b, tail?, cut), else: i
  end

  defp after?(x, {boundary, 1}), do: x >= boundary
  defp after?(x, {boundary, -1}), do: x <= boundary

  defp slot(pixels, i), do: Read.slot(pixels, i)

  defp points(xs, ys, a, b, at) when at != nil and b - a + 1 > elem(at, 2),
    do: Device.m4_slots(xs, ys, a, b, at)

  defp points(xs, ys, a, b, _at), do: Device.points(xs, ys, a, b)

  defp written([_one]), do: []
  defp written([{x, y} | rest]), do: [{:M, x, y} | for({px, py} <- rest, do: {:L, px, py})]
  defp written([]), do: []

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
