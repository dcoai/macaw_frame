# 09 — Drawing: geography and geometry {#frame-draw-geo}

`Macaw.Draw.Geo.*` and `Macaw.Draw.Contour.*` are the geographic and computational-geometry half of the drawing library: map projections in five families, clipping on the sphere, GeoJSON paths, circles on the sphere, the graticule, the Web-Mercator tile arithmetic under a basemap, the geographic viewport and the `:point` box window it asks of `macaw_data`, Delaunay triangulation, Voronoi diagrams, contours and density contours. It is visualize's spec/07 (D-43, D-44, D-51, D-72, D-112, D-127, D-129 to D-131, D-149, D-195, D-212, D-291, D-292, D-303) with the geo half of its chart pipeline (`Visualize.Chart.Transform.Geo`, spec/14 §5.4.4), adapted to Macaw:

- **Pure functions, no processes,** depending on `macaw_layers` and `macaw_data` alone, never on `macaw_component` ([00-overview.md](00-overview.md)).
- **Tiles are assets, never data.** `Macaw.Draw.Geo.Tiles` computes which tiles cover a view, where each goes and the values of its address; the image is fetched by the browser from the tile layer kind's **proxy route**, through Macaw's one same-origin asset proxy (macaw spec/10 §1.1, macaw_component 01 §1.8). visualize's `TileProxy` route is not carried over (§7).
- **The view writes a box.** Panning or zooming a geographic frame ends in a `:point` box window, `%{west, south, east, north}`, the window `macaw_data` serves for a `:point` window field (macaw_data spec/01 §2.3); §8 is how a view becomes that box.
- **Errors are values.** Options are checked once by each module's `new`, answering `{:ok, value}` or `{:error, faults}`, every fault a `Macaw.Layers.Fault` `{path, reason}`; data (an unprojectable point, a bad geometry, a degenerate point set) has a defined result, never a raise. Nothing here uses or needs try/catch/rescue.
- **Names in documents are strings.** A projection type, a tiling or an output is the library's atom, and a document names it by spelling against the module's list (`Projection.types/0`, visualize D-195); no atom is made from document text.
- **Columns in, columns out,** as [08-draw-layouts.md](08-draw-layouts.md) §1.3–§1.4: the Frame reads a slot's packed columns and passes lists; the frame-facing functions answer string-named columns with a `"row"` column and shapes as `Macaw.Draw.IR.Path` ([10-rendering.md](10-rendering.md)).

Geographic input is in degrees, `{longitude, latitude}`; projected output is in pixels with y pointing down. Planar geometry uses `{x, y}` tuples. A `:point` column of `macaw_data` holds `{longitude, latitude}` pairs (macaw_data spec/01 §1), which the Frame passes as two lists.

| Module | What it is | From visualize |
|---|---|---|
| `Macaw.Draw.Geo.Projection` | the projection struct, its pipeline, rotation, the clip test, bounds, sphere, fitting (§2) | `Visualize.Geo.Projection` |
| `Macaw.Draw.Geo.Projection.Cylindrical`, `.Azimuthal`, `.Conic`, `.Pseudocylindrical`, `.Compromise` | the raw mathematics of each family, internal (§2.2) | `Visualize.Geo.Projection.Cylindrical`, `.Azimuthal`, `.Conic`, `.Pseudocylindrical`, `.Compromise` |
| `Macaw.Draw.Geo.Clip`, `.Clip.Antimeridian`, `.Clip.Circle`, `.Clip.Rejoin` | clipping lines and polygons on the sphere, internal (§3) | `Visualize.Geo.Clip`, `Visualize.Geo.Clip.Antimeridian`, `Visualize.Geo.Clip.Circle`, `Visualize.Geo.Clip.Rejoin` |
| `Macaw.Draw.Geo.Math`, `.Cartesian`, `.Adder`, `.PolygonContains` | clamped inverse trigonometry, sphere vectors, the exact adder, spherical containment, internal (§2.5, §3) | `Visualize.Geo.Math`, `Visualize.Geo.Cartesian`, `Visualize.Geo.Adder`, `Visualize.Geo.PolygonContains` |
| `Macaw.Draw.Geo.Path` | GeoJSON to IR paths, measures, positions; the projection step's columns (§4) | `Visualize.Geo.Path`, `Visualize.Chart.Transform.Geo` (`projection/3`) |
| `Macaw.Draw.Geo.Circle` | a circle on the sphere as a GeoJSON polygon (§5) | `Visualize.Geo.Circle` |
| `Macaw.Draw.Geo.Graticule` | meridians, parallels and the outline as GeoJSON (§6) | new |
| `Macaw.Draw.Geo.Tiles` | Web-Mercator tile arithmetic: alignment, zoom, cover, address values (§7) | `Visualize.Geo.Tiles` |
| `Macaw.Draw.Geo.Viewport` | a view as a `:point` box window, a box as a view, pan and zoom (§8) | `Visualize.Geo.Projection` (`box/2`, the sampled box, #1098, D-292); the exact tile-aligned box, `fit_box/4`, `pan/2` and `zoom/4` are new |
| `Macaw.Draw.Geo.Delaunay` | planar Delaunay triangulation (§9) | `Visualize.Geo.Delaunay`, `Visualize.Chart.Transform.Geo` (`delaunay/2`) |
| `Macaw.Draw.Geo.Voronoi` | Voronoi cells bounded to a rectangle (§10) | `Visualize.Geo.Voronoi`, `Visualize.Chart.Transform.Geo` (`voronoi/3`) |
| `Macaw.Draw.Contour` | marching-squares contours over a grid (§11) | `Visualize.Contour`, `Visualize.Chart.Transform.Geo` (`contour/3`) |
| `Macaw.Draw.Contour.Density` | two-dimensional kernel density over pixel points, contoured (§12) | `Visualize.Contour.Density`, `Visualize.Chart.Transform.Geo` (`density/3`) |

Polygon measures over planar `{x, y}` lists (`Macaw.Draw.Polygon`: area, centroid, perimeter, containment, hull, bounds) are [07-draw-shapes.md](07-draw-shapes.md)'s.

## 1. Conventions {#geo-conventions}

**Options and faults.** Each configurable module has `new/1` (for projections `new/2`, the type first) checking every option at once, as [08-draw-layouts.md](08-draw-layouts.md) §1.1 states: an option path, `{:type, …}`, `{:unknown, key, string}` or `:unknown_key`, string keys read by spelling. visualize's setters (`Projection.scale/2`, `Contour.thresholds/2`, …) are kept **only for `Projection`**, whose interactive transforms (§8.4) update one field of a checked value at a time; each answers the struct for a value of the field's type and `{:error, faults}` for any other term (06 §1.2), and no document value reaches one unchecked (decision 1).

**Accessors.** Where visualize read points through accessor functions over row maps (`Density.x/2`, a `:projection` step's `Table.get/2`), `Macaw.Draw` takes columns: lists of numbers, or of `{lon, lat}`, of one length. A `nil` reading drops its point; its row is still reported where the function answers rows.

**When the Frame runs these** ([01-components.md](01-components.md), [03-coordinates.md](03-coordinates.md)): the projection is built when the frame document compiles and updated by `size` (its fit), `bound` (a bound center, rotation or scale) and pan or zoom (§8.4), never per tick; projected paths and point positions rerun on a `delivery` of their slot or a change of the projection; the tile cover reruns on any projection change; Delaunay, Voronoi, contours and density rerun on a delivery of their slot or a `size`.

```test:geo-options-faults
every geo module's new answers every option fault at once with its path, reads string keys and enumerated values by spelling, makes no atom, and no data input raises
```

## 2. Projections {#geo-projections}

`Macaw.Draw.Geo.Projection` maps `{longitude, latitude}` degrees to `{x, y}` pixels and back (visualize spec/07 §1). The raw mathematics of each type is in one of five internal family modules, each exposing `project/4` and `invert/4` on unit-scale, radian-based planar coordinates; only `Projection` is public. `family/1` answers `{:ok, module}` for a type, or `:error` (visualize's raised `KeyError`).

### 2.1 Struct and options {#geo-projection-struct}

`Projection.new(type, opts) :: {:ok, t} | {:error, faults}`, `type` an atom of `types/0` or its spelling; an unknown one is `{[:type], {:unknown, :projection, type}}` (visualize accepted any atom and failed at dispatch). `new/0` is `new(:mercator, [])`.

| Field (option) | Type | Default | Meaning |
|---|---|---|---|
| `type` | atom of `types/0` | `:mercator` | the projection (§2.2) |
| `scale` | positive number | `150` | pixels per unit of the raw projection (one radian of longitude on a cylindrical projection) |
| `translate` | `{x, y}` | `{480, 250}`; the Frame passes the plot center | pixel position of the raw origin |
| `center` | `{lon, lat}` | `{0, 0}` | degrees subtracted after rotation and before projecting (§2.4) |
| `rotate` | `{lambda, phi}` or `{lambda, phi, gamma}` | `{0, 0, 0}` | degrees (§2.4) |
| `clip_angle` | number in `(0, 180]` or `nil` | per type (§2.5) | angular radius of the visible disc |
| `precision` | non-negative number | `0.5` | how a path draws an edge it is clipped along (§3): `0` straight between the clip's own points, any other value sampled every degree; `project/3` does not read it |
| `parallels` | `{phi1, phi2}` | `{29.5, 45.5}` | standard parallels for conic types; `phi1` alone for `:bonne` and `:loximuthal` |

Setters (decision 1): `scale/2`, `translate/3`, `center/3`, `rotate/3` (gamma 0), `rotate/4`, `clip_angle/2` (a number or `nil`), `precision/2`, `parallels/3`.

### 2.2 The 38 types in five families {#geo-projection-types}

`Projection.types/0` lists them in this order, the table a document's type is read by:

| Family | Types |
|---|---|
| Cylindrical | `:mercator`, `:equirectangular`, `:transverse_mercator`, `:cylindrical_equal_area`, `:miller`, `:gall_peters` |
| Azimuthal | `:orthographic`, `:stereographic`, `:azimuthal_equal_area`, `:azimuthal_equidistant`, `:gnomonic` |
| Conic | `:albers`, `:conic_conformal`, `:conic_equal_area`, `:conic_equidistant`, `:polyconic`, `:bonne` |
| Pseudocylindrical | `:mollweide`, `:sinusoidal`, `:eckert1`, `:eckert2`, `:eckert3`, `:eckert4`, `:eckert5`, `:eckert6`, `:hammer`, `:kavrayskiy7`, `:wagner4`, `:wagner6`, `:fahey`, `:collignon`, `:loximuthal` |
| Compromise | `:natural_earth`, `:equal_earth`, `:robinson`, `:winkel_tripel`, `:aitoff`, `:van_der_grinten` |

Each type's raw formulas are visualize's, ported from d3-geo and d3-geo-projection. Type-specific behavior:

- `:mercator` clamps latitude to ±1.4844 rad (about ±85.05°); `:miller` to ±1.4 rad; `:transverse_mercator` clamps `cos(lat) · sin(lon)` to ±0.9999. No cylindrical type answers `nil`.
- `:orthographic` places every point, the far hemisphere folded onto the near one, as d3-geo's `orthographicRaw`: its clip angle (§2.5) hides the far side, and the path's clip closes along a horizon a hair past 90°, which the raw projection must place (visualize #510). `:gnomonic` answers `nil` on or beyond the horizon; `:stereographic` within 0.001 of the antipode; `:azimuthal_equal_area` only at the antipode itself, where d3-geo carries NaN. `:orthographic`'s `invert/3` answers `nil` outside the unit disc.
- `:albers` and `:conic_equal_area` are one projection; conic types read both parallels, `:bonne` and `:loximuthal` only `phi1`. `:polyconic`, `:mollweide`, `:fahey`, `:natural_earth`, `:equal_earth`, `:winkel_tripel`, `:aitoff` and `:van_der_grinten` invert iteratively with a bounded number of steps, so their `invert/3` is approximate.
- **Every type places both poles** (visualize #509): `:conic_conformal` holds the latitude 10⁻⁶ radians short of the pole behind its apex, as d3-geo does, so that pole lies far off the map but finite; `:loximuthal` puts a pole at `x = 0`; `:mollweide` takes `θ = ±π/2` at a pole without iterating and stops iterating wherever its Newton step's derivative is zero (#566). `:loximuthal`'s `invert/3` answers `lon = 0` within 10⁻⁶ radians of a pole.
- **No point at the edge of a type's domain raises** (visualize #566, D-149). Rounding carries a quantity exactly ±1 on the sphere a few ulps past it, and one exactly 0 a few ulps below. So every inverse sine and cosine in `Macaw.Draw.Geo` (the families, the rotation, the circle, the clip and the containment test) is d3's clamped one, `Geo.Math.asin/1` and `acos/1` (past 1 is π/2 and 0, past −1 is −π/2 and π), and every square root of a quantity non-negative on the sphere is `Geo.Math.sqrt/1` (0 at or below 0). No family calls `:math.asin`, `:math.acos` or `:math.sqrt` on such a quantity directly. A point a whole step outside the domain is clamped the same way, so `invert/3` of a point past the edge of `:mollweide`'s ellipse answers a point, as d3's does; the explicit `nil`s above are unchanged.
- `:transverse_mercator`'s `invert/3` is Snyder's spherical inverse, `lat = asin(sin y / cosh x)`, `lon = atan2(sinh x, cos y)`, which never leaves its domain, so `invert(project(p)) == p` on the whole sphere except `(0°, ±90°)` where the forward clamp applies (visualize D-51).

```test:geo-projection-edges
every type's project and invert at both poles, the antimeridian, one ulp to either side of each, and each projected point moved one ulp in x and y answer a point or nil and never raise; no family calls math asin, acos or sqrt on a sphere quantity directly
```

```test:geo-projection-types-rule
types/0 lists the 38 types in family order; new reads a type by atom or spelling and refuses an unknown one as a fault; every type matches d3-geo's projected points on visualize's projection golden within 1e-9
```

### 2.3 The pipeline {#geo-projection-pipeline}

`project(proj, lon, lat) :: {x, y} | nil`: rotation (§2.4); subtraction of `center` in degrees; the clip test (§2.5), `nil` when clipped; the raw family projection, which may itself answer `nil`; and `{x · scale + tx, −y · scale + ty}`, `{tx, ty} = translate`, the y axis flipped so north is up. Output is floats or `nil`.

A **path** does not project its vertices one by one: it takes them through the rotation, clips lines and polygons there, on the sphere, and projects what the clip leaves through the remaining stages (§3). Internal stages are exposed for the clip: `rotated/3` (the point in the rotated frame, longitude in `[−180, 180]`), `project_rotated/3` (the rest of `project/3`), `centered/3` (the rotated and centered frame of the clip test) and `project_centered/3` (raw projection, scale and translate, no clip test); they are `@doc false`.

`invert(proj, x, y) :: {lon, lat} | nil`: `{(x − tx) / scale, −(y − ty) / scale}`, the raw inverse (which may answer `nil`), `center` added, the inverse rotation. The clip test is not applied on inversion.

### 2.4 Rotation and center {#geo-projection-rotation}

`rotate` is `{lambda, phi, gamma}` degrees. The rotation is d3-geo's `rotateRadians` (`src/rotation.js`) at `[−lambda, phi, gamma]`: `phi` and `gamma` are d3's own, and only `lambda` keeps the opposite sign (visualize D-44, D-129).

- **lambda.** Longitude becomes `lon − lambda`, normalized into `[−180, 180]` as d3's `rotationLambda` does, so the meridian `lambda` becomes the central meridian.
- **phi and gamma**, when either is non-zero, are d3's `rotationPhiGamma`, ported line for line. With the point at `x = cos λ cos φ`, `y = sin λ cos φ`, `z = sin φ`, and `p = phi`, `g = gamma` in radians, `k = z · cos p + x · sin p` and the rotated point is `{atan2(y · cos g − k · sin g, x · cos p − z · sin p), asin(k · cos g + y · sin g)}`. **`phi` tilts** the globe toward or away from the viewer: `{0, −20, 0}` brings 20° N to the center of an azimuthal view. **`gamma` rolls** it about the viewing axis. The tilt is applied first, then the roll.

`invert/3` is the inverse in reverse order: `rotationPhiGamma`'s inverse (`k = z · cos g − y · sin g`, the point `{atan2(y · cos g + z · sin g, x · cos p + k · sin p), asin(k · cos p − x · sin p)}`), then `lambda` added back and normalized, so `invert(project(p))` recovers `p` for any rotation to the precision of the raw inverse.

`center` is subtracted from the rotated coordinates in degrees before the raw projection. For cylindrical types this shifts the map; for others it re-centers the sphere rather than translating the plane.

```test:geo-projection-rotation-rule
invert(project(p)) recovers p under any lambda, phi and gamma for every type but transverse Mercator; rotated points and their inverses match d3-geo's on the rotation cases of visualize's clip golden within 1e-9 where the inverse is closed-form
```

### 2.5 The clip test {#geo-projection-clip-test}

A point is clipped when its angular distance `c` from the projection center, after rotation and centering, `cos c = cos lat · cos lon`, exceeds `clip_angle`: the test is `cos c < cos(clip_angle) − 1e-9`, and `project/3` answers `nil`. `nil` disables it; 180 clips nothing. `new/2` sets d3-geo's defaults (visualize #510): `:orthographic` `90 + 10⁻⁶`, `:stereographic` 142, `:gnomonic` 60, `:azimuthal_equal_area` and `:azimuthal_equidistant` `180 − 10⁻³`; every other type `nil`. The orthographic's horizon lies a hair past 90° and the whole-sphere azimuthals' a hair short of the antipode, so the circle a path is clipped by (§3) is never degenerate. A point is placed by this test; a line or polygon is clipped by the circle on the sphere (§3).

```test:geo-projection-clip-test-rule
a point beyond clip_angle projects to nil with the 1e-9 tolerance; nil and 180 clip nothing; each azimuthal type starts with d3-geo's default angle
```

### 2.6 Bounds, sphere and fitting {#geo-projection-fit}

- `bounds(proj) :: [x0, y0, x1, y1]` projects the corners `{−180, −85}`, `{180, −85}`, `{180, 85}`, `{−180, 85}`, drops `nil`s, and answers their extent; every corner clipped answers `[tx − scale, ty − scale, tx + scale, ty + scale]`. A corner estimate, not a curved outline.
- `sphere(proj) :: [{x, y}]` is the projection's outline (visualize #349), d3's `{type: "Sphere"}`: with a `clip_angle`, the small circle at that distance from the projection's center, taken in the rotated and centered frame and sampled at 360 bearings, projected without the clip test (the orthographic's visible disc, radius `scale`); without one, the antimeridian on either side and the two poles, sampled every degree, at latitude ±85 for `:mercator` and `:transverse_mercator` and ±90 otherwise. A point the raw projection cannot place is dropped.
- `fit_extent(proj, [[x0, y0], [x1, y1]], [[lon0, lat0], [lon1, lat1]])` sets `scale` to `min(width / Δlon, height / Δlat) · 0.95` (deltas in radians), `center` to the geographic midpoint and `translate` to the extent's midpoint; `rotate` untouched. Projection-independent and approximate.
- `fit(proj, [[x0, y0], [x1, y1]], points, opts) :: t` is the projection-aware fit (visualize #475), d3-geo's `fitExtent` over `{lon, lat}` points: the projection is taken at `scale` 150 and `translate` `{0, 0}`, every point projected (a clipped one skipped), and with `[bx0, by0, bx1, by1]` their bounds, `k = min((x1 − x0) / (bx1 − bx0), (y1 − y0) / (by1 − by0))` gives `scale` `150 · k` and `translate` `{x0 + ((x1 − x0) − k · (bx1 + bx0)) / 2, y0 + ((y1 − y0) − k · (by1 + by0)) / 2}`. `center`, `rotate`, `clip_angle` and `parallels` are untouched, so a Mercator projection fitted stays tile-aligned (§7.1). An axis along which the points have no extent does not bound `k`; when neither does, `scale` is unchanged and `translate` puts the point at the box's center; with no projectable point, the projection is answered unchanged. Options:
  - `padding` (`0`, pixels): the box inset on every side first.
  - `min_span` (`0`, meters, visualize #828, D-212): points that all coincide have no extent to fit, and a fit to them would zoom without bound. With `min_span` above 0 the points gain four more about the center of their bounds `(lon_c, lat_c)`: `lat_c ± d` and `lon_c ± d / cos(lat_c)` (the latter only where `cos(lat_c)` exceeds 10⁻⁹), `d` being `min_span / 2` meters on a sphere of radius 6,371,008.8 m in degrees, so the view shows at least `min_span` across both axes; points already reaching farther are fitted as before.

`Geo.Path.positions(geojson) :: [{lon, lat}]` answers every position of a geometry at any depth of its `coordinates`, `geometries` or `features`, a `nil` or non-numeric coordinate skipped, so a frame fits a slot of geometries as it fits one of points ([03-coordinates.md](03-coordinates.md)).

```test:geo-projection-fit-rule
bounds and sphere match visualize's for every type; fit centers the points' projected bounds in the padded box filling the tighter axis, keeps center and rotate, handles one point and none; min_span adds the four points so the view spans at least the span in meters; fit_extent is the approximate fit
```

## 3. Clipping on the sphere {#geo-clip}

With a projection, lines and polygons are clipped **on the sphere, before they are projected**, as d3-geo's projection stream clips them (visualize #504, D-127). The internal `Geo.Clip` is a port of d3-geo's `src/clip/` (`index.js`, `antimeridian.js`, `circle.js`, `rejoin.js`, `buffer.js`), with `src/circle.js`'s `circleStream`, `src/polygonContains.js`, its `src/cartesian.js` helpers and d3-array's exact `Adder`. The clip is the projection's **preclip**, as d3 chooses it: the small circle of its `clip_angle`, or the antimeridian without one.

- **Without `clip_angle`,** every vertex is taken into the **rotated frame** (`rotated/3`) and clipped there; the output goes through the rest of §2.3 (center, clip test, raw projection, scale, translate), and an output point the raw projection cannot place is dropped. `center` is applied after the antimeridian clip, so it does not move the seam.
- **With `clip_angle`,** every vertex is taken into the **rotated and centered frame** (`centered/3`), so the circle a path is clipped by is the one the clip test and `sphere/1` use. Its output goes through the raw projection, scale and translate (`project_centered/3`), not tested again.
- The clip works in degrees where d3 works in radians; every tolerance d3 states in radians is restated in degrees, `ε` being d3's 10⁻⁶ radians.

### 3.1 The antimeridian {#geo-clip-antimeridian}

d3's `clipAntimeridian`, the default preclip of every d3 projection:

- **Lines.** An edge whose ends lie on opposite sides of the seam (a longitude above 0 is the eastern side, any other the western) with longitudes at least 180° apart crosses ±180°: it is cut at the latitude where the great circle through its ends meets the antimeridian, `atan((sin φ0 cos φ1 sin λ1 − sin φ1 cos φ0 sin λ0) / (cos φ0 cos φ1 sin(λ0 − λ1)))`, or the mean latitude when `|sin(λ0 − λ1)| ≤ 10⁻⁶`, after an end within `ε` of the seam is moved `180 · 10⁻⁶` degrees off it. An edge whose ends are 180° apart (within `ε`) passes over a pole (north when the mean latitude is positive, south otherwise) and is cut there, each piece running along the pole to the seam. **Each piece is its own subpath**, so a line is never joined across the map.
- **Polygons.** Every ring is cut the same way, closed by its first vertex (GeoJSON's closing vertex dropped and the first appended, as d3's stream does). A ring cut nowhere is drawn as given, its closing vertex kept. Cut rings' pieces are **rejoined along the clip edge** (`rejoin.js`): when a ring is cut, its last piece runs on into its first; the pieces' ends are intersections ordered along the edge (up the western side from the south pole, then down the eastern side from the north), and the rejoin walks pieces and edge alternately until it is back where it began, each walk one ring. The edge between two intersections on one side is the seam between them; between the two sides it runs along a pole. Whether the first stretch of edge is inside is whether the polygon contains the south pole on the antimeridian (`polygonContains`, spherical winding); a polygon cut nowhere that contains it (a ring around a pole, such as Antarctica) is **closed by the whole edge**.
- **Winding is spherical, as d3's.** A ring bounds the region on its right as it is walked: on a north-up map an exterior ring runs clockwise and its holes anticlockwise, and a ring wound the other way is **the rest of the sphere**. RFC 7946's anticlockwise exterior rings are not this convention; data drawn here is wound for d3, and a geometry slot whose source is RFC 7946 data is rewound by the source or a derived source, never silently by the frame.
- **The edge as drawn.** Nothing is resampled adaptively. At `precision` 0 the edge is straight between the clip's own points; at any other `precision` every stretch of edge the clip walks is sampled at equal steps of no more than 1°, so a clipped polygon meets `sphere/1`'s outline.

### 3.2 The small circle {#geo-clip-circle}

d3's `clipCircle` (visualize #510), the orthographic's horizon. A vertex is visible when `cos λ · cos φ > cos r`, `r` the clip angle; clipped vertices are never dropped one by one and joined by a chord:

- **Lines.** Where an edge's ends are on either side of the circle it is cut where its great circle meets the circle (`circle.js`: the plane `x = cos r` intersected with the edge's great-circle plane on the unit sphere). Where both ends are on the far side of a circle smaller than a hemisphere (or both inside one larger), the edge can still pass through it, unless the circle is within `ε` of a hemisphere, as the orthographic's is (d3's `notHemisphere`); when the codes of its ends against the circle's bounding box share no side, its two meetings with the circle are found and the piece between them is drawn when the first lies on the edge. A visible vertex repeating the one before it within `ε` is drawn once. **Each piece is its own subpath.**
- **Polygons.** Each ring is cut the same way and rejoined along the circle by the same rejoin. The circle between two intersections is walked as `circleStream` walks it, **every 2°**, in the rejoin's direction, at every `precision` (2° of a horizon is under a tenth of a pixel from its chord at ordinary sizes). Whether the first stretch is inside is whether the polygon contains the clip's start: the circle's southernmost point `(0, −r)` for a circle smaller than a hemisphere, else `(−180°, r − 180°)`. A polygon that crosses nothing but contains that point is **closed by the whole circle**.
- **Winding** is spherical, as at the seam.

```test:geo-clip-golden
lines and polygons across the seam, over and around a pole, with a hole, and Natural Earth land under rotated equirectangular and Natural Earth projections, and across circles of 60, 120 and 90 + 1e-6 degrees, through one, around the center and the antipode, wound the other way, with a hole, and land under rotated, tilted and rolled orthographic, stereographic and azimuthal-equidistant projections match d3-geo's output in visualize's clip golden
```

```test:geo-clip-pieces
a clipped line's pieces are separate subpaths never joined across the map; a ring cut nowhere is drawn as given; a polygon containing the clip start and crossing nothing is closed by the whole edge or circle; precision 0 draws the edge straight and any other samples it at most every degree
```

## 4. GeoJSON paths {#geo-path}

`Macaw.Draw.Geo.Path` draws GeoJSON as IR paths and measures geometries in projected space (visualize spec/07 §2).

### 4.1 Struct and input {#geo-path-input}

`Path.new(opts) :: {:ok, t} | {:error, faults}`: `projection` (a `Projection`, or `nil` to read positions as planar `x, y`) and `point_radius` (non-negative, `4.5`). visualize's unused `context` field is not carried.

Input is a GeoJSON map with string keys (`"type"`, `"coordinates"`, `"geometry"`, `"features"`, `"geometries"`). `Feature` and `FeatureCollection` are unwrapped; a feature whose geometry is `nil` contributes nothing. Geometry types: `Point`, `MultiPoint`, `LineString`, `MultiLineString`, `Polygon`, `MultiPolygon`, `GeometryCollection`, and `Sphere` (visualize #349), `%{"type" => "Sphere"}`, whose outline is `Projection.sphere/1` and which is empty without a projection. A position is a list `[lon, lat | _]`, extra elements ignored. Any other `"type"`, and any malformed part (a position that is not two numbers, coordinates of the wrong nesting), draws nothing, measures 0.0 and contributes no positions: bad data is skipped, never raised on, and `Path.check(geojson)` answers `:ok` or the faults at their paths for a caller that wants to report it (the Frame's summary does, [11-accessibility.md](11-accessibility.md)).

### 4.2 Drawing {#geo-path-draw}

`Path.path(geo_path, geojson) :: IR.Path.t()`:

- `Point`: a circle of radius `point_radius` at the projected position, `M` and two `A`s closed with `Z`; a point whose projection is `nil` draws nothing. A point is not clipped on the sphere: it is placed by `project/3`.
- `LineString`: each piece the clip leaves (§3) as `M` and `L`s.
- `Polygon`: each ring of the clipped polygon, `M`, `L`s and `Z`.
- `Sphere`: the outline of §2.6 as one ring.
- The parts of multi-geometries, collections and feature collections concatenated into one path; an empty path for a geometry with nothing to draw.

Its numbers are the projected coordinates unrounded; `Macaw.Draw.IR.Path.to_string/1` formats them ([10-rendering.md](10-rendering.md)). visualize's `render/2`, which answered path text rounded to three decimals, is that function composed with this one, and is not a separate function here (decision 2).

`Path.path_and_centroid(geo_path, geojson) :: {IR.Path.t(), {x, y} | nil}` is `path/2` and `centroid/2` from one walk, so the clip runs once per row.

### 4.3 Measures {#geo-path-measures}

- `area(geo_path, geojson) :: float()`: for `Polygon`, `|shoelace(exterior)| − Σ |shoelace(hole)|`; `MultiPolygon` and `GeometryCollection` sum their members; 0.0 for points and lines. Projected pixels squared (input units squared without a projection). The rings are the geometry's own, each vertex projected by `project/3`, clipped ones dropped: not the clipped rings of §3.
- `bounds(geo_path, geojson) :: [x0, y0, x1, y1] | nil` over every vertex of the drawn path, the clipped lines and rings and the edge samples included.
- `centroid(geo_path, geojson) :: {x, y} | nil`: the arithmetic mean of the drawn path's vertices, not area-weighted.

```test:geo-path-draw-rule
points, lines, polygons, multi-geometries, collections, features and the sphere draw as stated; a nil-projected point and a nil geometry draw nothing; malformed parts are skipped and reported by check/1; area, bounds and centroid match visualize's; path_and_centroid equals path and centroid
```

### 4.4 The projection columns {#geo-path-columns}

The geographic coordinate model's projection step ([03-coordinates.md](03-coordinates.md)) is two functions:

- `Path.project_points(projection, lons, lats) :: %{"row", "x", "y"}`: one row per input row; a point the projection clips keeps its row with `"x"` and `"y"` `nil`; a row whose longitude or latitude is missing or not a number is bad data and left out.
- `Path.project_geometries(projection, geometries) :: %{"row", "path", "x", "y"}`: one row per input row whose value is a GeoJSON map, with its projected path and its centroid; a geometry the projection clips whole keeps its row with `"path"`, `"x"` and `"y"` `nil`. **A `:point` value, `{lon, lat}` of two numbers, is a point** (visualize #984, D-291): its row is placed as `project_points/3` places one, `"x"` and `"y"` its projected position (`nil` when clipped) and `"path"` `nil`, so one `field` of a source whose window field is a `:point` draws on a map without splitting it into two columns. A row whose value is neither a map nor such a pair is left out.

**A clip hides a row; it never drops it** (visualize #522, D-130). Clipping is the view's, not the data's, so every row reaches domain inference whatever the viewpoint: a turning globe colored through an inferred domain keeps each land mass's color. The layer kinds draw nothing for a `nil` position ([04-layer-kinds.md](04-layer-kinds.md)); Delaunay, Voronoi, density and hexbin drop the point.

```test:geo-path-project-columns
point and geometry projection keep every row, clipped ones with nil positions, leave out only bad data, and answer the centroid beside the path; a {lon, lat} :point value in the geometry column is placed as a point with a nil path
```

## 5. Circles on the sphere {#geo-circle}

`Macaw.Draw.Geo.Circle` is d3-geo's `geoCircle` (visualize #525, D-131): the circle of angular radius `radius` degrees about a `center`, as a GeoJSON `Polygon`, `%{"type" => "Polygon", "coordinates" => [ring]}`, one ring of `[lon, lat]` float positions, which `Geo.Path` takes as it is. It draws a cap of the sphere (a night side, a footprint, a range ring) under any projection, cut and closed by §3's clip.

`Circle.polygon(opts) :: {:ok, map} | {:error, faults}` takes `center` (`[lon, lat]`, `[0, 0]`), `radius` (degrees, `90`) and `precision` (degrees, `6`, not negative: d3's loop never ends on a negative one, so it is `{[:precision], {:type, :non_negative_number}}`). It is a port of d3-geo's `src/circle.js` (its default export and `circleStream`), with the `rotateRadians` of `src/rotation.js` and `src/compose.js` it rotates by, its arithmetic d3's in radians:

- **The ring about the origin.** The circle is walked about `(0°, 0°)` as `circleStream(stream, r, p, 1)` walks a whole circle, `r` and `p` the radius and precision in radians: `t` runs from `r + 2π` down by `p` while `t > r − p / 2`, each point `spherical(cos r, −sin r · cos t, −sin r · sin t)` (`atan2(y, x)` and the clamped `asin(z)`). The ring starts at the angle `r` about the axis. When `p` divides 2π the last point is the first again, to rounding; otherwise it ends short of the first, as d3's does. A `precision` of 0 is an empty ring.
- **Taken to the center.** Each point is rotated by the **inverse** of `rotateRadians(−λc, −φc, 0)`, `(λc, φc)` the center in radians, `−λc` reduced by JavaScript's `%` (the sign of the dividend), the rotation the one d3 picks: `rotationLambda` alone when only it is non-zero, `rotationPhiGamma(−φc, 0)` alone when only it is, both composed (its inverse undoing the tilt first), or the identity, which only normalizes. Longitudes come out in `[−180, 180]` (a half turn rounded up as `Math.round` rounds), in degrees.
- **Winding.** Clockwise about the center on a north-up map, as d3 winds it, so under §3's spherical winding the polygon is the cap of `radius` about `center`: the small cap below 90°, a hemisphere at 90°, the larger cap above. The radius is taken as given, as d3 takes it.
- **The default precision is 6°**, which d3-geo's documentation long gave and visualize #524 chose: 61 positions for a whole circle.

```test:geo-circle-golden
for ten centers, eight radii including 0, 90, 179, 200 and -30, and precisions 6, 7, 45, 0, 2 and 0.5, every position equals d3-geo's geoCircle in visualize's circle golden within 1e-9 degrees; a negative precision is a fault
```

## 6. The graticule {#geo-graticule}

`Macaw.Draw.Geo.Graticule` is d3-geo's `geoGraticule`: a grid of meridians and parallels, and its outline, as GeoJSON that `Geo.Path` clips and projects like any geometry. It is new: visualize had none.

### 6.1 Options {#geo-graticule-options}

`Graticule.new(opts) :: {:ok, t} | {:error, faults}`; `ε = 10⁻⁶` degrees.

| Option | Type | Default | Meaning |
|---|---|---|---|
| `extent_major` | `[[lon0, lat0], [lon1, lat1]]` | `[[−180, −90 + ε], [180, 90 − ε]]` | where major lines run |
| `extent_minor` | same | `[[−180, −80 − ε], [180, 80 + ε]]` | where minor lines run |
| `step_major` | `[dlon, dlat]` of positive numbers | `[90, 360]` | major meridian and parallel spacing |
| `step_minor` | same | `[10, 10]` | minor spacing |
| `precision` | positive number | `2.5` | the sampling step along every line, degrees |

`extent: e` sets both extents, and `step: s` the minor step, as d3's `extent` and `step` do. An extent with its first corner not below and west of its second is `{[key], :inverted}`.

### 6.2 Lines {#geo-graticule-lines}

With `range(a, b, s)` the numbers `a, a + s, …` strictly below `b`, `[X0, Y0], [X1, Y1]` the major extent, `[x0, y0], [x1, y1]` the minor, `[DX, DY]` and `[dx, dy]` the steps:

- **major meridians** at each `lon` of `range(ceil(X0 / DX) · DX, X1, DX)`, running from `Y0` to `Y1`;
- **major parallels** at each `lat` of `range(ceil(Y0 / DY) · DY, Y1, DY)`, running from `X0` to `X1`;
- **minor meridians** at each `lon` of `range(ceil(x0 / dx) · dx, x1, dx)` with `|lon rem DX| > ε`, from `y0` to `y1`;
- **minor parallels** at each `lat` of `range(ceil(y0 / dy) · dy, y1, dy)` with `|lat rem DY| > ε`, from `x0` to `x1`;

in that order. Every line is sampled at `range(start, end − ε, precision)` followed by `end`. d3 samples meridians every 90° because its stream resamples great circles adaptively; `Geo.Path` resamples nothing (§3.1), so here meridians are sampled at `precision` too, and a meridian under a conic or an azimuthal projection curves as it should (decision 3). With the defaults: major meridians at −180, −90, 0 and 90; the equator as the one major parallel; minor meridians every 10° between ±80°, the major ones excluded; minor parallels every 10° from −80 to 80, the equator excluded.

| Function | Contract |
|---|---|
| `Graticule.lines(g) :: [map]` | one `LineString` per line, in the order above |
| `Graticule.multi_line(g) :: map` | one `MultiLineString` of every line: d3's `graticule()` |
| `Graticule.outline(g) :: map` | the `Polygon` bounding the major extent: the meridian at `X0` up, the parallel at `Y1` east, the meridian at `X1` down and the parallel at `Y0` west, each sampled at `precision`, shared corners once |
| `Graticule.ten() :: map` | the defaults' `multi_line`: d3's `geoGraticule10` |

```test:geo-graticule-rule
the default lines are d3-geo's meridians and parallels in order with meridians sampled at precision; minor lines skip major positions; the outline is the closed major extent; extent and step set both and the minor; an inverted extent is a fault
```

## 7. Tiles {#geo-tiles}

`Macaw.Draw.Geo.Tiles` is the arithmetic of a slippy-map basemap (visualize spec/07 §8, #475): which zoom level's tiles match a Mercator projection, which tiles cover a plot, where each goes in plot pixels, and the values of its address. **It never fetches anything,** and **a tile is an asset, never data**: it is not a source, a slot or a delivery, and nothing about it reaches the page DAG.

**How a tile reaches the page.** The tile layer kind ([04-layer-kinds.md](04-layer-kinds.md)) declares a proxy route through the component contract's `proxy_routes` (macaw_component 01 §1.8), `%{name: "tiles", url: "https://…/{z}/{x}/{y}.png", types: ["image/png"]}`, its template the design's. The host mounts Macaw's one asset proxy and enables the provider's origins (macaw spec/10 §1.1): closed by default, never forwarding the viewer, each response type-checked, size-capped and cached. For each tile this module covers, the Frame asks `Macaw.Component.Proxy.path(component, "tiles", Tiles.values(tile, subdomains))` for the same-origin path an `<image href>` uses ([10-rendering.md](10-rendering.md)), so `img-src 'self'` holds. visualize's `TileProxy` route, and its `url/3` that put a provider's URL in the page, are not carried over. Choosing a provider, keeping its usage policy and showing its attribution are the host's and the design's; a public server such as OpenStreetMap's has a policy a polling dashboard must respect.

A tile is a square of 256 pixels at its own zoom: at zoom `z` the world is `2^z` tiles wide and high, column `x` counted east from the antimeridian and row `y` south from latitude 85.0511° (whose Mercator ordinate is π), the slippy-map convention.

### 7.1 The aligned projection {#geo-tiles-aligned}

Tiles exist in one plane only, Web-Mercator's. A projection is **tile-aligned** when its `type` is `:mercator`, its `center` latitude is 0, and its `rotate` tilt `phi` and roll `gamma` are both 0. Such a projection with scale `k` and translate `{tx, ty}` places a point at `x = tx + k · rad(lon − m)`, `m = lambda + center_lon` the central meridian, and `y = ty − k · ln(tan(π/4 + rad(lat) / 2))`: the Web-Mercator plane scaled and shifted. A non-zero center latitude is subtracted before projecting, a different map, and a tilt or roll turns the sphere; neither has tiles. `Tiles.aligned(proj) :: :ok | {:error, {:type, type} | :center | :rotate}`, checked in that order.

```test:geo-tiles-aligned-rule
aligned is ok for a mercator with zero center latitude, tilt and roll, and names the type, the center or the rotation otherwise, in that order
```

### 7.2 The zoom {#geo-tiles-zoom}

One radian of longitude is `k` pixels, so the world is `W = 2πk` pixels wide. The zoom is the level whose 256-pixel tiles are nearest that size: `z = round(log2(W / 256))`, half away from zero, clamped to `[0, max_zoom]` (`max_zoom` `19` unless given, the deepest level OpenStreetMap serves). Each tile is drawn `t = W / 2^z` pixels square: exactly 256 when `W` is 256 times a power of two, otherwise between `256 / √2` and `256 · √2`, the nearest level keeping the scaling nearest 1. A projection smaller than one tile, or deeper than `max_zoom`, scales the clamped level's tiles further: the basemap stays under the data, blurred or reduced, rather than leaving it. `Tiles.zoom(proj, opts) :: non_neg_integer()`.

### 7.3 The covering set {#geo-tiles-cover}

The world's top-left corner (longitude −180°, latitude 85.0511°) lies at `x0 = tx − W · (m + 180) / 360`, `y0 = ty − W / 2`, and tile `(i, j)` at `(x0 + i · t, y0 + j · t)`. The tiles covering a plot `width × height` are the columns `i` from `floor(−x0 / t)` to `ceil((width − x0) / t) − 1` and the rows `j` from `max(0, floor(−y0 / t))` to `min(2^z − 1, ceil((height − y0) / t) − 1)`: a tile only touching the plot's edge is not in the set, and rows stop at the poles of the Mercator square. A column is **wrapped** for its address, `x = i mod 2^z` (floored, never negative), so a plot across the antimeridian, or wide enough to show the world more than once, draws the world's copies side by side.

`Tiles.cover(proj, {width, height}, opts) :: {:ok, [tile]} | {:error, reason}`, each tile `%{z, x, y, left, top, size}` (`x` wrapped, `left`, `top` the plot pixel, `size` `t`), ordered by row then column. A projection not tile-aligned is `{:error, reason}` of `aligned/1` (visualize raised `ArgumentError`). Option `max_tiles` (`1024`): a cover larger than it is `{:error, {:too_many_tiles, n}}`, so no plot size makes the frame ask the proxy for an unbounded set.

**A point lands where its tile says.** For `(lon, lat)` the slippy-map formulas give its tile `X = floor((lon + 180) / 360 · 2^z)`, `Y = floor((1 − ln(tan φ + sec φ) / π) / 2 · 2^z)` and its fractions `fx`, `fy` within it; the tile's `left + fx · t`, `top + fy · t` is the point's `Projection.project/3`, to floating point, because the aligned plane and the tile grid are one plane at two scales. That is what puts data drawn through the projection on the roads of the basemap.

```test:geo-tiles-cover-rule
zoom rounds to the nearest level clamped to max_zoom; cover answers the tiles of the stated column and row ranges in row-then-column order with wrapped columns, refuses an unaligned projection and a cover over max_tiles as values, and a point's slippy-map tile and fraction land on its projected pixel
```

### 7.4 Address values {#geo-tiles-values}

`Tiles.values(tile, subdomains) :: %{String.t() => String.t()}` answers the values the proxy route's placeholders take: `"z"`, `"x"` (wrapped) and `"y"` as decimal integers, and, when `subdomains` is non-empty, `"s"`, `subdomains[rem(x + y, n)]` for the `n` given (Leaflet's rule, so neighboring tiles go to different upstream hosts). `Tiles.check_template(template, subdomains) :: :ok | {:error, faults}` is what the tile layer kind runs when its document compiles: a template holding `{s}` with no subdomains is `{[:subdomains], :required}`, and a placeholder other than `{z}`, `{x}`, `{y}` and `{s}` is `{[:url], {:placeholder, name}}`. Every other character of the template is the provider's own and is the proxy's to fetch, never escaped or rewritten here.

```test:geo-tiles-values-rule
values answers z, wrapped x and y as decimal strings and s by the rem(x + y, n) rule when subdomains are given; check_template refuses {s} without subdomains and an unknown placeholder
```

### 7.5 Tiles in a standalone SVG {#geo-tiles-standalone}

**Every output keeps the proxy path.** A tile's `<image href>` is the same-origin path `Macaw.Component.Proxy.path/3` answers in every output the Frame writes: the page, a standalone SVG ([10-rendering.md](10-rendering.md)) and a printout's SVG. visualize's strict pages already fetched tiles through its same-origin tile proxy (visualize spec/07 §8, spec/09 §10.5, #1105); here a standalone SVG is opened where that proxy route is served, and a viewer elsewhere sees no basemap rather than a provider's URL. **Inlining tiles as `data:` URIs is not specified**: no output fetches a tile on the server to embed it. The raster target's handling of a tile is [10-rendering.md](10-rendering.md)'s.

```test:geo-tiles-standalone-rule
a standalone SVG of a tiled map writes each tile's image href as the proxy route's same-origin path, never a provider URL and never a data: URI
```

## 8. The viewport and the box window {#geo-viewport}

`Macaw.Draw.Geo.Viewport` relates a geographic view (a projection and a plot size) to the `:point` **box window** of `macaw_data`: `%{west, south, east, north}` in degrees, latitudes in `[−90, 90]` with `south ≤ north`, longitudes in `[−180, 180]`, `west` east of `east` when the box crosses the antimeridian (macaw_data spec/01 §2.3, `box?/1`). A source whose window field is `:point` serves the rows in that box, or `macaw_data` finishes the request to it. The geographic coordinate model writes the box as the Frame's `window` state when a pan or zoom ends and asks its point slots with it ([03-coordinates.md](03-coordinates.md), [05-data-and-state.md](05-data-and-state.md)); this section is the geometry.

### 8.1 The view as a box {#geo-viewport-box}

`Viewport.box(projection, {width, height}, opts) :: {:ok, box} | {:error, :empty}`:

1. **A tile-aligned projection** (§7.1) is answered exactly: `west` and `east` are the longitudes of `invert/3` at `x = 0` and `x = width`; when `east − west ≥ 360` the box is every longitude, `−180` to `180`; otherwise both are normalized into `[−180, 180]`, and `west > east` means the box crosses the antimeridian. `north` and `south` are the latitudes at `y = 0` and `y = height`, clamped to ±85.0511, beyond which the plane holds nothing.
2. **Any other projection is sampled** as visualize's `Projection.box/2` samples it (visualize spec/07 §1.6, #1098, D-292): a **33 × 33 grid** of pixels over the plot, edges included, pixel `(i, j)` at `{width · i / 32, height · j / 32}` for `i`, `j` in `0..32`. Each is inverted (§2.3) and **kept only when it round-trips**: `project/3` of its inverse is non-`nil` and within half a pixel of it on both axes. This discards the pixels off a globe's disc or past an ellipse's edge that `invert/3` clamps (§2.2). A kept longitude is wrapped into `[−180, 180)` (`lon − 360 · floor((lon + 180) / 360)`). The grid is fixed, not a pixel step, so the box costs the same at any plot size (§13); visualize rejected projecting the plot's corners alone, since a globe's corners are off the disc and a rotated map's edge bends (D-292).
3. **The poles.** A pole is in view when `project(proj, 0, ±90)` is non-`nil` and inside the plot, edges included: the box reaches its latitude (`90` or `−90`) and spans every longitude, `−180` to `180`.
4. **Latitude** is the least and greatest kept latitude, replaced by `−90` or `90` for a pole in view.
5. **Longitude** is the shortest arc round the circle holding every kept longitude: sorted and deduplicated, with the first plus 360 appended, the widest gap between neighbors is the part not in view, and the box runs from the longitude after the gap (`west`, wrapped) to the one before it (`east`). So `west` is east of `east` when the arc crosses the antimeridian, as a box spells it. When that widest gap is no wider than **two grid steps in longitude** (`2 · 360 / 32`, 22.5°), every longitude is in view, `−180` to `180`.
6. **Padding** (decision 7). visualize's box is the sampled view's, so a bound may fall short of the true edge by up to one grid step (D-292). Here the box is widened outward by one grid step's span in latitude and in longitude (the largest difference between the kept values of grid neighbors on that axis), then clamped to `[−90, 90]` and, unless it already spans every longitude, kept short of 360° of longitude, so a row just past a sample is never missed: a box asks a little more than is seen, never less.
7. No pixel kept and no pole in view is `{:error, :empty}` (visualize answered `nil`): a globe scaled or scrolled entirely out of the plot asks for nothing.

Option `margin` (degrees, `0`) widens the box further on every side, for a frame that prefetches around its view.

```test:geo-viewport-box-rule
a tile-aligned view answers its exact box, every longitude past 360 degrees and a crossing box when west exceeds east; a sampled view inverts the 33 by 33 grid, keeps only round-tripping pixels, includes a pole in view with every longitude, covers its longitudes by the shortest arc (an equirectangular map at scale 800 rotated -170 on a 600 by 300 plot crosses the antimeridian, west about 169 and east about -149 before padding, visualize's doctest), answers every longitude when no gap exceeds 22.5 degrees, pads outward by one grid step, and is empty when nothing is in view; every answer satisfies macaw_data's box?/1
```

The box is what the geographic model asks a `:point`-windowed slot (macaw_data spec/01 §2.3): `macaw_data` checks it against the source's schema, so a box over a slot whose window field is not a `:point` is that slot's window fault (`{:invalid_for, type}`), never a silent empty map, and a source that does not honor `:box` is finished to it, both bounds inclusive and `west > east` read as crossing (visualize D-292). visualize asked the box per feed through `Feed.Monitor.box/3`; here the slot's request carries it ([05-data-and-state.md](05-data-and-state.md)).

```test:geo-viewport-box-request
a geographic frame's point slot is asked the viewport box; a slot whose window field is not a :point answers the window fault rather than an empty delivery; a box crossing the antimeridian serves rows on both sides
```

### 8.2 A box as a view {#geo-viewport-fit}

`Viewport.fit_box(projection, {width, height}, box, opts) :: t` sets the view to show a box: `Projection.fit/4` over the box's four corners and the midpoints of its four edges, with `east + 360` when the box crosses the antimeridian, and `padding` as `fit/4` takes it. For a tile-aligned projection the central meridian is first moved to the box's middle longitude by `rotate`'s `lambda`, so a crossing box is shown whole. This is what a selection written elsewhere on the page (a linked map's box, a table's bound) uses to bring this frame's view to it.

```test:geo-viewport-fit-rule
fit_box shows the box's corners and edge midpoints inside the padded plot, a crossing box whole, and box of the fitted view contains the given box
```

### 8.3 Pan and zoom {#geo-viewport-interact}

The interactive transforms a pan or zoom gesture applies, each a pure function of the projection ([03-coordinates.md](03-coordinates.md) decides which and when):

| Function | Cylindrical, conic, pseudocylindrical and compromise types | Types with a `clip_angle` (a globe) |
|---|---|---|
| `Viewport.pan(proj, {dx, dy})` | `translate` moved by `{dx, dy}` | `rotate`'s `lambda` decreased by `dx · 180 / (π · scale)` and `phi` increased by `dy · 180 / (π · scale)`, `phi` clamped to `[−90, 90]`: the globe turns under the pointer |
| `Viewport.zoom(proj, k, {px, py}, opts)` | `scale` multiplied by `k`, and `translate` moved to `p − k · (p − t)` so the point under `{px, py}` stays fixed | `scale` multiplied by `k`, the center fixed |

`zoom/4` clamps the resulting scale to `opts[:scale_range]` (`{1, 1.0e9}` by default) and, with `snap: true` on a tile-aligned projection, to the nearest scale whose world width `2π · scale` is `256 · 2^z`, so tiles draw at their native size.

A pan or zoom changes only the projection, so its frame rerenders through the transitions of §1 with no delivery; the window is written when the gesture ends (§8, [01-components.md](01-components.md)), and the new box asks for more data only when it is not inside the box last served.

```test:geo-viewport-pan-zoom
pan translates a flat map and turns a globe with phi clamped; zoom keeps the point under the pointer fixed, clamps to the scale range and snaps to native tile scales when asked
```

## 9. Delaunay triangulation {#geo-delaunay}

`Macaw.Draw.Geo.Delaunay.new(points) :: t` triangulates a list of `{x, y}` points (visualize spec/07 §3, D-43) and answers a struct with `points` (the input), `triangles` (a flat list of point indexes, three per triangle, each counter-clockwise), `halfedges` (one per triangle vertex, d3-delaunay's form: half-edge `e = 3t + k` runs from `triangles[e]` to `triangles[3t + (k + 1) rem 3]`, and `halfedges[e]` is the opposite half-edge or −1 on the hull) and `hull` (point indexes of the convex hull, counter-clockwise from the leftmost point, lowest `x` then lowest `y`).

### 9.1 Guarantees {#geo-delaunay-guarantees}

No input point lies strictly inside any triangle's circumcircle; the triangles cover the convex hull without overlap; there are exactly `2n − 2 − h` triangles, `h` the points on the hull boundary (collinear boundary points included), whenever the points are not all collinear. Every triangle is counter-clockwise, so `halfedges[halfedges[e]] == e` and the unpaired half-edges are exactly the hull edges. Fewer than three points give no triangles and a hull of every index; the empty input an empty hull; points all on one line no triangles and a hull of the two extreme distinct points. A point coincident with an earlier one is left out of the triangulation, the hull and the half-edges. Four or more cocircular points admit several triangulations; which one results depends on input order. A point with a `nil` or non-numeric coordinate is not passed by the Frame (§1).

**Algorithm.** A sweep-hull (Delaunator's, the construction under d3-delaunay; §9.2), which replaced the first cut's incremental insertion. Coordinates are taken as floats, and a point numerically coincident with an earlier one (`1` and `1.0`, `-0.0` and `0.0`) is left out. **The seed** is the point nearest the center of the points' bounding box, the point nearest it, and the third that makes the smallest circumcircle with them, ordered counter-clockwise; when every other point is on the first two's line, the points are collinear. The two nearest points leave no point strictly inside the seed's circumcircle, so taking the other points **in order of squared distance from its circumcenter** (ties by index) puts each outside the hull built so far. **The hull** is a doubly linked cycle of points, counter-clockwise, with each hull point's outgoing hull half-edge and a hash of hull points by the pseudo-angle of their direction from the circumcenter, `⌈√n⌉` buckets: a new point's bucket, or the next with a point still on the hull, gives a hull point near it, and the walk forward from that point's predecessor finds the first hull edge the point sees (has strictly on its right). The point joins that edge and every consecutive edge it sees, forward and then backward, in a triangle each, and the visible chain of the hull is replaced by the point. **Each new triangle is legalized** from the edge opposite the new point by Lawson flips over an explicit stack: an edge whose opposite point lies strictly inside the circumcircle of its triangle is flipped and the two edges the flip exposes are checked in turn; a hull half-edge a flip moves is followed in the hull's record. The in-circle determinant of a counter-clockwise triangle is positive exactly for a point strictly inside, so cocircular points flip nothing. Predicates are floating point without adaptive precision, so the guarantees hold for points in general position and for exactly representable collinear or cocircular configurations; a point that rounding puts on or inside the hull when its turn comes is left out, as Delaunator leaves it. Construction is O(n log n): the sort, and an expected constant number of triangles and flips a point (§13).

```test:geo-delaunay-guarantees-rule
for random and grid inputs the triangulation is Delaunay, covers the hull, has 2n - 2 - h counter-clockwise triangles with halfedges paired and unpaired exactly on the hull; fewer than three, collinear, duplicate and empty inputs answer as stated
```

### 9.2 The construction's bound, and its replacement {#geo-delaunay-bound}

**The first cut copies visualize's construction** (`Visualize.Geo.Delaunay`, the incremental insertion above) unchanged, so its triangulations match visualize's triangle for triangle. Its cost is **pinned**: the first implementation measures the reductions of `Delaunay.new/1` over seeded uniform random points at **1,000 and at 2,000 points, the cap a triangulating step reads** (the `delaunay` and `voronoi` steps, [04-layer-kinds.md](04-layer-kinds.md) §1.10), records both in the cost gate with ms beside them, and the gate fails a change that exceeds either pin by more than 10% ([12-performance.md](12-performance.md)). That count's construction must also fit inside one frame's render budget there.

**The second cut replaces the construction when the bound is exceeded.** When the pinned count no longer fits the frame budget, or a catalog design needs more points than the pinned count, the construction becomes a **sweep-hull** triangulation in the style of Delaunator (the construction under d3-delaunay): points sorted by distance from a seed circumcenter, each added to an advancing convex hull kept in a hash on angle, with Lawson edge flips restoring the Delaunay condition, O(n log n). The replacement changes no public function: it answers the same struct, `triangles`, `halfedges` and `hull` in the forms of §9, and every guarantee of §9.1; only which of several cocircular triangulations results, and the triangles' order, may differ. Nothing else replaces it: not a native library, not a cap lowered below what the catalog draws.

**The second cut has replaced it** (macaw_frame#38, measured 2026-11-16). The sweep-hull counts 155,372 reductions at 1,000 points and 328,556 at the cap of 2,000, pinned at a tenth above, and four times the points (500 to 2,000) costs 4.5 times the work. One frame's budget in reductions is 16.7 ms at the rate [12-performance.md](12-performance.md) §5.1 states, the lower of its two (660,000 reductions for 25 ms, 26,400 a ms): 440,880, which the cap's count is asserted under. On the measuring host the cap took about 18 ms of wall clock, its time mostly the persistent maps' updates (about 36,000 of a 4,000-entry map), which cost more time per reduction than that rate assumes; the time is the benchmark's to report, not a gate (12 §5.5).

```test:geo-delaunay-bound-rule
the cost gate pins Delaunay.new reductions at 1,000 points and at the triangulating steps' budget-hint cap, with ms beside, and fails over 10%; the cap's construction fits one frame's render budget; any replacement construction passes geo-delaunay-guarantees and geo-delaunay-queries unchanged and grows no faster than n log n (four times the points stays under 5 times the reductions)
```

### 9.3 Queries and columns {#geo-delaunay-queries}

| Function | Contract |
|---|---|
| `Delaunay.triangles(d)` | `[[i, j, k]]` in construction order, each counter-clockwise |
| `Delaunay.hull(d)` | the hull's indexes counter-clockwise from the leftmost point |
| `Delaunay.neighbors(d, i)` | every point sharing a triangle with `i`, unique, in triangle order |
| `Delaunay.find(d, {x, y})` | the index into `triangles/1` of the first triangle containing the point by an inclusive barycentric test, or `nil` (visualize answered −1) |
| `Delaunay.points(d)` | the input points |
| `Delaunay.triangles_path(d)`, `hull_path(d)` | IR paths of every triangle, and of the hull (empty for an empty hull) |
| `Delaunay.columns(d, :triangles, rows)` | one row per triangle in construction order: `"index"`, `"vertices"` (the three input rows), `"path"` |
| `Delaunay.columns(d, :hull, rows)` | one row, `"path"`, the closed hull; **no row** for fewer than three hull points, which enclose nothing (visualize #1111, D-303) |

`rows` maps a point's position in the list to its input row, since the Frame drops `nil` points before triangulating.

```test:geo-delaunay-queries-rule
neighbors, find with nil outside, hull order and the triangle and hull columns answer as stated, vertices naming input rows; the hull column has no row for fewer than three hull points
```

## 10. Voronoi diagram {#geo-voronoi}

`Macaw.Draw.Geo.Voronoi.new(points, bounds) :: {:ok, t} | {:error, faults}` triangulates a list of `{x, y}` points (§9) and stores the circumcenter of every triangle (the centroid for a degenerate one), bounded by `bounds`, `{x0, y0, x1, y1}` with `x0 < x1` and `y0 < y1` (else `{[:bounds], :inverted}`). visualize's `bounds/2` setter and its `nil` bounds are replaced by this required argument: a Voronoi layer is always bounded by its plot (decision 4).

### 10.1 Cells {#geo-voronoi-cells}

- **An interior site's cell** is the circumcenters of its incident triangles, ordered by angle about the site, clipped to the bounds by Sutherland–Hodgman.
- **A hull site's cell is complete** (decision 5): beside its finite circumcenters it is bounded by two rays, each from the circumcenter of the triangle on one of its two hull edges, perpendicular to that edge and pointing away from the triangle's third vertex. The cell is the region the chain and the two rays bound, clipped to the bounds as d3-delaunay's `Voronoi` clips an infinite cell (`_clipInfinite`: each ray's exit point on the bounds, and the bounds' corners between the two exits, walked so the site is inside). visualize left these cells open, so a hull site's region was absent, which leaves holes in a Voronoi hover layer at the plot's edge.
- **Collinear sites** (no triangles): the bounds cut by the perpendicular bisectors between consecutive sites along their line, each site's cell the strip that holds it. **One site**: the whole bounds. **A duplicate site**: an empty cell, `[]`.
- `cells(v)` is `cell(v, i)` for every site in order; `cell_unclipped(v, i)` the finite circumcenters alone, unclipped, as visualize answered.
- `edges(v)` is one `{c1, c2}` segment between the circumcenters of each pair of triangles sharing an edge, for each triangle in order and each of its edges `(i, j), (j, k), (k, i)` in turn, a pair reported once at its lower triangle, clipped to the bounds; edges of hull cells' rays are included, from the circumcenter to the ray's exit. The implementation reads `halfedges` (visualize searched the triangle list, quadratic in triangles); the order is the one stated.
- `find(v, {x, y})` is the index of the nearest site (Euclidean), ties to the lower index, independent of cells.

### 10.2 Shapes and columns {#geo-voronoi-columns}

`Voronoi.cell_path(v, i)` and `cells_path(v)` are IR paths, `M … L … Z` per cell, an empty cell nothing; `edges_path(v)` `M … L …` per edge. visualize's `render_cells_clipped/2`, an SVG fragment with a `clipPath` and literal `fill` and `stroke`, is not carried over: clipping to a plot is the renderer's ([10-rendering.md](10-rendering.md)) and colors are theme roles, never literals here.

`Voronoi.columns(v, :cells, rows)`: one row per site in input order: `"row"`, `"index"`, `"path"` (the closed clipped cell, empty for a site without one). `columns(v, :edges, rows)`: one row per edge, `"x0"`, `"y0"`, `"x1"`, `"y1"`, `"path"`.

```test:geo-voronoi-rule
interior cells are their circumcenters clipped; hull cells are complete and every point of the bounds lies in the cell of its nearest site; collinear, one-site and duplicate inputs answer as stated; edges are in the stated order and match visualize's for interior edges; inverted bounds are a fault
```

## 11. Contours {#geo-contour}

`Macaw.Draw.Contour` traces iso-lines through a scalar grid with marching squares (visualize spec/07 §6, D-72, D-112).

### 11.1 Options and input {#geo-contour-input}

`Contour.new(opts)`: `size` (`{columns, rows}` of positive integers, `{1, 1}`), `thresholds` (a list of numbers, or a positive integer count, `[]`), `smooth` (`true`: crossings interpolated linearly; `false`: at edge midpoints).

`Contour.compute(contour, grid) :: [contour]` takes the grid as a list of rows (row-major; their count the height, the first row's length the width, overriding `size`) or a flat list indexed `y · width + x` of `size`'s dimensions; a flat list of another length, or rows of unequal length, is `{:error, [{[:grid], {:length, expected}}]}`. A `nil` cell reads as the grid's minimum less 1, below every threshold. A threshold list is used verbatim; a count `n` produces `n` values strictly inside the data range, `min + i · (max − min) / (n + 1)` for `i` in `1..n`; an empty list, or a grid with no number, gives no contours.

### 11.2 Output {#geo-contour-output}

One map per threshold, `%{value: threshold, type: "MultiPolygon", coordinates: polygons}`, each polygon a list holding a single ring, each ring a list of `[x, y]`. Coordinates are grid units, `x` the column and `y` the row, clamped to `[0, width − 1] × [0, height − 1]`. A corner is inside when its value is `≥ threshold`. The grid is padded with a border of `min − 1000` before tracing, so regions touching the edge close along it. Rings are traced by following segments end to start; saddle cells (cases 5 and 10) always emit two separate segments. Holes are not distinguished from outer rings: each ring is its own single-ring polygon, and a ring that cannot be closed is emitted as an open polyline.

- **A crossing never sits on a corner** (visualize #81, D-112): with smoothing on, the interpolation parameter along an edge is kept within `[10⁻⁶, 1 − 10⁻⁶]`, so a corner equal to the threshold puts the crossing a hair along each edge meeting there, and two rings passing a shared corner each continue along their own edges.
- **A ring closes on its exact start point**: tracing continues until the current point *is* the start (`==`), never within a tolerance, so no ring closes early on a near neighbor and no two-point polyline is emitted.
- **The grid is indexed** (D-72): the list becomes a tuple padded once, before any threshold, so a corner read is constant-time and a threshold costs time linear in the cells. A threshold's segments are collected in cell order and traced through a map from each segment's start to its end, a segment taken out as it is followed, so tracing is linear in segments and always terminates. Every closed ring has at least four points.

`Contour.paths(contours) :: [%{value, path}]`, one IR path per threshold, `M … L …` per ring and `Z` only when its last point is its first. `Contour.cost(contour, grid) :: %{reads, segments, hops}` counts the padded cells read per threshold, the segments built and the tracing hops, summed over thresholds: what holds D-72.

**The grid layer's columns.** A slot holding one value per grid cell in row-major order, with the grid's `{columns, rows}` an option of the layer, is stretched over the plot: `Contour.columns(contours, {w, h}, {columns, rows})` answers one row per ring of every threshold, `"value"` and `"path"` (closed), each `[x, y]` mapped to `{x · w / max(columns − 1, 1), y · h / max(rows − 1, 1)}`. An empty slot draws nothing: no contours, no rows, never a grid of zeros (visualize #1111, D-303).

```test:geo-contour-rule
thresholds by list or count, inside-at-or-above, the padded border closing edge regions, saddles as two segments, no crossing on a corner, rings closing exactly on their start with at least four points; a grid of the wrong length is a fault; nil cells read below every threshold; columns stretch rings over the plot; an empty slot answers no rows
```

```test:geo-contour-cost
cost counts grow linearly with the grid: four times the cells under four times the reads and four and a half times the hops
```

## 12. Density contours {#geo-density}

`Macaw.Draw.Contour.Density` estimates a two-dimensional density surface over **pixel positions** by Gaussian kernel density estimation and contours it (visualize spec/07 §7). It is spatial work and stays in the frame: it bins where points land on the plot. The density of values along one axis (a violin, a ridgeline) is `macaw_data`'s `density` operation (macaw_data#309), not this.

### 12.1 Options {#geo-density-options}

| Option | Type | Default | Meaning |
|---|---|---|---|
| `size` | `{w, h}` positive | `{960, 500}`; the Frame passes the plot | output extent in pixels |
| `cell_size` | positive integer | `4` | grid cell size in pixels |
| `bandwidth` | positive number | `20` | kernel standard deviation in pixels |
| `thresholds` | list or positive count | `20` | as §11.1, over density values |

### 12.2 Algorithm {#geo-density-algorithm}

`Density.compute(density, xs, ys, weights) :: [contour]`: `xs` and `ys` pixel positions and `weights` numbers, or `nil` for weight 1 each; a point with a `nil` coordinate is skipped, and a `nil` weight is 1. (visualize read points through accessors over rows, on its main branch a `Macaw.Data.Table` source read row by row through `Visualize.Data.Rows.of/1`; the Frame passes packed columns, never rows.)

The grid has `div(w, cell_size) + 1` columns and `div(h, cell_size) + 1` rows. Each point `{px, py, wt}` adds `wt · exp(−d² / (2σ²)) / (2πσ²)` to every cell within a square of half-side `ceil(3 · bandwidth / cell_size)` cells around it, clamped to the grid, `d` the distance from the point to the cell in cell units and `σ = bandwidth / cell_size`: densities per cell². A point touches only its footprint's cells, and contributions accumulate in a map keyed by cell index, materialized into the grid once, so the estimate costs the points times the footprint plus the cells, never the points times the grid; each cell's contributions are summed in point order, so the surface is independent of accumulation order (D-72). Contours are computed with smoothing on and every coordinate multiplied by `cell_size`, so the result is in pixels; `Density.paths/1` closes every ring.

`Density.columns(contours)` answers one row per ring of every threshold: `"value"`, `"path"`.

```test:geo-density-rule
density over a handful of points matches visualize's contours; nil coordinates are skipped and nil weights are 1; the surface is the same whatever the point order; rings are in pixels and closed
```

## 13. Performance {#geo-performance}

Bounds are in **reductions**, with milliseconds reported beside them by the benchmark harness ([12-performance.md](12-performance.md)):

| Work | Bound |
|---|---|
| density, the default 241 × 126 grid and 20 thresholds over a handful of points | **under 40 reductions per padded cell per threshold** (visualize's pin, #271, #462): about 25 million, well inside a second on the reference host; the same budget per cell holds on a 400 × 400 plot |
| density, ten times the points | **under 1.5 times the reductions**: the cost is the grid's, not the points times the grid |
| contour, four times the cells | under 4 times the reads and 4.5 times the hops (`cost/2`) |
| projecting points | linear in points: one `project/3` each, with no per-row map read (the Frame passes columns) |
| a geo path | linear in vertices plus the clip's intersections and edge samples |
| tile cover | linear in tiles, at most `max_tiles` |
| viewport box | 33 × 33 = 1,089 inversions and as many projections, whatever the plot size (§8.1); a tile-aligned view, four inversions |
| Delaunay | O(n log n), the sweep-hull of §9.1; a layer that triangulates caps its points at 2,000 ([04-layer-kinds.md](04-layer-kinds.md) §1.10) so a delivery stays inside the frame budget; the construction is pinned at 1,000 and 2,000 points, and the cap's count is held under one frame's budget in reductions (§9.2) |
| Voronoi | Delaunay's, plus linear in triangles for the cells and the edges |

**The projection is compiled once.** A projection is built when the frame document compiles and updated only by a size, a bound value or a gesture (§1); a tick reprojects only the slots whose delivery changed.

```test:geo-cost-gates
density stays under 40 reductions per padded cell per threshold at the default and a 400 by 400 grid; ten times the points stays under 1.5 times; contour cost grows linearly; point projection and Voronoi edges grow linearly in their inputs; ms are reported beside
```

## 14. What is not carried over {#geo-not-carried}

- **visualize's `TileProxy` route and `Tiles.url/3`**: tiles reach the page through the tile layer kind's proxy route and Macaw's one asset proxy (§7).
- **Path text functions** (`Geo.Path.render/2`, `Delaunay.render_triangles/1`, `render_hull/1`, `Voronoi.render_cell/2`, `render_cells/1`, `render_edges/1`, `Contour.render/2`, `Density.render/2`): each answers an IR path here, and text is the renderer's (decision 2).
- **`Voronoi.render_cells_clipped/1,2`**, which wrote an SVG fragment with literal colors (§10.2).
- **Setters other than `Projection`'s** (decision 1), and **accessor functions over row maps** (`Density.x/2`, `y/2`, `weight/2`).
- **Raising on input**: an unknown projection type, an unaligned cover and a tile template with `{s}` and no subdomains are values here.

## Decisions made in this file {#geo-decisions}

1. **Options through `new`, setters only on `Projection`.** Every module checks its options once and answers every fault at once. `Projection` keeps its setters because the viewport's transforms (§8.3) change one field of a checked value at a time; each answers a value of the wrong type as a type fault (06 §1.2), and no document value reaches one unchecked.
2. **Shapes are IR paths; path text is the renderer's.** visualize's `render*` functions answered SVG path strings; here every shape is a `Macaw.Draw.IR.Path`, and `IR.Path.to_string/1` writes text, so the SVG and canvas renderers read one form.
3. **The graticule samples meridians at `precision`,** where d3 samples them every 90° and relies on its stream's adaptive resampling, which `Macaw.Draw` does not have.
4. **Voronoi bounds are required,** since every Voronoi layer is bounded by its plot.
5. **Hull sites' Voronoi cells are complete,** as d3-delaunay's are: visualize's open hull cells left holes at the plot's edge in a hover layer. Interior cells and edges are unchanged.
6. **`Delaunay.find/2` answers `nil` outside,** not −1, so a miss is not an index.
7. **The view's box is sampled as visualize's `Projection.box/2` samples it, then padded outward** for projections other than the tile-aligned Mercator: the 33 × 33 grid, the round-trip test, the poles and the shortest arc are visualize's (D-292), but visualize's box may fall short of the view by a grid step, and here it is widened by one, so a box asks a little more than is seen and never less. The tile-aligned Mercator is answered exactly, and a globe with nothing in view is `{:error, :empty}`, not `nil`.
8. **A tile cover is bounded** (`max_tiles`, 1024), so no plot size asks the proxy for an unbounded set.
9. **Tiles' subdomain rule is kept** (`"s"` by `rem(x + y, n)`) to spread load across a provider's hosts, though the browser's per-host limit no longer applies behind the same-origin proxy; each subdomain's origin is enabled by the host.
10. **RFC 7946 winding is not corrected silently.** Data is wound for d3's spherical convention; rewinding is a source's or a derived source's job.
11. **A malformed GeoJSON part draws nothing and is reported by `Path.check/1`**, rather than raising or failing the whole geometry.
12. **Delaunay copies visualize's construction first, and a sweep-hull replaces it when its pin is exceeded** (§9.2). Matching visualize triangle for triangle keeps the catalog's Voronoi and mesh goldens comparable; the quadratic construction is pinned in reductions, and the second cut's replacement is named now (Delaunator-style sweep-hull, O(n log n)) so the choice is not reopened when the pin fails. The pin failed (1,000 points about 1.2 s, the cap about 4.8 s, macaw_frame#24), and the sweep-hull replaced the construction (macaw_frame#38).
13. **A tile is never inlined.** Every output, a standalone SVG included, keeps the proxy route's path in a tile's `href`; `data:` URIs are not specified (§7.5).
