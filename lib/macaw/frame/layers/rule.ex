defmodule Macaw.Frame.Layers.Rule do
  @moduledoc """
  The `rule` kind (spec/04 §4.5), copied from visualize's `Visualize.Chart.Mark.Shapes`
  rule.

  | Channel | Role, family | Types | |
  |---|---|---|---|
  | `x` | position, `x` | time, number, category | one of `x`, `y` |
  | `y` | position, `y` | number | one of `x`, `y` |
  | `series` | series | category, text, number | |

  Parts: `stroke`. Paint: `stroke` (`fill: none`), set on the rule's line. One group per
  row through `Macaw.Draw.Shape.Rule`: at `x`, a vertical line across the plot height; at
  `y` in cartesian, a horizontal line across the plot width with its label at the left
  end, 3 in and 3 above (visualize #565). A rule outside the plot draws nothing, with its
  label. In polar, `x` is a spoke over the `r` range and `y` an arc over the sweep at
  `r(y)`. A rule's reading feeds its scale's domain. Budget: `w`. Auxiliary.
  """

  use Macaw.Frame.Layer

  alias Macaw.Draw.IR.Element
  alias Macaw.Draw.Shape.Rule, as: Shape
  alias Macaw.Frame.Coordinates.Model
  alias Macaw.Frame.Layer.{Channel, Draw, Read, Summary}
  alias Macaw.Frame.Layers.Annotations

  @impl true
  def name, do: :rule

  @impl true
  def channels,
    do: [
      Channel.new("x",
        required: {:one_of, ["x", "y"]},
        family: "x",
        types: [:time, :number, :category]
      ),
      Channel.new("y", required: {:one_of, ["x", "y"]}, family: "y", types: [:number]),
      Channel.new("series", role: :series)
    ]

  @impl true
  def options, do: []

  @impl true
  def models, do: :any

  @impl true
  def parts, do: [:stroke]

  @impl true
  def paint, do: :stroke

  @impl true
  def summary(layer, table, model) do
    required = if Map.has_key?(layer["channels"] || %{}, "x"), do: ["x"], else: ["y"]
    Summary.of(layer, table, model, nil, nil, required, auxiliary: true)
  end

  @impl true
  def draw(%{} = layer, %Macaw.Data.Table{} = table, %Model{} = model) do
    ctx = Draw.context(layer, table, model)
    read = Read.pixels(layer, table, model)
    across? = Read.has?(read, "y") and not Read.has?(read, "x")

    {groups, points} =
      cond do
        model.name == :polar and across? -> arcs(ctx, read, model)
        model.name == :polar -> spokes(ctx, read, table, model)
        across? -> across(ctx, read, table, model)
        true -> down(ctx, read, table, model)
      end

    {children, labels} =
      groups
      |> Enum.zip(points)
      |> Enum.map(fn {group, point} ->
        s = elem(point, 2)
        [line | texts] = group.children
        line = Element.set_style(line, Annotations.paint(ctx, :stroke, s))

        {%{
           element: %{group | children: [line]},
           row: elem(point, 0),
           series: nil,
           value: s,
           anchor: nil
         }, Annotations.lifted(ctx, texts, s)}
      end)
      |> Enum.unzip()

    children = Enum.map(children, &Annotations.named/1)
    Draw.group(ctx, children, labels: List.flatten(labels), paint: false)
  end

  def draw(_layer, _table, _model), do: {:error, [{[], {:type, :layer}}]}

  defp down(ctx, read, table, model) do
    points = within(Read.zip(read, ["x", "series"], ["x"]), model.plot.width)
    rows = Annotations.rows(ctx, table, Enum.map(points, &elem(&1, 0)))

    shape =
      Shape.new()
      |> Shape.x(&elem(&1, 1))
      |> Shape.y0(0)
      |> Shape.y1(model.plot.height)
      |> Shape.label(Annotations.label(ctx, rows))

    {Shape.generate(shape, points), points}
  end

  defp across(ctx, read, table, model) do
    points = within(Read.zip(read, ["y", "series"], ["y"]), model.plot.height)
    rows = Annotations.rows(ctx, table, Enum.map(points, &elem(&1, 0)))
    label = Annotations.label(ctx, rows)
    width = model.plot.width

    groups =
      for {_i, y, _s} = point <- points do
        line = Element.line(0, y, width, y, %{stroke: :current_color, stroke_width: 1})

        text =
          case label && label.(point) do
            text when is_binary(text) -> [Element.text(text, x: 0, y: y, dx: 3, dy: -3)]
            _none -> []
          end

        Element.group([line | text], style: %{class: "rule"})
      end

    {groups, points}
  end

  defp spokes(ctx, read, table, model) do
    {r0, r1} = Annotations.radii(model)
    points = Read.zip(read, ["x", "series"], ["x"])
    rows = Annotations.rows(ctx, table, Enum.map(points, &elem(&1, 0)))

    shape =
      Shape.new()
      |> Shape.x(&elem(&1, 1))
      |> Shape.y0(r0)
      |> Shape.y1(r1)
      |> Shape.label(Annotations.label(ctx, rows))

    {Shape.generate(shape, points), points}
  end

  defp arcs(_ctx, read, model) do
    {a0, a1} = Annotations.sweep(model)
    points = Read.zip(read, ["y", "series"], ["y"])

    groups =
      for {_i, y, _s} <- points,
          do:
            Element.group(
              [Element.line(a0, y, a1, y, %{stroke: :current_color, stroke_width: 1})],
              style: %{class: "rule"}
            )

    {groups, points}
  end

  defp within(points, extent),
    do: Enum.filter(points, fn p -> elem(p, 1) >= 0 and elem(p, 1) <= extent end)
end
