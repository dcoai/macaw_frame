defmodule Macaw.Draw.Scale.Threshold do
  @moduledoc """
  A discretizing scale by explicit thresholds (spec/06 §13): `n` thresholds divide the
  numbers into `n + 1` buckets, one per range element.

      scale = Macaw.Draw.Scale.Threshold.new() |> Macaw.Draw.Scale.Threshold.domain!([60, 70, 80, 90])
      scale = Macaw.Draw.Scale.Threshold.range(scale, ["F", "D", "C", "B", "A"])
      Macaw.Draw.Scale.Threshold.apply(scale, 75)
      #=> "C"

  A value equal to a threshold falls in the upper bucket. A range shorter than the
  thresholds plus one answers `nil` for the highest buckets.
  """

  @behaviour Macaw.Draw.Scale.Behaviour

  alias Macaw.Draw.Scale.Check

  defstruct domain: [], range: []

  @type t :: %__MODULE__{domain: [number()], range: [term()]}
  @typedoc "A refusal: faults with their paths."
  @type error :: {:error, [Macaw.Layers.Fault.t()]}

  @doc "A threshold scale with no thresholds and no range."
  @spec new() :: t()
  def new, do: %__MODULE__{}

  @doc """
  Sets the thresholds, numbers, sorted on entry: `{:ok, scale}`, or `{:error, faults}`
  with `{[i], {:type, :number}}` for an element that is not one.
  """
  @impl true
  @spec domain(t(), term()) :: {:ok, t()} | error
  def domain(%__MODULE__{} = scale, thresholds) when is_list(thresholds) do
    case Check.number_faults(thresholds, 0) do
      [] -> {:ok, %{scale | domain: Enum.sort(thresholds)}}
      faults -> {:error, faults}
    end
  end

  def domain(%__MODULE__{}, _thresholds), do: Check.bad(:list)
  def domain(_scale, _thresholds), do: Check.not_scale()

  @doc "`domain/2`, answering the scale or raising `Macaw.Draw.Error`."
  @spec domain!(t(), term()) :: t()
  def domain!(scale, thresholds) do
    case domain(scale, thresholds) do
      {:ok, scale} -> scale
      {:error, faults} -> raise Macaw.Draw.Error, reason: faults
    end
  end

  @doc "Sets the range, a list, unchecked; answers the struct."
  @impl true
  @spec range(t(), [term()]) :: t() | error
  def range(%__MODULE__{} = scale, values) when is_list(values), do: %{scale | range: values}
  def range(%__MODULE__{}, _values), do: Check.bad(:list)
  def range(_scale, _values), do: Check.not_scale()

  @doc """
  The range element at `k`, the number of thresholds at or below the value, found by
  binary search; `nil` for an empty range, a value that is no number, or a bucket past
  the range's end.
  """
  @impl true
  @spec apply(t(), term()) :: term() | error
  def apply(%__MODULE__{range: []}, _value), do: nil

  def apply(%__MODULE__{domain: thresholds, range: range}, value)
      when is_number(value) and is_list(thresholds) and is_list(range) do
    sorted = List.to_tuple(thresholds)
    Enum.at(range, search(sorted, value, 0, tuple_size(sorted)))
  end

  def apply(%__MODULE__{}, _value), do: nil
  def apply(_scale, _value), do: Check.not_scale()

  @doc """
  The bounds of the bucket a range element stands for: `{:neg_infinity, t_0}` for the
  first (`{:neg_infinity, :infinity}` with no thresholds), `{t_last, :infinity}` for the
  last, `{t_(k−1), t_k}` between; `nil` for an empty range or an element not in it.
  """
  @spec invert_extent(t(), term()) ::
          {number() | :neg_infinity, number() | :infinity} | nil | error
  def invert_extent(%__MODULE__{range: []}, _value), do: nil

  def invert_extent(%__MODULE__{domain: thresholds, range: range}, value)
      when is_list(thresholds) and is_list(range) do
    last = length(range) - 1

    case Enum.find_index(range, &(&1 == value)) do
      nil -> nil
      0 -> {:neg_infinity, List.first(thresholds) || :infinity}
      ^last -> {Enum.at(thresholds, last - 1), :infinity}
      k -> {Enum.at(thresholds, k - 1), Enum.at(thresholds, k)}
    end
  end

  def invert_extent(_scale, _value), do: Check.not_scale()

  @doc "The thresholds, the domain."
  @spec thresholds(t()) :: [number()] | error
  def thresholds(%__MODULE__{domain: thresholds}), do: thresholds
  def thresholds(_scale), do: Check.not_scale()

  @doc """
  The scale with `n` thresholds taken from data (spec/06 §13.2): the de-duplicated sorted
  values at indices `⌊i · len / (n + 1)⌋`, capped at `len − 1`, for `i` in `1 … n`; `[]` for
  empty data. `n` at or below zero is read as 1; the range is untouched. `{:ok, scale}`,
  or `{:error, faults}` with `{[i], {:type, :number}}` for a datum that is no number.
  """
  @spec copy_with_domain(t(), term(), term()) :: {:ok, t()} | error
  def copy_with_domain(%__MODULE__{} = scale, data, n) when is_list(data) and is_number(n) do
    case Check.number_faults(data, 0) do
      [] ->
        n = max(1, trunc(Check.count(n)))
        sorted = data |> Enum.sort() |> List.to_tuple()
        len = tuple_size(sorted)

        thresholds =
          if len == 0,
            do: [],
            else:
              Enum.uniq(for i <- 1..n, do: elem(sorted, min(trunc(i * len / (n + 1)), len - 1)))

        {:ok, %{scale | domain: thresholds}}

      faults ->
        {:error, faults}
    end
  end

  def copy_with_domain(scale, data, n),
    do: Check.types([{scale, {:scale, __MODULE__}}, {data, :list}, {n, :number}])

  @doc "`copy_with_domain/3`, answering the scale or raising `Macaw.Draw.Error`."
  @spec copy_with_domain!(t(), term(), term()) :: t()
  def copy_with_domain!(scale, data, n) do
    case copy_with_domain(scale, data, n) do
      {:ok, scale} -> scale
      {:error, faults} -> raise Macaw.Draw.Error, reason: faults
    end
  end

  @doc "`nil`: a threshold scale maps many values to one bucket."
  @impl true
  @spec invert(t(), term()) :: nil | error
  def invert(%__MODULE__{}, _value), do: nil
  def invert(_scale, _value), do: Check.not_scale()

  @doc "The thresholds; the count is ignored."
  @impl true
  @spec ticks(t(), number()) :: [number()] | error
  def ticks(%__MODULE__{domain: thresholds}, count) when is_number(count), do: thresholds
  def ticks(scale, count), do: Check.types([{scale, {:scale, __MODULE__}}, {count, :number}])

  @doc "Identity."
  @impl true
  @spec nice(t()) :: t() | error
  def nice(%__MODULE__{} = scale), do: scale
  def nice(_scale), do: Check.not_scale()

  @doc "Identity: a threshold scale has no padding."
  @impl true
  @spec padding(t(), number()) :: t() | error
  def padding(%__MODULE__{} = scale, padding) when is_number(padding), do: scale
  def padding(%__MODULE__{}, _padding), do: Check.bad(:number)
  def padding(_scale, _padding), do: Check.not_scale()

  @doc "`0`: a threshold scale has no bandwidth."
  @impl true
  @spec bandwidth(t()) :: 0 | error
  def bandwidth(%__MODULE__{}), do: 0
  def bandwidth(_scale), do: Check.not_scale()

  @doc "Identity: a threshold scale always maps into its range."
  @impl true
  @spec clamp(t(), boolean()) :: t() | error
  def clamp(%__MODULE__{} = scale, clamp?) when is_boolean(clamp?), do: scale
  def clamp(%__MODULE__{}, _clamp?), do: Check.bad(:boolean)
  def clamp(_scale, _clamp?), do: Check.not_scale()

  # The number of thresholds at or below `value`: a value equal to one falls upper.
  defp search(_sorted, _value, lo, hi) when lo >= hi, do: lo

  defp search(sorted, value, lo, hi) do
    mid = div(lo + hi, 2)

    if value < elem(sorted, mid),
      do: search(sorted, value, lo, mid),
      else: search(sorted, value, mid + 1, hi)
  end
end
