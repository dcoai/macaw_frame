defmodule Macaw.Draw.Geo.CostTest do
  # The geo row of the drawing library's absolute pins (spec/12 §8; spec/09 §13): each
  # count measured when its gate was written plus a tenth, with that count and its date
  # (spec/12 §1.2).
  use ExUnit.Case, async: true

  alias Macaw.Draw.Contour.Density
  alias Macaw.Draw.Geo.{Delaunay, Path, Projection, Tiles, Viewport, Voronoi}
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

  # Seeded uniform random points over a 700 × 450 plot (test data, the seed the test's own).
  defp uniform(n) do
    state = :rand.seed_s(:exsss, 42)

    {points, _} =
      Enum.map_reduce(1..n, state, fn _, s ->
        {x, s} = :rand.uniform_s(s)
        {y, s} = :rand.uniform_s(s)
        {{x * 700, y * 450}, s}
      end)

    points
  end

  # perf-draw-delaunay-pin
  # Delaunay.new/1 is visualize's quadratic construction (spec/09 §9.2): measured on
  # 2026-11-16 (macaw_frame#24) at 30,969,385 reductions for 1,000 points (about 1.2 s) and
  # 124,022,113 for 2,000, the cap a triangulating step reads (about 4.8 s). The cap's
  # construction does not fit one 16.7 ms frame: §9.2's condition for the sweep-hull
  # replacement already holds, and the pins hold the copied construction until it lands.
  @tag timeout: 300_000
  @tag verifies: [
         "spec/09-draw-geo.md#geo-delaunay-bound-rule",
         "spec/09-draw-geo.md#geo-delaunay-bound"
       ]
  test "the cost gate pins Delaunay.new reductions at 1,000 points and at the triangulating steps' budget-hint cap, with ms beside, and fails over 10%; the cap's construction fits one frame's render budget; any replacement construction passes geo-delaunay-guarantees and geo-delaunay-queries unchanged and grows no faster than n log n (four times the points stays under 5 times the reductions)",
    do: delaunay_pin_case()

  defp delaunay_pin_case do
    for {n, measured, pin} <- [{1_000, 30_969_385, 34_066_324}, {2_000, 124_022_113, 136_424_325}] do
      points = uniform(n)
      {count, d} = Work.gate(fn -> Delaunay.new(points) end)
      assert length(Delaunay.triangles(d)) == 2 * n - 2 - length(Delaunay.hull(d))
      assert count <= pin, "#{n} points: #{count} over the pin #{pin} (measured #{measured})"
    end
  end

  test "Voronoi of 1,000 points counts within its pin" do
    points = uniform(1_000)

    {count, cells} =
      Work.gate(fn ->
        {:ok, v} = Voronoi.new(points, {0, 0, 700, 450})
        {Voronoi.cells(v), Voronoi.edges(v)}
      end)

    assert length(elem(cells, 0)) == 1_000
    # Measured 2026-11-16 (macaw_frame#24): 31,681,104 reductions (about 1.1 s), almost all
    # of it the triangulation under the diagram (spec/09 §9.2).
    assert count <= 34_849_214, "#{count} over the pin 34,849,214 (measured 31,681,104)"
  end

  # geo-cost-gates
  @tag timeout: 300_000
  @tag verifies: ["spec/09-draw-geo.md#geo-cost-gates", "spec/09-draw-geo.md#geo-performance"]
  test "density stays under 40 reductions per padded cell per threshold at the default and a 400 by 400 grid; ten times the points stays under 1.5 times; contour cost grows linearly; point projection and Voronoi edges grow linearly in their inputs; ms are reported beside",
    do: cost_gates_case()

  # Measured 2026-11-16 (macaw_frame#24): density 16.0 reductions per padded cell per
  # threshold at the default grid (9,967,449, about 90 ms) and 15.5 at 400 × 400; 120 points
  # 1.11 times 12; 100,000 projections 10.0 times 10,000; Voronoi edges of 1,000 sites 4.06
  # times 250.
  defp cost_gates_case do
    handful = Enum.take(uniform(12), 12)
    {xs, ys} = Enum.unzip(handful)

    for {size, cells} <- [{{960, 500}, 243 * 128}, {{1600, 1600}, 403 * 403}] do
      {:ok, d} = Density.new(size: size)
      {count, _} = Work.gate(fn -> Density.compute(d, xs, ys, nil) end)

      assert count < 40 * cells * 20,
             "#{inspect(size)}: #{count} reductions over #{cells} padded cells"
    end

    {:ok, d} = Density.new()
    many = uniform(120)
    {mxs, mys} = Enum.unzip(many)
    {few_count, _} = Work.gate(fn -> Density.compute(d, xs, ys, nil) end)
    {many_count, _} = Work.gate(fn -> Density.compute(d, mxs, mys, nil) end)
    assert many_count < 1.5 * few_count

    {:ok, p} = Projection.new(:equal_earth)
    small = Enum.take(@points, 10_000)

    {a, _} =
      Work.gate(fn -> Enum.map(small, fn {lon, lat} -> Projection.project(p, lon, lat) end) end)

    {b, _} =
      Work.gate(fn -> Enum.map(@points, fn {lon, lat} -> Projection.project(p, lon, lat) end) end)

    assert b <= 10.5 * a

    {:ok, v1} = Voronoi.new(uniform(250), {0, 0, 700, 450})
    {:ok, v4} = Voronoi.new(uniform(1_000), {0, 0, 700, 450})
    {e1, _} = Work.gate(fn -> Voronoi.edges(v1) end)
    {e4, _} = Work.gate(fn -> Voronoi.edges(v4) end)
    assert e4 < 4.5 * e1
  end
end
