defmodule Macaw.Draw.Scale.LogTest do
  # The log scale (spec/06 §5).
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Macaw.Draw.Scale.Log

  defp built(domain, range \\ [0, 1], base \\ 10),
    do: base |> Log.new!() |> Log.domain!(domain) |> Log.range!(range)

  # scales-log-map
  @tag verifies: ["spec/06-draw-scales.md#scales-log-map"]
  test "a log scale maps positive values by the log of its base, clamps when asked, inverts by the power; a non-positive domain bound is a fault at its index and a non-positive value applies to nil",
    do: scales_log_map()

  defp scales_log_map do
    s = built([1, 1000], [0, 300])
    assert_in_delta Log.apply(s, 10), 100.0, 1.0e-9
    assert_in_delta Log.apply(s, 100), 200.0, 1.0e-9
    assert_in_delta Log.apply(s, 10_000), 400.0, 1.0e-9
    assert_in_delta Log.apply(Log.clamp(s, true), 10_000), 300.0, 1.0e-9
    assert_in_delta Log.apply(Log.clamp(s, true), 0.01), 0.0, 1.0e-9
    assert_in_delta Log.invert(s, 200), 100.0, 1.0e-9
    assert_in_delta Log.invert(Log.clamp(s, true), 400), 10_000.0, 1.0e-6

    two = built([1, 64], [0, 6], 2)
    assert Log.apply(two, 8) == 3.0

    assert Log.domain(Log.new(), [0, 10]) == {:error, [{[0], {:not_positive, 0}}]}

    assert Log.domain(Log.new(), [-1, -10]) ==
             {:error, [{[0], {:not_positive, -1}}, {[1], {:not_positive, -10}}]}

    assert Log.new(1) == {:error, [{[], {:log_base, 1}}]}
    assert Log.new(-2) == {:error, [{[], {:log_base, -2}}]}
    assert %Macaw.Draw.Error{reason: [{[], {:log_base, 0}}]} = catch_error(Log.new!(0))

    for value <- [0, -5, -0.1, nil, "10", :ten] do
      assert Log.apply(s, value) == nil
    end
  end

  # scales-log-ticks
  @tag verifies: ["spec/06-draw-scales.md#scales-log-ticks"]
  test "within fewer decades than the count the ticks are the multiples k·base^e inside the domain, falling back to linear ticks when they number under half the count; across many decades they thin to about count powers; 0.3 prints as 0.3; nice extends to integer powers",
    do: scales_log_ticks()

  defp scales_log_ticks do
    assert Log.ticks(built([1, 10]), 10) == [1.0, 2.0, 3.0, 4.0, 5.0, 6.0, 7.0, 8.0, 9.0, 10.0]

    list = Log.ticks(built([0.01, 1]), 10)
    assert Enum.take(list, 3) == [0.01, 0.02, 0.03]
    assert 0.3 in list
    assert to_string(Enum.find(list, &(&1 > 0.25 and &1 < 0.35))) == "0.3"

    many = built([1, 1.0e12])
    assert Log.ticks(many, 5) == [1.0, 100.0, 1.0e4, 1.0e6, 1.0e8, 1.0e10, 1.0e12]
    assert length(Log.ticks(many, 10)) == 13

    sub = Log.ticks(built([2, 5]), 10)
    assert 2.2 in sub
    assert List.first(sub) == 2.0 and List.last(sub) == 5.0

    assert Log.ticks(built([10, 1]), 3) == Enum.reverse(Log.ticks(built([1, 10]), 3))
    assert Log.ticks(built([1, 64], [0, 1], 2), 10) == [1.0, 2.0, 4.0, 8.0, 16.0, 32.0, 64.0]

    assert Log.nice(built([3, 470])).domain == [1.0, 1000.0]
    assert Log.nice(built([0.02, 0.7])).domain == [0.01, 1.0]
  end

  property "log ticks are ascending, distinct and inside the domain" do
    check all(
            d0 <- float(min: 1.0e-3, max: 1.0e9),
            f <- float(min: 0.0, max: 1.0),
            count <- integer(1..30)
          ) do
      d1 = d0 + 0.01 + f * (1.0e9 - d0)
      list = Log.ticks(built([d0, d1]), count)
      assert list == Enum.sort(list)
      assert list == Enum.uniq(list)
      tolerance = 1.0e-9 * d1
      assert Enum.all?(list, &(&1 >= d0 - tolerance and &1 <= d1 + tolerance))
    end
  end
end
