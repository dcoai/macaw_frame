defmodule Macaw.Frame.Layers.Rose do
  @moduledoc """
  The `rose` kind (spec/04 §4.11), copied from visualize's `Visualize.Chart.Mark.Shapes`
  rose.

  | Channel | Role, family | Types | |
  |---|---|---|---|
  | `angle` | position, `angle` | number, category | req |
  | `value` | radius, `r` | number | |
  | `series` | series | category, text, number | |

  Options: `width` (`1`, in the angle scale's domain units), `inner_radius` (where the
  `r` range starts, else `0`),
  `outer_radius` (the `value` reading, else `R`), `pad_angle` (`0`). Parts: `fill`,
  `stroke`. Not bent; one sector per row through `Macaw.Draw.Shape.Rose` about the center,
  the `angle` scale as its scale. Anchor: the centroid. Budget: `ceil(w / 2)`. Summary:
  "rose chart".
  """

  use Macaw.Frame.Layer

  alias Macaw.Data.Operations.Option
  alias Macaw.Draw.IR.Element
  alias Macaw.Draw.Shape.{Arc, Rose}
  alias Macaw.Frame.Coordinates.Model
  alias Macaw.Frame.Layer.{Budget, Channel, Draw, Read, Summary}

  @impl true
  def name, do: :rose

  @impl true
  def channels,
    do: [
      Channel.new("angle", required: true, family: "angle", types: [:number, :category]),
      Channel.new("value", role: :radius, family: "r", types: [:number]),
      Channel.new("series", role: :series)
    ]

  @impl true
  def options,
    do: [
      {"width", %Option{type: :number, default: 1}},
      {"inner_radius", %Option{type: :number, default: nil}},
      {"outer_radius", %Option{type: :number, default: nil}},
      {"pad_angle", %Option{type: :number, default: 0}}
    ]

  @impl true
  def models, do: :any

  @impl true
  def paint, do: :fill

  @impl true
  def closed?, do: true

  @impl true
  def bend?, do: false

  @impl true
  def budget(_layer, width), do: Budget.hint(:bars, width)

  @impl true
  def extent(%{span: span}, _at) when is_number(span), do: {:span, span}
  def extent(_element, _at), do: :none

  @impl true
  def summary(layer, table, model),
    do: Summary.of(layer, table, model, "rose chart", "value", ["angle"], where: "angle")

  @impl true
  def draw(%{} = layer, %Macaw.Data.Table{} = table, %Model{} = model) do
    ctx = Draw.context(layer, table, model)
    read = Read.pixels(layer, table, model)
    scale = Map.get(model.scales, "angle")
    options = layer["options"] || %{}
    width = number(options["width"], 1)
    inner = number(options["inner_radius"], inner_of(model))
    outer = number(options["outer_radius"], min(model.plot.width, model.plot.height) / 2)
    pad = number(options["pad_angle"], 0)

    angles =
      case layer |> Map.get("channels", %{}) |> Map.get("angle") do
        {:field, f} -> Read.field(table, f)
        other -> List.duplicate(other, read.count)
      end

    points =
      [
        Enum.to_list(0..(read.count - 1)//1),
        angles,
        Read.get(read, "value"),
        Read.get(read, "series")
      ]
      |> Enum.zip_with(fn [i, a, v, s] -> {i, a, v, s} end)
      |> Enum.flat_map(fn {i, angle, value, s} ->
        case Rose.span(scale, angle, width) do
          {a0, a1} -> [{i, angle, value || outer, a0, a1, s}]
          nil -> []
        end
      end)

    paths =
      Rose.new()
      |> Rose.scale(scale)
      |> Rose.angle(&elem(&1, 1))
      |> Rose.width(width)
      |> Rose.inner_radius(inner)
      |> Rose.outer_radius(&elem(&1, 2))
      |> Rose.pad_angle(pad)
      |> Rose.generate_path(points)

    children =
      Enum.zip_with(paths, points, fn path, {i, _a, r, a0, a1, s} = point ->
        centroid =
          Arc.new()
          |> Arc.inner_radius(inner)
          |> Arc.outer_radius(r)
          |> Arc.start_angle(a0)
          |> Arc.end_angle(a1)
          |> Arc.centroid(point)

        %{
          element: Element.path(path),
          row: i,
          series: s,
          anchor: centroid,
          radii: {inner, r},
          span: a1 - a0
        }
      end)

    Draw.group(ctx, children, center: true)
  end

  def draw(_layer, _table, _model), do: {:error, [{[], {:type, :layer}}]}

  # The petals' inner radius with none given: where `r` starts, so a ring range's hole is
  # the rose's (spec/03 §7.5), else the center.
  defp inner_of(%Model{scales: %{"r" => %{range: [r0 | _]}}}) when is_number(r0), do: r0
  defp inner_of(_model), do: 0

  defp number(n, _default) when is_number(n), do: n
  defp number(_n, default), do: default
end
