defmodule Macaw.Frame.Layers.Rect do
  @moduledoc """
  The `rect` kind (spec/04 §4.12), copied from visualize's `Visualize.Chart.Mark.Generic`
  rect: a bar, a heatmap cell, a treemap tile.

  | Channel | Role, family | Types | |
  |---|---|---|---|
  | `x0`, `x1` | edge, `x` | time, number, category | req |
  | `y0`, `y1` | edge, `y` | number, category | req |
  | `value` | color, `color` | number, category | |
  | `series` | series | category, text, number | |

  Options: `corner_radius` (`0`). Parts: `fill`, `stroke`. Paint: `fill`; `value` reaches
  the color scale as the element's own fill. One `rect` per row: `x = min(x0, x1)`, `width
  = |x1 − x0|`, likewise `y` and `height`, `rx` and `ry` when the corner radius is
  positive. Grouping is `offset: %{"x" => series}` with an `x_offset` band scale. In polar
  it bends to an annular sector. A bar is provisional when its `x0` is at or after the claim
  or its `x1` after it. Anchor: the center; edge anchors apply. Extent: its width, its
  height holding the font. Budget: `ceil(w / 2)`. Summary: "bar chart", "grouped bar
  chart" with an offset, "stacked bar chart" after a stack, "heatmap" when both families
  read fields at both ends and `value` is given, "rectangle chart" otherwise, "radial bar
  chart" in polar, "treemap" or "icicle" over those layouts.
  """

  use Macaw.Frame.Layer

  alias Macaw.Data.Operations.Option
  alias Macaw.Draw.IR.Element
  alias Macaw.Frame.Layer.{Budget, Channel, Device, Draw, Read, Summary}

  @impl true
  def name, do: :rect

  @impl true
  def channels do
    x = [required: true, role: :edge, family: "x", types: [:time, :number, :category]]
    y = [required: true, role: :edge, family: "y", types: [:number, :category]]

    [
      Channel.new("x0", x),
      Channel.new("x1", x),
      Channel.new("y0", y),
      Channel.new("y1", y),
      Channel.new("value", role: :color, family: "color", types: [:number, :category]),
      Channel.new("series", role: :series)
    ]
  end

  @impl true
  def options, do: [{"corner_radius", %Option{type: :number, default: 0}}]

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

  @impl true
  def summary(layer, table, model) do
    word = word(layer, model)
    {value, where} = measured(layer, word)

    Summary.of(layer, table, model, word, value, ["x0", "x1", "y0", "y1"], where: where)
  end

  # What a rectangle's extremes are of, and where a row is: a heatmap's cell value at its
  # two edges, a horizontal bar's `x1` at its `y0` category, any other bar's `y1` at `x0`.
  defp measured(layer, word) do
    channels = layer["channels"] || %{}

    cond do
      word == "heatmap" -> {"value", ["x0", "y0"]}
      word in ["treemap", "icicle"] -> {nil, []}
      horizontal?(channels) -> {"x1", "y0"}
      true -> {"y1", "x0"}
    end
  end

  # A horizontal bar: its `y` edges read one field, its `x` edges a baseline and a value.
  defp horizontal?(channels) do
    y0 = Map.get(channels, "y0")

    match?({:field, _}, y0) and y0 == Map.get(channels, "y1") and
      Map.get(channels, "x0") != Map.get(channels, "x1")
  end

  defp word(layer, model) do
    channels = layer["channels"] || %{}
    fields? = fn names -> Enum.all?(names, &match?({:field, _}, Map.get(channels, &1))) end
    ops = steps(layer)

    cond do
      "treemap" in ops -> "treemap"
      "partition" in ops -> "icicle"
      model.name == :polar -> "radial bar chart"
      "stack" in ops -> "stacked bar chart"
      map_size(layer["offset"] || %{}) > 0 -> "grouped bar chart"
      fields?.(["x0", "x1", "y0", "y1"]) and Map.has_key?(channels, "value") -> "heatmap"
      Map.get(channels, "x0") == Map.get(channels, "x1") -> "bar chart"
      Map.get(channels, "y0") == Map.get(channels, "y1") -> "bar chart"
      bar?(channels) -> "bar chart"
      true -> "rectangle chart"
    end
  end

  # A bar: one family's ends at a field and a constant or a scale end.
  defp bar?(channels) do
    Enum.any?([["x0", "x1"], ["y0", "y1"]], fn [a, b] ->
      ends = [Map.get(channels, a), Map.get(channels, b)]

      Enum.any?(ends, &match?({:field, _}, &1)) and
        Enum.any?(ends, &(is_number(&1) or match?({:scale, _}, &1)))
    end)
  end

  defp steps(layer) do
    case Map.get(layer, "data") do
      %{} = data ->
        for step <- Map.get(data, :steps) || Map.get(data, "steps") || [],
            is_map(step),
            do: to_string(Map.get(step, "op") || Map.get(step, :op))

      _slot ->
        []
    end
  end

  @impl true
  def draw(%{} = layer, %Macaw.Data.Table{} = table, model) do
    ctx = Draw.context(layer, table, model)
    read = Read.pixels(layer, table, model)
    corner = number(layer["options"]["corner_radius"], 0)

    claim =
      with %{mask: mask} = c <- Device.claim(layer, table, model),
           do: %{c | mask: List.to_tuple(mask)}

    look = if claim, do: Draw.provisional(ctx)
    fills = fills(ctx, Read.get(read, "value"))

    children =
      for {i, x0, x1, y0, y1, value, s} <-
            Read.zip(read, ["x0", "x1", "y0", "y1", "value", "series"], ["x0", "x1", "y0", "y1"]) do
        x = min(x0, x1)
        y = min(y0, y1)
        w = abs(x1 - x0)
        h = abs(y1 - y0)
        fill = Map.get(fills, value, %{})
        element = Element.rect(x, y, w, h, fill) |> cue(fill, layer)

        element =
          if corner > 0, do: Element.set_attrs(element, %{rx: corner, ry: corner}), else: element

        element =
          if claim && provisional?(claim, i), do: Element.set_style(element, look), else: element

        %{
          element: element,
          row: i,
          series: s,
          anchor: {x + w / 2, y + h / 2},
          bounds: {x, y, w, h}
        }
      end

    Draw.group(ctx, children)
  end

  def draw(_layer, _table, _model), do: {:error, [{[], {:type, :layer}}]}

  # A bar is provisional when its x0 is at or after the claim, or its x1 after it.
  defp provisional?(%{mask: mask}, i), do: elem(mask, i) == true

  # A color read from data names its cue: the field `value` reads.
  defp cue(element, fill, _layer) when map_size(fill) == 0, do: element

  defp cue(element, _value, layer) do
    case layer |> Map.get("channels", %{}) |> Map.get("value") do
      {:field, f} -> Element.put_attr(element, "data-mw-cue", f)
      _constant -> Element.put_attr(element, "data-mw-cue", "value")
    end
  end

  # Each distinct `value` reading's fill, resolved once (spec/12 §5.1).
  defp fills(ctx, values) do
    values
    |> Enum.uniq()
    |> Map.new(&{&1, value_fill(ctx, &1)})
  end

  # A `value` reading is the element's own fill: the color scale's color for it.
  defp value_fill(_ctx, nil), do: %{}

  defp value_fill(_ctx, color) when is_binary(color), do: %{fill: color}

  defp value_fill(ctx, color) do
    case Macaw.Layers.Color.resolve(color, ctx.theme, ctx.mode) do
      {:ok, %Macaw.Layers.Color{} = literal} -> %{fill: Macaw.Layers.Color.to_css(literal)}
      {:ok, written} when is_binary(written) -> %{fill: written}
      _no_color -> %{}
    end
  end

  defp number(n, _default) when is_number(n), do: n
  defp number(_n, default), do: default
end
