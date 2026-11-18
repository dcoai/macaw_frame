defmodule Macaw.Frame.Layers.Edge do
  @moduledoc """
  The `edge` kind (spec/04 §5.2): a diagram's edge, the route a layout assigned with its
  markers and its label, new in the second cut.

  | Channel | Role, family | Types | |
  |---|---|---|---|
  | `path` | geometry: the layout's routed `Macaw.Draw.IR.Path`, pixels | term | req |
  | `label` | text | text, category, number | |
  | `head`, `tail` | text: a marker's spelling | category, text | |
  | `line` | text: a line's spelling | category, text | |
  | `series` | series | category, text, number | |

  The markers are `none`, `arrow` (filled), `open` (hollow), `diamond`, `circle` and
  `cross`; `open_diamond`, a class diagram's aggregation; and the crow's-foot ends of an
  ER diagram, `one`, `zero_or_one`, `one_or_many`
  and `zero_or_many`; the lines `solid`, `dashed`, `dotted` and `thick`. Without a
  reading, `head` is `arrow`, `tail` `none` and `line` `solid`; a spelling the vocabulary
  lacks is the default, never an atom. Parts: `stroke`, `font`. Paint: `stroke`
  (`fill: none`). One edge per row: the route stroked in the layer's paint with the
  line's dash or width, the head at its end and the tail at its start, each pointing
  along the route's bearing there (a filled marker in the paint, a hollow one over the
  theme's `background`), and its label at the route's midpoint by length, on a box of the
  theme's `background` sized by the text estimate, inked in `text`. Not bent. Anchor: the
  midpoint. Budget: `w`. Auxiliary: its rows are a diagram's relations, which its nodes
  name.
  """

  use Macaw.Frame.Layer

  alias Macaw.Draw.IR.{Element, Path}
  alias Macaw.Draw.Text
  alias Macaw.Frame.Layer.{Channel, Draw, Read, Summary}
  alias Macaw.Frame.Layers.Diagram
  alias Macaw.Frame.Transforms.Diagrams

  @impl true
  def name, do: :edge

  @impl true
  def channels do
    words = [role: :text, types: [:category, :text]]

    [
      Channel.new("path", required: true, role: :geometry),
      Channel.new("label", role: :text, types: [:text, :category, :number]),
      Channel.new("head", words),
      Channel.new("tail", words),
      Channel.new("line", words),
      Channel.new("series", role: :series)
    ]
  end

  @impl true
  def options, do: []

  @impl true
  def models, do: [:layout, :cartesian]

  @impl true
  def parts, do: [:stroke, :font]

  @impl true
  def paint, do: :stroke

  @impl true
  def bend?, do: false

  @impl true
  def targets, do: [:svg]

  @impl true
  def extent(_element, _at), do: :none

  @impl true
  def summary(layer, table, model),
    do: Summary.of(layer, table, model, nil, nil, [], auxiliary: true)

  @impl true
  def draw(%{} = layer, %Macaw.Data.Table{} = table, model) do
    ctx = Draw.context(layer, table, model)
    read = Read.pixels(layer, table, model)
    fs = Diagram.font_size(ctx)
    measure = Diagram.measure(ctx)
    paper = Diagram.role(ctx, "background")
    ink = Diagram.role(ctx, "text")
    {_key, paint} = ctx.paint
    names = ~w(path label head tail line series)

    children =
      for {i, %Path{} = path, label, head, tail, line, s} <- Read.zip(read, names, []) do
        color = if s == nil, do: paint, else: Draw.series_color(ctx, s)
        line = Diagram.spelled(line, Diagram.lines(), "solid")
        {sx, sy, sa} = Diagrams.start(path)
        {ex, ey, ea} = Diagrams.finish(path)
        mid = Diagram.midpoint(path)

        parts =
          [Element.path(path, Map.merge(%{fill: "none"}, Diagram.line_style(line)))] ++
            Diagram.marker(
              Diagram.spelled(tail, Diagram.markers(), "none"),
              sx,
              sy,
              sa,
              color,
              paper
            ) ++
            Diagram.marker(
              Diagram.spelled(head, Diagram.markers(), "arrow"),
              ex,
              ey,
              ea,
              color,
              paper
            ) ++
            label(label, mid, {fs, measure}, paper, ink)

        %{
          element: Element.group(parts, style: %{class: "edge edge-#{line}"}),
          row: i,
          series: s,
          anchor: mid
        }
      end

    Draw.group(ctx, children)
  end

  def draw(_layer, _table, _model), do: {:error, [{[], {:type, :layer}}]}

  # A label on a background box at the route's midpoint, nothing without one.
  defp label(label, {x, y}, {fs, measure}, paper, ink) when label not in [nil, ""] do
    lines = Diagrams.lines(label)
    w = (lines |> Enum.map(&Text.width(&1, fs, measure)) |> Enum.max()) + fs / 2
    h = length(lines) * fs * 1.2

    [Element.rect(x - w / 2, y - h / 2, w, h, %{fill: paper, stroke: "none"})] ++
      Diagram.texts(lines, x, y, fs, %{
        fill: ink,
        stroke: "none",
        text_anchor: "middle",
        font_size: fs
      })
  end

  defp label(_label, _mid, _fs, _paper, _ink), do: []
end
