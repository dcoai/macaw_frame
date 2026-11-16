defmodule Macaw.Draw.Shape.Symbol do
  @moduledoc """
  A point symbol of a given area (spec/07 §9), copied from visualize's
  `Visualize.Shape.Symbol`.

  `type` is a symbol type, read by spelling (an atom or its string), or a 1-arity
  function of the datum answering one; `size` is a number in **square user units** or a
  1-arity function answering one. Every path is about the origin.

      iex> alias Macaw.Draw.Shape.Symbol
      iex> {:ok, square} = Symbol.type(Symbol.new(), "square")
      iex> square |> Symbol.size(16) |> Symbol.generate()
      "M-2,-2L2,-2L2,2L-2,2Z"

  Only `:circle` and `:square` have area exactly `size`; the others are sized so their
  bounding area is about it. `type/2` refuses a name none of `types/0` spells as
  `{[], {:unknown, :symbol, spelling}}`; a function type answering an unknown name, and a
  size that is not a non-negative number, draw the empty path for that datum.
  """

  alias Macaw.Draw.IR.Path
  alias Macaw.Draw.Scale.Check

  @sqrt3 :math.sqrt(3)
  @tau 2 * :math.pi()
  @types [:circle, :cross, :diamond, :square, :star, :triangle, :wye]
  @names Map.new(@types, &{Atom.to_string(&1), &1})

  defstruct type: :circle, size: 64

  @type symbol_type :: :circle | :cross | :diamond | :square | :star | :triangle | :wye
  @type t :: %__MODULE__{
          type: symbol_type() | (term() -> term()),
          size: number() | (term() -> term())
        }
  @typedoc "A refusal: faults with their paths."
  @type error :: {:error, [Macaw.Layers.Fault.t()]}

  @doc "A `:circle` of size 64."
  @spec new() :: t()
  def new, do: %__MODULE__{}

  @doc "The seven symbol types."
  @spec types() :: [symbol_type()]
  def types, do: @types

  @doc "Sets the type: a name read by spelling, or a function: `{:ok, symbol}` or `{:error, faults}`."
  @spec type(t(), term()) :: {:ok, t()} | error
  def type(%__MODULE__{} = symbol, fun) when is_function(fun, 1), do: {:ok, %{symbol | type: fun}}

  def type(%__MODULE__{} = symbol, name) do
    case name(name) do
      {:ok, type} -> {:ok, %{symbol | type: type}}
      :error -> {:error, [{[], {:unknown, :symbol, spelling(name)}}]}
    end
  end

  def type(_symbol, _type), do: Check.bad(:symbol)

  @doc "As `type/2`, the symbol itself, raising `Macaw.Draw.Error` with its faults."
  @spec type!(t(), term()) :: t()
  def type!(symbol, type) do
    case type(symbol, type) do
      {:ok, symbol} -> symbol
      {:error, faults} -> raise Macaw.Draw.Error, reason: faults
    end
  end

  @doc "Sets the size, an area in square user units, or a function of the datum."
  @spec size(t(), number() | (term() -> term())) :: t() | error
  def size(%__MODULE__{} = symbol, size) when is_number(size) or is_function(size, 1),
    do: %{symbol | size: size}

  def size(%__MODULE__{}, _size), do: {:error, [{[], {:type, :size}}]}
  def size(_symbol, _size), do: Check.bad(:symbol)

  @doc "The path data with `nil` as the datum."
  @spec generate(t()) :: String.t() | error
  def generate(symbol), do: generate(symbol, nil)

  @doc "The SVG path data of a datum's symbol."
  @spec generate(t(), term()) :: String.t() | error
  def generate(symbol, datum) do
    with %Path{} = path <- generate_path(symbol, datum), do: Path.to_string(path)
  end

  @doc "The `Macaw.Draw.IR.Path` of a datum's symbol (§9)."
  @spec generate_path(t(), term()) :: Path.t() | error
  def generate_path(%__MODULE__{type: type, size: size}, datum) do
    with {:ok, type} <- name(value(type, datum)),
         size when is_number(size) and size >= 0 <- value(size, datum) do
      Path.from_commands(path(type, size))
    else
      _undrawn -> Path.new()
    end
  end

  def generate_path(_symbol, _datum), do: Check.bad(:symbol)

  defp value(fun, datum) when is_function(fun, 1), do: fun.(datum)
  defp value(value, _datum), do: value

  defp name(type) when type in @types, do: {:ok, type}
  defp name(type) when is_binary(type), do: Map.fetch(@names, type)
  defp name(_type), do: :error

  defp spelling(name) when is_atom(name), do: Atom.to_string(name)
  defp spelling(name) when is_binary(name), do: name
  defp spelling(name), do: inspect(name)

  # Circle: area = π r², so r = √(s / π).
  defp path(:circle, size) do
    r = :math.sqrt(size / :math.pi())
    [{:M, r, 0}, {:A, r, r, 0, 1, 1, -r, 0}, {:A, r, r, 0, 1, 1, r, 0}, :Z]
  end

  # A plus sign of arm width 2r and extent ±3r.
  defp path(:cross, size) do
    r = :math.sqrt(size / 5) / 2

    polygon([
      {-3 * r, -r},
      {-3 * r, r},
      {-r, r},
      {-r, 3 * r},
      {r, 3 * r},
      {r, r},
      {3 * r, r},
      {3 * r, -r},
      {r, -r},
      {r, -3 * r},
      {-r, -3 * r},
      {-r, -r}
    ])
  end

  defp path(:diamond, size) do
    r = :math.sqrt(size / (2 * @sqrt3))
    h = r * @sqrt3
    polygon([{0, -h}, {r, 0}, {0, h}, {-r, 0}])
  end

  defp path(:square, size) do
    r = :math.sqrt(size) / 2
    polygon([{-r, -r}, {r, -r}, {r, r}, {-r, r}])
  end

  # Five points: ten vertices alternating radii from −π/2.
  defp path(:star, size) do
    r_outer = :math.sqrt(size * 0.6)
    r_inner = r_outer * 0.4

    polygon(
      for i <- 0..9 do
        angle = i * @tau / 10 - :math.pi() / 2
        r = if rem(i, 2) == 0, do: r_outer, else: r_inner
        {r * :math.cos(angle), r * :math.sin(angle)}
      end
    )
  end

  # Equilateral, pointing up.
  defp path(:triangle, size) do
    h = :math.sqrt(size / @sqrt3)
    w = h * @sqrt3 / 2
    polygon([{0, -h * 2 / 3}, {w, h / 3}, {-w, h / 3}])
  end

  # A three-armed Y.
  defp path(:wye, size) do
    r = :math.sqrt(size / 4)
    c = r * :math.cos(@tau / 12)
    s = r * :math.sin(@tau / 12)

    polygon([
      {0, -r},
      {s, -c},
      {c + s, -c},
      {c, 0},
      {c + s, c},
      {s, c},
      {0, r},
      {-s, c},
      {-c - s, c},
      {-c, 0},
      {-c - s, -c},
      {-s, -c}
    ])
  end

  defp polygon([{x0, y0} | rest]),
    do: [{:M, x0, y0} | for({x, y} <- rest, do: {:L, x, y})] ++ [:Z]
end
