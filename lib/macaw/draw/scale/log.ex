defmodule Macaw.Draw.Scale.Log do
  @moduledoc """
  A continuous logarithmic scale, for data spanning orders of magnitude (spec/06 §5).

  Every logarithm is `log(x) / log(base)`, exact for bases 10 and 2. The domain's bounds
  must be positive: one at or below zero is the fault `{[i], {:not_positive, value}}`. A
  value at or below zero has no position on a log axis and applies to `nil`, as does a
  value that is not a number. `ticks/2` are d3-scale's log ticks.
  """

  @behaviour Macaw.Draw.Scale.Behaviour

  alias Macaw.Draw.Scale.Check
  alias Macaw.Draw.Ticks

  defstruct domain: [1, 10], range: [0, 1], base: 10, clamp?: false

  @type t :: %__MODULE__{
          domain: [number()],
          range: [number()],
          base: number(),
          clamp?: boolean()
        }
  @typedoc "A refusal: faults with their paths."
  @type error :: {:error, [Macaw.Layers.Fault.t()]}

  @doc "The default scale, base 10."
  @spec new() :: t()
  def new, do: %__MODULE__{}

  @doc """
  A log scale of `base`, a number above 0 and not 1: `{:ok, scale}`, or
  `{:error, [{[], {:log_base, base}}]}`.
  """
  @spec new(term()) :: {:ok, t()} | error
  def new(base) when is_number(base) and base > 0 and base != 1,
    do: {:ok, %__MODULE__{base: base}}

  def new(base) when is_number(base), do: {:error, [{[], {:log_base, base}}]}
  def new(_base), do: Check.bad(:number)

  @doc "`new/1`, answering the scale or raising `Macaw.Draw.Error`."
  @spec new!(term()) :: t()
  def new!(base) do
    case new(base) do
      {:ok, scale} -> scale
      {:error, faults} -> raise Macaw.Draw.Error, reason: faults
    end
  end

  @doc "Sets the domain, both bounds positive: `{:ok, scale}` or `{:error, faults}`."
  @impl true
  @spec domain(t(), term()) :: {:ok, t()} | error
  def domain(%__MODULE__{} = scale, domain) do
    with {:ok, pair} <- Check.pair(domain) do
      case for {d, i} <- Enum.with_index(pair), d <= 0, do: {[i], {:not_positive, d}} do
        [] -> {:ok, %{scale | domain: pair}}
        faults -> {:error, faults}
      end
    end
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
  The range value of a positive `value`, by `t = (log v − log d0) / (log d1 − log d0)`,
  clamped to `[0, 1]` when the scale clamps; `nil` for a value at or below zero or not a
  number.
  """
  @impl true
  @spec apply(t(), term()) :: float() | nil | error
  def apply(
        %__MODULE__{domain: [d0, d1], range: [r0, r1], base: base, clamp?: clamp?} = scale,
        v
      )
      when is_number(v) and v > 0 and d0 > 0 and d1 > 0 and is_number(base) do
    if readable?(scale) do
      l0 = log_base(d0, base)
      l1 = log_base(d1, base)
      t = if l0 == l1, do: 0.5, else: (log_base(v, base) - l0) / (l1 - l0)
      t = if clamp?, do: Check.clamp(t, 0, 1), else: t
      r0 + t * (r1 - r0)
    end
  end

  def apply(%__MODULE__{}, _value), do: nil
  def apply(_scale, _value), do: Check.not_scale()

  @doc "The domain value of a range value, `base ^ (log d0 + t · (log d1 − log d0))`; never clamps."
  @impl true
  @spec invert(t(), term()) :: float() | nil | error
  def invert(%__MODULE__{domain: [d0, d1], range: [r0, r1], base: base} = scale, value)
      when is_number(value) do
    if readable?(scale) do
      l0 = log_base(d0, base)
      l1 = log_base(d1, base)
      t = Macaw.Draw.Scale.Behaviour.normalize(value, r0, r1)
      :math.pow(base, l0 + t * (l1 - l0))
    end
  end

  def invert(%__MODULE__{}, _value), do: nil
  def invert(_scale, _value), do: Check.not_scale()

  @doc """
  About `count` ticks, as d3-scale's log ticks are (spec/06 §5.2).

  Within fewer decades than the count and with an integer base, every `k · base^e`
  (`1 ≤ k < base`) inside the domain, falling back to `Macaw.Draw.Ticks.ticks/3` over the
  domain when those number under half the count; otherwise the exponents thinned by the
  tick rule at the real count `min(j − i, count)` and mapped back through the base. A
  count at or below zero is read as 1.
  """
  @impl true
  @spec ticks(t(), number()) :: [number()] | error
  def ticks(%__MODULE__{domain: [d0, d1], base: base} = scale, count) when is_number(count) do
    if readable?(scale), do: log_ticks(d0, d1, base, Check.count(count)), else: bad_scale()
  end

  def ticks(scale, count), do: Check.types([{scale, {:scale, __MODULE__}}, {count, :number}])

  defp log_ticks(d0, d1, base, n) do
    {u, v, reverse?} = if d1 < d0, do: {d1, d0, true}, else: {d0, d1, false}
    i = log_base(u, base)
    j = log_base(v, base)

    ticks =
      if integer?(base) and j - i < n do
        decade_ticks(
          u,
          v,
          trunc(Float.floor(i * 1.0)),
          trunc(Float.ceil(j * 1.0)),
          trunc(base),
          n
        )
      else
        # d3 passes the real-valued `min(j - i, n)`: the tick rule takes any positive count.
        Ticks.ticks(i, j, min(j - i, n)) |> Enum.map(&pow(base, &1))
      end

    if reverse?, do: Enum.reverse(ticks), else: ticks
  end

  @doc "The domain extended to integer powers of the base."
  @impl true
  @spec nice(t()) :: t() | error
  def nice(%__MODULE__{domain: [d0, d1], base: base} = scale) do
    if readable?(scale) do
      l0 = Float.floor(log_base(d0, base) * 1.0)
      l1 = Float.ceil(log_base(d1, base) * 1.0)
      %{scale | domain: [:math.pow(base, l0), :math.pow(base, l1)]}
    else
      bad_scale()
    end
  end

  def nice(_scale), do: Check.not_scale()

  @doc "Identity: a log scale has no padding."
  @impl true
  @spec padding(t(), number()) :: t() | error
  def padding(%__MODULE__{} = scale, padding) when is_number(padding), do: scale

  def padding(%__MODULE__{}, _padding), do: Check.bad(:number)
  def padding(_scale, _padding), do: Check.not_scale()

  @doc "`0`: a log scale has no bandwidth."
  @impl true
  @spec bandwidth(t()) :: 0 | error
  def bandwidth(%__MODULE__{}), do: 0
  def bandwidth(_scale), do: Check.not_scale()

  # A struct the functions can read: positive numeric bounds, a base above 0 and not 1,
  # a numeric range. One built by hand otherwise is refused, never divided by.
  defp readable?(%__MODULE__{domain: [d0, d1], range: [r0, r1], base: base}),
    do:
      is_number(d0) and is_number(d1) and d0 > 0 and d1 > 0 and is_number(base) and base > 0 and
        base != 1 and is_number(r0) and is_number(r1)

  defp readable?(_scale), do: false

  defp bad_scale, do: Check.not_scale()

  # Exact for the common bases: `log(1.0e12) / log(10)` is 11.999999999999998, which would
  # lose the top decade from the ticks.
  defp log_base(value, 10), do: :math.log10(value)
  defp log_base(value, 2), do: :math.log2(value)
  defp log_base(value, base), do: :math.log(value) / :math.log(base)

  # Every k · base^i inside [u, v], falling back to linear ticks when too sparse.
  defp decade_ticks(u, v, i, j, base, n) do
    ticks =
      for exp <- i..j//1, k <- 1..(base - 1)//1, t = multiple(k, base, exp), t >= u, t <= v do
        t
      end

    if length(ticks) * 2 < n, do: Ticks.ticks(u, v, n), else: ticks
  end

  # k · base^exp; negative exponents divide so 0.3 is 3 / 10, not 3 · 0.1
  # (= 0.30000000000000004).
  defp multiple(k, base, exp) when exp < 0, do: k / :math.pow(base, -exp)
  defp multiple(k, base, exp), do: k * :math.pow(base, exp)

  defp pow(base, exp) when exp < 0, do: 1 / :math.pow(base, -exp)
  defp pow(base, exp), do: :math.pow(base, exp)

  defp integer?(base) when is_integer(base), do: true
  defp integer?(base), do: Float.floor(base) == base
end
