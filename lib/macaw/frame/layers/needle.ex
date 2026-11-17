defmodule Macaw.Frame.Layers.Needle do
  @moduledoc """
  The `needle` kind (spec/04 §4.9), copied from visualize's `Visualize.Chart.Mark.Shapes`
  needle.

  | Channel | Role, family | Types | |
  |---|---|---|---|
  | `x` | position, `angle` | number | req |
  | `y` | radius, `r` | number | |
  | `series` | series | category, text, number | |

  Models: `[:polar]`; elsewhere `{:invalid_for, "needle"}` at `kind`. Options:
  `inner_radius` (`0`), `width` (`6`), `tail` (`0`), `hub` (`width` when absent), `cap`
  (`point`, `round`, `flat`; `point`). Parts: `fill`, `stroke`. Not bent: drawn in the plane
  through `Macaw.Draw.Shape.Needle`, a filled tapered path from the hub to the tip at
  `angle(x)` and `r(y)` (the outer radius when `y` is absent), plus the hub circle. One
  needle per row. Anchor: the tip, `outward` by default, radii `{inner_radius, length}`.
  Budget: `w`. Makes its frame a "gauge".
  """

  use Macaw.Frame.Layer

  alias Macaw.Data.Operations.Option
  alias Macaw.Draw.IR.Element
  alias Macaw.Draw.Shape.Needle, as: Shape
  alias Macaw.Frame.Layer.{Channel, Draw, Read, Summary}
  alias Macaw.Frame.Layers.Annotations

  @impl true
  def name, do: :needle

  @impl true
  def channels,
    do: [
      Channel.new("x", required: true, family: "angle", types: [:number]),
      Channel.new("y", role: :radius, family: "r", types: [:number]),
      Channel.new("series", role: :series)
    ]

  @impl true
  def options,
    do: [
      {"inner_radius", %Option{type: :number, default: 0}},
      {"width", %Option{type: :number, default: 6}},
      {"tail", %Option{type: :number, default: 0}},
      {"hub", %Option{type: :number, default: nil}},
      {"cap", %Option{type: {:enum, [:point, :round, :flat]}, default: :point}}
    ]

  @impl true
  def models, do: [:polar]

  @impl true
  def paint, do: :fill

  @impl true
  def closed?, do: true

  @impl true
  def bend?, do: false

  @impl true
  def summary(layer, table, model),
    do: Summary.of(layer, table, model, "gauge", "x", ["x"], where: [])

  @impl true
  def draw(%{} = layer, %Macaw.Data.Table{} = table, model) do
    ctx = Draw.context(layer, table, model)
    read = Read.pixels(layer, table, model)
    options = layer["options"] || %{}
    width = number(options["width"], 6)
    inner = number(options["inner_radius"], 0)
    {_r0, r1} = Annotations.radii(model)

    generator =
      Shape.new()
      |> Shape.angle(&elem(&1, 1))
      |> Shape.length(fn {_i, _x, y, _s} -> y || r1 end)
      |> Shape.inner_radius(inner)
      |> Shape.width(width)
      |> Shape.tail(number(options["tail"], 0))
      |> Shape.hub(number(options["hub"], width))

    generator =
      case Shape.cap(generator, options["cap"] || :point) do
        {:ok, capped} -> capped
        _refused -> generator
      end

    points = Read.zip(read, ["x", "y", "series"], ["x"])

    children =
      Enum.zip_with(Shape.generate_path(generator, points), points, fn path,
                                                                       {i, x, y, s} = point ->
        length = y || r1

        %{
          element:
            Element.group([Element.path(path), Element.path(Shape.hub_path(generator, point))],
              style: %{class: "needle"}
            ),
          row: i,
          series: s,
          anchor: {crisp(length * :math.sin(x)), crisp(-length * :math.cos(x))},
          radii: {inner, length}
        }
      end)

    Draw.group(ctx, children, center: true)
  end

  def draw(_layer, _table, _model), do: {:error, [{[], {:type, :layer}}]}

  defp crisp(x) do
    case Float.round(x * 1.0, 6) do
      r when r == 0 -> 0.0
      r -> r
    end
  end

  defp number(n, _default) when is_number(n), do: n
  defp number(_n, default), do: default
end
