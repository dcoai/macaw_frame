defmodule Macaw.Frame.Layers.Annotations do
  @moduledoc false
  # What the annotation kinds share (spec/04 §4.4, §4.5): a rule's and an x band's paint on
  # their inner element rather than their group, their generator's label texts lifted into
  # the labels group in the label's style, and the `r` range of a polar frame.

  alias Macaw.Draw.IR.Element
  alias Macaw.Frame.Coordinates.Model
  alias Macaw.Frame.Layer.{Draw, Label, Read}

  # The rows the label's holes read, by index.
  @spec rows(map(), Macaw.Data.Table.t(), [non_neg_integer()]) :: map()
  def rows(%{label: nil}, _table, _indices), do: %{}

  def rows(%{label: label}, table, indices) do
    fields = Label.fields(label)
    sorted = indices |> Enum.uniq() |> Enum.sort()

    columns =
      for f <- fields, do: {f, Macaw.Frame.Columns.pick(table, Read.name(table, f), sorted)}

    sorted
    |> Enum.with_index()
    |> Map.new(fn {i, k} -> {i, Map.new(columns, fn {f, c} -> {f, elem(c, k)} end)} end)
  end

  # The generator's label accessor: the layer's label text read from a point's row.
  @spec label(map(), map()) :: (tuple() -> String.t()) | nil
  def label(%{label: nil}, _rows), do: nil

  def label(%{label: label}, rows),
    do: fn point -> Label.text(Map.get(label, "text"), Map.get(rows, elem(point, 0), %{})) end

  # The inner element's paint: the style's keys of the part, the series' color or the
  # layer's paint.
  @spec paint(map(), :fill | :stroke, term()) :: map()
  def paint(%{static: static, paint: {_key, color}} = ctx, key, series) do
    keys =
      if key == :fill,
        do: [:fill, :fill_opacity],
        else: [:stroke, :stroke_width, :stroke_dasharray, :stroke_linecap, :stroke_opacity]

    own = Map.take(static, keys)

    paint =
      cond do
        Map.has_key?(own, key) -> Map.get(own, key)
        series != nil and ctx.series != nil -> Draw.series_color(ctx, series)
        true -> color
      end

    Map.put(own, key, paint)
  end

  # Texts of a generator's group in the label's style, named by the series.
  @spec lifted(map(), [Element.t()], term()) :: [Element.t()]
  def lifted(%{label: nil}, _texts, _series), do: []

  def lifted(%{label: label}, texts, series) do
    style = Map.get(label, "style") || %{}

    for text <- texts do
      text = %{
        text
        | style:
            text.style
            |> Map.merge(
              Map.take(style, [:fill, :font_family, :font_size, :font_weight, :stroke])
            )
            |> Map.put(:class, "mw-layer-label")
      }

      if series == nil, do: text, else: Element.put_attr(text, "data-series", to_string(series))
    end
  end

  # A child's series named on its element, its paint already inside.
  @spec named(map()) :: map()
  def named(%{value: nil} = child), do: Map.delete(child, :value)

  def named(%{value: value, element: element} = child),
    do:
      child
      |> Map.delete(:value)
      |> Map.put(:element, Element.put_attr(element, "data-series", to_string(value)))

  # The r scale's range: the band a polar annotation spans, `[0, R]` without one.
  @spec radii(Model.t()) :: {number(), number()}
  def radii(%Model{scales: scales, plot: plot}) do
    case Map.get(scales, "r") do
      %{range: [r0, r1]} -> {min(r0, r1), max(r0, r1)}
      _none -> {0, min(plot.width, plot.height) / 2}
    end
  end

  # The angle scale's range: the sweep, the full turn without one.
  @spec sweep(Model.t()) :: {number(), number()}
  def sweep(%Model{scales: scales}) do
    case Map.get(scales, "angle") do
      %{range: [a0, a1]} -> {a0, a1}
      _none -> {0, 2 * :math.pi()}
    end
  end
end
