defmodule Macaw.Draw.Units do
  @moduledoc """
  Lengths with screen units, and world lengths (spec/07 §23), copied from visualize's
  `Visualize.Units`.

  A length is `{n, unit}`, data stored and compared as a value; a bare number is user
  units, CSS pixels on every renderer. The **absolute** units convert at CSS's fixed
  ratios, 96 px = 1 in = 2.54 cm = 25.4 mm = 72 pt and 1 pc = 12 pt; the **relative** ones,
  `:em` and `:pct`, resolve against a font size and a box (`resolve/2`), never by `to_px/1`.

      iex> import Macaw.Draw.Units
      iex> to_px(pt(12))
      {:ok, 16.0}
      iex> resolve(em(1.5), %{em: 12})
      {:ok, 18.0}
      iex> to_px(em(1))
      {:error, [{[], {:relative, :em}}]}

  **World lengths** are a scene's ground, in meters (`:mm` … `:mi`, the international inch,
  foot, yard and mile); one reaches the screen only through a scale a scene declares.
  These are screen lengths, not data units: a field's unit is a UCUM code of `macaw_data`.
  A unit is an atom of the vocabulary or its string, read by spelling. Each refusable
  function has a `!` twin.
  """

  @typedoc "A screen unit."
  @type unit :: :px | :pt | :pc | :in | :cm | :mm | :em | :pct
  @typedoc "A length with its unit."
  @type t :: {number(), unit()}
  @typedoc "A world length unit."
  @type length_unit :: :mm | :cm | :m | :km | :in | :ft | :yd | :mi
  @typedoc "A refusal: faults with their paths."
  @type error :: {:error, [Macaw.Layers.Fault.t()]}

  @absolute [px: 1, pt: 4 / 3, pc: 16, in: 96, cm: 96 / 2.54, mm: 96 / 25.4]
  @px Map.new(@absolute)
  @relative [:em, :pct]
  @units Keyword.keys(@absolute) ++ @relative
  @lengths [mm: 0.001, cm: 0.01, m: 1, km: 1000, in: 0.0254, ft: 0.3048, yd: 0.9144, mi: 1609.344]
  @meters Map.new(@lengths)
  @spellings Map.new(@units ++ Keyword.keys(@lengths), &{Atom.to_string(&1), &1})

  for {name, unit, what} <- [
        {:px, :px, "a user unit, a CSS pixel"},
        {:pt, :pt, "a point, 1/72 of an inch"},
        {:pc, :pc, "a pica, 12 points"},
        {:inch, :in, "an inch, 96 user units (`in` is an Elixir operator)"},
        {:cm, :cm, "a centimeter"},
        {:mm, :mm, "a millimeter"},
        {:em, :em, "`n` times a font size, the one the context gives"},
        {:pct, :pct, "`n` percent of a box's length, the one the context gives"}
      ] do
    @doc "`{n, #{inspect(unit)}}`: #{what}."
    @spec unquote(name)(number()) :: t() | error
    def unquote(name)(n) when is_number(n), do: {n, unquote(unit)}
    def unquote(name)(_n), do: {:error, [{[], {:type, :number}}]}
  end

  @doc "The screen units, absolute then relative."
  @spec units() :: [unit(), ...]
  def units, do: @units

  @doc "The absolute screen units."
  @spec absolute_units() :: [unit(), ...]
  def absolute_units, do: Keyword.keys(@absolute)

  @doc "The world length units."
  @spec length_units() :: [length_unit(), ...]
  def length_units, do: Keyword.keys(@lengths)

  @doc "Whether a term is `{n, unit}` with `n` a number and `unit` of `units/0`."
  @spec unit?(term()) :: boolean()
  def unit?({n, unit}) when is_number(n), do: unit in @units
  def unit?(_term), do: false

  @doc """
  A number as it is, an absolute length in user units: `{:ok, number}`; an `em` or a `pct`
  is `{:error, [{[], {:relative, unit}}]}`, with nothing to be measured against here.
  """
  @spec to_px(number() | t()) :: {:ok, number()} | error
  def to_px(n) when is_number(n), do: {:ok, n}

  def to_px({n, unit}) when is_number(n) do
    case read(unit) do
      {:ok, unit} when is_map_key(@px, unit) -> {:ok, n * @px[unit] * 1.0}
      {:ok, unit} when unit in @relative -> {:error, [{[], {:relative, unit}}]}
      _unknown -> {:error, [{[], {:unknown, :unit, spelling(unit)}}]}
    end
  end

  def to_px(_value), do: {:error, [{[], {:type, :length}}]}

  @doc """
  `n` of one absolute unit in another: `{:ok, number}`, or
  `{:error, [{[i], {:unknown, :unit, u}}]}` for a unit at argument `i` that is none.
  """
  @spec convert(number(), unit(), unit()) :: {:ok, float()} | error
  def convert(n, from, to) when is_number(n) do
    case {absolute(from), absolute(to)} do
      {{:ok, f}, {:ok, t}} -> {:ok, n * @px[f] / @px[t]}
      {f, t} -> {:error, unknown([{f, from, 1}, {t, to, 2}])}
    end
  end

  def convert(_n, _from, _to), do: {:error, [{[], {:type, :number}}]}

  @doc """
  A length in user units against `%{em: font_size, box: length}`: a number as it is, an
  absolute length by `to_px/1`, an `em` against `em` and a `pct` against `box`;
  `{:error, [{[], {:no_measure, unit}}]}` when the context lacks the measure.
  """
  @spec resolve(number() | t(), map()) :: {:ok, number()} | error
  def resolve(value, context) when is_map(context) do
    case value do
      {n, unit} when is_number(n) ->
        case read(unit) do
          {:ok, :em} -> measure(n, Map.get(context, :em), :em, &(&1 * &2 * 1.0))
          {:ok, :pct} -> measure(n, Map.get(context, :box), :pct, &(&1 / 100 * &2))
          _other -> to_px(value)
        end

      other ->
        to_px(other)
    end
  end

  def resolve(_value, _context), do: {:error, [{[1], {:type, :map}}]}

  defp measure(n, by, _unit, fun) when is_number(by), do: {:ok, fun.(n, by)}
  defp measure(_n, _by, unit, _fun), do: {:error, [{[], {:no_measure, unit}}]}

  @doc "A world length in meters: `{:ok, number}`, or the unknown unit's fault."
  @spec to_meters(number(), length_unit()) :: {:ok, number()} | error
  def to_meters(n, unit) when is_number(n) do
    case world(unit) do
      {:ok, u} -> {:ok, n * @meters[u]}
      :error -> {:error, [{[1], {:unknown, :unit, spelling(unit)}}]}
    end
  end

  def to_meters(_n, _unit), do: {:error, [{[], {:type, :number}}]}

  @doc "A world length in another world unit: `{:ok, number}`, or the unknown units' faults."
  @spec convert_length(number(), length_unit(), length_unit()) :: {:ok, float()} | error
  def convert_length(n, from, to) when is_number(n) do
    case {world(from), world(to)} do
      {{:ok, f}, {:ok, t}} -> {:ok, n * @meters[f] / @meters[t]}
      {f, t} -> {:error, unknown([{f, from, 1}, {t, to, 2}])}
    end
  end

  def convert_length(_n, _from, _to), do: {:error, [{[], {:type, :number}}]}

  # -- the ! twins --------------------------------------------------------------------

  @doc "As `to_px/1`, the number itself, raising `Macaw.Draw.Error` with its faults."
  @spec to_px!(number() | t()) :: number()
  def to_px!(value) do
    case to_px(value) do
      {:ok, n} -> n
      {:error, faults} -> raise Macaw.Draw.Error, reason: faults
    end
  end

  @doc "As `convert/3`, the number itself, raising `Macaw.Draw.Error` with its faults."
  @spec convert!(number(), unit(), unit()) :: float()
  def convert!(n, from, to) do
    case convert(n, from, to) do
      {:ok, n} -> n
      {:error, faults} -> raise Macaw.Draw.Error, reason: faults
    end
  end

  @doc "As `resolve/2`, the number itself, raising `Macaw.Draw.Error` with its faults."
  @spec resolve!(number() | t(), map()) :: number()
  def resolve!(value, context) do
    case resolve(value, context) do
      {:ok, n} -> n
      {:error, faults} -> raise Macaw.Draw.Error, reason: faults
    end
  end

  @doc "As `to_meters/2`, the number itself, raising `Macaw.Draw.Error` with its faults."
  @spec to_meters!(number(), length_unit()) :: number()
  def to_meters!(n, unit) do
    case to_meters(n, unit) do
      {:ok, m} -> m
      {:error, faults} -> raise Macaw.Draw.Error, reason: faults
    end
  end

  @doc "As `convert_length/3`, the number itself, raising `Macaw.Draw.Error` with its faults."
  @spec convert_length!(number(), length_unit(), length_unit()) :: float()
  def convert_length!(n, from, to) do
    case convert_length(n, from, to) do
      {:ok, m} -> m
      {:error, faults} -> raise Macaw.Draw.Error, reason: faults
    end
  end

  # -- reading -------------------------------------------------------------------------

  defp read(unit) when is_atom(unit), do: {:ok, unit}
  defp read(unit) when is_binary(unit), do: Map.fetch(@spellings, unit)
  defp read(_unit), do: :error

  defp absolute(unit) do
    case read(unit) do
      {:ok, u} when is_map_key(@px, u) -> {:ok, u}
      _other -> :error
    end
  end

  defp world(unit) do
    case read(unit) do
      {:ok, u} when is_map_key(@meters, u) -> {:ok, u}
      _other -> :error
    end
  end

  defp unknown(units), do: for({:error, u, i} <- units, do: {[i], {:unknown, :unit, spelling(u)}})

  defp spelling(unit) when is_atom(unit), do: Atom.to_string(unit)
  defp spelling(unit) when is_binary(unit), do: unit
  defp spelling(unit), do: inspect(unit)
end
