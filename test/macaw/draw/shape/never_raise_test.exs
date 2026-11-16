defmodule Macaw.Draw.Shape.NeverRaiseTest do
  # Never-raise properties over generated points, angles, radii and degenerate inputs
  # (spec/14 §9, scales and shapes): every generator answers a value.
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Macaw.Draw.IR.Path
  alias Macaw.Draw.Scale

  alias Macaw.Draw.Shape.{
    Arc,
    Area,
    Band,
    Line,
    Needle,
    PercentileBand,
    Pie,
    Rose,
    Rule,
    Symbol,
    XBand
  }

  alias Macaw.Frame.Test.{Generators, Total}

  defp coordinate, do: one_of([Generators.number(), constant(nil), constant(:gap)])
  defp points, do: list_of(tuple({coordinate(), coordinate()}), max_length: 12)

  property "lines, areas, bands, rules, x-bands, percentile bands, roses and needles over generated points answer values" do
    linear = Scale.new!(:linear, domain: [0, 100], range: [0, 500])

    check all(
            data <- points(),
            type <- member_of(Macaw.Draw.Shape.Curve.types())
          ) do
      {:ok, line} = Line.curve(Line.new(), type)
      {:ok, area} = Area.curve(Area.new(), type)

      {:ok, band} =
        PercentileBand.curve(PercentileBand.new() |> PercentileBand.median(&elem(&1, 1)), type)

      assert %Path{} = Total.assert_total(&Line.generate_path/2, [line, data])
      assert %Path{} = Total.assert_total(&Area.generate_path/2, [area, data])
      assert %{} = Total.assert_total(&PercentileBand.generate_path/2, [band, data])
      assert is_list(Total.assert_total(&Band.generate/2, [Band.new(), data]))
      assert %Path{} = Total.assert_total(&Band.generate_path/2, [Band.new(), data])
      assert is_list(Total.assert_total(&Rule.generate/2, [Rule.scale(Rule.new(), linear), data]))

      assert is_list(
               Total.assert_total(&XBand.generate/2, [XBand.scale(XBand.new(), linear), data])
             )

      assert length(Total.assert_total(&Rose.generate/2, [Rose.new(), data])) == length(data)
      assert length(Total.assert_total(&Needle.generate/2, [Needle.new(), data])) == length(data)
    end
  end

  property "arcs, pies and symbols over generated radii, angles, pads and sizes answer values" do
    check all(
            r0 <- coordinate(),
            r1 <- coordinate(),
            a0 <- float(min: -20.0, max: 20.0),
            a1 <- float(min: -20.0, max: 20.0),
            pad <- float(min: -1.0, max: 7.0),
            corner <- float(min: -10.0, max: 1000.0),
            pad_radius <- one_of([constant(nil), float(min: 0.0, max: 1000.0)]),
            values <- list_of(coordinate(), max_length: 8),
            size <- one_of([Generators.number(), constant(:big)]),
            type <- member_of(Symbol.types())
          ) do
      arc =
        Arc.new()
        |> Arc.inner_radius(fn _ -> r0 end)
        |> Arc.outer_radius(fn _ -> r1 end)
        |> Arc.pad_angle(pad)
        |> Arc.corner_radius(corner)
        |> Arc.pad_radius(pad_radius)

      datum = %{start_angle: a0, end_angle: a1}
      assert %Path{} = Total.assert_total(&Arc.generate_path/2, [arc, datum])
      Total.assert_total(&Arc.centroid/2, [arc, datum])

      arcs = Total.assert_total(&Pie.generate/2, [Pie.pad_angle(Pie.new(), pad), values])
      assert length(arcs) == length(values)

      for arc_datum <- arcs,
          do: assert(%Path{} = Total.assert_total(&Arc.generate_path/2, [Arc.new(), arc_datum]))

      symbol = Symbol.type!(Symbol.new(), type) |> Symbol.size(fn _ -> size end)
      assert %Path{} = Total.assert_total(&Symbol.generate_path/2, [symbol, nil])
    end
  end
end
