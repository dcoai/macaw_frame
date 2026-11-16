defmodule Macaw.Draw.Geo.CostTest do
  # The geo row of the drawing library's absolute pins (spec/12 §8; spec/09 §13): each
  # count measured when its gate was written plus a tenth, with that count and its date
  # (spec/12 §1.2).
  use ExUnit.Case, async: true

  alias Macaw.Draw.Geo.{Path, Projection, Tiles, Viewport}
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

  # Natural Earth's 1:110m land (ne_110m_land v5.1.2, 127 polygons, 5,143 positions), copied
  # from visualize's examples/priv/geo/: the world fixture of spec/12 §8.
  @world "test/support/fixtures/geo/ne_110m_land.geojson" |> File.read!() |> JSON.decode!()

  # {measured, pinned}: the world's path at 700 × 450, measured on 2026-11-16
  # (macaw_frame#22).
  @world_pins %{equal_earth: {431_764, 474_941}, orthographic: {557_852, 613_638}}

  defp world_projection(:equal_earth),
    do: Projection.new(:equal_earth, scale: 136, translate: {350, 225})

  defp world_projection(:orthographic),
    do: Projection.new(:orthographic, scale: 220, translate: {350, 225}, rotate: {-30, -20})

  for type <- [:equal_earth, :orthographic] do
    @type_ type
    test "the world's geo path at 700 x 450 on #{type} counts within its pin" do
      {:ok, p} = world_projection(@type_)
      {:ok, g} = Path.new(projection: p)
      {count, path} = Work.gate(fn -> Path.path(g, @world) end)
      assert length(path.commands) > 3_000
      {measured, pin} = @world_pins[@type_]
      assert count <= pin, "#{count} over the pin #{pin} (measured #{measured})"
    end
  end

  # A Mercator view of London at zoom 12 on a 700 × 450 plot.
  defp city do
    k = 256 * 4096 / (2 * :math.pi())
    merc = :math.log(:math.tan(:math.pi() / 4 + 51.5 * :math.pi() / 360))

    {:ok, p} =
      Projection.new(:mercator, scale: k, center: {-0.13, 0}, translate: {350, 225 + k * merc})

    p
  end

  test "the tile cover at 700 x 450 counts within its pin" do
    p = city()
    {count, {:ok, tiles}} = Work.gate(fn -> Tiles.cover(p, {700, 450}) end)
    assert length(tiles) in 6..20
    # Measured 2026-11-16 (macaw_frame#23): 164 reductions.
    assert count <= 180, "#{count} over the pin 180 (measured 164)"
  end

  test "the viewport box at 700 x 450 counts within its pins, sampled and exact" do
    {:ok, ee} = Projection.new(:equal_earth, scale: 300, translate: {350, 225}, rotate: {-20, 0})
    {sampled, {:ok, _}} = Work.gate(fn -> Viewport.box(ee, {700, 450}) end)
    p = city()
    {exact, {:ok, _}} = Work.gate(fn -> Viewport.box(p, {700, 450}) end)
    # Measured 2026-11-16 (macaw_frame#23): 135,750 sampled, 71 exact.
    assert sampled <= 149_325, "sampled #{sampled} over the pin 149,325 (measured 135,750)"
    assert exact <= 78, "exact #{exact} over the pin 78 (measured 71)"
  end
end
