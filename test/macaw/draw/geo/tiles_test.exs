defmodule Macaw.Draw.Geo.TilesTest do
  # The slippy-map arithmetic (spec/09 §7) and the viewport (§8), held to the standard
  # slippy-map formulas computed independently here; copied from visualize's tiles test
  # and adapted to values in place of raises.
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Macaw.Draw.Geo.{Projection, Tiles, Viewport}
  alias Macaw.Data.Source.Request
  alias Macaw.Frame.Test.Total

  doctest Macaw.Draw.Geo.Tiles
  doctest Macaw.Draw.Geo.Viewport

  @tau 2 * :math.pi()

  defp world_px(lon, lat, z) do
    n = Integer.pow(2, z) * 256
    phi = lat * :math.pi() / 180

    {(lon + 180) / 360 * n,
     (1 - :math.log(:math.tan(phi) + 1 / :math.cos(phi)) / :math.pi()) / 2 * n}
  end

  defp slippy(lon, lat, z) do
    {x, y} = world_px(lon, lat, z)
    {floor(x / 256), floor(y / 256), x / 256 - floor(x / 256), y / 256 - floor(y / 256)}
  end

  # A Mercator projection whose world is `world` pixels wide with (lon0, lat0) at the plot
  # pixel (cx, cy), tile-aligned.
  defp view(lon0, lat0, world, {cx, cy}) do
    k = world / @tau
    merc = :math.log(:math.tan(:math.pi() / 4 + lat0 * :math.pi() / 360))

    {:ok, p} =
      Projection.new(:mercator, scale: k, center: {lon0, 0}, translate: {cx, cy + k * merc})

    p
  end

  defp proj(type, opts \\ []) do
    {:ok, p} = Projection.new(type, opts)
    p
  end

  # geo-tiles-aligned-rule
  @tag verifies: ["spec/09-draw-geo.md#geo-tiles-aligned-rule", "spec/09-draw-geo.md#geo-tiles"]
  test "aligned is ok for a mercator with zero center latitude, tilt and roll, and names the type, the center or the rotation otherwise, in that order",
    do: aligned_is_ok_for_a_mercator_with_zero_c_case()

  defp aligned_is_ok_for_a_mercator_with_zero_c_case do
    merc = proj(:mercator)
    assert Tiles.aligned(merc) == :ok
    assert Tiles.aligned(Projection.center(merc, 40, 0)) == :ok
    assert Tiles.aligned(Projection.rotate(merc, 40, 0)) == :ok

    assert Tiles.aligned(proj(:equirectangular, center: {0, 10})) ==
             {:error, {:type, :equirectangular}}

    assert Tiles.aligned(proj(:mercator, center: {0, 10}, rotate: {0, 5})) == {:error, :center}
    assert Tiles.aligned(Projection.rotate(merc, 0, 10)) == {:error, :rotate}
    assert Tiles.aligned(Projection.rotate(merc, 0, 0, 5)) == {:error, :rotate}
  end

  # geo-tiles-cover-rule
  @tag verifies: [
         "spec/09-draw-geo.md#geo-tiles-cover-rule",
         "spec/09-draw-geo.md#geo-tiles-zoom",
         "spec/09-draw-geo.md#geo-tiles-cover"
       ]
  test "zoom rounds to the nearest level clamped to max_zoom; cover answers the tiles of the stated column and row ranges in row-then-column order with wrapped columns, refuses an unaligned projection and a cover over max_tiles as values, and a point's slippy-map tile and fraction land on its projected pixel",
    do: cover_case()

  defp cover_case do
    for z <- [0, 3, 12, 17],
        do: assert(Tiles.zoom(view(0, 0, 256 * Integer.pow(2, z), {0, 0})) == z)

    at = fn factor -> Tiles.zoom(view(0, 0, 256 * 1024 * factor, {0, 0})) end
    assert {at.(1.3), at.(1.5), at.(:math.sqrt(2)), at.(0.75)} == {10, 11, 11, 10}
    assert Tiles.zoom(view(0, 0, 40, {0, 0})) == 0
    assert Tiles.zoom(view(0, 0, 256 * Integer.pow(2, 22), {0, 0})) == 19
    assert Tiles.zoom(view(0, 0, 256 * Integer.pow(2, 22), {0, 0}), max_zoom: 16) == 16
    assert {:error, [{[:max_zoom], _}]} = Tiles.zoom(proj(:mercator), max_zoom: -1)

    # London at zoom 12 in a 640 x 480 plot, against the slippy formulas.
    {lon0, lat0, z, {w, h}} = {-0.1276, 51.5072, 12, {640, 480}}
    {:ok, tiles} = Tiles.cover(view(lon0, lat0, 256 * Integer.pow(2, z), {w / 2, h / 2}), {w, h})
    {xc, yc} = world_px(lon0, lat0, z)
    {ox, oy} = {xc - w / 2, yc - h / 2}

    expected =
      for j <- floor(oy / 256)..(ceil((oy + h) / 256) - 1),
          i <- floor(ox / 256)..(ceil((ox + w) / 256) - 1),
          do: {z, i, j, i * 256 - ox, j * 256 - oy}

    assert length(tiles) == length(expected)
    assert Enum.map(tiles, & &1.x) |> Enum.uniq() == [2045, 2046, 2047]
    assert Enum.map(tiles, & &1.y) |> Enum.uniq() == [1361, 1362]

    for {tile, {ez, ex, ey, left, top}} <- Enum.zip(tiles, expected) do
      assert {tile.z, tile.x, tile.y} == {ez, ex, ey}
      assert_in_delta tile.left, left, 1.0e-6
      assert_in_delta tile.top, top, 1.0e-6
      assert_in_delta tile.size, 256, 1.0e-9
    end

    # A tile only touching the edge is out; rows stop at the poles; columns wrap.
    {:ok, four} = Tiles.cover(view(0, 0, 512, {256, 256}), {512, 512})
    assert Enum.map(four, &{&1.x, &1.y}) == [{0, 0}, {1, 0}, {0, 1}, {1, 1}]
    {:ok, wide} = Tiles.cover(view(180, 0, 512, {600, 450}), {1200, 900})
    assert Enum.uniq(Enum.map(wide, & &1.y)) == [0, 1]
    assert Enum.map(Enum.filter(wide, &(&1.y == 0)), & &1.x) == [1, 0, 1, 0, 1, 0]

    # A rotation's lambda shifts the map as the center's longitude does.
    by_center = view(30, 20, 256 * 64, {100, 100})

    assert Tiles.cover(by_center, {200, 200}) ==
             Tiles.cover(%{by_center | center: {0, 0}, rotate: {30, 0, 0}}, {200, 200})

    # Refusals are values.
    assert Tiles.cover(proj(:equirectangular), {100, 100}) == {:error, {:type, :equirectangular}}

    assert {:error, {:too_many_tiles, n}} =
             Tiles.cover(view(0, 0, 256 * 1024, {0, 0}), {9000, 9000})

    assert n > 1024
    assert {:ok, _} = Tiles.cover(view(0, 0, 256 * 1024, {0, 0}), {9000, 9000}, max_tiles: 2000)

    # A point's slippy tile and fraction land on its projected pixel.
    for {p, {w, h}} <- [
          {view(-0.1276, 51.5072, 256 * 4096, {320, 240}), {640, 480}},
          {view(13.4, 52.52, 256 * 4096 * 1.37, {300, 200}), {600, 400}},
          {view(-122.42, 37.77, 256 * 256 * 0.8, {250, 250}), {500, 500}}
        ] do
      {:ok, tiles} = Tiles.cover(p, {w, h})
      %{z: z} = hd(tiles)
      {c_lon, c_lat} = Projection.invert(p, w / 2, h / 2)

      for {dlon, dlat} <- [{0, 0}, {0.01, -0.007}, {-0.02, 0.013}] do
        {lon, lat} =
          {c_lon + dlon * 4096 / Integer.pow(2, z), c_lat + dlat * 4096 / Integer.pow(2, z)}

        {px, py} = Projection.project(p, lon, lat)
        {tx, ty, fx, fy} = slippy(lon, lat, z)
        tile = Enum.find(tiles, &(&1.x == tx and &1.y == ty))
        assert tile, "no tile #{z}/#{tx}/#{ty}"
        assert_in_delta tile.left + fx * tile.size, px, 1.0e-6
        assert_in_delta tile.top + fy * tile.size, py, 1.0e-6
      end
    end
  end

  # geo-tiles-values-rule
  @tag verifies: [
         "spec/09-draw-geo.md#geo-tiles-values-rule",
         "spec/09-draw-geo.md#geo-tiles-values"
       ]
  test "values answers z, wrapped x and y as decimal strings and s by the rem(x + y, n) rule when subdomains are given; check_template refuses {s} without subdomains and an unknown placeholder",
    do: values_answers_z_wrapped_x_and_y_as_deci_case()

  defp values_answers_z_wrapped_x_and_y_as_deci_case do
    assert Tiles.values(%{z: 12, x: 2046, y: 1361}, ["a", "b", "c"]) ==
             %{"z" => "12", "x" => "2046", "y" => "1361", "s" => "c"}

    assert Tiles.values(%{z: 3, x: 1, y: 2}, []) == %{"z" => "3", "x" => "1", "y" => "2"}

    subs = for x <- 0..2, y <- 0..1, do: Tiles.values(%{z: 1, x: x, y: y}, ["a", "b", "c"])["s"]
    assert subs == ["a", "b", "b", "c", "c", "a"]

    assert Tiles.check_template("https://{s}.tile.example/{z}/{x}/{y}.png", ["a"]) == :ok
    assert Tiles.check_template("https://tile.example/{z}/{x}/{y}.png?k=1", []) == :ok

    assert Tiles.check_template("https://{s}.t/{z}/{x}/{y}{r}.png", []) ==
             {:error, [{[:subdomains], :required}, {[:url], {:placeholder, "r"}}]}

    assert {:error, [{[1], {:type, :list}}]} = Tiles.check_template("x", nil)
  end

  # geo-viewport-box-rule
  @tag verifies: [
         "spec/09-draw-geo.md#geo-viewport-box-rule",
         "spec/09-draw-geo.md#geo-viewport",
         "spec/09-draw-geo.md#geo-viewport-box"
       ]
  test "a tile-aligned view answers its exact box, every longitude past 360 degrees and a crossing box when west exceeds east; a sampled view inverts the 33 by 33 grid, keeps only round-tripping pixels, includes a pole in view with every longitude, covers its longitudes by the shortest arc (an equirectangular map at scale 800 rotated -170 on a 600 by 300 plot crosses the antimeridian, west about 169 and east about -149 before padding, visualize's doctest), answers every longitude when no gap exceeds 22.5 degrees, pads outward by one grid step, and is empty when nothing is in view; every answer satisfies macaw_data's box?/1",
    do: box_case()

  defp box_case do
    # Exact: a Mercator 600 x 300 about (10, 20) at zoom 4.
    m = view(10, 20, 256 * 16, {300, 150})
    {:ok, box} = Viewport.box(m, {600, 300})
    {west, _} = Projection.invert(m, 0, 150)
    {east, _} = Projection.invert(m, 600, 150)
    {_, north} = Projection.invert(m, 300, 0)
    {_, south} = Projection.invert(m, 300, 300)
    assert_in_delta box.west, west, 1.0e-9
    assert_in_delta box.east, east, 1.0e-9
    assert_in_delta box.north, north, 1.0e-9
    assert_in_delta box.south, south, 1.0e-9
    assert Request.box?(box)

    # Past 360 degrees: every longitude; the latitudes clamped to the plane.
    {:ok, world} = Viewport.box(view(0, 0, 256, {300, 300}), {600, 600})
    assert %{west: -180, east: 180, north: n, south: s} = world
    assert_in_delta n, 85.0511, 1.0e-4
    assert_in_delta s, -85.0511, 1.0e-4

    # Crossing: centered on the antimeridian.
    {:ok, crossing} = Viewport.box(view(180, 0, 1024, {300, 150}), {600, 300})
    assert crossing.west > crossing.east and Request.box?(crossing)

    # Sampled: visualize's doctest, then one grid step of padding (600 / 32 px at 800).
    {:ok, p} =
      Projection.new(:equirectangular, scale: 800, rotate: {-170, 0}, translate: {300, 150})

    {:ok, sampled} = Viewport.box(p, {600, 300})
    step = 600 / 32 / 800 * 180 / :math.pi()
    assert round(sampled.west + step) == 169 and round(sampled.east - step) == -149
    assert_in_delta sampled.west, 168.5141 - step, 1.0e-3
    lat_step = 300 / 32 / 800 * 180 / :math.pi()
    assert_in_delta sampled.north, 300 / 2 / 800 * 180 / :math.pi() + lat_step, 1.0e-9

    # A globe with its north pole in view: every longitude, up to the pole.
    {:ok, globe} =
      Viewport.box(
        proj(:orthographic, scale: 140, translate: {300, 150}, rotate: {0, -60}),
        {600, 300}
      )

    assert %{west: -180, east: 180, north: 90} = globe

    # A whole globe: no gap over two grid steps, every longitude.
    {:ok, whole} =
      Viewport.box(proj(:orthographic, scale: 100, translate: {300, 150}), {600, 300})

    assert %{west: -180, east: 180} = whole

    # Nothing in view.
    assert Viewport.box(proj(:orthographic, scale: 100, translate: {3000, 150}), {600, 300}) ==
             {:error, :empty}

    # Margin widens it further.
    {:ok, wider} = Viewport.box(m, {600, 300}, margin: 2)
    assert_in_delta wider.west, box.west - 2, 1.0e-9
    assert_in_delta wider.north, box.north + 2, 1.0e-9

    for {:ok, b} <- [
          {:ok, box},
          {:ok, world},
          {:ok, crossing},
          {:ok, sampled},
          {:ok, globe},
          {:ok, whole},
          {:ok, wider}
        ],
        do: assert(Request.box?(b), inspect(b))
  end

  # geo-viewport-fit-rule
  @tag verifies: [
         "spec/09-draw-geo.md#geo-viewport-fit-rule",
         "spec/09-draw-geo.md#geo-viewport-fit"
       ]
  test "fit_box shows the box's corners and edge midpoints inside the padded plot, a crossing box whole, and box of the fitted view contains the given box",
    do: fit_box_shows_the_box_s_corners_and_edge_case()

  defp fit_box_shows_the_box_s_corners_and_edge_case do
    for {p, box} <- [
          {proj(:mercator), %{west: -10, south: 35, east: 30, north: 60}},
          {proj(:mercator), %{west: 170, south: -50, east: -170, north: -30}},
          {proj(:equal_earth), %{west: -20, south: -10, east: 50, north: 40}}
        ] do
      fitted = Viewport.fit_box(p, {600, 400}, box, padding: 20)
      east = if box.west > box.east, do: box.east + 360, else: box.east

      for lon <- [box.west, (box.west + east) / 2, east], lat <- [box.south, box.north] do
        {x, y} = Projection.project(fitted, lon, lat)
        assert x >= 20 - 1.0e-6 and x <= 580 + 1.0e-6 and y >= 20 - 1.0e-6 and y <= 380 + 1.0e-6
      end

      {:ok, seen} = Viewport.box(fitted, {600, 400})

      within = fn lon ->
        if seen.west <= seen.east,
          do: lon >= seen.west - 1.0e-6 and lon <= seen.east + 1.0e-6,
          else: lon >= seen.west or lon <= seen.east
      end

      assert seen.south <= box.south + 1.0e-6 and seen.north >= box.north - 1.0e-6
      assert within.(box.west) and within.(box.east)
    end

    assert {:error, [{[2], {:type, :box}}]} =
             Viewport.fit_box(proj(:mercator), {1, 1}, %{west: 1})
  end

  # geo-viewport-pan-zoom
  @tag verifies: [
         "spec/09-draw-geo.md#geo-viewport-pan-zoom",
         "spec/09-draw-geo.md#geo-viewport-interact"
       ]
  test "pan translates a flat map and turns a globe with phi clamped; zoom keeps the point under the pointer fixed, clamps to the scale range and snaps to native tile scales when asked",
    do: pan_translates_a_flat_map_and_turns_a_gl_case()

  defp pan_translates_a_flat_map_and_turns_a_gl_case do
    flat = proj(:mercator, scale: 200, translate: {300, 200})
    assert %{translate: {310, 195}} = Viewport.pan(flat, {10, -5})

    globe = proj(:orthographic, scale: 100, rotate: {10, 80, 0})
    turned = Viewport.pan(globe, {:math.pi() * 100 / 180 * 4, :math.pi() * 100 / 180 * 30})
    assert {l, 90, 0} = turned.rotate
    assert_in_delta l, 6, 1.0e-9

    zoomed = Viewport.zoom(flat, 2, {100, 50})
    assert zoomed.scale == 400
    {lon, lat} = Projection.invert(flat, 100, 50)
    {x, y} = Projection.project(zoomed, lon, lat)
    assert_in_delta x, 100, 1.0e-6
    assert_in_delta y, 50, 1.0e-6

    assert Viewport.zoom(flat, 1.0e12, {0, 0}).scale == 1.0e9
    assert Viewport.zoom(flat, 1.0e-6, {0, 0}).scale == 1
    assert Viewport.zoom(flat, 4, {0, 0}, scale_range: {1, 500}).scale == 500

    snapped = Viewport.zoom(flat, 1.1, {0, 0}, snap: true)
    z = :math.log2(2 * :math.pi() * snapped.scale / 256)
    assert_in_delta z, round(z), 1.0e-9

    assert %{scale: 225.0, translate: {480, 250}} =
             Viewport.zoom(proj(:orthographic), 1.5, {0, 0})

    assert {:error, [{[1], {:type, :positive_number}}]} = Viewport.zoom(flat, 0, {0, 0})
    assert {:error, [{[1], {:type, :pair}}]} = Viewport.pan(flat, :left)
  end

  property "tiles and the viewport answer values over generated views" do
    check all(
            type <-
              member_of([
                :mercator,
                :equirectangular,
                :orthographic,
                :natural_earth,
                :conic_conformal
              ]),
            scale <- float(min: 1.0e-3, max: 1.0e7),
            rotate <-
              {float(min: -360.0, max: 360.0),
               one_of([constant(0), float(min: -90.0, max: 90.0)])},
            translate <- {float(min: -1.0e5, max: 1.0e5), float(min: -1.0e5, max: 1.0e5)},
            size <- {integer(0..2000), integer(0..2000)},
            k <- float(min: 1.0e-3, max: 1.0e3),
            max_runs: 200
          ) do
      {:ok, p} = Projection.new(type, scale: scale, rotate: rotate, translate: translate)

      case Total.assert_total(&Viewport.box/3, [p, size, []]) do
        {:ok, box} -> assert Request.box?(box), inspect(box)
        {:error, :empty} -> :ok
      end

      Total.assert_total(&Tiles.cover/3, [p, size, []])
      Total.assert_total(&Tiles.zoom/2, [p, []])
      Total.assert_total(&Viewport.pan/2, [p, {3, 4}])
      Total.assert_total(&Viewport.zoom/4, [p, k, {5, 6}, [snap: true]])

      Total.assert_total(&Viewport.fit_box/4, [
        p,
        size,
        %{west: 170, south: -10, east: -170, north: 10},
        []
      ])
    end
  end
end
