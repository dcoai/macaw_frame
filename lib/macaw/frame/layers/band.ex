defmodule Macaw.Frame.Layers.Band do
  @moduledoc """
  The `band` kind (spec/04 §4.3), copied from visualize's `Visualize.Chart.Mark.Shapes`
  band: a stretch in a status timeline.

  | Channel | Role, family | Types | |
  |---|---|---|---|
  | `x0`, `x1` | edge, `x` | time, number, category | req |
  | `y` | position, `y` | category, number | |
  | `series` | series | category, text, number | |

  Options: `height` (number, `10`). Parts: `fill`, `stroke`. Paint: `fill`. One rectangle
  per row through `Macaw.Draw.Shape.Band` from `x0` to `x1` at `y` (`0` when absent,
  centered on `y`'s band), `height` tall; in polar it bends to a sector band. Anchor: the
  rectangle's center; the edge anchors apply. Extent: its width. Budget: `ceil(w / 2)`.
  Auxiliary in the summary unless its frame has no other data layer, when it is
  "timeline". Not gap-broken: each row is its own rectangle.
  """

  use Macaw.Frame.Layer

  alias Macaw.Data.Operations.Option
  alias Macaw.Draw.Shape.Band, as: Shape
  alias Macaw.Frame.Layer.{Budget, Channel, Draw, Read, Summary}

  @impl true
  def name, do: :band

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
      Channel.new("y", family: "y", types: [:category, :number]),
      Channel.new("series", role: :series)
    ]

  @impl true
  def options, do: [{"height", %Option{type: :number, default: 10, doc: "the band's height"}}]

  @impl true
  def models, do: :any

  @impl true
  def paint, do: :fill

  @impl true
  def closed?, do: true

  @impl true
  def budget(_layer, width), do: Budget.hint(:bars, width)

  @impl true
  def extent(%{bounds: {_x, _y, w, _h}}, _at), do: w
  def extent(_element, _at), do: :none

  @doc "The summary: auxiliary beside a data layer; with `alone: true` in its context, a timeline."
  @impl true
  def summary(layer, table, model) do
    alone? = layer |> Map.get("context", %{}) |> Map.get(:alone, false)

    Summary.of(layer, table, model, "timeline", nil, ["x0", "x1"], auxiliary: not alone?)
  end

  @impl true
  def draw(%{} = layer, %Macaw.Data.Table{} = table, model) do
    ctx = Draw.context(layer, table, model)
    read = Read.pixels(layer, table, model)
    height = number(layer["options"]["height"], 10)
    has_y? = Read.has?(read, "y")

    boxes =
      for {i, x0, x1, y, s} <- Read.zip(read, ["x0", "x1", "y", "series"], ["x0", "x1"]),
          not has_y? or is_number(y),
          do: {i, x0, x1, if(has_y?, do: y - height / 2, else: 0), s}

    shape =
      Shape.new()
      |> Shape.x0(&elem(&1, 1))
      |> Shape.x1(&elem(&1, 2))
      |> Shape.y(&elem(&1, 3))
      |> Shape.height(height)

    children =
      Enum.zip_with(Shape.generate(shape, boxes), boxes, fn rect, {i, _x0, _x1, _y, s} ->
        %{x: x, y: y, width: w, height: h} = rect.attrs
        %{element: rect, row: i, series: s, anchor: {x + w / 2, y + h / 2}, bounds: {x, y, w, h}}
      end)

    Draw.group(ctx, children)
  end

  def draw(_layer, _table, _model), do: {:error, [{[], {:type, :layer}}]}

  defp number(n, _default) when is_number(n), do: n
  defp number(_n, default), do: default
end
