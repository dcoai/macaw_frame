defmodule Macaw.Draw.Geo.DelaunayTest do
  # Delaunay triangulation (spec/09 §9) and Voronoi cells (§10), copied from visualize's
  # Delaunay test and adapted. The visualize triangles and interior edges below were
  # recorded from visualize's `Visualize.Geo.Delaunay` and `Voronoi` on 2026-11-16 over the
  # same 25 points.
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Macaw.Draw.Geo.{Delaunay, Voronoi}
  alias Macaw.Draw.IR
  alias Macaw.Frame.Test.{IncrementalDelaunay, Total}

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

  # The guarantees over any point list: a point coincident with an earlier one is left
  # out, so the counts are over the first occurrences.
  defp guarantees(points) when length(points) < 3 do
    d = Delaunay.new(points)
    assert d.triangles == [] and d.hull == Enum.to_list(0..(length(points) - 1)//1)
  end

  defp guarantees(points) do
    d = Delaunay.new(points)
    firsts = first_occurrences(points)
    n = length(firsts)
    distinct = Enum.map(firsts, &Enum.at(points, &1))

    case distinct do
      [p0, p1 | rest] when rest != [] ->
        if Enum.all?(rest, &(orient(p0, p1, &1) == 0)) do
          assert d.triangles == [] and length(d.hull) == 2
        else
          assert length(d.triangles) == 3 * (2 * n - 2 - length(d.hull))
          assert_delaunay(d)
          assert_hull_convex(d)
          assert_halfedges(d)
          assert d.triangles |> Enum.uniq() |> Enum.sort() == firsts
        end

      _fewer ->
        assert d.triangles == [] and length(d.hull) == min(n, 2)
    end
  end

  defp first_occurrences(points) do
    points
    |> Enum.with_index()
    |> Enum.uniq_by(fn {{x, y}, _} -> {x + 0.0, y + 0.0} end)
    |> Enum.map(&elem(&1, 1))
  end

  # Point sets of every kind the construction must answer: random floats in general
  # position, a small integer lattice (duplicates, collinear runs and cocircular
  # quadruples are common there, and exact), full grids, points on one circle, and points
  # on one line with repeats.
  @circle for {x, y} <- [{3, 4}, {4, 3}, {5, 0}],
              {sx, sy} <- [{1, 1}, {-1, 1}, {1, -1}, {-1, -1}],
              uniq: true,
              do: {sx * x, sy * y}

  defp point_sets do
    one_of([
      uniq_list_of({float(min: 0.0, max: 100.0), float(min: 0.0, max: 100.0)}, max_length: 40),
      list_of({integer(-4..4), integer(-4..4)}, max_length: 30),
      gen all(w <- integer(1..7), h <- integer(1..7), s <- integer(1..9)) do
        for x <- 0..(w - 1), y <- 0..(h - 1), do: {x * s, y * s}
      end,
      list_of(member_of([{0, 0}, {0, 5}, {1, 1} | @circle]), max_length: 16),
      list_of(map(integer(-10..10), &{&1, 2 * &1 + 1}), max_length: 12)
    ])
  end

  # Triangles as point-index triples started at their lowest index, sorted: a triangle
  # set whatever the construction's order.
  defp normalized(flat) do
    flat
    |> Enum.chunk_every(3)
    |> Enum.map(fn [a, b, c] ->
      case Enum.min([a, b, c]) do
        ^a -> {a, b, c}
        ^b -> {b, c, a}
        _ -> {c, a, b}
      end
    end)
    |> Enum.sort()
  end

  # The in-circle determinant of a counter-clockwise triangle: zero exactly when p is on
  # its circumcircle (integers, and floats that are exact, compute it exactly).
  defp in_circle({ax, ay}, {bx, by}, {cx, cy}, {px, py}) do
    {adx, ady, bdx, bdy, cdx, cdy} = {ax - px, ay - py, bx - px, by - py, cx - px, cy - py}

    (adx * adx + ady * ady) * (bdx * cdy - cdx * bdy) -
      (bdx * bdx + bdy * bdy) * (adx * cdy - cdx * ady) +
      (cdx * cdx + cdy * cdy) * (adx * bdy - bdx * ady)
  end

  # The Delaunay subdivision a triangulation refines: its triangles merged across every
  # interior edge whose four points are cocircular, each face as its set of points. Every
  # Delaunay triangulation of a point set refines the same subdivision, so two agree up
  # to the choice among cocircular points exactly when their subdivisions are equal.
  defp subdivision(%Delaunay{points: points, triangles: flat, halfedges: halfedges}) do
    pts = List.to_tuple(points)
    tris = List.to_tuple(flat)
    count = div(length(flat), 3)

    parents =
      halfedges
      |> Enum.with_index()
      |> Enum.reduce(Map.new(0..(count - 1)//1, &{&1, &1}), fn {o, e}, parents ->
        t = div(e, 3)
        u = div(o, 3)
        far = elem(tris, 3 * u + rem(rem(o, 3) + 2, 3))
        [a, b, c] = Enum.map(0..2, &elem(pts, elem(tris, 3 * t + &1)))

        if o > e and in_circle(a, b, c, elem(pts, far)) == 0,
          do: Map.put(parents, root(parents, t), root(parents, u)),
          else: parents
      end)

    0..(count - 1)//1
    |> Enum.group_by(
      &root(parents, &1),
      &MapSet.new(Enum.map(0..2, fn k -> elem(tris, 3 * &1 + k) end))
    )
    |> Map.values()
    |> MapSet.new(&Enum.reduce(&1, MapSet.new(), fn s, acc -> MapSet.union(s, acc) end))
  end

  defp root(parents, t) do
    case Map.fetch!(parents, t) do
      ^t -> t
      p -> root(parents, p)
    end
  end

  # The sweep-hull agrees with the incremental construction it replaced (macaw_frame#38).
  @tag verifies: ["spec/09-draw-geo.md#geo-delaunay-bound"]
  property "the sweep-hull's triangles are the incremental construction's up to the choice among cocircular points, with the same hull, over random, lattice, grid, cocircular, collinear and duplicate point sets" do
    check all(points <- point_sets(), max_runs: 300) do
      d = Delaunay.new(points)
      reference = IncrementalDelaunay.new(points)
      assert d.hull == reference.hull
      assert subdivision(d) == subdivision(reference)
      assert length(d.triangles) == length(reference.triangles)
    end
  end

  # Voronoi's circumcenter (the centroid for a degenerate triangle), for the reference
  # diagram over the incremental construction's triangles.
  defp circumcenter({x0, y0}, {x1, y1}, {x2, y2}) do
    {ax, ay} = {x1 - x0, y1 - y0}
    {bx, by} = {x2 - x0, y2 - y0}
    d = 2 * (ax * by - ay * bx)

    if abs(d) < 1.0e-10 do
      {(x0 + x1 + x2) / 3, (y0 + y1 + y2) / 3}
    else
      al = ax * ax + ay * ay
      bl = bx * bx + by * by
      {x0 + (by * al - ay * bl) / d, y0 + (ax * bl - bx * al) / d}
    end
  end

  # A cell with vertices nearer than rounding merged, cyclically: cocircular points give
  # several triangles one circumcenter, so the two constructions may repeat one vertex
  # a different number of times.
  defp merged(cell) do
    close = fn {ax, ay}, {bx, by} -> abs(ax - bx) + abs(ay - by) < 1.0e-6 end

    cell =
      Enum.dedup_by(cell, fn {x, y} -> {Float.round(x * 1.0, 5), Float.round(y * 1.0, 5)} end)

    case cell do
      [first | _] when length(cell) > 1 ->
        if close.(first, List.last(cell)), do: Enum.drop(cell, -1), else: cell

      _ ->
        cell
    end
  end

  # Two cells the same polygon up to rounding, whichever vertex each starts at (a vertex
  # due west of its site may sort first or last by its angle).
  defp same_cell?(a, b) do
    {a, b} = {merged(a), merged(b)}

    length(a) == length(b) and
      Enum.any?(0..max(length(b) - 1, 0)//1, fn k ->
        {head, tail} = Enum.split(b, k)

        Enum.all?(Enum.zip(a, tail ++ head), fn {{ax, ay}, {bx, by}} ->
          abs(ax - bx) + abs(ay - by) < 1.0e-6
        end)
      end)
  end

  # Edges as undirected segments with their ends rounded, a set.
  defp undirected(edges) do
    r = fn {x, y} -> {Float.round(x * 1.0, 9), Float.round(y * 1.0, 9)} end
    MapSet.new(edges, fn {a, b} -> Enum.min_max([r.(a), r.(b)]) end)
  end

  # Voronoi's hull cells over the sweep-hull are the cells over the construction it replaced.
  @tag verifies: ["spec/09-draw-geo.md#geo-voronoi-cells"]
  property "every hull site's Voronoi cell over the sweep-hull is its cell over the incremental construction, over random and lattice point sets" do
    check all(
            points <-
              one_of([
                uniq_list_of({float(min: 0.0, max: 100.0), float(min: 0.0, max: 100.0)},
                  min_length: 3,
                  max_length: 40
                ),
                list_of({integer(-4..4), integer(-4..4)}, min_length: 3, max_length: 30)
              ]),
            max_runs: 150
          ) do
      {:ok, v} = Voronoi.new(points, {-120, -120, 220, 220})
      reference = IncrementalDelaunay.new(points)
      pts = List.to_tuple(points)

      centers =
        for [i, j, k] <- Delaunay.triangles(reference),
            do: circumcenter(elem(pts, i), elem(pts, j), elem(pts, k))

      before = %{v | delaunay: reference, circumcenters: centers}

      for i <- reference.hull do
        assert same_cell?(Voronoi.cell(v, i), Voronoi.cell(before, i)),
               "hull site #{i}: #{inspect(Voronoi.cell(v, i))} against #{inspect(Voronoi.cell(before, i))}"
      end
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

    check(all(points <- point_sets(), max_runs: 200), do: guarantees(points))

    guarantees(for x <- 0..6, y <- 0..5, do: {x * 10, y * 10})
    guarantees(@points)
    # visualize's triangles, in the sweep-hull's own order (§9.2).
    assert normalized(Delaunay.new(@points).triangles) == normalized(@visualize_triangles)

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

    # Interior edges are in the stated order: for each triangle in order and each of its
    # edges in turn, a pair once at its lower triangle. They are visualize's edges, in
    # the sweep-hull's order (§9.2) and up to rounding, since a circumcenter is computed
    # from its triangle's points in the order the construction holds them.
    inside = fn {x, y} -> x >= 0 and x <= 100 and y >= 0 and y <= 100 end
    ours = Voronoi.edges(v)
    centers = List.to_tuple(v.circumcenters)

    pairs =
      Enum.filter(ours, fn {a, b} ->
        inside.(a) and inside.(b) and a in v.circumcenters and b in v.circumcenters
      end)

    stated =
      for {o, e} <- Enum.with_index(d.halfedges),
          o > e,
          segment = {elem(centers, div(e, 3)), elem(centers, div(o, 3))},
          inside.(elem(segment, 0)) and inside.(elem(segment, 1)),
          do: segment

    assert pairs == stated
    assert undirected(pairs) == undirected(@visualize_edges)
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
