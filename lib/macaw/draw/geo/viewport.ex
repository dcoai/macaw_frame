defmodule Macaw.Draw.Geo.Viewport do
  @moduledoc """
  A geographic view, a projection and a plot size, as the `:point` box window of
  `macaw_data` and back, and the pan and zoom gestures that move it (spec/09 §8).

  A box is `%{west, south, east, north}` in degrees, latitudes in `[−90, 90]` with
  `south ≤ north`, longitudes in `[−180, 180]`, `west` east of `east` when the box crosses
  the antimeridian: the window `macaw_data` serves for a `:point` window field
  (`Macaw.Data.Source.Request.box?/1`).

  The sampled box of a projection that has no tiles is visualize's `Projection.box/2`
  (visualize #1098, D-292), padded outward by one grid step (decision 7); the exact box of
  a tile-aligned Mercator, `fit_box/4`, `pan/2` and `zoom/4` are new.

      iex> alias Macaw.Draw.Geo.{Projection, Viewport}
      iex> {:ok, p} = Projection.new(:equirectangular, scale: 800, rotate: {-170, 0}, translate: {300, 150})
      iex> {:ok, %{west: w, east: e}} = Viewport.box(p, {600, 300})
      iex> {round(w), round(e)}
      {167, -147}
  """

  alias Macaw.Draw.Geo.{Options, Projection, Tiles}
  alias Macaw.Draw.Scale.Check

  @deg 180 / :math.pi()

  # The latitude whose Mercator ordinate is π: the edge of the tile plane.
  @mercator_edge 85.0511287798066

  # The grid the sampled box inverts: `@steps + 1` pixels a side, edges included.
  @steps 32

  @typedoc "A `:point` box window."
  @type box :: %{west: number(), south: number(), east: number(), north: number()}
  @typedoc "A refusal: faults with their paths."
  @type error :: {:error, [Macaw.Layers.Fault.t()]}

  # ── The view as a box (§8.1) ────────────────────────────────────────────────────────

  @doc """
  The box a plot of `{width, height}` pixels shows through `projection` (spec/09 §8.1):
  `{:ok, box}`, or `{:error, :empty}` when nothing of the sphere is in view.

  A tile-aligned projection is answered exactly from its plane; any other is sampled on a
  33 × 33 grid of pixels, each kept only when it round-trips within half a pixel, with a
  pole in view spanning every longitude, longitudes covered by the shortest arc, and the
  box padded outward by one grid step. Option `margin` (degrees, `0`) widens it further on
  every side.
  """
  @spec box(Projection.t(), {number(), number()}, keyword() | map()) ::
          {:ok, box()} | {:error, :empty} | error
  def box(projection, size, opts \\ [])

  def box(%Projection{} = proj, {width, height}, opts)
      when is_number(width) and is_number(height) and width >= 0 and height >= 0 do
    with {:ok, %{margin: margin}} <-
           Options.read(opts, [{:margin, 0, &Options.non_negative_number/1}]) do
      case Tiles.aligned(proj) do
        :ok -> {:ok, proj |> exact(width, height) |> widen(margin, margin)}
        {:error, _no_tiles} -> sampled(proj, width, height, margin)
      end
    end
  end

  def box(proj, _size, _opts) when is_struct(proj, Projection),
    do: {:error, [{[1], {:type, :size}}]}

  def box(_proj, _size, _opts), do: Check.bad(:projection)

  # The tile plane inverted at the plot's edges: longitude is linear in x, latitude the
  # inverse Mercator of y, clamped to the plane's edge.
  defp exact(
         %Projection{scale: k, translate: {tx, ty}, center: {clon, _}, rotate: {l, _, _}},
         w,
         h
       ) do
    m = l + clon
    west = m + (0 - tx) / k * @deg
    east = m + (w - tx) / k * @deg
    lat = fn y -> (2 * :math.atan(:math.exp(saturated((ty - y) / k))) - :math.pi() / 2) * @deg end
    clamp_lat = &(&1 |> max(-@mercator_edge) |> min(@mercator_edge))

    {west, east} =
      if east - west >= 360, do: {-180, 180}, else: {normalize(west), normalize(east)}

    %{west: west, south: clamp_lat.(lat.(h)), east: east, north: clamp_lat.(lat.(0))}
  end

  defp saturated(x), do: x |> max(-700.0) |> min(700.0)

  defp sampled(proj, width, height, margin) do
    grid =
      for i <- 0..@steps, j <- 0..@steps, into: %{} do
        {{i, j}, in_view(proj, width * i / @steps, height * j / @steps)}
      end

    seen = for {_ij, {lon, lat}} <- grid, do: {wrap(lon), lat}
    north? = pole_in?(proj, 90, width, height)
    south? = pole_in?(proj, -90, width, height)

    if seen == [] and not north? and not south? do
      {:error, :empty}
    else
      {west, east} =
        if north? or south? or seen == [],
          do: {-180, 180},
          else: arc(Enum.map(seen, &elem(&1, 0)))

      lats = Enum.map(seen, &elem(&1, 1))

      box = %{
        west: west,
        south: if(south? or lats == [], do: -90, else: Enum.min(lats)),
        east: east,
        north: if(north? or lats == [], do: 90, else: Enum.max(lats))
      }

      {pad_lon, pad_lat} = grid_step(grid)
      {:ok, box |> widen(pad_lon, pad_lat) |> widen(margin, margin)}
    end
  end

  # A pixel's inverse, when it projects back within half a pixel: on the globe, within the
  # map; `nil` otherwise.
  defp in_view(proj, x, y) do
    with {lon, lat} <- Projection.invert(proj, x, y),
         {bx, by} <- Projection.project(proj, lon, lat),
         true <- abs(bx - x) < 0.5 and abs(by - y) < 0.5 do
      {lon, lat}
    else
      _off -> nil
    end
  end

  defp pole_in?(proj, lat, width, height) do
    case Projection.project(proj, 0, lat) do
      {x, y} -> x >= 0 and x <= width and y >= 0 and y <= height
      nil -> false
    end
  end

  # The shortest arc round the circle holding every longitude: the complement of the widest
  # gap between neighbors, or every longitude when no gap is wider than two grid steps.
  defp arc(lons) do
    sorted = lons |> Enum.sort() |> Enum.dedup()
    nexts = tl(sorted) ++ [hd(sorted) + 360]

    {gap, before, after_gap} =
      sorted
      |> Enum.zip(nexts)
      |> Enum.map(fn {a, b} -> {b - a, a, b} end)
      |> Enum.max_by(&elem(&1, 0))

    if gap <= 2 * 360 / @steps, do: {-180, 180}, else: {wrap(after_gap), before}
  end

  # One grid step's span on each axis (decision 7): the largest difference between the
  # kept values of grid neighbors, longitudes the short way round.
  defp grid_step(grid) do
    pairs =
      for {{i, j}, a} <- grid,
          a != nil,
          neighbor <- [{i + 1, j}, {i, j + 1}],
          b = Map.get(grid, neighbor),
          b != nil,
          do: {a, b}

    Enum.reduce(pairs, {0, 0}, fn {{lon0, lat0}, {lon1, lat1}}, {dlon, dlat} ->
      d = abs(wrap(lon1 - lon0))
      {max(dlon, d), max(dlat, abs(lat1 - lat0))}
    end)
  end

  # The box widened by `dlon` and `dlat` degrees on every side, latitude clamped to the
  # sphere and longitude kept short of a whole turn unless it already is one.
  defp widen(box, dlon, dlat) when dlon == 0 and dlat == 0, do: box

  defp widen(%{west: w, south: s, east: e, north: n}, dlon, dlat) do
    south = max(-90, s - dlat)
    north = min(90, n + dlat)

    if w == -180 and e == 180 do
      %{west: -180, south: south, east: 180, north: north}
    else
      span = if e >= w, do: e - w, else: e + 360 - w
      pad = min(dlon, max(0, (360 - span) / 2 - 1.0e-9))
      %{west: normalize(w - pad), south: south, east: normalize(e + pad), north: north}
    end
  end

  # A longitude in [-180, 180).
  defp wrap(lon), do: lon - 360 * :math.floor((lon + 180) / 360)

  # A longitude in [-180, 180], 180 kept.
  defp normalize(lon) when lon >= -180 and lon <= 180, do: lon
  defp normalize(lon), do: wrap(lon)

  # ── A box as a view (§8.2) ──────────────────────────────────────────────────────────

  @doc """
  The view that shows `box` in a plot of `{width, height}` (spec/09 §8.2): `Projection.fit/4`
  over the box's corners and edge midpoints, `east + 360` when it crosses the antimeridian,
  with `padding` as `fit/4` takes it. A tile-aligned projection first has its central
  meridian moved to the box's middle longitude by `rotate`'s lambda, so a crossing box is
  shown whole.
  """
  @spec fit_box(Projection.t(), {number(), number()}, box(), keyword() | map()) ::
          Projection.t() | error
  def fit_box(projection, size, box, opts \\ [])

  def fit_box(
        %Projection{} = proj,
        {width, height},
        %{west: w, south: s, east: e, north: n},
        opts
      )
      when is_number(width) and is_number(height) and is_number(w) and is_number(s) and
             is_number(e) and is_number(n) do
    e = if w > e, do: e + 360, else: e
    mid = (w + e) / 2

    proj =
      case Tiles.aligned(proj) do
        :ok -> Projection.rotate(proj, mid - elem(proj.center, 0), 0, 0)
        _other -> proj
      end

    points =
      for lon <- [w, mid, e],
          lat <- [s, (s + n) / 2, n],
          {lon, lat} != {mid, (s + n) / 2},
          do: {lon, lat}

    Projection.fit(proj, [[0, 0], [width, height]], points, opts)
  end

  def fit_box(proj, size, box, _opts) do
    faults([
      {is_struct(proj, Projection), [], :projection},
      {pair?(size), [1], :size},
      {box?(box), [2], :box}
    ])
  end

  defp box?(%{west: w, south: s, east: e, north: n}),
    do: is_number(w) and is_number(s) and is_number(e) and is_number(n)

  defp box?(_box), do: false

  # ── Pan and zoom (§8.3) ─────────────────────────────────────────────────────────────

  @doc """
  The view panned by `{dx, dy}` pixels (spec/09 §8.3): a flat map's `translate` moved by
  it; a globe (a projection with a `clip_angle`) turned under the pointer, `lambda`
  decreased by `dx · 180 / (π · scale)` and `phi` increased by `dy · 180 / (π · scale)`,
  clamped to `[−90, 90]`.
  """
  @spec pan(Projection.t(), {number(), number()}) :: Projection.t() | error
  def pan(%Projection{clip_angle: nil, translate: {tx, ty}} = proj, {dx, dy})
      when is_number(dx) and is_number(dy),
      do: %{proj | translate: {tx + dx, ty + dy}}

  def pan(%Projection{rotate: {l, p, g}, scale: k} = proj, {dx, dy})
      when is_number(dx) and is_number(dy) do
    turn = 180 / (:math.pi() * k)
    %{proj | rotate: {l - dx * turn, (p + dy * turn) |> max(-90) |> min(90), g}}
  end

  def pan(proj, delta),
    do: faults([{is_struct(proj, Projection), [], :projection}, {pair?(delta), [1], :pair}])

  @doc """
  The view zoomed by `k` about the pixel `{px, py}` (spec/09 §8.3): `scale` multiplied by
  `k`, clamped to `scale_range` (`{1, 1.0e9}`) and, with `snap: true` on a tile-aligned
  projection, moved to the nearest scale whose world width `2π · scale` is `256 · 2^z`; a
  flat map's `translate` moved so the point under the pixel stays fixed, a globe's center
  fixed.
  """
  @spec zoom(Projection.t(), number(), {number(), number()}, keyword() | map()) ::
          Projection.t() | error
  def zoom(projection, k, pointer, opts \\ [])

  def zoom(%Projection{scale: s0} = proj, k, {px, py}, opts)
      when is_number(k) and k > 0 and is_number(px) and is_number(py) do
    with {:ok, %{scale_range: {lo, hi}, snap: snap}} <-
           Options.read(opts, [
             {:scale_range, {1, 1.0e9}, &scale_range/1},
             {:snap, false, &Options.boolean/1}
           ]) do
      s1 = (s0 * k) |> max(lo) |> min(hi)
      s1 = if snap and Tiles.aligned(proj) == :ok, do: native(s1), else: s1

      case proj do
        %Projection{clip_angle: nil, translate: {tx, ty}} ->
          r = s1 / s0
          %{proj | scale: s1, translate: {px - r * (px - tx), py - r * (py - ty)}}

        _globe ->
          %{proj | scale: s1}
      end
    end
  end

  def zoom(proj, k, pointer, _opts) do
    faults([
      {is_struct(proj, Projection), [], :projection},
      {is_number(k) and k > 0, [1], :positive_number},
      {pair?(pointer), [2], :pair}
    ])
  end

  defp scale_range(v) do
    case Options.positive_pair(v) do
      {:ok, {lo, hi}} when lo <= hi -> {:ok, {lo, hi}}
      _other -> {:error, {:type, :scale_range}}
    end
  end

  defp pair?({a, b}), do: is_number(a) and is_number(b)
  defp pair?(_v), do: false

  # The type faults of the arguments whose check failed, each at its path.
  defp faults(checks),
    do: {:error, for({false, path, type} <- checks, do: {path, {:type, type}})}

  # The scale whose world, 2π · scale pixels, is 256 · 2^z for the nearest level z.
  defp native(scale) do
    z = round(:math.log2(2 * :math.pi() * scale / 256))
    256 * :math.pow(2, z) / (2 * :math.pi())
  end
end
