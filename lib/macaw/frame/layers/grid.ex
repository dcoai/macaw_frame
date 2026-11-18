defmodule Macaw.Frame.Layers.Grid do
  @moduledoc """
  The `grid` kind (spec/04 §5.2): a Gantt chart's time grid, its columns and their
  headers (a calendar's days, weeks or months), new in the second cut.

  | Channel | Role, family | Types | |
  |---|---|---|---|
  | `x0`, `x1` | position: the column's left and right, the layout's pixels | number | req |
  | `label` | text: the column's header | text, category, number | |
  | `series` | series | category, text, number | |

  Parts: `stroke`, `font`. Paint: `stroke`, the theme's `grid` by default. One column per
  row: a rule at `x0` down the plot's height, and its label centered over the column in
  the header band at the plot's top (the font's height and a half), inked in the theme's
  `text` and cut with an ellipsis to the column's width by the text estimate. Not bent.
  Anchor: the header's center. Budget: `w`. Auxiliary: it is the time axis of a Gantt
  chart, never data.
  """

  use Macaw.Frame.Layer

  alias Macaw.Draw.IR.Element
  alias Macaw.Frame.Layer.{Channel, Draw, Read, Summary}
  alias Macaw.Frame.Layers.Diagram

  @impl true
  def name, do: :grid

  @impl true
  def channels do
    [
      Channel.new("x0", required: true, types: [:number]),
      Channel.new("x1", required: true, types: [:number]),
      Channel.new("label", role: :text, types: [:text, :category, :number]),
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
    do: Summary.of(layer, table, model, nil, nil, ["x0", "x1"], auxiliary: true)

  @impl true
  def draw(%{} = layer, %Macaw.Data.Table{} = table, model) do
    ctx = Draw.context(layer, table, model)
    read = Read.pixels(layer, table, model)
    fs = Diagram.font_size(ctx)
    measure = Diagram.measure(ctx)
    height = model.plot.height
    band = fs * 1.5

    rule =
      if Map.has_key?(ctx.static, :stroke), do: %{}, else: %{stroke: Diagram.role(ctx, "grid")}

    text = %{
      fill: Diagram.role(ctx, "text"),
      stroke: "none",
      text_anchor: "middle",
      font_size: fs
    }

    children =
      for {i, x0, x1, label, s} <- Read.zip(read, ~w(x0 x1 label series), ["x0", "x1"]) do
        mid = (x0 + x1) / 2
        lines = Diagram.fit(label, max(abs(x1 - x0) - fs / 2, fs), fs, 1, measure)

        %{
          element:
            Element.group(
              [Element.line(x0, 0, x0, height, rule)] ++
                Diagram.texts(lines, mid, band / 2, fs, text),
              style: %{class: "grid-column"}
            ),
          row: i,
          series: s,
          anchor: {mid, band / 2}
        }
      end

    Draw.group(ctx, children)
  end

  def draw(_layer, _table, _model), do: {:error, [{[], {:type, :layer}}]}
end
