defmodule Macaw.Draw.Shape.CostTest do
  # The shapes row of spec/12 §8: each family's absolute reduction count at its reference
  # size, pinned beside the ratio gates of spec/07 §26. A pin is the count measured when
  # the gate was written plus a tenth (spec/12 §1.2), with that count and its date.
  use ExUnit.Case, async: true

  alias Macaw.Draw.Shape.{Arc, Area, Curve, Line, Pie}
  alias Macaw.Frame.Test.Work

  @moduletag :gate
  # The ratio gates count every curve at 100,000 points, twice per count.
  @moduletag timeout: 600_000

  @wave for i <- 0..99_999, do: {i * 1.0, :math.sin(i / 10) * 100}

  # {measured, pinned}: Curve.generate/3 over the 100,000-point wave, measured 2026-11-16
  # (macaw_frame#25).
  @curve_pins %{
    linear: {401_696, 441_866},
    step: {603_363, 663_699},
    step_before: {603_363, 663_699},
    step_after: {603_363, 663_699},
    basis: {2_015_859, 2_217_445},
    cardinal: {2_161_306, 2_377_437},
    catmull_rom: {3_361_575, 3_697_733},
    monotone_x: {7_175_897, 7_893_487},
    monotone_y: {7_575_900, 8_333_490},
    natural: {10_239_232, 11_263_155},
    cardinal_closed: {1_964_211, 2_160_632},
    basis_closed: {2_564_216, 2_820_638}
  }

  for type <- Curve.types() do
    @type_name type
    test "the #{type} curve over 100,000 points counts within its pin" do
      {count, _} = Work.gate(fn -> Curve.generate(@type_name, @wave) end)
      {measured, pin} = @curve_pins[@type_name]
      assert count <= pin, "#{count} over the pin #{pin} (measured #{measured})"
    end
  end

  test "Line over 100,000 point tuples counts within its pin" do
    {count, _} = Work.gate(fn -> Line.generate_path(Line.new(), @wave) end)
    # Measured 2026-11-16 (macaw_frame#25): 404,820 reductions.
    assert count <= 445_302, "#{count} over the pin 445,302 (measured 404,820)"
  end

  test "Area over 100,000 point tuples counts within its pin" do
    {count, _} = Work.gate(fn -> Area.generate_path(Area.new(), @wave) end)
    # Measured 2026-11-16 (macaw_frame#25): 806,701 reductions.
    assert count <= 887_371, "#{count} over the pin 887,371 (measured 806,701)"
  end

  @values for i <- 1..1000, do: rem(i * 37, 101) + 1

  test "Pie over 1,000 values counts within its pin" do
    {count, _} = Work.gate(fn -> Pie.generate(Pie.new(), @values) end)
    # Measured 2026-11-16 (macaw_frame#26): 17,090 reductions.
    assert count <= 18_799, "#{count} over the pin 18,799 (measured 17,090)"
  end

  test "Arc over the 1,000 sectors of a pie, padded and cornered, counts within its pin" do
    arcs = Pie.generate(Pie.new(), @values)
    ring = Arc.new() |> Arc.inner_radius(50) |> Arc.pad_angle(0.002) |> Arc.corner_radius(2)
    {count, _} = Work.gate(fn -> Enum.map(arcs, &Arc.generate_path(ring, &1)) end)
    # Measured 2026-11-16 (macaw_frame#26): 114,498 reductions.
    assert count <= 125_948, "#{count} over the pin 125,948 (measured 114,498)"
  end

  test "Text.width/2 over 1,000 labels counts within its pin" do
    labels = for i <- 1..1000, do: "label #{i} " <> String.duplicate("x", rem(i, 17))
    {count, _} = Work.gate(fn -> Enum.map(labels, &Macaw.Draw.Text.width(&1, 11)) end)
    # Measured 2026-11-16 (macaw_frame#27): 24,910 reductions.
    assert count <= 27_401, "#{count} over the pin 27,401 (measured 24,910)"
  end

  test "Polygon.hull/1 over 10,000 points counts within its pin" do
    points = for i <- 1..10_000, do: {rem(i * 7919, 1009) * 1.0, rem(i * 104_729, 997) * 1.0}
    {count, _} = Work.gate(fn -> Macaw.Draw.Polygon.hull(points) end)
    # Measured 2026-11-16 (macaw_frame#27): 271,137 reductions.
    assert count <= 298_251, "#{count} over the pin 298,251 (measured 271,137)"
  end

  test "a line over 100,000 point tuples is within 1.15x of its curve alone, and an area within 1.15x of its two edges' curves, for every curve type" do
    bottom = Enum.reverse(for {x, _y} <- @wave, do: {x, 0})

    for type <- Curve.types() do
      {:ok, line} = Line.curve(Line.new(), type)
      {:ok, area} = Area.curve(Area.new(), type)
      {curve, _} = Work.gate(fn -> Curve.generate(type, @wave) end)

      {edges, _} =
        Work.gate(fn -> {Curve.generate(type, @wave), Curve.generate(type, bottom)} end)

      {drawn, _} = Work.gate(fn -> Line.generate_path(line, @wave) end)
      {filled, _} = Work.gate(fn -> Area.generate_path(area, @wave) end)
      assert drawn <= 1.15 * curve, "#{type}: line #{drawn}, curve #{curve}"
      assert filled <= 1.15 * edges, "#{type}: area #{filled}, edges #{edges}"
    end
  end
end
