defmodule Macaw.Frame.Layers.Lane do
  @moduledoc """
  The `lane` kind (spec/04 §5.2): a band a diagram's layout assigned, with its header and
  label, new in the second cut: a swimlane, a Gantt chart's section, a sequence diagram's
  participant and its lifeline.

  | Channel | Role, family | Types | |
  |---|---|---|---|
  | `y0`, `y1` | position: the band's top and bottom, the layout's pixels | number | req |
  | `x0`, `x1` | position: a vertical lane's left and right | number | |
  | `label` | text | text, category, number | req |
  | `series` | series | category, text, number | |

  Options: `header` (`120`), the header's thickness in pixels. Parts: `stroke`, `font`.
  Paint: `stroke`. One lane per row. **Horizontal** (no `x0` and `x1`): a band across
  the plot from `y0` to `y1` outlined in the paint, and a header `header` wide at its left
  filled with the theme's `surface`, the label centered in it. **Vertical** (`x0` and `x1`
  given, a sequence's participant): a header box from `x0` to `x1` and `y0` down
  `min(header, y1 − y0)`, the label centered in it, and the lifeline from the header's
  middle down to `y1`, dashed. Every label is inked in the theme's `text`. Not bent.
  Anchor: the header's center. Budget: `w`. Auxiliary: it frames the diagram's rows.
  """

  use Macaw.Frame.Layer

  alias Macaw.Data.Operations.Option
  alias Macaw.Draw.IR.Element
  alias Macaw.Frame.Layer.{Channel, Draw, Read, Summary}
  alias Macaw.Frame.Layers.Diagram

  @impl true
  def name, do: :lane

  @impl true
  def channels do
    [
      Channel.new("y0", required: true, types: [:number]),
      Channel.new("y1", required: true, types: [:number]),
      Channel.new("x0", types: [:number]),
      Channel.new("x1", types: [:number]),
      Channel.new("label", required: true, role: :text, types: [:text, :category, :number]),
      Channel.new("series", role: :series)
    ]
  end

  @impl true
  def options,
    do: [{"header", %Option{type: :number, default: 120, doc: "the header's thickness"}}]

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
    do: Summary.of(layer, table, model, nil, nil, ["y0", "y1"], auxiliary: true)

  @impl true
  def draw(%{} = layer, %Macaw.Data.Table{} = table, model) do
    ctx = Draw.context(layer, table, model)
    read = Read.pixels(layer, table, model)
    header = number((layer["options"] || %{})["header"], 120)
    fs = Diagram.font_size(ctx)
    measure = Diagram.measure(ctx)
    surface = Diagram.role(ctx, "surface")

    text = %{
      fill: Diagram.role(ctx, "text"),
      stroke: "none",
      text_anchor: "middle",
      font_size: fs
    }

    width = model.plot.width

    children =
      for {i, y0, y1, x0, x1, label, s} <-
            Read.zip(read, ~w(y0 y1 x0 x1 label series), ["y0", "y1"]) do
        {top, bottom} = {min(y0, y1), max(y0, y1)}

        {parts, anchor} =
          if is_number(x0) and is_number(x1),
            do:
              vertical(
                min(x0, x1),
                max(x0, x1),
                top,
                bottom,
                header,
                label,
                {fs, measure},
                surface,
                text
              ),
            else: horizontal(width, top, bottom, header, label, {fs, measure}, surface, text)

        %{
          element: Element.group(parts, style: %{class: "lane"}),
          row: i,
          series: s,
          anchor: anchor
        }
      end

    Draw.group(ctx, children)
  end

  def draw(_layer, _table, _model), do: {:error, [{[], {:type, :layer}}]}

  defp horizontal(width, top, bottom, header, label, {fs, measure}, surface, text) do
    h = bottom - top
    head = min(header, width)
    lines = Diagram.fit(label, max(head - fs, fs), fs, max(1, trunc(h / (fs * 1.2))), measure)

    {[
       Element.rect(0, top, width, h, %{fill: "none"}),
       Element.rect(0, top, head, h, %{fill: surface})
     ] ++ Diagram.texts(lines, head / 2, top + h / 2, fs, text), {head / 2, top + h / 2}}
  end

  defp vertical(x0, x1, top, bottom, header, label, {fs, measure}, surface, text) do
    w = x1 - x0
    head = min(header, bottom - top)
    mid = (x0 + x1) / 2
    lines = Diagram.fit(label, max(w - fs / 2, fs), fs, max(1, trunc(head / (fs * 1.2))), measure)

    {[
       Element.line(mid, top + head, mid, bottom, %{stroke_dasharray: "4 4"}),
       Element.rect(x0, top, w, head, %{fill: surface})
     ] ++ Diagram.texts(lines, mid, top + head / 2, fs, text), {mid, top + head / 2}}
  end

  defp number(n, _default) when is_number(n), do: n
  defp number(_n, default), do: default
end
