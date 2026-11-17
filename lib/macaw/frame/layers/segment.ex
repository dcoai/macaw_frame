defmodule Macaw.Frame.Layers.Segment do
  @moduledoc """
  The `segment` kind (spec/04 §5.1): a straight segment per row, new in the second cut,
  for slope charts and dumbbells (with `circle` or `symbol` layers at each end).

  | Channel | Role, family | Types | |
  |---|---|---|---|
  | `x0`, `x1` | position, `x` | time, number, category | req |
  | `y0`, `y1` | position, `y` | number, category | req |
  | `series` | series | category, text, number | |

  Parts: `stroke`. Paint: `stroke`. Its ends are positions, never a band's edges: on a
  band scale each end is the band's center, so a slope chart's ends sit on its two
  columns. One path per row from `(x0, y0)` to `(x1, y1)`, bent in polar and drawn at
  projected pixels in a geographic frame. Needs no statistic. Anchor: the `(x1, y1)` end.
  Budget: `w`. Summary: "dumbbell chart" when both ends read one `y` (or one `x`) field,
  else "slope chart", extremes over `y1`.
  """

  use Macaw.Frame.Layer

  alias Macaw.Draw.IR.{Element, Path}
  alias Macaw.Frame.Layer.{Channel, Draw, Read, Summary}

  @impl true
  def name, do: :segment

  @impl true
  def channels do
    x = [required: true, family: "x", types: [:time, :number, :category]]
    y = [required: true, family: "y", types: [:number, :category]]

    [
      Channel.new("x0", x),
      Channel.new("y0", y),
      Channel.new("x1", x),
      Channel.new("y1", y),
      Channel.new("series", role: :series)
    ]
  end

  @impl true
  def options, do: []

  @impl true
  def models, do: :any

  @impl true
  def paint, do: :stroke

  @impl true
  def summary(layer, table, model) do
    channels = layer["channels"] || %{}

    word =
      if Map.get(channels, "y0") == Map.get(channels, "y1") or
           Map.get(channels, "x0") == Map.get(channels, "x1"),
         do: "dumbbell chart",
         else: "slope chart"

    Summary.of(layer, table, model, word, "y1", ["x0", "y0", "x1", "y1"], where: "x0")
  end

  @impl true
  def draw(%{} = layer, %Macaw.Data.Table{} = table, model) do
    ctx = Draw.context(layer, table, model)
    read = Read.pixels(layer, table, model)
    ends = ["x0", "y0", "x1", "y1"]

    children =
      for {i, x0, y0, x1, y1, s} <- Read.zip(read, ends ++ ["series"], ends) do
        path = Path.new() |> Path.move_to(x0, y0) |> Path.line_to(x1, y1)
        %{element: Element.path(path), row: i, series: s, anchor: {x1, y1}}
      end

    Draw.group(ctx, children)
  end

  def draw(_layer, _table, _model), do: {:error, [{[], {:type, :layer}}]}
end
