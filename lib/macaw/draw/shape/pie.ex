defmodule Macaw.Draw.Shape.Pie do
  @moduledoc """
  The angles of a pie, as data (spec/07 §7), copied from visualize's
  `Visualize.Shape.Pie`. It draws nothing: `generate/2` answers one arc datum per datum,
  in data order, that `Macaw.Draw.Shape.Arc` consumes directly.

      iex> alias Macaw.Draw.Shape.Pie
      iex> [a, b] = Pie.generate(Pie.new(), [1, 3])
      iex> {a.end_angle, b.start_angle, b.value}
      {1.5707963267948966, 1.5707963267948966, 3}

  An arc datum is `%{data: d, value: v, index: i, start_angle: a, end_angle: b,
  pad_angle: p}`: `v = max(0, value.(d))` (a value that is not a number read as `0`), the
  span `da = clamp(end − start, −2π, 2π)` shared out as `k = (da − n·pad) / Σv` per unit
  (`0` when the total is not positive), the pad after each positive value only. Sorting
  (`sort/2` on the data, `sort_values/2` on the values) changes the angles, never the
  order of the answer.

  `start_angle`, `end_angle` and `pad_angle` are numbers or 1-arity functions of the whole
  data list, evaluated once per `generate/2`; one answering no number is
  `{[key], {:type, :number}}`.
  """

  alias Macaw.Draw.Scale.Check
  alias Macaw.Draw.Shape.Accessor
  alias Macaw.Layers.Names

  @tau 2 * :math.pi()

  defstruct value: nil, sort: nil, sort_values: nil, start_angle: 0, end_angle: @tau, pad_angle: 0

  @type comparator :: (term(), term() -> boolean())
  @type angle :: number() | ([term()] -> number())
  @type t :: %__MODULE__{
          value: (term() -> term()) | nil,
          sort: comparator() | nil,
          sort_values: comparator() | nil,
          start_angle: angle(),
          end_angle: angle(),
          pad_angle: angle()
        }
  @type arc_datum :: %{
          data: term(),
          value: number(),
          index: non_neg_integer(),
          start_angle: number(),
          end_angle: number(),
          pad_angle: number()
        }
  @typedoc "A refusal: faults with their paths."
  @type error :: {:error, [Macaw.Layers.Fault.t()]}

  @doc """
  A pie whose value is the datum itself when a number, its `:value` field (by spelling)
  when a map, `0` when that is absent or `nil`, and `0` otherwise.
  """
  @spec new() :: t()
  def new, do: %__MODULE__{value: &__MODULE__.default_value/1}

  @doc false
  @spec default_value(term()) :: term()
  def default_value(d) when is_number(d), do: d
  def default_value(d) when is_map(d), do: field_or_zero(d, :value)
  def default_value(_d), do: 0

  @doc "Sets the value accessor: a function, a field (`0` when absent), or a number."
  @spec value(t(), term()) :: t() | error
  def value(%__MODULE__{} = pie, fun) when is_function(fun, 1), do: %{pie | value: fun}
  def value(%__MODULE__{} = pie, n) when is_number(n), do: %{pie | value: fn _d -> n end}

  def value(%__MODULE__{} = pie, field)
      when (is_atom(field) and field != nil) or is_binary(field),
      do: %{pie | value: &field_or_zero(&1, field)}

  def value(%__MODULE__{}, _accessor), do: {:error, [{[], {:type, :accessor}}]}
  def value(_pie, _accessor), do: Check.bad(:pie)

  @doc "Sets the comparator on data, a 2-arity function, and clears `sort_values`; `nil` unsets."
  @spec sort(t(), comparator() | nil) :: t() | error
  def sort(%__MODULE__{} = pie, comparator) when is_function(comparator, 2) or is_nil(comparator),
    do: %{pie | sort: comparator, sort_values: nil}

  def sort(%__MODULE__{}, _comparator), do: {:error, [{[], {:type, :comparator}}]}
  def sort(_pie, _comparator), do: Check.bad(:pie)

  @doc "Sets the comparator on values, a 2-arity function, and clears `sort`; `nil` unsets."
  @spec sort_values(t(), comparator() | nil) :: t() | error
  def sort_values(%__MODULE__{} = pie, comparator)
      when is_function(comparator, 2) or is_nil(comparator),
      do: %{pie | sort_values: comparator, sort: nil}

  def sort_values(%__MODULE__{}, _comparator), do: {:error, [{[], {:type, :comparator}}]}
  def sort_values(_pie, _comparator), do: Check.bad(:pie)

  for key <- [:start_angle, :end_angle, :pad_angle] do
    @doc "Sets `#{key}`: radians, or a 1-arity function of the whole data list."
    @spec unquote(key)(t(), angle()) :: t() | error
    def unquote(key)(%__MODULE__{} = pie, angle) when is_number(angle) or is_function(angle, 1),
      do: Map.put(pie, unquote(key), angle)

    def unquote(key)(%__MODULE__{}, _angle), do: {:error, [{[], {:type, :angle}}]}
    def unquote(key)(_pie, _angle), do: Check.bad(:pie)
  end

  @doc "The arc data (§7): `[]` for empty data, else one map per datum in data order."
  @spec generate(t(), [term()]) :: [arc_datum()] | error
  def generate(%__MODULE__{}, []), do: []

  def generate(%__MODULE__{} = pie, data) when is_list(data) do
    with {:ok, a0} <- angle(pie, :start_angle, data),
         {:ok, a1} <- angle(pie, :end_angle, data),
         {:ok, pad} <- angle(pie, :pad_angle, data) do
      arcs(pie, data, a0, a1, pad)
    end
  end

  def generate(%__MODULE__{}, _data), do: {:error, [{[], {:type, :list}}]}
  def generate(_pie, _data), do: Check.bad(:pie)

  defp arcs(pie, data, a0, a1, pad) do
    n = length(data)

    items =
      data
      |> Enum.with_index()
      |> Enum.map(fn {d, i} ->
        %{data: d, value: max(0, Accessor.read(pie.value, d) || 0), index: i}
      end)

    sorted =
      cond do
        pie.sort != nil ->
          Enum.sort(items, fn a, b -> pie.sort.(a.data, b.data) end)

        pie.sort_values != nil ->
          Enum.sort(items, fn a, b -> pie.sort_values.(a.value, b.value) end)

        true ->
          items
      end

    total = Enum.reduce(sorted, 0, &(&1.value + &2))
    da = min(@tau, max(-@tau, a1 - a0))
    k = if total > 0, do: (da - n * pad) / total, else: 0

    {arcs, _angle} =
      Enum.map_reduce(sorted, a0, fn item, angle ->
        arc_pad = if item.value > 0, do: pad, else: 0
        span = item.value * k
        arc = Map.merge(item, %{start_angle: angle, end_angle: angle + span, pad_angle: arc_pad})
        {arc, angle + span + arc_pad}
      end)

    if sorted == items, do: arcs, else: Enum.sort_by(arcs, & &1.index)
  end

  defp angle(pie, key, data) do
    case Map.fetch!(pie, key) do
      a when is_number(a) ->
        {:ok, a}

      fun when is_function(fun, 1) ->
        case fun.(data) do
          a when is_number(a) -> {:ok, a}
          _other -> {:error, [{[key], {:type, :number}}]}
        end

      _other ->
        {:error, [{[key], {:type, :number}}]}
    end
  end

  # A field of either spelling; absent or `nil` is a zero-size slice (§1.1).
  defp field_or_zero(d, field) when is_map(d) do
    case Names.fetch(d, field) do
      {:ok, v} when v != nil -> v
      _absent -> 0
    end
  end

  defp field_or_zero(_d, _field), do: 0
end
