defmodule Macaw.Draw.Text do
  @moduledoc """
  The one estimate of a text's width, and its inverse (spec/07 §20; visualize spec/14
  §5.5, #489), from visualize's `Visualize.Chart.Text.width/2` and the capacity its label
  module computed privately.

      iex> Macaw.Draw.Text.width("Wednesday", 11)
      59.4
      iex> Macaw.Draw.Text.capacity(59.4, 11)
      9

  `width(text, font_size) = 0.6 × font_size × String.length(text)`: 0.6 em per grapheme.
  It is the only estimate `Macaw.Draw` and `Macaw.Frame` make: a legend's layout, a mark
  label's fit, a coordinate model's margins and the raster's layout all read it, so where
  a label goes is decided once, whatever draws it. No font is read. `capacity/2` is the
  characters that fit a width, never negative, so a label's fit and the layout can never
  disagree.
  """

  alias Macaw.Draw.Scale.Check

  @em 0.6

  @typedoc "A refusal: faults with their paths."
  @type error :: {:error, [Macaw.Layers.Fault.t()]}

  @doc "`0.6`, the advance per character in ems."
  @spec em() :: float()
  def em, do: @em

  @doc "The estimated width of `text` at `font_size`: `0.6 × font_size × String.length(text)`."
  @spec width(String.t(), number()) :: float() | error
  def width(text, font_size) when is_binary(text) and is_number(font_size),
    do: @em * font_size * String.length(text)

  def width(text, font_size), do: Check.types([{text, :string}, {font_size, :number}])

  @doc """
  The characters that fit `width` at `font_size`: `trunc(width / (0.6 × font_size))`, at
  least 0; a non-positive font size is `0`.
  """
  @spec capacity(number(), number()) :: non_neg_integer() | error
  def capacity(width, font_size) when is_number(width) and is_number(font_size) do
    if font_size > 0, do: max(0, trunc(width / (@em * font_size))), else: 0
  end

  def capacity(width, font_size), do: Check.numbers([width, font_size])
end
