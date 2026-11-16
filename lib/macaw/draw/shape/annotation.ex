defmodule Macaw.Draw.Shape.Annotation do
  @moduledoc false
  # What `Macaw.Draw.Shape.Rule` and `Macaw.Draw.Shape.XBand` share (spec/07 §12–§13,
  # visualize D-27): the optional scale a domain value maps through, the label element, and
  # the fill style. Private to them.

  alias Macaw.Draw.IR.Element
  alias Macaw.Draw.Scale

  @label_style %{
    font_size: 10,
    font_family: "sans-serif",
    text_anchor: :start,
    fill: :current_color
  }

  # A scale setter's value: a scale `Macaw.Draw.Scale.apply/2` takes, or `nil` for pixels.
  @spec put_scale(struct(), term()) :: struct() | {:error, [Macaw.Layers.Fault.t()]}
  def put_scale(shape, nil), do: %{shape | scale: nil}

  def put_scale(shape, scale) do
    if scale?(scale), do: %{shape | scale: scale}, else: {:error, [{[], {:type, :scale}}]}
  end

  @spec scale?(term()) :: boolean()
  def scale?(scale), do: is_struct(scale) and is_atom(Scale.kind(scale))

  # A domain value through the scale (the value itself without one): a number, or `nil`
  # when the scale places it nowhere or answers something other than a number.
  @spec position(struct() | nil, term()) :: number() | nil
  def position(nil, value) when is_number(value), do: value
  def position(nil, _value), do: nil

  def position(scale, value) do
    case Scale.apply(scale, value) do
      p when is_number(p) -> p
      _unplaced -> nil
    end
  end

  # The style with the fill a datum's fill accessor gives, the key absent without one.
  @spec fill_style(map(), (term() -> term()) | nil, term()) :: map()
  def fill_style(style, nil, _d), do: style

  def fill_style(style, fill, d) do
    case fill.(d) do
      nil -> style
      value -> Map.put(style, :fill, value)
    end
  end

  # The label right of the annotation's upper end, inside the plot; `[]` without one.
  @spec label((term() -> term()) | nil, term(), number(), number()) :: [Element.t()]
  def label(nil, _d, _x, _top), do: []

  def label(accessor, d, x, top) do
    case accessor.(d) do
      text when is_binary(text) ->
        [Element.text(text, x: x, y: top, dx: 3, dy: 10, style: @label_style)]

      _none ->
        []
    end
  end
end
