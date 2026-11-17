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

  **The construction is a sweep-hull** (§9.1, §9.2, decision 12), Delaunator's, the
  construction under d3-delaunay: a seed triangle, then the other points in order of
  distance from its circumcenter, each joined to the hull edges it sees, the hull kept as
  a linked cycle with a hash of its points by angle, and each new triangle legalized by
  Lawson flips over an explicit stack. It is O(n log n) and pure Elixir: point
  coordinates in a tuple, the working arrays in maps. It replaced visualize's incremental
  insertion (macaw_frame#38), whose triangles it matches up to the choice among
  cocircular points; the triangles' order is its own.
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

  defp build(points) when length(points) < 3,
    do: %__MODULE__{points: points, hull: Enum.to_list(0..(length(points) - 1)//1)}

  defp build(points) do
    n = length(points)
    xy = List.to_tuple(for {x, y} <- points, do: {x + 0.0, y + 0.0})
    ids = distinct(xy, n)

    case sweep(xy, ids) do
      nil ->
        %__MODULE__{points: points, hull: collinear_hull(xy, ids)}

      {triangles, halfedges, hull} ->
        %__MODULE__{points: points, triangles: triangles, halfedges: halfedges, hull: hull}
    end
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
  # Construction: the sweep-hull of Delaunator (§9.1). Coordinates are floats in a tuple
  # indexed by point, and the arithmetic on them is guarded as floats so it stays unboxed.
  # The working arrays are maps keyed by integer: `ts`, triangle t as `{a, b, c, ha, hb,
  # hc}`, its points and the twins of its half-edges 3t, 3t + 1 and 3t + 2 (−1 on the
  # hull); `nxt` and `prv`, the advancing hull as a doubly linked cycle of points (a
  # removed point links to itself); `htri`, the half-edge of the hull edge leaving each
  # hull point; and `hash`, hull points by the pseudo-angle bucket of their direction from
  # the seed's circumcenter, which finds a hull edge near a new point without walking the
  # hull. Maps are read with `:erlang.map_get/2` and written with the update syntax:
  # neither is a call the BEAM charges a reduction for, and their updates are most of the
  # construction's time (2,000 points: about 36,000 updates of a 4,000-entry map).
  # ------------------------------------------------------------------

  # The distinct points' indexes in input order: a point coincident with an earlier one
  # (numerically: `1` and `1.0` coincide, and `-0.0` and `0.0`) is left out.
  defp distinct(xy, n), do: distinct(xy, 0, n, %{}, [])

  defp distinct(_xy, n, n, _seen, acc), do: :lists.reverse(acc)

  defp distinct(xy, i, n, seen, acc) do
    p = elem(xy, i)

    case seen do
      %{^p => _} -> distinct(xy, i + 1, n, seen, acc)
      _ -> distinct(xy, i + 1, n, Map.put(seen, p, i), [i | acc])
    end
  end

  # {triangles, halfedges, hull}, or nil when the distinct points are fewer than three or
  # all on one line.
  defp sweep(xy, ids) do
    case seed(xy, ids) do
      nil -> nil
      {i0, i1, i2} -> sweep(xy, ids, i0, i1, i2)
    end
  end

  defp sweep(xy, ids, i0, i1, i2) do
    {x0, y0} = elem(xy, i0)
    {x1, y1} = elem(xy, i1)
    {x2, y2} = elem(xy, i2)

    {i1, i2, x1, y1, x2, y2} =
      if (x1 - x0) * (y2 - y0) - (y1 - y0) * (x2 - x0) > 0,
        do: {i1, i2, x1, y1, x2, y2},
        else: {i2, i1, x2, y2, x1, y1}

    {cx, cy} = circumcenter(x0, y0, x1, y1, x2, y2)

    order =
      :lists.sort(
        for i <- ids, i != i0 and i != i1 and i != i2 do
          {x, y} = elem(xy, i)
          {(x - cx) * (x - cx) + (y - cy) * (y - cy), i}
        end
      )

    hs = max(1, ceil(:math.sqrt(length(ids))))
    k = {xy, cx, cy, hs}

    hash =
      Enum.reduce([{i0, x0, y0}, {i1, x1, y1}, {i2, x2, y2}], %{}, fn {i, x, y}, acc ->
        Map.put(acc, hash_key(x, y, cx, cy, hs), i)
      end)

    state =
      {%{0 => {i0, i1, i2, -1, -1, -1}}, %{i0 => i1, i1 => i2, i2 => i0},
       %{i0 => i2, i1 => i0, i2 => i1}, %{i0 => 0, i1 => 1, i2 => 2}, hash, 3, i0}

    {ts, nxt, _prv, _htri, _hash, tn, last} = insert_all(order, k, state)
    {triangles, halfedges} = flatten(ts, div(tn, 3) - 1, [], [])
    {triangles, halfedges, hull_from(nxt, last, xy)}
  end

  # The seed (Delaunator's): the point nearest the bounding box's center, the point
  # nearest it, and the third that makes the smallest circumcircle with them. The two
  # nearest points leave no point inside that circle, so every later point, taken by
  # distance from its center, lies outside the hull built so far.
  defp seed(xy, [first | _] = ids) do
    {fx, fy} = elem(xy, first)
    {minx, miny, maxx, maxy} = bbox(ids, xy, fx, fy, fx, fy)
    {i0, _} = nearest(ids, xy, (minx + maxx) / 2, (miny + maxy) / 2, nil, nil, nil)
    {x0, y0} = elem(xy, i0)

    case nearest(ids, xy, x0, y0, i0, nil, nil) do
      {nil, _} ->
        nil

      {i1, _} ->
        {x1, y1} = elem(xy, i1)

        case smallest(ids, xy, x0, y0, x1, y1, i0, i1, nil, nil) do
          nil -> nil
          i2 -> {i0, i1, i2}
        end
    end
  end

  defp bbox([], _xy, minx, miny, maxx, maxy), do: {minx, miny, maxx, maxy}

  defp bbox([i | rest], xy, minx, miny, maxx, maxy) do
    {x, y} = elem(xy, i)
    bbox(rest, xy, min(minx, x), min(miny, y), max(maxx, x), max(maxy, y))
  end

  # The point nearest {px, py} other than `skip`, the lowest index on a tie.
  defp nearest([], _xy, _px, _py, _skip, best, d), do: {best, d}

  defp nearest([skip | rest], xy, px, py, skip, best, d),
    do: nearest(rest, xy, px, py, skip, best, d)

  defp nearest([i | rest], xy, px, py, skip, best, d) do
    {x, y} = elem(xy, i)
    di = (x - px) * (x - px) + (y - py) * (y - py)

    if best == nil or di < d,
      do: nearest(rest, xy, px, py, skip, i, di),
      else: nearest(rest, xy, px, py, skip, best, d)
  end

  # The point other than i0 and i1 whose circumcircle with them is smallest; nil when every
  # other point is on their line.
  defp smallest([], _xy, _x0, _y0, _x1, _y1, _i0, _i1, best, _r), do: best

  defp smallest([i | rest], xy, x0, y0, x1, y1, i0, i1, best, r) when i == i0 or i == i1,
    do: smallest(rest, xy, x0, y0, x1, y1, i0, i1, best, r)

  defp smallest([i | rest], xy, x0, y0, x1, y1, i0, i1, best, r) do
    {x, y} = elem(xy, i)

    case circumradius2(x0, y0, x1, y1, x, y) do
      ri when ri != nil and (best == nil or ri < r) ->
        smallest(rest, xy, x0, y0, x1, y1, i0, i1, i, ri)

      _ ->
        smallest(rest, xy, x0, y0, x1, y1, i0, i1, best, r)
    end
  end

  # The squared circumradius, or nil for three points on a line.
  defp circumradius2(ax, ay, bx, by, cx, cy) do
    dx = bx - ax
    dy = by - ay
    ex = cx - ax
    ey = cy - ay
    det = dx * ey - dy * ex

    if det == 0 do
      nil
    else
      bl = dx * dx + dy * dy
      cl = ex * ex + ey * ey
      d = 0.5 / det
      x = (ey * bl - dy * cl) * d
      y = (dx * cl - ex * bl) * d
      x * x + y * y
    end
  end

  defp circumcenter(ax, ay, bx, by, cx, cy) do
    dx = bx - ax
    dy = by - ay
    ex = cx - ax
    ey = cy - ay
    bl = dx * dx + dy * dy
    cl = ex * ex + ey * ey
    d = 0.5 / (dx * ey - dy * ex)
    {ax + (ey * bl - dy * cl) * d, ay + (dx * cl - ex * bl) * d}
  end

  # The bucket of {x, y}'s direction from the center: a pseudo-angle in [0, 1), monotone
  # in the true angle, scaled to the table's size.
  defp hash_key(x, y, cx, cy, hs) do
    dx = x - cx
    dy = y - cy
    s = abs(dx) + abs(dy)
    p = if s == 0, do: 0.0, else: dx / s
    a = if dy > 0, do: (3 - p) / 4, else: (1 + p) / 4
    rem(trunc(a * hs), hs)
  end

  defp insert_all([], _k, state), do: state
  defp insert_all([{_d, p} | rest], k, state), do: insert_all(rest, k, insert(p, k, state))

  # Adds point p outside the hull: a triangle on every hull edge it sees, each legalized,
  # and the hull's visible chain replaced by p.
  defp insert(p, {xy, cx, cy, hs}, {ts, nxt, prv, htri, hash, tn, last} = state) do
    {x, y} = elem(xy, p)
    key = hash_key(x, y, cx, cy, hs)
    start = :erlang.map_get(hash_find(hash, nxt, key, 0, hs, last), prv)

    case visible(start, start, nxt, xy, x, y) do
      # Seen from no hull edge: on the hull or inside it by rounding (exactly, the
      # order leaves every new point outside), so it is left out, as Delaunator leaves it.
      nil ->
        state

      e ->
        q = :erlang.map_get(e, nxt)
        ts = triangle(e, p, q, -1, -1, :erlang.map_get(e, htri), ts, tn)
        htri = htri |> Map.put(p, tn + 1) |> Map.put(e, tn)
        {ts, htri} = legalize(tn + 2, [], xy, ts, htri)

        {n, ts, nxt, htri, tn} = forward(q, p, x, y, xy, ts, nxt, htri, tn + 3)

        {e, ts, nxt, htri, tn} =
          if e == start,
            do: backward(e, p, x, y, xy, ts, nxt, prv, htri, tn),
            else: {e, ts, nxt, htri, tn}

        nxt = %{nxt | e => p} |> Map.put(p, n)
        prv = %{prv | n => p} |> Map.put(p, e)
        {ex, ey} = elem(xy, e)
        hash = hash |> Map.put(key, p) |> Map.put(hash_key(ex, ey, cx, cy, hs), e)
        {ts, nxt, prv, htri, hash, tn, e}
    end
  end

  # A live hull point from the table, searching buckets from p's own; the last hull point
  # placed when every bucket's point has left the hull.
  defp hash_find(_hash, _nxt, _key, hs, hs, last), do: last

  defp hash_find(hash, nxt, key, j, hs, last) do
    case hash do
      %{^key => s} when :erlang.map_get(s, nxt) != s ->
        s

      _ ->
        hash_find(hash, nxt, rem(key + 1, hs), j + 1, hs, last)
    end
  end

  # The first hull point from e whose edge to its successor sees {x, y} (has it strictly
  # on its right, the hull running counter-clockwise), or nil when no edge does.
  defp visible(e, start, nxt, xy, x, y) do
    q = :erlang.map_get(e, nxt)

    cond do
      sees?(xy, e, q, x, y) -> e
      q == start -> nil
      true -> visible(q, start, nxt, xy, x, y)
    end
  end

  defp sees?(xy, u, v, x, y) do
    {ux, uy} = elem(xy, u)
    {vx, vy} = elem(xy, v)
    right?(ux, uy, vx, vy, x, y)
  end

  defp right?(ux, uy, vx, vy, x, y)
       when is_float(ux) and is_float(uy) and is_float(vx) and is_float(vy) and is_float(x) and
              is_float(y),
       do: (vx - ux) * (y - uy) - (vy - uy) * (x - ux) < 0

  # Triangles on the hull edges after p's first, while p sees them; each hull point
  # passed leaves the hull.
  defp forward(n, p, x, y, xy, ts, nxt, htri, tn) do
    q = :erlang.map_get(n, nxt)

    if sees?(xy, n, q, x, y) do
      ts = triangle(n, p, q, :erlang.map_get(p, htri), -1, :erlang.map_get(n, htri), ts, tn)
      htri = %{htri | p => tn + 1}
      {ts, htri} = legalize(tn + 2, [], xy, ts, htri)
      forward(q, p, x, y, xy, ts, %{nxt | n => n}, htri, tn + 3)
    else
      {n, ts, nxt, htri, tn}
    end
  end

  # Triangles on the hull edges before p's first, while p sees them.
  defp backward(e, p, x, y, xy, ts, nxt, prv, htri, tn) do
    q = :erlang.map_get(e, prv)

    if sees?(xy, q, e, x, y) do
      ts = triangle(q, p, e, -1, :erlang.map_get(e, htri), :erlang.map_get(q, htri), ts, tn)
      htri = %{htri | q => tn}
      {ts, htri} = legalize(tn + 2, [], xy, ts, htri)
      backward(q, p, x, y, xy, ts, %{nxt | e => e}, prv, htri, tn + 3)
    else
      {e, ts, nxt, htri, tn}
    end
  end

  # Adds triangle (a, b, c) at half-edge e = 3t, its half-edges' twins ha, hb and hc (−1
  # for none), linking each twin back. A triangle is `{a, b, c, ha, hb, hc}`.
  defp triangle(a, b, c, ha, hb, hc, ts, e) do
    ts = Map.put(ts, div(e, 3), {a, b, c, ha, hb, hc})
    ts = if ha == -1, do: ts, else: twin(ts, ha, e)
    ts = if hb == -1, do: ts, else: twin(ts, hb, e + 1)
    if hc == -1, do: ts, else: twin(ts, hc, e + 2)
  end

  # Sets half-edge e's twin to h.
  defp twin(ts, e, h) do
    t = div(e, 3)
    %{ts | t => :erlang.setelement(4 + rem(e, 3), :erlang.map_get(t, ts), h)}
  end

  # Lawson flips from half-edge a, with an explicit stack of edges still to check.
  # Half-edge a, from pr to pl in triangle (pr, pl, p0), faces p1 across it; when p1 is
  # strictly inside that triangle's circumcircle, the diagonal flips to p1 -> p0 and the
  # two edges it exposes are checked in turn. A hull edge that moves to another half-edge
  # is followed in `htri`.
  defp legalize(a, stack, xy, ts, htri) do
    ta = div(a, 3)
    ka = rem(a, 3)
    {pr, pl, p0, b, hal, har} = turn(:erlang.map_get(ta, ts), ka)

    if b == -1 do
      legalize_next(stack, xy, ts, htri)
    else
      tb = div(b, 3)
      kb = rem(b, 3)
      # Half-edge b runs from pl to pr; its triangle's third point is p1.
      {_pl, _pr, p1, _hb, hbr, hbl} = turn(:erlang.map_get(tb, ts), kb)

      if in_circle(xy, pr, pl, p0, p1) > 0 do
        ar = 3 * ta + rem(ka + 2, 3)
        bl = 3 * tb + rem(kb + 2, 3)

        {ts, htri} =
          store(
            ts,
            htri,
            ta,
            unturn({p1, pl, p0, hbl, hal, bl}, ka),
            tb,
            unturn({p0, pr, p1, har, hbr, ar}, kb),
            hbl,
            a,
            p1,
            har,
            b,
            p0
          )

        legalize(a, [3 * tb + rem(kb + 1, 3) | stack], xy, ts, htri)
      else
        legalize_next(stack, xy, ts, htri)
      end
    end
  end

  # A flip's writes in one map update: the two flipped triangles, and the twins across
  # the two outer edges that moved (to a and to b), or, for a hull edge, its new half-edge
  # in `htri` under its first point (p1 and p0).
  defp store(ts, htri, ta, at, tb, bt, hbl, a, p1, har, b, p0) do
    cond do
      hbl != -1 and har != -1 ->
        tc = div(hbl, 3)
        td = div(har, 3)
        c = :erlang.setelement(4 + rem(hbl, 3), :erlang.map_get(tc, ts), a)
        d = :erlang.setelement(4 + rem(har, 3), :erlang.map_get(td, ts), b)
        {%{ts | ta => at, tb => bt, tc => c, td => d}, htri}

      hbl != -1 ->
        tc = div(hbl, 3)
        c = :erlang.setelement(4 + rem(hbl, 3), :erlang.map_get(tc, ts), a)
        {%{ts | ta => at, tb => bt, tc => c}, %{htri | p0 => b}}

      har != -1 ->
        td = div(har, 3)
        d = :erlang.setelement(4 + rem(har, 3), :erlang.map_get(td, ts), b)
        {%{ts | ta => at, tb => bt, td => d}, %{htri | p1 => a}}

      true ->
        {%{ts | ta => at, tb => bt}, %{htri | p1 => a, p0 => b}}
    end
  end

  defp legalize_next([], _xy, ts, htri), do: {ts, htri}
  defp legalize_next([a | rest], xy, ts, htri), do: legalize(a, rest, xy, ts, htri)

  # A triangle read from its half-edge k: its points and their edges' twins starting there.
  defp turn(t, 0), do: t
  defp turn({a, b, c, ha, hb, hc}, 1), do: {b, c, a, hb, hc, ha}
  defp turn({a, b, c, ha, hb, hc}, 2), do: {c, a, b, hc, ha, hb}

  # The triangle stored from half-edge 0 again.
  defp unturn(t, 0), do: t
  defp unturn({b, c, a, hb, hc, ha}, 1), do: {a, b, c, ha, hb, hc}
  defp unturn({c, a, b, hc, ha, hb}, 2), do: {a, b, c, ha, hb, hc}

  # The flat triangles and half-edges, in triangle order.
  defp flatten(_ts, -1, tris, hes), do: {tris, hes}

  defp flatten(ts, t, tris, hes) do
    {a, b, c, ha, hb, hc} = :erlang.map_get(t, ts)
    flatten(ts, t - 1, [a, b, c | tris], [ha, hb, hc | hes])
  end

  # The in-circle determinant of the counter-clockwise triangle (a, b, c): positive
  # exactly when p is strictly inside its circumcircle.
  defp in_circle(xy, a, b, c, p) do
    {ax, ay} = elem(xy, a)
    {bx, by} = elem(xy, b)
    {cx, cy} = elem(xy, c)
    {px, py} = elem(xy, p)
    in_circle(ax, ay, bx, by, cx, cy, px, py)
  end

  # Guarded as floats, so the compiler keeps the arithmetic in float registers.
  defp in_circle(ax, ay, bx, by, cx, cy, px, py)
       when is_float(ax) and is_float(ay) and is_float(bx) and is_float(by) and
              is_float(cx) and is_float(cy) and is_float(px) and is_float(py) do
    adx = ax - px
    ady = ay - py
    bdx = bx - px
    bdy = by - py
    cdx = cx - px
    cdy = cy - py

    (adx * adx + ady * ady) * (bdx * cdy - cdx * bdy) -
      (bdx * bdx + bdy * bdy) * (adx * cdy - cdx * ady) +
      (cdx * cdx + cdy * cdy) * (adx * bdy - bdx * ady)
  end

  # The hull, walked counter-clockwise from a live hull point and started at the leftmost
  # point (lowest x, then lowest y).
  defp hull_from(nxt, start, xy) do
    cycle = walk(nxt, start, :erlang.map_get(start, nxt), [start])
    first = Enum.min_by(cycle, &elem(xy, &1))
    {before, from} = Enum.split_while(cycle, &(&1 != first))
    from ++ before
  end

  defp walk(_nxt, start, start, acc), do: :lists.reverse(acc)

  defp walk(nxt, start, current, acc),
    do: walk(nxt, start, :erlang.map_get(current, nxt), [current | acc])

  # Every point on one line: the hull is its two extreme distinct points.
  defp collinear_hull(xy, ids) do
    {lo, hi} = Enum.min_max_by(ids, &elem(xy, &1))
    Enum.uniq([lo, hi])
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
