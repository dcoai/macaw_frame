defmodule Macaw.Frame.Layers.PercentileBand do
  @moduledoc """
  The `percentile_band` kind (spec/04 §4.6), copied from visualize's
  `Visualize.Chart.Mark.Shapes` percentile band.

  | Channel | Role, family | Types | |
  |---|---|---|---|
  | `x` | position, `x` | time, number | req |
  | `median` | position, `y` | number | req |
  | `inner_lo`, `inner_hi` | position, `y` | number | |
  | `outer_lo`, `outer_hi` | position, `y` | number | |

  Parts: `fill`, `stroke`, `curve`. Paint: `fill` for the bands, `stroke` for the median.
  Draws through `Macaw.Draw.Shape.Line` and `Macaw.Draw.Shape.Area` as
  `Macaw.Draw.Shape.PercentileBand` composes them: the outer band (`class="outer"`, the
  paint at `fill-opacity` `0.2`, no stroke), the inner band (`class="inner"`, `0.4`), then
  the median line (`class="median"`, stroked, no fill). A band whose two channels are
  absent is not drawn. No series: one band from all its rows. Budget: `4 × w`. Summary:
  "percentile band chart", extremes over `median`. Gap breaking: all three paths break
  together where any of their fields breaks.
  """

  use Macaw.Frame.Layer

  alias Macaw.Draw.IR.Element
  alias Macaw.Draw.Shape.{Area, Line}
  alias Macaw.Frame.Coordinates.Model
  alias Macaw.Frame.Gaps
  alias Macaw.Frame.Layer.{Budget, Channel, Device, Draw, Read, Summary}
  alias Macaw.Frame.Layers.Paths

  @bounds ["inner_lo", "inner_hi", "outer_lo", "outer_hi"]

  @impl true
  def name, do: :percentile_band

  @impl true
  def channels,
    do:
      [
        Channel.new("x", required: true, family: "x", types: [:time, :number]),
        Channel.new("median", required: true, family: "y", types: [:number])
      ] ++ for(b <- @bounds, do: Channel.new(b, family: "y", types: [:number]))

  @impl true
  def options, do: []

  @impl true
  def models, do: :any

  @impl true
  def parts, do: [:fill, :stroke, :curve]

  @impl true
  def paint, do: :fill

  @impl true
  def budget(_layer, width), do: Budget.hint(:continuous, width)

  @impl true
  def legend(_layer, _scale), do: %{fields: [], swatch: :fill}

  @impl true
  def summary(layer, table, model),
    do: Summary.of(layer, table, model, "percentile band chart", "median", ["x", "median"])

  @impl true
  def draw(%{} = layer, %Macaw.Data.Table{} = table, %Model{} = model) do
    ctx = Draw.context(layer, table, model)
    read = Read.pixels(layer, table, model)
    inner? = Read.has?(read, "inner_lo") and Read.has?(read, "inner_hi")
    outer? = Read.has?(read, "outer_lo") and Read.has?(read, "outer_hi")

    bands =
      if(inner?, do: ["inner_lo", "inner_hi"], else: []) ++
        if(outer?, do: ["outer_lo", "outer_hi"], else: [])

    names = ["x", "median" | bands]
    gaps = Gaps.of(layer, table, ["median" | bands])
    placed? = fn point -> point |> Tuple.to_list() |> tl() |> Enum.all?(&is_number/1) end
    read = %{read | raw: Map.delete(read.raw, "series")}

    case Paths.series(layer, read, gaps, names, placed?) do
      [{_none, points, runs}] ->
        {_key, paint} = ctx.paint
        cut = Paths.cut_at(layer, table, model)
        tail = Draw.provisional(ctx)
        first = elem(hd(points), 0)
        anchor = Paths.last(runs, fn p -> {elem(p, 1), elem(p, 2)} end)

        paths =
          [
            outer? &&
              {band(layer, runs, if(inner?, do: 5, else: 3)),
               %{class: "outer", fill: paint, fill_opacity: 0.2, stroke: :none}},
            inner? &&
              {band(layer, runs, 3),
               %{class: "inner", fill: paint, fill_opacity: 0.4, stroke: :none}},
            {median_line(layer, runs), %{class: "median", fill: :none, stroke: paint}}
          ]
          |> Enum.filter(& &1)

        children =
          Enum.flat_map(paths, fn {path, style} ->
            base = %{
              element: nil,
              row: first,
              series: nil,
              anchor: if(style.class == "median", do: anchor)
            }

            cut_parts(base, layer, path, style, cut, tail)
          end)

        Draw.group(ctx, children)

      _none ->
        Draw.group(ctx, [])
    end
  end

  def draw(_layer, _table, _model), do: {:error, [{[], {:type, :layer}}]}

  defp cut_parts(base, _layer, path, style, nil, _tail),
    do: [%{base | element: Element.path(drawn(path), style)}]

  defp cut_parts(base, _layer, path, style, at, tail) do
    {settled, rest} =
      case path do
        {:band, pairs, shape} ->
          case Area.parts(shape, pairs, &Device.cut_run(&1, at)) do
            {settled, rest} -> {settled, rest}
            _refused -> {drawn(path), nil}
          end

        line ->
          Device.cut(line, at)
      end

    tail_style = Map.merge(style, Map.take(tail, [:stroke_dasharray]))

    tail_style =
      case {Map.get(style, :fill_opacity), Map.get(tail, :fill_opacity)} do
        {own, state} when is_number(own) and is_number(state) ->
          %{tail_style | fill_opacity: own * state}

        _other ->
          tail_style
      end

    Paths.parts(%{base | element: nil}, {settled, rest}, %{})
    |> Enum.map(fn child ->
      style = if Map.get(child, :tail), do: tail_style, else: style
      %{child | element: %{child.element | style: style}}
    end)
  end

  # The drawn median: a line through the given median readings, not a statistic.
  defp median_line(layer, runs),
    do:
      Line.runs_path(
        Paths.line(layer),
        Enum.map(runs, fn run -> Enum.map(run, &{elem(&1, 1), elem(&1, 2)}) end)
      )

  defp band(layer, runs, lo) do
    pairs =
      Enum.map(runs, fn run ->
        Enum.map(run, &{{elem(&1, 1), elem(&1, lo + 1)}, {elem(&1, 1), elem(&1, lo)}})
      end)

    {:band, pairs, Paths.area(layer)}
  end

  # A band's ring, or the median's path.
  defp drawn({:band, pairs, shape}), do: Area.runs_path(shape, pairs)
  defp drawn(path), do: path
end
