defmodule Macaw.Draw.Geo.PathTest do
  # GeoJSON paths (spec/09 §4), the clip on the sphere (§3), circles (§5) and the graticule
  # (§6). The clip and circle goldens are d3-geo's own output, recorded by the one-off
  # oracles beside them in test/support/golden/geo/ (their headers name the command and
  # d3-geo's version), copied from visualize; no test runs node. The measures are
  # visualize's, recorded from its `Visualize.Geo.Path` on 2026-11-16.
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Macaw.Draw.Geo.{Circle, Graticule, Path, Projection}
  alias Macaw.Draw.IR
  alias Macaw.Frame.Test.{Golden, Total}

  doctest Macaw.Draw.Geo.Path
  doctest Macaw.Draw.Geo.Circle
  doctest Macaw.Draw.Geo.Graticule

  defp proj(type, opts) do
    {:ok, p} = Projection.new(type, opts)
    p
  end

  defp geo(projection) do
    {:ok, g} = Path.new(projection: projection)
    g
  end

  # The path's subpaths as `{kind, points}`: a `Z` makes the subpath a ring.
  defp subpaths(%IR.Path{commands: commands}) do
    commands
    |> Enum.reduce([], fn
      {:M, x, y}, acc -> [{"line", [{x, y}]} | acc]
      {:L, x, y}, [{kind, points} | acc] -> [{kind, [{x, y} | points]} | acc]
      :Z, [{_, points} | acc] -> [{"ring", points} | acc]
      {:A, _, _, _, _, _, _, _}, acc -> acc
    end)
    |> Enum.map(fn {kind, points} -> {kind, Enum.reverse(points)} end)
    |> Enum.reverse()
  end

  defp golden(name) do
    name
    |> Golden.path()
    |> File.stream!()
    |> Enum.reject(&String.starts_with?(&1, "#"))
    |> Enum.map(&JSON.decode!/1)
  end

  defp near?({a, b}, {c, d}, tolerance), do: abs(a - c) <= tolerance and abs(b - d) <= tolerance

  defp near?(a, b, tolerance) when is_number(a) and is_number(b),
    do: abs(a - b) <= tolerance

  defp near?(a, b, tolerance) when is_list(a) and is_list(b),
    do:
      length(a) == length(b) and
        Enum.all?(Enum.zip(a, b), fn {x, y} -> near?(x, y, tolerance) end)

  defp near?(a, b, _tolerance), do: a == b

  # ── §3 ────────────────────────────────────────────────────────────────────────────

  defp golden_projection(
         %{"type" => type, "scale" => k, "translate" => [tx, ty], "rotate" => [l, p, g]} = spec
       ) do
    opts = [scale: k, translate: {tx, ty}, rotate: {l, p, g}, precision: 0]
    proj(type, if(spec["clip_angle"], do: [{:clip_angle, spec["clip_angle"]} | opts], else: opts))
  end

  # d3 drops a ring's closing vertex where the clip leaves the ring whole and the library
  # keeps it (`Z` closes the ring either way), so a ring is compared without it.
  defp unclosed({"ring", [first | _] = points}) do
    if length(points) > 1 and near?(first, List.last(points), 1.0e-6),
      do: Enum.drop(points, -1),
      else: points
  end

  defp unclosed({"line", points}), do: points

  # geo-clip-golden
  @tag verifies: ["spec/09-draw-geo.md#geo-clip-golden"]
  test "lines and polygons across the seam, over and around a pole, with a hole, and Natural Earth land under rotated equirectangular and Natural Earth projections, and across circles of 60, 120 and 90 + 1e-6 degrees, through one, around the center and the antipode, wound the other way, with a hole, and land under rotated, tilted and rolled orthographic, stereographic and azimuthal-equidistant projections match d3-geo's output in visualize's clip golden",
    do: clip_golden_case()

  defp clip_golden_case do
    cases = Enum.reject(golden("geo/clip.jsonl"), &Map.has_key?(&1, "points"))
    assert length(cases) == 77

    for %{"name" => name, "projection" => spec, "geometry" => geometry, "output" => output} <-
          cases do
      ours = geo(golden_projection(spec)) |> Path.path(geometry) |> subpaths()

      theirs =
        for %{"kind" => kind, "points" => points} <- output,
            do: {kind, Enum.map(points, fn [x, y] -> {x, y} end)}

      assert Enum.map(ours, &elem(&1, 0)) == Enum.map(theirs, &elem(&1, 0)), name

      for {{a, b}, i} <- Enum.with_index(Enum.zip(ours, theirs)) do
        {a, b} = {unclosed(a), unclosed(b)}

        assert length(a) == length(b),
               "#{name} subpath #{i}: #{length(a)} points, d3 #{length(b)}"

        for {{p, q}, j} <- Enum.with_index(Enum.zip(a, b)),
            do: assert(near?(p, q, 1.0e-6), "#{name} #{i}.#{j}: #{inspect(p)}, d3 #{inspect(q)}")
      end
    end
  end

  defp equirectangular(lambda, precision \\ 0.5),
    do:
      proj(:equirectangular,
        scale: 100,
        translate: {480, 250},
        rotate: {lambda, 0},
        precision: precision
      )

  defp ring(lat, lons), do: Enum.map(lons ++ [hd(lons)], &[&1, lat])

  # geo-clip-pieces
  @tag verifies: [
         "spec/09-draw-geo.md#geo-clip-pieces",
         "spec/09-draw-geo.md#geo-clip",
         "spec/09-draw-geo.md#geo-clip-antimeridian",
         "spec/09-draw-geo.md#geo-clip-circle"
       ]
  test "a clipped line's pieces are separate subpaths never joined across the map; a ring cut nowhere is drawn as given; a polygon containing the clip start and crossing nothing is closed by the whole edge or circle; precision 0 draws the edge straight and any other samples it at most every degree",
    do: clip_pieces_case()

  defp clip_pieces_case do
    line = %{"type" => "LineString", "coordinates" => [[170, 10], [-170, 20]]}

    assert [{"line", [_, {x0, _}]}, {"line", [{x1, _}, _]}] =
             subpaths(Path.path(geo(equirectangular(0)), line))

    assert_in_delta x0, 480 + :math.pi() * 100, 1.0e-9
    assert_in_delta x1, 480 - :math.pi() * 100, 1.0e-9
    assert [{"line", [_, _]}] = subpaths(Path.path(geo(equirectangular(180)), line))

    over = %{"type" => "LineString", "coordinates" => [[60, 0], [120, 0], [60, 10]]}
    ortho = proj(:orthographic, scale: 100, translate: {0, 0})
    assert [{"line", [_, out]}, {"line", [back, _]}] = subpaths(Path.path(geo(ortho), over))
    radius = fn {x, y} -> :math.sqrt(x * x + y * y) end
    assert_in_delta radius.(out), 100, 1.0e-6
    assert_in_delta radius.(back), 100, 1.0e-6

    square = %{
      "type" => "Polygon",
      "coordinates" => [[[0, 0], [0, 10], [10, 10], [10, 0], [0, 0]]]
    }

    assert [{"ring", points}] = subpaths(Path.path(geo(equirectangular(0)), square))
    assert length(points) == 5 and hd(points) == List.last(points)

    # A ring around the south pole crossing nothing is closed by the whole seam edge.
    cap = %{"type" => "Polygon", "coordinates" => [ring(-70, [-135, -45, 45, 135])]}
    assert [{"ring", points}] = subpaths(Path.path(geo(equirectangular(0, 0)), cap))
    {xs, ys} = Enum.unzip(points)
    assert_in_delta Enum.min(xs), 480 - :math.pi() * 100, 1.0e-6
    assert_in_delta Enum.max(xs), 480 + :math.pi() * 100, 1.0e-6
    assert_in_delta Enum.max(ys), 250 + :math.pi() / 2 * 100, 1.0e-6

    # A ring wound anticlockwise under a circle is the rest of the sphere: the whole disc.
    rest = %{"type" => "Polygon", "coordinates" => [[[0, 0], [10, 0], [10, 10], [0, 10], [0, 0]]]}
    assert [{"ring", hole}, {"ring", disc}] = subpaths(Path.path(geo(ortho), rest))
    assert length(hole) == 5 and length(disc) == 181
    assert Enum.all?(disc, &(abs(radius.(&1) - 100) < 1.0e-6))

    # The seam is sampled every degree unless the precision is 0.
    cross = %{
      "type" => "Polygon",
      "coordinates" => [[[170, 10], [170, 40], [-170, 40], [-170, 10], [170, 10]]]
    }

    ne = proj(:natural_earth, scale: 100, translate: {480, 250})

    count = fn p ->
      p |> geo() |> Path.path(cross) |> subpaths() |> Enum.map(&length(elem(&1, 1)))
    end

    assert [a, b] = count.(ne)
    assert [a0, b0] = count.(Projection.precision(ne, 0))
    assert {a - a0, b - b0} == {30, 30}
  end

  # ── §4 ────────────────────────────────────────────────────────────────────────────

  @measures [
    {nil, 0, 96.0, [0, 0, 10, 10], {3.4, 3.4}, 12},
    {nil, 1, 10300.0, [-170, -20, 170, 40], {9.0, 3.0}, 12},
    {nil, 2, 0.0, [-150, 0, 150, 20], {50.0, 10.0}, 3},
    {nil, 3, 0.0, [0, 0, 30, 40], {9.857142857142858, 10.857142857142858}, 16},
    {nil, 4, 0.0, nil, nil, 0},
    {:equirectangular, 0, 292.4327229952323,
     [445.0934149601134, 232.5467074800567, 462.5467074800567, 250.0],
     {451.0275344168941, 244.0658805432193}, 12},
    {:equirectangular, 1, 2132.3219385069533,
     [410.18682992022684, 180.18682992022684, 776.705972839036, 284.9065850398866],
     {586.465084371654, 244.764012244017}, 12},
    {:equirectangular, 2, 0.0, [165.84073464102067, 215.09341496011342, 794.1592653589794, 250.0],
     {502.4399475256414, 231.66872352039192}, 7},
    {:equirectangular, 3, 0.0, [445.0934149601134, 180.18682992022684, 497.4532925199433, 250.0],
     {462.29737472977183, 231.0507109783473}, 16},
    {:equirectangular, 4, 0.0,
     [165.84073464102067, 92.92036732051034, 794.1592653589794, 407.0796326794897],
     {479.70938088311095, 250.14530955844631}, 1082},
    {:orthographic, 0, 921.551143236371,
     [398.4807753012208, 318.9692620785908, 428.55752193730785, 359.23962654520477],
     {409.45436029375463, 345.6720831148314}, 12},
    {:orthographic, 1, 922.2212359543628,
     [332.635182233307, 395.93740438925585, 367.364817766693, 427.5809831246028],
     {346.22319150690555, 414.9513972025643}, 6},
    {:orthographic, 2, 0.0, nil, nil, 0},
    {:orthographic, 3, 0.0, [400.0, 205.39570831192776, 447.98842233876957, 359.23962654520477],
     {419.0231067312976, 316.14735954946775}, 16},
    {:orthographic, 4, 0.0, [100.00000000000003, 100.00000000000003, 500.0, 500.0],
     {299.9999999999998, 299.4459833795013}, 362},
    {:natural_earth, 0, 575.926175977067, [480.0, 223.6188871627797, 502.7948726956719, 250.0],
     {487.73835029057807, 241.03191848369343}, 12},
    {:natural_earth, 1, 59663.85009816388,
     [71.65089927198096, 143.00060733252167, 888.349100728019, 302.83058295403157],
     {483.1103366554962, 190.86997991972214}, 79},
    {:natural_earth, 2, 0.0, [70.33312006538472, 197.16941704596846, 889.6668799346153, 250.0],
     {528.158776263847, 221.23392726219217}, 7},
    {:natural_earth, 3, 0.0, [480.0, 144.13925461367074, 543.0822178752965, 250.0],
     {501.62585269246716, 221.30800131917107}, 16},
    {:natural_earth, 4, 0.0,
     [69.69229147790503, 36.6414239904106, 890.307708522095, 463.3585760095894],
     {479.79108838223607, 250.1973714856739}, 1082}
  ]

  defp measured_geometries do
    [
      %{
        "type" => "Polygon",
        "coordinates" => [
          [[0, 0], [0, 10], [10, 10], [10, 0], [0, 0]],
          [[2, 2], [4, 2], [4, 4], [2, 4], [2, 2]]
        ]
      },
      %{
        "type" => "MultiPolygon",
        "coordinates" => [
          [[[170, 10], [170, 40], [-170, 40], [-170, 10], [170, 10]]],
          [[[-20, -20], [-20, -10], [-10, -10], [-10, -20], [-20, -20]]]
        ]
      },
      %{"type" => "LineString", "coordinates" => [[150, 0], [-150, 10], [150, 20]]},
      %{
        "type" => "FeatureCollection",
        "features" => [
          %{"type" => "Feature", "geometry" => %{"type" => "Point", "coordinates" => [30, 40]}},
          %{"type" => "Feature", "geometry" => nil},
          %{
            "type" => "Feature",
            "geometry" => %{
              "type" => "GeometryCollection",
              "geometries" => [
                %{"type" => "MultiPoint", "coordinates" => [[1, 2], [3, 4]]},
                %{
                  "type" => "MultiLineString",
                  "coordinates" => [[[0, 0], [5, 5]], [[10, 10], [20, 15]]]
                }
              ]
            }
          }
        ]
      },
      %{"type" => "Sphere"}
    ]
  end

  defp measured_projection(nil), do: nil

  defp measured_projection(:equirectangular),
    do: proj(:equirectangular, scale: 100, translate: {480, 250}, rotate: {20, 0})

  defp measured_projection(:orthographic),
    do: proj(:orthographic, scale: 200, translate: {300, 300}, rotate: {-30, -20})

  defp measured_projection(:natural_earth),
    do: proj(:natural_earth, scale: 150, translate: {480, 250})

  # geo-path-draw-rule
  @tag verifies: [
         "spec/09-draw-geo.md#geo-path-draw-rule",
         "spec/09-draw-geo.md#geo-path",
         "spec/09-draw-geo.md#geo-path-input",
         "spec/09-draw-geo.md#geo-path-draw",
         "spec/09-draw-geo.md#geo-path-measures"
       ]
  test "points, lines, polygons, multi-geometries, collections, features and the sphere draw as stated; a nil-projected point and a nil geometry draw nothing; malformed parts are skipped and reported by check/1; area, bounds and centroid match visualize's; path_and_centroid equals path and centroid",
    do: path_draw_case()

  defp path_draw_case do
    geometries = measured_geometries()

    for {type, i, area, bounds, centroid, commands} <- @measures do
      g = geo(measured_projection(type))
      geometry = Enum.at(geometries, i)
      label = "#{type} #{i}"
      assert near?(Path.area(g, geometry), area, 1.0e-6), label
      assert near?(Path.bounds(g, geometry), bounds, 1.0e-6), label
      assert near?(Path.centroid(g, geometry), centroid, 1.0e-6), label
      assert length(Path.path(g, geometry).commands) == commands, label

      assert Path.path_and_centroid(g, geometry) ==
               {Path.path(g, geometry), Path.centroid(g, geometry)}
    end

    # A point is a circle of point_radius: M, two arcs and Z.
    {:ok, planar} = Path.new(point_radius: 2)
    point = %{"type" => "Point", "coordinates" => [10, 20]}

    assert Path.path(planar, point).commands ==
             [{:M, 8, 20}, {:A, 2, 2, 0, 1, 1, 12, 20}, {:A, 2, 2, 0, 1, 1, 8, 20}, :Z]

    assert IR.Path.to_string(Path.path(planar, point)) == "M8,20A2,2,0,1,1,12,20A2,2,0,1,1,8,20Z"

    # A point the projection clips draws nothing; so does a nil geometry and the sphere
    # without a projection.
    ortho = geo(proj(:orthographic, []))
    assert Path.path(ortho, %{"type" => "Point", "coordinates" => [180, 0]}).commands == []
    assert Path.path(planar, %{"type" => "Feature", "geometry" => nil}).commands == []
    assert Path.path(planar, %{"type" => "Sphere"}).commands == []

    # A malformed part is skipped and reported at its path; the rest still draws.
    bad = %{
      "type" => "FeatureCollection",
      "features" => [
        %{
          "type" => "Feature",
          "geometry" => %{"type" => "LineString", "coordinates" => [[0, 0], ["a", 1]]}
        },
        %{
          "type" => "Feature",
          "geometry" => %{"type" => "Polygon", "coordinates" => [[[0, 0], [1]]]}
        },
        %{"type" => "Feature", "geometry" => %{"type" => "Hexagon", "coordinates" => []}},
        %{"type" => "Feature", "geometry" => %{"type" => "Point", "coordinates" => 5}},
        %{
          "type" => "Feature",
          "geometry" => %{"type" => "MultiPoint", "coordinates" => [[1, 1], nil, [2, 2]]}
        },
        7
      ]
    }

    assert Path.check(bad) ==
             {:error,
              [
                {["features", 0, "geometry", "coordinates", 1], {:type, :position}},
                {["features", 1, "geometry", "coordinates", 0, 1], {:type, :position}},
                {["features", 2, "geometry", "type"], {:unknown, :geometry, "Hexagon"}},
                {["features", 3, "geometry", "coordinates"], {:type, :coordinates}},
                {["features", 4, "geometry", "coordinates", 1], {:type, :position}},
                {["features", 5], {:type, :geometry}}
              ]}

    assert for({:M, x, y} <- Path.path(planar, bad).commands, do: {x + 2, y}) == [{1, 1}, {2, 2}]
    assert Path.area(planar, bad) == 0.0
    assert Path.check(Enum.at(geometries, 3)) == :ok
    assert Path.positions(bad) == [{0, 0}, {0, 0}, {1, 1}, {2, 2}]
    assert Path.positions(%{"type" => "Point", "coordinates" => [1, nil]}) == []
  end

  # geo-path-project-columns
  @tag verifies: [
         "spec/09-draw-geo.md#geo-path-project-columns",
         "spec/09-draw-geo.md#geo-path-columns"
       ]
  test "point and geometry projection keep every row, clipped ones with nil positions, leave out only bad data, and answer the centroid beside the path; a {lon, lat} :point value in the geometry column is placed as a point with a nil path",
    do: project_columns_case()

  defp project_columns_case do
    ortho = proj(:orthographic, scale: 100, translate: {0, 0})

    assert %{"row" => [0, 1, 3], "x" => [x0, nil, x3], "y" => [y0, nil, y3]} =
             Path.project_points(ortho, [0, 180, nil, 10, 20], [0, 0, 5, 0, "a"])

    assert {x0, y0} == Projection.project(ortho, 0, 0)
    assert {x3, y3} == Projection.project(ortho, 10, 0)
    assert {:error, [{[2], {:length, 2}}]} = Path.project_points(ortho, [1, 2], [1])

    square = %{
      "type" => "Polygon",
      "coordinates" => [[[0, 0], [0, 10], [10, 10], [10, 0], [0, 0]]]
    }

    behind = %{"type" => "Polygon", "coordinates" => [[[170, 0], [175, 5], [175, 0], [170, 0]]]}

    columns =
      Path.project_geometries(ortho, [square, behind, {10, 0}, {180, 0}, "x", 3, {1, nil}])

    assert columns["row"] == [0, 1, 2, 3]
    assert [%IR.Path{} = path, nil, nil, nil] = columns["path"]
    {:ok, g} = Path.new(projection: ortho)
    assert {^path, {cx, cy}} = Path.path_and_centroid(g, square)
    assert Enum.take(columns["x"], 2) == [cx, nil] and Enum.take(columns["y"], 2) == [cy, nil]
    assert Enum.at(columns["x"], 2) == elem(Projection.project(ortho, 10, 0), 0)
    assert Enum.at(columns["x"], 3) == nil
  end

  # ── §5 ────────────────────────────────────────────────────────────────────────────

  # geo-circle-golden
  @tag verifies: ["spec/09-draw-geo.md#geo-circle-golden", "spec/09-draw-geo.md#geo-circle"]
  test "for ten centers, eight radii including 0, 90, 179, 200 and -30, and precisions 6, 7, 45, 0, 2 and 0.5, every position equals d3-geo's geoCircle in visualize's circle golden within 1e-9 degrees; a negative precision is a fault",
    do: circle_golden_case()

  defp circle_golden_case do
    cases = golden("geo/circle.jsonl")
    assert length(cases) == 10 * 8 * 4 + 3 * 3 * 2

    for %{"center" => center, "radius" => r, "precision" => p, "ring" => ring} <- cases do
      assert {:ok, %{"type" => "Polygon", "coordinates" => [ours]}} =
               Circle.polygon(center: center, radius: r, precision: p)

      assert length(ours) == length(ring)

      for {[a, b], [c, d]} <- Enum.zip(ours, ring),
          do: assert(abs(a - c) <= 1.0e-9 and abs(b - d) <= 1.0e-9, inspect({center, r, p}))
    end

    assert Circle.polygon() ==
             Circle.polygon(%{"center" => [0, 0], "radius" => 90, "precision" => 6})

    assert {:ok, %{"coordinates" => [ring]}} = Circle.polygon()
    assert length(ring) == 61

    assert {:error, [{[:precision], {:type, :non_negative_number}}]} =
             Circle.polygon(precision: -1)

    assert {:error, [{[:center], {:type, :pair}}, {[:radius], {:type, :number}}]} =
             Circle.polygon(center: 1, radius: "r")
  end

  # ── §6 ────────────────────────────────────────────────────────────────────────────

  # geo-graticule-rule
  @tag verifies: [
         "spec/09-draw-geo.md#geo-graticule-rule",
         "spec/09-draw-geo.md#geo-graticule",
         "spec/09-draw-geo.md#geo-graticule-options",
         "spec/09-draw-geo.md#geo-graticule-lines"
       ]
  test "the default lines are d3-geo's meridians and parallels in order with meridians sampled at precision; minor lines skip major positions; the outline is the closed major extent; extent and step set both and the minor; an inverted extent is a fault",
    do: graticule_case()

  defp graticule_case do
    {:ok, g} = Graticule.new()
    lines = Graticule.lines(g)

    firsts =
      Enum.map(lines, fn %{"type" => "LineString", "coordinates" => [first | _]} -> first end)

    major_meridians = Enum.map([-180, -90, 0, 90], &[&1 * 1.0, -90 + 1.0e-6])
    minor_meridians = for x <- -170..170//10, rem(x, 90) != 0, do: [x * 1.0, -80 - 1.0e-6]
    minor_parallels = for y <- -80..80//10, y != 0, do: [-180, y * 1.0]

    assert near?(
             firsts,
             major_meridians ++ [[-180, 0]] ++ minor_meridians ++ minor_parallels,
             1.0e-9
           )

    # A meridian sampled every 2.5 degrees from -90 + ε, ending on 90 - ε.
    [%{"coordinates" => meridian} | _] = lines
    assert length(meridian) == 73
    assert near?(Enum.at(meridian, 1), [-180, -87.5 + 1.0e-6], 1.0e-9)
    assert near?(List.last(meridian), [-180, 90 - 1.0e-6], 1.0e-12)

    assert Graticule.multi_line(g) == %{
             "type" => "MultiLineString",
             "coordinates" => Enum.map(lines, & &1["coordinates"])
           }

    assert Graticule.ten() == Graticule.multi_line(g)

    %{"type" => "Polygon", "coordinates" => [outline]} = Graticule.outline(g)
    assert hd(outline) == List.last(outline)
    assert near?(hd(outline), [-180, -90 + 1.0e-6], 1.0e-12)
    assert length(outline) == length(Enum.uniq(outline)) + 1

    {:ok, small} = Graticule.new(extent: [[-10, -10], [10, 10]], step: [5, 5], precision: 5)

    assert small.extent_major == [[-10, -10], [10, 10]] and
             small.extent_minor == [[-10, -10], [10, 10]]

    assert small.step_minor == [5, 5] and small.step_major == [90, 360]

    %{"coordinates" => [small_outline]} = Graticule.outline(small)

    assert near?(
             Enum.take(small_outline, 6),
             [[-10, -10], [-10, -5], [-10, 0], [-10, 5], [-10, 10], [-5, 10]],
             0
           )

    assert length(small_outline) == 17

    assert {:error, [{[:extent], :inverted}, {[:step_minor], {:type, :positive_pair}}]} =
             Graticule.new(%{"extent" => [[10, 0], [0, 10]], "step_minor" => [0, 1]})
  end

  # ── Never raise ─────────────────────────────────────────────────────────────────────

  defp position,
    do:
      one_of([
        list_of(one_of([float(min: -400.0, max: 400.0), integer(-200..200)]), max_length: 3),
        constant(nil),
        integer()
      ])

  defp geometry(depth) do
    leaves = [
      fixed_map(%{"type" => constant("Point"), "coordinates" => position()}),
      fixed_map(%{
        "type" => constant("LineString"),
        "coordinates" => list_of(position(), max_length: 6)
      }),
      fixed_map(%{
        "type" => constant("Polygon"),
        "coordinates" => list_of(list_of(position(), max_length: 8), max_length: 3)
      }),
      fixed_map(%{
        "type" => member_of(~w(MultiPoint MultiLineString MultiPolygon Wat)),
        "coordinates" => term()
      }),
      constant(%{"type" => "Sphere"}),
      Macaw.Frame.Test.Generators.any()
    ]

    if depth == 0,
      do: one_of(leaves),
      else:
        one_of(
          leaves ++
            [
              fixed_map(%{
                "type" => constant("GeometryCollection"),
                "geometries" => list_of(geometry(depth - 1), max_length: 3)
              }),
              fixed_map(%{
                "type" => constant("Feature"),
                "geometry" => one_of([constant(nil), geometry(depth - 1)])
              }),
              fixed_map(%{
                "type" => constant("FeatureCollection"),
                "features" => list_of(geometry(depth - 1), max_length: 3)
              })
            ]
        )
  end

  property "every Path function answers a value over generated GeoJSON, malformed and degenerate, under every clip" do
    projections = [
      nil,
      proj(:equirectangular, rotate: {30, 10, 5}),
      proj(:orthographic, rotate: {-40, -30}),
      proj(:natural_earth, precision: 0),
      proj(:conic_conformal, center: {10, 40})
    ]

    check all(geojson <- geometry(2), projection <- member_of(projections), max_runs: 300) do
      g = geo(projection)

      for fun <- [
            &Path.path/2,
            &Path.path_and_centroid/2,
            &Path.area/2,
            &Path.bounds/2,
            &Path.centroid/2
          ],
          do: Total.assert_total(fun, [g, geojson])

      assert Total.assert_total(&Path.check/1, [geojson]) == :ok or
               match?({:error, [_ | _]}, Path.check(geojson))

      Total.assert_total(&Path.positions/1, [geojson])
      Total.assert_total(&Path.project_geometries/2, [projection, [geojson, {1, 2}]])
    end
  end
end
