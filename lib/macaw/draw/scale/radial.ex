defmodule Macaw.Draw.Scale.Radial do
  @moduledoc """
  An angle scale: a cyclic quantity (a compass bearing, an hour of the day, a day of the
  year) to radians (spec/06 §15, visualize D-30).

  The mapping is `Macaw.Draw.Scale.Linear`'s with a range in radians, one full turn by
  default. Angles follow `Macaw.Draw.Shape.Arc`'s convention, clockwise from 12 o'clock, so
  a bearing domain `[0, 360]` puts north at the top and east at the right. `ticks/2` are
  exactly `count` equal divisions of the domain, not the nice-step sequence, and `nice/1`
  is identity: the domain of a cyclic quantity is its period.

      bearing = Macaw.Draw.Scale.Radial.new() |> Macaw.Draw.Scale.Radial.domain!([0, 360])
      Macaw.Draw.Scale.Radial.ticks(bearing, 4)
      #=> [0.0, 90.0, 180.0, 270.0]
  """

  @behaviour Macaw.Draw.Scale.Behaviour

  alias Macaw.Draw.Scale.{Check, Linear}

  @tau 2 * :math.pi()
  # A range this close to a full turn puts its last division on its first.
  @epsilon 1.0e-9

  defstruct domain: [0, 1], range: [0, @tau], clamp?: false

  @type t :: %__MODULE__{domain: [number()], range: [number()], clamp?: boolean()}
  @typedoc "A refusal: faults with their paths."
  @type error :: {:error, [Macaw.Layers.Fault.t()]}

  @doc "A radial scale: domain `[0, 1]`, range `[0, 2π]`."
  @spec new() :: t()
  def new, do: %__MODULE__{}

  @doc "Sets the domain, two numbers: `{:ok, scale}` or `{:error, faults}`."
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

  @doc "Sets the range, two angles in radians: `{:ok, scale}` or `{:error, faults}`."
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

  @doc "The angle of a domain value: `Macaw.Draw.Scale.Linear.apply/2` over the domain and range."
  @impl true
  @spec apply(t(), term()) :: float() | nil | error
  def apply(%__MODULE__{} = scale, value), do: Linear.apply(linear(scale), value)
  def apply(_scale, _value), do: Check.not_scale()

  @doc "The domain value of an angle: `Macaw.Draw.Scale.Linear.invert/2`; never clamps."
  @impl true
  @spec invert(t(), term()) :: float() | nil | error
  def invert(%__MODULE__{} = scale, value), do: Linear.invert(linear(scale), value)
  def invert(_scale, _value), do: Check.not_scale()

  @doc """
  Exactly `count` equal divisions of the domain from `d0`: the last, `d1`, omitted when
  the range is a full turn, where it falls on the first, and kept otherwise. A count below
  1 answers `[]` (spec/06 §15.2).
  """
  @impl true
  @spec ticks(t(), number()) :: [float()] | error
  def ticks(%__MODULE__{domain: [d0, d1], range: [r0, r1]}, count)
      when is_number(count) and is_number(d0) and is_number(d1) and is_number(r0) and
             is_number(r1) do
    n = trunc(count)

    if n < 1 do
      []
    else
      last = if abs(r1 - r0) >= @tau - @epsilon, do: n - 1, else: n
      step = (d1 - d0) / n
      Enum.map(0..last//1, fn i -> d0 + i * step end)
    end
  end

  def ticks(scale, count), do: Check.types([{scale, {:scale, __MODULE__}}, {count, :number}])

  @doc "Identity: the domain of a cyclic quantity is its period."
  @impl true
  @spec nice(t()) :: t() | error
  def nice(%__MODULE__{} = scale), do: scale
  def nice(_scale), do: Check.not_scale()

  @doc "Identity: a radial scale has no padding."
  @impl true
  @spec padding(t(), number()) :: t() | error
  def padding(%__MODULE__{} = scale, padding) when is_number(padding), do: scale

  def padding(%__MODULE__{}, _padding), do: Check.bad(:number)
  def padding(_scale, _padding), do: Check.not_scale()

  @doc "`0`: a radial scale has no bandwidth."
  @impl true
  @spec bandwidth(t()) :: 0 | error
  def bandwidth(%__MODULE__{}), do: 0
  def bandwidth(_scale), do: Check.not_scale()

  defp linear(%__MODULE__{domain: domain, range: range, clamp?: clamp?}),
    do: %Linear{domain: domain, range: range, clamp?: clamp?}
end
