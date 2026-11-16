defmodule Macaw.Draw.Ticks do
  @moduledoc """
  The one tick rule, and the tick count from an axis length (spec/06 §16).

  The rule is d3-array's `ticks`, `tickIncrement` and `tickStep` and d3-scale's linear
  `nice`, ported exactly from visualize's `Visualize.Ticks` (visualize spec/03 §1.5, #878,
  D-308). `Macaw.Draw.Scale.Linear` (and through it `Power`, `Symlog` and `Color`),
  `Macaw.Draw.Scale.Log` and `Macaw.Draw.Scale.Time`'s year step call it; no other module
  computes a nice step.

  A step is an increment: `{:step, s}`, a step of one or more, or `{:per_unit, k}`, `k`
  whole steps per unit for a step below one. Holding the small step by its inverse is d3's
  way to exact decimals: the tick `3 / 10` is the double nearest 0.3, where `3 * 0.1` is
  0.30000000000000004. Ticks are whole numbers of steps, never a running sum, so no
  rounding pass follows.

  A count is a hint: any positive number, a count at or below zero read as 1 (spec/06
  §1.4). An argument of the wrong type is `{:error, faults}`, the first argument at `[]`
  and the others at `[n]`.

  `test/support/golden/ticks.jsonl` holds this module and its callers to d3's own answers.
  """

  alias Macaw.Draw.Scale.Check

  @e10 :math.sqrt(50)
  @e5 :math.sqrt(10)
  @e2 :math.sqrt(2)

  # d3-scale's linear `nice` gives up after ten passes.
  @nice_passes 10

  @typedoc "A refusal: faults with their paths."
  @type error :: {:error, [Macaw.Layers.Fault.t()]}

  @doc """
  d3's `ticks(start, stop, count)`: about `count` nice values inside the span, ascending,
  or descending when `start > stop`; `[start]` for a zero span.

      iex> Macaw.Draw.Ticks.ticks(0, 1, 5)
      [0.0, 0.2, 0.4, 0.6, 0.8, 1.0]
      iex> Macaw.Draw.Ticks.ticks(0, 1, 10) |> Enum.at(3)
      0.3
  """
  @spec ticks(number(), number(), number()) :: [number()] | error
  def ticks(start, stop, count)
      when is_number(start) and is_number(stop) and is_number(count) do
    count = Check.count(count)

    cond do
      start == stop -> [start]
      start > stop -> stop |> ascending(start, count) |> Enum.reverse()
      true -> ascending(start, stop, count)
    end
  end

  def ticks(start, stop, count), do: Check.numbers([start, stop, count])

  defp ascending(lo, hi, count) do
    case spec(lo, hi, count) do
      {i1, i2, _increment} when i2 < i1 -> []
      {i1, i2, increment} -> Enum.map(i1..i2, &tick(&1, increment))
    end
  end

  defp tick(i, {:per_unit, k}), do: i / k
  defp tick(i, {:step, s}), do: i * s

  @doc """
  d3's `tickStep(start, stop, count)`: the step itself as a float, negative for a
  descending span, and `0.0` for a collapsed one.

      iex> Macaw.Draw.Ticks.step(0, 24, 10)
      2.0
      iex> Macaw.Draw.Ticks.step(1, 0, 5)
      -0.2
  """
  @spec step(number(), number(), number()) :: float() | error
  def step(start, stop, count)
      when is_number(start) and is_number(stop) and is_number(count) do
    count = Check.count(count)

    cond do
      start == stop -> 0.0
      start > stop -> -positive_step(stop, start, count)
      true -> positive_step(start, stop, count)
    end
  end

  def step(start, stop, count), do: Check.numbers([start, stop, count])

  defp positive_step(start, stop, count) do
    case increment(start, stop, count) do
      {:per_unit, k} -> 1 / k
      {:step, s} -> s
    end
  end

  @doc """
  d3-scale's linear `nice(count)` over `[start, stop]`: widened to whole steps until the
  step settles, in the span's own orientation. A collapsed span, and one that has not
  settled after ten passes, is answered as it was.

      iex> Macaw.Draw.Ticks.nice(10.3, 0.2, 10)
      {11.0, 0.0}
  """
  @spec nice(number(), number(), number()) :: {number(), number()} | error
  def nice(start, stop, count)
      when is_number(start) and is_number(stop) and is_number(count) do
    count = Check.count(count)

    cond do
      start == stop ->
        {start, stop}

      start > stop ->
        {lo, hi} = nice_pass(stop, start, count, nil, @nice_passes, {stop, start})
        {hi, lo}

      true ->
        nice_pass(start, stop, count, nil, @nice_passes, {start, stop})
    end
  end

  def nice(start, stop, count), do: Check.numbers([start, stop, count])

  defp nice_pass(_lo, _hi, _count, _previous, 0, original), do: original

  defp nice_pass(lo, hi, count, previous, passes, original) do
    case increment(lo, hi, count) do
      ^previous ->
        {lo, hi}

      {:step, s} = increment ->
        nice_pass(
          Float.floor(lo / s) * s,
          Float.ceil(hi / s) * s,
          count,
          increment,
          passes - 1,
          original
        )

      {:per_unit, k} = increment ->
        nice_pass(
          Float.floor(lo * k) / k,
          Float.ceil(hi * k) / k,
          count,
          increment,
          passes - 1,
          original
        )
    end
  end

  @doc """
  The tick count an axis `length` pixels long asks for (spec/06 §16, visualize D-134):
  `⌊|length| / spacing⌋` held to `2..10`, the spacing Observable Plot's: 80 px a tick
  across a `:top` or `:bottom` axis, 35 px down a `:left` or `:right` one. The
  orientation is an atom or its string.

      iex> Macaw.Draw.Ticks.tick_count(600, :bottom)
      7
      iex> Macaw.Draw.Ticks.tick_count(300, "left")
      8
  """
  @spec tick_count(number(), atom() | String.t()) :: 2..10 | error
  def tick_count(length, orient) when is_number(length) do
    case orientation(orient) do
      {:ok, o} when o in [:top, :bottom] -> count(length, 80)
      {:ok, _o} -> count(length, 35)
      {:error, reason} -> {:error, [{[1], reason}]}
    end
  end

  def tick_count(_length, _orient), do: {:error, [{[], {:type, :number}}]}

  defp count(length, spacing), do: (abs(length) / spacing) |> trunc() |> max(2) |> min(10)

  @orientations Macaw.Layers.Vocabulary.table([:top, :right, :bottom, :left])

  @doc false
  # An orientation read by spelling (spec/06 §1.3): the atom, or its string.
  @spec orientation(term()) :: {:ok, atom()} | {:error, term()}
  def orientation(orient) when orient in [:top, :right, :bottom, :left], do: {:ok, orient}

  def orientation(orient) when is_binary(orient) do
    case Macaw.Layers.Vocabulary.fetch(@orientations, orient) do
      {:ok, o} -> {:ok, o}
      :error -> {:error, {:unknown, :orientation, orient}}
    end
  end

  def orientation(orient) when is_atom(orient) and orient not in [nil, true, false],
    do: {:error, {:unknown, :orientation, Atom.to_string(orient)}}

  def orientation(_orient), do: {:error, {:type, :orientation}}

  # d3's `tickIncrement`: the step alone.
  defp increment(start, stop, count), do: start |> spec(stop, count) |> elem(2)

  # d3's `tickSpec(start, stop, count)` for `start < stop`, `count > 0`: the first and last
  # tick as whole numbers of steps, and the step.
  defp spec(start, stop, count) do
    raw = (stop - start) / count
    power = floor(:math.log10(raw))
    error = raw / :math.pow(10, power)
    factor = factor(error)

    {i1, i2, increment} =
      if power < 0 do
        k = :math.pow(10, -power) / factor
        i1 = js_round(start * k)
        i2 = js_round(stop * k)
        {inward_up(i1, i1 / k < start), inward_down(i2, i2 / k > stop), {:per_unit, k}}
      else
        s = :math.pow(10, power) * factor
        i1 = js_round(start / s)
        i2 = js_round(stop / s)
        {inward_up(i1, i1 * s < start), inward_down(i2, i2 * s > stop), {:step, s}}
      end

    # A count below 2 can ask for a step wider than the span: d3 asks again with twice it.
    if i2 < i1 and 0.5 <= count and count < 2,
      do: spec(start, stop, count * 2),
      else: {i1, i2, increment}
  end

  # The 1-2-5-10 factor by d3's thresholds, the geometric midpoints of 1, 2, 5 and 10.
  defp factor(error) when error >= @e10, do: 10
  defp factor(error) when error >= @e5, do: 5
  defp factor(error) when error >= @e2, do: 2
  defp factor(_error), do: 1

  defp inward_up(i, true), do: i + 1
  defp inward_up(i, false), do: i
  defp inward_down(i, true), do: i - 1
  defp inward_down(i, false), do: i

  # JavaScript's `Math.round`: half toward +∞, so -2.5 is -2 (Elixir's `round/1` gives -3).
  defp js_round(x) do
    whole = Float.floor(x * 1.0)
    if x - whole >= 0.5, do: trunc(whole) + 1, else: trunc(whole)
  end
end
