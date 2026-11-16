defmodule Macaw.Draw.Shape.PolarTest do
  # Roses and needles (spec/07 §15, §16), from visualize's rose_test.exs and
  # needle_test.exs.
  use ExUnit.Case, async: true

  alias Macaw.Draw.IR.Path
  alias Macaw.Draw.Scale
  alias Macaw.Draw.Shape
  alias Macaw.Draw.Shape.{Arc, Needle, Rose}

  doctest Rose
  doctest Needle

  @pi :math.pi()
  # A four-point compass with an empty south petal.
  @compass [{0, 100}, {90, 60}, {180, 0}, {270, 80}]

  defp bearing, do: Scale.new!(:radial, domain: [0, 360])
  defp rose, do: Rose.new() |> Rose.scale(bearing()) |> Rose.width(90)

  # shapes-rose-band
  @tag verifies: ["spec/07-draw-shapes.md#shapes-rose-band"]
  test "over a band scale a rose sector runs from its category's band start through the bandwidth and ignores width; span answers {0.75, 1.25} for nil, 1.0, 0.5 and nil for a category off the domain or a non-number angle over a numeric scale; a datum with no span is the empty path and the list stays one path a datum",
    do: shapes_rose_band()

  defp shapes_rose_band do
    band = Scale.new!(:band, domain: ["a", "b"], range: [0, 4])
    assert Rose.span(band, "b", 1) == {2.0, 4.0}
    assert Rose.span(band, "b", 99) == {2.0, 4.0}
    assert Rose.span(band, "c", 1) == nil
    assert Rose.span(nil, 1.0, 0.5) == {0.75, 1.25}
    assert Rose.span(bearing(), "north", 1) == nil
    assert Rose.span(nil, 1.0, :wide) == nil

    week = Scale.new!(:band, domain: ["mon", "tue", "wed"], range: [0, 2 * @pi])
    by_day = Rose.new() |> Rose.scale(week) |> Rose.width(1000)
    [mon, off, wed] = Rose.generate_path(by_day, [{"mon", 50}, {"sun", 50}, {"wed", 50}])
    {start, stop} = Rose.span(week, "mon", 0)

    assert mon ==
             Arc.new()
             |> Arc.outer_radius(50)
             |> Arc.start_angle(start)
             |> Arc.end_angle(stop)
             |> Arc.generate_path(nil)

    assert off == Path.new()
    assert %Path{commands: [_ | _]} = wed
  end

  # shapes-polar-marks
  @tag verifies: [
         "spec/07-draw-shapes.md#shapes-polar-marks",
         "spec/07-draw-shapes.md#shapes-rose",
         "spec/07-draw-shapes.md#shapes-needle"
       ]
  test "a rose sector is Arc's path from apply(angle − width/2) to apply(angle + width/2) with its radii and pad; a needle runs base, tail, tip by its cap and closes; the hub is a circle of hub or width; an unknown cap is a fault",
    do: shapes_polar_marks()

  defp shapes_polar_marks do
    assert Rose.generate(rose(), @compass) == [
             "M-70.7107,-70.7107A100,100,0,0,1,70.7107,-70.7107L0,0Z",
             "M42.4264,-42.4264A60,60,0,0,1,42.4264,42.4264L0,0Z",
             "",
             "M-56.5685,56.5685A80,80,0,0,1,-56.5685,-56.5685L0,0Z"
           ]

    padded = rose() |> Rose.inner_radius(20) |> Rose.pad_angle(0.05)

    expected =
      Enum.map(@compass, fn {deg, r} ->
        Arc.new()
        |> Arc.inner_radius(20)
        |> Arc.outer_radius(r)
        |> Arc.start_angle((deg - 45) / 360 * 2 * @pi)
        |> Arc.end_angle((deg + 45) / 360 * 2 * @pi)
        |> Arc.pad_angle(0.05)
        |> Arc.generate(%{})
      end)

    assert Rose.generate(padded, @compass) == expected

    assert Rose.new() |> Rose.width(@pi / 2) |> Rose.generate([{@pi / 4, 50}]) == [
             "M0,-50A50,50,0,0,1,50,0L0,0Z"
           ]

    assert Rose.generate(rose(), []) == []

    by_field = rose() |> Rose.angle(:bearing) |> Rose.outer_radius(:r)

    assert Rose.generate(by_field, [%{bearing: 0, r: 100}]) == [
             hd(Rose.generate(rose(), @compass))
           ]

    reading = Scale.new!(:linear, domain: [0, 100], range: [-@pi / 2, @pi / 2])
    needle = Needle.new() |> Needle.scale(reading) |> Needle.angle(:v) |> Needle.length(100)
    assert Needle.generate(needle, [%{v: 50}]) == ["M3,0L-3,0L0,-100Z"]

    tailed = needle |> Needle.tail(10) |> Needle.width(8)
    assert Needle.generate(tailed, [%{v: 50}]) == ["M4,10L-4,10L0,-100Z"]

    assert Needle.generate(Needle.cap!(needle, :flat), [%{v: 50}]) == [
             "M3,0L-3,0L-3,-100L3,-100Z"
           ]

    {:ok, round} = Needle.cap(needle, "round")
    assert Needle.generate(round, [%{v: 50}]) == ["M3,0L-3,0L-3,-100A3,3,0,0,1,3,-100Z"]

    assert Needle.generate(Needle.inner_radius(needle, 20), [%{v: 100}]) == ["M20,3L20,-3L100,0Z"]
    raw = Needle.new() |> Needle.angle(:a) |> Needle.length(:l)
    assert Needle.generate(raw, [%{a: @pi, l: 50}]) == ["M-3,0L3,0L0,50Z"]
    assert Needle.generate(Needle.new(), [{@pi / 2, 10}]) == ["M0,3L0,-3L10,0Z"]
    assert length(Needle.generate(needle, [%{v: 0}, %{v: :x}, %{v: 100}])) == 3

    assert Needle.hub(needle, 10) |> Needle.hub_path(%{v: 1}) |> Path.to_string() ==
             "M-10,0A10,10,0,1,1,10,0A10,10,0,1,1,-10,0Z"

    assert Needle.hub_path(needle, %{v: 1}) |> Path.to_string() ==
             "M-6,0A6,6,0,1,1,6,0A6,6,0,1,1,-6,0Z"

    assert Needle.cap(needle, :sharp) == {:error, [{[], {:unknown, :cap, "sharp"}}]}

    assert Enum.map(Needle.generate_path(needle, [%{v: 50}]), &Macaw.Draw.IR.Path.to_string/1) ==
             ["M3,0L-3,0L0,-100Z"]

    assert Needle.cap(needle, "blunt") == {:error, [{[], {:unknown, :cap, "blunt"}}]}
  end

  test "the facade reaches every rose and needle setting" do
    shape =
      Shape.rose()
      |> Shape.scale(bearing())
      |> Shape.angle(:bearing)
      |> Shape.width(90)
      |> Shape.inner_radius(0)
      |> Shape.outer_radius(:r)
      |> Shape.pad_angle(0)

    assert ["M-70.7107,-70.7107A100,100,0,0,1,70.7107,-70.7107L0,0Z"] =
             Shape.generate(shape, [%{bearing: 0, r: 100}])

    assert [%Path{}] = Shape.generate_path(shape, [%{bearing: 0, r: 100}])

    needle = Shape.needle() |> Shape.angle(0) |> Shape.width(2)
    assert Shape.generate(needle, [{0, 10}]) == ["M1,0L-1,0L0,-10Z"]
  end
end
