defmodule Macaw.Draw.Scale.Quantize do
  @moduledoc """
  A discretizing scale by uniform buckets: the domain divided into as many equal segments
  as the range has elements (spec/06 §12).

      scale = Macaw.Draw.Scale.Quantize.new() |> Macaw.Draw.Scale.Quantize.domain!([0, 100])
      scale = Macaw.Draw.Scale.Quantize.range(scale, [:low, :mid, :high, :top])
      Macaw.Draw.Scale.Quantize.apply(scale, 60)
      #=> :high

  `apply/2` always clamps: a value outside the domain maps to the first or last element.
  """

  @behaviour Macaw.Draw.Scale.Behaviour

  alias Macaw.Draw.Scale.Check

  defstruct domain: [0, 1], range: []

  @type t :: %__MODULE__{domain: [number()], range: [term()]}
  @typedoc "A refusal: faults with their paths."
  @type error :: {:error, [Macaw.Layers.Fault.t()]}

  @doc "A quantize scale over `[0, 1]` with no range."
  @spec new() :: t()
  def new, do: %__MODULE__{}

  @doc "Sets the domain, two numbers as a list or a tuple, stored as a list."
  @impl true
  @spec domain(t(), term()) :: {:ok, t()} | error
  def domain(%__MODULE__{} = scale, domain) do
    with {:ok, pair} <- Check.pair(domain, true), do: {:ok, %{scale | domain: pair}}
  end

  def domain(_scale, _domain), do: Check.not_scale()

  @doc "`domain/2`, answering the scale or raising `Macaw.Draw.Error`."
  @spec domain!(t(), term()) :: t()
  def domain!(scale, domain) do
    case domain(scale, domain) do
      {:ok, scale} -> scale
      {:error, faults} -> raise Macaw.Draw.Error, reason: faults
    end
  end

  @doc "Sets the range, a list; answers the struct."
  @impl true
  @spec range(t(), [term()]) :: t() | error
  def range(%__MODULE__{} = scale, values) when is_list(values), do: %{scale | range: values}
  def range(%__MODULE__{}, _values), do: Check.bad(:list)
  def range(_scale, _values), do: Check.not_scale()

  @doc """
  The range element of the value's bucket, `min(⌊t · n⌋, n − 1)` for `t` its clamped
  position in the domain (`0` in a collapsed one); `nil` for an empty range or a value
  that is no number.
  """
  @impl true
  @spec apply(t(), term()) :: term() | error
  def apply(%__MODULE__{range: []}, _value), do: nil

  def apply(%__MODULE__{domain: [d0, d1], range: range}, value)
      when is_number(value) and is_number(d0) and is_number(d1) and is_list(range) do
    n = length(range)
    t = if d1 == d0, do: 0, else: Check.clamp((value - d0) / (d1 - d0), 0, 1)
    Enum.at(range, min(trunc(t * n), n - 1))
  end

  def apply(%__MODULE__{}, _value), do: nil
  def apply(_scale, _value), do: Check.not_scale()

  @doc """
  The sub-interval of the domain a range element stands for,
  `{d0 + k·step, d0 + (k+1)·step}`; `nil` for an empty range or an element not in it.
  """
  @spec invert_extent(t(), term()) :: {number(), number()} | nil | error
  def invert_extent(%__MODULE__{range: []}, _value), do: nil

  def invert_extent(%__MODULE__{domain: [d0, d1], range: range}, value)
      when is_number(d0) and is_number(d1) and is_list(range) do
    case Enum.find_index(range, &(&1 == value)) do
      nil ->
        nil

      k ->
        step = (d1 - d0) / length(range)
        {d0 + k * step, d0 + (k + 1) * step}
    end
  end

  def invert_extent(_scale, _value), do: Check.not_scale()

  @doc "The `n − 1` interior boundaries; `[]` for fewer than two range elements."
  @spec thresholds(t()) :: [number()] | error
  def thresholds(%__MODULE__{domain: [d0, d1], range: range})
      when is_number(d0) and is_number(d1) and is_list(range) do
    n = length(range)

    if n < 2 do
      []
    else
      step = (d1 - d0) / n
      for k <- 1..(n - 1)//1, do: d0 + k * step
    end
  end

  def thresholds(_scale), do: Check.not_scale()

  @doc "The number of buckets, the range's length."
  @spec bucket_count(t()) :: non_neg_integer() | error
  def bucket_count(%__MODULE__{range: range}) when is_list(range), do: length(range)
  def bucket_count(_scale), do: Check.not_scale()

  @doc "`nil`: a quantize scale maps many values to one bucket."
  @impl true
  @spec invert(t(), term()) :: nil | error
  def invert(%__MODULE__{}, _value), do: nil
  def invert(_scale, _value), do: Check.not_scale()

  @doc "`thresholds/1`; the count is ignored."
  @impl true
  @spec ticks(t(), number()) :: [number()] | error
  def ticks(%__MODULE__{} = scale, count) when is_number(count), do: thresholds(scale)
  def ticks(scale, count), do: Check.types([{scale, {:scale, __MODULE__}}, {count, :number}])

  @doc "Identity."
  @impl true
  @spec nice(t()) :: t() | error
  def nice(%__MODULE__{} = scale), do: scale
  def nice(_scale), do: Check.not_scale()

  @doc "Identity: a quantize scale has no padding."
  @impl true
  @spec padding(t(), number()) :: t() | error
  def padding(%__MODULE__{} = scale, padding) when is_number(padding), do: scale
  def padding(%__MODULE__{}, _padding), do: Check.bad(:number)
  def padding(_scale, _padding), do: Check.not_scale()

  @doc "`0`: a quantize scale has no bandwidth."
  @impl true
  @spec bandwidth(t()) :: 0 | error
  def bandwidth(%__MODULE__{}), do: 0
  def bandwidth(_scale), do: Check.not_scale()

  @doc "Identity: a quantize scale always clamps."
  @impl true
  @spec clamp(t(), boolean()) :: t() | error
  def clamp(%__MODULE__{} = scale, clamp?) when is_boolean(clamp?), do: scale
  def clamp(%__MODULE__{}, _clamp?), do: Check.bad(:boolean)
  def clamp(_scale, _clamp?), do: Check.not_scale()
end
