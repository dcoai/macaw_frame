defmodule Macaw.Draw.Scale.PowerTest do
  # The power scale's signed transform (spec/06 §6), copied from visualize's power_test.
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Macaw.Draw.Scale
  alias Macaw.Draw.Scale.{Linear, Power}

  defp built(e, domain, range),
    do: Power.new() |> Power.exponent(e) |> Power.domain!(domain) |> Power.range!(range)

  # scales-power-signed
  @tag verifies: ["spec/06-draw-scales.md#scales-power-signed"]
  test "a power scale maps by the signed power, symmetrically about zero, clamps its output when asked, inverts with the sign, ticks and nices linearly; sqrt is exponent 0.5 and reports kind :sqrt",
    do: scales_power_signed()

  defp scales_power_signed do
    s = built(2, [-10, 10], [0, 1])
    assert_in_delta Power.apply(s, -10), 0.0, 1.0e-12
    assert_in_delta Power.apply(s, 0), 0.5, 1.0e-12
    assert_in_delta Power.apply(s, 10), 1.0, 1.0e-12
    assert_in_delta Power.apply(s, -5), 0.5 - 0.125, 1.0e-12
    assert_in_delta Power.apply(s, 5), 0.5 + 0.125, 1.0e-12

    assert_in_delta Power.invert(s, 0.0), -10.0, 1.0e-9
    assert_in_delta Power.invert(s, 0.375), -5.0, 1.0e-9
    assert_in_delta Power.invert(s, 0.5), 0.0, 1.0e-9

    negative = built(0.5, [-100, -1], [0, 1])
    assert_in_delta Power.apply(negative, -100), 0.0, 1.0e-12
    assert_in_delta Power.apply(negative, -1), 1.0, 1.0e-12

    clamped = built(1, [0, 10], [100, 0]) |> Power.clamp(true)
    assert Power.apply(clamped, 20) == 0
    assert Power.apply(clamped, -5) == 100

    assert Power.ticks(built(2, [0.3, 9.7], [0, 1]), 5) ==
             Linear.ticks(Linear.domain!(Linear.new(), [0.3, 9.7]), 5)

    assert Power.nice(built(2, [0.3, 9.7], [0, 1])).domain ==
             Linear.nice(Linear.domain!(Linear.new(), [0.3, 9.7])).domain

    sqrt = Scale.sqrt() |> Power.domain!({0, 100}) |> Power.range!({0, 10})
    assert sqrt.exponent == 0.5
    assert sqrt.domain == [0, 100]
    assert Power.apply(sqrt, 25) == 5.0
    assert_in_delta Power.invert(sqrt, 5.0), 25.0, 1.0e-9
    assert Scale.kind(sqrt) == :sqrt
    assert Scale.kind(Scale.power()) == :power
    assert Power.apply(sqrt, "25") == nil
  end

  property "invert undoes apply, with negative domains and fractional exponents" do
    check all(
            d0 <- float(min: -1000.0, max: 1000.0),
            width <- float(min: 1.0, max: 1000.0),
            e <- member_of([0.5, 1, 2, 3]),
            f <- float(min: 0.0, max: 1.0)
          ) do
      s = built(e, [d0, d0 + width], [0, 600])
      v = d0 + f * width
      back = Power.invert(s, Power.apply(s, v))
      assert_in_delta back, v, 1.0e-3 * max(1.0, abs(v)) + 0.05
    end
  end
end
