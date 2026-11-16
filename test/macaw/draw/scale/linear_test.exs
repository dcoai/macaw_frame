defmodule Macaw.Draw.Scale.LinearTest do
  # The linear scale (spec/06 §4).
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Macaw.Draw.Scale.Linear
  alias Macaw.Draw.Ticks

  defp built(domain, range \\ [0, 1]),
    do: Linear.new() |> Linear.domain!(domain) |> Linear.range!(range)

  # scales-linear-map
  @tag verifies: ["spec/06-draw-scales.md#scales-linear-map"]
  test "apply interpolates to a float and clamps t when asked, invert is its inverse and never clamps, and a non-number applies to nil",
    do: scales_linear_map()

  defp scales_linear_map do
    s = built([0, 100], [0, 500])
    assert Linear.apply(s, 50) === 250.0
    assert Linear.apply(s, 0) === 0.0
    assert Linear.apply(s, 150) == 750.0
    assert Linear.invert(s, 250) == 50.0
    assert Linear.invert(s, 750) == 150.0

    clamped = Linear.clamp(s, true)
    assert Linear.apply(clamped, 150) == 500.0
    assert Linear.apply(clamped, -10) == 0.0
    assert Linear.invert(clamped, 750) == 150.0

    for value <- [nil, "5", :five, [5], %{}, {5}] do
      assert Linear.apply(s, value) == nil
      assert Linear.invert(s, value) == nil
    end
  end

  # scales-linear-ticks
  @tag verifies: ["spec/06-draw-scales.md#scales-linear-ticks"]
  test "ticks and nice are Ticks.ticks/3 and Ticks.nice/3 over the domain: [0, 1] at count 7 steps by 0.2, never outside the domain and [] when no multiple lies inside; a descending domain gives them descending and nice keeps it descending ([10.3, 0.2] to [11, 0]); a degenerate domain gives [d0] and nice leaves it unchanged",
    do: scales_linear_ticks()

  defp scales_linear_ticks do
    assert Linear.ticks(built([0, 1]), 7) == [0.0, 0.2, 0.4, 0.6, 0.8, 1.0]
    assert Linear.ticks(built([3.7, 81.2]), 10) == Ticks.ticks(3.7, 81.2, 10)
    assert Enum.all?(Linear.ticks(built([3.7, 81.2]), 10), &(&1 >= 3.7 and &1 <= 81.2))
    assert Linear.ticks(built([-9843.75, -9533.68]), 0.4) == []
    assert Linear.ticks(built([10, 0]), 5) == Enum.reverse(Linear.ticks(built([0, 10]), 5))
    assert Linear.nice(built([10.3, 0.2])).domain == [11.0, 0.0]
    assert Linear.nice(built([0.3, 9.7])).domain == [0.0, 10.0]
    assert Linear.ticks(built([5, 5]), 10) == [5]
    assert Linear.nice(built([5, 5])).domain == [5, 5]
  end

  property "invert undoes apply over a well-conditioned domain" do
    check all(
            d0 <- float(min: -1000.0, max: 1000.0),
            width <- float(min: 1.0, max: 1000.0),
            v <- float(min: -1000.0, max: 1000.0)
          ) do
      s = built([d0, d0 + width], [0, 600])
      assert_in_delta Linear.invert(s, Linear.apply(s, v)), v, 1.0e-6
    end
  end

  test "a domain or range that is no pair of numbers is a fault" do
    assert Linear.domain(Linear.new(), [0, :a]) == {:error, [{[1], {:type, :number}}]}
    assert Linear.domain(Linear.new(), [0, 1, 2]) == {:error, [{[], {:type, :pair}}]}
    assert Linear.domain(Linear.new(), {0, 1}) == {:error, [{[], {:type, :pair}}]}
    assert Linear.range(Linear.new(), "0..1") == {:error, [{[], {:type, :pair}}]}
    assert_raise Macaw.Draw.Error, fn -> Linear.domain!(Linear.new(), [nil, 1]) end
  end
end
