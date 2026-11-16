defmodule Macaw.Draw.Geo.CostTest do
  # The geo row of the drawing library's absolute pins (spec/12 §8; spec/09 §13): each
  # count measured when its gate was written plus a tenth, with that count and its date
  # (spec/12 §1.2).
  use ExUnit.Case, async: true

  alias Macaw.Draw.Geo.Projection
  alias Macaw.Frame.Test.Work

  @moduletag :gate

  @n 100_000
  @points for i <- 0..(@n - 1), do: {rem(i * 37, 360) - 180 + 0.5, rem(i * 11, 170) - 85 + 0.25}

  # {measured, pinned}: project/3 of 100,000 points for one type of each family, measured
  # on 2026-11-16 (macaw_frame#21).
  @project_pins %{
    mercator: {1_900_007, 2_090_008},
    orthographic: {2_400_144, 2_640_158},
    albers: {5_600_099, 6_160_109},
    mollweide: {6_153_271, 6_768_598},
    equal_earth: {2_600_007, 2_860_008}
  }

  for type <- [:mercator, :orthographic, :albers, :mollweide, :equal_earth] do
    @type_ type
    test "project/3 of 100,000 points on #{type} counts within its pin" do
      {:ok, p} = Projection.new(@type_)

      {count, _} =
        Work.gate(fn ->
          Enum.map(@points, fn {lon, lat} -> Projection.project(p, lon, lat) end)
        end)

      {measured, pin} = @project_pins[@type_]
      assert count <= pin, "#{count} over the pin #{pin} (measured #{measured})"
    end
  end
end
