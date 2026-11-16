defmodule Macaw.Draw.Scale.SymlogTest do
  # The symmetric-log scale (spec/06 §7).
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Macaw.Draw.Scale.Symlog

  defp built(domain, range \\ [0, 1], c \\ 1),
    do: Symlog.new() |> Symlog.constant!(c) |> Symlog.domain!(domain) |> Symlog.range!(range)

  # scales-symlog
  @tag verifies: ["spec/06-draw-scales.md#scales-symlog-rule"]
  test "symlog maps and inverts through its transform with zero and negatives in the domain; its ticks are the signed decades of the constant and zero, strided to about the count; a constant at or below zero is refused",
    do: scales_symlog()

  defp scales_symlog do
    s = built([-1000, 1000], [0, 400])
    assert Symlog.apply(s, 0) == 200.0
    assert_in_delta Symlog.apply(s, 100) - 200.0, 200.0 - Symlog.apply(s, -100), 1.0e-9
    expected = 200.0 + 200.0 * :math.log(101) / :math.log(1001)
    assert_in_delta Symlog.apply(s, 100), expected, 1.0e-9
    assert_in_delta Symlog.invert(s, Symlog.apply(s, -37)), -37.0, 1.0e-9
    assert Symlog.apply(Symlog.clamp(s, true), 5000) == 400
    assert Symlog.apply(s, nil) == nil

    base = built([0, 1000])
    assert Symlog.ticks(base, 10) == [0, 1.0, 10.0, 100.0, 1000.0]
    assert Symlog.ticks(built([0, 1000], [0, 1], 10), 10) == [0, 10.0, 100.0, 1000.0]
    assert Symlog.ticks(built([-100, 100]), 10) == [-100.0, -10.0, -1.0, 0, 1.0, 10.0, 100.0]
    assert Symlog.ticks(built([50, 5000]), 10) == [100.0, 1000.0]
    assert Symlog.ticks(built([-5000, -50]), 10) == [-1000.0, -100.0]
    assert Symlog.ticks(built([1.0e6 + 1, 1.0e6 + 2]), 10) == []
    # Twelve decades at count 3 stride by 4.
    assert Symlog.ticks(built([0, 1.0e12]), 3) == [0, 1.0, 1.0e4, 1.0e8, 1.0e12]

    assert Symlog.constant(Symlog.new(), 0) == {:error, [{[], {:not_positive, 0}}]}
    assert Symlog.constant(Symlog.new(), -1) == {:error, [{[], {:not_positive, -1}}]}
    assert Symlog.constant(Symlog.new(), "1") == {:error, [{[], {:type, :number}}]}
  end

  property "symlog ticks are ascending, distinct and inside the domain" do
    check all(
            d0 <- float(min: -1.0e6, max: 1.0e6),
            width <- float(min: 0.01, max: 1.0e6),
            c <- member_of([0.1, 1, 10]),
            count <- integer(1..30)
          ) do
      list = Symlog.ticks(built([d0, d0 + width], [0, 1], c), count)
      assert list == Enum.sort(list)
      assert list == Enum.uniq(list)
      assert Enum.all?(list, &(&1 >= d0 and &1 <= d0 + width))
    end
  end
end
