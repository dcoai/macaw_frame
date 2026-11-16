defmodule Macaw.Draw.Scale.Quantile do
  @moduledoc """
  A discretizing scale by sample quantiles: each range element stands for an equal share
  of the samples (spec/06 §11).

      scale = Macaw.Draw.Scale.Quantile.new() |> Macaw.Draw.Scale.Quantile.domain!([1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 100])
      scale = Macaw.Draw.Scale.Quantile.range(scale, ["Q1", "Q2", "Q3", "Q4"])
      Macaw.Draw.Scale.Quantile.quantiles(scale)
      #=> [3.5, 6.0, 8.5]

  The thresholds are derived, never set: the `i/n` quantiles of the sorted samples by
  linear interpolation, for `n` the range's length. `apply/2` answers the range element at
  the count of thresholds at or below the value, `nil` for a value that is no number.
  """

  @behaviour Macaw.Draw.Scale.Behaviour

  alias Macaw.Draw.Scale.Check

  defstruct domain: [], range: [], thresholds: []

  @type t :: %__MODULE__{domain: [number()], range: [term()], thresholds: [number()]}
  @typedoc "A refusal: faults with their paths."
  @type error :: {:error, [Macaw.Layers.Fault.t()]}

  @doc "A quantile scale with no samples and no range."
  @spec new() :: t()
  def new, do: %__MODULE__{}

  @doc """
  Sets the samples, numbers, sorted on entry: `{:ok, scale}`, or `{:error, faults}` with
  `{[i], {:type, :number}}` for an element that is not one.
  """
  @impl true
  @spec domain(t(), term()) :: {:ok, t()} | error
  def domain(%__MODULE__{} = scale, samples) when is_list(samples) do
    case Check.number_faults(samples, 0) do
      [] -> {:ok, recompute(%{scale | domain: Enum.sort(samples)})}
      faults -> {:error, faults}
    end
  end

  def domain(%__MODULE__{}, _samples), do: Check.bad(:list)
  def domain(_scale, _samples), do: Check.not_scale()

  @doc "`domain/2`, answering the scale or raising `Macaw.Draw.Error`."
  @spec domain!(t(), term()) :: t()
  def domain!(scale, samples) do
    case domain(scale, samples) do
      {:ok, scale} -> scale
      {:error, faults} -> raise Macaw.Draw.Error, reason: faults
    end
  end

  @doc "Sets the range, a list; answers the struct."
  @impl true
  @spec range(t(), [term()]) :: t() | error
  def range(%__MODULE__{} = scale, values) when is_list(values),
    do: recompute(%{scale | range: values})

  def range(%__MODULE__{}, _values), do: Check.bad(:list)
  def range(_scale, _values), do: Check.not_scale()

  @doc """
  The range element of the value's bucket: the count of thresholds at or below it.
  `nil` for an empty range or a value that is no number; the first element when there
  are no thresholds.
  """
  @impl true
  @spec apply(t(), term()) :: term() | error
  def apply(%__MODULE__{range: []}, _value), do: nil
  def apply(%__MODULE__{}, value) when not is_number(value), do: nil
  def apply(%__MODULE__{range: [first | _], thresholds: []}, _value), do: first

  def apply(%__MODULE__{range: range, thresholds: thresholds}, value)
      when is_list(range) and is_list(thresholds),
      do: Enum.at(range, bucket(value, thresholds, 0))

  def apply(%__MODULE__{}, _value), do: nil
  def apply(_scale, _value), do: Check.not_scale()

  @doc """
  The samples' extent of the bucket a range element stands for, `{lo, hi}`: the first
  sample or the threshold below, the last sample or the threshold above. `nil` for an
  empty domain or range, or an element not in the range.
  """
  @spec invert_extent(t(), term()) :: {number(), number()} | nil | error
  def invert_extent(%__MODULE__{domain: []}, _value), do: nil
  def invert_extent(%__MODULE__{range: []}, _value), do: nil

  def invert_extent(%__MODULE__{domain: domain, range: range, thresholds: thresholds}, value)
      when is_list(domain) and is_list(range) and is_list(thresholds) do
    case Enum.find_index(range, &(&1 == value)) do
      nil ->
        nil

      index ->
        lo = if index == 0, do: List.first(domain), else: Enum.at(thresholds, index - 1)

        hi =
          if index >= length(thresholds),
            do: List.last(domain),
            else: Enum.at(thresholds, index)

        {lo, hi}
    end
  end

  def invert_extent(_scale, _value), do: Check.not_scale()

  @doc "The `n − 1` interior quantiles, the thresholds."
  @spec quantiles(t()) :: [number()] | error
  def quantiles(%__MODULE__{thresholds: thresholds}), do: thresholds
  def quantiles(_scale), do: Check.not_scale()

  @doc "`nil`: a quantile scale maps many values to one bucket."
  @impl true
  @spec invert(t(), term()) :: nil | error
  def invert(%__MODULE__{}, _value), do: nil
  def invert(_scale, _value), do: Check.not_scale()

  @doc "`quantiles/1`; the count is ignored."
  @impl true
  @spec ticks(t(), number()) :: [number()] | error
  def ticks(%__MODULE__{thresholds: thresholds}, count) when is_number(count), do: thresholds
  def ticks(scale, count), do: Check.types([{scale, {:scale, __MODULE__}}, {count, :number}])

  @doc "Identity."
  @impl true
  @spec nice(t()) :: t() | error
  def nice(%__MODULE__{} = scale), do: scale
  def nice(_scale), do: Check.not_scale()

  @doc "Identity: a quantile scale has no padding."
  @impl true
  @spec padding(t(), number()) :: t() | error
  def padding(%__MODULE__{} = scale, padding) when is_number(padding), do: scale
  def padding(%__MODULE__{}, _padding), do: Check.bad(:number)
  def padding(_scale, _padding), do: Check.not_scale()

  @doc "`0`: a quantile scale has no bandwidth."
  @impl true
  @spec bandwidth(t()) :: 0 | error
  def bandwidth(%__MODULE__{}), do: 0
  def bandwidth(_scale), do: Check.not_scale()

  @doc "Identity: a quantile scale always maps into its range."
  @impl true
  @spec clamp(t(), boolean()) :: t() | error
  def clamp(%__MODULE__{} = scale, clamp?) when is_boolean(clamp?), do: scale
  def clamp(%__MODULE__{}, _clamp?), do: Check.bad(:boolean)
  def clamp(_scale, _clamp?), do: Check.not_scale()

  # The thresholds exist when both are non-empty and the range holds more than one element:
  # for i in 1..n-1, the i/n quantile of the sorted samples.
  defp recompute(%__MODULE__{domain: domain, range: range} = scale)
       when domain == [] or length(range) <= 1,
       do: %{scale | thresholds: []}

  defp recompute(%__MODULE__{domain: domain, range: range} = scale) do
    n = length(range)
    samples = List.to_tuple(domain)
    %{scale | thresholds: for(i <- 1..(n - 1)//1, do: quantile(samples, i / n))}
  end

  # Linear interpolation at the fractional index p · (len − 1).
  defp quantile(samples, p) do
    last = tuple_size(samples) - 1
    index = p * last
    lower = trunc(index)
    upper = min(lower + 1, last)
    a = elem(samples, lower)
    a + (index - lower) * (elem(samples, upper) - a)
  end

  defp bucket(_value, [], index), do: index
  defp bucket(value, [threshold | _rest], index) when value < threshold, do: index
  defp bucket(value, [_threshold | rest], index), do: bucket(value, rest, index + 1)
end
