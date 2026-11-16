defmodule Macaw.Frame.Style.Sizes do
  @moduledoc """
  Sizes in units (spec/02 §3.9): a size written in any common unit (`{1.5, :pt}`,
  `{1.2, :em}`, `{2, :mm}`) is a number of user units when the style resolves, so every
  backend gets a number and a canvas and SVG agree. A bare number keeps its meaning.

  | Unit | User units |
  |---|---|
  | `px` | 1 |
  | `pt` | 4/3 |
  | `pc` | 16 |
  | `in` | 96 |
  | `cm` | 96 / 2.54 |
  | `mm` | 96 / 25.4 |
  | `em` | × the font size the element inherits |
  | `pct` | a share of the key's box: the inherited font size at `font.size`, the labeled box at a text offset, the layer's band at a marker size; elsewhere `{:no_box, key}` |

  `em` resolves here, never written as a CSS `em`. A marker size in a unit is the side of
  the square whose area it is.

      iex> Macaw.Frame.Style.Sizes.convert({3, :pt}, :width, %{})
      {:ok, 4.0}
      iex> Macaw.Frame.Style.Sizes.convert({1.5, :em}, :width, %{font_size: 12})
      {:ok, 18.0}
      iex> Macaw.Frame.Style.Sizes.convert({50, :pct}, :width, %{})
      {:error, {:no_box, :width}}
  """

  @absolute %{px: 1, pt: 4 / 3, pc: 16, in: 96, cm: 96 / 2.54, mm: 96 / 25.4}
  @units Map.keys(@absolute) ++ [:em, :pct]

  @typedoc "What a relative size is a share of: the inherited font size, and a box where the key has one."
  @type context :: %{
          optional(:font_size) => number(),
          optional(:box) => number(),
          optional(:band) => number()
        }

  @doc "The length units a unit value names (§3.9)."
  @spec units() :: [atom(), ...]
  def units, do: @units

  @doc """
  A size at a key in user units: `{:ok, number}`, or `{:error, reason}`: a unit no table
  has `{:type, :size}`, a `pct` where the key has no box `{:no_box, key}`, a unit at an
  opacity `{:no_unit, key}`. A number is itself; the default font size is 10.
  """
  @spec convert(term(), term(), term()) :: {:ok, number()} | {:error, term()}
  def convert(n, _key, _context) when is_number(n), do: {:ok, n}

  def convert({_n, _unit}, key, _context) when key in [:opacity, :fill_opacity, :stroke_opacity],
    do: {:error, {:no_unit, key}}

  def convert({n, unit}, key, context) when is_number(n) and is_map(context) do
    font = Map.get(context, :font_size, 10)

    case unit do
      :em -> {:ok, n * font * 1.0}
      :pct -> pct(n, key, context, font)
      unit when is_map_key(@absolute, unit) -> {:ok, n * Map.fetch!(@absolute, unit) * 1.0}
      _other -> {:error, {:type, :size}}
    end
  end

  def convert(_value, _key, _context), do: {:error, {:type, :size}}

  defp pct(n, key, _context, font) when key in [:font_size, :size], do: {:ok, n / 100 * font}

  defp pct(n, key, %{box: box}, _font) when key in [:offset, :text_offset] and is_number(box),
    do: {:ok, n / 100 * box}

  defp pct(n, :marker_size, %{band: band}, _font) when is_number(band), do: {:ok, n / 100 * band}
  defp pct(_n, :marker_size, _context, _font), do: {:error, {:no_box, :size}}
  defp pct(_n, key, _context, _font), do: {:error, {:no_box, key}}

  @doc """
  A marker's size in user units (§3.9): a number is an area; a unit value is the side of
  the square, so its area is the side squared, a `pct` of the layer's band.

      iex> Macaw.Frame.Style.Sizes.marker({4, :px}, %{})
      {:ok, 16.0}
  """
  @spec marker(term(), term()) :: {:ok, number()} | {:error, term()}
  def marker(area, _context) when is_number(area), do: {:ok, area}

  def marker({_n, _unit} = side, context) when is_map(context) do
    with {:ok, length} <- convert(side, :marker_size, context), do: {:ok, length * length * 1.0}
  end

  def marker(_value, _context), do: {:error, {:type, :size}}
end
