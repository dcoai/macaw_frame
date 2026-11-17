defmodule Macaw.Frame.Test.IncrementalDelaunay do
  @moduledoc """
  The first cut's Delaunay construction (spec/09 §9.2), visualize's incremental insertion
  (Bowyer–Watson over ghost triangles) as `Macaw.Draw.Geo.Delaunay` carried it until the
  sweep-hull replaced it (macaw_frame#38). Kept as the reference the replacement is held
  to: the same triangles up to the choice among cocircular points, the same hull, and
  the same Voronoi hull cells. Quadratic, so only for the suite's small point sets.
  """

  @doc """
  The reference triangulation of `points`, a `Macaw.Draw.Geo.Delaunay` struct built by
  the incremental construction, its triangles in its own insertion order.
  """
  @spec new([{number(), number()}]) :: Macaw.Draw.Geo.Delaunay.t()
  def new(points) when is_list(points) do
    n = length(points)
    coords = points |> Enum.with_index() |> Map.new(fn {p, i} -> {i, p} end)

    triangles = if n < 3, do: [], else: triangulate(coords, n)
    real = Enum.reject(triangles, &ghost?/1)

    hull =
      cond do
        n < 3 -> Enum.to_list(0..(n - 1)//1)
        real == [] -> collinear_hull(coords, n)
        true -> hull_from_ghosts(triangles, coords)
      end

    flat = Enum.flat_map(real, fn {a, b, c} -> [a, b, c] end)

    %Macaw.Draw.Geo.Delaunay{
      points: points,
      triangles: flat,
      halfedges: halfedges(real),
      hull: hull
    }
  end

  # ------------------------------------------------------------------
  # Construction. Triangles are `{a, b, c}` tuples of point indices, counter-clockwise.
  # A ghost `{v, u, :inf}` stands for the unbounded region beyond the hull edge u -> v
  # (the real triangle lies to the left of u -> v, the ghost to its right), so the cavity
  # a new point opens is found by one rule for real and ghost triangles alike.
  # ------------------------------------------------------------------

  defp ghost?({_, _, :inf}), do: true
  defp ghost?(_), do: false

  defp triangulate(coords, n) do
    # Seed with the first three distinct, non-collinear points; distinct points that
    # were collinear with the first two are inserted afterwards like any other.
    {seed, pending, _seen, rest} = find_seed(coords, n)

    case seed do
      nil ->
        []

      {a, b, c} ->
        {a, b, c} = if orient(coords, a, b, c) > 0, do: {a, b, c}, else: {a, c, b}
        initial = [{a, b, c}, {b, a, :inf}, {c, b, :inf}, {a, c, :inf}]
        seen = MapSet.new([coords[a], coords[b], coords[c]])

        {tris, _seen} =
          Enum.reduce(pending ++ rest, {initial, seen}, fn i, {tris, seen} ->
            if MapSet.member?(seen, coords[i]) do
              {tris, seen}
            else
              {insert(tris, coords, i), MapSet.put(seen, coords[i])}
            end
          end)

        tris
    end
  end

  defp find_seed(coords, n), do: find_seed(coords, Enum.to_list(0..(n - 1)//1), [], MapSet.new())

  defp find_seed(_coords, [], pending, seen), do: {nil, Enum.reverse(pending), seen, []}

  defp find_seed(coords, [i | rest], pending, seen) do
    cond do
      MapSet.member?(seen, coords[i]) ->
        find_seed(coords, rest, pending, seen)

      length(pending) < 2 ->
        find_seed(coords, rest, [i | pending], MapSet.put(seen, coords[i]))

      true ->
        # `pending` is newest-first; the seed pair is the first two distinct points.
        [a, b | others] = Enum.reverse(pending)

        if orient(coords, a, b, i) == 0 do
          find_seed(coords, rest, [i | pending], MapSet.put(seen, coords[i]))
        else
          {{a, b, i}, others, MapSet.put(seen, coords[i]), rest}
        end
    end
  end

  defp insert(tris, coords, p) do
    {bad, good} = Enum.split_with(tris, &in_cavity?(&1, coords, p))

    edges = Enum.flat_map(bad, fn {a, b, c} -> [{a, b}, {b, c}, {c, a}] end)
    edge_set = MapSet.new(edges)

    fresh =
      edges
      |> Enum.reject(fn {u, v} -> MapSet.member?(edge_set, {v, u}) end)
      |> Enum.map(fn
        {:inf, v} -> {v, p, :inf}
        {u, :inf} -> {p, u, :inf}
        {u, v} -> {u, v, p}
      end)

    good ++ fresh
  end

  # A real triangle is opened when p is strictly inside its circumcircle; a ghost when p
  # lies beyond its hull edge, or on that edge between the endpoints.
  defp in_cavity?({v, u, :inf}, coords, p) do
    case orient(coords, v, u, p) do
      o when o > 0 -> true
      o when o < 0 -> false
      _ -> between?(coords, u, v, p)
    end
  end

  defp in_cavity?({a, b, c}, coords, p), do: in_circle(coords, a, b, c, p) > 0

  # Twice the signed area of a -> b -> c: positive when counter-clockwise.
  defp orient(coords, a, b, c) do
    {ax, ay} = coords[a]
    {bx, by} = coords[b]
    {cx, cy} = coords[c]
    (bx - ax) * (cy - ay) - (by - ay) * (cx - ax)
  end

  # The in-circle determinant, normalized by the triangle's orientation so it is
  # positive exactly when p is strictly inside the circumcircle, whatever the vertex order.
  defp in_circle(coords, a, b, c, p) do
    {ax, ay} = coords[a]
    {bx, by} = coords[b]
    {cx, cy} = coords[c]
    {px, py} = coords[p]

    adx = ax - px
    ady = ay - py
    bdx = bx - px
    bdy = by - py
    cdx = cx - px
    cdy = cy - py

    det =
      (adx * adx + ady * ady) * (bdx * cdy - cdx * bdy) -
        (bdx * bdx + bdy * bdy) * (adx * cdy - cdx * ady) +
        (cdx * cdx + cdy * cdy) * (adx * bdy - bdx * ady)

    o = orient(coords, a, b, c)

    cond do
      o > 0 -> det
      o < 0 -> -det
      true -> 0
    end
  end

  defp between?(coords, u, v, p) do
    {ux, uy} = coords[u]
    {vx, vy} = coords[v]
    {px, py} = coords[p]
    (px - ux) * (px - vx) + (py - uy) * (py - vy) < 0
  end

  # Ghost {v, u, :inf} is the hull edge u -> v; chaining them walks the hull
  # counter-clockwise. The walk starts at the leftmost point (lowest x, then lowest y).
  defp hull_from_ghosts(tris, coords) do
    next = tris |> Enum.filter(&ghost?/1) |> Map.new(fn {v, u, :inf} -> {u, v} end)
    start = next |> Map.keys() |> Enum.min_by(&coords[&1])
    walk_hull(next, start, next[start], [start])
  end

  defp walk_hull(_next, start, start, acc), do: Enum.reverse(acc)

  defp walk_hull(next, start, current, acc),
    do: walk_hull(next, start, next[current], [current | acc])

  # Every point on one line: the hull is its two extreme distinct points.
  defp collinear_hull(coords, n) do
    distinct = Enum.uniq_by(0..(n - 1)//1, &coords[&1])
    {lo, hi} = Enum.min_max_by(distinct, &coords[&1])
    Enum.uniq([lo, hi])
  end

  defp halfedges(real) do
    index =
      real
      |> Enum.with_index()
      |> Enum.flat_map(fn {{a, b, c}, t} ->
        [{{a, b}, 3 * t}, {{b, c}, 3 * t + 1}, {{c, a}, 3 * t + 2}]
      end)
      |> Map.new()

    Enum.flat_map(real, fn {a, b, c} ->
      Enum.map([{b, a}, {c, b}, {a, c}], &Map.get(index, &1, -1))
    end)
  end
end
