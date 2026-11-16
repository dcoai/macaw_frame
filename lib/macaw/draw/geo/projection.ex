defmodule Macaw.Draw.Geo.Projection do
  @moduledoc """
  Map projections: `{longitude, latitude}` degrees to `{x, y}` pixels and back
  (spec/09 §2), copied from visualize's `Visualize.Geo.Projection`.

  A projection is built by `new/2`, its type an atom of `types/0` or the string of its
  spelling, every option checked at once; the setters (`scale/2`, `translate/3`, …) change
  one field of a checked projection, for the viewport's interactive transforms (§8.3), and
  answer `{:error, faults}` for a value of the wrong type (spec/09 decision 1). The raw
  mathematics of each type is in one of five internal family modules (§2.2).

      iex> alias Macaw.Draw.Geo.Projection
      iex> {:ok, p} = Projection.new("equirectangular", scale: 100, translate: {0, 0})
      iex> Projection.project(p, 90, 0)
      {157.07963267948966, -0.0}

  `project/3` is rotation (§2.4), the center subtracted, the clip test (§2.5), the raw
  projection, scale and translate with y flipped so north is up (§2.3); `invert/3` the
  reverse, without the clip test. `bounds/1`, `sphere/1`, `fit_extent/3` and `fit/4` are
  §2.6's.
  """

  import Macaw.Draw.Geo.Math, only: [asin: 1]

  alias Macaw.Draw.Geo.Options
  alias Macaw.Draw.Geo.Projection.{Azimuthal, Compromise, Conic, Cylindrical, Pseudocylindrical}
  alias Macaw.Draw.Scale.Check

  @deg_to_rad :math.pi() / 180
  @pi_rad :math.pi()
  @rad_to_deg 180 / :math.pi()

  # The largest magnitude a coordinate is placed at: beyond it a point is no place on a
  # map, and arithmetic on it could leave the floats (which raises on the BEAM).
  @limit 1.0e150

  # A raw coordinate's bound: a million degrees of longitude, or a million radii on the
  # unit plane, where the world is about 2π wide. Past it nothing is placed or inverted.
  @unit_limit 1.0e6

  # A latitude past a pole by more than rounding.
  @pole 90 + 1.0e-6

  defstruct type: :mercator,
            scale: 150,
            translate: {480, 250},
            center: {0, 0},
            rotate: {0, 0, 0},
            clip_angle: nil,
            precision: 0.5,
            parallels: {29.5, 45.5}

  @types [
    # Cylindrical
    :mercator,
    :equirectangular,
    :transverse_mercator,
    :cylindrical_equal_area,
    :miller,
    :gall_peters,
    # Azimuthal
    :orthographic,
    :stereographic,
    :azimuthal_equal_area,
    :azimuthal_equidistant,
    :gnomonic,
    # Conic
    :albers,
    :conic_conformal,
    :conic_equal_area,
    :conic_equidistant,
    :polyconic,
    :bonne,
    # Pseudocylindrical
    :mollweide,
    :sinusoidal,
    :eckert1,
    :eckert2,
    :eckert3,
    :eckert4,
    :eckert5,
    :eckert6,
    :hammer,
    :kavrayskiy7,
    :wagner4,
    :wagner6,
    :fahey,
    :collignon,
    :loximuthal,
    # Compromise
    :natural_earth,
    :equal_earth,
    :robinson,
    :winkel_tripel,
    :aitoff,
    :van_der_grinten
  ]

  @typedoc "A projection type: one of `types/0`."
  @type projection_type :: atom()

  @type t :: %__MODULE__{
          type: projection_type(),
          scale: number(),
          translate: {number(), number()},
          center: {number(), number()},
          rotate: {number(), number(), number()},
          clip_angle: number() | nil,
          precision: number(),
          parallels: {number(), number()}
        }

  @typedoc "A refusal: faults with their paths."
  @type error :: {:error, [Macaw.Layers.Fault.t()]}

  @families Map.new(
              Enum.map(Enum.slice(@types, 0, 6), &{&1, Cylindrical}) ++
                Enum.map(Enum.slice(@types, 6, 5), &{&1, Azimuthal}) ++
                Enum.map(Enum.slice(@types, 11, 6), &{&1, Conic}) ++
                Enum.map(Enum.slice(@types, 17, 15), &{&1, Pseudocylindrical}) ++
                Enum.map(Enum.slice(@types, 32, 6), &{&1, Compromise})
            )

  # d3-geo's default clip angles (spec/09 §2.5, visualize #510): the orthographic's horizon
  # a hair past 90° and the whole-sphere azimuthals' a hair short of 180°, so the circle a
  # path is clipped by is never degenerate.
  @clip_angles %{
    orthographic: 90 + 1.0e-6,
    stereographic: 142,
    gnomonic: 60,
    azimuthal_equal_area: 180 - 1.0e-3,
    azimuthal_equidistant: 180 - 1.0e-3
  }

  @doc """
  The 38 projection types in family order (spec/09 §2.2): the list a document's type is
  read by.
  """
  @spec types() :: [projection_type(), ...]
  def types, do: @types

  @doc """
  The internal family module of a type: `{:ok, module}`, or `:error` for anything that
  is not one of `types/0` (spec/09 §2).
  """
  @spec family(term()) :: {:ok, module()} | :error
  def family(type), do: Map.fetch(@families, type)

  @doc """
  A projection of `type`, every option checked at once (spec/09 §2.1): `{:ok, t}` or
  `{:error, faults}`.

  `type` is an atom of `types/0` or its spelling; an unknown one is
  `{[:type], {:unknown, :projection, spelling}}`. Options, as a keyword list or a map with
  atom or string keys: `scale` (positive, `150`), `translate` (`{x, y}`, `{480, 250}`),
  `center` (`{lon, lat}`, `{0, 0}`), `rotate` (`{lambda, phi}` or `{lambda, phi, gamma}`
  degrees, `{0, 0, 0}`), `clip_angle` (a number in `(0, 180]` or `nil`, the type's
  default), `precision` (non-negative, `0.5`) and `parallels` (`{phi1, phi2}`,
  `{29.5, 45.5}`). A pair may be a two-element list. `new/0` is `new(:mercator, [])`.
  """
  @spec new(projection_type() | String.t(), keyword() | map()) :: {:ok, t()} | error
  def new(type \\ :mercator, opts \\ []) do
    type = read_type(type)

    options =
      Options.read(opts, [
        {:scale, 150, &Options.positive_number/1},
        {:translate, {480, 250}, &Options.pair/1},
        {:center, {0, 0}, &Options.pair/1},
        {:rotate, {0, 0, 0}, &rotation/1},
        {:clip_angle, :default, Options.nilable(&clip/1)},
        {:precision, 0.5, &Options.non_negative_number/1},
        {:parallels, {29.5, 45.5}, &parallels/1}
      ])

    case {type, options} do
      {{:ok, type}, {:ok, values}} ->
        clip_angle =
          if values.clip_angle == :default,
            do: Map.get(@clip_angles, type),
            else: values.clip_angle

        {:ok, struct(__MODULE__, %{values | clip_angle: clip_angle} |> Map.put(:type, type))}

      {type, options} ->
        {:error, Macaw.Layers.Fault.sort(faults(type) ++ faults(options))}
    end
  end

  defp faults({:error, faults}), do: faults
  defp faults(_ok), do: []

  defp read_type(type) do
    case Options.member(@types, :projection).(type) do
      {:ok, type} -> {:ok, type}
      {:error, reason} -> {:error, [{[:type], reason}]}
    end
  end

  defp rotation({l, p}) when is_number(l) and is_number(p), do: {:ok, {l, p, 0}}

  defp rotation({l, p, g}) when is_number(l) and is_number(p) and is_number(g),
    do: {:ok, {l, p, g}}

  defp rotation(list) when is_list(list) and length(list) in [2, 3],
    do: rotation(List.to_tuple(list))

  defp rotation(_v), do: {:error, {:type, :rotation}}

  defp parallels(v) do
    case Options.pair(v) do
      {:ok, {a, b}} when abs(a) < 90 and abs(b) < 90 -> {:ok, {a, b}}
      _other -> {:error, {:type, :parallels}}
    end
  end

  defp clip(v)
       when is_number(v) and v > 0 and v <= 180,
       do: {:ok, v}

  defp clip(_v), do: {:error, {:type, :clip_angle}}

  # ── Setters (decision 1) ────────────────────────────────────────────────────────────

  @doc "Sets the scale, a positive number."
  @spec scale(t(), number()) :: t() | error
  def scale(%__MODULE__{} = proj, s) when is_number(s) and s > 0, do: %{proj | scale: s}
  def scale(%__MODULE__{}, _s), do: Check.bad(:positive_number)
  def scale(proj, s), do: Check.types([{proj, {:struct, __MODULE__, :projection}}, {s, :number}])

  @doc "Sets the translation, the pixel position of the raw origin."
  @spec translate(t(), number(), number()) :: t() | error
  def translate(%__MODULE__{} = proj, x, y) when is_number(x) and is_number(y),
    do: %{proj | translate: {x, y}}

  def translate(proj, x, y), do: typed(proj, [x, y])

  @doc "Sets the center, `{lon, lat}` degrees subtracted after rotation (§2.4)."
  @spec center(t(), number(), number()) :: t() | error
  def center(%__MODULE__{} = proj, lon, lat) when is_number(lon) and is_number(lat),
    do: %{proj | center: {lon, lat}}

  def center(proj, lon, lat), do: typed(proj, [lon, lat])

  @doc """
  Sets the rotation `{lambda, phi, gamma}` in degrees: d3-geo's `projection.rotate` at
  `[-lambda, phi, gamma]` (spec/09 §2.4). `lambda` is the central meridian, `phi` tilts
  the globe toward or away from the viewer, `gamma` rolls it; `rotate/3` sets gamma 0.
  """
  @spec rotate(t(), number(), number(), number()) :: t() | error
  def rotate(proj, lambda, phi, gamma \\ 0)

  def rotate(%__MODULE__{} = proj, lambda, phi, gamma)
      when is_number(lambda) and is_number(phi) and is_number(gamma),
      do: %{proj | rotate: {lambda, phi, gamma}}

  def rotate(proj, lambda, phi, gamma), do: typed(proj, [lambda, phi, gamma])

  @doc "Sets the clip angle: a number in `(0, 180]`, or `nil` for none (§2.5)."
  @spec clip_angle(t(), number() | nil) :: t() | error
  def clip_angle(%__MODULE__{} = proj, nil), do: %{proj | clip_angle: nil}

  def clip_angle(%__MODULE__{} = proj, a) when is_number(a) and a > 0 and a <= 180,
    do: %{proj | clip_angle: a}

  def clip_angle(%__MODULE__{}, _a), do: Check.bad(:clip_angle)

  def clip_angle(_proj, _a), do: Check.bad(:projection)

  @doc """
  Sets the precision, a non-negative number (§2.1): `0` draws an edge a path is clipped
  along straight between the clip's own points; any other value samples it every degree.
  """
  @spec precision(t(), number()) :: t() | error
  def precision(%__MODULE__{} = proj, p) when is_number(p) and p >= 0, do: %{proj | precision: p}
  def precision(%__MODULE__{}, _p), do: Check.bad(:non_negative_number)

  def precision(proj, p),
    do: Check.types([{proj, {:struct, __MODULE__, :projection}}, {p, :number}])

  @doc """
  Sets the standard parallels of the conic types (`phi1` alone for `:bonne` and
  `:loximuthal`), latitudes strictly between −90 and 90; one outside is
  `{[n], {:type, :latitude}}` at its position.
  """
  @spec parallels(t(), number(), number()) :: t() | error
  def parallels(%__MODULE__{} = proj, phi1, phi2)
      when is_number(phi1) and is_number(phi2) and abs(phi1) < 90 and abs(phi2) < 90,
      do: %{proj | parallels: {phi1, phi2}}

  def parallels(%__MODULE__{}, phi1, phi2) when is_number(phi1) and is_number(phi2) do
    {:error, for({v, i} <- [{phi1, 1}, {phi2, 2}], abs(v) >= 90, do: {[i], {:type, :latitude}})}
  end

  def parallels(proj, phi1, phi2), do: typed(proj, [phi1, phi2])

  defp typed(proj, numbers),
    do:
      Check.types([
        {proj, {:struct, __MODULE__, :projection}} | Enum.map(numbers, &{&1, :number})
      ])

  # ── The pipeline (§2.3) ─────────────────────────────────────────────────────────────

  @doc """
  The pixel position of `{lon, lat}` degrees, or `nil` when the point is clipped or the
  raw projection cannot place it (spec/09 §2.3). Output is floats.
  """
  @spec project(t(), number(), number()) :: {float(), float()} | nil | error
  def project(%__MODULE__{} = proj, lon, lat)
      when is_number(lon) and is_number(lat) and abs(lon) <= @limit and abs(lat) <= @limit do
    {lon, lat} = apply_rotation(lon, lat, proj.rotate)
    project_rotated(proj, lon, lat)
  end

  def project(%__MODULE__{}, lon, lat) when is_number(lon) and is_number(lat), do: nil
  def project(proj, lon, lat), do: typed(proj, [lon, lat])

  @doc false
  # The point in the rotated frame, longitude in [-180, 180] (spec/09 §2.3), where
  # `Geo.Path` clips on the sphere without a clip angle (§3).
  @spec rotated(t(), number(), number()) :: {number(), number()}
  def rotated(%__MODULE__{} = proj, lon, lat) do
    {lon, lat} = apply_rotation(lon, lat, proj.rotate)
    {normalize_longitude(lon), lat}
  end

  @doc false
  # The rest of `project/3` for a point already in the rotated frame: the center
  # subtracted, the clip test, the raw projection, scale and translate.
  @spec project_rotated(t(), number(), number()) :: {float(), float()} | nil
  def project_rotated(%__MODULE__{} = proj, lon, lat) do
    {center_lon, center_lat} = proj.center
    lon = lon - center_lon
    lat = lat - center_lat

    if clipped?(proj, lon, lat), do: nil, else: raw(proj, lon, lat)
  end

  @doc false
  # The point in the rotated and centered frame, the frame of the clip test (§2.5), where
  # `Geo.Path` clips a projection with a clip angle by its small circle (§3).
  @spec centered(t(), number(), number()) :: {number(), number()}
  def centered(%__MODULE__{center: {0, 0}} = proj, lon, lat), do: rotated(proj, lon, lat)

  def centered(%__MODULE__{center: {center_lon, center_lat}} = proj, lon, lat) do
    {lon, lat} = rotated(proj, lon, lat)
    {normalize_longitude(lon - center_lon), lat - center_lat}
  end

  @doc false
  # A point of the centered frame the clip has kept, through the raw projection, scale and
  # translate: the clip was the clip test, so it is not tested again.
  @spec project_centered(t(), number(), number()) :: {float(), float()} | nil
  def project_centered(%__MODULE__{} = proj, lon, lat), do: raw(proj, lon, lat)

  @doc """
  The `{lon, lat}` degrees at pixel `{x, y}`, or `nil` where the raw inverse answers none
  (spec/09 §2.3): the inverse of scale and translate, the raw inverse, the center added
  and the inverse rotation. The clip test is not applied.
  """
  @spec invert(t(), number(), number()) :: {float(), float()} | nil | error
  def invert(%__MODULE__{} = proj, x, y)
      when is_number(x) and is_number(y) and abs(x) <= @limit and abs(y) <= @limit do
    {tx, ty} = proj.translate
    x = (x - tx) / proj.scale
    y = -(y - ty) / proj.scale

    if abs(x) <= @unit_limit and abs(y) <= @unit_limit do
      case module(proj.type).invert(proj.type, x, y, proj) do
        nil ->
          nil

        {lon, lat} ->
          {center_lon, center_lat} = proj.center
          apply_inverse_rotation(lon + center_lon, lat + center_lat, proj.rotate)
      end
    end
  end

  def invert(%__MODULE__{}, x, y) when is_number(x) and is_number(y), do: nil
  def invert(proj, x, y), do: typed(proj, [x, y])

  # ── Bounds, sphere and fitting (§2.6) ───────────────────────────────────────────────

  @doc """
  The extent `[x0, y0, x1, y1]` of the corners `{±180, ±85}` that project; every corner
  clipped answers `[tx - scale, ty - scale, tx + scale, ty + scale]` (spec/09 §2.6).
  """
  @spec bounds(t()) :: [number()] | error
  def bounds(%__MODULE__{} = proj) do
    projected =
      for {lon, lat} <- [{-180, -85}, {180, -85}, {180, 85}, {-180, 85}],
          xy = project(proj, lon, lat),
          xy != nil,
          do: xy

    if projected == [] do
      {tx, ty} = proj.translate
      [tx - proj.scale, ty - proj.scale, tx + proj.scale, ty + proj.scale]
    else
      {xs, ys} = Enum.unzip(projected)
      [Enum.min(xs), Enum.min(ys), Enum.max(xs), Enum.max(ys)]
    end
  end

  def bounds(_proj), do: Check.bad(:projection)

  @doc """
  The projection's outline as a closed list of `{x, y}` pixels, d3's `{type: "Sphere"}`
  (spec/09 §2.6): with a `clip_angle`, the small circle at that distance from the center
  at 360 bearings, projected without the clip test; without one, the antimeridian on either
  side and the two poles every degree, at ±85 for the Mercators and ±90 otherwise. A point
  the raw projection cannot place is dropped.
  """
  @spec sphere(t()) :: [{float(), float()}] | error
  def sphere(%__MODULE__{} = proj) do
    proj
    |> outline()
    |> Enum.map(fn {lon, lat} -> raw(proj, lon, lat) end)
    |> Enum.reject(&is_nil/1)
    |> close()
  end

  def sphere(_proj), do: Check.bad(:projection)

  defp outline(%{clip_angle: c}) when is_number(c) and c < 180 do
    c = c * @deg_to_rad

    for bearing <- 0..359 do
      b = bearing * @deg_to_rad
      lat = asin(sin(c) * cos(b))
      lon = :math.atan2(sin(b) * sin(c), cos(c))
      {lon / @deg_to_rad, lat / @deg_to_rad}
    end
  end

  defp outline(proj) do
    top = if proj.type in [:mercator, :transverse_mercator], do: 85, else: 90

    Enum.map(-top..top//1, &{-180, &1}) ++
      Enum.map(-179..179//1, &{&1, top}) ++
      Enum.map(top..-top//-1, &{180, &1}) ++
      Enum.map(179..-179//-1, &{&1, -top})
  end

  defp close([]), do: []
  defp close([first | _] = points), do: points ++ [first]

  @doc """
  The approximate, projection-independent fit (spec/09 §2.6): `scale` to
  `min(width / Δlon, height / Δlat) · 0.95` (deltas in radians), `center` to the
  geographic midpoint and `translate` to the extent's midpoint; `rotate` untouched. A
  geographic box with no extent on either axis does not bound the scale; with none on
  both the scale is kept.
  """
  @spec fit_extent(t(), [[number()]], [[number()]]) :: t() | error
  def fit_extent(%__MODULE__{} = proj, extent, geo) do
    case {Options.pair_of_pairs(extent), Options.pair_of_pairs(geo)} do
      {{:ok, {{x0, y0}, {x1, y1}}}, {:ok, {{lon0, lat0}, {lon1, lat1}}}} ->
        scale =
          [{x1 - x0, abs(lon1 - lon0)}, {y1 - y0, abs(lat1 - lat0)}]
          |> Enum.filter(fn {_px, deg} -> deg > 0 end)
          |> Enum.map(fn {px, deg} -> abs(px) / (deg * @deg_to_rad) end)
          |> Enum.min(fn -> proj.scale / 0.95 end)

        %{
          proj
          | scale: if(scale > 0, do: scale * 0.95, else: proj.scale),
            center: {(lon0 + lon1) / 2, (lat0 + lat1) / 2},
            translate: {(x0 + x1) / 2, (y0 + y1) / 2}
        }

      {e, g} ->
        {:error, type_faults(e, [1]) ++ type_faults(g, [2])}
    end
  end

  def fit_extent(_proj, _extent, _geo), do: Check.bad(:projection)

  defp type_faults({:ok, _}, _path), do: []
  defp type_faults(:error, path), do: [{path, {:type, :extent}}]

  # The mean Earth radius in meters, which a fit's `min_span` is measured on (§2.6).
  @earth_radius 6_371_008.8

  @doc """
  The projection-aware fit, d3-geo's `fitExtent` over `{lon, lat}` points (spec/09 §2.6,
  visualize #475): `scale` and `translate` set so the points' projected bounds fill the
  pixel box `[[x0, y0], [x1, y1]]` on the tighter axis, centered in it. `center`, `rotate`,
  `clip_angle` and `parallels` are untouched, so a fitted Mercator stays tile-aligned.

  Options: `padding` (pixels, `0`), the box inset on every side; `min_span` (meters, `0`):
  above 0, four points about the center of the points' bounds widen them to at least
  that span on both axes (visualize #828, D-212). A point that is no `{lon, lat}` of
  numbers is skipped; with no projectable point the projection is answered unchanged.

      iex> alias Macaw.Draw.Geo.Projection
      iex> {:ok, p} = Projection.new(:mercator)
      iex> p = Projection.fit(p, [[0, 0], [100, 100]], [{-10, 0}, {10, 0}])
      iex> {x0, _} = Projection.project(p, -10, 0)
      iex> {x1, _} = Projection.project(p, 10, 0)
      iex> {Float.round(x0, 6), Float.round(x1, 6), p.center}
      {0.0, 100.0, {0, 0}}
  """
  @spec fit(t(), [[number()]], [{number(), number()}], keyword() | map()) :: t() | error
  def fit(proj, box, points, opts \\ [])

  def fit(%__MODULE__{} = proj, box, points, opts)
      when is_list(points) and (is_list(opts) or (is_map(opts) and not is_struct(opts))) do
    with {:ok, {{x0, y0}, {x1, y1}}} <- box_of(box),
         {:ok, %{padding: pad, min_span: span}} <-
           Options.read(opts, [
             {:padding, 0, &Options.non_negative_number/1},
             {:min_span, 0, &Options.non_negative_number/1}
           ]) do
      points = for {lon, lat} = p <- points, is_number(lon) and is_number(lat), do: p
      fit_points(proj, {x0 + pad, y0 + pad, x1 - pad, y1 - pad}, spanned(points, span))
    end
  end

  def fit(%__MODULE__{}, _box, points, _opts) when is_list(points),
    do: {:error, [{[3], {:type, :options}}]}

  def fit(proj, box, points, _opts),
    do: Check.types([{proj, {:struct, __MODULE__, :projection}}, {box, :list}, {points, :list}])

  defp box_of(box) do
    case Options.pair_of_pairs(box) do
      {:ok, corners} -> {:ok, corners}
      :error -> {:error, [{[1], {:type, :extent}}]}
    end
  end

  defp fit_points(proj, {x0, y0, x1, y1}, points) do
    probe = %{proj | scale: 150, translate: {0, 0}}
    projected = for {lon, lat} <- points, xy = project(probe, lon, lat), xy != nil, do: xy

    case projected do
      [] ->
        proj

      _some ->
        {xs, ys} = Enum.unzip(projected)
        {bx0, bx1} = Enum.min_max(xs)
        {by0, by1} = Enum.min_max(ys)
        w = x1 - x0
        h = y1 - y0

        k =
          [{w, bx1 - bx0}, {h, by1 - by0}]
          |> Enum.filter(fn {_box, extent} -> extent > 0 end)
          |> Enum.map(fn {box, extent} -> box / extent end)
          |> Enum.min(fn -> proj.scale / 150 end)

        if k > 0 and k <= @limit do
          %{
            proj
            | scale: 150 * k,
              translate: {x0 + (w - k * (bx1 + bx0)) / 2, y0 + (h - k * (by1 + by0)) / 2}
          }
        else
          proj
        end
    end
  end

  # The points of a fit and, with a `min_span`, four more about the center of their bounds
  # (visualize #828, D-212): half the span north and south along its meridian, east and
  # west along its parallel, the latter only where the parallel has length.
  defp spanned([], _span), do: []
  defp spanned(points, span) when span <= 0, do: points

  defp spanned(points, span) do
    {lons, lats} = Enum.unzip(points)
    {lon0, lon1} = Enum.min_max(lons)
    {lat0, lat1} = Enum.min_max(lats)
    {lon, lat} = {(lon0 + lon1) / 2, (lat0 + lat1) / 2}
    dlat = min(span / 2 / @earth_radius * @rad_to_deg, 180)
    c = :math.cos(lat * @deg_to_rad)
    east_west = if c > 1.0e-9, do: [{lon - dlat / c, lat}, {lon + dlat / c, lat}], else: []

    points ++ east_west ++ [{lon, lat - dlat}, {lon, lat + dlat}]
  end

  # ── Family dispatch ─────────────────────────────────────────────────────────────────

  defp module(type), do: Map.fetch!(@families, type)

  # The raw projection of a point already rotated and centered, scaled and translated;
  # `nil` where the family answers none or the result would leave the floats. A latitude
  # past a pole (which only a center subtracted in degrees makes) is no point of the
  # sphere, and a longitude a million degrees out is no place on a map: neither is placed.
  defp raw(_proj, lon, lat) when abs(lat) > @pole or abs(lon) > @unit_limit, do: nil

  defp raw(proj, lon, lat) do
    case module(proj.type).project(proj.type, lon, lat, proj) do
      {x, y} -> place(proj, x, y)
      nil -> nil
    end
  end

  defp place(%{scale: k, translate: {tx, ty}}, x, y)
       when abs(x) <= @limit and abs(y) <= @limit and k <= @limit and abs(tx) <= @limit and
              abs(ty) <= @limit,
       do: {x * k + tx, -y * k + ty}

  defp place(_proj, _x, _y), do: nil

  # ── Rotation (§2.4) ─────────────────────────────────────────────────────────────────

  # d3-geo's `rotateRadians` (src/rotation.js) at `[-lambda, phi, gamma]` (visualize D-44,
  # D-129): the longitude shift of `rotationLambda`, then, when either is non-zero,
  # `rotationPhiGamma`.
  defp apply_rotation(lon, lat, {lambda, phi, gamma})
       when lambda == 0 and phi == 0 and gamma == 0,
       do: {lon, lat}

  defp apply_rotation(lon, lat, {lambda, phi, gamma}) when phi == 0 and gamma == 0,
    do: {normalize_longitude((lon * @deg_to_rad - lambda * @deg_to_rad) * @rad_to_deg), lat}

  defp apply_rotation(lon, lat, {lambda, phi, gamma}) do
    lon_rad = normalize_radians(lon * @deg_to_rad - lambda * @deg_to_rad)
    {lon_rad, lat_rad} = rotate_phi_gamma(lon_rad, lat * @deg_to_rad, phi, gamma)
    {lon_rad * @rad_to_deg, lat_rad * @rad_to_deg}
  end

  defp apply_inverse_rotation(lon, lat, {lambda, phi, gamma})
       when lambda == 0 and phi == 0 and gamma == 0,
       do: {lon, lat}

  # d3's inverse of a composed rotation undoes it in reverse (src/compose.js):
  # `rotationPhiGamma.invert`, then `lambda` added back and normalized.
  defp apply_inverse_rotation(lon, lat, {lambda, phi, gamma}) do
    {lon_rad, lat_rad} =
      if phi != 0 or gamma != 0,
        do: unrotate_phi_gamma(lon * @deg_to_rad, lat * @deg_to_rad, phi, gamma),
        else: {lon * @deg_to_rad, lat * @deg_to_rad}

    {normalize_longitude((lon_rad + lambda * @deg_to_rad) * @rad_to_deg), lat_rad * @rad_to_deg}
  end

  defp rotate_phi_gamma(lon, lat, phi, gamma) do
    {cos_p, sin_p, cos_g, sin_g} = trig(phi, gamma)
    {x, y, z} = to_cartesian(lon, lat)
    k = z * cos_p + x * sin_p
    {:math.atan2(y * cos_g - k * sin_g, x * cos_p - z * sin_p), asin(k * cos_g + y * sin_g)}
  end

  defp unrotate_phi_gamma(lon, lat, phi, gamma) do
    {cos_p, sin_p, cos_g, sin_g} = trig(phi, gamma)
    {x, y, z} = to_cartesian(lon, lat)
    k = z * cos_g - y * sin_g
    {:math.atan2(y * cos_g + z * sin_g, x * cos_p + k * sin_p), asin(k * cos_p - x * sin_p)}
  end

  defp trig(phi, gamma) do
    {p, g} = {phi * @deg_to_rad, gamma * @deg_to_rad}
    {cos(p), sin(p), cos(g), sin(g)}
  end

  # `rotationLambda`'s normalization (src/rotation.js:21): beyond ±π, less the nearest
  # whole turn, rounded as JavaScript's `Math.round` rounds a half (up).
  defp normalize_radians(lambda) when abs(lambda) > @pi_rad,
    do: lambda - Float.floor(lambda / (2 * @pi_rad) + 0.5) * 2 * @pi_rad

  defp normalize_radians(lambda), do: lambda

  defp to_cartesian(lon, lat) do
    cos_lat = cos(lat)
    {cos_lat * cos(lon), cos_lat * sin(lon), sin(lat)}
  end

  # A longitude into [-180, 180] by whole turns: visualize's one turn at a time near the
  # range (so a recorded result keeps its last bit), many at once far from it.
  defp normalize_longitude(lon) when lon > 900 or lon < -900,
    do: normalize_longitude(lon - 360 * :math.floor(lon / 360))

  defp normalize_longitude(lon) when lon > 180, do: normalize_longitude(lon - 360)
  defp normalize_longitude(lon) when lon < -180, do: normalize_longitude(lon + 360)
  defp normalize_longitude(lon), do: lon

  # A point is clipped when its angular distance from the projection center exceeds the
  # clip angle, with the 1e-9 tolerance (§2.5).
  defp clipped?(%{clip_angle: nil}, _lon, _lat), do: false

  defp clipped?(%{clip_angle: clip_angle}, lon, lat) do
    cos_c = cos(lat * @deg_to_rad) * cos(lon * @deg_to_rad)
    cos_c < cos(clip_angle * @deg_to_rad) - 1.0e-9
  end

  defp sin(x), do: :math.sin(x)
  defp cos(x), do: :math.cos(x)
end
