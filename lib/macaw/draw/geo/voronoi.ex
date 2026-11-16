defmodule Macaw.Draw.Geo.Voronoi do
  @moduledoc """
  Voronoi cells bounded to a rectangle (spec/09 §10), copied from visualize's
  `Visualize.Geo.Voronoi` and the `voronoi` step of its `Visualize.Chart.Transform.Geo`.

      iex> {:ok, v} = Macaw.Draw.Geo.Voronoi.new([{25, 50}, {75, 50}], {0, 0, 100, 100})
      iex> Macaw.Draw.Geo.Voronoi.cell(v, 0)
      [{50.0, 0.0}, {50.0, 100.0}, {0, 100}, {0, 0}]

  The diagram triangulates its sites (`Macaw.Draw.Geo.Delaunay`) and keeps the circumcenter
  of every triangle (the centroid of a degenerate one). Its bounds are required, since every
  Voronoi layer is bounded by its plot (decision 4).

  - **An interior site's cell** is the circumcenters of its incident triangles, ordered by
    angle about the site and clipped to the bounds (Sutherland–Hodgman), as visualize's.
  - **A hull site's cell is complete** (decision 5): bounded besides by two rays, each from
    the circumcenter of the triangle on one of its hull edges, perpendicular to that edge
    and pointing out of the hull, and clipped to the bounds as d3-delaunay clips an infinite
    cell. visualize left these cells open.
  - **Collinear sites** cut the bounds by the perpendicular bisectors between neighbors
    along their line; **one site** has the whole bounds; **a duplicate site** an empty cell.
  """

  alias Macaw.Draw.Geo.{Delaunay, Options}
  alias Macaw.Draw.IR

  defstruct delaunay: nil, bounds: nil, circumcenters: []

  @type point :: {number(), number()}
  @type bounds :: {number(), number(), number(), number()}
  @type t :: %__MODULE__{delaunay: Delaunay.t(), bounds: bounds(), circumcenters: [point()]}
  @typedoc "A refusal: faults with their paths."
  @type error :: {:error, [Macaw.Layers.Fault.t()]}

  @doc """
  The diagram of `points` bounded by `bounds`, `{x0, y0, x1, y1}` with `x0 < x1` and
  `y0 < y1` (else `{[:bounds], :inverted}`) (spec/09 §10).
  """
  @spec new([point()], bounds()) :: {:ok, t()} | error
  def new(points, bounds) when is_list(points) do
    faults = Delaunay.point_faults(points) ++ bounds_faults(bounds)

    if faults == [] do
      delaunay = Delaunay.new(points)
      tuple = List.to_tuple(points)

      circumcenters =
        for [i, j, k] <- Delaunay.triangles(delaunay),
            do: circumcenter(elem(tuple, i), elem(tuple, j), elem(tuple, k))

      {:ok,
       %__MODULE__{delaunay: delaunay, bounds: bounds_of(bounds), circumcenters: circumcenters}}
    else
      {:error, faults}
    end
  end

  def new(_points, bounds), do: {:error, [{[], {:type, :list}} | bounds_faults(bounds)]}

  defp bounds_of({x0, y0, x1, y1}), do: {x0, y0, x1, y1}
  defp bounds_of([x0, y0, x1, y1]), do: {x0, y0, x1, y1}

  defp bounds_faults([x0, y0, x1, y1]), do: bounds_faults({x0, y0, x1, y1})

  defp bounds_faults({x0, y0, x1, y1})
       when is_number(x0) and is_number(y0) and is_number(x1) and is_number(y1) do
    if x0 < x1 and y0 < y1, do: [], else: [{[:bounds], :inverted}]
  end

  defp bounds_faults(_bounds), do: [{[:bounds], {:type, :bounds}}]

  # ── Cells (§10.1) ───────────────────────────────────────────────────────────────────

  @doc "The clipped cell of site `i`, a list of `{x, y}` vertices; `[]` for a duplicate site."
  @spec cell(t(), non_neg_integer()) :: [point()] | error
  def cell(%__MODULE__{} = v, i) when is_integer(i) and i >= 0 do
    cond do
      i >= length(v.delaunay.points) -> []
      v.delaunay.triangles == [] -> Enum.at(cells(v), i)
      true -> site_cell(context(v), i)
    end
  end

  def cell(%__MODULE__{}, _i), do: {:error, [{[1], {:type, :index}}]}
  def cell(_v, _i), do: bad()

  @doc "Every site's `cell/2`, in site order."
  @spec cells(t()) :: [[point()]] | error
  def cells(%__MODULE__{delaunay: %Delaunay{points: points}} = v) do
    case points do
      [] -> []
      _ -> all_cells(v)
    end
  end

  def cells(_v), do: bad()

  defp all_cells(%__MODULE__{delaunay: d, bounds: bounds} = v) do
    if d.triangles == [] do
      line_cells(d.points, first_occurrences(d.points), bounds)
    else
      context = context(v)
      for i <- 0..(length(d.points) - 1)//1, do: site_cell(context, i)
    end
  end

  # What every cell of a triangulated diagram reads, computed once.
  defp context(%__MODULE__{delaunay: d, bounds: bounds} = v) do
    points = List.to_tuple(d.points)

    %{
      points: points,
      firsts: first_occurrences(d.points),
      incident: incident(d),
      rays: rays(v, points),
      corners: rectangle(bounds),
      reach: reach(bounds, v.circumcenters, d.points),
      centers: List.to_tuple(v.circumcenters)
    }
  end

  # Site `i`'s cell: its finite circumcenters and, for a hull site, its rays' far points,
  # ordered by angle about the site (a cell is convex and holds its site) and clipped.
  defp site_cell(c, i) do
    site = elem(c.points, i)

    if Map.get(c.firsts, site) != i do
      []
    else
      finite = Enum.map(Map.get(c.incident, i, []), &elem(c.centers, &1))

      (finite ++ far_points(Map.get(c.rays, i), c.reach))
      |> sort_ccw(site)
      |> clip(c.corners)
    end
  end

  @doc """
  The finite circumcenters of site `i`'s incident triangles alone, ordered by angle about
  the site and unclipped, as visualize answered (spec/09 §10.1).
  """
  @spec cell_unclipped(t(), non_neg_integer()) :: [point()] | error
  def cell_unclipped(%__MODULE__{delaunay: d} = v, i) when is_integer(i) and i >= 0 do
    centers = List.to_tuple(v.circumcenters)

    case Enum.at(d.points, i) do
      nil -> []
      site -> d |> incident() |> Map.get(i, []) |> Enum.map(&elem(centers, &1)) |> sort_ccw(site)
    end
  end

  def cell_unclipped(%__MODULE__{}, _i), do: {:error, [{[1], {:type, :index}}]}
  def cell_unclipped(_v, _i), do: bad()

  @doc """
  The diagram's edges as `{c1, c2}` segments clipped to the bounds (spec/09 §10.1): for each
  triangle in order and each of its edges `(i, j), (j, k), (k, i)` in turn, the segment
  between its circumcenter and the neighbor's across that edge, a pair reported once at
  its lower triangle; a hull edge gives the ray from the circumcenter to its exit from the
  bounds. Read through the half-edges, linear in the triangles.
  """
  @spec edges(t()) :: [{point(), point()}] | error
  def edges(%__MODULE__{delaunay: d, bounds: bounds} = v) do
    centers = List.to_tuple(v.circumcenters)
    halfedges = List.to_tuple(d.halfedges)
    points = List.to_tuple(d.points)
    triangles = List.to_tuple(d.triangles)
    reach = reach(bounds, v.circumcenters, d.points)

    for t <- 0..(tuple_size(centers) - 1)//1,
        k <- 0..2,
        e = 3 * t + k,
        opposite = elem(halfedges, e),
        segment = edge_segment(t, e, opposite, centers, points, triangles, reach),
        segment != nil,
        clipped = clip_segment(segment, bounds),
        clipped != nil,
        do: clipped
  end

  def edges(_v), do: bad()

  defp edge_segment(t, _e, opposite, centers, _points, _triangles, _reach) when opposite >= 0 do
    if div(opposite, 3) > t, do: {elem(centers, t), elem(centers, div(opposite, 3))}
  end

  defp edge_segment(t, e, _hull, centers, points, triangles, reach) do
    u = elem(points, elem(triangles, e))
    w = elem(points, elem(triangles, 3 * t + rem(e - 3 * t + 1, 3)))
    {cx, cy} = c = elem(centers, t)
    {dx, dy} = outward(u, w)
    {c, {cx + dx * reach, cy + dy * reach}}
  end

  @doc "The index of the site nearest `{x, y}` (Euclidean), ties to the lower index; `nil` with no sites."
  @spec find(t(), point()) :: non_neg_integer() | nil | error
  def find(%__MODULE__{delaunay: %Delaunay{points: []}}, {x, y})
      when is_number(x) and is_number(y),
      do: nil

  def find(%__MODULE__{delaunay: d}, {px, py}) when is_number(px) and is_number(py) do
    d.points
    |> Enum.with_index()
    |> Enum.min_by(fn {{x, y}, _i} -> (x - px) * (x - px) + (y - py) * (y - py) end)
    |> elem(1)
  end

  def find(%__MODULE__{}, _p), do: {:error, [{[1], {:type, :point}}]}
  def find(_v, _p), do: bad()

  # ── Shapes and columns (§10.2) ──────────────────────────────────────────────────────

  @doc "Site `i`'s cell as an IR path, `M … L … Z`; an empty cell draws nothing."
  @spec cell_path(t(), non_neg_integer()) :: IR.Path.t() | error
  def cell_path(%__MODULE__{} = v, i) do
    case cell(v, i) do
      {:error, _} = error -> error
      cell -> %IR.Path{commands: polygon(cell)}
    end
  end

  def cell_path(_v, _i), do: bad()

  @doc "Every cell as one IR path."
  @spec cells_path(t()) :: IR.Path.t() | error
  def cells_path(%__MODULE__{} = v), do: %IR.Path{commands: Enum.flat_map(cells(v), &polygon/1)}
  def cells_path(_v), do: bad()

  @doc "Every edge as one IR path, `M … L …` each."
  @spec edges_path(t()) :: IR.Path.t() | error
  def edges_path(%__MODULE__{} = v) do
    commands =
      Enum.flat_map(edges(v), fn {{x0, y0}, {x1, y1}} -> [{:M, x0, y0}, {:L, x1, y1}] end)

    %IR.Path{commands: commands}
  end

  def edges_path(_v), do: bad()

  @doc """
  The voronoi step's columns (spec/09 §10.2), `rows` mapping a site's position to its
  input row: for `:cells` one row per site in input order, `"row"`, `"index"` and `"path"`
  (the closed clipped cell, empty for a site without one); for `:edges` one row per edge,
  `"x0"`, `"y0"`, `"x1"`, `"y1"` and `"path"`. The output is the atom or its spelling.
  """
  @spec columns(t(), :cells | :edges, [term()]) :: %{String.t() => [term()]} | error
  def columns(%__MODULE__{delaunay: d} = v, :cells, rows) when is_list(rows) do
    if length(rows) == length(d.points) do
      cells = cells(v)

      %{
        "row" => rows,
        "index" => Enum.to_list(0..(length(rows) - 1)//1),
        "path" => Enum.map(cells, &%IR.Path{commands: polygon(&1)})
      }
    else
      {:error, [{[2], {:length, length(d.points)}}]}
    end
  end

  def columns(%__MODULE__{} = v, :edges, rows) when is_list(rows) do
    edges = edges(v)

    %{
      "x0" => Enum.map(edges, fn {{x, _}, _} -> x end),
      "y0" => Enum.map(edges, fn {{_, y}, _} -> y end),
      "x1" => Enum.map(edges, fn {_, {x, _}} -> x end),
      "y1" => Enum.map(edges, fn {_, {_, y}} -> y end),
      "path" =>
        Enum.map(edges, fn {{x0, y0}, {x1, y1}} ->
          %IR.Path{commands: [{:M, x0, y0}, {:L, x1, y1}]}
        end)
    }
  end

  def columns(%__MODULE__{}, output, _rows) when output in [:cells, :edges],
    do: {:error, [{[2], {:type, :list}}]}

  def columns(%__MODULE__{} = v, output, rows) do
    case Options.member([:cells, :edges], :output).(output) do
      {:ok, output} -> columns(v, output, rows)
      {:error, reason} -> {:error, [{[1], reason}]}
    end
  end

  def columns(_v, _output, _rows), do: bad()

  defp bad, do: {:error, [{[], {:type, :voronoi}}]}

  # ── Geometry ────────────────────────────────────────────────────────────────────────

  defp polygon([]), do: []

  defp polygon([{x0, y0} | rest]),
    do: [{:M, x0, y0} | Enum.map(rest, fn {x, y} -> {:L, x, y} end)] ++ [:Z]

  # Each point's first position among equal points.
  defp first_occurrences(points) do
    points
    |> Enum.with_index()
    |> Enum.reduce(%{}, fn {p, i}, acc -> Map.put_new(acc, p, i) end)
  end

  # The triangles each point is a vertex of, in triangle order.
  defp incident(%Delaunay{triangles: flat}) do
    flat
    |> Enum.with_index()
    |> Enum.reduce(%{}, fn {p, e}, acc -> Map.update(acc, p, [div(e, 3)], &[div(e, 3) | &1]) end)
    |> Map.new(fn {p, ts} -> {p, ts |> Enum.reverse() |> Enum.uniq()} end)
  end

  # Each hull site's two rays, `[{origin, direction}]`: from the circumcenter of the triangle
  # on each of its hull edges, along that edge's outward normal (d3-delaunay's
  # `_init`'s rays: the hull edge u -> v with the interior on its left points out to its
  # right).
  defp rays(%__MODULE__{delaunay: d, circumcenters: centers}, points) do
    centers = List.to_tuple(centers)
    triangles = List.to_tuple(d.triangles)

    d.halfedges
    |> Enum.with_index()
    |> Enum.filter(fn {h, _e} -> h == -1 end)
    |> Enum.reduce(%{}, fn {_h, e}, acc ->
      t = div(e, 3)
      a = elem(triangles, e)
      b = elem(triangles, 3 * t + rem(e - 3 * t + 1, 3))
      ray = {elem(centers, t), outward(elem(points, a), elem(points, b))}

      acc
      |> Map.update(a, [ray], &[ray | &1])
      |> Map.update(b, [ray], &[ray | &1])
    end)
  end

  # The unit outward normal of the hull edge u -> w, the interior on its left.
  defp outward({ux, uy}, {wx, wy}) do
    {dx, dy} = {wx - ux, wy - uy}
    l = :math.sqrt(dx * dx + dy * dy)
    if l == 0, do: {0.0, 0.0}, else: {dy / l, -dx / l}
  end

  # A distance past which a ray has left the bounds whatever its origin: a far point there
  # stands for the ray's end.
  defp reach({x0, y0, x1, y1}, centers, points) do
    span =
      Enum.reduce(centers ++ points, abs(x1 - x0) + abs(y1 - y0), fn {x, y}, acc ->
        max(acc, abs(x - x0) + abs(y - y0) + abs(x - x1) + abs(y - y1))
      end)

    4 * span
  end

  # A hull site's two rays as far points, with one more along their bisector so the closing
  # chord stays outside the bounds however wide the angle between them.
  defp far_points(nil, _reach), do: []

  defp far_points([{{ax, ay}, {adx, ady}}, {{bx, by}, {bdx, bdy}}], reach) do
    {sx, sy} = {adx + bdx, ady + bdy}
    l = :math.sqrt(sx * sx + sy * sy)
    {mx, my} = {(ax + bx) / 2, (ay + by) / 2}
    bisector = if l == 0, do: [], else: [{mx + sx / l * reach * 2, my + sy / l * reach * 2}]

    [{ax + adx * reach, ay + ady * reach}, {bx + bdx * reach, by + bdy * reach}] ++ bisector
  end

  defp far_points(_rays, _reach), do: []

  defp sort_ccw(points, {cx, cy}),
    do: Enum.sort_by(points, fn {x, y} -> :math.atan2(y - cy, x - cx) end)

  # Collinear sites: the bounds cut by the perpendicular bisector to each neighbor along the
  # line; one site the whole bounds; a duplicate nothing.
  defp line_cells(points, firsts, bounds) do
    corners = rectangle(bounds)

    distinct =
      points |> Enum.with_index() |> Enum.filter(fn {p, i} -> Map.get(firsts, p) == i end)

    neighbors =
      case distinct do
        [{{x0, y0}, _}, {{x1, y1}, _} | _] ->
          {dx, dy} = {x1 - x0, y1 - y0}
          sorted = Enum.sort_by(distinct, fn {{x, y}, _} -> x * dx + y * dy end)

          sorted
          |> Enum.with_index()
          |> Map.new(fn {{_p, i}, k} ->
            {i,
             Enum.flat_map(
               [k - 1, k + 1],
               &if(&1 >= 0 and &1 < length(sorted), do: [elem(Enum.at(sorted, &1), 0)], else: [])
             )}
          end)

        _ ->
          %{}
      end

    for {p, i} <- Enum.with_index(points) do
      if Map.get(firsts, p) != i,
        do: [],
        else: Enum.reduce(Map.get(neighbors, i, []), corners, &half_plane(&2, p, &1))
    end
  end

  # The part of `polygon` nearer `site` than `other`: Sutherland–Hodgman against the
  # perpendicular bisector.
  defp half_plane(polygon, {sx, sy}, {ox, oy}) do
    {nx, ny} = {ox - sx, oy - sy}
    c = (ox * ox + oy * oy - sx * sx - sy * sy) / 2
    clip_by(polygon, fn {x, y} -> c - (nx * x + ny * y) end, nil)
  end

  defp rectangle({x0, y0, x1, y1}), do: [{x0, y0}, {x1, y0}, {x1, y1}, {x0, y1}]

  # A convex polygon clipped to the bounds: Sutherland–Hodgman against each side, in work
  # linear in its vertices (visualize indexed the list, quadratic).
  defp clip([], _corners), do: []

  defp clip(polygon, [{x0, y0}, {x1, _}, {_, y1}, _]) do
    polygon
    |> clip_by(fn {x, _} -> x - x0 end, {:x, x0})
    |> clip_by(fn {x, _} -> x1 - x end, {:x, x1})
    |> clip_by(fn {_, y} -> y - y0 end, {:y, y0})
    |> clip_by(fn {_, y} -> y1 - y end, {:y, y1})
    |> dedup()
  end

  # Consecutive equal vertices, the last against the first too, drawn once: cocircular
  # sites share a circumcenter.
  defp dedup([]), do: []

  defp dedup(polygon) do
    polygon = Enum.dedup(polygon)

    if length(polygon) > 1 and hd(polygon) == List.last(polygon),
      do: Enum.drop(polygon, -1),
      else: polygon
  end

  # Keeps the part of `polygon` where `side` is non-negative; a cut on a side of the bounds
  # lies exactly on it.
  defp clip_by([], _side, _axis), do: []

  defp clip_by(polygon, side, axis) do
    polygon
    |> Enum.zip(tl(polygon) ++ [hd(polygon)])
    |> Enum.flat_map(fn {a, b} ->
      {sa, sb} = {side.(a), side.(b)}

      cond do
        sa >= 0 and sb >= 0 -> [b]
        sa >= 0 -> [cut(a, b, sa, sb, axis)]
        sb >= 0 -> [cut(a, b, sa, sb, axis), b]
        true -> []
      end
    end)
  end

  defp cut({ax, ay}, {bx, by}, sa, sb, axis) do
    t = sa / (sa - sb)

    case axis do
      {:x, x} -> {x, ay + t * (by - ay)}
      {:y, y} -> {ax + t * (bx - ax), y}
      nil -> {ax + t * (bx - ax), ay + t * (by - ay)}
    end
  end

  # A segment clipped to the bounds (Liang–Barsky), or `nil` when none of it is inside.
  defp clip_segment({{ax, ay}, {bx, by}}, {x0, y0, x1, y1}) do
    {dx, dy} = {bx - ax, by - ay}

    result =
      Enum.reduce_while(
        [{-dx, ax - x0}, {dx, x1 - ax}, {-dy, ay - y0}, {dy, y1 - ay}],
        {0.0, 1.0},
        fn {p, q}, {t0, t1} ->
          cond do
            p == 0 and q < 0 -> {:halt, nil}
            p == 0 -> {:cont, {t0, t1}}
            p < 0 -> {:cont, {max(t0, q / p), t1}}
            true -> {:cont, {t0, min(t1, q / p)}}
          end
        end
      )

    case result do
      {t0, t1} when t0 <= t1 ->
        start = if t0 == 0, do: {ax, ay}, else: {ax + t0 * dx, ay + t0 * dy}
        stop = if t1 == 1, do: {bx, by}, else: {ax + t1 * dx, ay + t1 * dy}
        {start, stop}

      _outside ->
        nil
    end
  end

  # The circumcenter of a triangle, or its centroid when it is degenerate (visualize's).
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
end
