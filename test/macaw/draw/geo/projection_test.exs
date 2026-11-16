defmodule Macaw.Draw.Geo.ProjectionTest do
  # Projections (spec/09 §2): the types and their golden, the struct and its setters, the
  # pipeline, the clip test, bounds, sphere and fitting. The projections golden is
  # visualize's own projection golden, its lines copied unchanged, compared within 1e-9
  # rather than byte for byte: a number written to nine decimals moves by the last digit
  # where an expression is reordered.
  use ExUnit.Case, async: true

  alias Macaw.Draw.Geo.Projection
  alias Macaw.Frame.Test.Golden

  defp unit(type, opts \\ []) do
    {:ok, p} = Projection.new(type, Keyword.merge([scale: 100, translate: {0, 0}], opts))
    p
  end

  defp lines(name) do
    name
    |> Golden.path()
    |> File.read!()
    |> String.split("\n", trim: true)
    |> Enum.reject(&String.starts_with?(&1, "#"))
  end

  defp close?(a, b, tolerance \\ 1.0e-9), do: abs(a - b) <= tolerance

  # geo-projection-types-rule
  @tag verifies: ["spec/09-draw-geo.md#geo-projection-types-rule"]
  test "types/0 lists the 38 types in family order; new reads a type by atom or spelling and refuses an unknown one as a fault; every type matches d3-geo's projected points on visualize's projection golden within 1e-9",
    do: types_0_lists_the_38_types_in_family_ord_case()

  defp types_0_lists_the_38_types_in_family_ord_case do
    families = [
      ~w(mercator equirectangular transverse_mercator cylindrical_equal_area miller gall_peters)a,
      ~w(orthographic stereographic azimuthal_equal_area azimuthal_equidistant gnomonic)a,
      ~w(albers conic_conformal conic_equal_area conic_equidistant polyconic bonne)a,
      ~w(mollweide sinusoidal eckert1 eckert2 eckert3 eckert4 eckert5 eckert6 hammer
         kavrayskiy7 wagner4 wagner6 fahey collignon loximuthal)a,
      ~w(natural_earth equal_earth robinson winkel_tripel aitoff van_der_grinten)a
    ]

    assert Projection.types() == List.flatten(families)
    assert length(Projection.types()) == 38

    for type <- Projection.types() do
      assert Projection.new(type) == Projection.new(Atom.to_string(type))
    end

    assert Projection.new("wat") == {:error, [{[:type], {:unknown, :projection, "wat"}}]}
    assert Projection.new(:wat) == {:error, [{[:type], {:unknown, :projection, "wat"}}]}
    assert {:error, [{[:type], {:type, :projection}}]} = Projection.new(42)

    recorded = lines("projections.txt")
    assert length(recorded) == 38 * 81

    for line <- recorded do
      [head, tail] = String.split(line, " -> ")
      [type, lon, lat] = String.split(head)
      proj = unit(type)
      {lon, lat} = {String.to_integer(lon), String.to_integer(lat)}

      case String.split(tail, " | ") do
        ["nil"] ->
          assert Projection.project(proj, lon, lat) == nil, line

        [xy, inverse] ->
          [x, y] = xy |> String.split() |> Enum.map(&String.to_float/1)
          assert {px, py} = Projection.project(proj, lon, lat), line
          assert close?(px, x) and close?(py, y), "#{line}: #{px} #{py}"

          case inverse do
            "nil" ->
              assert Projection.invert(proj, px, py) == nil

            text ->
              [ilon, ilat] = text |> String.split() |> Enum.map(&String.to_float/1)
              assert {a, b} = Projection.invert(proj, px, py)
              assert close?(a, ilon) and close?(b, ilat), "#{line}: #{a} #{b}"
          end
      end
    end

    covered = recorded |> Enum.map(&hd(String.split(&1))) |> Enum.uniq() |> Enum.sort()
    assert covered == Projection.types() |> Enum.map(&Atom.to_string/1) |> Enum.sort()
  end

  @tag verifies: ["spec/09-draw-geo.md#geo-projection-types"]
  test "family/1 answers each type's internal family module and :error for anything else" do
    for type <- Projection.types(), do: assert({:ok, _module} = Projection.family(type))
    assert {:ok, Macaw.Draw.Geo.Projection.Azimuthal} = Projection.family(:orthographic)
    assert {:ok, Macaw.Draw.Geo.Projection.Compromise} = Projection.family(:equal_earth)
    assert Projection.family(:wat) == :error
    assert Projection.family("mercator") == :error
  end

  @tag verifies: ["spec/09-draw-geo.md#geo-projection-struct"]
  test "new/2 checks every option at once by spelling, fills the defaults, and the setters change one field or answer a type fault",
    do: new_2_checks_every_option_at_once_by_spe_case()

  defp new_2_checks_every_option_at_once_by_spe_case do
    assert {:ok, %Projection{type: :mercator, scale: 150, translate: {480, 250}} = p} =
             Projection.new()

    assert p.center == {0, 0} and p.rotate == {0, 0, 0} and p.clip_angle == nil
    assert p.precision == 0.5 and p.parallels == {29.5, 45.5}

    assert {:ok, q} =
             Projection.new("albers", %{
               "scale" => 300,
               "translate" => [10, 20],
               "rotate" => [96, 0],
               "parallels" => [20, 50]
             })

    assert {q.scale, q.translate, q.rotate, q.parallels} == {300, {10, 20}, {96, 0, 0}, {20, 50}}

    assert {:error, faults} =
             Projection.new(:mercator,
               scale: 0,
               translate: :x,
               center: [1],
               rotate: {1, 2, 3, 4},
               clip_angle: 200,
               precision: -1,
               parallels: {95, 0},
               wat: 1
             )

    assert faults == [
             {[:center], {:type, :pair}},
             {[:clip_angle], {:type, :clip_angle}},
             {[:parallels], {:type, :parallels}},
             {[:precision], {:type, :non_negative_number}},
             {[:rotate], {:type, :rotation}},
             {[:scale], {:type, :positive_number}},
             {[:translate], {:type, :pair}},
             {[:wat], :unknown_key}
           ]

    assert {:error, [{[], {:type, :options}}]} = Projection.new(:mercator, 5)
    assert {:ok, %{clip_angle: nil}} = Projection.new(:orthographic, clip_angle: nil)

    assert %{scale: 2} = Projection.scale(p, 2)
    assert {:error, [{[], {:type, :positive_number}}]} = Projection.scale(p, -2)
    assert {:error, [{[], {:type, :projection}}]} = Projection.scale(:p, 2)
    assert %{translate: {1, 2}} = Projection.translate(p, 1, 2)
    assert {:error, [{[2], {:type, :number}}]} = Projection.translate(p, 1, "2")
    assert %{center: {3, 4}} = Projection.center(p, 3, 4)
    assert %{rotate: {5, 6, 0}} = Projection.rotate(p, 5, 6)
    assert %{rotate: {5, 6, 7}} = Projection.rotate(p, 5, 6, 7)
    assert {:error, [{[3], {:type, :number}}]} = Projection.rotate(p, 5, 6, nil)
    assert %{clip_angle: 45} = Projection.clip_angle(p, 45)
    assert %{clip_angle: nil} = Projection.clip_angle(p, nil)
    assert {:error, [{[], {:type, :clip_angle}}]} = Projection.clip_angle(p, 0)
    assert %{precision: 0} = Projection.precision(p, 0)
    assert {:error, [{[], {:type, :non_negative_number}}]} = Projection.precision(p, -1)
    assert %{parallels: {10, 20}} = Projection.parallels(p, 10, 20)
    assert {:error, [{[2], {:type, :latitude}}]} = Projection.parallels(p, 10, 90)
  end

  @tag verifies: ["spec/09-draw-geo.md#geo-projection-pipeline"]
  test "project rotates, subtracts the center, tests the clip, projects and scales with y flipped; invert reverses it without the clip test",
    do: project_rotates_subtracts_the_center_tes_case()

  defp project_rotates_subtracts_the_center_tes_case do
    p = unit(:equirectangular)
    assert {x, y} = Projection.project(p, 45, 30)
    assert close?(x, 45 * :math.pi() / 180 * 100) and close?(y, -30 * :math.pi() / 180 * 100)
    assert {lon, lat} = Projection.invert(p, x, y)
    assert close?(lon, 45) and close?(lat, 30)

    {:ok, shifted} =
      Projection.new(:equirectangular, scale: 1, translate: {10, 20}, center: {5, 0})

    assert {x, y} = Projection.project(shifted, 5, 0)
    assert close?(x, 10) and close?(y, 20)

    o = unit(:orthographic)
    assert Projection.project(o, 180, 0) == nil
    assert {_lon, _lat} = Projection.invert(o, 50, 0)
    assert Projection.invert(o, 150, 0) == nil

    assert {:error, [{[1], {:type, :number}}]} = Projection.project(p, "a", 0)
    assert {:error, [{[2], {:type, :number}}]} = Projection.invert(p, 0, nil)
  end

  # geo-projection-clip-test-rule
  @tag verifies: ["spec/09-draw-geo.md#geo-projection-clip-test-rule"]
  test "a point beyond clip_angle projects to nil with the 1e-9 tolerance; nil and 180 clip nothing; each azimuthal type starts with d3-geo's default angle",
    do: a_point_beyond_clip_angle_projects_to_ni_case()

  defp a_point_beyond_clip_angle_projects_to_ni_case do
    defaults = %{
      orthographic: 90 + 1.0e-6,
      stereographic: 142,
      gnomonic: 60,
      azimuthal_equal_area: 180 - 1.0e-3,
      azimuthal_equidistant: 180 - 1.0e-3
    }

    for type <- Projection.types() do
      {:ok, p} = Projection.new(type)
      assert p.clip_angle == Map.get(defaults, type), "#{type}"
    end

    p = unit(:equirectangular, clip_angle: 30)
    assert Projection.project(p, 30, 0) != nil
    assert Projection.project(p, 30 + 1.0e-8, 0) != nil
    assert Projection.project(p, 30.001, 0) == nil
    assert Projection.project(p, 0, -31) == nil

    for angle <- [nil, 180] do
      q = Projection.clip_angle(p, angle)
      assert Projection.project(q, 179, 0) != nil
      assert Projection.project(q, 0, 89) != nil
    end
  end

  # geo-projection-fit-rule
  @tag verifies: ["spec/09-draw-geo.md#geo-projection-fit-rule"]
  test "bounds and sphere match visualize's for every type; fit centers the points' projected bounds in the padded box filling the tighter axis, keeps center and rotate, handles one point and none; min_span adds the four points so the view spans at least the span in meters; fit_extent is the approximate fit",
    do: bounds_and_sphere_match_visualize_s_for_case()

  defp bounds_and_sphere_match_visualize_s_for_case do
    recorded = lines("geo/outlines.txt")
    assert length(recorded) == 2 * 38

    for line <- recorded do
      [type, l, ph, g, "bounds" | rest] = String.split(line)
      {bounds, ["sphere", n | sphere]} = Enum.split(rest, 4)
      [l, ph, g] = Enum.map([l, ph, g], &String.to_integer/1)
      p = Projection.rotate(unit(type), l, ph, g)

      for {a, b} <- Enum.zip(Projection.bounds(p), Enum.map(bounds, &String.to_float/1)),
          do: assert(close?(a, b, 1.0e-6), "#{line}: bounds #{a}")

      s = Projection.sphere(p)
      assert length(s) == String.to_integer(n), line
      {sx, sy} = Enum.reduce(s, {0.0, 0.0}, fn {x, y}, {a, b} -> {a + x, b + y} end)
      {fx, fy} = hd(s)
      {mx, my} = Enum.at(s, div(length(s), 2))

      for {a, b} <- Enum.zip([sx, sy, fx, fy, mx, my], Enum.map(sphere, &String.to_float/1)),
          do: assert(close?(a, b, 1.0e-5), "#{line}: sphere #{a} vs #{b}")
    end

    assert [-100, -100, 100, 100] ==
             Projection.bounds(unit(:orthographic, clip_angle: 1))
             |> Enum.map(&round/1)

    # fit: the projected bounds fill the padded box on the tighter axis, centered.
    {:ok, m} = Projection.new(:mercator, center: {0, 0}, rotate: {10, 0})
    points = [{-20, -10}, {30, 40}, {0, 5}]
    fitted = Projection.fit(m, [[0, 0], [400, 200]], points, padding: 10)
    assert fitted.center == m.center and fitted.rotate == m.rotate
    xys = Enum.map(points, fn {lon, lat} -> Projection.project(fitted, lon, lat) end)
    {xs, ys} = Enum.unzip(xys)
    {x0, x1} = Enum.min_max(xs)
    {y0, y1} = Enum.min_max(ys)
    assert close?(y0, 10, 1.0e-6) and close?(y1, 190, 1.0e-6)
    assert close?((x0 + x1) / 2, 200, 1.0e-6) and x1 - x0 <= 380 + 1.0e-6

    # one point: the scale is kept and the point is centered; none: unchanged.
    one = Projection.fit(m, [[0, 0], [400, 200]], [{12, 34}])
    assert one.scale == m.scale
    assert {cx, cy} = Projection.project(one, 12, 34)
    assert close?(cx, 200, 1.0e-6) and close?(cy, 100, 1.0e-6)
    assert Projection.fit(m, [[0, 0], [400, 200]], []) == m
    assert Projection.fit(m, [[0, 0], [400, 200]], [{nil, 3}]) == m

    # min_span: two coincident points span at least the span in meters on both axes.
    spanned = Projection.fit(m, [[0, 0], [400, 400]], [{5, 50}, {5, 50}], min_span: 10_000)
    {:ok, inv} = {:ok, spanned}
    {lon0, _} = Projection.invert(inv, 0, 200)
    {_, lat_bottom} = Projection.invert(inv, 200, 400)
    {lon1, _} = Projection.invert(inv, 400, 200)
    {_, lat_top} = Projection.invert(inv, 200, 0)
    meters_per_degree = 6_371_008.8 * :math.pi() / 180
    assert (lon1 - lon0) * meters_per_degree * :math.cos(50 * :math.pi() / 180) >= 10_000 - 1
    assert (lat_top - lat_bottom) * meters_per_degree >= 10_000 - 1

    assert {:error, [{[:min_span], {:type, :non_negative_number}}]} =
             Projection.fit(m, [[0, 0], [1, 1]], points, min_span: -1)

    # A slot of geometries is fitted as one of points: its positions at any depth.
    geometries = %{
      "type" => "FeatureCollection",
      "features" => [
        %{"type" => "Feature", "geometry" => %{"type" => "Point", "coordinates" => [-20, -10]}},
        %{
          "type" => "Feature",
          "geometry" => %{"type" => "LineString", "coordinates" => [[30, 40], [0, 5], [nil, 3]]}
        }
      ]
    }

    assert Macaw.Draw.Geo.Path.positions(geometries) == points

    assert Projection.fit(m, [[0, 0], [400, 200]], Macaw.Draw.Geo.Path.positions(geometries),
             padding: 10
           ) == fitted

    # fit_extent: the approximate fit.
    e = Projection.fit_extent(m, [[0, 0], [200, 100]], [[-10, -5], [10, 5]])
    assert e.center == {0.0, 0.0} and e.translate == {100.0, 50.0}

    assert close?(
             e.scale,
             min(200 / (20 * :math.pi() / 180), 100 / (10 * :math.pi() / 180)) * 0.95
           )
  end
end
