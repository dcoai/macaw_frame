defmodule Macaw.Draw.Geo.ProjectionEdgeTest do
  # No point at the edge of a projection's domain raises (spec/09 §2.2, visualize D-149,
  # #566), and the rotation round-trips (§2.4, visualize D-44, D-129), copied from
  # visualize's projection edge, rotation and transverse Mercator tests and its clip
  # golden's rotation cases.
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Macaw.Draw.Geo.Projection
  alias Macaw.Frame.Test.{Golden, Total}

  @deg :math.pi() / 180

  defp unit(type, scale \\ 1) do
    {:ok, p} = Projection.new(type, scale: scale, translate: {0, 0})
    p
  end

  # The next float toward +∞ (`dir > 0`) or −∞, from the float's bits.
  defp ulp(x, dir) when x == 0, do: if(dir > 0, do: 5.0e-324, else: -5.0e-324)

  defp ulp(x, dir) do
    <<bits::64>> = <<x * 1.0::float>>
    step = if x > 0 == dir > 0, do: 1, else: -1
    <<next::float>> = <<bits + step::64>>
    next
  end

  defp nudged(v), do: [v * 1.0, ulp(v, 1), ulp(v, -1)]

  # geo-projection-edges
  @tag verifies: ["spec/09-draw-geo.md#geo-projection-edges"]
  test "every type's project and invert at both poles, the antimeridian, one ulp to either side of each, and each projected point moved one ulp in x and y answer a point or nil and never raise; no family calls math asin, acos or sqrt on a sphere quantity directly",
    do: edges_case()

  defp edges_case do
    assert ulp(1.0, 1) == 1.0000000000000002
    assert ulp(-90.0, -1) == -90.00000000000001

    for type <- Projection.types() do
      proj = unit(type)
      lats = Enum.flat_map([-90, 90, 0], &nudged/1)
      lons = Enum.flat_map([-180, 180, 0], &nudged/1)

      for lon <- lons, lat <- lats do
        case Total.assert_total(&Projection.project/3, [proj, lon, lat]) do
          nil ->
            :ok

          {x, y} ->
            assert is_float(x) and is_float(y), "#{type} #{lon} #{lat}"

            for xx <- nudged(x), yy <- nudged(y) do
              case Total.assert_total(&Projection.invert/3, [proj, xx, yy]) do
                nil -> :ok
                {ilon, ilat} -> assert is_number(ilon) and is_number(ilat)
              end
            end
        end
      end
    end

    # collignon inverts its own south pole (visualize #566).
    {x, y} = Projection.project(unit(:collignon), 0, -90)
    assert {x, y} == {0.0, 0.7341744237254846}
    assert {+0.0, -90.0} = Projection.invert(unit(:collignon), x, y)

    # mollweide places a latitude a ulp inside a pole.
    assert {x, y} = Projection.project(unit(:mollweide), 180, -89.99999999999999)
    assert_in_delta x, 0, 1.0e-9
    assert_in_delta y, :math.sqrt(2), 1.0e-9

    # loximuthal inverts its poles to the meridian x = 0.
    for lat <- [-90, 90] do
      {x, y} = Projection.project(unit(:loximuthal), 120, lat)
      assert {+0.0, ilat} = Projection.invert(unit(:loximuthal), x, y)
      assert round(ilat) == lat
    end

    # a point outside the domain is clamped as d3 clamps it.
    assert {_, lat} = Projection.invert(unit(:mollweide), 0, -2)
    assert_in_delta lat, 90, 1.0e-9
    assert {_, _} = Projection.invert(unit(:azimuthal_equal_area), 3, 0)

    # The families call the clamped inverse sine, cosine and square root of Geo.Math on
    # every quantity they compute; :math's own appear only on constants.
    offenders =
      for path <- Path.wildcard("lib/macaw/draw/geo/projection/*.ex"),
          {line, n} <- Enum.with_index(File.stream!(path), 1),
          line =~ ~r/:math\.(asin|acos)\(/ or
            (line =~ ~r/:math\.sqrt\(/ and not (line =~ ~r/^\s*@/)),
          do: "#{path}:#{n}"

    assert offenders == []
  end

  # Great-circle angular distance in degrees.
  defp distance({lon1, lat1}, {lon2, lat2}) do
    {l1, p1, l2, p2} = {lon1 * @deg, lat1 * @deg, lon2 * @deg, lat2 * @deg}
    sin_dlat = :math.sin((p2 - p1) / 2)
    sin_dlon = :math.sin((l2 - l1) / 2)
    a = sin_dlat * sin_dlat + :math.cos(p1) * :math.cos(p2) * sin_dlon * sin_dlon
    2 * :math.asin(min(1, :math.sqrt(a))) / @deg
  end

  # The point in the rotated frame, read off an equirectangular projection at unit scale.
  defp rotated({lambda, phi, gamma}, {lon, lat}) do
    proj = Projection.rotate(unit(:equirectangular), lambda, phi, gamma)
    {x, y} = Projection.project(proj, lon, lat)
    {x / @deg, -y / @deg}
  end

  defp round_trip(proj, {lon, lat}) do
    case Projection.project(proj, lon, lat) do
      nil -> nil
      {x, y} -> Projection.invert(proj, x, y)
    end
  end

  # A rotation is an isometry of the sphere, so the rotated round trip's error is bounded
  # by the unrotated round trip's at the rotated point: one standard for closed-form and
  # iterative inverses alike.
  defp assert_round_trip(type, {lambda, phi, gamma} = angles, point) do
    rotated_proj = Projection.rotate(unit(type, 100), lambda, phi, gamma)
    inner = rotated(angles, point)

    with back when back != nil <- round_trip(rotated_proj, point),
         raw_back when raw_back != nil <- round_trip(unit(type, 100), inner) do
      raw_error = distance(raw_back, inner)

      assert distance(back, point) <= raw_error + 1.0e-6,
             "#{type} rotate #{inspect(angles)}: #{inspect(point)} -> #{inspect(back)}"
    end
  end

  defp projection(
         %{"type" => type, "scale" => k, "translate" => [tx, ty], "rotate" => [l, p, g]} = spec
       ) do
    opts = [scale: k, translate: {tx, ty}, rotate: {l, p, g}, precision: 0]
    opts = if spec["clip_angle"], do: [{:clip_angle, spec["clip_angle"]} | opts], else: opts
    {:ok, proj} = Projection.new(type, opts)
    proj
  end

  # geo-projection-rotation-rule
  @tag verifies: ["spec/09-draw-geo.md#geo-projection-rotation-rule"]
  test "invert(project(p)) recovers p under any lambda, phi and gamma for every type but transverse Mercator; rotated points and their inverses match d3-geo's on the rotation cases of visualize's clip golden within 1e-9 where the inverse is closed-form",
    do: rotation_case()

  defp rotation_case do
    for type <- Projection.types(), type != :transverse_mercator do
      for {angles, point} <- [
            {{0, 90, 0}, {0, 0}},
            {{0, -90, 0}, {0, 0}},
            {{30, 90, 45}, {-30, 0}},
            {{180, -90, 0}, {0, 0}},
            {{30, 40, 25}, {10, 20}},
            {{-100, -35, 80}, {-45, -10}}
          ],
          do: assert_round_trip(type, angles, point)
    end

    for type <- [:equirectangular, :mercator, :orthographic, :azimuthal_equal_area, :albers],
        {{l, p, g}, point} <- [{{30, 40, 25}, {10, 20}}, {{-100, -35, 80}, {-45, -10}}] do
      back = round_trip(Projection.rotate(unit(type, 100), l, p, g), point)
      assert distance(back, point) < 1.0e-9, "#{type} -> #{inspect(back)}"
    end

    # lambda makes its meridian central.
    assert {x, _} = Projection.project(Projection.rotate(unit(:equirectangular), 30, 0), 30, 0)
    assert_in_delta x, 0, 1.0e-12

    # transverse Mercator's Snyder inverse holds on the golden grid (visualize D-51).
    for lon <- [-170, -60, 0, 60, 170], lat <- [-80, -30, 0, 30, 80] do
      {x, y} = Projection.project(unit(:transverse_mercator, 100), lon, lat)
      {ilon, ilat} = Projection.invert(unit(:transverse_mercator, 100), x, y)
      assert_in_delta ilon, lon, 1.0e-6
      assert_in_delta ilat, lat, 1.0e-6
    end

    rotations =
      "geo/clip.jsonl"
      |> Golden.path()
      |> File.stream!()
      |> Enum.reject(&String.starts_with?(&1, "#"))
      |> Enum.map(&JSON.decode!/1)
      |> Enum.filter(&Map.has_key?(&1, "points"))

    assert length(rotations) == 72

    for %{"projection" => spec, "points" => points, "projected" => projected} = c <- rotations do
      proj = projection(spec)

      for {[lon, lat], theirs, inverted} <- Enum.zip([points, projected, c["inverted"]]) do
        ours = Projection.project(proj, lon, lat)

        case theirs do
          nil ->
            assert ours == nil, "#{c["name"]} [#{lon}, #{lat}]: d3 drops it"

          [x, y] ->
            assert {ox, oy} = ours, "#{c["name"]} [#{lon}, #{lat}]"
            assert abs(ox - x) < 1.0e-9 and abs(oy - y) < 1.0e-9, "#{c["name"]} projected"

            if spec["type"] not in ~w(natural_earth equal_earth) do
              [ilon, ilat] = inverted
              assert {a, b} = Projection.invert(proj, x, y)
              assert abs(a - ilon) < 1.0e-9 and abs(b - ilat) < 1.0e-9, "#{c["name"]} inverted"
            end
        end
      end
    end
  end

  property "invert(project(p)) recovers p under generated rotations" do
    check all(
            type <- member_of(Projection.types() -- [:transverse_mercator]),
            angles <-
              {float(min: -180.0, max: 180.0), float(min: -90.0, max: 90.0),
               float(min: -180.0, max: 180.0)},
            point <- {float(min: -179.0, max: 179.0), float(min: -85.0, max: 85.0)},
            max_runs: 300
          ) do
      assert_round_trip(type, angles, point)
    end
  end

  property "project, invert, bounds, sphere and fit never raise over generated projection options and points" do
    check all(
            type <- one_of([member_of(Projection.types()), string(:alphanumeric)]),
            scale <- one_of([float(min: 1.0e-6, max: 1.0e9), integer(-5..5)]),
            rotate <-
              {float(min: -720.0, max: 720.0), float(min: -180.0, max: 180.0), integer(-90..90)},
            center <- {float(min: -400.0, max: 400.0), float(min: -120.0, max: 120.0)},
            parallels <-
              {float(min: -89.9, max: 89.9), one_of([constant(0), float(min: -89.9, max: 89.9)])},
            clip <- one_of([constant(nil), float(min: 0.001, max: 180.0)]),
            points <-
              list_of({float(min: -1.0e7, max: 1.0e7), float(min: -1.0e7, max: 1.0e7)},
                max_length: 4
              ),
            max_runs: 300
          ) do
      opts = [
        scale: scale,
        rotate: rotate,
        center: center,
        parallels: parallels,
        clip_angle: clip
      ]

      case Total.assert_total(&Projection.new/2, [type, opts]) do
        {:ok, p} ->
          for {a, b} <- points do
            Total.assert_total(&Projection.project/3, [p, a, b])
            Total.assert_total(&Projection.invert/3, [p, a, b])
          end

          Total.assert_total(&Projection.bounds/1, [p])
          Total.assert_total(&Projection.sphere/1, [p])

          Total.assert_total(&Projection.fit/4, [
            p,
            [[0, 0], [700, 450]],
            points,
            [min_span: 1000]
          ])

        {:error, faults} ->
          assert faults != []
      end
    end
  end
end
