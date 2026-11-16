defmodule Macaw.Draw.Scale.Power do
  @moduledoc """
  A continuous power scale: d3's signed power, `sqrt` its exponent 0.5 (spec/06 §6).

  The transform is `T(x) = sign(x) · |x|^e`, applied to the domain's bounds and the value
  alike, so a domain that includes negatives maps symmetrically and `invert/2` answers
  negative domain values. `ticks/2` and `nice/1` are `Macaw.Draw.Scale.Linear`'s over the
  domain: linear in the domain, not in the transformed space. When it clamps, the scale
  clamps its output to the range's bounds.

      scale = Macaw.Draw.Scale.Power.sqrt() |> Macaw.Draw.Scale.Power.domain!([0, 100])
      Macaw.Draw.Scale.Power.apply(Macaw.Draw.Scale.Power.range!(scale, [0, 10]), 25)
      #=> 5.0
  """

  @behaviour Macaw.Draw.Scale.Behaviour

  alias Macaw.Draw.Scale.{Check, Linear}

  defstruct domain: [0, 1], range: [0, 1], exponent: 1, clamp?: false

  @type t :: %__MODULE__{
          domain: [number()],
          range: [number()],
          exponent: number(),
          clamp?: boolean()
        }
  @typedoc "A refusal: faults with their paths."
  @type error :: {:error, [Macaw.Layers.Fault.t()]}

  @doc "A power scale of exponent 1."
  @spec new() :: t()
  def new, do: %__MODULE__{}

  @doc "A square-root scale: exponent 0.5, kind `:sqrt`."
  @spec sqrt() :: t()
  def sqrt, do: %__MODULE__{exponent: 0.5}

  @doc "Sets the domain, a two-element list or tuple of numbers, stored as a list."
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

  @doc "Sets the range, a two-element list or tuple of numbers, stored as a list."
  @impl true
  @spec range(t(), term()) :: {:ok, t()} | error
  def range(%__MODULE__{} = scale, range) do
    with {:ok, pair} <- Check.pair(range, true), do: {:ok, %{scale | range: pair}}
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

  @doc "Sets the exponent, a number; answers the struct."
  @spec exponent(t(), number()) :: t() | error
  def exponent(%__MODULE__{} = scale, e) when is_number(e), do: %{scale | exponent: e}
  def exponent(%__MODULE__{}, _e), do: Check.bad(:number)
  def exponent(_scale, _e), do: Check.not_scale()

  @doc "Sets clamping of the output to the range; answers the struct."
  @impl true
  @spec clamp(t(), boolean()) :: t() | error
  def clamp(%__MODULE__{} = scale, clamp?) when is_boolean(clamp?), do: %{scale | clamp?: clamp?}
  def clamp(%__MODULE__{}, _clamp?), do: Check.bad(:boolean)
  def clamp(_scale, _clamp?), do: Check.not_scale()

  @doc """
  The range value of `value` by the signed power, `0.5` of the range in a collapsed
  transformed domain, clamped to the range's bounds when the scale clamps; `nil` for a
  value that is not a number.
  """
  @impl true
  @spec apply(t(), term()) :: float() | nil | error
  def apply(%__MODULE__{domain: [d0, d1], range: [r0, r1], exponent: e, clamp?: clamp?} = s, v)
      when is_number(v) do
    if readable?(s) do
      t0 = transform(d0, e)
      t1 = transform(d1, e)
      tv = transform(v, e)

      if is_number(t0) and is_number(t1) and is_number(tv) do
        t = if t0 == t1, do: 0.5, else: (tv - t0) / (t1 - t0)
        result = r0 + t * (r1 - r0)
        if clamp?, do: Check.clamp(result, min(r0, r1), max(r0, r1)), else: result
      end
    end
  end

  def apply(%__MODULE__{}, _value), do: nil
  def apply(_scale, _value), do: Check.not_scale()

  @doc "The domain value of a range value, `T⁻¹(T(d0) + t · (T(d1) − T(d0)))`; never clamps."
  @impl true
  @spec invert(t(), term()) :: float() | nil | error
  def invert(%__MODULE__{domain: [d0, d1], range: [r0, r1], exponent: e} = s, value)
      when is_number(value) do
    with true <- readable?(s) and e != 0,
         t0 when is_number(t0) <- transform(d0, e),
         t1 when is_number(t1) <- transform(d1, e) do
      untransform(t0 + Macaw.Draw.Scale.Behaviour.normalize(value, r0, r1) * (t1 - t0), e)
    else
      _ -> nil
    end
  end

  def invert(%__MODULE__{}, _value), do: nil
  def invert(_scale, _value), do: Check.not_scale()

  @doc "`Macaw.Draw.Scale.Linear.ticks/2` over the domain."
  @impl true
  @spec ticks(t(), number()) :: [number()] | error
  def ticks(%__MODULE__{domain: [d0, d1]}, count) when is_number(count),
    do: Linear.ticks(%Linear{domain: [d0, d1]}, count)

  def ticks(scale, count), do: Check.types([{scale, {:scale, __MODULE__}}, {count, :number}])

  @doc "`Macaw.Draw.Scale.Linear.nice/1`'s domain."
  @impl true
  @spec nice(t()) :: t() | error
  def nice(%__MODULE__{domain: [d0, d1]} = scale) do
    case Linear.nice(%Linear{domain: [d0, d1]}) do
      %Linear{domain: domain} -> %{scale | domain: domain}
      error -> error
    end
  end

  def nice(_scale), do: Check.not_scale()

  @doc "Identity: a power scale has no padding."
  @impl true
  @spec padding(t(), number()) :: t() | error
  def padding(%__MODULE__{} = scale, padding) when is_number(padding), do: scale

  def padding(%__MODULE__{}, _padding), do: Check.bad(:number)
  def padding(_scale, _padding), do: Check.not_scale()

  @doc "`0`: a power scale has no bandwidth."
  @impl true
  @spec bandwidth(t()) :: 0 | error
  def bandwidth(%__MODULE__{}), do: 0
  def bandwidth(_scale), do: Check.not_scale()

  defp readable?(%__MODULE__{domain: [d0, d1], range: [r0, r1], exponent: e}),
    do: is_number(d0) and is_number(d1) and is_number(r0) and is_number(r1) and is_number(e)

  # T(x) = sign(x) · |x|^e, or nil where the power has no float (zero to a negative power,
  # a power past the float range): such a value has no position.
  defp transform(x, e) when x < 0, do: negate(power(-x, e))
  defp transform(x, e), do: power(x, e)

  defp untransform(y, e) when y < 0, do: negate(power(-y, 1 / e))
  defp untransform(y, e), do: power(y, 1 / e)

  defp negate(nil), do: nil
  defp negate(x), do: -x

  defp power(x, e) when x == 0 and e < 0, do: nil
  defp power(x, e) when x == 0 and e == 0, do: 1.0
  defp power(x, _e) when x == 0, do: 0.0

  # `:math.pow/2` itself, for its exact answers (25 ^ 0.5 is 5.0), once the logarithm says
  # the answer is a float.
  defp power(x, e) do
    if e * :math.log(x) < 709.0, do: :math.pow(x, e), else: nil
  end
end
