defmodule Macaw.Frame.Layers.Symbol do
  @moduledoc """
  The `symbol` kind (spec/04 §4.7), copied from visualize's `Visualize.Chart.Mark.Shapes`
  symbol.

  | Channel | Role, family | Types | |
  |---|---|---|---|
  | `x` | position, `x` | time, number, category | req |
  | `y` | position, `y` | number, category | req |
  | `value` | size (area, pixels²) | number | |
  | `series` | series | category, text, number | |
  | `rotate` | angle (degrees clockwise from up, read raw) | number | |

  Parts: `fill`, `stroke`, `marker`. Paint: `fill`. One path per row through
  `Macaw.Draw.Shape.Symbol` in the style's marker `shape` (`circle` by default) and `size`
  (`64`), or `value`, translated to the row's position and turned about it by `rotate` when the row reads a number (a direction: an `arrow` points the way it reads). `value` is an area in square
  pixels, read through the frame's `size` scale when it declares one. A marker `shape`
  bound to a field reads it per row through the layer's color scale: a reading the scale
  maps to a role draws that role's glyph (spec/11 §8.1), any other the symbol type it
  names, else a circle. In polar it keeps its glyph at the bent point. A dense opaque cartesian layer leaves out covered points; a
  point at or after the delivery's claim draws provisional. Budget: `w`. Summary: "scatter
  plot", "bubble chart" with `value`.
  """

  use Macaw.Frame.Layer

  alias Macaw.Draw.IR.{Element, Transform}
  alias Macaw.Draw.Shape.Symbol, as: Shape
  alias Macaw.Frame.Layer.{Channel, Draw, Read, Summary}
  alias Macaw.Frame.Layers.Points

  @impl true
  def name, do: :symbol

  @impl true
  def channels,
    do: [
      Channel.new("x", required: true, family: "x", types: [:time, :number, :category]),
      Channel.new("y", required: true, family: "y", types: [:number, :category]),
      Channel.new("value", role: :size, family: "size", types: [:number]),
      Channel.new("series", role: :series),
      Channel.new("rotate", role: :angle, types: [:number])
    ]

  @impl true
  def options, do: []

  @impl true
  def models, do: :any

  @impl true
  def parts, do: [:fill, :stroke, :marker]

  @impl true
  def paint, do: :fill

  @impl true
  def closed?, do: true

  @impl true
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
    {glyph, size} = marker(ctx.static)
    states = Points.states(layer, table, model, ctx)
    glyphs = glyphs(ctx, glyph, table)
    shapes = Map.new(Enum.uniq([glyph(glyph) | Map.values(glyphs)]), &{&1, shape(&1)})

    children =
      read
      |> Read.zip(["x", "y", "value", "series", "rotate"], ["x", "y"])
      |> Points.kept(ctx, layer, model, fn {_i, _x, _y, v, s, _r} -> {v || size, s} end)
      |> Enum.map(fn {i, x, y, value, s, turn} ->
        shape = Map.fetch!(shapes, Map.get(glyphs, i, glyph(glyph)))
        sized = Shape.size(shape, value || size)
        path = Shape.generate_path(sized, nil)
        element = Element.path(path) |> Element.set_transform(placed(x, y, turn))
        Points.stated(%{element: element, row: i, series: s, anchor: {x, y}}, states)
      end)

    Draw.group(ctx, children)
  end

  def draw(_layer, _table, _model), do: {:error, [{[], {:type, :layer}}]}

  # At the row's position, turned about it by a numeric rotation (degrees clockwise from
  # up, as SVG's rotate turns in a y-down plot); no turn for a missing reading.
  defp placed(x, y, turn) when is_number(turn) and turn != 0,
    do: x |> Transform.translate(y) |> Transform.rotate(turn)

  defp placed(x, y, _turn), do: Transform.translate(x, y)

  defp shape(glyph) do
    case Shape.type(Shape.new(), glyph) do
      {:ok, shape} -> shape
      _refused -> Shape.new()
    end
  end

  defp glyph(glyph) when is_atom(glyph) and glyph != nil, do: glyph
  defp glyph(_bound), do: :circle

  # A shape bound to a field, each row's glyph by index (spec/11 §8.1): the glyph of the
  # role its reading has through the color scale, else the symbol type it names, else a
  # circle.
  defp glyphs(ctx, {:field, f}, table) do
    types = Map.new(Macaw.Frame.Document.Schema.Design.symbol_types(), &{Atom.to_string(&1), &1})

    table
    |> Read.field(f)
    |> Enum.with_index()
    |> Map.new(fn {reading, i} ->
      glyph =
        case Draw.role_cue(ctx, reading) do
          {:ok, %{glyph: glyph}} -> glyph
          :none -> Map.get(types, to_string(reading || ""), :circle)
        end

      {i, glyph}
    end)
  end

  defp glyphs(_ctx, _glyph, _table), do: %{}

  # The style's marker: its shape and its area.
  defp marker(static) do
    case Map.get(static, :marker) do
      %{} = marker -> {Map.get(marker, :shape, :circle), number(Map.get(marker, :size), 64)}
      _none -> {:circle, 64}
    end
  end

  defp number(n, _default) when is_number(n), do: n
  defp number(_n, default), do: default
end
