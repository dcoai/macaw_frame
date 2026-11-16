defmodule Macaw.Draw.Geo.DelaunayTest do
  # Delaunay triangulation (spec/09 §9) and Voronoi cells (§10), copied from visualize's
  # Delaunay test and adapted. The visualize triangles and interior edges below were
  # recorded from visualize's `Visualize.Geo.Delaunay` and `Voronoi` on 2026-11-16 over the
  # same 25 points.
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Macaw.Draw.Geo.{Delaunay, Voronoi}
  alias Macaw.Draw.IR
  alias Macaw.Frame.Test.Total

  doctest Macaw.Draw.Geo.Delaunay
  doctest Macaw.Draw.Geo.Voronoi

  @visualize_triangles [
    0,
    2,
    13,
    11,
    0,
    13,
    8,
    6,
    14,
    6,
    12,
    14,
    10,
    8,
    14,
    9,
    7,
    15,
    1,
    3,
    16,
    3,
    5,
    16,
    4,
    6,
    17,
    0,
    11,
    17,
    11,
    9,
    17,
    9,
    15,
    17,
    15,
    4,
    17,
    2,
    10,
    18,
    5,
    13,
    18,
    13,
    2,
    18,
    16,
    5,
    18,
    6,
    8,
    19,
    0,
    17,
    19,
    17,
    6,
    19,
    1,
    7,
    20,
    7,
    9,
    20,
    8,
    10,
    21,
    10,
    2,
    21,
    2,
    0,
    21,
    0,
    19,
    21,
    19,
    8,
    21,
    9,
    11,
    22,
    3,
    1,
    22,
    1,
    20,
    22,
    20,
    9,
    22,
    6,
    4,
    23,
    12,
    6,
    23,
    4,
    15,
    23,
    11,
    13,
    24,
    13,
    5,
    24,
    5,
    3,
    24,
    3,
    22,
    24,
    22,
    11,
    24
  ]
  @visualize_edges [
    {{24.095, 54.495}, {24.83, 57.68}},
    {{24.095, 54.495}, {31.905, 41.005}},
    {{31.905, 41.005}, {52.152, 49.342}},
    {{31.905, 41.005}, {31.095, 37.495}},
    {{48.22, 81.70333333333333}, {46.095, 72.495}},
    {{48.22, 81.70333333333333}, {66.78, 84.79666666666667}},
    {{66.78, 84.79666666666667}, {73.848, 76.158}},
    {{85.22, 34.70333333333333}, {83.095, 25.495}},
    {{85.22, 34.70333333333333}, {77.78, 43.79666666666667}},
    {{35.095, 13.495000000000001}, {35.83, 16.68}},
    {{35.095, 13.495000000000001}, {16.905, 6.005}},
    {{72.095, 66.495}, {73.91, 74.36}},
    {{72.095, 66.495}, {53.905, 59.005}},
    {{72.095, 66.495}, {79.905, 53.005}},
    {{52.152, 49.342}, {59.22, 40.70333333333333}},
    {{52.152, 49.342}, {52.09, 51.14}},
    {{59.22, 40.70333333333333}, {57.095, 31.495}},
    {{59.22, 40.70333333333333}, {77.78, 43.79666666666667}},
    {{77.78, 43.79666666666667}, {79.905, 53.005}},
    {{4.420000000000002, 27.57}, {8.74, 28.29}},
    {{4.420000000000002, 27.57}, {16.905, 6.005}},
    {{46.095, 72.495}, {27.905, 65.005}},
    {{46.095, 72.495}, {53.905, 59.005}},
    {{52.09, 51.14}, {53.905, 59.005}},
    {{52.09, 51.14}, {27.17, 61.82}},
    {{97.56, 0.5099999999999998}, {83.095, 25.495}},
    {{97.56, 0.5099999999999998}, {64.17, 14.82}},
    {{83.095, 25.495}, {64.905, 18.005}},
    {{20.095, 78.495}, {27.905, 65.005}},
    {{24.83, 57.68}, {27.17, 61.82}},
    {{27.17, 61.82}, {27.905, 65.005}},
    {{57.095, 31.495}, {38.905, 24.005}},
    {{57.095, 31.495}, {64.905, 18.005}},
    {{61.83, 10.68}, {64.17, 14.82}},
    {{61.83, 10.68}, {38.17, 20.82}},
    {{64.17, 14.82}, {64.905, 18.005}},
    {{73.91, 74.36}, {73.848, 76.158}},
    {{31.095, 37.495}, {8.74, 28.29}},
    {{31.095, 37.495}, {38.905, 24.005}},
    {{8.74, 28.29}, {35.83, 16.68}},
    {{35.83, 16.68}, {38.17, 20.82}},
    {{38.17, 20.82}, {38.905, 24.005}}
  ]

  @points for i <- 1..25, do: {rem(i * 37, 100) + 0.5, rem(i * 53, 100) + 0.25}

  defp orient({ax, ay}, {bx, by}, {cx, cy}), do: (bx - ax) * (cy - ay) - (by - ay) * (cx - ax)

  defp circumcircle({ax, ay}, {bx, by}, {cx, cy}) do
    d = 2 * ((bx - ax) * (cy - ay) - (by - ay) * (cx - ax))
    b2 = (bx - ax) * (bx - ax) + (by - ay) * (by - ay)
    c2 = (cx - ax) * (cx - ax) + (cy - ay) * (cy - ay)
    ux = ax + ((cy - ay) * b2 - (by - ay) * c2) / d
    uy = ay + ((bx - ax) * c2 - (cx - ax) * b2) / d
    {ux, uy, :math.sqrt((ux - ax) * (ux - ax) + (uy - ay) * (uy - ay))}
  end

  defp assert_delaunay(d) do
    pts = List.to_tuple(d.points)

    for [i, j, k] <- Delaunay.triangles(d) do
      assert orient(elem(pts, i), elem(pts, j), elem(pts, k)) > 0,
             "#{inspect([i, j, k])} is not CCW"

      {ux, uy, r} = circumcircle(elem(pts, i), elem(pts, j), elem(pts, k))

      for {{x, y}, p} <- Enum.with_index(d.points), p not in [i, j, k] do
        assert :math.sqrt((x - ux) * (x - ux) + (y - uy) * (y - uy)) >= r * (1 - 1.0e-9),
               "point #{p} lies inside the circumcircle of #{inspect([i, j, k])}"
      end
    end
  end

  defp assert_hull_convex(d) do
    pts = List.to_tuple(d.points)
    n = length(d.hull)

    for i <- 0..(n - 1)//1 do
      [a, b, c] = Enum.map(0..2, &elem(pts, Enum.at(d.hull, rem(i + &1, n))))
      assert orient(a, b, c) >= 0
    end
  end

  defp assert_halfedges(d) do
    tris = List.to_tuple(d.triangles)
    he = List.to_tuple(d.halfedges)
    assert tuple_size(he) == tuple_size(tris)
    to = fn e -> elem(tris, 3 * div(e, 3) + rem(rem(e, 3) + 1, 3)) end

    for e <- 0..(tuple_size(he) - 1)//1, (opposite = elem(he, e)) != -1 do
      assert elem(he, opposite) == e
      assert elem(tris, opposite) == to.(e) and to.(opposite) == elem(tris, e)
    end

    boundary = for e <- 0..(tuple_size(he) - 1)//1, elem(he, e) == -1, do: {elem(tris, e), to.(e)}
    hull_edges = d.hull |> Enum.chunk_every(2, 1, [hd(d.hull)]) |> Enum.map(&List.to_tuple/1)
    assert Enum.sort(boundary) == Enum.sort(hull_edges)
  end

  defp guarantees(points) do
    d = Delaunay.new(points)
    n = length(points)
    [p0, p1 | rest] = points

    if Enum.all?(rest, &(orient(p0, p1, &1) == 0)) do
      assert d.triangles == [] and length(d.hull) == 2
    else
      assert length(d.triangles) == 3 * (2 * n - 2 - length(d.hull))
      assert_delaunay(d)
      assert_hull_convex(d)
      assert_halfedges(d)
      assert d.triangles |> Enum.uniq() |> Enum.sort() == Enum.to_list(0..(n - 1))
    end
  end

  # geo-delaunay-guarantees-rule
  @tag verifies: [
         "spec/09-draw-geo.md#geo-delaunay-guarantees-rule",
         "spec/09-draw-geo.md#geo-delaunay-guarantees"
       ]
  test "for random and grid inputs the triangulation is Delaunay, covers the hull, has 2n - 2 - h counter-clockwise triangles with halfedges paired and unpaired exactly on the hull; fewer than three, collinear, duplicate and empty inputs answer as stated",
    do: guarantees_case()

  defp guarantees_case do
    check(
      all(
        points <-
          uniq_list_of({float(min: 0.0, max: 100.0), float(min: 0.0, max: 100.0)},
            min_length: 3,
            max_length: 60
          ),
        max_runs: 60
      ),
      do: guarantees(points)
    )

    guarantees(for x <- 0..6, y <- 0..5, do: {x * 10, y * 10})
    guarantees(@points)
    assert Delaunay.new(@points).triangles == @visualize_triangles

    assert %{triangles: [], halfedges: [], hull: []} = Delaunay.new([])
    assert %{triangles: [], hull: [0]} = Delaunay.new([{1, 1}])
    assert %{triangles: [], hull: [0, 1]} = Delaunay.new([{1, 1}, {2, 2}])
    assert %{triangles: [], hull: [0, 2]} = Delaunay.new([{0, 0}, {5, 5}, {10, 10}, {2, 2}])

    d = Delaunay.new([{0, 0}, {0, 0}, {10, 0}, {0, 10}, {10, 0}])
    assert length(Delaunay.triangles(d)) == 1
    assert d.triangles |> Enum.uniq() |> Enum.sort() == [0, 2, 3]
    assert d.hull == [0, 2, 3]

    collinear_first = Delaunay.new([{0, 0}, {10, 0}, {20, 0}, {5, 0}, {10, 10}, {-5, 0}, {30, 0}])
    assert collinear_first.triangles |> Enum.uniq() |> Enum.sort() == Enum.to_list(0..6)
    assert_halfedges(collinear_first)

    assert {:error, [{[1], {:type, :point}}]} = Delaunay.new([{0, 0}, {nil, 1}])
  end

  # geo-delaunay-queries-rule
  @tag verifies: [
         "spec/09-draw-geo.md#geo-delaunay-queries-rule",
         "spec/09-draw-geo.md#geo-delaunay-queries"
       ]
  test "neighbors, find with nil outside, hull order and the triangle and hull columns answer as stated, vertices naming input rows; the hull column has no row for fewer than three hull points",
    do: queries_case()

  defp queries_case do
    d = Delaunay.new([{0, 0}, {100, 0}, {50, 100}, {25, 50}, {75, 50}])
    assert Delaunay.hull(d) == [0, 1, 4, 2, 3]
    assert Delaunay.points(d) == [{0, 0}, {100, 0}, {50, 100}, {25, 50}, {75, 50}]
    assert [0, 2, 4] -- Delaunay.neighbors(d, 3) == []
    assert Delaunay.neighbors(d, 3) == Enum.uniq(Delaunay.neighbors(d, 3))
    assert is_integer(Delaunay.find(d, {30, 30}))
    assert Delaunay.find(d, {90, 90}) == nil

    rows = [10, 11, 12, 13, 14]
    triangles = Delaunay.columns(d, :triangles, rows)
    assert triangles["index"] == Enum.to_list(0..(length(Delaunay.triangles(d)) - 1))

    assert triangles["vertices"] ==
             Enum.map(Delaunay.triangles(d), fn tri -> Enum.map(tri, &Enum.at(rows, &1)) end)

    assert [%IR.Path{commands: [{:M, _, _}, {:L, _, _}, {:L, _, _}, :Z]} | _] = triangles["path"]
    assert Delaunay.columns(d, "triangles", rows) == triangles
    assert %{"path" => [hull]} = Delaunay.columns(d, :hull, rows)
    assert hull == Delaunay.hull_path(d)
    assert length(hull.commands) == 6 and List.last(hull.commands) == :Z
    assert Delaunay.columns(Delaunay.new([{1, 1}, {2, 2}]), :hull, [0, 1]) == %{"path" => []}
    assert Delaunay.hull_path(Delaunay.new([])) == %IR.Path{}
    assert length(Delaunay.triangles_path(d).commands) == 4 * length(Delaunay.triangles(d))
    assert {:error, [{[2], {:length, 5}}]} = Delaunay.columns(d, :hull, [1])
    assert {:error, [{[1], {:unknown, :output, "mesh"}}]} = Delaunay.columns(d, "mesh", rows)
  end

  defp nearest(points, {x, y}) do
    points
    |> Enum.with_index()
    |> Enum.min_by(fn {{px, py}, _} -> (px - x) * (px - x) + (py - y) * (py - y) end)
    |> elem(1)
  end

  # Whether `{x, y}` lies in the convex polygon (inclusive, with a tolerance).
  defp inside?([], _p), do: false

  defp inside?(polygon, {x, y}) do
    polygon
    |> Enum.zip(tl(polygon) ++ [hd(polygon)])
    |> Enum.all?(fn {{ax, ay}, {bx, by}} ->
      (bx - ax) * (y - ay) - (by - ay) * (x - ax) >= -1.0e-6
    end)
  end

  defp assert_tiles_bounds(v, points) do
    cells = Voronoi.cells(v)

    for x <- 0..100//5, y <- 0..100//5 do
      i = nearest(points, {x, y})

      assert inside?(Enum.at(cells, i), {x, y}),
             "{#{x}, #{y}} is not in the cell of its nearest site #{i}"
    end
  end

  # geo-voronoi-rule
  @tag verifies: [
         "spec/09-draw-geo.md#geo-voronoi-rule",
         "spec/09-draw-geo.md#geo-voronoi-cells",
         "spec/09-draw-geo.md#geo-voronoi-columns"
       ]
  test "interior cells are their circumcenters clipped; hull cells are complete and every point of the bounds lies in the cell of its nearest site; collinear, one-site and duplicate inputs answer as stated; edges are in the stated order and match visualize's for interior edges; inverted bounds are a fault",
    do: voronoi_case()

  defp voronoi_case do
    {:ok, v} = Voronoi.new(@points, {0, 0, 100, 100})
    d = v.delaunay
    hull = MapSet.new(d.hull)

    for i <- 0..24, not MapSet.member?(hull, i) do
      assert Voronoi.cell(v, i) == Voronoi.cell_unclipped(v, i) |> Enum.dedup() or
               Enum.all?(Voronoi.cell(v, i), fn {x, y} ->
                 x >= 0 and x <= 100 and y >= 0 and y <= 100
               end)
    end

    assert_tiles_bounds(v, @points)
    assert Enum.all?(Voronoi.cells(v), &(length(&1) >= 3))

    # Interior edges are visualize's, in its order.
    inside = fn {x, y} -> x >= 0 and x <= 100 and y >= 0 and y <= 100 end
    ours = Voronoi.edges(v)

    pairs =
      Enum.filter(ours, fn {a, b} ->
        inside.(a) and inside.(b) and a in v.circumcenters and b in v.circumcenters
      end)

    assert pairs == @visualize_edges
    assert Enum.all?(ours, fn {a, b} -> inside.(a) and inside.(b) end)

    # Collinear sites: strips; one site: the bounds; a duplicate: nothing.
    {:ok, line} = Voronoi.new([{10, 50}, {50, 50}, {90, 50}, {50, 50}], {0, 0, 100, 100})
    assert [a, b, c, []] = Voronoi.cells(line)
    assert Enum.map(a, &elem(&1, 0)) |> Enum.max() == 30.0
    assert b |> Enum.map(&elem(&1, 0)) |> Enum.min_max() == {30.0, 70.0}
    assert Enum.map(c, &elem(&1, 0)) |> Enum.min() == 70.0
    {:ok, one} = Voronoi.new([{5, 5}], {0, 0, 10, 10})
    assert Voronoi.cells(one) == [[{0, 0}, {10, 0}, {10, 10}, {0, 10}]]
    {:ok, dup} = Voronoi.new([{0, 0}, {10, 0}, {0, 10}, {10, 0}], {-5, -5, 15, 15})
    assert [_, _, _, []] = Voronoi.cells(dup)

    assert_tiles_bounds(elem(Voronoi.new([{10, 10}, {90, 20}, {50, 80}], {0, 0, 100, 100}), 1), [
      {10, 10},
      {90, 20},
      {50, 80}
    ])

    assert Voronoi.find(v, {50, 50}) == nearest(@points, {50, 50})
    assert {:error, [{[:bounds], :inverted}]} = Voronoi.new(@points, {10, 0, 0, 10})

    columns = Voronoi.columns(v, :cells, Enum.to_list(100..124))
    assert columns["row"] == Enum.to_list(100..124) and columns["index"] == Enum.to_list(0..24)
    assert hd(columns["path"]) == Voronoi.cell_path(v, 0)
    assert List.last(hd(columns["path"]).commands) == :Z
    edges = Voronoi.columns(v, "edges", [])

    assert length(edges["path"]) == length(ours) and
             edges["x0"] == Enum.map(ours, &elem(elem(&1, 0), 0))

    assert Voronoi.edges_path(v).commands |> length() == 2 * length(ours)

    assert length(Voronoi.cells_path(v).commands) ==
             Enum.sum(Enum.map(Voronoi.cells(v), &(length(&1) + 1)))
  end

  property "Delaunay and Voronoi answer values over generated point sets, degenerate ones included" do
    check all(
            points <-
              list_of(
                one_of([
                  {integer(-5..5), integer(-5..5)},
                  {float(min: -1.0e3, max: 1.0e3), float(min: -1.0e3, max: 1.0e3)}
                ]),
                max_length: 12
              ),
            max_runs: 200
          ) do
      d = Total.assert_total(&Delaunay.new/1, [points])
      Total.assert_total(&Delaunay.find/2, [d, {0, 0}])
      Total.assert_total(&Delaunay.columns/3, [d, :hull, Enum.to_list(1..length(points)//1)])

      {:ok, v} = Total.assert_total(&Voronoi.new/2, [points, {-2000, -2000, 2000, 2000}])

      for fun <- [&Voronoi.cells/1, &Voronoi.edges/1, &Voronoi.cells_path/1],
          do: Total.assert_total(fun, [v])

      Total.assert_total(&Voronoi.find/2, [v, {1, 1}])
    end
  end
end
