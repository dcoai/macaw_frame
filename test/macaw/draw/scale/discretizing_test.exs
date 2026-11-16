defmodule Macaw.Draw.Scale.DiscretizingTest do
  # The quantile, quantize and threshold scales (spec/06 §11–§13).
  use ExUnit.Case, async: true

  alias Macaw.Draw.Scale.{Quantile, Quantize, Threshold}

  # scales-quantile
  @tag verifies: ["spec/06-draw-scales.md#scales-quantile-rule"]
  test "thresholds are the interior quantiles by linear interpolation; apply counts thresholds at or below the value; invert_extent gives the sample bounds of a bucket and nil for an element not in the range; a non-number sample is a fault at its index",
    do: scales_quantile()

  defp scales_quantile do
    scale =
      Quantile.new()
      |> Quantile.domain!([10, 2, 5, 4, 1, 3, 6, 7, 8, 9, 100])
      |> Quantile.range(["Q1", "Q2", "Q3", "Q4"])

    assert scale.domain == [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 100]
    assert Quantile.quantiles(scale) == [3.5, 6.0, 8.5]
    assert Quantile.ticks(scale, 99) == [3.5, 6.0, 8.5]
    assert Quantile.apply(scale, 2) == "Q1"
    assert Quantile.apply(scale, 3.5) == "Q2"
    assert Quantile.apply(scale, 5) == "Q2"
    assert Quantile.apply(scale, 8.5) == "Q4"
    assert Quantile.apply(scale, 100) == "Q4"
    assert Quantile.apply(scale, "5") == nil
    assert Quantile.invert_extent(scale, "Q1") == {1, 3.5}
    assert Quantile.invert_extent(scale, "Q2") == {3.5, 6.0}
    assert Quantile.invert_extent(scale, "Q4") == {8.5, 100}
    assert Quantile.invert_extent(scale, "Q9") == nil
    assert Quantile.apply(Quantile.range(scale, [:only]), 50) == :only
    assert Quantile.apply(Quantile.range(scale, []), 50) == nil

    assert Quantile.domain(Quantile.new(), [1, :two, 3, "4"]) ==
             {:error, [{[1], {:type, :number}}, {[3], {:type, :number}}]}
  end

  # scales-quantize
  @tag verifies: ["spec/06-draw-scales.md#scales-quantize-rule"]
  test "apply buckets uniformly and always clamps; thresholds are the n−1 interior boundaries, [] for fewer than two elements; invert_extent gives a bucket's sub-interval",
    do: scales_quantize()

  defp scales_quantize do
    colors = ["#f7fbff", "#c6dbef", "#6baed6", "#2171b5", "#084594"]
    scale = Quantize.new() |> Quantize.domain!({0, 100}) |> Quantize.range(colors)
    assert scale.domain == [0, 100]
    assert Quantize.apply(scale, 10) == "#f7fbff"
    assert Quantize.apply(scale, 50) == "#6baed6"
    assert Quantize.apply(scale, 90) == "#084594"
    assert Quantize.apply(scale, 100) == "#084594"
    assert Quantize.apply(scale, -50) == "#f7fbff"
    assert Quantize.apply(scale, 500) == "#084594"
    assert Quantize.apply(scale, :x) == nil
    assert Quantize.thresholds(scale) == [20.0, 40.0, 60.0, 80.0]
    assert Quantize.ticks(scale, 3) == Quantize.thresholds(scale)
    assert Quantize.invert_extent(scale, "#6baed6") == {40.0, 60.0}
    assert Quantize.invert_extent(scale, "#000000") == nil
    assert Quantize.bucket_count(scale) == 5
    single = Quantize.range(scale, [:only])
    assert Quantize.thresholds(single) == []
    assert Quantize.apply(single, 50) == :only
    assert Quantize.apply(Quantize.range(scale, []), 50) == nil
  end

  # scales-threshold
  @tag verifies: ["spec/06-draw-scales.md#scales-threshold-rule"]
  test "apply counts thresholds at or below the value by binary search, equal falling upper; a short range gives nil for the top buckets; invert_extent gives infinite ends; copy_with_domain picks n de-duplicated thresholds at even ranks",
    do: scales_threshold()

  defp scales_threshold do
    grades =
      Threshold.new() |> Threshold.domain!([90, 60, 80, 70]) |> Threshold.range(~w(F D C B A))

    assert grades.domain == [60, 70, 80, 90]
    assert Enum.map([55, 60, 65, 75, 85, 95], &Threshold.apply(grades, &1)) == ~w(F D D C B A)
    assert Threshold.apply(grades, nil) == nil
    short = Threshold.range(grades, ~w(F D))
    assert Threshold.apply(short, 95) == nil
    assert Threshold.invert_extent(grades, "F") == {:neg_infinity, 60}
    assert Threshold.invert_extent(grades, "C") == {70, 80}
    assert Threshold.invert_extent(grades, "A") == {90, :infinity}
    assert Threshold.invert_extent(grades, "E") == nil

    open = Threshold.range(Threshold.new(), [:all])
    assert Threshold.invert_extent(open, :all) == {:neg_infinity, :infinity}

    {:ok, copied} = Threshold.copy_with_domain(grades, [5, 1, 9, 3, 7, 3, 3, 8], 3)
    # sorted [1, 3, 3, 3, 5, 7, 8, 9]: indices 2, 4, 6
    assert copied.domain == [3, 5, 8]
    assert copied.range == grades.range
    assert Threshold.copy_with_domain(grades, [], 3) == {:ok, %{grades | domain: []}}

    assert Threshold.copy_with_domain(grades, [1, 2, 3], 0) ==
             Threshold.copy_with_domain(grades, [1, 2, 3], 1)

    assert Threshold.copy_with_domain(grades, [1, :b], 2) == {:error, [{[1], {:type, :number}}]}
    assert Threshold.domain(Threshold.new(), [1, "2"]) == {:error, [{[1], {:type, :number}}]}
  end
end
