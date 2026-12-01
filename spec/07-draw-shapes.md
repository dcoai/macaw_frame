# 07 — Draw: shapes, curves and the drawing utilities {#frame-draw-shapes}

**Shape generators turn positions into geometry.** A line, an area, an arc, a symbol, a band, a rule, a rose sector and a needle are paths or scene elements; a pie is a layout that answers data, and a stack is `macaw_data`'s (§8); a curve interpolates the points a line or an area passes through. Around them sit the utilities every drawing reads: interpolators and easing for motion, one estimate of a text's width, polygon measures, seeded random variates, lengths with units, a plain SVG builder, and generators (styles and colors a design names and the frame computes at render). This file is visualize's spec/04 (shapes and curves), spec/08 §1–§4 and §13 (color, interpolate, ease, random, units), spec/07 §5 (polygons), spec/02 §5 (the SVG builder), spec/14 §3.13 and §5.5 (generators, text measurement) and D-177, carried over under `Macaw.Draw` (macaw#334 §10):

- **the conventions of [06-draw-scales.md §1](06-draw-scales.md#scales-conventions) hold here:** pure functions with no process or state, `macaw_layers` and `macaw_data` the only dependencies, errors as values with `!` twins raising `Macaw.Draw.Error`, library vocabularies as atoms read from a document's strings by spelling;
- **Nx is not a dependency,** not even an optional one: visualize's `Visualize.Shape.LineNx` is not carried over (§10);
- **color is `macaw_layers`'**, not this library's (§19): `Macaw.Layers.Color` and `Macaw.Layers.Color.Vision` are visualize's color modules, moved (visualize spec/08 §1, D-241);
- **stacking is `macaw_data`'s**: `Macaw.Data.Stack`, which the Frame calls (§8; visualize spec/04 §8, D-243). `Macaw.Draw` specifies no second stack, and its facade has none: Draw depends on no data package (dco-tek/macaw/macaw#478, macaw_frame#124);
- **layers read packed columns.** A layer kind maps a delivery's packed columns through its scales into point lists and hands those to these generators ([04-layer-kinds.md](04-layer-kinds.md)); no generator reads a row through `Macaw.Data.Table.get/2` on a layer's path (§1.4).

All coordinates are user units with the SVG convention (x right, y down); all angles are radians. A path is a `Macaw.Draw.IR.Path` and an element a `Macaw.Draw.IR.Element`, the scene IR of [10-rendering.md](10-rendering.md).

| Module | What it is | From visualize |
|---|---|---|
| `Macaw.Draw.Shape` | the facade: constructors and setters dispatched over every generator (§2) | `Visualize.Shape` |
| `Macaw.Draw.Shape.Line` | a line through points (§3) | `Visualize.Shape.Line` |
| `Macaw.Draw.Shape.Area` | a closed area between two edges (§4) | `Visualize.Shape.Area` |
| `Macaw.Draw.Shape.Curve` | the curve interpolators of lines and areas (§5) | `Visualize.Shape.Curve` |
| `Macaw.Draw.Shape.Arc` | an annular sector, d3's arc (§6) | `Visualize.Shape.Arc` |
| `Macaw.Draw.Shape.Pie` | the angles of a pie, as data (§7) | `Visualize.Shape.Pie` |
| — (`Macaw.Data.Stack`) | stacked series, as data (§8) | `Visualize.Shape.Stack`, since D-243 deprecated delegates to `Macaw.Data.Stack`; nothing to copy |
| `Macaw.Draw.Shape.Symbol` | a point symbol of a given area (§9) | `Visualize.Shape.Symbol` |
| — | not carried over: the Nx line, the stack delegates, the source reader (§10) | `Visualize.Shape.LineNx`, `Visualize.Shape.Stack`, `Visualize.Data.Rows` |
| `Macaw.Draw.Shape.Band` | a state timeline: one rectangle per datum (§11) | `Visualize.Shape.Band` |
| `Macaw.Draw.Shape.Rule` | a vertical rule at a domain value (§12) | `Visualize.Shape.Rule` |
| `Macaw.Draw.Shape.XBand` | a shaded interval between two domain values (§13) | `Visualize.Shape.XBand` |
| `Macaw.Draw.Shape.Annotation` | what `Rule` and `XBand` share; private to them (§12) | `Visualize.Shape.Annotation` |
| `Macaw.Draw.Shape.PercentileBand` | median line with inner and outer bands (§14) | `Visualize.Shape.PercentileBand` |
| `Macaw.Draw.Shape.Rose` | one sector per datum about its angle (§15) | `Visualize.Shape.Rose` |
| `Macaw.Draw.Shape.Needle` | a gauge's or compass's pointer (§16) | `Visualize.Shape.Needle` |
| `Macaw.Draw.Interpolate` | interpolator factories (§17) | `Visualize.Interpolate` |
| `Macaw.Draw.Ease` | the 25 easing curves (§18) | `Visualize.Ease` |
| — (`Macaw.Layers.Color`, `Macaw.Layers.Color.Vision`) | colors and color-vision simulation (§19) | `Visualize.Color`, `Visualize.Color.Vision`, already moved to `macaw_layers` |
| `Macaw.Draw.Text` | a text's width through macaw_layers' measurer seam, and the estimate's inverse (§20) | `Visualize.Chart.Text` (`width/2`), `Visualize.Chart.Mark.Label` (the inverse) |
| `Macaw.Draw.Polygon` | polygon measures (§21) | `Visualize.Polygon` |
| `Macaw.Draw.Random` | seeded random variates over an explicit state (§22) | `Visualize.Random` |
| `Macaw.Draw.Units` | lengths with screen units, and world lengths (§23) | `Visualize.Units` |
| `Macaw.Draw.SVG`, `Macaw.Draw.SVG.Element`, `Macaw.Draw.SVG.Renderer` | the plain SVG builder (§24) | `Visualize.SVG`, `Visualize.SVG.Element`, `Visualize.SVG.Renderer` |
| `Macaw.Draw.Generators` | styles and colors computed at render: the stored call, host modules, the registry (§25) | `Visualize.Generators` |

## 1. The common model {#shapes-model}

### 1.1 Accessors {#shapes-accessors}

An **accessor** extracts a value from a datum. The forms each generator takes:

| Generator | 1-arity function | field name (atom or string) | constant |
|---|---|---|---|
| `Line` (`x`, `y`) | yes | yes | a number |
| `Area` (`x`, `x0`, `x1`, `y`, `y0`, `y1`) | yes | yes | a number |
| `Arc` (radii, angles) | yes | yes | a number |
| `Pie` (`value`) | yes | yes (`0` when absent or `nil`) | a number |
| `Symbol` (`type`, `size`) | yes | a type name is the literal type | a number (`size`) |
| `Band` (`x0`, `x1`, `y`, `height`; `fill`) | yes | yes; `fill` an atom field | a number; `fill` a color value |
| `Rule` (`x`, `y0`, `y1`; `label`), `XBand` (`x0`, `x1`, `y0`, `y1`; `fill`, `label`) | yes | yes; `fill` and `label` an atom field | a number; `fill` a color value; `label` a string |
| `PercentileBand` (`x`, `median`; `inner`, `outer` as `{lo, hi}` pairs) | yes | yes | a number |
| `Rose` (`angle`, `width`, `inner_radius`, `outer_radius`, `pad_angle`), `Needle` | yes | yes | a number |

A **field accessor** reads a map datum through `Macaw.Data.Table.get/2`, so `:v` reaches a column named `"v"` and the other way round, and is `nil` when neither spelling is a key (visualize spec/04 §1.1). It is for a caller writing a chart in code over a handful of rows. **A layer kind never uses one** (§1.4). A numeric constant is the accessor `fn _ -> n end`. A **color value** is a literal `%Macaw.Layers.Color{}` or a typed color of macaw_layers spec/04 §1.3, resolved against the frame's theme by the renderer ([10-rendering.md](10-rendering.md)); visualize took a CSS string.

**A coordinate that is not a number is undefined** (§1.2): `nil`, a missing field, a term of another kind. visualize let it fail arithmetic downstream; here a line or an area breaks at that datum as `defined` breaks it, and an element generator draws nothing for it (§11–§16).

### 1.2 `defined/2` {#shapes-defined}

`Line.defined/2`, `Area.defined/2` and `PercentileBand.defined/2` take a 1-arity predicate. A datum for which it answers a falsy value, or one with an undefined coordinate (§1.1), **breaks** the path (d3-shape's `defined`, visualize D-18): the data split into runs of consecutive defined data, each run is drawn through the curve as its own subpath (for `Area`, its own closed ring), and the subpaths are concatenated in data order, so a gap shows between them. A run of fewer than two points has no segment and contributes nothing; data whose defined runs are all single points produce an empty path. With no predicate and every coordinate a number, the whole list is one run. This is how a layer breaks a series at a gap in its data ([04-layer-kinds.md](04-layer-kinds.md), gap breaking): it hands the runs' boundaries in as undefined points or as a predicate.

```test:shapes-defined-runs
a falsy defined, a nil and a non-number coordinate each break a line and an area into runs drawn as separate subpaths and rings in data order; a run of one point draws nothing; with no predicate and numeric coordinates the data are one run
```

### 1.3 `generate/2` and `generate_path/2` {#shapes-generate}

`generate_path/2` answers a `%Macaw.Draw.IR.Path{commands: [...]}`, its commands `{:M, x, y}`, `{:L, x, y}`, `{:H, x}`, `{:V, y}`, `{:C, x1, y1, x2, y2, x, y}`, `{:A, rx, ry, rot, large_arc, sweep, x, y}` and `:Z`. `generate/2` is `generate_path/2` written by `Macaw.Draw.IR.Path.to_string/1`, the SVG path data, the one `d` serialization ([10-rendering.md](10-rendering.md), visualize D-12, D-34). Code drawing to another renderer uses `generate_path/2`.

`Line.generate_path/2` and `Area.generate_path/2` answer the empty path when no defined run has two or more points; a lone point yields no `M`.

`Band.generate/2`, `Rule.generate/2` and `XBand.generate/2` answer a **list of `Macaw.Draw.IR.Element`**, one per drawn datum, since these carry per-datum style (a fill, a label) a path cannot (visualize D-26). `Band.generate_path/2` is the one path form among them, every rectangle folded into one path. `PercentileBand` answers a map of three paths (§14).

### 1.4 What a generator reads {#shapes-data}

**A generator that takes data takes a list.** visualize passed every list generator's input through `Visualize.Data.Rows.of/1` (`Visualize.Data.Table.rows/1` before visualize D-289), which passes a list through and reads any other source with `Macaw.Data.Table.rows!/1`, so a column map or a tensor was accepted wherever a row list was, and a source it could not read raised; here a source is read into rows by its caller (`Macaw.Data.Table.rows/1`, which answers a source it refuses as faults), and a generator takes a list, answering any other term as `{:error, [{[], {:type, :list}}]}` (06 §1.2).

**A layer hands generators points built from packed columns** (macaw#334 §9): it reads a delivery's x and y columns as packed numbers, maps them through the frame's scales, and gives a generator a list of `{x, y}` tuples (the default accessors of §3, §4, §6, §11, §15, §16 read tuple elements 0 and 1) or a list of `{x, y0, y1}` with function accessors. **No layer reads a row through `Macaw.Data.Table.get/2` per datum**: a generic per-row read cost 1.25× over 100,000 rows and broke visualize's viewport budget (macaw_data#294). The layer kit checks it ([04-layer-kinds.md](04-layer-kinds.md)).

`Arc` and `Symbol` take one datum, not a list, and read it as given.

```test:shapes-points-from-columns
a line, an area and a band built from point tuples of mapped packed columns equal the same shapes built through field accessors over the equivalent rows; a trace of a layer drawing them shows no call to Macaw.Data.Table.get/2
```

**A layer whose pixels are columns hands over runs, not data** (visualize spec/14 §5.2, #1030, D-263). It walks its pixel columns once, breaks them where a value is missing, and gives `Line.runs_path/2` its runs of `{x, y}` points, or `Area.runs_path/2` its runs of `{{x1, y1}, {x0, y0}}` top-and-bottom pairs (§3, §4). No accessor and no `defined` predicate is read: the runs are already the defined runs. The path is the one `generate_path/2` makes for data whose defined runs are those points, command for command, so the column path draws every golden the row path draws.

```test:shapes-runs-path
Line.runs_path/2 and Area.runs_path/2 over runs of point tuples equal generate_path/2 over data whose defined runs map to the same points, for every curve type; an empty run list is the empty path
```

## 2. The facade {#shapes-facade}

`Macaw.Draw.Shape` constructs every generator and dispatches setters on the struct's type (visualize spec/04 §2, D-21). A setter given a generator that lacks the setting answers `{:error, [{[], {:type, expected}}]}`, `expected` the generators that have it, never a clause error (06 §1.2).

| Function | Dispatches to |
|---|---|
| `line/0`, `area/0`, `arc/0`, `pie/0`, `symbol/0`, `band/0`, `rule/0`, `x_band/0`, `percentile_band/0`, `rose/0`, `needle/0` | the generator's `new/0` |
| `x/2` | `Line`, `Area`, `Rule`, `PercentileBand` |
| `y/2` | `Line`, `Area`, `Band` |
| `x0/2`, `x1/2` | `Area`, `Band`, `XBand` |
| `y0/2`, `y1/2` | `Area`, `Rule`, `XBand` |
| `height/2` | `Band` |
| `fill/2` | `Band`, `XBand` |
| `scale/2` | `Rule`, `XBand`, `Rose`, `Needle` |
| `angle/2` | `Rose`, `Needle` |
| `width/2` | `Rose`, `Needle` |
| `label/2` | `Rule`, `XBand` |
| `median/2`, `inner/2`, `outer/2` | `PercentileBand` |
| `curve/2`, `curve/3` | `Line`, `Area`, `PercentileBand` |
| `defined/2` | `Line`, `Area`, `PercentileBand` |
| `value/2` | `Pie` |
| `inner_radius/2`, `outer_radius/2` | `Arc`, `Rose` |
| `corner_radius/2`, `pad_radius/2` | `Arc` |
| `start_angle/2`, `end_angle/2` | `Arc`, `Pie` |
| `pad_angle/2` | `Arc`, `Pie`, `Rose` |
| `sort/2`, `sort_values/2` | `Pie` |
| `type/2`, `size/2` | `Symbol` |
| `generate/1`, `generate_path/1` | as the `/2` forms with `nil` data (meaningful for `Symbol`) |
| `generate/2` | the generator's: a path string for `Line`, `Area`, `Arc`, `Symbol`; arc data for `Pie`; elements for `Band`, `Rule`, `XBand`; a path map for `PercentileBand`; path strings for `Rose`, `Needle` |
| `generate_path/2` | the `generate_path/2` of `Line`, `Area`, `Arc`, `Symbol`, `Band`, `PercentileBand`, `Rose`, `Needle`; `Pie`, `Rule` and `XBand` have none |

The facade has no stack (§8): stacking is a reshape of data, `Macaw.Data.Stack`'s, and Draw depends on no data package.

A refusable setter (`Symbol.type/2`, `Curve` types, `Needle.cap/2`) answers through the facade as it does on its module, `{:ok, generator}` or `{:error, faults}`.

## 3. `Macaw.Draw.Shape.Line` {#shapes-line}

`%Macaw.Draw.Shape.Line{x: nil, y: nil, defined: nil, curve: :linear, curve_opts: []}`. `new/0` sets `x` to `elem(d, 0)` and `y` to `elem(d, 1)`, so `{x, y}` tuples work without configuration.

`generate_path/2` splits the data into defined runs (§1.2), maps each run's data to `{x.(d), y.(d)}`, calls `Curve.generate(curve, points, curve_opts)` per run, and concatenates the commands, each run starting with its own `M` (visualize spec/04 §3.2).

| Function | Contract |
|---|---|
| `new/0` | a line reading tuple elements 0 and 1 |
| `x/2`, `y/2` | sets the accessor: a function, a field, or a number; answers the struct |
| `defined/2` | sets the predicate (§1.2) |
| `curve/2` | `curve(line, type, [])` |
| `curve/3` | sets the curve type (§5) and its options: `{:ok, line}` or `{:error, faults}` (§5.1) |
| `generate/2` | the SVG path data |
| `generate_path/2` | an `IR.Path`, one subpath per defined run; empty when no run has two points |
| `runs_path/2` | `runs_path(line, [[{number(), number()}]]) :: Macaw.Draw.IR.Path.t()`: each run through the curve as its own subpath, in order (§1.4) |

```test:shapes-line-rule
a line draws each defined run through its curve as its own subpath; tuple data need no accessors; a constant accessor draws a level line; no run of two points is the empty path
```

## 4. `Macaw.Draw.Shape.Area` {#shapes-area}

`%Macaw.Draw.Shape.Area{x: nil, x0: nil, x1: nil, y: nil, y0: nil, y1: nil, defined: nil, curve: :linear, curve_opts: []}`. `new/0` sets `x` to `elem(d, 0)`, `y0` to the constant `0` and `y1` to `elem(d, 1)`.

The effective accessors are `x0 || x`, `x1 || x`, `y0 || y`, `y1 || y`. `x/2` sets `x`, `x0` and `x1` together; `y/2` sets `y`, `y0` and `y1` together, so `y/2` after `new/0` makes the area zero-height: a caller wanting a baseline sets `y0`/`y1` individually (visualize spec/04 §4.2).

`generate_path/2`:

1. splits the data into defined runs (§1.2); each run of two or more points produces one closed ring by steps 2–4, and the rings are concatenated in data order; a run of one point produces nothing;
2. per run, builds the top line `(x1, y1)` per datum, forward, and the bottom line `(x0, y0)` per datum, reversed;
3. draws each line through `Curve.generate/3` with the same curve and options;
4. concatenates the top's commands, `{:L, bx, by}` to the bottom line's first point, the bottom's commands without their leading `M`, then `:Z`.

| Function | Contract |
|---|---|
| `new/0` | an area with baseline `y0 = 0` |
| `x/2`, `y/2` | sets the three accessors of that axis |
| `x0/2`, `x1/2`, `y0/2`, `y1/2` | sets one edge's accessor |
| `defined/2` | sets the predicate |
| `curve/2`, `curve/3` | the curve, applied to both edges: `{:ok, area}` or `{:error, faults}` for `curve/3` |
| `generate/2` | the SVG path data of the closed area |
| `generate_path/2` | the closed `IR.Path` |
| `runs_path/2` | `runs_path(area, [[{{x1, y1}, {x0, y0}}]]) :: Macaw.Draw.IR.Path.t()`: each run's top and bottom points made one closed ring by steps 2–4, in order (§1.4) |
| `parts/3` | `parts(area, runs, cut) :: {Macaw.Draw.IR.Path.t(), Macaw.Draw.IR.Path.t()}`: the rings of `runs_path/2` split in two by `cut` (below) |

```test:shapes-area-rule
an area closes each defined run as a ring of its top edge forward and bottom edge reversed through one curve; y/2 alone makes it zero-height; a run of one point draws nothing
```

**An area in two parts** (visualize spec/14 §5.2, #997, D-274). A layer draws the part of an area after its source's `complete_until` as provisional, and must cut the area without changing its curve ([04-layer-kinds.md](04-layer-kinds.md#layers-device)). `parts(area, runs, cut)` takes `runs` as `runs_path/2` does and `cut`, a function from one edge's commands to `{settled, provisional}` command lists, the layer's boundary cut. Per run it generates each edge's curve whole, the top forward and the bottom reversed, then cuts each:

- both edges wholly provisional (`{[], [_ | _]}` each): the run's whole ring is provisional;
- both edges cut into two non-empty parts: the settled tops and bottoms make one closed ring by step 4, and the provisional tails another, so each part is closed along the boundary;
- anything else (an edge that does not cross, or a crossing on one edge only): the whole ring is settled.

The answer is `{settled, provisional}`, each the concatenation of its rings in run order. Generating the edges whole before cutting is the rule: generating each part alone would move a `:basis` or a `:natural` curve visibly (D-274).

```test:shapes-area-parts
parts/3 with a cut that keeps everything settled equals runs_path/2 and an empty provisional path; with a cut crossing both edges, the two rings close along the boundary and the settled ring's commands are the whole curve's up to the crossing; a run whose edges are wholly provisional is one provisional ring; a run crossing on one edge only stays settled
```

## 5. `Macaw.Draw.Shape.Curve` {#shapes-curve}

### 5.1 Types and options {#shapes-curve-types}

`Curve.generate(type, points, opts)` takes a type (atom or its string, 06 §1.3) and a keyword list read only by the curves that take one:

| Type | Option | Default | Notes |
|---|---|---|---|
| `:linear` | — | — | `M`, then `L` per point |
| `:step` | — | — | step at the midpoint (`t = 0.5`) |
| `:step_before` | — | — | step at the start (`t = 0`) |
| `:step_after` | — | — | step at the end (`t = 1`) |
| `:basis` | — | — | uniform B-spline approximation |
| `:cardinal` | `tension` | `0` | cardinal spline; `tension = 1` is linear |
| `:catmull_rom` | `alpha` | `0.5` | parameterized Catmull-Rom (`0` uniform, `0.5` centripetal, `1` chordal) |
| `:monotone_x` | — | — | Fritsch-Carlson monotone cubic in x |
| `:monotone_y` | — | — | as `:monotone_x` with the axes swapped |
| `:natural` | — | — | natural cubic spline (§5.6) |
| `:cardinal_closed` | `tension` | `0` | the cardinal spline as a closed loop (§5.3) |
| `:basis_closed` | — | — | the B-spline as a closed loop (§5.3) |

**An unknown type is refused, never a failed match:** `generate/3` answers the empty path for it, and the setters that store a type (`Line.curve/3`, `Area.curve/3`, `PercentileBand.curve/3`) answer `{:error, [{[], {:unknown, :curve, spelling}}]}`, so a frame document's bad curve is reported when the frame compiles ([02-document.md](02-document.md)). An option of the wrong type (`tension` not a number) is `{[:tension], {:type, :number}}`. `types/0` is the twelve in the table's order.

For every type, `[]` or a single point is the empty path. `:basis`, `:cardinal`, `:catmull_rom`, `:monotone_x`, `:monotone_y` and `:natural` fall back to `:linear` for two points. **Every type is built in work linear in its points** (visualize #414, #462): a curve that reads points by position (the closed loops' cyclic windows, `:natural`'s second control coordinates) reads a tuple made once, never `Enum.at/2` on the list.

```test:shapes-curve-linear-work
every curve type over ten times the points costs at most eleven times the reductions; [] and one point are empty; the spline types fall back to linear for two points; an unknown type is the empty path from generate/3 and a fault from each curve setter
```

### 5.2 Step curves {#shapes-curve-step}

`step(points, t)` emits `M x0,y0` and then, for each next point `(x1, y1)`, with `x_prev` the previous datum's x and `x_pen` the pen's current x: `x_mid = x_prev + (x1 − x_prev) · t`; `H x_mid` **only when `x_mid ≠ x_pen`**; `V y1`. After the last point, `H x_last` unless the pen is there. Consecutive horizontals merge, so the path never holds a zero-length horizontal; a vertical is emitted per point even when `y` is unchanged (visualize spec/04 §5.2).

### 5.3 Basis {#shapes-curve-basis}

d3-shape's `curveBasis` (visualize D-33): a uniform cubic B-spline whose ends are pulled to the data. For `n ≥ 3` points: `M p0`; `L (5p0 + p1)/6`; for each `i ≥ 2`, `C (2p_{i−2} + p_{i−1})/3, (p_{i−2} + 2p_{i−1})/3, (p_{i−2} + 4p_{i−1} + p_i)/6`; then `C (2p_{n−2} + p_{n−1})/3, (p_{n−2} + 2p_{n−1})/3, (p_{n−2} + 5p_{n−1})/6` and `L p_{n−1}`: `n − 1` curves, the path beginning and ending exactly on the first and last points.

**Closed loops** (visualize #393). `:basis_closed` is `curveBasisClosed`: for `n ≥ 3`, with `p_{−1} = p_{n−1}` and `p_n = p_0`, `M (p_{n−2} + 4p_{n−1} + p_0)/6`, then for each `i` from `0` to `n − 1` `C (2p_{i−1} + p_i)/3, (p_{i−1} + 2p_i)/3, (p_{i−1} + 4p_i + p_{i+1})/6`, then `Z`: `n` curves, smooth through every point and the seam. `:cardinal_closed` is `curveCardinalClosed`: windows of four slide cyclically (`[p_{n−1}, p_0, p_1, p_2]` through `[p_{n−2}, p_{n−1}, p_0, p_1]`) from `M p_0`, one `C … p_{i+2 mod n}` per window with §5.4's control points, then `Z`. Fewer than three points fall back to `:linear` closed with `Z`.

### 5.4 Cardinal and Catmull-Rom {#shapes-curve-cardinal}

Both prepend a copy of the first point and append a copy of the last (phantom points), then slide windows of four `[p0, p1, p2, p3]`, one `C … p2` per window.

- **Cardinal**, `k = (1 − tension) / 6`: control points `p1 + k·(p2 − p0)` and `p2 + k·(p1 − p3)`.
- **Catmull-Rom**: segment lengths `d1 = |p1 − p0|`, `d2 = |p2 − p1|`, `d3 = |p3 − p2|`, each floored at `0.0001`; `t_i = d_i^alpha`; `cp1 = (t1²·p2 − t2²·p0 + (2t1² + 3t1·t2 + t2²)·p1) / (3·t1·(t1 + t2))`, and `cp2` symmetrically.

### 5.5 Monotone {#shapes-curve-monotone}

Secant slopes `m_i` between consecutive points (`0` when `dx = 0`). Interior tangents are the harmonic mean `2·m_{i−1}·m_i / (m_{i−1} + m_i)`, or `0` when the slopes differ in sign or either is zero; end tangents take the adjacent secant. Each tangent is limited to `min(3, τ/m)·m` (zero when `τ/m < 0`). Segment `i` is `C (x0 + dx/3, y0 + τ0·dx/3), (x1 − dx/3, y1 − τ1·dx/3), (x1, y1)`. `:monotone_y` swaps the coordinates before computing the tangents and back in the commands. The final tangent is paired with a padding slope of `0` and is therefore always `0`.

### 5.6 Natural {#shapes-curve-natural}

The natural cubic spline, C² and interpolating with zero second derivative at both ends, as d3-shape's `curveNatural` (visualize D-19). For points `p0 … pn` and per axis, `v_i` the coordinate of `p_i`, the first control coordinate `a_i` of each segment `i` (`0 ≤ i < n`) solves

```
2·a0 + a1                    = v0 + 2·v1
a_{i−1} + 4·a_i + a_{i+1}    = 4·v_i + 2·v_{i+1}      0 < i < n − 1
2·a_{n−2} + 7·a_{n−1}        = 8·v_{n−1} + v_n
```

by the Thomas algorithm. The second is `b_i = 2·v_{i+1} − a_{i+1}` for `i < n − 1` and `b_{n−1} = (v_n + a_{n−1}) / 2`. Segment `i` is `C a_i b_i p_{i+1}`, the x and y systems solved independently. The three-point case `(0,0) (1,1) (2,0)` gives `M0,0 C1/3,1/2 2/3,1 1,1 C4/3,1 5/3,1/2 2,0`.

```test:shapes-curve-goldens
every curve type's d string over visualize's golden point set matches visualize's curve golden byte for byte, the natural spline's three-point case included; steps merge horizontals and keep every vertical; closed loops end in Z and are smooth through the seam
```

### 5.7 Functions {#shapes-curve-functions}

| Function | Contract |
|---|---|
| `generate/2` | `generate(type, points, [])` |
| `generate/3` | dispatches by type; an `IR.Path` (§5.1) |
| `types/0` | the twelve types |
| `linear/1`, `step/2`, `basis/1`, `basis_closed/1`, `cardinal/2`, `cardinal_closed/2`, `catmull_rom/2`, `monotone_x/1`, `monotone_y/1`, `natural/1` | each type's path, as §5.2–§5.6 |

## 6. `Macaw.Draw.Shape.Arc` {#shapes-arc}

### 6.1 Struct {#shapes-arc-struct}

`%Macaw.Draw.Shape.Arc{inner_radius: 0, outer_radius: nil, corner_radius: 0, start_angle: nil, end_angle: nil, pad_angle: 0, pad_radius: nil}`. `new/0` sets `outer_radius` to `100`, `start_angle` to the datum's `:start_angle` (`0` when absent) and `end_angle` to its `:end_angle` (`2π` when absent), so a `Pie` arc datum (§7) is consumed directly. `pad_radius` `nil`, the default, means `√(r0² + r1²)` at generation.

### 6.2 Geometry {#shapes-arc-geometry}

Every parameter is an accessor (§1.1) evaluated against the datum. Radii are user units; angles are **radians clockwise from 12 o'clock** (the generator subtracts `π/2` before `cos`/`sin`). The path is about the origin; callers translate it. The construction is d3-shape's `arc` (visualize D-21).

With `r0` inner and `r1` outer (swapped when `r1 < r0`), `a0`/`a1` the shifted angles, `da = |a1 − a0|`, `cw = a1 > a0`, `ε = 1e−12`:

- `r1 ≤ ε` or `da ≤ ε`: **the empty path**, nothing to draw (d3 emits a degenerate `M … Z`). A radius or angle that is not a number is the same (§1.1).
- `da > 2π − ε` (a **full ring**): `M` on the outer circle at `a0`, two `A` half-circles (`large_arc = 1`, `sweep = cw`) around the outer radius; then, if `r0 > ε`, `M` on the inner circle at `a1` and two reversed half-circles on the inner radius; then `Z`.
- otherwise (a **sector**), in order:
  1. **Padding.** With `ap = pad_angle / 2` and, when `ap > ε`, `rp = pad_radius` (default `√(r0² + r1²)`): each ring's two ends move inward by `asin(rp / r · sin ap)` for that ring's radius `r`, so the linear gap `rp · pad_angle` is the same on both rings and the angular shift larger on the inner one. A ring whose extent the pad exceeds, whose radius is `0`, or for which `rp / r · sin ap > 1` collapses to the sector's mid-angle with zero extent.
  2. **Corner radius.** `rc = min(corner_radius, |r1 − r0| / 2)`. When `da < π` the corners are further limited by the sector's geometry: `oc` the intersection of the two straight edges, `lc = |oc|`, `kc = 1 / sin(θ/2)` for `θ` the angle between the edges at `oc`; the inner corner radius is `min(rc, (r0 − lc) / (kc − 1))` and the outer `min(rc, (r1 − lc) / (kc + 1))`; parallel edges give `0`.
  3. **Outer edge.** If the outer ring's padded extent is `≤ ε`: `M` at its start. Else if its corner radius is `> ε`: `M` at the first corner's tangent point on the start edge, a corner `A` to the ring, `A r1` along the ring, a corner `A` down to the end edge; or, when the corner radius was limited below `rc`, one corner `A` from edge to edge (the corners merged). Else `M` at the outer start and `A r1` (`large_arc = 1` when the padded extent is `≥ π`, `sweep = cw`) to the outer end.
  4. **Inner edge.** If `r0 ≤ ε` or the inner ring's padded extent is `≤ ε`: `L` to the inner end (the origin for a circular sector). Else if its corner radius is `> ε`: `L` to the first inner corner's tangent point on the end edge, then the mirror of step 3 with `A r0` in the reverse sweep. Else `L` to the inner end and `A r0` (`sweep = 1 − cw`) back to the inner start.
  5. `Z`.

Every `A` is emitted as d3-path emits it: an implicit `L` to the arc's start when the pen is not there (within `1e−6`), `large_arc = 1` when the arc spans at least `π`, `sweep = 0` counter-clockwise. The corners are d3-shape's `cornerTangents`.

`centroid/2` is `{r·cos a, r·sin a}` with `r = (r0 + r1) / 2` and `a` the mean of the shifted angles; padding and corners do not move it. `radii/2` and `angles/2` answer the `{inner, outer}` and `{start, end}` the accessors give for a datum, for a label placed at a rim or fitted to a sector ([04-layer-kinds.md](04-layer-kinds.md)).

```test:shapes-arc-rule
the arc paths of visualize's arc reference strings match byte for byte: full rings with and without a hole, sectors with padding collapsing a ring, corner radii limited and merged, implicit L before an A; a zero radius or extent and a non-number accessor are the empty path; centroid ignores padding and corners
```

### 6.3 Functions {#shapes-arc-functions}

| Function | Contract |
|---|---|
| `new/0` | outer radius 100, angles read from the datum |
| `inner_radius/2`, `outer_radius/2`, `corner_radius/2`, `start_angle/2`, `end_angle/2`, `pad_angle/2` | sets the accessor |
| `pad_radius/2` | sets the accessor; `nil` restores `√(r0² + r1²)` |
| `generate/2`, `generate_path/2` | the path of a datum (§6.2) |
| `centroid/2` | `{x, y}` at mid-radius and mid-angle |
| `radii/2`, `angles/2` | `{inner, outer}` and `{start, end}` of a datum |

## 7. `Macaw.Draw.Shape.Pie` {#shapes-pie}

`%Macaw.Draw.Shape.Pie{value: nil, sort: nil, sort_values: nil, start_angle: 0, end_angle: 2π, pad_angle: 0}`. `new/0`'s value is the datum itself when a number, its `:value` field (through `Macaw.Data.Table.get/2`) when a map, `0` when that is absent or `nil`, and `0` otherwise. `start_angle`, `end_angle` and `pad_angle` are numbers, or 1-arity functions of the **whole data list**, evaluated once per `generate/2` (visualize spec/04 §7).

**Sorting.** `sort/2` sets a comparator on data and clears `sort_values`; `sort_values/2` sets one on the computed values and clears `sort`. A comparator is a 2-arity function answering `true` when its first argument precedes the second (`Enum.sort/2`'s); `nil` clears. Sorting affects angle assignment only; the answer is always in the data's order.

**The arc datum.** `generate/2` answers `[]` for empty data, else one map per datum in data order:

```
%{data: d, value: v, index: i, start_angle: a, end_angle: b, pad_angle: p}
```

with `v = max(0, value.(d))` (a value that is not a number read as `0`), `total = Σ v`, `da = clamp(end − start, −2π, 2π)`, `k = (da − n·pad) / total` (`0` when `total ≤ 0`), each arc spanning `v·k` from the running angle, `p = pad` when `v > 0` else `0`, the running angle advancing by `v·k + p`. Negative values are zero. No limit is put on `pad`; `n·pad > da` makes `k` negative, as in d3.

| Function | Contract |
|---|---|
| `new/0` | the default value accessor |
| `value/2` | a function, a field (default `0`), or a number |
| `sort/2`, `sort_values/2` | §7; `nil` unsets |
| `start_angle/2`, `end_angle/2`, `pad_angle/2` | radians, or a function of the data |
| `generate/2` | the arc data |

```test:shapes-pie-rule
pie angles follow the arc-datum formula with padding only after positive values, negatives and non-numbers as zero, a zero total giving zero spans; sorting changes the angles and never the order of the answer
```

## 8. Stacks: `Macaw.Data.Stack` {#shapes-stack}

**There is one stacking implementation in the family, `macaw_data`'s, and this file does not specify a second.** visualize's `Visualize.Shape.Stack` was ported to `Macaw.Data.Stack` as the implementation of the `stack` operation (macaw_data spec/04 §4.8), and visualize's own module is now deprecated delegates to it (visualize spec/04 §8, D-243). Its struct, its d3-shape orders and offsets, its series and points, its cost (linear in the rows) and its faults are macaw_data's to specify; `Macaw.Draw` copies none of it. What the Frame relies on:

| Function | Contract |
|---|---|
| `Macaw.Data.Stack.new/0`, `keys/2`, `value/2`, `order/2`, `offset/2` | the generator and its setters; the default value function reads a datum's key by name, `nil` and a missing key as `0` |
| `Macaw.Data.Stack.generate/2` | any source `Macaw.Data.Table.rows/1` reads: `{:ok, series}`, or `{:error, faults}` for a source of no shape it reads, unnamed rows under the default value function (`{[:names], :required}`), a value that is no number (`{[key, j], {:reads, :number}}`, every one at once) and a sum past a float's range (`{[key, j], :overflow}`, `{[:order], :overflow}`) |
| `Macaw.Data.Stack.stacked/2` | a list stacked as it is, each element given to the value function: `{:ok, series}` or the value and overflow faults |

**The Frame calls these; `Macaw.Draw` does not** (macaw_frame#124, dco-tek/macaw/macaw#478 decision 7). The shape facade once dispatched `stack/0`, `keys/2`, `value/2`, `order/2`, `offset/2` and `generate/2` of a stack to them. That made Draw depend on macaw_data, and Draw is to be a package of its own on macaw_layers, macaw_format, macaw_units and macaw_base, so the facade has no stack (§2). A layer that stacks the row places it draws calls `stacked/2`, as the `stack` step does, and hands Draw's generators the stacked series, plain values.

**Stacking stays in the frame** (macaw#334 §7, §10): it is spatial, run by a layer over the rows it draws after the delivery's data steps ([05-data-and-state.md](05-data-and-state.md)). Where a frame stacks and where a derived source stacks, they call the same implementation, so a stacked area drawn from either agrees.

```test:shapes-stack-one-implementation
the shape facade has no stack (no stack/0, keys/2, order/2 or offset/2, and generate/2 refuses a stack as no generator); no Macaw.Draw or Macaw.Frame module defines a stack order or offset; a stacked area drawn from a frame-side stack and from a derived source's stack step over the same rows draws the same path
```

```test:draw-boundary
no module under lib/macaw/draw names Macaw.Data.* in code, its units and formats being macaw_units' Macaw.Units.* and macaw_format's Macaw.Format.* now, nor Macaw.Component.* nor Macaw.Frame.*; a planted name fails the check, a unit or a format of macaw_data's old homes too
```

## 9. `Macaw.Draw.Shape.Symbol` {#shapes-symbol}

`%Macaw.Draw.Shape.Symbol{type: :circle, size: 64}`. `type` is a symbol type or a 1-arity function of the datum answering one; `size` is a number in **square user units (area)** or a 1-arity function answering one. `generate/1` passes `nil` as the datum.

Every path is about the origin; `s` the size (visualize spec/04 §9.2):

| Type | Construction |
|---|---|
| `:circle` | `r = √(s/π)`; `M r,0`, two `A r r 0 1 1` half-circles, `Z` |
| `:cross` | `r = √(s/5)/2`; a 12-vertex plus sign, arm width `2r`, extent `±3r` |
| `:diamond` | `r = √(s/(2√3))`, `h = r√3`; vertices `(0,−h) (r,0) (0,h) (−r,0)` |
| `:square` | `r = √s/2`; an axis-aligned square `±r` |
| `:star` | `r_o = √(0.6·s)`, `r_i = 0.4·r_o`; 10 vertices alternating radii from `−π/2` |
| `:triangle` | `h = √(s/√3)`, `w = h√3/2`; vertices `(0,−2h/3) (w,h/3) (−w,h/3)` |
| `:wye` | `r = √(s/4)`, `c = r·cos(π/6)`, `t = r·sin(π/6)`; a 12-vertex three-armed Y |

Only `:circle` and `:square` have area exactly `s`; the others are sized so their bounding area is about `s`. **A type is read by spelling** (atom or string); `type/2` given a name none of `types/0` is `{:error, [{[], {:unknown, :symbol, spelling}}]}`. A function type answering an unknown name, and a size that is not a non-negative number, draw the empty path for that datum. visualize raised `CaseClauseError`.

| Function | Contract |
|---|---|
| `new/0` | a `:circle` of size 64 |
| `type/2` | a type name or a function: `{:ok, symbol}` or `{:error, faults}` |
| `size/2` | an area, or a function |
| `types/0` | `[:circle, :cross, :diamond, :square, :star, :triangle, :wye]` |
| `generate/1`, `generate/2`, `generate_path/2` | the path (§9) |

```test:shapes-symbol-rule
each type's path follows its construction, a circle and a square of area exactly s; a string type reads by spelling; an unknown name is a fault from type/2 and the empty path from a function accessor; a negative or non-number size is the empty path
```

## 10. Not carried over {#shapes-not-carried}

These visualize modules and behaviors have no `Macaw.Draw` counterpart. Each says what replaces it.

- **`Visualize.Shape.LineNx`, and Nx with it.** visualize kept Nx as an optional dependency for a batched line path and the f64 path records of its binary canvas (visualize spec/04 §10, D-50, D-53). `Macaw.Draw` has no Nx dependency, optional or not. A layer's line over packed columns is `Line.runs_path/2` over the runs it walks (§1.4), whose cost the curve's linear bound holds (§26), and the binary canvas writes its f64 records with the binary constructor, byte for byte as visualize's Nx path wrote them ([10-rendering.md](10-rendering.md)). No function answers `{:error, :nx_not_loaded}`.
- **`Visualize.Shape.Stack`**, now deprecated delegates to `Macaw.Data.Stack` (D-243). The Frame calls `Macaw.Data.Stack` directly (§8).
- **`Visualize.Data.Rows.of/1`**, visualize's reading of a generator's data as rows. A generator takes a list, and its caller reads a source into rows (§1.4).
- **`Visualize.SVG.Path`**, a compatibility shim over the IR path. A path is a `Macaw.Draw.IR.Path` (§24).
- **visualize's color modules** (`Visualize.Color`, `Visualize.Color.Typed`, `Visualize.Color.Vision`, `Visualize.Color.CSS`), now delegates to or adapters over `macaw_layers`. `Macaw.Draw` uses `Macaw.Layers.Color` directly (§19).

```test:shapes-no-nx
macaw_frame's dependencies, optional ones included, name no nx; no Macaw.Draw module references Nx or defines LineNx; Macaw.Draw.Shape and Macaw.Draw define no stack, rows reader or path shim module
```

## 11. `Macaw.Draw.Shape.Band` {#shapes-band}

`%Macaw.Draw.Shape.Band{x0: nil, x1: nil, y: 0, height: 10, fill: nil}`. `new/0` reads tuple elements 0 and 1 as `x0` and `x1`; `y` and `height` are the constants `0` and `10`; `fill` is unset.

A band is a **state timeline**: one rectangle per datum from `x0` to `x1` at `y`, `height` tall, filled per datum: which state, for how long (visualize spec/04 §11). All four coordinates are pixel accessors: the caller (a layer) applies the x scale.

`generate/2` answers one `:rect` element per datum in data order. Its `attrs` are `x = min(x0, x1)`, `y`, `width = |x1 − x0|`, `height`; its style is `%{class: "band"}` plus `fill:` when the fill accessor answers a color value. A datum whose edges coincide is a zero-width rectangle and is still emitted; **a datum with an undefined coordinate (§1.1) is not emitted**, so the list is index-aligned with the data exactly when every coordinate is a number. `generate_path/2` is one path of closed rectangles in the same order (`{:M, x, y}`, `{:H, x + width}`, `{:V, y + height}`, `{:H, x}`, `:Z` per datum), the fill playing no part. An empty list is `[]` and the empty path.

| Function | Contract |
|---|---|
| `new/0` | edges from tuple elements 0 and 1, `y = 0`, `height = 10` |
| `x0/2`, `x1/2`, `y/2`, `height/2` | pixel accessors |
| `fill/2` | a function, an atom field, or a color value |
| `generate/2` | `:rect` elements |
| `generate_path/2` | one path of closed rectangles |

```test:shapes-band-rule
a band draws one rect per datum from min edge with absolute width, class band and the fill when given; coinciding edges give a zero-width rect; an undefined coordinate draws nothing for that datum; generate_path folds the rects into one path
```

## 12. `Macaw.Draw.Shape.Rule` {#shapes-rule}

`%Macaw.Draw.Shape.Rule{x: nil, scale: nil, y0: 0, y1: 100, label: nil}`. `new/0` sets `x` to the identity, so a list of bare domain values is valid data.

A rule marks an instant (a deploy, an incident) as a vertical line at a domain x value, inside the same scale and plot as the data (visualize D-27). `x/2` yields a **domain** value; `scale/2` is the scale that maps it, any scale `Macaw.Draw.Scale.apply/2` takes ([06-draw-scales.md](06-draw-scales.md)); with no scale the value is a pixel. `y0`/`y1` are pixel accessors. `label/2` yields the label text: a function, an atom field, or a string constant; `nil`, the default, draws no label.

`generate/2` answers one `:group` per datum in data order, `style: %{class: "rule"}`. With `px` the mapped value, its children are:

1. a `:line` from `(px, y0)` to `(px, y1)`, `style: %{stroke: :current_color, stroke_width: 1}`;
2. when the label is not `nil`, a `:text` with `attrs: %{x: px, y: min(y0, y1), dx: 3, dy: 10}` and `style: %{font_size: 10, font_family: "sans-serif", text_anchor: :start, fill: :current_color}`: the label to the right of the rule's upper end, inside the plot.

A value the scale places nowhere (`apply/2` answers `nil`) draws nothing for that datum. The frame restyles the group through its style grammar ([02-document.md](02-document.md)). `Macaw.Draw.Shape.Annotation` holds what `Rule` and `XBand` share (the text accessor, the optional scale, the label element) and is private to them.

| Function | Contract |
|---|---|
| `new/0` | each datum its own x value, extent `0` to `100` |
| `x/2`, `y0/2`, `y1/2` | accessors |
| `scale/2` | the x scale, or `nil` for pixels |
| `label/2` | a function, an atom field, or a string; `nil` clears |
| `generate/2` | `:group` elements |

## 13. `Macaw.Draw.Shape.XBand` {#shapes-x-band}

`%Macaw.Draw.Shape.XBand{x0: nil, x1: nil, scale: nil, y0: 0, y1: 100, fill: nil, label: nil}`. `new/0` reads tuple elements 0 and 1 as the edges and sets `fill` to `Macaw.Layers.Color.rgb(119, 119, 119, 0.2)`, so `{start, stop}` tuples of domain values are valid data and the region shades like a brush selection.

An x-band shades the interval between two domain x values (an incident, a maintenance window) under the rule's model (visualize D-27): `x0`/`x1` are domain accessors mapped by `scale/2` (no scale: pixels), `y0`/`y1` the pixel extent, `fill/2` and `label/2` accessors that also take a color value and a string constant.

`generate/2` answers one `:group` per datum in data order, `style: %{class: "x-band"}`. With `p0`, `p1` the mapped edges, `left = min(p0, p1)`, `top = min(y0, y1)`, its children are a `:rect` at `(left, top)` with `width = |p1 − p0|` and `height = |y1 − y0|`, `style: %{fill: fill}` (the key absent when the fill is `nil`), and, with a label, a `:text` at `%{x: left, y: top, dx: 3, dy: 10}` in the rule's label style. An edge the scale places nowhere draws nothing for that datum.

| Function | Contract |
|---|---|
| `new/0` | edges from tuple elements 0 and 1, extent `0` to `100`, the brush's fill |
| `x0/2`, `x1/2`, `y0/2`, `y1/2` | accessors |
| `scale/2` | the x scale, or `nil` |
| `fill/2`, `label/2` | accessors, a color value, a string |
| `generate/2` | `:group` elements |

```test:shapes-annotations
a rule is a group of a line at the mapped value and an optional label right of its top; an x band a group of a rect between the mapped edges and an optional label; no scale reads pixels; a value the scale cannot place draws nothing for its datum
```

## 14. `Macaw.Draw.Shape.PercentileBand` {#shapes-percentile-band}

`%Macaw.Draw.Shape.PercentileBand{x: nil, median: nil, inner: nil, outer: nil, defined: nil, curve: :linear, curve_opts: []}`. `new/0` sets `x` to `elem(d, 0)`; `median`, `inner` and `outer` are unset.

A percentile band is the standard reading of a distribution over time: a median line with a shaded inner band (p25–p75, say) and a wider outer band (p5–p95). It is `Area` and `Line` composed with a fixed output shape (visualize D-28), so every consumer draws it alike. `x/2` and `median/2` are pixel accessors; `inner/2` and `outer/2` each take a `{lo, hi}` pair of pixel accessors, `nil` clearing the band. `curve/2,3` and `defined/2` apply to all three paths.

`generate_path/2` answers `%{outer: outer, inner: inner, median: median}`: `outer` is `Area.generate_path/2` with `x`, `y0 = lo`, `y1 = hi` of the outer pair and the same `defined`, curve and options, or `nil` when unset; `inner` likewise; `median` is `Line.generate_path/2` with `y = median`, or `nil`. `generate/2` answers the same map with each path written as path data, `nil` staying `nil`. They are drawn outer, inner, median: the caller fills the bands and strokes the median.

| Function | Contract |
|---|---|
| `new/0` | x from tuple element 0, nothing else set |
| `x/2`, `median/2` | accessors; `median/2` with `nil` clears |
| `inner/2`, `outer/2` | a `{lo, hi}` pair of accessors, or `nil` |
| `defined/2`, `curve/2`, `curve/3` | applied to every path; `curve/3` refusable (§5.1) |
| `generate/2`, `generate_path/2` | the three-path map |

```test:shapes-percentile-band-rule
the outer and inner bands are the areas of their pairs and the median the line, under one curve and defined predicate; an unset part is nil; nothing set is three nils
```

## 15. `Macaw.Draw.Shape.Rose` {#shapes-rose}

`%Macaw.Draw.Shape.Rose{angle: nil, width: 1, scale: nil, inner_radius: 0, outer_radius: nil, pad_angle: 0}`. `new/0` reads `{bearing, radius}` tuples: `angle` from element 0, `outer_radius` from element 1; `width` is `1`.

A rose (a wind rose, a compass rose, an hour-of-day clock) is one sector per datum centered on the datum's angle, its length from a value (visualize D-31). `angle/2` and `width/2` are in the **domain units** of the radial scale given to `scale/2` ([06-draw-scales.md §15](06-draw-scales.md#scales-radial)): the sector runs from `apply(scale, angle − width/2)` to `apply(scale, angle + width/2)`; with no scale the values are radians. **Over a band scale** (`Macaw.Draw.Scale.Band`, [06-draw-scales.md](06-draw-scales.md); visualize #1050) the angle is a category and the sector is its band: from `apply(scale, angle)`, the band's start, to that plus `bandwidth/1`, so the scale's padding is the gap between wedges and `width` is not read. A rose by category (one wedge a weekday, a direction named `"NE"`) needs no numeric step. `inner_radius/2` and `outer_radius/2` are pixel accessors (the caller maps a count through a linear or square-root scale); `pad_angle/2` is `Arc`'s, in radians.

**`span(scale, angle, width)`** is a sector's sweep, `{start, end}` in radians, or `nil` when the datum does not place: a category off a band scale's domain, an angle or width that is not a number over any other scale, or a scale that answers something other than a number. `span(nil, 1.0, 0.5)` is `{0.75, 1.25}`; over a band scale of domain `["a", "b"]` and range `[0, 4]`, `span(band, "b", 1)` is `{2.0, 4.0}` and `span(band, "c", 1)` is `nil`.

`generate_path/2` answers one path per datum in data order: `Arc.generate_path/2` with that datum's radii, its `span/3` and its pad, so the geometry is exactly §6's. **A datum with no span draws the empty path**, so the list is still one path a datum. `generate/2` is the same as path data. An empty list is `[]`.

| Function | Contract |
|---|---|
| `new/0` | angle and outer radius from tuple elements 0 and 1, width 1 |
| `angle/2`, `width/2` | in the scale's domain units, radians without one |
| `scale/2` | the radial scale, or `nil` |
| `inner_radius/2`, `outer_radius/2`, `pad_angle/2` | accessors |
| `generate/2`, `generate_path/2` | one path per datum, the empty path for a datum with no span |
| `span/3` | `span(scale :: struct() \| nil, angle :: term(), width :: number()) :: {number(), number()} \| nil` |

```test:shapes-rose-band
over a band scale a rose sector runs from its category's band start through the bandwidth and ignores width; span answers {0.75, 1.25} for nil, 1.0, 0.5 and nil for a category off the domain or a non-number angle over a numeric scale; a datum with no span is the empty path and the list stays one path a datum
```

## 16. `Macaw.Draw.Shape.Needle` {#shapes-needle}

`%Macaw.Draw.Shape.Needle{angle: nil, length: nil, scale: nil, inner_radius: 0, width: 6, tail: 0, hub: nil, cap: :point}`. `new/0` reads `{bearing, radius}` tuples as angle and length.

A needle (a gauge's pointer, a compass needle) is one filled pointer per datum from the hub to its angle (visualize #392). `angle/2` is in the radial scale's domain units, radians without one; `length/2`, `inner_radius/2`, `width/2` and `tail/2` are pixel accessors; `hub/2` is the hub circle's radius, `width` when `nil`; `cap/2` is `:point`, `:round` or `:flat` (atom or string; another is `{:error, [{[], {:unknown, :cap, spelling}}]}`).

`generate_path/2` answers one path per datum in data order: with `a` the angle clockwise from 12 o'clock (§6.2), `u = (sin a, −cos a)` the ray and `p = (cos a, sin a)` across it, the path runs from the base corner `inner_radius · u − tail · u + (width/2) · p`, round the tail end, to the base's other corner `… − (width/2) · p`, then to the tip: a `:point` cap meets at `length · u`; `:flat` draws the base's width across at `length`; `:round` draws a half circle of `width/2` about `length · u`. The path closes. `hub_path/2` is the hub circle about the origin, radius `hub`. `generate/2` is the pointers as path data.

| Function | Contract |
|---|---|
| `new/0` | angle and length from tuple elements 0 and 1 |
| `angle/2`, `length/2`, `inner_radius/2`, `width/2`, `tail/2` | accessors |
| `scale/2` | the radial scale, or `nil` |
| `hub/2` | the hub radius, `nil` meaning the width |
| `cap/2` | `{:ok, needle}` or `{:error, faults}` |
| `generate/2`, `generate_path/2`, `hub_path/2` | §16 |

```test:shapes-polar-marks
a rose sector is Arc's path from apply(angle − width/2) to apply(angle + width/2) with its radii and pad; a needle runs base, tail, tip by its cap and closes; the hub is a circle of hub or width; an unknown cap is a fault
```

## 17. Interpolate {#shapes-interpolate}

Every function of `Macaw.Draw.Interpolate` answers a **1-arity function of `t`** (visualize spec/08 §2). `t` is not clamped unless stated; callers pass `[0, 1]` for the nominal range. Motion between two states, a zoom's smooth path and a color ramp read them ([10-rendering.md](10-rendering.md), motion sheets).

| Factory | Takes | The function answers |
|---|---|---|
| `number/2` | two numbers | `a + (b − a) · t` |
| `round/2` | two numbers | `round(a + (b − a) · t)`, an integer |
| `discrete/1` | a non-empty list of `n` values | `values[clamp(⌊t · n⌋, 0, n − 1)]` |
| `rgb/2` | two literal colors | each channel linear, rounded and clamped, an opaque 8-bit literal color |
| `hsl/2` | two literal colors | HSL with the shorter hue arc, an opaque 8-bit literal color |
| `hsl_long/2` | two literal colors | HSL with the longer hue arc, an opaque 8-bit literal color |
| `array/2` | two equal-length lists of numbers | element-wise `number/2`, a list |
| `datetime/2` | two `DateTime` | the blend at millisecond precision, rounded, a `DateTime` |
| `date/2` | two `Date` | the blend at day precision, rounded, a `Date` |
| `string/2` | two strings | numbers embedded in `b` (`-?\d+\.?\d*`, found by a scan) blended pairwise with those in `a`, the rest of the text `b`'s; a missing number of `a` starts from 0 and extras in `a` are ignored; a whole result prints as an integer, else a float rounded to 4 decimals |
| `transform/2` | two SVG transform strings | the first `translate(x[, y])` (missing `y` is 0), `scale(s[, sy])` (one value for both axes) and `rotate(a)` of each, blended; a component in one string only held constant, one in neither identity; written `translate(x, y) scale(sx, sy) rotate(r)` without the identity components, or `""`; `rotate(a, cx, cy)` reads as 0; numbers as integers when whole, else to 4 decimals |
| `basis/1` | a list of at least two numbers | a uniform cubic B-spline through the values, clamped ends; `t` clamped to `[0, 1]`, `t = 0` and `1` exactly the first and last |
| `zoom/2` | two views `[cx, cy, w]` | van Wijk–Nuij smooth zoom, `ρ = 1.4`, a view; when the centers coincide (distance below `1.0e-6`) only `w` changes, exponentially |

**Colors are terms** (macaw_layers spec/04 §1.1; visualize spec/08 §1.10, §2.1, #1006). A color is a `%Macaw.Layers.Color{}` inside the library, and CSS text is its encoding at an edge, read where it enters and written where it leaves. visualize's color factories now take a `%Macaw.Layers.Color{}` as well as its older hex strings, `{r, g, b}` tuples and thirteen basic names (anything else read as black), and answer `Macaw.Layers.Color.rgb(r, g, b)`: an opaque 8-bit color with whole channels, which `Macaw.Layers.Color.to_css/1` writes as lower-case `#rrggbb` (visualize answered upper-case `"#RRGGBB"` text before #1006). Here each endpoint is a `%Macaw.Layers.Color{}` and nothing else, and **the blending is macaw_layers'**: `rgb/2`, `hsl/2` and `hsl_long/2` are `Macaw.Layers.Color.interpolate/4` in `:rgb`, `:hsl` and `:hsl_long` (macaw_layers spec/04 §1.2, macaw_layers#60), each endpoint passed as its opaque 8-bit channels (so the endpoints' opacity is not blended) and each answer rounded to an opaque 8-bit literal, so the answer is the same opaque literal visualize's factory answers for the same endpoints and `t`. `Macaw.Draw.Interpolate` keeps no color arithmetic of its own.

**Factories refuse what they cannot interpolate**, answering `{:error, faults}` instead of a function: an endpoint that is no literal color `{[i], {:type, :color}}`; `discrete/1` of `[]` `{[], {:type, :non_empty}}`; `array/2` of unequal lengths `{[], {:lengths, la, lb}}`; `basis/1` of fewer than two `{[], {:type, :values}}`. Each answers `{:ok, fun}` otherwise, and has a `!` twin.

```test:shapes-interpolate-rule
each factory's function answers its formula at 0, 0.5, 1 and outside; rgb, hsl and hsl_long answer opaque 8-bit literals equal to visualize's for the same endpoints and t, written lower-case #rrggbb by to_css; hsl takes the short arc and hsl_long the long; string blends embedded numbers taking b's text; transform blends translate, scale and rotate and drops identities; basis hits its ends; zoom changes only w for coincident centers; a non-color endpoint, an empty discrete, unequal arrays and a short basis are faults
```

## 18. Ease {#shapes-ease}

`Macaw.Draw.Ease` holds 25 easing functions from `t` in `[0, 1]` to a float, nominally in `[0, 1]` (the `elastic_*` and `back_*` families overshoot) (visualize spec/08 §3). With `c1 = 1.70158`, `c2 = c1 · 1.525`, `c3 = c1 + 1`, `c4 = 2π/3`, `c5 = 2π/4.5`, `n1 = 7.5625`, `d1 = 2.75`:

| Name | Formula |
|---|---|
| `:linear` | `t` |
| `:quad_in` | `t²` |
| `:quad_out` | `t (2 − t)` |
| `:quad_in_out` | `t < 0.5: 2t²`; else `−1 + (4 − 2t) t` |
| `:cubic_in` | `t³` |
| `:cubic_out` | `(t − 1)³ + 1` |
| `:cubic_in_out` | `t < 0.5: 4t³`; else `(2t − 2)³ / 2 + 1` |
| `:sin_in` | `1 − cos(πt / 2)` |
| `:sin_out` | `sin(πt / 2)` |
| `:sin_in_out` | `−(cos(πt) − 1) / 2` |
| `:exp_in` | `2^(10(t − 1))`; exactly `0.0` for the integer `0` |
| `:exp_out` | `1 − 2^(−10t)`; exactly `1.0` for the integer `1` |
| `:exp_in_out` | `t < 0.5: 2^(20t − 10) / 2`; else `(2 − 2^(−20t + 10)) / 2`; exact at integer `0` and `1` |
| `:circle_in` | `1 − sqrt(1 − t²)` |
| `:circle_out` | `sqrt(1 − (t − 1)²)` |
| `:circle_in_out` | `t < 0.5: (1 − sqrt(1 − 4t²)) / 2`; else `(sqrt(1 − (−2t + 2)²) + 1) / 2` |
| `:elastic_in` | `−2^(10t − 10) sin((10t − 10.75) c4)`; exact at integer `0` and `1` |
| `:elastic_out` | `2^(−10t) sin((10t − 0.75) c4) + 1`; exact at integer `0` and `1` |
| `:elastic_in_out` | `t < 0.5: −2^(20t − 10) sin((20t − 11.125) c5) / 2`; else `2^(−20t + 10) sin((20t − 11.125) c5) / 2 + 1`; exact at integer `0` and `1` |
| `:back_in` | `c3 t³ − c1 t²` |
| `:back_out` | `1 + c3 (t − 1)³ + c1 (t − 1)²` |
| `:back_in_out` | `t < 0.5: (2t)² ((c2 + 1) 2t − c2) / 2`; else `((2t − 2)² ((c2 + 1)(2t − 2) + c2) + 2) / 2` |
| `:bounce_in` | `1 − bounce_out(1 − t)` |
| `:bounce_out` | `t < 1/d1: n1 t²`; `t < 2/d1: n1 (t − 1.5/d1)² + 0.75`; `t < 2.5/d1: n1 (t − 2.25/d1)² + 0.9375`; else `n1 (t − 2.625/d1)² + 0.984375` |
| `:bounce_in_out` | `t < 0.5: (1 − bounce_out(1 − 2t)) / 2`; else `(1 + bounce_out(2t − 1)) / 2` |

The exact-endpoint clauses match the **integer** literals `0` and `1` only; the floats `0.0` and `1.0` take the formula (`exp_in(0.0)` is `2^−10`). Parameterized variants: `poly_in/2`, `poly_out/2` and `poly_in_out/2` take an exponent `e` (default 3): `t^e`; `1 − (1 − t)^e`; `t < 0.5: 2^(e−1) t^e`, else `1 − (−2t + 2)^e / 2`. `back_in/2` and `back_out/2` take an overshoot `s` in place of `c1` (`c3 = s + 1`); there is no `back_in_out/2`.

`names/0` is the 25 names above in this order. **`by_name/1`** takes a name, atom or its string read by spelling, and answers `{:ok, fun}`, the arity-1 function, or `{:error, [{[], {:unknown, :ease, spelling}}]}`; visualize raised `FunctionClauseError`. A motion sheet names its easing as a string in the frame document ([02-document.md](02-document.md)). `frames(name_or_fun, count)` answers `count` values at `t = i / (count − 1)` for `i` in `0..count − 1` when `count > 1`, `[1.0]` for a count of 1 or less, and `{:error, faults}` for an unknown name.

| Function | Contract |
|---|---|
| each of the 25 names, `/1` | the easing of `t` |
| `poly_in/1,2`, `poly_out/1,2`, `poly_in_out/1,2` | exponent 3 by default |
| `back_in/1,2`, `back_out/1,2`, `back_in_out/1` | overshoot `1.70158` by default |
| `names/0` | the 25 names |
| `by_name/1` | `{:ok, fun}` or `{:error, faults}` |
| `frames/2` | eased samples at evenly spaced `t` |

```test:shapes-ease-rule
each easing matches its formula at generated t; the exact clauses fire for integer 0 and 1 only; poly and back take their parameters; names lists 25 in order; by_name reads an atom or a string and refuses an unknown name as a value; frames samples evenly and is [1.0] for one
```

## 19. Color lives in `macaw_layers` {#shapes-color}

**Every color is `macaw_layers`'** (macaw_layers spec/04 §1): the literal color `%Macaw.Layers.Color{}` and its parsing, the constructors (`rgb`, `hsl`, `lab`, `hcl`, `oklab`, `oklch`), the conversions, the manipulations (`brighter`, `darker`, `saturate`, `rotate`, `grayscale`, `invert`, `with_opacity`, `luminance`, `contrast`, `mix`), the interpolations (`interpolate_rgb/3`, `interpolate_hsl/3`, `interpolate_lab/3`, `interpolate_hcl/3`), OKLab and OKLCH with gamut mapping, the typed colors and their transforms (`color`, `series`, `ramp`, `intensity`, `blend`, `alpha`, `lighten`, `darken`, `saturate`, `contrast`, `shade`), resolution against a theme in `:literal` and `:css` mode, and color-vision simulation, `Macaw.Layers.Color.Vision`. These are visualize's `Visualize.Color`, `Visualize.Color.Typed`, `Visualize.Color.OK` and `Visualize.Color.Vision`, moved there so a page and a chart share one theme (visualize D-241); visualize's own modules are now deprecated delegates to `Macaw.Layers.Color`, `Macaw.Layers.Color.Ok` and `Macaw.Layers.Color.Vision`. **CSS text is a color's encoding at an edge** (visualize spec/08 §1.10): `Macaw.Layers.Color.parse/1` reads it where it enters and `to_css/1` writes it where it leaves (`#rrggbb`, `#rrggbbaa` when translucent, where the color is 8-bit exact, else `rgb(r g b / a)`); visualize's `Visualize.Color.CSS` is that adapter under another name. **The builders answer values** (macaw_layers' errors-as-values release, visualize #1056): `color/1`, `ramp/2`, `intensity/2`, `alpha/2`, `lighten/2`, `darken/2`, `saturate/2`, `shade/2`, `blend/1` and `contrast/0,1` answer `{:ok, value}` or `{:error, faults}`, and a color position of a frame document takes a builder's `{:ok, value}` as the value ([02-document.md](02-document.md)). **`Macaw.Draw` adds no color module and copies none of visualize's.** It uses them: the color scale's stops and output (06 §14), the color interpolators (§17), a band's and an x-band's fill (§11, §13), and the renderers, which resolve every typed color against the frame's theme ([10-rendering.md](10-rendering.md)).

```test:shapes-color-one-home
no Macaw.Draw module defines a color struct, parser, conversion or transform; every color Macaw.Draw answers is a Macaw.Layers.Color literal or a typed color of macaw_layers
```

## 20. Text measurement {#shapes-text}

**Text is measured through macaw_layers' seam, on a resolved measurer** (macaw_layers spec/05 §4, macaw_layers#59, #63): `Macaw.Layers.Text.width/3` on a `Macaw.Layers.Text.Measurer`, a measurer (a module implementing `Macaw.Layers.Text.Metrics`) and the font its texts are set in, judged once by `Macaw.Layers.Text.measurer/1`. `Macaw.Draw.Text` holds no arithmetic of its own and has one measuring path: `width/2` measures on `estimate/0`, the estimate (`Macaw.Layers.Text.Estimate`) resolved in `"sans-serif"`, and `width/3` on the resolved measurer it is given, or on the one `measurer/1` resolves from the measurer and the font a caller names. **The estimate** is the measurer used without one (macaw#334 §8, visualize spec/14 §5.5, #489):

```
width(text, font_size) = 0.6 × font_size × String.length(text)
```

0.6 em per character (grapheme count by `String.length/1`), the number visualize's `Visualize.Chart.Text.width/2` gives, so a layout moving onto the seam keeps its numbers. **Every text the Frame lays out is measured by one measurer, the Frame's**: a legend's layout, a mark label's fit, a coordinate model's margins for its tick labels, a design that sizes a ring for the labels outside it, a diagram step's boxes and a diagram layer's wrapped labels, and the culling of a clipped frame's texts. The Frame's measurer is its module's `metrics:` option (`use Macaw.Frame.Component, metrics: MyApp.Fonts`, [01-components.md](01-components.md)), never configured: it reaches compilation as the context's `metrics` and is resolved there once, in the theme's font (a module that is no measurer is `{:type, :metrics}` at `[:context, :metrics]`, never a raise). The compiled value carries the resolved measurer, each realized model holds it as `measurer`, and the layers, the furniture and the steps run over a model measure on it; a text whose style names its own `font_family` measures on it resolved again in that font, once per element laid out, never per text. Without one, the Frame measures on the estimate, resolved the same way. **Where a label goes is decided once, by the Frame's measurer, whatever draws it:** the SVG in a browser, the canvases and the PNG place the same text at the same coordinates with the same anchors, so a label laid out on the server is where the raster draws it, and the raster's fixed font configuration (bundled faces, no system fonts) makes the drawn glyphs the same on every host, which the raster goldens hold ([14-conformance.md](14-conformance.md)). The raster target never re-measures text with a font ([10-rendering.md](10-rendering.md)). The estimate cannot measure a glyph: a wide glyph runs over it, and a label the estimate keeps may overrun a narrow neighbor by a pixel; a measurer that reads the bundled face's glyphs (fnfont) is how a host closes that gap, and nothing above the seam changes.

**`capacity(width, font_size)`** is the estimate's inverse: the characters that fit a width, `trunc(width / (0.6 × font_size))`, at least 0. A label's `fit: :truncate` cuts to it under the estimate ([04-layer-kinds.md](04-layer-kinds.md)); under another measurer it keeps the longest prefix whose width with its `…` the measurer puts within the element's. visualize computed it privately in its label module; here the two live together, so they can never disagree.

| Function | Contract |
|---|---|
| `Macaw.Draw.Text.width/2` | `width(text :: String.t(), font_size :: number()) :: float()`, the estimate; `width("Wednesday", 11)` is `59.4`, `width("", 11)` is `0.0` |
| `Macaw.Draw.Text.width/3` | `width(text, font_size, measurer) :: number()`: `Macaw.Layers.Text.width/3` on a resolved measurer, in its font, its number or its fault (`{:bad_answer, :width}` for a measurer answering no number); given options in place of the measurer, `measurer/1`'s first, with their faults |
| `Macaw.Draw.Text.measurer/1` | `measurer(opts) :: {:ok, Macaw.Layers.Text.Measurer.t()}`: `metrics:` the measurer (the estimate without one, or `nil`), `font:` the font family (`"sans-serif"` without one, or `nil`), resolved by `Macaw.Layers.Text.measurer/1`, every fault of the options at once (`{:type, :metrics}` for a module that is no measurer) |
| `Macaw.Draw.Text.estimate/0` | the estimate resolved in `"sans-serif"`, resolved once when the module compiles; `estimate?/1` is whether a resolved measurer measures by the estimate |
| `Macaw.Draw.Text.capacity/2` | `capacity(width :: number(), font_size :: number()) :: non_neg_integer()`; a non-positive font size is `0` |
| `Macaw.Draw.Text.em/0` | `0.6`, the estimate's advance per character in ems |

```test:shapes-text-estimate
width is 0.6 × font size × the grapheme count, 59.4 for Wednesday at 11 and 0.0 for empty; capacity is its inverse, never negative; the legend, the label fit and the raster target all call this module and no other width estimate exists in Macaw.Draw or Macaw.Frame
```

```test:shapes-text-measurer
width/3 measures by the measurer metrics names and by the estimate without one, refusing a module that is no measurer as a fault; a Frame built with a measurer lays its legend and its labels' fit out by it, so a wider measurer changes its label layout where the estimate's is unchanged
```

## 21. Polygons {#shapes-polygon}

`Macaw.Draw.Polygon` works on lists of `{x, y}` tuples; a polygon is implicitly closed (visualize spec/07 §5). Geographic polygons, contours and Voronoi cells are [09-draw-geo.md](09-draw-geo.md)'s; they measure through this module.

- `area/1`: the signed shoelace area, positive when the vertices wind counter-clockwise in a y-up frame (which appears clockwise on screen, where y points down); `0.0` for fewer than three points.
- `centroid/1`: the area-weighted centroid; `{0.0, 0.0}` for `[]`, the point itself for one, the midpoint for two, the vertex mean when `|area| < 1.0e-10`.
- `perimeter/1`: the sum of edge lengths including the closing edge; `0.0` for fewer than two points.
- `contains?/2`: even–odd ray casting; `false` for fewer than three points; a point exactly on an edge may answer either.
- `hull/1`: Andrew's monotone chain; counter-clockwise (y-up), collinear points and duplicates removed; two or fewer points are returned unchanged.
- `bounds/1`: `{min_x, min_y, max_x, max_y}`, or `nil` for `[]`.
- `path_length/1`: the length of the open polyline (no closing edge).

| Function | Contract |
|---|---|
| `area/1` | `area([{number(), number()}]) :: float()` |
| `centroid/1` | `:: {float(), float()}` |
| `perimeter/1` | `:: float()` |
| `contains?/2` | `contains?(polygon, {x, y}) :: boolean()` |
| `hull/1` | `:: [{number(), number()}]` |
| `bounds/1` | `:: {number(), number(), number(), number()} \| nil` |
| `path_length/1` | `:: float()` |

```test:shapes-polygon-rule
area is the signed shoelace area, zero below three points; centroid falls back for zero, one, two points and zero area; perimeter closes and path_length does not; contains? is even-odd; hull is counter-clockwise without collinear points or duplicates; bounds is nil for []
```

## 22. Random {#shapes-random}

**Random variates over an explicit state** (visualize spec/08 §4). visualize's `Visualize.Random` read and advanced the calling process's `:rand` state; `Macaw.Draw` holds no state (06 §1.1), so every draw takes a state and answers the value with the next state. A frame's jitter, a force layout's initial positions and a test's data all thread one.

**`new(seed)`** is `:rand.seed_s(:exsss, {s, 2s, 3s})` for an integer seed `s`, the state visualize's `seed/1` installed in the process, so **a seed draws the same values as visualize's did** for every distribution that consumes uniforms in the same order. Each draw is `name(params…, state) :: {value, state}`; a draw over an out-of-range parameter answers `{:error, faults}`, the fault at the parameter's name.

| Family | Parameters and defaults | Value | Refused |
|---|---|---|---|
| `uniform/1,2,3` | `min = 0`, `max = 1` | a float in `[min, max)` | — |
| `uniform_int/3` | `min`, `max` | an integer in `[min, max]` | `max < min` |
| `normal/1,2,3` | `mean = 0`, `stddev = 1` | a Box–Muller normal variate | `stddev < 0` |
| `log_normal/1,2,3` | `mu = 0`, `sigma = 1` | `exp(normal(mu, sigma))` | `sigma < 0` |
| `exponential/1,2` | `lambda = 1` | `−ln(1 − u) / lambda` | `lambda ≤ 0` |
| `pareto/1,2` | `alpha = 1` | `1 / (1 − u)^(1 / alpha)`, minimum 1 | `alpha ≤ 0` |
| `bernoulli/1,2` | `p = 0.5` | `1` with probability `p`, else `0` | `p` outside `[0, 1]` |
| `binomial/3` | `n`, `p` | successes in `n` trials; `0` for `n = 0` | `n < 0`, `p` outside `[0, 1]` |
| `geometric/2` | `p` | failures before the first success, `trunc(ln(1 − u) / ln(1 − p))` | `p` outside `(0, 1]` |
| `poisson/2` | `lambda` | Knuth's multiplication method | `lambda < 0` |
| `gamma/2,3` | `shape > 0`, `scale = 1` | Marsaglia–Tsang; `shape < 1` boosted through `shape + 1` | `shape ≤ 0`, `scale ≤ 0` |
| `beta/3` | `alpha`, `beta` | `x / (x + y)`, `x = gamma(alpha)`, `y = gamma(beta)` | either `≤ 0` |
| `weibull/2,3` | `shape`, `scale = 1` | `scale · (−ln(1 − u))^(1 / shape)` | either `≤ 0` |
| `cauchy/1,2,3` | `location = 0`, `scale = 1` | `location + scale · tan(π (u − 0.5))` | `scale ≤ 0` |

**Points and collections**, each threading the state: `in_circle(cx \\ 0, cy \\ 0, radius \\ 1, state)`, uniform over the disc by `r = radius · √u`; `on_circle/1..4`, uniform on the circumference; `in_rect(x0, y0, x1, y1, state)`; `samples(fun, n, state)`, `n` calls of a 1-arity function of the state answering `{value, state}`, `[]` for `n ≤ 0`; `shuffle(list, state)`, a Fisher–Yates permutation; `sample(list, n, state)`, `n` distinct elements (fewer when the list is shorter); `pick(list, state)`, one element, or `nil` for `[]`.

```test:shapes-random-rule
a seed draws the same uniforms, normals, exponentials, Paretos, Bernoullis, binomials, geometrics, Poissons, gammas, betas, Weibulls and Cauchys as visualize's Random after seed/1, value for value; the same state gives the same draw; binomial of 0 trials is 0 and samples of 0 is []; an out-of-range parameter is a fault at its name; nothing reads or writes the process's :rand state
```

## 23. Lengths with units {#shapes-units}

**A style says "12 pt" or "1.5 em" where it said a bare number** (visualize spec/08 §13, D-174, #651). `Macaw.Draw.Units` names a length with its unit: a tuple `{n, unit}`, `n` a number and `unit` an atom of the library's vocabulary, data stored and compared as a value. A frame document writes it as a string such as `"12pt"`, read into the tuple by the document's reader ([02-document.md](02-document.md)). **A bare number is user units**, CSS pixels on every renderer. These are screen lengths, not data units: a field's unit is a UCUM code of `macaw_data` (spec/03), never one of these.

**Absolute units** convert at CSS's fixed ratios (CSS Values 4 §6.2), 96 px = 1 in = 2.54 cm = 25.4 mm = 72 pt, 1 pc = 12 pt:

| Unit | Constructor | In user units |
|---|---|---|
| `:px` | `px(n)` | `n` |
| `:pt` | `pt(n)` | `n × 4/3` |
| `:pc` | `pc(n)` | `n × 16` |
| `:in` | `inch(n)` (`in` is an Elixir operator) | `n × 96` |
| `:cm` | `cm(n)` | `n × 96 / 2.54` |
| `:mm` | `mm(n)` | `n × 96 / 25.4` |

**Relative units** are resolved in context, never by `to_px/1`: `:em`, `em(n)`, is `n ×` a font size; `:pct`, `pct(n)`, is `n / 100 ×` a box's length. What the font size and the box are is the style grammar's to say ([02-document.md](02-document.md)).

**World lengths** are the ground a scene measures in, in meters: `:mm` 0.001, `:cm` 0.01, `:m` 1, `:km` 1000, `:in` 0.0254, `:ft` 0.3048, `:yd` 0.9144, `:mi` 1609.344 (the international inch, foot, yard and mile of 1959). A world length becomes a screen length only through a scale a scene declares, never by these tables alone.

| Function | Contract |
|---|---|
| `px/1`, `pt/1`, `pc/1`, `inch/1`, `cm/1`, `mm/1`, `em/1`, `pct/1` | `{n, unit}` for a number `n` |
| `units/0` | `[:px, :pt, :pc, :in, :cm, :mm, :em, :pct]` |
| `absolute_units/0` | `[:px, :pt, :pc, :in, :cm, :mm]` |
| `unit?/1` | whether a term is `{n, unit}` with `n` a number and `unit` of `units/0` |
| `to_px/1` | `{:ok, number}` for a number or an absolute value; `{:error, [{[], {:relative, unit}}]}` for an `em` or a `pct`, where visualize raised `ArgumentError` |
| `convert/3` | `convert(n, from, to)` between absolute units: `{:ok, number}` or `{:error, [{[i], {:unknown, :unit, u}}]}` |
| `resolve/2` | `resolve(value, %{em: font_size, box: length})`: `{:ok, number}`, an `em` against `em` and a `pct` against `box`; `{:error, [{[], {:no_measure, unit}}]}` when the context lacks the measure the unit needs |
| `length_units/0` | `[:mm, :cm, :m, :km, :in, :ft, :yd, :mi]` |
| `to_meters/2`, `convert_length/3` | `{:ok, number}` of a world length, or the unknown unit's fault |

Each refusable function has its `!` twin.

```test:shapes-units-rule
pt(12) is 16 user units and mm(3) about 11.34; a number is itself; em and pct resolve against the context and are faults from to_px and from resolve without their measure; world lengths convert by the meter table; an unknown unit is a fault, never a raise
```

## 24. The SVG builder {#shapes-svg}

**A plain builder for an SVG document**, for host code and tests that want markup without a frame (visualize spec/02 §5): `Macaw.Draw.SVG` is the fluent API, `Macaw.Draw.SVG.Element` the struct, `Macaw.Draw.SVG.Renderer` the writer. A frame draws through the scene IR and its renderers ([10-rendering.md](10-rendering.md)), not through this builder; the builder shares the renderers' attribute naming and escaping so the two write the same markup for the same element.

**The element** is `%Macaw.Draw.SVG.Element{tag, attrs, children, content}`, mirroring an SVG element one to one: `tag` an SVG tag atom, `attrs` a map, `children` a list of elements, `content` text or `nil`. Constructors: `new(tag, attrs \\ %{})`, and one per tag (`svg/1`, which adds `xmlns="http://www.w3.org/2000/svg"`, `g`, `rect`, `circle`, `ellipse`, `line`, `polyline`, `polygon`, `path`, `text`, `tspan`, `defs`, `clipPath`, `linearGradient`, `radialGradient`, `stop`, `title`), each taking a map or a keyword list; `attrs/2` merges attributes; `append/2` appends an element, a scene IR element (converted by `from_ir/1`) or a list mixing both; `content/2` sets the text. `from_ir/1` converts a scene IR element tree to the element tree its SVG renderer would write, exactly ([10-rendering.md](10-rendering.md) states the conversion and holds the two equal): every style key the renderer writes as an attribute, `stroke_dashoffset` among them, under its hyphenated name, and a blend's or an effect's attributes merged last, so a blend's class, which already holds the element's own class, replaces it rather than being replaced (visualize #1103).

**The fluent API** (`Macaw.Draw.SVG`): `new(attrs)` a root `<svg>`; `append(parent, element)` and `append(parent, tag, attrs)`; `append_all/2`; `group/1`; `translate(elements, x, y)`, a `<g transform="translate(x,y)">` around them; `rect/1`, `circle/1`, `line/1`, `path/1`, `polyline/1`, `polygon/1`, `text(content, attrs)`; `render/1`, the markup as iodata; `to_string/1`, as a binary.

**Writing** (`Macaw.Draw.SVG.Renderer`, visualize D-11, #812):

- **Attribute names:** a snake_case atom key hyphenates (`:stroke_width` → `stroke-width`) unless it names a camel-cased SVG attribute: `view_box` → `viewBox`, `preserve_aspect_ratio`, `gradient_units`, `gradient_transform`, `pattern_units`, `pattern_transform`, `clip_path_units`, `mask_units`, `std_deviation`, `marker_width`, `marker_height`, `marker_units`, `ref_x`, `ref_y`, `spread_method`, `text_length`, `length_adjust`; an already camel-cased atom and a binary key pass through. `attribute_name/1` is this mapping, shared by every SVG writer.
- **Attributes** with a `nil` value are omitted; the rest are written **sorted by their SVG name**, so the markup is deterministic. A value is escaped (`&`, `"`, `<`, `>`); a number is `to_string/1`, an atom its name, and a `%Macaw.Layers.Color{}` its CSS by `Macaw.Layers.Color.to_css/1` (visualize spec/08 §1.10), so a color term written into an element's attributes is lower-case `#rrggbb` where 8-bit exact. A typed color is resolved against a theme before it reaches the builder; the builder holds no theme.
- **Text content** escapes `&`, `<` and `>` only, and text with none of them is written as it is, uncopied.
- **Self-closing tags:** `circle`, `ellipse`, `line`, `path`, `polygon`, `polyline`, `rect`, `image`, `use`, `stop`, `feDropShadow` and `feGaussianBlur`, when they have no children and no content.
- **No `style` attribute is ever written by the builder itself:** a caller that sets one gets what it set, and a page under Macaw's CSP refuses it ([10-rendering.md](10-rendering.md)).

The element implements `String.Chars`, and `Phoenix.HTML.Safe` when `Phoenix.HTML` is loaded (compiled conditionally, so `Macaw.Draw` takes no Phoenix dependency), so an element interpolates into a template as markup. visualize's `Visualize.SVG.Path`, a compatibility shim over the IR path, is not carried over: a path is a `Macaw.Draw.IR.Path`.

```test:shapes-svg-builder
the builder writes visualize's builder output byte for byte for the module's examples: attributes sorted by SVG name with nil omitted, camel-cased names mapped, a color term written by to_css, values and text escaped, self-closing tags without children; from_ir/1 renders the markup the SVG renderer writes for the same IR; an element interpolates into HEEx when Phoenix is loaded
```

## 25. Generators {#shapes-generators}

**A style that depends on the row, the viewer or anything learned later is a call the design stores and the frame resolves at render** (visualize spec/14 §3.13, D-177): in a multi-tenant chat, each message drawn in its sender's tenant theme. `Macaw.Draw.Generators` holds the call, the host module's macro and the registry; where a frame resolves a call, what it may return, its precedence and its validation are the frame document's ([02-document.md](02-document.md)).

### 25.1 The stored call {#shapes-generators-call}

A design stores **`{:generate, name, args}`** where a style or a color goes: `name` a **string**, the generator's name as the design spells it, and `args` a list, each a literal term (a string, a number, a boolean, `nil`, a list or a map of them) or a field binding `{:field, f}`, read per datum. `generate(name, args)` builds one from an atom or a string name (held as its string) and a list, answering `{:ok, call}`, or `{:error, [{[:name], {:type, :name}}]}` for a name that is not a plain word and `{[:args], {:type, :list}}` for arguments that are no list; visualize raised `ArgumentError` and held the name as an atom. `generate/1` is `generate(name, [])`. The JSON form is `{"$generate": [name, [arg, …]]}` ([02-document.md](02-document.md)).

### 25.2 Host modules {#shapes-generators-modules}

A host defines generators as ordinary, tested Elixir:

```elixir
defmodule MyApp.Generators do
  use Macaw.Draw.Generators

  defgenerator tenant_style(tenant_id, ctx) do
    MyApp.Tenants.theme(tenant_id, ctx.assigns.viewer).message_style
  end

  defgenerator brand_color(tenant_id, _ctx) do
    Macaw.Layers.Color.color(MyApp.Tenants.brand(tenant_id))
  end
end
```

- **`use Macaw.Draw.Generators`** imports `defgenerator/2` and compiles `__generators__/0`, the `{name, arity}` of every generator the module defines, in definition order, a function of several clauses listed once. `defgenerator` expands to a plain public `def`; a head without at least the context parameter is a `CompileError` (a macro's misuse, the `:compile` class of the raise guard).
- **The last parameter is the context**, `%{theme: theme, params: params, assigns: assigns}`: the `%Macaw.Layers.Theme{}` the frame resolved; the values of the frame document's **parameters** as bound at the use site, which replace visualize's board and design variables (macaw#334 §3a, [01-components.md](01-components.md)); and the `assigns` the host gives the Frame when it is mounted, the viewer's in a LiveView, `%{}` by default.
- **A generator must be pure in its arguments and context**: the frame calls it once per distinct `(name, arguments)` within a site's drawing and fixes the context within a render.
- **A generator that raises is a bug and surfaces as one.** Nothing rescues it: the render raises with the generator's own exception, as any host function's would (visualize D-177, the acceptance of #654). Only a wrong-typed **result** is a fault, the frame's to report ([02-document.md](02-document.md)).

### 25.3 The registry {#shapes-generators-registry}

**Registration is by module, from an explicit list.** visualize read `config :visualize, generators:` and the options of each read; `Macaw.Draw` reads no application environment (06 §1.1), and a Macaw registry is explicit and closed by default (macaw_data spec/04 §2): a host lists its generator modules where it registers the Frame's packages ([01-components.md](01-components.md)), and the frame builds the registry once per document change.

`registry(modules)` answers `{:ok, registry}`, each `{name, arity}` by the module that defines it, `name` the generator's atom, or `{:error, faults}`: a module that is not loaded or defines no `__generators__/0` is `{[i], {:not_generators, module}}`, and a `{name, arity}` two modules define is `{[i], {:duplicate, name, arity, other}}`, at the later module's index. visualize raised `ArgumentError` for both.

**A design's name is matched by spelling.** `lookup(registry, name, arity)` answers `{:ok, {atom, module}}` for the generator whose atom's string is `name` at that arity, or `:error`; no atom is made from a design's string. `defines?(registry, name)` is whether any arity is registered. `check(registry, call)` is what the document's validator asks: `:ok`, `{:error, {:undeclared, :generator, name}}` for a name the registry lacks, or `{:error, {:arity, :generator, name, n}}` for one registered at another arity, `n` the arguments given (the context counts one more).

**`call(registry, call, read, context)`** resolves a stored call: each `{:field, f}` argument is given to `read`, a 1-arity function the caller supplies that reads a field of the datum being drawn (`nil` where there is no datum), each literal is passed as it is, the context last, and the generator's result is answered as `{:ok, result}`, or `{:error, reason}` of `check/2`. The result is the caller's to check.

| Function | Contract |
|---|---|
| `generate/1,2` | `{:ok, {:generate, name, args}}` or `{:error, faults}` (§25.1) |
| `registry/1` | `{:ok, registry}` or `{:error, faults}` (§25.3) |
| `lookup/3` | `{:ok, {atom, module}}` or `:error`, by spelling |
| `defines?/2` | whether the name is registered at any arity |
| `check/2` | `:ok` or the undeclared or arity reason |
| `call/4` | `{:ok, result}` or `{:error, reason}`; never rescues the generator |
| `defgenerator/2` (macro) | a public `def` recorded under `__generators__/0` |

```test:shapes-generators-rule
a defgenerator module lists its generators in definition order and a head without a context fails to compile; registry/1 answers a non-generator module and a duplicate name and arity as faults; lookup and check match a string name by spelling, report undeclared and wrong-arity names, and create no atom; call reads field arguments through the reader, passes the context last, and lets a generator's raise through
```

## 26. Cost {#shapes-cost}

Generators run per realization over the points a layer gives them; their cost is stated in reductions, with ms beside them (macaw#334 §9), and [12-performance.md](12-performance.md) pins the absolute bounds:

- **Every curve is linear in its points** (§5.1): ten times the points costs at most eleven times the reductions, for all twelve types.
- **A line or an area over point tuples costs no more than the curve over the same points plus one pass to split runs**: within 1.15× of `Curve.generate/3` alone over 100,000 points.
- **Element generators (`Band`, `Rule`, `XBand`) are linear in their data**, and a scale they map through costs a constant per datum (06 §20).
- **`Text.width/2` costs a grapheme count**, linear in the text's length, and nothing else: no font is read. A width on a resolved measurer costs the measurer's own and a constant: macaw_layers#63's 3 reductions over the estimate's own, and 2 to unwrap its answer. Options are judged once, when a measurer resolves, never per text, so the default path and a host's measurer go through the same seam at the same price.
- **`Polygon.hull/1`** is `O(n log n)`; every other polygon measure is one pass.
- **No generator walks a row through `Macaw.Data.Table.get/2` on a layer's path** (§1.4).

```test:shapes-cost-rule
every curve type is linear in its points within 1.1x per decade of points; a line over 100,000 point tuples is within 1.15x of its curve alone, in reductions with ms beside; band, rule and x-band are linear in their data; text width reads no font
```

## Decisions made in this file {#shapes-decisions}

- **Generators take lists only.** visualize passed every list generator's input through `Visualize.Data.Table.rows/1`; here a source is read into rows by its caller, and a layer hands generators points built from packed columns, never rows through `Table.get/2` (macaw#334 §9, macaw_data#294). Field accessors stay, through `Macaw.Data.Table.get/2`, for code callers only.
- **A coordinate that is not a number is undefined**: it breaks a line or an area like `defined`, and an element generator draws nothing for its datum. visualize let it fail arithmetic, a raise.
- **No second stacking implementation.** `Macaw.Data.Stack`, already ported from `Visualize.Shape.Stack`, is the one stack; the frame stacks with it as spatial work, and its faults reach the caller as values where visualize's facade raised `ArgumentError` (D-267). The shape facade has none, so Draw depends on no data package (macaw_frame#124).
- **No color module in `Macaw.Draw`.** Color, typed colors and color-vision simulation are `macaw_layers`' (spec/04 §1). Fills and interpolator endpoints are literal or typed colors, never CSS strings; the color interpolators answer the opaque 8-bit literals visualize's answer since #1006, and take no text endpoint, which visualize still reads.
- **Runs and parts are public.** `Line.runs_path/2`, `Area.runs_path/2` and `Area.parts/3` are `@doc false` in visualize, called only by its marks; here a layer kind in another namespace calls them, so they are part of the documented contract.
- **A rose's unplaced datum is the empty path**, as visualize's `span/3` now does, so a rose's paths stay index-aligned with its data.
- **Unknown names are faults, not raises:** a curve type, a symbol type, a needle cap and an easing name are read by spelling and refused as values where visualize raised (`CaseClauseError`, `FunctionClauseError`).
- **`Macaw.Draw.Random` threads an explicit state**, `{value, state}` per draw from `new(seed)`, which seeds `:rand.seed_s(:exsss, {s, 2s, 3s})` so a seed draws visualize's values; out-of-range parameters are faults. visualize mutated the process's `:rand` state, which a pure library cannot.
- **Text is measured through macaw_layers' seam, on one resolved measurer** (macaw_layers#59, #63): `Macaw.Draw.Text` holds no width arithmetic, only the estimate's inverse, `capacity/2`, beside it, so a label's fit and the layout can never disagree; the Frame's measurer is resolved once, when the Frame compiles, from its module's `metrics:` option, never configured, and the estimate is measured on the same path as any other measurer; the raster never re-measures text.
- **The color interpolators are macaw_layers'** (macaw_layers#60): `rgb/2`, `hsl/2` and `hsl_long/2` call `Macaw.Layers.Color.interpolate/4` over the endpoints' opaque 8-bit channels and round each answer to them, which keeps visualize's answers exactly; no copy of the blending stays here.
- **No Nx, and no `LineNx`** (owner-coordinator decision). visualize kept Nx optional; here a dense line over packed columns is `Line.runs_path/2` over runs walked from the columns, and the binary canvas writes its f64 records without Nx ([10-rendering.md](10-rendering.md)).
- **Lengths with units refuse as values** (`to_px/1` of a relative unit, `resolve/2` without its measure), and stay separate from `macaw_data`'s UCUM units, which name data, not screen lengths.
- **visualize's `Visualize.SVG.Path` shim is not carried over**; the builder never writes a `style` attribute of its own.
- **Generators:** a stored call's name is a string; the registry is built from an explicit list of modules (no application environment) and refuses as values; the context's `vars` become `params`, the parameters bound at the use site; `call/4` takes a field reader so the library never sees a row's shape. A generator's raise is still not rescued (D-177).
