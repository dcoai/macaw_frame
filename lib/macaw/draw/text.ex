defmodule Macaw.Draw.Text do
  @moduledoc """
  A text's width, measured through macaw_layers' seam, and the estimate's inverse
  (spec/07 §20; visualize spec/14 §5.5, #489).

      iex> Macaw.Draw.Text.width("Wednesday", 11)
      59.4
      iex> Macaw.Draw.Text.capacity(59.4, 11)
      9

  **The arithmetic is macaw_layers'** (macaw_layers#59): `width/2,3` is
  `Macaw.Layers.Text.width/4`, the measurer passed as `metrics:` (a module implementing
  `Macaw.Layers.Text.Metrics`) and, without one, `Macaw.Layers.Text.Estimate`, whose
  `width(text, font_size) = 0.6 × font_size × String.length(text)` is 0.6 em per
  grapheme. Nothing is configured: a Frame passes its measurer down to everything that
  lays text out (a legend's layout, a mark label's fit, a coordinate model's margins, a
  diagram's boxes and the raster's layout), so where a label goes is decided once,
  whatever draws it. `capacity/2` is the estimate's inverse, the characters that fit a
  width, never negative, so a label's fit and the layout can never disagree.
  """

  alias Macaw.Draw.Scale.Check
  alias Macaw.Layers.Text.Estimate

  # The font a text is measured in when the caller names none: the default theme's.
  @font "sans-serif"

  @typedoc "A refusal: faults with their paths."
  @type error :: {:error, [Macaw.Layers.Fault.t()]}

  @typedoc """
  `metrics:` the measurer (`Macaw.Layers.Text.Estimate` by default, `nil` the same) and
  `font:` the CSS font family measured (`"sans-serif"`).
  """
  @type option :: {:metrics, module() | nil} | {:font, String.t()}

  @doc "`0.6`, the estimate's advance per character in ems."
  @spec em() :: float()
  def em, do: Estimate.em()

  @doc "The estimated width of `text` at `font_size`: `0.6 × font_size × String.length(text)`."
  @spec width(String.t(), number()) :: float() | error
  def width(text, font_size) when is_binary(text) and is_number(font_size),
    do: Estimate.width(text, @font, font_size)

  def width(text, font_size), do: Check.types([{text, :string}, {font_size, :number}])

  @doc """
  The width of `text` at `font_size` by the measurer `opts` name, set in `font:`
  (`"sans-serif"`): with `metrics:` a measurer, `Macaw.Layers.Text.width/4`'s number or
  its faults; without one (or `nil`, or the estimate itself), the estimate's
  `Macaw.Layers.Text.Estimate.width/3`, called directly, since the arguments are judged
  here and the estimate needs no measurer judged.
  """
  @spec width(String.t(), number(), [option()]) :: number() | error
  def width(text, font_size, opts)
      when is_binary(text) and is_number(font_size) and is_list(opts) do
    font = Keyword.get(opts, :font) || @font

    case Keyword.get(opts, :metrics) do
      estimate when estimate in [nil, Estimate] ->
        Estimate.width(text, font, font_size)

      metrics ->
        with {:ok, width} <- Macaw.Layers.Text.width(text, font, font_size, metrics: metrics),
             do: width
    end
  end

  def width(text, font_size, opts),
    do: Check.types([{text, :string}, {font_size, :number}, {opts, :list}])

  @doc """
  The characters that fit `width` at `font_size` by the estimate:
  `trunc(width / (0.6 × font_size))`, at least 0; a non-positive font size is `0`.
  """
  @spec capacity(number(), number()) :: non_neg_integer() | error
  def capacity(width, font_size) when is_number(width) and is_number(font_size) do
    if font_size > 0, do: max(0, trunc(width / (Estimate.em() * font_size))), else: 0
  end

  def capacity(width, font_size), do: Check.numbers([width, font_size])
end
