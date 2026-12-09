defmodule Macaw.Frame.Layers.Area do
  @moduledoc """
  The `area` kind (spec/04 §4.2), copied from visualize's `Visualize.Chart.Mark.Shapes`
  area.

  | Channel | Role, family | Types | |
  |---|---|---|---|
  | `x` | position, `x` | time, number, category | req |
  | `y` | position, `y` | number, category | req |
  | `x0`, `x1` | position, `x` | as `x` | |
  | `y0`, `y1` | position, `y` | number | |
  | `series` | series | category, text, number | |

  Options: `closed`. Parts: `fill`, `stroke` (outline), `curve`. Paint: `fill`. One path
  per series through `Macaw.Draw.Shape.Area`: `x0`/`x1` and `y0`/`y1` when given, else
  `x` and `y` with the baseline at the `y` scale's zero **clamped to its range**, so a
  domain excluding zero fills to the nearer plot edge (visualize #420); a given baseline is
  placed as given; on a band `y`, whose zero is unplaced, it is the range's start; in polar the baseline is `r`'s zero clamped to the `r` range. Breaks as
  `line`, gap breaking on `y`, `y0` and `y1`. Budget: `4 × w`. Summary: "area chart",
  "stacked area chart" after a `stack` step, "streamgraph" after a stack with `wiggle` or
  `silhouette`, "radar chart" in polar.
  """

  use Macaw.Frame.Layer

  alias Macaw.Data.Operations.Option
  alias Macaw.Draw.Scale
  alias Macaw.Draw.Shape.Area, as: Shape
  alias Macaw.Frame.Coordinates.Model
  alias Macaw.Frame.Gaps
  alias Macaw.Frame.Layer.{Budget, Channel, Device, Draw, Read, Summary}
  alias Macaw.Frame.Layers.Paths

  @impl true
  def name, do: :area

  @impl true
  def channels do
    x = [family: "x", types: [:time, :number, :category]]
    y = [family: "y", types: [:number]]

    [
      Channel.new("x", [required: true] ++ x),
      Channel.new("y", required: true, family: "y", types: [:number, :category]),
      Channel.new("x0", x),
      Channel.new("x1", x),
      Channel.new("y0", y),
      Channel.new("y1", y),
      Channel.new("series", role: :series)
    ]
  end

  @impl true
  def options, do: [{"closed", %Option{type: :boolean, default: nil, doc: "close the area"}}]

  @impl true
  def models, do: :any

  @impl true
  def parts, do: [:fill, :stroke, :curve]

  @impl true
  def paint, do: :fill

  @impl true
  def closed?, do: true

  @impl true
  def budget(_layer, width), do: Budget.hint(:continuous, width)

  @impl true
  def extent(_element, _at), do: :none

  @impl true
  def summary(layer, table, model) do
    word =
      cond do
        model.name == :polar -> "radar chart"
        stack(layer) in [:wiggle, :silhouette, "wiggle", "silhouette"] -> "streamgraph"
        stack(layer) != nil -> "stacked area chart"
        true -> "area chart"
      end

    Summary.of(layer, table, model, word, "y", ["x", "y"])
  end

  # The offset of the layer's `stack` step, `:none` for a plain stack, `nil` for none.
  defp stack(layer) do
    case Map.get(layer, "data") do
      %{} = data ->
        steps = Map.get(data, :steps) || Map.get(data, "steps") || []

        Enum.find_value(steps, fn step ->
          if is_map(step) and to_string(Map.get(step, "op") || Map.get(step, :op)) == "stack",
            do: Map.get(step, "offset") || Map.get(step, :offset) || :none
        end)

      _slot ->
        nil
    end
  end

  @impl true
  def draw(%{} = layer, %Macaw.Data.Table{} = table, %Model{} = model) do
    ctx = Draw.context(layer, table, model)
    read = Read.pixels(layer, table, model)
    read = with_edges(read, layer, model)
    gaps = Gaps.of(layer, table, ["y", "y0", "y1"])
    shape = Paths.area(layer)
    cut = Paths.cut_at(layer, table, model)

    placed? = fn {_i, x0, x1, y0, y1} -> Enum.all?([x0, x1, y0, y1], &is_number/1) end

    children =
      for {value, points, runs} <-
            Paths.series(layer, read, gaps, ["x0", "x1", "y0", "y1"], placed?),
          runs = Paths.closed(runs, points, layer, model, &advance/1),
          pairs = Enum.map(runs, fn run -> Enum.map(run, &pair/1) end),
          child <- children(ctx, shape, pairs, runs, cut, value, hd(points)),
          do: child

    Draw.group(ctx, children)
  end

  def draw(_layer, _table, _model), do: {:error, [{[], {:type, :layer}}]}

  defp pair({_i, x0, x1, y0, y1}), do: {{x1, y1}, {x0, y0}}

  defp advance({{i, x0, x1, y0, y1}, turn}), do: {i, x0 + turn, x1 + turn, y0, y1}

  defp children(ctx, shape, pairs, runs, cut, value, {first, _, _, _, _}) do
    anchor = Paths.last(runs, fn {_i, _x0, x1, _y0, y1} -> {x1, y1} end)
    base = %{element: nil, row: first, series: value, anchor: anchor}

    case cut do
      nil ->
        [%{base | element: Macaw.Draw.IR.Element.path(Shape.runs_path(shape, pairs))}]

      at ->
        case Shape.parts(shape, pairs, &Device.cut_run(&1, at)) do
          {settled, tail} -> Paths.parts(base, {settled, tail}, Draw.provisional(ctx))
          _refused -> []
        end
    end
  end

  # The four edge columns: `x0` and `x1` default to `x`, `y1` to `y`, `y0` to the baseline.
  defp with_edges(%Read{count: count} = read, layer, model) do
    channels = Map.get(layer, "channels", %{})
    xs = Read.get(read, "x")
    ys = Read.get(read, "y")

    get = fn name, default ->
      if Map.has_key?(channels, name), do: Read.get(read, name), else: default
    end

    baseline = List.duplicate(baseline(layer, model), count)

    %{
      read
      | columns:
          Map.merge(read.columns, %{
            "x0" => get.("x0", xs),
            "x1" => get.("x1", xs),
            "y0" => get.("y0", baseline),
            "y1" => get.("y1", ys)
          })
    }
  end

  @doc """
  An area's default baseline (§4.2): the pixel of its `y` scale's zero (`r`'s in polar),
  clamped to that scale's range; `0` without a scale.
  """
  @spec baseline(map(), Model.t()) :: number()
  def baseline(layer, %Model{scales: scales} = model) do
    name = Map.get(scales(layer, model), "y")

    case is_binary(name) && Map.get(scales, name) do
      %{range: range} = scale when is_list(range) ->
        case Scale.apply(scale, 0) do
          pixel when is_number(pixel) -> clamp(pixel * 1.0, range)
          _unplaced -> List.first(range) * 1.0
        end

      _none ->
        0
    end
  end

  defp clamp(pixel, range) do
    case Enum.filter(range, &is_number/1) do
      [] -> pixel
      bounds -> pixel |> max(Enum.min(bounds)) |> min(Enum.max(bounds)) |> Kernel.*(1.0)
    end
  end
end
