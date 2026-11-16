defmodule Macaw.Draw.Scale.Linear do
  @moduledoc """
  A continuous linear scale, a numeric domain to a numeric range (spec/06 §4).

      {:ok, scale} = Macaw.Draw.Scale.Linear.new() |> Macaw.Draw.Scale.Linear.domain([0, 100])
      {:ok, scale} = Macaw.Draw.Scale.Linear.range(scale, [0, 500])
      Macaw.Draw.Scale.Linear.apply(scale, 50)
      #=> 250.0

  `apply/2` is total: a value that is not a number answers `nil`. `ticks/2` and `nice/1`
  are the one tick rule's, `Macaw.Draw.Ticks` (spec/06 §16).
  """

  @behaviour Macaw.Draw.Scale.Behaviour

  alias Macaw.Draw.Scale.Check
  alias Macaw.Draw.Ticks

  defstruct domain: [0, 1], range: [0, 1], clamp?: false

  @type t :: %__MODULE__{domain: [number()], range: [number()], clamp?: boolean()}
  @typedoc "A refusal: faults with their paths."
  @type error :: {:error, [Macaw.Layers.Fault.t()]}

  @doc "The default scale: domain `[0, 1]`, range `[0, 1]`, no clamping."
  @spec new() :: t()
  def new, do: %__MODULE__{}

  @doc "Sets the domain, two numbers: `{:ok, scale}` or `{:error, faults}` (spec/06 §2.2)."
  @impl true
  @spec domain(t(), term()) :: {:ok, t()} | error
  def domain(%__MODULE__{} = scale, domain) do
    with {:ok, pair} <- Check.pair(domain), do: {:ok, %{scale | domain: pair}}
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

  @doc "Sets the range, two numbers: `{:ok, scale}` or `{:error, faults}`."
  @impl true
  @spec range(t(), term()) :: {:ok, t()} | error
  def range(%__MODULE__{} = scale, range) do
    with {:ok, pair} <- Check.pair(range), do: {:ok, %{scale | range: pair}}
  end

  def range(_scale, _range), do: Check.not_scale()

  @doc "`range/2`, answering the scale or raising `Macaw.Draw.Error`."
  @spec range!(t(), term()) :: t()
  def range!(scale, range) do
    case range(scale, range) do
      {:ok, scale} -> scale
      {:error, faults} -> raise Macaw.Draw.Error, reason: faults
    end
  end

  @doc "Sets clamping; answers the struct."
  @impl true
  @spec clamp(t(), boolean()) :: t() | error
  def clamp(%__MODULE__{} = scale, clamp?) when is_boolean(clamp?), do: %{scale | clamp?: clamp?}
  def clamp(%__MODULE__{}, _clamp?), do: Check.bad(:boolean)
  def clamp(_scale, _clamp?), do: Check.not_scale()

  @doc """
  The range value of `value`: `r0 + t · (r1 − r0)`, `t` the value's position in the domain,
  `0.5` in a collapsed one, clamped to `[0, 1]` when the scale clamps. Always a float; a
  value that is not a number answers `nil`.
  """
  @impl true
  @spec apply(t(), term()) :: float() | nil | error
  # One clause per case, the arithmetic inline: a packed column maps at the cost of the bare
  # arithmetic (spec/06 §20).
  def apply(%__MODULE__{domain: [d0, d1], range: [r0, r1], clamp?: false}, v)
      when is_number(v) and is_number(d0) and is_number(d1) and is_number(r0) and
             is_number(r1) and d0 != d1,
      do: r0 + (v - d0) / (d1 - d0) * (r1 - r0)

  def apply(%__MODULE__{domain: [d0, d1], range: [r0, r1]}, v)
      when is_number(v) and is_number(d0) and is_number(d1) and is_number(r0) and
             is_number(r1) and d0 == d1,
      do: r0 + 0.5 * (r1 - r0)

  def apply(%__MODULE__{domain: [d0, d1], range: [r0, r1], clamp?: true}, v)
      when is_number(v) and is_number(d0) and is_number(d1) and is_number(r0) and
             is_number(r1),
      do: r0 + Check.clamp((v - d0) / (d1 - d0), 0, 1) * (r1 - r0)

  def apply(%__MODULE__{}, _value), do: nil
  def apply(_scale, _value), do: Check.not_scale()

  @doc "The domain value of a range value, `d0 + t · (d1 − d0)`; never clamps, `nil` for a non-number."
  @impl true
  @spec invert(t(), term()) :: float() | nil | error
  def invert(%__MODULE__{domain: [d0, d1], range: [r0, r1]}, value)
      when is_number(value) and is_number(d0) and is_number(d1) and is_number(r0) and
             is_number(r1),
      do: d0 + Macaw.Draw.Scale.Behaviour.normalize(value, r0, r1) * (d1 - d0)

  def invert(%__MODULE__{}, _value), do: nil
  def invert(_scale, _value), do: Check.not_scale()

  @doc "About `count` nice ticks over the domain: `Macaw.Draw.Ticks.ticks/3` (spec/06 §16)."
  @impl true
  @spec ticks(t(), number()) :: [number()] | error
  def ticks(%__MODULE__{domain: [d0, d1]}, count)
      when is_number(count) and is_number(d0) and is_number(d1),
      do: Ticks.ticks(d0, d1, count)

  def ticks(scale, count), do: Check.types([{scale, {:scale, __MODULE__}}, {count, :number}])

  @doc "The domain widened to nice values at count 10, keeping its orientation (spec/06 §16)."
  @impl true
  @spec nice(t()) :: t() | error
  def nice(%__MODULE__{domain: [d0, d1]} = scale) when is_number(d0) and is_number(d1) do
    {n0, n1} = Ticks.nice(d0, d1, 10)
    %{scale | domain: [n0, n1]}
  end

  def nice(_scale), do: Check.not_scale()

  @doc "Identity: a linear scale has no padding."
  @impl true
  @spec padding(t(), number()) :: t() | error
  def padding(%__MODULE__{} = scale, padding) when is_number(padding), do: scale

  def padding(%__MODULE__{}, _padding), do: Check.bad(:number)
  def padding(_scale, _padding), do: Check.not_scale()

  @doc "`0`: a linear scale has no bandwidth."
  @impl true
  @spec bandwidth(t()) :: 0 | error
  def bandwidth(%__MODULE__{}), do: 0
  def bandwidth(_scale), do: Check.not_scale()
end
