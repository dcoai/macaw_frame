defmodule Macaw.Frame.Layers.XBand do
  @moduledoc """
  The `x_band` kind (spec/04 §4.4), copied from visualize's `Visualize.Chart.Mark.Shapes`
  x band: an event span.

  | Channel | Role, family | Types | |
  |---|---|---|---|
  | `x0`, `x1` | edge, `x` | time, number, category | req |
  | `series` | series | category, text, number | |

  One group per row through `Macaw.Draw.Shape.XBand` spanning the plot height (in polar,
  the `r` range: a wedge), **clamped** to `[0, plot.width]` in cartesian, and nothing for
  a row wholly outside (visualize #565), with its fill keys and paint on the rectangle.
  Labeled through the generator's own text, lifted into the labels group. Budget: `w`.
  Auxiliary.
  """

  use Macaw.Frame.Layer

  alias Macaw.Draw.IR.Element
  alias Macaw.Draw.Shape.XBand, as: Shape
  alias Macaw.Frame.Coordinates.Model
  alias Macaw.Frame.Layer.{Channel, Draw, Read, Summary}
  alias Macaw.Frame.Layers.Annotations

  @impl true
  def name, do: :x_band

  @impl true
  def channels,
    do: [
      Channel.new("x0",
        required: true,
        role: :edge,
        family: "x",
        types: [:time, :number, :category]
      ),
      Channel.new("x1",
        required: true,
        role: :edge,
        family: "x",
        types: [:time, :number, :category]
      ),
      Channel.new("series", role: :series)
    ]

  @impl true
  def options, do: []

  @impl true
  def models, do: :any

  @impl true
  def paint, do: :fill

  @impl true
  def closed?, do: true

  @impl true
  def summary(layer, table, model),
    do: Summary.of(layer, table, model, nil, nil, ["x0", "x1"], auxiliary: true)

  @impl true
  def draw(%{} = layer, %Macaw.Data.Table{} = table, %Model{} = model) do
    ctx = Draw.context(layer, table, model)
    read = Read.pixels(layer, table, model)
    points = Read.zip(read, ["x0", "x1", "series"], ["x0", "x1"])
    rows = Annotations.rows(ctx, table, Enum.map(points, &elem(&1, 0)))

    {points, {y0, y1}} =
      if model.name == :polar,
        do: {points, Annotations.radii(model)},
        else: {clamped(points, model.plot.width), {0, model.plot.height}}

    shape =
      Shape.new()
      |> Shape.x0(&elem(&1, 1))
      |> Shape.x1(&elem(&1, 2))
      |> Shape.y0(y0)
      |> Shape.y1(y1)
      |> Shape.label(Annotations.label(ctx, rows))

    {children, labels} =
      Shape.generate(shape, points)
      |> Enum.zip(points)
      |> Enum.map(fn {group, {i, _x0, _x1, s}} ->
        [rect | texts] = group.children
        rect = Element.set_style(rect, Annotations.paint(ctx, :fill, s))

        {%{element: %{group | children: [rect]}, row: i, series: nil, anchor: nil, value: s},
         Annotations.lifted(ctx, texts, s)}
      end)
      |> Enum.unzip()

    children = Enum.map(children, &Annotations.named/1)
    Draw.group(ctx, children, labels: List.flatten(labels), paint: false)
  end

  def draw(_layer, _table, _model), do: {:error, [{[], {:type, :layer}}]}

  defp clamped(points, width) do
    for {i, x0, x1, s} <- points,
        max(x0, x1) >= 0 and min(x0, x1) <= width,
        do: {i, x0 |> max(0) |> min(width), x1 |> max(0) |> min(width), s}
  end
end
