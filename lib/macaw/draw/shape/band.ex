defmodule Macaw.Draw.Shape.Band do
  @moduledoc """
  A state timeline: one rectangle per datum (spec/07 §11), copied from visualize's
  `Visualize.Shape.Band`.

  Each datum spans `x0` to `x1` at `y`, `height` tall, filled per datum. The four
  coordinates are pixel accessors: the caller (a layer) applies the x scale. `new/0` reads
  tuple elements 0 and 1 as the edges, with `y = 0` and `height = 10`:

      iex> alias Macaw.Draw.Shape.Band
      iex> [rect] = Band.generate(Band.new(), [{50, 10}])
      iex> {rect.type, rect.attrs, rect.style}
      {:rect, %{x: 10, y: 0, width: 40, height: 10}, %{class: "band"}}

  `generate/2` answers one `:rect` element per datum in data order, `x` the lesser edge
  and `width` non-negative, its style `%{class: "band"}` plus `fill:` when the fill
  accessor answers a value. Coinciding edges give a zero-width rectangle; **a datum with an
  undefined coordinate is not emitted** (§1.1). `generate_path/2` folds the rectangles into
  one path, the fill playing no part. The fill is a function, an atom field, or a color
  value of macaw_layers.
  """

  alias Macaw.Draw.IR.{Element, Path}
  alias Macaw.Draw.Scale.Check
  alias Macaw.Draw.Shape.{Accessor, Annotation}

  defstruct x0: nil, x1: nil, y: 0, height: 10, fill: nil

  @type accessor :: (term() -> term()) | atom() | String.t() | number()
  @type t :: %__MODULE__{
          x0: (term() -> term()) | nil,
          x1: (term() -> term()) | nil,
          y: (term() -> term()) | number(),
          height: (term() -> term()) | number(),
          fill: (term() -> term()) | nil
        }
  @typedoc "A refusal: faults with their paths."
  @type error :: {:error, [Macaw.Layers.Fault.t()]}

  @doc "A band reading tuple elements 0 and 1 as its edges, `y = 0` and `height = 10`."
  @spec new() :: t()
  def new, do: %__MODULE__{x0: &Accessor.first/1, x1: &Accessor.second/1}

  for {key, what} <- [x0: "start edge", x1: "end edge", y: "top", height: "height"] do
    @doc "Sets the #{what} accessor, in pixels: a function, a field, or a number."
    @spec unquote(key)(t(), accessor()) :: t() | error
    def unquote(key)(%__MODULE__{} = band, accessor),
      do: Accessor.put(band, unquote(key), accessor)

    def unquote(key)(_band, _accessor), do: Check.bad(:band)
  end

  @doc "Sets the fill: a function, an atom field, or a color value; `nil` unsets it."
  @spec fill(t(), term()) :: t() | error
  def fill(%__MODULE__{} = band, fill), do: Accessor.put_styled(band, :fill, fill, :fill)
  def fill(_band, _fill), do: Check.bad(:band)

  @doc "One `:rect` element per drawn datum, in data order."
  @spec generate(t(), [term()]) :: [Element.t()] | error
  def generate(%__MODULE__{} = band, data) when is_list(data) do
    for d <- data, {x, y, w, h} <- [box(band, d)] do
      Element.rect(x, y, w, h, Annotation.fill_style(%{class: "band"}, band.fill, d))
    end
  end

  def generate(%__MODULE__{}, _data), do: {:error, [{[], {:type, :list}}]}
  def generate(_band, _data), do: Check.bad(:band)

  @doc "One `Macaw.Draw.IR.Path` of closed rectangles, in data order."
  @spec generate_path(t(), [term()]) :: Path.t() | error
  def generate_path(%__MODULE__{} = band, data) when is_list(data) do
    Path.from_commands(
      for d <- data,
          {x, y, w, h} <- [box(band, d)],
          command <- [{:M, x, y}, {:H, x + w}, {:V, y + h}, {:H, x}, :Z],
          do: command
    )
  end

  def generate_path(%__MODULE__{}, _data), do: {:error, [{[], {:type, :list}}]}
  def generate_path(_band, _data), do: Check.bad(:band)

  # {x, y, width, height} with the edges ordered, or nil when a coordinate is undefined.
  defp box(band, d) do
    case {Accessor.read(band.x0, d), Accessor.read(band.x1, d), Accessor.read(band.y, d),
          Accessor.read(band.height, d)} do
      {a, b, y, h} when is_number(a) and is_number(b) and is_number(y) and is_number(h) ->
        {min(a, b), y, abs(b - a), h}

      _undefined ->
        nil
    end
  end
end
