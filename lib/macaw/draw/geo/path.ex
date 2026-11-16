defmodule Macaw.Draw.Geo.Path do
  @moduledoc """
  GeoJSON drawn as `Macaw.Draw.IR.Path`s and measured in projected space (spec/09 §4),
  copied from visualize's `Visualize.Geo.Path` and the projection step of its
  `Visualize.Chart.Transform.Geo`.

      iex> alias Macaw.Draw.Geo.Path
      iex> {:ok, planar} = Path.new(projection: nil)
      iex> line = %{"type" => "LineString", "coordinates" => [[0, 0], [10, 5]]}
      iex> planar |> Path.path(line) |> Macaw.Draw.IR.Path.to_string()
      "M0,0L10,5"

  ## Clipping on the sphere

  With a projection, lines and polygons are clipped on the sphere before they are
  projected, as d3-geo clips them (§3, visualize D-127): under a projection with a
  `clip_angle` they are cut where they cross the small circle of that radius about the
  center, a line into several subpaths and a polygon closed along the circle; without one
  they are cut where they cross ±180° of the rotated frame and a polygon is closed along
  the seam and the poles. Winding is d3's: an exterior ring runs clockwise on a north-up
  map, and a ring wound the other way is the rest of the sphere (decision 10).

  ## Bad data

  A malformed part (a position that is not two numbers, coordinates of the wrong nesting,
  an unknown `"type"`) draws nothing, measures 0.0 and contributes no positions; `check/1`
  answers its faults at their paths (decision 11). A malformed position spoils the line,
  or the polygon, that holds it; a multi-geometry keeps its other members.
  """

  alias Macaw.Draw.Geo.Clip
  alias Macaw.Draw.Geo.Clip.{Antimeridian, Circle}
  alias Macaw.Draw.Geo.{Options, Projection}
  alias Macaw.Draw.IR
  alias Macaw.Draw.Scale.Check

  defstruct projection: nil, point_radius: 4.5

  @type t :: %__MODULE__{projection: Projection.t() | nil, point_radius: number()}
  @typedoc "A refusal: faults with their paths."
  @type error :: {:error, [Macaw.Layers.Fault.t()]}

  @doc """
  A geo path, its options checked at once (spec/09 §4.1): `projection` (a `Projection`,
  or `nil`, the default, to read positions as planar `x, y`) and `point_radius`
  (non-negative, `4.5`).
  """
  @spec new(keyword() | map()) :: {:ok, t()} | error
  def new(opts \\ []) do
    with {:ok, values} <-
           Options.read(opts, [
             {:projection, nil, Options.nilable(&projection/1)},
             {:point_radius, 4.5, &Options.non_negative_number/1}
           ]),
         do: {:ok, struct(__MODULE__, values)}
  end

  defp projection(%Projection{} = p), do: {:ok, p}
  defp projection(_p), do: {:error, {:type, :projection}}

  # ── Drawing (§4.2) ──────────────────────────────────────────────────────────────────

  @doc """
  The GeoJSON object as an IR path (spec/09 §4.2): a point as a circle of `point_radius`,
  each piece of a clipped line as `M` and `L`s, each ring of a clipped polygon closed with
  `Z`, the sphere as the projection's outline, the parts of multi-geometries, collections
  and features concatenated; an empty path for nothing to draw. Its numbers are the
  projected coordinates unrounded.
  """
  @spec path(t(), map()) :: IR.Path.t() | error
  def path(%__MODULE__{} = geo_path, geojson), do: geo_path |> parts(geojson) |> to_path()
  def path(geo_path, geojson), do: types(geo_path, geojson)

  @doc """
  `path/2` and `centroid/2` from one walk, so the clip runs once per row (spec/09 §4.2).
  """
  @spec path_and_centroid(t(), map()) :: {IR.Path.t(), {float(), float()} | nil} | error
  def path_and_centroid(%__MODULE__{} = geo_path, geojson) do
    parts = parts(geo_path, geojson)
    {to_path(parts), centroid_of(parts)}
  end

  def path_and_centroid(geo_path, geojson), do: types(geo_path, geojson)

  # ── Measures (§4.3) ─────────────────────────────────────────────────────────────────

  @doc """
  The arithmetic mean of the drawn path's vertices (a point's center for a point), or
  `nil` when nothing is drawn; not area-weighted (spec/09 §4.3).
  """
  @spec centroid(t(), map()) :: {float(), float()} | nil | error
  def centroid(%__MODULE__{} = geo_path, geojson),
    do: geo_path |> parts(geojson) |> centroid_of()

  def centroid(geo_path, geojson), do: types(geo_path, geojson)

  @doc """
  `[x0, y0, x1, y1]` over every vertex of the drawn path, the clipped lines and rings and
  the edge samples included, or `nil` when nothing is drawn (spec/09 §4.3).
  """
  @spec bounds(t(), map()) :: [float()] | nil | error
  def bounds(%__MODULE__{} = geo_path, geojson) do
    case geo_path |> parts(geojson) |> parts_points() do
      [] ->
        nil

      points ->
        {xs, ys} = Enum.unzip(points)
        {x0, x1} = Enum.min_max(xs)
        {y0, y1} = Enum.min_max(ys)
        [x0, y0, x1, y1]
    end
  end

  def bounds(geo_path, geojson), do: types(geo_path, geojson)

  @doc """
  The projected planar area (spec/09 §4.3): for a polygon `|shoelace(exterior)|` less
  each hole's, summed over multi-polygons and collections; 0.0 for points and lines. The
  rings are the geometry's own, each vertex placed by `Projection.project/3` and a clipped
  one dropped, not the clipped rings of §3.
  """
  @spec area(t(), map()) :: float() | error
  def area(%__MODULE__{} = geo_path, geojson) do
    {members, _faults} = read(geojson, [])

    Enum.reduce(members, 0.0, fn
      {:polygon, [exterior | holes]}, acc ->
        holes = Enum.reduce(holes, 0.0, &(&2 + abs(ring_area(geo_path, &1))))
        acc + abs(ring_area(geo_path, exterior)) - holes

      _other, acc ->
        acc
    end)
  end

  def area(geo_path, geojson), do: types(geo_path, geojson)

  @doc """
  Every position of a GeoJSON value at any depth of its `coordinates`, `geometries`,
  `geometry` or `features`, as `{lon, lat}`, a `nil` or non-numeric coordinate skipped
  (spec/09 §2.6): what a frame fits a slot of geometries to.
  """
  @spec positions(term()) :: [{number(), number()}]
  def positions([lon, lat | _]) when is_number(lon) and is_number(lat), do: [{lon, lat}]
  def positions(list) when is_list(list), do: Enum.flat_map(list, &positions/1)

  def positions(%{} = geo) when not is_struct(geo) do
    Enum.flat_map(
      [
        coordinates: "coordinates",
        geometries: "geometries",
        geometry: "geometry",
        features: "features"
      ],
      fn {atom, string} -> positions(Map.get(geo, string) || Map.get(geo, atom)) end
    )
  end

  def positions(_other), do: []

  @doc """
  `:ok`, or the faults of every malformed part of a GeoJSON value at its path
  (spec/09 §4.1, decision 11): `{:type, :geometry}` for a part that is no geometry map,
  `{:unknown, :geometry, type}` for a `"type"` of none of §4.1's, `{:type, :coordinates}`
  for coordinates of the wrong nesting and `{:type, :position}` for a position that is not
  two numbers.
  """
  @spec check(term()) :: :ok | error
  def check(geojson) do
    case read(geojson, []) do
      {_members, []} -> :ok
      {_members, faults} -> {:error, Enum.reverse(faults)}
    end
  end

  # ── The projection columns (§4.4) ───────────────────────────────────────────────────

  @doc """
  The projection step's point columns (spec/09 §4.4): `%{"row", "x", "y"}`, one row per
  input row; a point the projection clips keeps its row with `"x"` and `"y"` `nil`; a row
  whose longitude or latitude is missing or not a number is left out. `nil` reads the
  positions as planar.
  """
  @spec project_points(Projection.t() | nil, [term()], [term()]) ::
          %{String.t() => [term()]} | error
  def project_points(projection, lons, lats)
      when (is_struct(projection, Projection) or is_nil(projection)) and is_list(lons) and
             is_list(lats) do
    if length(lons) == length(lats) do
      rows =
        for {{lon, lat}, row} <- Enum.with_index(Enum.zip(lons, lats)),
            is_number(lon) and is_number(lat) do
          {row, place(projection, lon, lat)}
        end

      {xs, ys} = rows |> Enum.map(fn {_row, xy} -> xy_pair(xy) end) |> Enum.unzip()
      %{"row" => Enum.map(rows, &elem(&1, 0)), "x" => xs, "y" => ys}
    else
      {:error, [{[2], {:length, length(lons)}}]}
    end
  end

  def project_points(projection, lons, lats) do
    Check.types([
      {projection, {:struct, Projection, :projection}},
      {lons, :list},
      {lats, :list}
    ])
    |> nil_projection(projection)
  end

  @doc """
  The projection step's geometry columns (spec/09 §4.4): `%{"row", "path", "x", "y"}`, one
  row per input row whose value is a GeoJSON map, with its projected path and centroid; a
  geometry the projection clips whole keeps its row with `"path"`, `"x"` and `"y"` `nil`.
  A `{lon, lat}` `:point` value of two numbers is placed as a point, `"path"` `nil`
  (visualize #984, D-291). Any other value is left out.
  """
  @spec project_geometries(Projection.t() | nil, [term()]) :: %{String.t() => [term()]} | error
  def project_geometries(projection, geometries)
      when (is_struct(projection, Projection) or is_nil(projection)) and is_list(geometries) do
    geo_path = %__MODULE__{projection: projection}

    rows =
      for {value, row} <- Enum.with_index(geometries), placed = geometry_row(geo_path, value) do
        {row, placed}
      end

    {xs, ys} = rows |> Enum.map(fn {_row, {_path, xy}} -> xy_pair(xy) end) |> Enum.unzip()

    %{
      "row" => Enum.map(rows, &elem(&1, 0)),
      "path" => Enum.map(rows, fn {_row, {path, _xy}} -> path end),
      "x" => xs,
      "y" => ys
    }
  end

  def project_geometries(projection, geometries) do
    Check.types([{projection, {:struct, Projection, :projection}}, {geometries, :list}])
    |> nil_projection(projection)
  end

  defp geometry_row(geo_path, {lon, lat}) when is_number(lon) and is_number(lat),
    do: {nil, place(geo_path.projection, lon, lat)}

  defp geometry_row(geo_path, %{} = geojson) when not is_struct(geojson) do
    case path_and_centroid(geo_path, geojson) do
      {%IR.Path{commands: []}, _} -> {nil, nil}
      {path, centroid} -> {path, centroid}
    end
  end

  defp geometry_row(_geo_path, _value), do: nil

  defp place(nil, lon, lat), do: {lon, lat}
  defp place(projection, lon, lat), do: Projection.project(projection, lon, lat)

  defp xy_pair({x, y}), do: {x, y}
  defp xy_pair(nil), do: {nil, nil}

  # A `nil` projection is planar, not a type fault: the fault the struct check made for it
  # is dropped.
  defp nil_projection({:error, faults}, nil) do
    case Enum.reject(faults, &match?({[], {:type, :projection}}, &1)) do
      [] -> {:error, [{[], {:type, :projection}}]}
      faults -> {:error, faults}
    end
  end

  defp nil_projection(error, _projection), do: error

  defp types(geo_path, geojson) do
    Check.types([{geo_path, {:struct, __MODULE__, :geo_path}}, {geojson, :map}])
  end

  # ── Reading GeoJSON (§4.1) ──────────────────────────────────────────────────────────

  # The geometry members of a GeoJSON value, in order, each well formed:
  # `{:point, {lon, lat}}`, `{:line, [point]}`, `{:polygon, [ring]}` or `:sphere`; and the
  # faults of every malformed part, at their paths, last first.
  defp read(geojson, at) do
    {members, faults} = read(geojson, at, {[], []})
    {Enum.reverse(members), faults}
  end

  defp read(%{"type" => "FeatureCollection"} = fc, at, acc) do
    case Map.get(fc, "features") do
      features when is_list(features) ->
        features
        |> Enum.with_index()
        |> Enum.reduce(acc, fn {f, i}, acc -> read(f, at ++ ["features", i], acc) end)

      _other ->
        fault(acc, at ++ ["features"], {:type, :list})
    end
  end

  defp read(%{"type" => "Feature"} = feature, at, acc) do
    case Map.fetch(feature, "geometry") do
      {:ok, nil} -> acc
      {:ok, geometry} -> read(geometry, at ++ ["geometry"], acc)
      :error -> fault(acc, at ++ ["geometry"], :required)
    end
  end

  defp read(%{"type" => "Sphere"}, _at, {members, faults}), do: {[:sphere | members], faults}

  defp read(%{"type" => "GeometryCollection"} = gc, at, acc) do
    case Map.get(gc, "geometries") do
      geometries when is_list(geometries) ->
        geometries
        |> Enum.with_index()
        |> Enum.reduce(acc, fn {g, i}, acc -> read(g, at ++ ["geometries", i], acc) end)

      _other ->
        fault(acc, at ++ ["geometries"], {:type, :list})
    end
  end

  defp read(%{"type" => type} = geometry, at, acc)
       when type in ~w(Point MultiPoint LineString MultiLineString Polygon MultiPolygon) do
    at = at ++ ["coordinates"]

    case Map.get(geometry, "coordinates") do
      coordinates when is_list(coordinates) -> coordinates(type, coordinates, at, acc)
      _other -> fault(acc, at, {:type, :coordinates})
    end
  end

  defp read(%{"type" => type}, at, acc) when is_binary(type),
    do: fault(acc, at ++ ["type"], {:unknown, :geometry, type})

  defp read(_other, at, acc), do: fault(acc, at, {:type, :geometry})

  defp coordinates("Point", position, at, acc) do
    case position(position, at) do
      {:ok, p} -> member(acc, {:point, p})
      {:error, f} -> fault(acc, f)
    end
  end

  defp coordinates("MultiPoint", positions, at, acc) do
    positions
    |> Enum.with_index()
    |> Enum.reduce(acc, fn {p, i}, acc -> coordinates("Point", p, at ++ [i], acc) end)
  end

  defp coordinates("LineString", positions, at, acc) do
    case line(positions, at) do
      {:ok, points} -> member(acc, {:line, points})
      {:error, f} -> fault(acc, f)
    end
  end

  defp coordinates("MultiLineString", lines, at, acc),
    do: each(lines, at, acc, &coordinates("LineString", &1, &2, &3))

  defp coordinates("Polygon", rings, at, acc) do
    read_rings =
      rings
      |> Enum.with_index()
      |> Enum.map(fn {ring, i} -> line(ring, at ++ [i]) end)

    case Enum.find(read_rings, &match?({:error, _}, &1)) do
      nil -> member(acc, {:polygon, Enum.map(read_rings, &elem(&1, 1))})
      {:error, f} -> fault(acc, f)
    end
  end

  defp coordinates("MultiPolygon", polygons, at, acc),
    do: each(polygons, at, acc, &coordinates("Polygon", &1, &2, &3))

  defp each(items, at, acc, read) do
    items
    |> Enum.with_index()
    |> Enum.reduce(acc, fn
      {item, i}, acc when is_list(item) -> read.(item, at ++ [i], acc)
      {_item, i}, acc -> fault(acc, at ++ [i], {:type, :coordinates})
    end)
  end

  defp line(positions, at) when is_list(positions) do
    positions
    |> Enum.with_index()
    |> Enum.reduce_while({:ok, []}, fn {p, i}, {:ok, points} ->
      case position(p, at ++ [i]) do
        {:ok, point} -> {:cont, {:ok, [point | points]}}
        {:error, f} -> {:halt, {:error, f}}
      end
    end)
    |> case do
      {:ok, points} -> {:ok, Enum.reverse(points)}
      error -> error
    end
  end

  defp line(_positions, at), do: {:error, {at, {:type, :coordinates}}}

  defp position([lon, lat | _], _at) when is_number(lon) and is_number(lat), do: {:ok, {lon, lat}}
  defp position(_p, at), do: {:error, {at, {:type, :position}}}

  defp member({members, faults}, m), do: {[m | members], faults}
  defp fault({members, faults}, at, reason), do: {members, [{at, reason} | faults]}
  defp fault({members, faults}, f), do: {members, [f | faults]}

  # ── The walk (§4.2) ─────────────────────────────────────────────────────────────────

  # A GeoJSON value as the parts its path is drawn from, every vertex projected: a point
  # (its center and radius), a line and a ring (their vertices, in order). Lines and
  # polygons are clipped on the sphere first, so a line may become several and a polygon's
  # rings are the clipped rings.
  defp parts(geo_path, geojson) do
    {members, _faults} = read(geojson, [])
    Enum.flat_map(members, &member_parts(geo_path, &1))
  end

  defp member_parts(geo_path, {:point, {lon, lat}}) do
    case place(geo_path.projection, lon, lat) do
      {x, y} -> [{:point, x, y, geo_path.point_radius}]
      nil -> []
    end
  end

  defp member_parts(geo_path, {:line, points}), do: clip_parts(geo_path, :line, points)
  defp member_parts(geo_path, {:polygon, rings}), do: clip_parts(geo_path, :polygon, rings)
  defp member_parts(%{projection: nil}, :sphere), do: []
  defp member_parts(%{projection: proj}, :sphere), do: [{:ring, Projection.sphere(proj)}]

  # A line or a polygon's rings as parts. With a projection the vertices are taken into
  # the clip's frame, clipped there, and the clip's output projected; without one they are
  # planar and drawn as they are.
  defp clip_parts(%{projection: nil}, :line, points), do: [{:line, points}]
  defp clip_parts(%{projection: nil}, :polygon, rings), do: Enum.map(rings, &{:ring, &1})

  defp clip_parts(%{projection: proj}, :line, points) do
    clipper = clipper(proj)

    clipper
    |> Clip.line(frame(proj, clipper, points))
    |> Enum.map(&{:line, project_frame(proj, clipper, &1)})
  end

  defp clip_parts(%{projection: proj}, :polygon, rings) do
    clipper = clipper(proj)

    clipper
    |> Clip.polygon(Enum.map(rings, &frame(proj, clipper, &1)))
    |> Enum.map(&{:ring, project_frame(proj, clipper, &1)})
  end

  # The clip a projection's paths are cut by (d3-geo's preclip): the small circle of its
  # `clip_angle`, or the antimeridian without one, its seam sampled every degree but at
  # precision 0.
  defp clipper(%Projection{clip_angle: nil, precision: precision}),
    do: %Antimeridian{step: if(precision == 0, do: nil, else: 1)}

  defp clipper(%Projection{clip_angle: angle}), do: Circle.new(angle)

  # The antimeridian is the rotated frame's, before `center`; the circle is about the
  # projection's center, the clip test's frame (§2.5), and what it keeps is not tested
  # again. A vertex no map holds (a latitude past a pole, a coordinate past any place) is
  # left out before the clip.
  defp frame(proj, %Circle{}, points),
    do: for({lon, lat} <- points, on_sphere?(lon, lat), do: Projection.centered(proj, lon, lat))

  defp frame(proj, _clipper, points),
    do: for({lon, lat} <- points, on_sphere?(lon, lat), do: Projection.rotated(proj, lon, lat))

  defp on_sphere?(lon, lat), do: abs(lat) <= 90 and abs(lon) <= 1.0e6

  defp project_frame(proj, %Circle{}, points) do
    for {lon, lat} <- points, xy = Projection.project_centered(proj, lon, lat), xy != nil, do: xy
  end

  defp project_frame(proj, _clipper, points) do
    for {lon, lat} <- points, xy = Projection.project_rotated(proj, lon, lat), xy != nil, do: xy
  end

  # ── As an IR path: the coordinates as they are ──────────────────────────────────────

  defp to_path(parts) do
    commands = Enum.reduce(parts, [], &part_commands/2)
    %IR.Path{commands: Enum.reverse(commands)}
  end

  defp part_commands({:point, cx, cy, r}, acc) do
    [
      :Z,
      {:A, r, r, 0, 1, 1, cx - r, cy},
      {:A, r, r, 0, 1, 1, cx + r, cy},
      {:M, cx - r, cy} | acc
    ]
  end

  defp part_commands({:line, points}, acc), do: points_commands(points, acc)
  defp part_commands({:ring, []}, acc), do: acc
  defp part_commands({:ring, points}, acc), do: [:Z | points_commands(points, acc)]

  defp points_commands([], acc), do: acc

  defp points_commands([{x0, y0} | rest], acc),
    do: Enum.reduce(rest, [{:M, x0, y0} | acc], fn {x, y}, acc -> [{:L, x, y} | acc] end)

  # Every projected vertex of the parts, a point's center for a point part.
  defp parts_points(parts) do
    Enum.flat_map(parts, fn
      {:point, x, y, _r} -> [{x, y}]
      {_line_or_ring, points} -> points
    end)
  end

  defp centroid_of(parts) do
    case parts_points(parts) do
      [] ->
        nil

      points ->
        {n, sx, sy} =
          Enum.reduce(points, {0, 0, 0}, fn {x, y}, {n, sx, sy} -> {n + 1, sx + x, sy + y} end)

        {sx / n, sy / n}
    end
  end

  # ── Area ────────────────────────────────────────────────────────────────────────────

  defp ring_area(%{projection: nil}, points), do: shoelace(points)

  defp ring_area(%{projection: proj}, points) do
    points
    |> Enum.map(fn {lon, lat} -> Projection.project(proj, lon, lat) end)
    |> Enum.reject(&is_nil/1)
    |> shoelace()
  end

  # The shoelace sum over each vertex and the next, the last wrapping to the first, in work
  # linear in the vertices (visualize indexed the list, quadratic).
  defp shoelace([]), do: 0.0
  defp shoelace([_]), do: 0.0

  defp shoelace([first | rest] = points) do
    points
    |> Enum.zip(rest ++ [first])
    |> Enum.reduce(0, fn {{x0, y0}, {x1, y1}}, acc -> acc + x0 * y1 - x1 * y0 end)
    |> Kernel./(2)
  end
end
