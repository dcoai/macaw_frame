defmodule Macaw.Frame.Layers.Arc do
  @moduledoc """
  The `arc` kind (spec/04 §4.10), copied from visualize's `Visualize.Chart.Mark.Generic`
  arc: a pie's, a donut's or a sunburst's slice.

  | Channel | Role, family | Types | |
  |---|---|---|---|
  | `value` | share | number | req unless `start` and `end` |
  | `start`, `end` | angle | number | each requires the other |
  | `inner`, `outer` | radius, `r` | number | |
  | `series` | series | category, text, number | |

  Options: `inner_radius` (`0`), `outer_radius` (`R = min(w, h) / 2`), `corner_radius`
  (`0`), `pad_angle` (`0`), `start_angle` (`0`), `end_angle` (`2π`). Parts: `fill`,
  `stroke`. Paint: `fill`. Not bent; about the model's center (translated there outside
  polar). With `value`: `Macaw.Draw.Shape.Pie` over the values with the angle options, then
  one path per row through `Macaw.Draw.Shape.Arc`. With `start` and `end`: no pie, one arc
  per row on its own angles (read through `angle` when declared, raw radians otherwise).
  `inner` and `outer` replace the radius options per row. Anchor: the centroid; extent: the
  arc length at the label's radius. Budget: `w`. Summary: "pie chart", "donut chart" with an
  inner radius or an `inner` other than the constant `0`, "sunburst" over a partition.
  """

  use Macaw.Frame.Layer

  alias Macaw.Data.Operations.Option
  alias Macaw.Draw.IR.Element
  alias Macaw.Draw.Shape.{Arc, Pie}
  alias Macaw.Frame.Coordinates.Model
  alias Macaw.Frame.Layer.{Channel, Draw, Read, Summary}

  @impl true
  def name, do: :arc

  @impl true
  def channels,
    do: [
      Channel.new("value", required: {:unless, ["start", "end"]}, role: :share, types: [:number]),
      Channel.new("start", role: :angle, family: "angle", types: [:number]),
      Channel.new("end", role: :angle, family: "angle", types: [:number]),
      Channel.new("inner", role: :radius, family: "r", types: [:number]),
      Channel.new("outer", role: :radius, family: "r", types: [:number]),
      Channel.new("series", role: :series)
    ]

  @impl true
  def options,
    do: [
      {"inner_radius", %Option{type: :number, default: 0}},
      {"outer_radius",
       %Option{type: :number, default: nil, doc: "R, half the plot's lesser side"}},
      {"corner_radius", %Option{type: :number, default: 0}},
      {"pad_angle", %Option{type: :number, default: 0}},
      {"start_angle", %Option{type: :number, default: 0}},
      {"end_angle", %Option{type: :number, default: 2 * :math.pi()}}
    ]

  @impl true
  def models, do: :any

  @impl true
  def paint, do: :fill

  @impl true
  def closed?, do: true

  @impl true
  def bend?, do: false

  # A given `start` without `end`, or the reverse, is `:required` at the missing one.
  @impl true
  def validate(layer, %{path: path}) do
    channels = Map.get(layer, :channels) || Map.get(layer, "channels") || %{}
    given = channels |> Map.keys() |> Enum.map(&to_string/1)

    case {"start" in given, "end" in given} do
      {true, false} -> [{path ++ [:channels, "end"], :required}]
      {false, true} -> [{path ++ [:channels, "start"], :required}]
      _both_or_neither -> []
    end
  end

  def validate(_layer, _context), do: []

  @impl true
  def extent(%{span: span}, _at) when is_number(span), do: {:span, span}
  def extent(_element, _at), do: :none

  # An `inner` channel makes a hole unless it is the constant zero.
  defp holed?(nil), do: false
  defp holed?(inner) when is_number(inner), do: inner > 0
  defp holed?(_field), do: true

  @impl true
  def summary(layer, table, model) do
    options = layer["options"] || %{}
    channels = layer["channels"] || %{}

    word =
      cond do
        partition?(layer) -> "sunburst"
        number(options["inner_radius"], 0) > 0 or holed?(channels["inner"]) -> "donut chart"
        true -> "pie chart"
      end

    required = if Map.has_key?(channels, "value"), do: ["value"], else: ["start", "end"]
    Summary.of(layer, table, model, word, "value", required, where: [])
  end

  defp partition?(layer) do
    case Map.get(layer, "data") do
      %{} = data ->
        steps = Map.get(data, :steps) || Map.get(data, "steps") || []

        Enum.any?(
          steps,
          &(is_map(&1) and to_string(Map.get(&1, "op") || Map.get(&1, :op)) == "partition")
        )

      _slot ->
        false
    end
  end

  @impl true
  def draw(%{} = layer, %Macaw.Data.Table{} = table, %Model{} = model) do
    ctx = Draw.context(layer, table, model)
    read = raw_angles(Read.pixels(layer, table, model), layer, table, model)
    options = layer["options"] || %{}
    inner = number(options["inner_radius"], 0)
    outer = number(options["outer_radius"], min(model.plot.width, model.plot.height) / 2)
    pad = number(options["pad_angle"], 0)

    generator =
      Arc.new()
      |> Arc.inner_radius(fn d -> elem(point(d), 4) || inner end)
      |> Arc.outer_radius(fn d -> elem(point(d), 5) || outer end)
      |> Arc.corner_radius(number(options["corner_radius"], 0))

    points = Read.zip(read, ["value", "start", "end", "inner", "outer", "series"], [])
    angled? = Read.has?(read, "start") and Read.has?(read, "end")

    data =
      if angled? do
        points = Enum.filter(points, &(is_number(elem(&1, 2)) and is_number(elem(&1, 3))))

        generator =
          generator
          |> Arc.start_angle(&elem(point(&1), 2))
          |> Arc.end_angle(&elem(point(&1), 3))
          |> Arc.pad_angle(pad)

        Enum.map(points, &{generator, &1})
      else
        points = Enum.filter(points, &is_number(elem(&1, 1)))

        Pie.new()
        |> Pie.value(&elem(&1, 1))
        |> Pie.start_angle(number(options["start_angle"], 0))
        |> Pie.end_angle(number(options["end_angle"], 2 * :math.pi()))
        |> Pie.pad_angle(pad)
        |> Pie.generate(points)
        |> pie_data()
        |> Enum.map(&{generator, &1})
      end

    children =
      for {generator, d} <- data do
        {i, _v, _s0, _e0, _in, _out, s} = point(d)
        {a0, a1} = Arc.angles(generator, d)

        %{
          element: Element.path(Arc.generate_path(generator, d)),
          row: i,
          series: s,
          anchor: Arc.centroid(generator, d),
          radii: Arc.radii(generator, d),
          span: a1 - a0
        }
      end

    Draw.group(ctx, children, center: true)
  end

  def draw(_layer, _table, _model), do: {:error, [{[], {:type, :layer}}]}

  defp pie_data(arcs) when is_list(arcs), do: arcs
  defp pie_data(_refused), do: []

  # A row's point from a pie's arc datum or the point itself.
  defp point(%{data: point}), do: point
  defp point(point), do: point

  # Angles read through the frame's `angle` scale when it declares one, raw radians otherwise.
  defp raw_angles(read, layer, table, %Model{scales: scales}) do
    if Map.has_key?(scales, "angle") do
      read
    else
      channels = layer["channels"] || %{}

      columns =
        for name <- ["start", "end"],
            reading = Map.get(channels, name),
            reading != nil,
            into: read.columns do
          values =
            case reading do
              {:field, f} -> Read.field(table, f)
              n when is_number(n) -> List.duplicate(n, read.count)
              _other -> List.duplicate(nil, read.count)
            end

          {name, Enum.map(values, &if(is_number(&1), do: &1 * 1.0))}
        end

      %{read | columns: columns}
    end
  end

  defp number(n, _default) when is_number(n), do: n
  defp number(_n, default), do: default
end
