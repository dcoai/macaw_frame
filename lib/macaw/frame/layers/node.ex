defmodule Macaw.Frame.Layers.Node do
  @moduledoc """
  The `node` kind (spec/04 §5.2): a diagram's node, the shape at the box a layout
  assigned and its label inside it, new in the second cut.

  | Channel | Role, family | Types | |
  |---|---|---|---|
  | `x`, `y` | position: the box's center, the layout's pixels | number | req |
  | `width`, `height` | the box's size, pixels | number | req |
  | `label` | text | text, category, number | req |
  | `shape` | text: a shape's spelling | category, text | |
  | `series` | series | category, text, number | |

  Options: `shape` (`rect`; `round`, `stadium`, `circle`, `diamond`, `hexagon`,
  `parallelogram`, `cylinder`, `actor`, `note`), the shape a row without its own draws;
  `padding` (`8`), the space inside the box around the label. Parts: `stroke` (the
  outline in the layer's paint), `font`. Paint: `stroke`; the shape is filled with the
  theme's `background` and its label inked in `text`. One node per row: the shape
  centered at `(x, y)`, `width` × `height`, and its label's lines inside it, each wrapped
  to the box's width less the padding by the text estimate (`Macaw.Draw.Text.width/2`) and
  cut with an ellipsis past the lines the box holds. A label of several lines is
  compartmented: a rule under its first line, the rest set from the box's left edge (a
  class's members, an entity's attributes). An actor's label sits below its figure. A
  spelling the vocabulary lacks draws the option's shape; nothing is made an atom. Not
  bent. Anchor: the center, and its box the bounds the edge anchors (`x0`, `x1`, `y0`, `y1`)
  place a label by. Budget: `w`. Summary: "diagram", counting the nodes.

  The node's identity is the diagram's: a layer over the `nodes` slot keeps its declared
  identity through the layout step, so a pick on a node writes `selection` with its id.
  """

  use Macaw.Frame.Layer

  @shapes ~w(rect round stadium circle diamond hexagon parallelogram cylinder actor note)a

  alias Macaw.Data.Operations.Option
  alias Macaw.Frame.Layer.{Channel, Draw, Read, Summary}
  alias Macaw.Frame.Layers.Diagram

  @impl true
  def name, do: :node

  @impl true
  def channels do
    [
      Channel.new("x", required: true, types: [:number]),
      Channel.new("y", required: true, types: [:number]),
      Channel.new("width", required: true, role: :size, types: [:number]),
      Channel.new("height", required: true, role: :size, types: [:number]),
      Channel.new("label", required: true, role: :text, types: [:text, :category, :number]),
      Channel.new("shape", role: :text, types: [:category, :text]),
      Channel.new("series", role: :series)
    ]
  end

  @impl true
  def options,
    do: [
      {"shape",
       %Option{
         type: {:enum, @shapes},
         default: :rect,
         doc: "the shape a row without its own draws"
       }},
      {"padding", %Option{type: :number, default: 8, doc: "the space around the label"}}
    ]

  @impl true
  def models, do: [:layout, :cartesian]

  @impl true
  def parts, do: [:stroke, :font]

  @impl true
  def paint, do: :stroke

  @impl true
  def closed?, do: true

  @impl true
  def bend?, do: false

  @impl true
  def targets, do: [:svg]

  @impl true
  def extent(_element, _at), do: :none

  @impl true
  def summary(layer, table, model),
    do: Summary.of(layer, table, model, "diagram", nil, ~w(x y width height), where: [])

  @impl true
  def draw(%{} = layer, %Macaw.Data.Table{} = table, model) do
    ctx = Draw.context(layer, table, model)
    read = Read.pixels(layer, table, model)
    options = layer["options"] || %{}
    default = Diagram.spelled(options["shape"], Diagram.shapes(), "rect")
    padding = number(options["padding"], 8)
    fs = Diagram.font_size(ctx)
    measure = Diagram.measure(ctx)
    paper = %{fill: Diagram.role(ctx, "background")}
    ink = Diagram.role(ctx, "text")
    names = ~w(x y width height label shape series)

    children =
      for {i, x, y, w, h, label, shape, s} <- Read.zip(read, names, ~w(x y width height)) do
        shape = Diagram.spelled(shape, Diagram.shapes(), default)

        %{
          element:
            Macaw.Draw.IR.Element.group(
              Diagram.shape(shape, x, y, w, h, paper) ++
                label(shape, label, {x, y, w, h}, padding, {fs, measure}, ink),
              style: %{class: "node node-#{shape}"}
            ),
          row: i,
          series: s,
          anchor: {x, y},
          bounds: {x - w / 2, y - h / 2, w, h}
        }
      end

    Draw.group(ctx, children)
  end

  def draw(_layer, _table, _model), do: {:error, [{[], {:type, :layer}}]}

  # The label's text elements inside the box: an actor's below its figure, a compartmented
  # one's title centered over a rule and its body set from the left edge.
  defp label(shape, label, {x, y, w, h}, padding, {fs, measure}, ink) do
    text = %{fill: ink, stroke: "none", text_anchor: "middle", font_size: fs}

    {cy, room} =
      if shape == "actor",
        do: {y + h / 2 - padding - fs / 2, fs * 1.2},
        else: {y, h - 2 * padding}

    max_lines = max(1, trunc(room / (fs * 1.2)))
    lines = Diagram.fit(label, max(w - 2 * padding, fs), fs, max_lines, measure)
    n = length(lines)

    if n > 1 and shape not in ["actor", "circle", "diamond"] do
      [title | body] = lines
      rule = Diagram.rule_y(n, cy, fs)
      blank = List.duplicate("", n - 1)

      [Macaw.Draw.IR.Element.line(x - w / 2, rule, x + w / 2, rule, %{})] ++
        Diagram.texts([title | blank], x, cy, fs, text) ++
        Diagram.texts(["" | body], x - w / 2 + padding, cy, fs, %{text | text_anchor: "start"})
    else
      Diagram.texts(lines, x, cy, fs, text)
    end
  end

  defp number(n, _default) when is_number(n), do: n
  defp number(_n, default), do: default
end
