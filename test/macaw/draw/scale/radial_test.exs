defmodule Macaw.Draw.Scale.RadialTest do
  # The radial scale (spec/06 §15).
  use ExUnit.Case, async: true

  alias Macaw.Draw.Scale.Radial

  @tau 2 * :math.pi()

  # scales-radial
  @tag verifies: ["spec/06-draw-scales.md#scales-radial-rule"]
  test "a radial scale maps linearly to radians clockwise from 12 o'clock, clamps when asked; its ticks are exactly count divisions, the end omitted on a full turn and kept on a partial one, [] below 1; nice is identity",
    do: scales_radial()

  defp scales_radial do
    bearing = Radial.new() |> Radial.domain!([0, 360])
    assert Radial.new().range == [0, @tau]
    assert Radial.apply(bearing, 0) == 0.0
    assert_in_delta Radial.apply(bearing, 90), :math.pi() / 2, 1.0e-12
    assert_in_delta Radial.apply(bearing, 180), :math.pi(), 1.0e-12
    assert_in_delta Radial.apply(bearing, 450), 5 * :math.pi() / 2, 1.0e-12
    assert_in_delta Radial.apply(Radial.clamp(bearing, true), 450), @tau, 1.0e-12
    assert_in_delta Radial.invert(bearing, :math.pi()), 180.0, 1.0e-9

    assert Radial.ticks(bearing, 4) == [0.0, 90.0, 180.0, 270.0]
    assert length(Radial.ticks(bearing, 16)) == 16

    half = Radial.range!(bearing, [-:math.pi() / 2, :math.pi() / 2])
    assert Radial.ticks(half, 4) == [0.0, 90.0, 180.0, 270.0, 360.0]
    assert Radial.ticks(bearing, 0) == []
    assert Radial.ticks(bearing, -1) == []
    assert Radial.nice(bearing) == bearing
  end
end
