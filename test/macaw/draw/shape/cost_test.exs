defmodule Macaw.Draw.Shape.CostTest do
  # The shapes row of spec/12 §8: each family's absolute reduction count at its reference
  # size, pinned beside the ratio gates of spec/07 §26. A pin is the count measured when
  # the gate was written plus a tenth (spec/12 §1.2), with that count and its date.
  use ExUnit.Case, async: true

  alias Macaw.Draw.Shape.{Arc, Area, Band, Curve, Line, Pie, Rule, XBand}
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
    # Measured 2026-11-18 (macaw_frame#111): 29,910 reductions, 5 a label over the 24,910
    # of 2026-11-16 (macaw_frame#27): a width on the resolved estimate costs
    # macaw_layers#63's constant of 3 over the estimate's own, and unwrapping its
    # {:ok, width} 2.
    assert count <= 32_901, "#{count} over the pin 32,901 (measured 29,910)"
  end

  test "Polygon.hull/1 over 10,000 points counts within its pin" do
    points = for i <- 1..10_000, do: {rem(i * 7919, 1009) * 1.0, rem(i * 104_729, 997) * 1.0}
    {count, _} = Work.gate(fn -> Macaw.Draw.Polygon.hull(points) end)
    # Measured 2026-11-16 (macaw_frame#27): 271,137 reductions.
    assert count <= 298_251, "#{count} over the pin 298,251 (measured 271,137)"
  end

  # The element generators state a ratio, linear in their data (spec/07 §26), and had no
  # absolute pin beside it; the listing gate asks for one (spec/12 §8), at the ratio's
  # larger size, 10,000 data.
  @spans for i <- 1..10_000, do: {i, i + 0.5}
  @rule_scale Macaw.Draw.Scale.new!(:linear, domain: [0, 10_000], range: [0, 800])

  test "Band over 10,000 spans counts within its pin" do
    {count, _} = Work.gate(fn -> Band.generate(Band.new(), @spans) end)
    # Measured 2026-11-17 (macaw_frame#76): 260,179 reductions.
    assert count <= 286_197, "#{count} over the pin 286,197 (measured 260,179)"
  end

  test "Rule over 10,000 values counts within its pin" do
    rule = Rule.scale(Rule.new(), @rule_scale)
    values = Enum.map(@spans, &elem(&1, 0))
    {count, _} = Work.gate(fn -> Rule.generate(rule, values) end)
    # Measured 2026-11-17 (macaw_frame#76): 850,251 reductions.
    assert count <= 935_277, "#{count} over the pin 935,277 (measured 850,251)"
  end

  test "XBand over 10,000 spans counts within its pin" do
    x_band = XBand.scale(XBand.new(), @rule_scale)
    {count, _} = Work.gate(fn -> XBand.generate(x_band, @spans) end)
    # Measured 2026-11-17 (macaw_frame#76): 710,262 reductions.
    assert count <= 781_289, "#{count} over the pin 781,289 (measured 710,262)"
  end

  # shapes-cost-rule
  @tag verifies: [
         "spec/07-draw-shapes.md#shapes-cost-rule",
         "spec/07-draw-shapes.md#shapes-cost"
       ]
  test "every curve type is linear in its points within 1.1x per decade of points; a line over 100,000 point tuples is within 1.15x of its curve alone, in reductions with ms beside; band, rule and x-band are linear in their data; text width reads no font",
    do: shapes_cost_rule()

  defp shapes_cost_rule do
    decade = Enum.take(@wave, 10_000)
    bottom = Enum.reverse(for {x, _y} <- @wave, do: {x, 0})

    for type <- Curve.types() do
      {small, _} = Work.gate(fn -> Curve.generate(type, decade) end)
      {:ok, line} = Line.curve(Line.new(), type)
      {:ok, area} = Area.curve(Area.new(), type)
      {curve, _} = Work.gate(fn -> Curve.generate(type, @wave) end)
      assert curve <= 11 * small, "#{type}: 100,000 points #{curve}, 10,000 #{small}"

      {edges, _} =
        Work.gate(fn -> {Curve.generate(type, @wave), Curve.generate(type, bottom)} end)

      {drawn, _} = Work.gate(fn -> Line.generate_path(line, @wave) end)
      {filled, _} = Work.gate(fn -> Area.generate_path(area, @wave) end)
      assert drawn <= 1.15 * curve, "#{type}: line #{drawn}, curve #{curve}"
      assert filled <= 1.15 * edges, "#{type}: area #{filled}, edges #{edges}"
    end

    # The element generators, and a scale they map through, per datum.
    scale = Macaw.Draw.Scale.new!(:linear, domain: [0, 10_000], range: [0, 800])
    spans = fn n -> for i <- 1..n, do: {i, i + 0.5} end

    for {name, generate} <- [
          band: &Band.generate(Band.new(), &1),
          rule: &Rule.generate(Rule.scale(Rule.new(), scale), Enum.map(&1, fn {a, _} -> a end)),
          x_band: &XBand.generate(XBand.scale(XBand.new(), scale), &1)
        ] do
      small = spans.(1_000)
      large = spans.(10_000)
      {a, _} = Work.gate(fn -> generate.(small) end)
      {b, _} = Work.gate(fn -> generate.(large) end)
      assert b <= 11 * a, "#{name}: 10,000 data #{b}, 1,000 #{a}"
    end

    # Text.width/2 reads no font: it calls macaw_layers' text seam (its estimate, and the
    # measurer a caller passes), its own checks and arithmetic alone, and costs its
    # grapheme count.
    {:ok, {Macaw.Draw.Text, [imports: imports]}} =
      :beam_lib.chunks(:code.which(Macaw.Draw.Text), [:imports])

    seam = [
      :erlang,
      Enum,
      Keyword,
      Macaw.Draw.Scale.Check,
      Macaw.Layers.Text,
      Macaw.Layers.Text.Estimate
    ]

    assert Enum.all?(imports, fn {m, _f, _a} -> m in seam end)
    # One measuring path (macaw_frame#111): the estimate is measured on a resolved
    # measurer like any other, never called directly; only its em is read.
    assert for({Macaw.Layers.Text.Estimate, f, a} <- imports, do: {f, a}) == [em: 0]

    {short, _} = Work.gate(fn -> Macaw.Draw.Text.width(String.duplicate("x", 100), 11) end)
    {long, _} = Work.gate(fn -> Macaw.Draw.Text.width(String.duplicate("x", 1000), 11) end)
    assert long <= 11 * short, "1,000 characters #{long}, 100 #{short}"
  end
end
