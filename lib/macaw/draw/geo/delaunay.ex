defmodule Macaw.Draw.Geo.Delaunay do
  @moduledoc """
  Planar Delaunay triangulation (spec/09 §9), copied from visualize's
  `Visualize.Geo.Delaunay` and the `delaunay` step of its `Visualize.Chart.Transform.Geo`.

      iex> d = Macaw.Draw.Geo.Delaunay.new([{0, 0}, {10, 0}, {0, 10}, {10, 10}])
      iex> {length(Macaw.Draw.Geo.Delaunay.triangles(d)), Macaw.Draw.Geo.Delaunay.hull(d)}
      {2, [0, 1, 3, 2]}

  The struct holds `points` (the input), `triangles` (three point indexes per triangle,
  each counter-clockwise), `halfedges` (d3-delaunay's form: half-edge `e = 3t + k` runs
  from `triangles[e]` to `triangles[3t + (k + 1) rem 3]`, and `halfedges[e]` is the
  opposite half-edge, or −1 on the hull) and `hull` (counter-clockwise from the leftmost
  point, lowest `x` then lowest `y`).

  **The construction is visualize's, unchanged** (§9.2, decision 12): incremental
  insertion (Bowyer–Watson) over ghost triangles that stand for the region beyond each hull
  edge, so its triangulations match visualize's triangle for triangle. Each insertion scans
  every triangle, so it is quadratic in the points; its cost is pinned at 1,000 and 2,000
  points, and the second cut replaces it by a sweep-hull construction, O(n log n), when the
  pin no longer fits the frame budget.
  """

  alias Macaw.Draw.IR

  defstruct points: [], triangles: [], halfedges: [], hull: []

  @type point :: {number(), number()}
  @type t :: %__MODULE__{
          points: [point()],
          triangles: [non_neg_integer()],
          halfedges: [integer()],
          hull: [non_neg_integer()]
        }
  @typedoc "A refusal: faults with their paths."
  @type error :: {:error, [Macaw.Layers.Fault.t()]}

  @doc """
  The triangulation of a list of `{x, y}` points (spec/09 §9.1). Fewer than three points
  give no triangles and a hull of every index; points all on one line no triangles and a
  hull of the two extreme distinct points; a point coincident with an earlier one is left
  out. A list holding anything but `{x, y}` pairs of numbers is `{[i], {:type, :point}}` at
  each such position: the Frame drops a `nil` reading before triangulating (§1).
  """
  @spec new([point()]) :: t() | error
  def new(points) when is_list(points) do
    case point_faults(points) do
      [] -> build(points)
      faults -> {:error, faults}
    end
  end

  def new(_points), do: {:error, [{[], {:type, :list}}]}

  @doc false
  # The faults of a point list: each element that is no pair of numbers.
  @spec point_faults([term()]) :: [Macaw.Layers.Fault.t()]
  def point_faults(points) do
    for {p, i} <- Enum.with_index(points), not point?(p), do: {[i], {:type, :point}}
  end

  defp point?({x, y}), do: is_number(x) and is_number(y)
  defp point?(_p), do: false

  defp build(points) do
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

    %__MODULE__{points: points, triangles: flat, halfedges: halfedges(real), hull: hull}
  end

  @doc "The triangles as `[i, j, k]` point indexes, in construction order, each counter-clockwise."
  @spec triangles(t()) :: [[non_neg_integer()]] | error
  def triangles(%__MODULE__{triangles: tris}), do: Enum.chunk_every(tris, 3)
  def triangles(_d), do: bad()

  @doc "The input points."
  @spec points(t()) :: [point()] | error
  def points(%__MODULE__{points: pts}), do: pts
  def points(_d), do: bad()

  @doc "The convex hull's point indexes, counter-clockwise from the leftmost point."
  @spec hull(t()) :: [non_neg_integer()] | error
  def hull(%__MODULE__{hull: h}), do: h
  def hull(_d), do: bad()

  @doc """
  The index into `triangles/1` of the first triangle containing `{x, y}` by an inclusive
  barycentric test, or `nil` when none does (decision 6; visualize answered −1).
  """
  @spec find(t(), point()) :: non_neg_integer() | nil | error
  def find(%__MODULE__{} = d, {px, py}) when is_number(px) and is_number(py) do
    pts = List.to_tuple(d.points)

    d
    |> triangles()
    |> Enum.find_index(fn [i, j, k] ->
      {x0, y0} = elem(pts, i)
      {x1, y1} = elem(pts, j)
      {x2, y2} = elem(pts, k)
      point_in_triangle?(px, py, x0, y0, x1, y1, x2, y2)
    end)
  end

  def find(%__MODULE__{}, _p), do: {:error, [{[1], {:type, :point}}]}
  def find(_d, _p), do: bad()

  @doc "Every point sharing a triangle with point `i`, unique, in triangle order."
  @spec neighbors(t(), non_neg_integer()) :: [non_neg_integer()] | error
  def neighbors(%__MODULE__{} = d, i) when is_integer(i) do
    d
    |> triangles()
    |> Enum.filter(&(i in &1))
    |> Enum.flat_map(&(&1 -- [i]))
    |> Enum.uniq()
  end

  def neighbors(%__MODULE__{}, _i), do: {:error, [{[1], {:type, :integer}}]}
  def neighbors(_d, _i), do: bad()

  @doc "Every triangle as an IR path, `M`, two `L`s and `Z` each."
  @spec triangles_path(t()) :: IR.Path.t() | error
  def triangles_path(%__MODULE__{} = d) do
    pts = List.to_tuple(d.points)

    commands =
      Enum.flat_map(triangles(d), fn [i, j, k] ->
        {x0, y0} = elem(pts, i)
        {x1, y1} = elem(pts, j)
        {x2, y2} = elem(pts, k)
        [{:M, x0, y0}, {:L, x1, y1}, {:L, x2, y2}, :Z]
      end)

    %IR.Path{commands: commands}
  end

  def triangles_path(_d), do: bad()

  @doc "The hull as a closed IR path; empty for an empty hull."
  @spec hull_path(t()) :: IR.Path.t() | error
  def hull_path(%__MODULE__{hull: []}), do: %IR.Path{}

  def hull_path(%__MODULE__{hull: [first | rest], points: points}) do
    pts = List.to_tuple(points)
    {x0, y0} = elem(pts, first)
    lines = Enum.map(rest, fn i -> {:L, elem(elem(pts, i), 0), elem(elem(pts, i), 1)} end)
    %IR.Path{commands: [{:M, x0, y0} | lines] ++ [:Z]}
  end

  def hull_path(_d), do: bad()

  @doc """
  The triangulating step's columns (spec/09 §9.3), `rows` mapping a point's position to its
  input row: for `:triangles` one row per triangle in construction order, `"index"`,
  `"vertices"` (the three input rows) and `"path"`; for `:hull` one row, `"path"`, the
  closed hull, and no row for fewer than three hull points, which enclose nothing
  (visualize #1111, D-303). The output is the atom or its spelling.
  """
  @spec columns(t(), :triangles | :hull, [term()]) :: %{String.t() => [term()]} | error
  def columns(%__MODULE__{points: points} = d, output, rows)
      when output in [:triangles, :hull] and is_list(rows) do
    if length(rows) == length(points),
      do: columns_of(d, output, List.to_tuple(rows)),
      else: {:error, [{[2], {:length, length(points)}}]}
  end

  def columns(%__MODULE__{}, output, _rows) when output in [:triangles, :hull],
    do: {:error, [{[2], {:type, :list}}]}

  def columns(%__MODULE__{} = d, output, rows) do
    case Macaw.Draw.Geo.Options.member([:triangles, :hull], :output).(output) do
      {:ok, output} -> columns(d, output, rows)
      {:error, reason} -> {:error, [{[1], reason}]}
    end
  end

  def columns(_d, _output, _rows), do: bad()

  defp columns_of(d, :triangles, rows) do
    pts = List.to_tuple(d.points)
    tris = triangles(d)

    %{
      "index" => Enum.to_list(0..(length(tris) - 1)//1),
      "vertices" => Enum.map(tris, fn tri -> Enum.map(tri, &elem(rows, &1)) end),
      "path" =>
        Enum.map(tris, fn [i, j, k] ->
          {x0, y0} = elem(pts, i)
          {x1, y1} = elem(pts, j)
          {x2, y2} = elem(pts, k)
          %IR.Path{commands: [{:M, x0, y0}, {:L, x1, y1}, {:L, x2, y2}, :Z]}
        end)
    }
  end

  defp columns_of(%{hull: hull} = d, :hull, _rows) when length(hull) >= 3,
    do: %{"path" => [hull_path(d)]}

  defp columns_of(_d, :hull, _rows), do: %{"path" => []}

  defp bad, do: {:error, [{[], {:type, :delaunay}}]}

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

  # The inclusive barycentric test.
  defp point_in_triangle?(px, py, x0, y0, x1, y1, x2, y2) do
    denom = (y1 - y2) * (x0 - x2) + (x2 - x1) * (y0 - y2)

    if abs(denom) < 1.0e-10 do
      false
    else
      a = ((y1 - y2) * (px - x2) + (x2 - x1) * (py - y2)) / denom
      b = ((y2 - y0) * (px - x2) + (x0 - x2) * (py - y2)) / denom
      c = 1 - a - b

      a >= 0 and a <= 1 and b >= 0 and b <= 1 and c >= 0 and c <= 1
    end
  end
end
