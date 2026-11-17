defmodule Macaw.Draw.Scale.BandTest do
  # Band math is d3-scale's rescale (spec/06 §10), copied from visualize's band_test.
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Macaw.Draw.Scale.Band
  alias Macaw.Frame.Test.Work

  defp built(domain, range), do: Band.new() |> Band.domain(domain) |> Band.range!(range)

  defp work(n) do
    scale = built(Enum.to_list(1..n), [0, 1000])
    {count, _} = Work.gate(fn -> for _ <- 1..100, do: Band.apply(scale, n) end)
    count
  end

  # scales-band-math
  @tag verifies: ["spec/06-draw-scales.md#scales-band-math-rule"]
  @tag :gate
  test "bands follow d3's rescale for every padding, align and round, a descending range reversing the order with positive step and bandwidth; an empty domain places nothing; a padding out of its bounds is a fault; apply over a 1,000-category domain costs the reductions of one over 10, a repeated category keeps its first slot and 1 finds 1.0",
    do: scales_band_math()

  defp scales_band_math do
    down = built([:a, :b, :c, :d], [100, 0])
    assert Band.step(down) == 25.0
    assert Band.bandwidth(down) == 25.0
    assert Enum.map([:a, :b, :c, :d], &Band.apply(down, &1)) == [75.0, 50.0, 25.0, 0.0]

    up = built([:a, :b, :c, :d], [0, 100])
    assert Enum.map([:a, :b, :c, :d], &Band.apply(up, &1)) == [0.0, 25.0, 50.0, 75.0]

    # step = 100 / (3 − 0.1 + 0.2) = 32.26 → 32; start = (100 − 32 · 2.9) / 2 = 3.6 → 4
    rounded = built([:a, :b, :c], [0, 100]) |> Band.padding!(0.1) |> Band.round(true)
    assert Band.step(rounded) == 32.0
    assert Band.bandwidth(rounded) == 29.0
    assert Enum.map([:a, :b, :c], &Band.apply(rounded, &1)) == [4.0, 36.0, 68.0]

    two = built([:a, :b], [0, 100])
    assert Band.apply(Band.padding_outer!(two, 1), :b) == 50.0
    assert Band.step(Band.padding_outer!(two, 1)) == 25.0
    assert Band.apply(two |> Band.padding_outer!(1) |> Band.align!(0), :a) == 0.0
    assert Band.bandwidth(Band.padding_inner!(two, 0.5)) == 100 / 1.5 * 0.5
    assert Band.bandwidth(Band.padding!(two, 0.5)) == 100 / 2.5 * 0.5
    assert Band.apply(Band.domain(two, [:b, :a]), :b) == 0.0

    empty = Band.range!(Band.new(), [0, 100])
    assert Band.step(empty) == 0 and Band.bandwidth(empty) == 0
    assert Band.apply(empty, :missing) == nil

    assert Band.padding(two, 1) == {:error, [{[], {:range, :padding, 1}}]}
    assert Band.padding(two, -0.1) == {:error, [{[], {:range, :padding, -0.1}}]}
    assert Band.padding_inner(two, 1.5) == {:error, [{[], {:range, :padding_inner, 1.5}}]}
    assert Band.padding_outer(two, -1) == {:error, [{[], {:range, :padding_outer, -1}}]}
    assert {:ok, _} = Band.padding_outer(two, 7)
    assert Band.align(two, 1.2) == {:error, [{[], {:range, :align, 1.2}}]}

    repeated = built([1.0, -0.0, :a, :b, :a], [0, 50])
    assert Band.apply(repeated, 1) == 0.0
    assert Band.apply(repeated, 0) == 10.0
    assert Band.apply(repeated, :a) == 20.0
    assert Band.apply(repeated, :b) == 30.0
    assert Band.apply(repeated, 1.5) == nil
    assert Band.ticks(repeated, 5) == [1.0, -0.0, :a, :b, :a]

    small = work(10)
    large = work(1000)
    assert large <= small * 1.05, "1,000 categories: #{large}; 10: #{small}"
  end

  property "bands stay inside the range whichever way it runs" do
    check all(
            n <- integer(1..12),
            r0 <- float(min: -500.0, max: 500.0),
            r1 <- float(min: -500.0, max: 500.0),
            pi <- float(min: 0.0, max: 0.9),
            po <- float(min: 0.0, max: 2.0),
            align <- float(min: 0.0, max: 1.0),
            round? <- boolean()
          ) do
      domain = Enum.to_list(1..n)

      scale =
        built(domain, [r0, r1])
        |> Band.padding_inner!(pi)
        |> Band.padding_outer!(po)
        |> Band.align!(align)
        |> Band.round(round?)

      bandwidth = Band.bandwidth(scale)
      step = Band.step(scale)
      assert bandwidth >= 0 and step >= 0
      assert bandwidth <= step + 1.0e-9
      positions = Enum.map(domain, &Band.apply(scale, &1))
      sorted = if r1 < r0, do: Enum.reverse(positions), else: positions
      assert sorted == Enum.sort(sorted)
      slack = if round?, do: 1.0, else: 1.0e-9

      for pos <- positions do
        assert pos >= min(r0, r1) - slack
        assert pos + bandwidth <= max(r0, r1) + slack
        if round?, do: assert(pos == Float.round(pos))
      end
    end
  end
end
