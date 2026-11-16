defmodule Macaw.Draw.Scale.Symlog do
  @moduledoc """
  A continuous symmetric-log scale, for data spanning orders of magnitude through zero
  (spec/06 §7).

  The transform is `S(x) = sign(x) · ln(1 + |x| / c)`, inverse
  `S⁻¹(y) = sign(y) · c · (e^|y| − 1)`, `c` the constant, above 0: linear near zero and
  logarithmic beyond `c`. Its ticks are the signed decades of the constant and zero, its
  `nice/1` is `Macaw.Draw.Scale.Linear`'s, and when it clamps it clamps its output to the
  range's bounds.
  """

  @behaviour Macaw.Draw.Scale.Behaviour

  alias Macaw.Draw.Scale.{Check, Linear}

  defstruct domain: [-1, 1], range: [0, 1], constant: 1, clamp?: false

  @type t :: %__MODULE__{
          domain: [number()],
          range: [number()],
          constant: number(),
          clamp?: boolean()
        }
  @typedoc "A refusal: faults with their paths."
  @type error :: {:error, [Macaw.Layers.Fault.t()]}

  @doc "The default scale: domain `[-1, 1]`, range `[0, 1]`, constant 1."
  @spec new() :: t()
  def new, do: %__MODULE__{}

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

  @doc """
  Sets the transition constant, a number above 0: `{:ok, scale}`, or
  `{:error, [{[], {:not_positive, c}}]}`.
  """
  @spec constant(t(), term()) :: {:ok, t()} | error
  def constant(%__MODULE__{} = scale, c) when is_number(c) and c > 0,
    do: {:ok, %{scale | constant: c}}

  def constant(%__MODULE__{}, c) when is_number(c), do: {:error, [{[], {:not_positive, c}}]}
  def constant(%__MODULE__{}, _c), do: Check.bad(:number)
  def constant(_scale, _c), do: Check.not_scale()

  @doc "`constant/2`, answering the scale or raising `Macaw.Draw.Error`."
  @spec constant!(t(), term()) :: t()
  def constant!(scale, c) do
    case constant(scale, c) do
      {:ok, scale} -> scale
      {:error, faults} -> raise Macaw.Draw.Error, reason: faults
    end
  end

  @doc "Sets clamping of the output to the range; answers the struct."
  @impl true
  @spec clamp(t(), boolean()) :: t() | error
  def clamp(%__MODULE__{} = scale, clamp?) when is_boolean(clamp?), do: %{scale | clamp?: clamp?}
  def clamp(%__MODULE__{}, _clamp?), do: Check.bad(:boolean)
  def clamp(_scale, _clamp?), do: Check.not_scale()

  @doc """
  The range value of `value` through the transform, `0.5` of the range when the
  transformed domain collapses, clamped to the range's bounds when the scale clamps; `nil`
  for a value that is not a number.
  """
  @impl true
  @spec apply(t(), term()) :: float() | nil | error
  def apply(%__MODULE__{domain: [d0, d1], range: [r0, r1], constant: c, clamp?: clamp?} = s, v)
      when is_number(v) do
    if readable?(s) do
      t0 = transform(d0, c)
      t1 = transform(d1, c)
      t = if t0 == t1, do: 0.5, else: (transform(v, c) - t0) / (t1 - t0)
      result = r0 + t * (r1 - r0)
      if clamp?, do: Check.clamp(result, min(r0, r1), max(r0, r1)), else: result
    end
  end

  def apply(%__MODULE__{}, _value), do: nil
  def apply(_scale, _value), do: Check.not_scale()

  @doc "The domain value of a range value, `S⁻¹(S(d0) + t · (S(d1) − S(d0)))`; never clamps."
  @impl true
  @spec invert(t(), term()) :: float() | nil | error
  def invert(%__MODULE__{domain: [d0, d1], range: [r0, r1], constant: c} = s, value)
      when is_number(value) do
    if readable?(s) do
      t0 = transform(d0, c)
      y = t0 + Macaw.Draw.Scale.Behaviour.normalize(value, r0, r1) * (transform(d1, c) - t0)
      inverse(y, c)
    end
  end

  def invert(%__MODULE__{}, _value), do: nil
  def invert(_scale, _value), do: Check.not_scale()

  @doc """
  The signed decades of the constant and zero inside the domain, ascending: `−c · 10^k`
  below zero, `0` when the domain holds it, `c · 10^k` above, each side strided to about
  `count` values (spec/06 §7.2). A domain holding no decade answers `[]`.
  """
  @impl true
  @spec ticks(t(), number()) :: [number()] | error
  def ticks(%__MODULE__{domain: [d0, d1], constant: c} = s, count) when is_number(count) do
    if readable?(s) do
      count = Check.count(count)
      lo = min(d0, d1)
      hi = max(d0, d1)

      negative =
        if lo < 0,
          do: decades(-lo, c, count) |> Enum.map(&(-&1)) |> Enum.filter(&(&1 >= lo and &1 <= hi)),
          else: []

      zero = if lo <= 0 and hi >= 0, do: [0], else: []

      positive =
        if hi > 0,
          do: decades(hi, c, count) |> Enum.filter(&(&1 >= lo and &1 <= hi and &1 > 0)),
          else: []

      (negative ++ zero ++ positive) |> Enum.uniq() |> Enum.sort()
    else
      Check.not_scale()
    end
  end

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

  @doc "Identity: a symlog scale has no padding."
  @impl true
  @spec padding(t(), number()) :: t() | error
  def padding(%__MODULE__{} = scale, padding) when is_number(padding), do: scale

  def padding(%__MODULE__{}, _padding), do: Check.bad(:number)
  def padding(_scale, _padding), do: Check.not_scale()

  @doc "`0`: a symlog scale has no bandwidth."
  @impl true
  @spec bandwidth(t()) :: 0 | error
  def bandwidth(%__MODULE__{}), do: 0
  def bandwidth(_scale), do: Check.not_scale()

  defp readable?(%__MODULE__{domain: [d0, d1], range: [r0, r1], constant: c}),
    do:
      is_number(d0) and is_number(d1) and is_number(r0) and is_number(r1) and is_number(c) and
        c > 0

  # sign(x) · ln(1 + |x| / c)
  defp transform(x, c) when x < 0, do: -:math.log(1 + -x / c)
  defp transform(x, c), do: :math.log(1 + x / c)

  # sign(y) · c · (e^|y| − 1), held to the float range.
  defp inverse(y, c) when y < 0 and -y < 709.0, do: -(c * (:math.exp(-y) - 1))
  defp inverse(y, c) when y >= 0 and y < 709.0, do: c * (:math.exp(y) - 1)
  defp inverse(_y, _c), do: nil

  # c · 10^k for k in 0, s, 2s, … ≤ ⌈log10(bound / c)⌉, s = max(1, ⌊⌈log10(bound / c)⌉ / n⌋):
  # the decades of the log region, which begins at the constant.
  defp decades(bound, c, count) do
    top = :math.log10(bound / c) |> Float.ceil() |> trunc()

    if top < 0 do
      []
    else
      stride = max(1, trunc(top / count))
      for k <- 0..min(top, 308)//stride, do: c * :math.pow(10, k)
    end
  end
end
