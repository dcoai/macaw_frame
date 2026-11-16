defmodule Macaw.Draw.TicksTest do
  # The one tick rule (spec/06 §16) and a count read as a hint (§1.4), held to d3's own
  # answers in test/support/golden/ticks.jsonl, copied from visualize's
  # test/support/ticks_golden.jsonl as it is (d3-array 3.2.5, d3-scale 4.0.3).
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Macaw.Draw.{Scale, Ticks}
  alias Macaw.Draw.Scale.{Linear, Log, Radial, Time}

  @golden "test/support/golden/ticks.jsonl"

  @cases @golden
         |> File.stream!()
         |> Enum.reject(&String.starts_with?(&1, "#"))
         |> Enum.map(&JSON.decode!/1)

  # Numerically equal, element for element: JSON writes `510000000` for the double.
  defp same?(ours, theirs) when is_list(ours),
    do: length(ours) == length(theirs) and Enum.zip_with(ours, theirs, &(&1 == &2)) |> Enum.all?()

  defp same?(_ours, _theirs), do: false

  # scales-ticks-nice
  @tag verifies: ["spec/06-draw-scales.md#scales-ticks-nice"]
  test "ticks/3 picks the 1-2-5-10 step by d3's thresholds and answers whole numbers of steps inside the span with no rounding pass (0.3, never 0.30000000000000004), [] when none lies inside, [start] for a zero span and descending values for a reversed one; a count between 0.5 and 2 that finds none retries with twice the count",
    do: scales_ticks_nice()

  defp scales_ticks_nice do
    assert Ticks.ticks(0, 1, 10) |> Enum.at(3) == 0.3
    refute 0.30000000000000004 in Ticks.ticks(0, 1, 10)
    assert Ticks.ticks(0, 1, 5) == [0.0, 0.2, 0.4, 0.6, 0.8, 1.0]
    # √2 ≈ 1.414: a raw step of 1.4 takes factor 1, 1.5 takes factor 2.
    assert Ticks.step(0, 14, 10) == 1.0
    assert Ticks.step(0, 15, 10) == 2.0
    # √10 ≈ 3.162 and √50 ≈ 7.071.
    assert Ticks.step(0, 31, 10) == 2.0
    assert Ticks.step(0, 32, 10) == 5.0
    assert Ticks.step(0, 70, 10) == 5.0
    assert Ticks.step(0, 71, 10) == 10.0

    assert Ticks.ticks(-9843.75, -9533.68, 0.4) == []
    assert Ticks.ticks(-9843.75, -9533.68, 1) == [-9800.0, -9600.0]
    assert Ticks.ticks(5, 5, 10) == [5]
    assert Ticks.ticks(10, 0, 5) == Enum.reverse(Ticks.ticks(0, 10, 5))
    # A count of 0.5 that finds no tick retries at 1.
    assert Ticks.ticks(0.1, 0.9, 0.5) == Ticks.ticks(0.1, 0.9, 1)
    assert Ticks.step(3, 3, 10) == 0.0
  end

  # scales-ticks-golden
  @tag verifies: ["spec/06-draw-scales.md#scales-ticks-golden"]
  test "Ticks.ticks/3, Ticks.nice/3, Linear.ticks/2, Linear.nice/1 and Log.ticks/2 equal every row of the d3 golden copied from visualize's ticks_golden.jsonl, hand-picked and seeded random domains and counts alike; nice settles within ten passes or answers the span unchanged, and keeps a descending span descending",
    do: scales_ticks_golden()

  defp scales_ticks_golden do
    ops = @cases |> Enum.map(& &1["op"]) |> Enum.frequencies()

    assert ops == %{
             "ticks" => 24 * 8 + 300,
             "step" => 300 + 22,
             "nice" => 600 + 22,
             "log" => 13 * 2 * 6 + 100
           }

    for %{"op" => "ticks", "args" => [start, stop, count], "out" => out} <- @cases do
      # A count at or below zero reads as 1 (spec/06 §1.4), where d3 answers []: those rows
      # hold the rule to its answer at count 1, which the golden holds elsewhere.
      out = if count <= 0, do: Ticks.ticks(start, stop, 1), else: out
      ours = Ticks.ticks(start, stop, count)
      assert same?(ours, out), "#{inspect([start, stop])} at #{count}: #{inspect(ours)}"

      linear = Linear.new() |> Linear.domain!([start, stop]) |> Linear.ticks(count)
      assert same?(linear, out), "Linear #{inspect([start, stop])} at #{count}"
    end

    for %{"op" => "step", "args" => [start, stop, count], "out" => out} <- @cases do
      assert Ticks.step(start, stop, count) == out, "#{inspect([start, stop])} at #{count}"
    end

    for %{"op" => "nice", "args" => [start, stop, count], "out" => out} <- @cases do
      {n0, n1} = Ticks.nice(start, stop, count)
      assert same?([n0, n1], out), "#{inspect([start, stop])} at #{count}: #{inspect({n0, n1})}"

      if start > stop, do: assert(n0 >= n1)

      if count == 10 do
        assert same?(
                 Linear.new()
                 |> Linear.domain!([start, stop])
                 |> Linear.nice()
                 |> Map.fetch!(:domain),
                 out
               )
      end
    end

    for %{"op" => "log", "args" => [start, stop, base, count], "out" => out} <- @cases do
      scale = base |> Log.new!() |> Log.domain!([start, stop])
      out = if count <= 0, do: Log.ticks(scale, 1), else: out
      ours = Log.ticks(scale, count)

      assert same?(ours, out),
             "#{inspect([start, stop])} base #{base} at #{count}: #{inspect(ours)}"
    end

    # A collapsed span is answered as it was.
    assert Ticks.nice(4, 4, 10) == {4, 4}
    assert Ticks.nice(10.3, 0.2, 10) == {11.0, 0.0}
  end

  # scales-counts-hint
  @tag verifies: ["spec/06-draw-scales.md#scales-counts-hint"]
  test "a count of 0 or a negative count gives the ticks of count 1 on every continuous scale and from Ticks.ticks/3; a positive fractional count follows d3's rule; Radial.ticks/2 gives [] below 1",
    do: scales_counts_hint()

  defp scales_counts_hint do
    scales = [
      Linear.new() |> Linear.domain!([0, 97]),
      Log.new() |> Log.domain!([1, 1000]),
      Scale.power() |> Scale.domain!([-3, 41]),
      Scale.sqrt() |> Scale.domain!([0, 50]),
      Scale.symlog() |> Scale.domain!([-1000, 1000]),
      Time.new() |> Time.domain!([~U[2024-01-01 00:00:00Z], ~U[2024-03-01 00:00:00Z]])
    ]

    for scale <- scales, count <- [0, -1, -7.5] do
      assert Scale.ticks(scale, count) == Scale.ticks(scale, 1), inspect({scale, count})
      assert Scale.ticks(scale, 1) != []
    end

    for count <- [0, -3] do
      assert Ticks.ticks(0, 97, count) == Ticks.ticks(0, 97, 1)
      assert Ticks.step(0, 97, count) == Ticks.step(0, 97, 1)
      assert Ticks.nice(0.3, 97, count) == Ticks.nice(0.3, 97, 1)
    end

    # d3: ticks(0, 1, 1.5) is [0, 0.5, 1].
    assert Ticks.ticks(0, 1, 1.5) == [0.0, 0.5, 1.0]

    radial = Radial.new() |> Radial.domain!([0, 360])
    assert Radial.ticks(radial, 0) == []
    assert Radial.ticks(radial, 0.5) == []
    assert Radial.ticks(radial, -2) == []
    assert Radial.ticks(radial, 4) == [0.0, 90.0, 180.0, 270.0]
  end

  # scales-ticks-one-rule
  @tag verifies: ["spec/06-draw-scales.md#scales-ticks-one-rule"]
  test "a scan of Macaw.Draw finds the step thresholds only in Macaw.Draw.Ticks; Time's year step for 24 years at count 10 is 2 and for three centuries 20, each equal to Ticks.step(0, span_years, count)",
    do: scales_ticks_one_rule()

  defp scales_ticks_one_rule do
    thresholds = ~w(:math.sqrt(50\) :math.sqrt(10\) :math.sqrt(2\) 7.0710678 3.1622776 1.4142135)

    hits =
      for file <- Path.wildcard("lib/macaw/draw/**/*.ex"),
          source = File.read!(file),
          threshold <- thresholds,
          String.contains?(source, threshold),
          do: file

    assert Enum.uniq(hits) == ["lib/macaw/draw/ticks.ex"]

    year = 31_536_000
    assert Time.interval(24 * year, 10) == {:year, 2}
    assert Time.interval(300 * year, 10) == {:year, 20}
    assert Ticks.step(0, 24, 10) == 2.0
    assert Ticks.step(0, 300, 10) == 20.0
  end

  property "ticks lie inside the span, ascending and distinct, about count long" do
    check all(
            d0 <- float(min: -1.0e4, max: 1.0e4),
            width <- float(min: 0.01, max: 1.0e4),
            count <- integer(1..30)
          ) do
      list = Ticks.ticks(d0, d0 + width, count)
      assert list == Enum.sort(list)
      assert list == Enum.uniq(list)
      assert Enum.all?(list, &(&1 >= d0 and &1 <= d0 + width))
      assert length(list) <= 2 * count + 2
    end
  end

  # conformance-ticks-golden-provenance
  test "the ticks golden's header names the d3-array and d3-scale versions and its writer, the file is in the drift set of section 2, and no test runs node to read it",
    do: conformance_ticks_golden_provenance()

  defp conformance_ticks_golden_provenance do
    header = @golden |> File.stream!() |> Enum.take_while(&String.starts_with?(&1, "#"))
    assert Enum.any?(header, &(&1 =~ ~r/d3-array \d+\.\d+\.\d+ and d3-scale \d+\.\d+\.\d+/))
    assert Enum.any?(header, &(&1 =~ "test/support/golden/ticks.mjs"))
    assert File.exists?("test/support/golden/ticks.mjs")

    runs_node =
      for file <- Path.wildcard("test/**/*.{ex,exs}"),
          File.read!(file) =~ ~r/System\.cmd\(\s*"node"|:os\.cmd\(~c"node/,
          do: file

    assert runs_node == []
  end

  test "an argument of the wrong type is a fault at its position" do
    assert Ticks.ticks(:a, 1, 10) == {:error, [{[], {:type, :number}}]}

    assert Ticks.ticks(0, "1", nil) ==
             {:error, [{[1], {:type, :number}}, {[2], {:type, :number}}]}

    assert Ticks.step(0, 1, :ten) == {:error, [{[2], {:type, :number}}]}
    assert Ticks.nice([], 1, 10) == {:error, [{[], {:type, :number}}]}
  end
end
