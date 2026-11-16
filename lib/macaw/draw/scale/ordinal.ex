defmodule Macaw.Draw.Scale.Ordinal do
  @moduledoc """
  A discrete scale, a category to a range element (spec/06 §9).

  `apply/2` finds the first domain element equal (`==`) to the value, else the first of
  the same spelling (`Macaw.Layers.Names.same?/2`: `:ok` and `"ok"` are one category), and
  answers the range element at its index, the range cycling when the domain is longer. A
  value the domain lacks answers `unknown`, `nil` by default; the domain is never extended
  implicitly.

  The lookup is a map built once by `domain/2`: each category's first index keyed by the
  category (an integral float keyed as its integer, as `==` equates them), and a second
  keyed by its spelling, so `apply/2` costs two map reads at most whatever the domain's
  length. `inspect/1` leaves the derived maps out.
  """

  @behaviour Macaw.Draw.Scale.Behaviour

  alias Macaw.Draw.Scale.Check
  alias Macaw.Layers.Names

  @derive {Inspect, except: [:index, :spelled, :values]}
  defstruct domain: [], range: [], unknown: nil, index: %{}, spelled: %{}, values: {}

  @type t :: %__MODULE__{
          domain: [term()],
          range: [term()],
          unknown: term(),
          index: %{optional(term()) => non_neg_integer()},
          spelled: %{optional(term()) => non_neg_integer()},
          values: tuple()
        }
  @typedoc "A refusal: faults with their paths."
  @type error :: {:error, [Macaw.Layers.Fault.t()]}

  @doc "An ordinal scale with no domain and no range."
  @spec new() :: t()
  def new, do: %__MODULE__{}

  @doc "Sets the domain, a list of any terms; answers the struct."
  @impl true
  @spec domain(t(), [term()]) :: t() | error
  def domain(%__MODULE__{} = scale, categories) when is_list(categories) do
    indexed = Enum.with_index(categories)

    index =
      Enum.reduce(indexed, %{}, fn {c, i}, acc -> Map.put_new(acc, key(c), i) end)

    spelled =
      Enum.reduce(indexed, %{}, fn {c, i}, acc -> Map.put_new(acc, Names.category(c), i) end)

    %{scale | domain: categories, index: index, spelled: spelled}
  end

  def domain(%__MODULE__{}, _categories), do: Check.bad(:list)
  def domain(_scale, _categories), do: Check.not_scale()

  @doc "Sets the range, a list; answers the struct."
  @impl true
  @spec range(t(), [term()]) :: t() | error
  def range(%__MODULE__{} = scale, values) when is_list(values),
    do: %{scale | range: values, values: List.to_tuple(values)}

  def range(%__MODULE__{}, _values), do: Check.bad(:list)
  def range(_scale, _values), do: Check.not_scale()

  @doc "Sets the value for a category the domain lacks (default `nil`); answers the struct."
  @spec unknown(t(), term()) :: t() | error
  def unknown(%__MODULE__{} = scale, value), do: %{scale | unknown: value}
  def unknown(_scale, _value), do: Check.not_scale()

  @doc """
  The range element of a category, the range cycling; `unknown` for a category the domain
  lacks or an empty range.
  """
  @impl true
  @spec apply(t(), term()) :: term() | error
  def apply(%__MODULE__{values: values, unknown: unknown}, _value) when tuple_size(values) == 0,
    do: unknown

  def apply(%__MODULE__{index: index, spelled: spelled, values: values, unknown: unknown}, value)
      when is_map(index) and is_map(spelled) and is_tuple(values) do
    case Map.fetch(index, key(value)) do
      {:ok, i} ->
        elem(values, rem(i, tuple_size(values)))

      :error ->
        case Map.fetch(spelled, Names.category(value)) do
          {:ok, i} -> elem(values, rem(i, tuple_size(values)))
          :error -> unknown
        end
    end
  end

  def apply(%__MODULE__{unknown: unknown}, _value), do: unknown
  def apply(_scale, _value), do: Check.not_scale()

  @doc "`nil`: an ordinal scale is not invertible."
  @impl true
  @spec invert(t(), term()) :: nil | error
  def invert(%__MODULE__{}, _value), do: nil
  def invert(_scale, _value), do: Check.not_scale()

  @doc "The domain; the count is ignored."
  @impl true
  @spec ticks(t(), number()) :: [term()] | error
  def ticks(%__MODULE__{domain: domain}, count) when is_number(count), do: domain
  def ticks(scale, count), do: Check.types([{scale, {:scale, __MODULE__}}, {count, :number}])

  @doc "Identity."
  @impl true
  @spec nice(t()) :: t() | error
  def nice(%__MODULE__{} = scale), do: scale
  def nice(_scale), do: Check.not_scale()

  @doc "Identity: an ordinal scale never extrapolates."
  @impl true
  @spec clamp(t(), boolean()) :: t() | error
  def clamp(%__MODULE__{} = scale, clamp?) when is_boolean(clamp?), do: scale
  def clamp(%__MODULE__{}, _clamp?), do: Check.bad(:boolean)
  def clamp(_scale, _clamp?), do: Check.not_scale()

  @doc "Identity: an ordinal scale has no padding."
  @impl true
  @spec padding(t(), number()) :: t() | error
  def padding(%__MODULE__{} = scale, padding) when is_number(padding), do: scale
  def padding(%__MODULE__{}, _padding), do: Check.bad(:number)
  def padding(_scale, _padding), do: Check.not_scale()

  @doc "`0`: an ordinal scale has no bandwidth."
  @impl true
  @spec bandwidth(t()) :: 0 | error
  def bandwidth(%__MODULE__{}), do: 0
  def bandwidth(_scale), do: Check.not_scale()

  # A category as a map key matches as `==` does: an integral float is its integer.
  defp key(value) when is_float(value) and value == trunc(value), do: trunc(value)
  defp key(value), do: value
end
