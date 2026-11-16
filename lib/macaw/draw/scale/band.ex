defmodule Macaw.Draw.Scale.Band do
  @moduledoc """
  A discrete scale dividing a numeric range into uniform bands, one per category
  (spec/06 §10): what a bar chart places its bars by.

  The band math is d3-scale's `rescale`: a descending range lays the bands out in reverse
  with a positive `step` and `bandwidth`, and `round/2` floors the step and rounds the
  start and bandwidth so every position is a whole number. Every setter lays the bands out
  again and keeps the layout and each category's slot in the struct, so `apply/2`,
  `bandwidth/1` and `step/1` cost the same over a thousand categories as over ten.
  `inspect/1` leaves the derived `slots` and `layout` out; a struct built by hand rather
  than by the setters has no slots and places nothing.
  """

  @behaviour Macaw.Draw.Scale.Behaviour

  alias Macaw.Draw.Scale.Check

  @derive {Inspect, except: [:slots, :layout]}
  defstruct domain: [],
            range: [0, 1],
            padding_inner: 0,
            padding_outer: 0,
            align: 0.5,
            round?: false,
            slots: %{},
            layout: {0, 0, 0, false}

  @type t :: %__MODULE__{
          domain: [term()],
          range: [number()],
          padding_inner: number(),
          padding_outer: number(),
          align: number(),
          round?: boolean(),
          slots: %{optional(term()) => non_neg_integer()},
          layout: {number(), number(), number(), boolean()}
        }
  @typedoc "A refusal: faults with their paths."
  @type error :: {:error, [Macaw.Layers.Fault.t()]}

  @doc "A band scale with no categories over `[0, 1]`."
  @spec new() :: t()
  def new, do: %__MODULE__{}

  @doc "Sets the categories, any list; answers the struct."
  @impl true
  @spec domain(t(), [term()]) :: t() | error
  def domain(%__MODULE__{} = scale, categories) when is_list(categories),
    do: rescale(%{scale | domain: categories})

  def domain(%__MODULE__{}, _categories), do: Check.bad(:list)
  def domain(_scale, _categories), do: Check.not_scale()

  @doc "Sets the range, two numbers: `{:ok, scale}` or `{:error, faults}`."
  @impl true
  @spec range(t(), term()) :: {:ok, t()} | error
  def range(%__MODULE__{} = scale, range) do
    with {:ok, pair} <- Check.pair(range), do: {:ok, rescale(%{scale | range: pair})}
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
  Sets the inner and outer padding together, `0 ≤ p < 1`: `{:ok, scale}`, or
  `{:error, [{[], {:range, :padding, p}}]}`.
  """
  @impl true
  @spec padding(t(), term()) :: {:ok, t()} | error
  def padding(%__MODULE__{} = scale, p) when is_number(p) and p >= 0 and p < 1,
    do: {:ok, rescale(%{scale | padding_inner: p, padding_outer: p})}

  def padding(%__MODULE__{}, p) when is_number(p), do: {:error, [{[], {:range, :padding, p}}]}
  def padding(%__MODULE__{}, _p), do: Check.bad(:number)
  def padding(_scale, _p), do: Check.not_scale()

  @doc "`padding/2`, answering the scale or raising `Macaw.Draw.Error`."
  @spec padding!(t(), term()) :: t()
  def padding!(scale, p) do
    case padding(scale, p) do
      {:ok, scale} -> scale
      {:error, faults} -> raise Macaw.Draw.Error, reason: faults
    end
  end

  @doc "Sets the padding between bands, `0 ≤ p < 1`: `{:ok, scale}` or `{:error, faults}`."
  @spec padding_inner(t(), term()) :: {:ok, t()} | error
  def padding_inner(%__MODULE__{} = scale, p) when is_number(p) and p >= 0 and p < 1,
    do: {:ok, rescale(%{scale | padding_inner: p})}

  def padding_inner(%__MODULE__{}, p) when is_number(p),
    do: {:error, [{[], {:range, :padding_inner, p}}]}

  def padding_inner(%__MODULE__{}, _p), do: Check.bad(:number)
  def padding_inner(_scale, _p), do: Check.not_scale()

  @doc "`padding_inner/2`, answering the scale or raising `Macaw.Draw.Error`."
  @spec padding_inner!(t(), term()) :: t()
  def padding_inner!(scale, p) do
    case padding_inner(scale, p) do
      {:ok, scale} -> scale
      {:error, faults} -> raise Macaw.Draw.Error, reason: faults
    end
  end

  @doc "Sets the padding at the range's ends, `p ≥ 0`: `{:ok, scale}` or `{:error, faults}`."
  @spec padding_outer(t(), term()) :: {:ok, t()} | error
  def padding_outer(%__MODULE__{} = scale, p) when is_number(p) and p >= 0,
    do: {:ok, rescale(%{scale | padding_outer: p})}

  def padding_outer(%__MODULE__{}, p) when is_number(p),
    do: {:error, [{[], {:range, :padding_outer, p}}]}

  def padding_outer(%__MODULE__{}, _p), do: Check.bad(:number)
  def padding_outer(_scale, _p), do: Check.not_scale()

  @doc "`padding_outer/2`, answering the scale or raising `Macaw.Draw.Error`."
  @spec padding_outer!(t(), term()) :: t()
  def padding_outer!(scale, p) do
    case padding_outer(scale, p) do
      {:ok, scale} -> scale
      {:error, faults} -> raise Macaw.Draw.Error, reason: faults
    end
  end

  @doc """
  Sets how the outer space is shared, `0 ≤ a ≤ 1`, `0.5` centering the bands:
  `{:ok, scale}` or `{:error, [{[], {:range, :align, a}}]}`.
  """
  @spec align(t(), term()) :: {:ok, t()} | error
  def align(%__MODULE__{} = scale, a) when is_number(a) and a >= 0 and a <= 1,
    do: {:ok, rescale(%{scale | align: a})}

  def align(%__MODULE__{}, a) when is_number(a), do: {:error, [{[], {:range, :align, a}}]}
  def align(%__MODULE__{}, _a), do: Check.bad(:number)
  def align(_scale, _a), do: Check.not_scale()

  @doc "`align/2`, answering the scale or raising `Macaw.Draw.Error`."
  @spec align!(t(), term()) :: t()
  def align!(scale, a) do
    case align(scale, a) do
      {:ok, scale} -> scale
      {:error, faults} -> raise Macaw.Draw.Error, reason: faults
    end
  end

  @doc "Sets rounding: the step floored, the start and bandwidth rounded; answers the struct."
  @spec round(t(), boolean()) :: t() | error
  def round(%__MODULE__{} = scale, round?) when is_boolean(round?),
    do: rescale(%{scale | round?: round?})

  def round(%__MODULE__{}, _round?), do: Check.bad(:boolean)
  def round(_scale, _round?), do: Check.not_scale()

  @doc "The start of a category's band, or `nil` for a value not in the domain."
  @impl true
  @spec apply(t(), term()) :: number() | nil | error
  def apply(%__MODULE__{slots: slots, layout: {start, step, _bandwidth, _reverse?}}, value)
      when is_map(slots) do
    case Map.fetch(slots, key(value)) do
      {:ok, slot} -> start + slot * step
      :error -> nil
    end
  end

  def apply(%__MODULE__{}, _value), do: nil
  def apply(_scale, _value), do: Check.not_scale()

  @doc "`nil`: a band scale is not invertible."
  @impl true
  @spec invert(t(), term()) :: nil | error
  def invert(%__MODULE__{}, _value), do: nil
  def invert(_scale, _value), do: Check.not_scale()

  @doc "The width of each band."
  @impl true
  @spec bandwidth(t()) :: number() | error
  def bandwidth(%__MODULE__{layout: {_start, _step, bandwidth, _reverse?}}), do: bandwidth
  def bandwidth(_scale), do: Check.not_scale()

  @doc "The distance between adjacent band starts; floored when the scale rounds."
  @spec step(t()) :: number() | error
  def step(%__MODULE__{layout: {_start, step, _bandwidth, _reverse?}}), do: step
  def step(_scale), do: Check.not_scale()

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

  @doc "Identity: a band scale never extrapolates."
  @impl true
  @spec clamp(t(), boolean()) :: t() | error
  def clamp(%__MODULE__{} = scale, clamp?) when is_boolean(clamp?), do: scale
  def clamp(%__MODULE__{}, _clamp?), do: Check.bad(:boolean)
  def clamp(_scale, _clamp?), do: Check.not_scale()

  # The layout and every category's slot, its band's place along the ascending range, once
  # per setter. A category repeated in the domain keeps its first index's slot, and
  # categories equal by `==` are one category: `1` finds `1.0`.
  defp rescale(%__MODULE__{domain: domain} = scale) do
    {_start, _step, _bandwidth, reverse?} = layout = layout(scale)
    last = length(domain) - 1

    slots =
      domain
      |> Enum.with_index()
      |> Enum.reduce(%{}, fn {value, index}, slots ->
        Map.put_new(slots, key(value), if(reverse?, do: last - index, else: index))
      end)

    %{scale | slots: slots, layout: layout}
  end

  # A category as a map key matches as `==` does: an integral float is its integer, so
  # `1.0` and `1`, and `-0.0` and `0`, are one key.
  defp key(value) when is_float(value) and value == trunc(value), do: trunc(value)
  defp key(value), do: value

  # d3-scale's `rescale`: {start, step, bandwidth, reverse?}. `start` is the first band's
  # position along the ascending range; a descending range reverses the slot order.
  defp layout(%__MODULE__{domain: [], range: [r0, _r1]}), do: {r0, 0, 0, false}

  defp layout(%__MODULE__{} = scale) do
    %{domain: domain, range: [r0, r1], padding_inner: pi, padding_outer: po, align: align} =
      scale

    n = length(domain)
    reverse? = r1 < r0
    {lo, hi} = if reverse?, do: {r1, r0}, else: {r0, r1}
    step = (hi - lo) / max(1, n - pi + po * 2)
    step = if scale.round?, do: Float.floor(step), else: step
    start = lo + (hi - lo - step * (n - pi)) * align
    bandwidth = step * (1 - pi)

    if scale.round?,
      do: {Float.round(start * 1.0), step, Float.round(bandwidth * 1.0), reverse?},
      else: {start, step, bandwidth, reverse?}
  end
end
