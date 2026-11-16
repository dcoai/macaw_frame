defmodule Macaw.Draw.Shape.XBand do
  @moduledoc """
  A shaded interval between two domain values, with an optional label (spec/07 §13),
  copied from visualize's `Visualize.Shape.XBand`: an incident, a maintenance window,
  under the rule's model.

  `x0`/`x1` are domain accessors mapped by `scale/2` (no scale: pixels), `y0`/`y1` the
  pixel extent. `new/0` reads tuple elements 0 and 1 as the edges and fills the region as
  a brush selection is filled, `Macaw.Layers.Color.rgb(119, 119, 119, 0.2)`:

      iex> alias Macaw.Draw.Shape.XBand
      iex> [group] = XBand.generate(XBand.new(), [{30, 10}])
      iex> [rect] = group.children
      iex> rect.attrs
      %{x: 10, y: 0, width: 20, height: 100}

  `generate/2` answers one `:group` per datum, `style: %{class: "x-band"}`: a `:rect`
  between the mapped edges and, with a label, a `:text` at its top left. An edge the scale
  places nowhere draws nothing for its datum. The fill is a function, an atom field, or a
  color value; the label a function, an atom field, or a string.
  """

  alias Macaw.Draw.IR.Element
  alias Macaw.Draw.Scale.Check
  alias Macaw.Draw.Shape.{Accessor, Annotation}

  defstruct x0: nil, x1: nil, scale: nil, y0: 0, y1: 100, fill: nil, label: nil

  @type accessor :: (term() -> term()) | atom() | String.t() | number()
  @type t :: %__MODULE__{
          x0: (term() -> term()) | nil,
          x1: (term() -> term()) | nil,
          scale: struct() | nil,
          y0: (term() -> term()) | number(),
          y1: (term() -> term()) | number(),
          fill: (term() -> term()) | nil,
          label: (term() -> term()) | nil
        }
  @typedoc "A refusal: faults with their paths."
  @type error :: {:error, [Macaw.Layers.Fault.t()]}

  @doc "An x-band reading tuple elements 0 and 1 as its edges, extent `0` to `100`, the brush's fill."
  @spec new() :: t()
  def new do
    brush = Macaw.Layers.Color.rgb(119, 119, 119, 0.2)

    %__MODULE__{
      x0: &Accessor.first/1,
      x1: &Accessor.second/1,
      fill: fn _d -> brush end
    }
  end

  for {key, what} <- [
        x0: "first edge's domain value",
        x1: "second edge's domain value",
        y0: "first vertical extent",
        y1: "second vertical extent"
      ] do
    @doc "Sets the #{what} accessor: a function, a field, or a number."
    @spec unquote(key)(t(), accessor()) :: t() | error
    def unquote(key)(%__MODULE__{} = band, accessor),
      do: Accessor.put(band, unquote(key), accessor)

    def unquote(key)(_band, _accessor), do: Check.bad(:x_band)
  end

  @doc "Sets the x scale the edges map through; `nil` means the values are pixels."
  @spec scale(t(), struct() | nil) :: t() | error
  def scale(%__MODULE__{} = band, scale), do: Annotation.put_scale(band, scale)
  def scale(_band, _scale), do: Check.bad(:x_band)

  @doc "Sets the fill: a function, an atom field, or a color value; `nil` unsets it."
  @spec fill(t(), term()) :: t() | error
  def fill(%__MODULE__{} = band, fill), do: Accessor.put_styled(band, :fill, fill, :fill)
  def fill(_band, _fill), do: Check.bad(:x_band)

  @doc "Sets the label: a function, an atom field, or a string; `nil` clears it."
  @spec label(t(), term()) :: t() | error
  def label(%__MODULE__{} = band, label), do: Accessor.put_styled(band, :label, label, :label)
  def label(_band, _label), do: Check.bad(:x_band)

  @doc "One `:group` element per drawn datum: the rectangle, then the label when there is one."
  @spec generate(t(), [term()]) :: [Element.t()] | error
  def generate(%__MODULE__{} = band, data) when is_list(data) do
    for d <- data, {p0, p1, y0, y1} <- [place(band, d)] do
      left = min(p0, p1)
      top = min(y0, y1)
      style = Annotation.fill_style(%{}, band.fill, d)
      rect = Element.rect(left, top, abs(p1 - p0), abs(y1 - y0), style)

      Element.group([rect | Annotation.label(band.label, d, left, top)],
        style: %{class: "x-band"}
      )
    end
  end

  def generate(%__MODULE__{}, _data), do: {:error, [{[], {:type, :list}}]}
  def generate(_band, _data), do: Check.bad(:x_band)

  defp place(band, d) do
    case {Annotation.position(band.scale, band.x0.(d)),
          Annotation.position(band.scale, band.x1.(d)), Accessor.read(band.y0, d),
          Accessor.read(band.y1, d)} do
      {p0, p1, y0, y1} = placed
      when is_number(p0) and is_number(p1) and is_number(y0) and is_number(y1) ->
        placed

      _unplaced ->
        nil
    end
  end
end
