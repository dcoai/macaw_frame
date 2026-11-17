defmodule Macaw.Frame.Layers.Circle do
  @moduledoc """
  The `circle` kind (spec/04 §4.8), copied from visualize's `Visualize.Chart.Mark.Generic`
  circle: a pack's or a force graph's node, a scatter's point.

  | Channel | Role, family | Types | |
  |---|---|---|---|
  | `x` | position, `x` | time, number, category | req |
  | `y` | position, `y` | number, category | req |
  | `value` | size (radius, pixels) | number | |
  | `series` | series | category, text, number | |

  Options: `radius` (number, `3`, when `value` is absent). Parts: `fill`, `stroke`. Paint:
  `fill`. One `circle` per row at its position with `r` the `value` (through the frame's
  `size` scale when it declares one) or `radius`. A dense opaque cartesian layer leaves out
  covered points. Extent: its diameter. Budget: `w`. Summary as `symbol`; in a layout frame
  it names nothing.
  """

  use Macaw.Frame.Layer

  alias Macaw.Data.Operations.Option
  alias Macaw.Draw.IR.Element
  alias Macaw.Frame.Layer.{Channel, Draw, Read, Summary}
  alias Macaw.Frame.Layers.Points

  @impl true
  def name, do: :circle

  @impl true
  def channels,
    do: [
      Channel.new("x", required: true, family: "x", types: [:time, :number, :category]),
      Channel.new("y", required: true, family: "y", types: [:number, :category]),
      Channel.new("value", role: :size, family: "size", types: [:number]),
      Channel.new("series", role: :series)
    ]

  @impl true
  def options,
    do: [{"radius", %Option{type: :number, default: 3, doc: "the radius without a value"}}]

  @impl true
  def models, do: :any

  @impl true
  def paint, do: :fill

  @impl true
  def closed?, do: true

  @impl true
  def extent(%{extent: d}, _at), do: d
  def extent(_element, _at), do: :none

  @impl true
  def summary(layer, table, model) do
    word =
      if Map.has_key?(layer["channels"] || %{}, "value"), do: "bubble chart", else: "scatter plot"

    word = if model.name == :layout, do: nil, else: word
    Summary.of(layer, table, model, word, "y", ["x", "y"])
  end

  @impl true
  def draw(%{} = layer, %Macaw.Data.Table{} = table, model) do
    ctx = Draw.context(layer, table, model)
    read = Read.pixels(layer, table, model)
    radius = number(layer["options"]["radius"], 3)
    mask = Points.mask(layer, table, model)

    children =
      read
      |> Read.zip(["x", "y", "value", "series"], ["x", "y"])
      |> Points.kept(ctx, layer, model, fn {_i, _x, _y, v, s} -> {v || radius, s} end)
      |> Enum.map(fn {i, x, y, value, s} ->
        r = abs(value || radius) * 1.0

        Points.stated(
          %{element: Element.circle(x, y, r), row: i, series: s, anchor: {x, y}, extent: 2 * r},
          ctx,
          mask
        )
      end)

    Draw.group(ctx, children)
  end

  def draw(_layer, _table, _model), do: {:error, [{[], {:type, :layer}}]}

  defp number(n, _default) when is_number(n), do: n
  defp number(_n, default), do: default
end
