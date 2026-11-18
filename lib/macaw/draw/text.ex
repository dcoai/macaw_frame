defmodule Macaw.Draw.Text do
  @moduledoc """
  A text's width, measured through macaw_layers' seam on a resolved measurer, and the
  estimate's inverse (spec/07 §20; visualize spec/14 §5.5, #489).

      iex> Macaw.Draw.Text.width("Wednesday", 11)
      59.4
      iex> Macaw.Draw.Text.capacity(59.4, 11)
      9

  **The arithmetic is macaw_layers'** (macaw_layers#59, #63): every width is
  `Macaw.Layers.Text.width/3` on a resolved measurer (`Macaw.Layers.Text.Measurer`, a
  measurer and a font judged once by `Macaw.Layers.Text.measurer/1`), so there is one
  measuring path. `width/2` measures on `estimate/0`, `Macaw.Layers.Text.Estimate`
  resolved in `"sans-serif"` when this module compiles, whose
  `width(text, font_size) = 0.6 × font_size × String.length(text)` is 0.6 em per
  grapheme. `width/3` measures on the resolved measurer it is given, or resolves one from
  `metrics:` and `font:` first. Nothing is configured: a Frame resolves its measurer once,
  when it compiles, and passes it down to everything that lays text out (a legend's
  layout, a mark label's fit, a coordinate model's margins, a diagram's boxes and the
  raster's layout), so where a label goes is decided once, whatever draws it.
  `capacity/2` is the estimate's inverse, the characters that fit a width, never
  negative, so a label's fit and the layout can never disagree.
  """

  alias Macaw.Draw.Scale.Check
  alias Macaw.Layers.Text, as: Seam
  alias Macaw.Layers.Text.Measurer

  # The font a text is measured in when the caller names none: the default theme's.
  @font "sans-serif"

  # The estimate resolved once, here, in the default font: what `width/2` measures on.
  @estimate Seam.measurer(font: @font) |> elem(1)

  @typedoc "A refusal: faults with their paths."
  @type error :: {:error, [Macaw.Layers.Fault.t()]}

  @typedoc """
  `metrics:` the measurer (`Macaw.Layers.Text.Estimate` by default, `nil` the same) and
  `font:` the CSS font family measured (`"sans-serif"`).
  """
  @type option :: {:metrics, module() | nil} | {:font, String.t() | nil}

  @doc "`0.6`, the estimate's advance per character in ems."
  @spec em() :: float()
  def em, do: Macaw.Layers.Text.Estimate.em()

  @doc """
  The estimate resolved in `"sans-serif"`: the measurer `width/2` measures on and a Frame
  without a measurer of its own measures by.
  """
  @spec estimate() :: Measurer.t()
  def estimate, do: @estimate

  @doc """
  Whether a resolved measurer measures by the estimate, whose inverse `capacity/2` is.

      iex> Macaw.Draw.Text.estimate?(Macaw.Draw.Text.estimate())
      true
  """
  @spec estimate?(term()) :: boolean()
  def estimate?(%Measurer{metrics: metrics}), do: metrics == Seam.default_metrics()
  def estimate?(_other), do: false

  @doc """
  A resolved measurer from `opts`: `metrics:` the measurer (the estimate without one, or
  `nil`) and `font:` the font family (`"sans-serif"` without one, or `nil`), judged once by
  `Macaw.Layers.Text.measurer/1`, `{:ok, measurer}` or every fault of the options at once
  (`{:type, :metrics}` at `[:metrics]` for a module that is no measurer).

      iex> {:ok, measurer} = Macaw.Draw.Text.measurer(font: "serif")
      iex> Macaw.Draw.Text.width("Wednesday", 11, measurer)
      59.4
  """
  @spec measurer([option()]) :: {:ok, Measurer.t()} | error
  def measurer(opts) when is_list(opts) do
    if Keyword.keyword?(opts) do
      opts
      |> Enum.reject(fn {_key, value} -> is_nil(value) end)
      |> Keyword.put_new(:font, @font)
      |> Seam.measurer()
    else
      Seam.measurer(opts)
    end
  end

  def measurer(opts), do: Check.types([{opts, :list}])

  @doc "The estimated width of `text` at `font_size`: `0.6 × font_size × String.length(text)`."
  @spec width(String.t(), number()) :: float() | error
  def width(text, font_size) when is_binary(text) and is_number(font_size) do
    case Seam.width(@estimate, text, font_size) do
      {:ok, width} -> width
      error -> error
    end
  end

  def width(text, font_size), do: Check.types([{text, :string}, {font_size, :number}])

  @doc """
  The width of `text` at `font_size` on `measurer`, a resolved measurer (`measurer/1`,
  `estimate/0`), in its font: `Macaw.Layers.Text.width/3`'s number, or its fault
  (`{:bad_answer, :width}` at `[:metrics]` for a measurer answering no number). Given
  options instead, it resolves them with `measurer/1` first, answering their faults.
  """
  @spec width(String.t(), number(), Measurer.t() | [option()]) :: number() | error
  def width(text, font_size, %Measurer{} = measurer)
      when is_binary(text) and is_number(font_size) do
    case Seam.width(measurer, text, font_size) do
      {:ok, width} -> width
      error -> error
    end
  end

  def width(text, font_size, opts)
      when is_binary(text) and is_number(font_size) and is_list(opts) do
    with {:ok, measurer} <- measurer(opts), do: width(text, font_size, measurer)
  end

  def width(text, font_size, %Measurer{} = measurer),
    do:
      Check.types([
        {text, :string},
        {font_size, :number},
        {measurer, {:struct, Measurer, :measurer}}
      ])

  def width(text, font_size, opts),
    do: Check.types([{text, :string}, {font_size, :number}, {opts, :list}])

  @doc """
  The characters that fit `width` at `font_size` by the estimate:
  `trunc(width / (0.6 × font_size))`, at least 0; a non-positive font size is `0`.
  """
  @spec capacity(number(), number()) :: non_neg_integer() | error
  def capacity(width, font_size) when is_number(width) and is_number(font_size) do
    if font_size > 0, do: max(0, trunc(width / (em() * font_size))), else: 0
  end

  def capacity(width, font_size), do: Check.numbers([width, font_size])
end
