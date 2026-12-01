# 00 — Overview {#frame-overview}

`macaw_frame` is Macaw's visual component package: every chart, map and diagram on a Macaw page is one component, the **Frame**, and under it lies **`Macaw.Draw`**, a drawing library of pure functions. It carries what visualize is good at into Macaw's model rather than wiring visualize's model into Macaw (the owner's decision of 2026-11-16, macaw#334): a chart is placed, bound and wired like any component, its data are sources and derived sources, and its variables are parameters and state. This file says where the package sits, how it is divided, what it holds in each cut, what it leaves behind and in what order it is built.

| Module | What it is | From visualize |
|---|---|---|
| `Macaw.Draw.*` | the drawing library: scales, ticks, axes, formatting, shapes, curves, layouts, geo, the scene and its render targets; pure functions, no process, no state (§3, 06–10) | `Visualize.Scale`, `Visualize.Ticks`, `Visualize.Axis`, `Visualize.Format`, `Visualize.Shape`, `Visualize.Interpolate`, `Visualize.Ease`, `Visualize.Color`, `Visualize.Polygon`, `Visualize.Random`, `Visualize.Layout`, `Visualize.Geo`, `Visualize.Contour`, `Visualize.IR`, `Visualize.Backend`, `Visualize.Render`, `Visualize.Incremental` |
| `Macaw.Frame` | the Frame component and its contained value (01) | `Visualize.Visual`, `Visualize.Components.Chart` |
| `Macaw.Frame.Document` and the modules of 02–05, 11 | the frame document type, the coordinate models, the layer kinds, data and state, accessibility | `Visualize.Chart` and its modules |
| `Macaw.Frame.Sparkline`, `Macaw.Frame.Legend` | the inline Frame and the shared legend (01) | new |
| `Macaw.Frame.Charts.*`, `Macaw.Frame.Maps.*`, `Macaw.Frame.Diagrams.*` | the catalogs: registered fragments of the frame document type (13) | `Visualize.Chart.Presets`, `Visualize.Components`, `Visualize.Components.Tree` |

Every module table in this specification names, in its last column, the visualize module its implementation copies from, read at visualize's `main` (its origin, 2026-11-15). "new" marks a module with no source there.

## 1. Place in the family {#overview-family}

### 1.1 The layering {#overview-layering}

**Dependencies run one way** (macaw spec/00 goal 6):

```
macaw_base ← macaw_layers ←──────────────┐
     ↑                                    │
     ├──── macaw_units ← macaw_format ←───┴── macaw_draw ←───────┐
     │          ↑                                                │
     └──── macaw_data ←─── macaw_component ←──────────────── macaw_frame
                                  ↑
                                macaw ← macaw_live
```

- **`macaw_frame` depends on `macaw_base`, `macaw_layers`, `macaw_units`, `macaw_format`, `macaw_draw`, `macaw_data` and `macaw_component`, and on nothing else of the family.** `macaw_draw` is the drawing library, `Macaw.Draw.*`, which was this package's namespace until it became a package of its own with every module name unchanged (§3; dco-tek/macaw/macaw#478 step 7). `macaw_base` holds what every Macaw package shares: names (`Macaw.Base.Names`), closed vocabularies (`Macaw.Base.Vocabulary`), faults and their formatter (`Macaw.Base.Fault`), schema versions (`Macaw.Base.Version`), the canonical encoding and its digest (`Macaw.Base.Encoding`) and the optional-callback check (`Macaw.Base.Callback`) (macaw_base spec/01; dco-tek/macaw/macaw#478 step 3). `macaw_layers` and `macaw_data` each stand on it, and `macaw_data` no longer on `macaw_layers`. `macaw_units` holds units as meaning: UCUM codes, their conversions and symbols, and the fixed list of quantities (`Macaw.Units.Unit`, `Macaw.Units.Currency`, `Macaw.Units.Quantity`; macaw_units [spec/01](https://github.com/dcoai/macaw_units/blob/main/spec/01-units.md#units-codes), [§6](https://github.com/dcoai/macaw_units/blob/main/spec/01-units.md#quantities)); `macaw_format` holds presentation: numbers, times, a measure's default and the locale (`Macaw.Format` with its `Locale`, `Time` and `Measure`; macaw_format [spec/01](https://github.com/dcoai/macaw_format/blob/main/spec/01-format.md), [§3](https://github.com/dcoai/macaw_format/blob/main/spec/01-format.md#format-locale)), unit aliases and a quantity's families, unit systems and label (`Macaw.Format.Alias`, `Macaw.Format.Quantity`; macaw_format [spec/02](https://github.com/dcoai/macaw_format/blob/main/spec/02-presentation.md)). Both moved out of `macaw_data` (dco-tek/macaw/macaw#478 steps 4–5, #134), which now stands on `macaw_units`. A fault is a `Macaw.Base.Fault`, worded by `Macaw.Base.Fault.format/2` with the words of the package whose reason it is, layers' own reasons by `Macaw.Layers.Words` (macaw_layers#69). It never depends on `macaw` (the core), `macaw_live` or any adopter (visualize, metresis, Collpa). A Frame compiles, renders in every mode and passes `macaw_component`'s kit with no core and no LiveView process present, as the component contract requires (macaw spec/05 §7).
- **The core and `macaw_live` hold a Frame as they hold any component.** Neither has a case for charts: the core places, binds, fetches and renders the Frame as a cell (macaw spec/06 §3), and `macaw_live` holds its contained value in a generic contained cell (macaw_live spec/02).
- **Phoenix is reached through `macaw_component` alone.** `macaw_draw` depends on `macaw_base`, `macaw_layers`, `macaw_units` and `macaw_format` only, never on `macaw_data`, `macaw_component` or Phoenix, and holds itself to that by its dependencies ([macaw_draw spec/00 §2](https://github.com/dcoai/macaw_draw/blob/main/spec/00-overview.md#draw-dependencies)). Stacking is the Frame's to call (04 §1.13.2), and the Frame turns a delivery's columns into what `Macaw.Draw` takes (04 §1.13.1).
- **Pure Elixir, no native code** (owner, 2026-11-16). The package has no NIF and no native toolchain, and Nx is not a dependency, not even an optional one: the binary canvas writes its records with the binary constructor (macaw_draw spec/07 §10, spec/10 §4.5). The raster target needs a resvg binary on the host, not a package (10 §9).

```test:overview-deps
macaw_frame's mix.exs names macaw_base, macaw_layers, macaw_units, macaw_format, macaw_draw, macaw_data and macaw_component as its only family dependencies, and no module under lib/ references a Macaw.Live, Macaw.Surface, Macaw.State, Macaw.Page or Visualize module; no module is defined under lib/macaw/draw
```

```test:overview-base-names
no file under lib/ or test/ names Macaw.Layers.Names, Macaw.Layers.Vocabulary, Macaw.Layers.Fault, Macaw.Layers.Version, Macaw.Layers.Digest or Macaw.Layers.Callback, nor Macaw.Layers.Document's digest or encoding: they are macaw_base's, Macaw.Base.* and Macaw.Base.Encoding (#132); nor macaw_data's Unit, Quantity or Format, in code, an alias group, a comment or a doc: they are macaw_units' Macaw.Units.* and macaw_format's Macaw.Format.* (#134)
```

```test:overview-no-core
with only macaw_base, macaw_layers, macaw_units, macaw_format, macaw_data and macaw_component loaded, the Frame, the Sparkline and every catalog fragment render in all four modes and pass the component kit with its visual check set
```

### 1.2 What "frame" means {#overview-word}

The package takes the word the family already uses (macaw spec/01 §5): the **frame type** (visualize's "kind" of a frame), the **frame grid** (a design's internal layout), and `macaw_component`'s fixtures "per mark, frame kind, backend and scene" (macaw_component spec/04 §3). A **Frame** is one visual: one component drawing one **frame document** (02), whose `frames` map, laid out by the design's grid, holds one frame or several (a focus plot over its context, say) sharing one text summary and one keyboard reach. "One visual" means one component, not one coordinate system: each **frame** of the document has its own **coordinate model**, how it places its layers (03).

**`Macaw.Draw` is never called "the engine".** `Macaw.Data.Derived.Engine` already holds that word, and the composition runtime is `macaw` and `macaw_live`. The drawing library is "the drawing library" or "`Macaw.Draw`".

```test:overview-vocabulary
no file under spec/ or lib/ calls Macaw.Draw an engine: the spelling gate refuses "engine" within a sentence naming Macaw.Draw or the drawing library
```

### 1.3 Amendments this package makes to the family {#overview-amendments}

The package's specification amends macaw's spec where it touches the core, by its own proposals (macaw#334's deliverables), and names the contract additions it needs from `macaw_component`. Each is listed here so the implementation proposals can be filed against the right repository:

| Where | What |
|---|---|
| macaw spec/00 | the dependency diagram above; the visualize section (visualize's visuals are `macaw_frame`'s Frame, not `Visualize.Macaw.*` in visualize); "Boards are superseded" naming `macaw_frame` and `macaw_live` as what replaces each board part (§6) |
| macaw spec/01 | the vocabulary: **Frame**, **layer**, **layer kind**, **coordinate model**, **`Macaw.Draw`**; "frame grid" and "frame type" as in §1.2; "layer" in a frame document distinguished from a template **layer** by its document type |
| macaw spec/05 | Scene's home: a container placing live components as panes is the core's or `macaw_live`'s (macaw_live spec/01 §8), never `macaw_frame`'s, which specifies only what a Scene draws through `Macaw.Draw` (01 §8); `macaw_frame` among the expected packages |
| macaw spec/14 | the open items this specification leaves (01 and 05's decisions sections) |
| macaw spec/03 | `window` accepting a numeric range and a `:point` box (01 §9, 03 §5) |
| macaw_component spec/01–02 | the contract additions 01 §9 and 05 §9 name, each with its fallback there: qualified parameters of a document parameter, a slot's reducer, the request transition and its transport, an easing clock, carrying across a re-initialization, the device pixel ratio, the reduced-motion preference (`motion:`), the tick callbacks (`tick_interval/1`, `tick/2`, macaw_live spec/02 §2.1), a hook's measured size through `macaw:size` (macaw_live spec/05 §7), observation's transport, and the selection in a cell's fields |

```test:overview-amendments-rule
every row of the amendments table names a section of this specification that states the need, and every contract addition a decisions section names is in the table
```

## 2. Two kinds of composition {#overview-composition}

**This is the line the package is built on, and everything else follows from it** (macaw#334 §2):

- **A page composes components.** A surface places independent things, each owning its region, its role, its budget, its state and its failure isolation. Two charts side by side are two cells; they share nothing but the state sources and the client-bus keys they declare, and one crashing never takes down the other (macaw spec/03, spec/06).
- **A frame composes layers.** Layers share one coordinate system: its scales, its axes, its clipping, its legend, its hit-testing, one drawing and one text summary. A line over a band over a rule in one plot is one Frame of three layers (04).

**A layer is never a component.** It has no region, no budget of its own beyond its slot's, no process, no drawn state of its own and no events of its own: it contributes to the Frame's (04's layer-kind contract). And **a component is never a layer**: a table beside a chart is a cell, never drawn inside the chart's plot. A design that wants a gauge drawn over a line is one Frame of two layers in one coordinate model; a dashboard of a gauge and a line is a surface of two Frames.

Where the line is drawn in each case:

| Wanted | Composed as | Why |
|---|---|---|
| a line with its percentile band and a threshold rule | one Frame, three layers | one x and one y scale, one legend, one summary |
| small multiples of one design by a field | one Frame, a facet model (03) | panels share scales and one legend |
| a focus plot over its overview (focus plus context) | one Frame, two frames of one document placed by its layout grid (02 §4) | each frame its own coordinate model, one summary and one keyboard reach, a domain shared only by adoption (03 §2.5) |
| a chart beside a table, both highlighting a selection | two cells on a surface, the selection a state source | each owns its region, budget and failure |
| a map and a chart sharing a hover | two cells, one `:local` key on the client bus | domain values, never pixels (05 §6) |
| a scene placing a terminal and a chart in its own coordinates | a container (Scene) whose panes are cells | its panes need the core's cell machinery (01 §8) |

```test:overview-layer-not-component
no layer kind module uses Macaw.Component, and the Frame is the only component a frame document's layers render inside; a design of three layers renders one drawing, one summary and one tab stop
```

## 3. One package, two namespaces {#overview-namespaces}

**The package was built holding two namespaces** (macaw#334 §1), and **`Macaw.Draw.*` became the package `macaw_draw`** (dco-tek/macaw/macaw#478 step 7, the owner's decision 7 of 2026-11-30):

| Namespace | Holds | Depends on | Rules |
|---|---|---|---|
| **`Macaw.Draw.*`**, in `macaw_draw` | the drawing library: scales (06), shapes and utilities (07), layouts (08), geo (09), the scene IR and its render targets: SVG, canvas, binary canvas, incremental canvas, raster (10), specified in [macaw_draw's spec](https://github.com/dcoai/macaw_draw/blob/main/spec/README.md) under these numbers | `macaw_base`, `macaw_layers`, `macaw_units`, `macaw_format`; never `macaw_data` or `macaw_component` | pure functions: no process, no ETS, no clock, no randomness but a seeded generator, no I/O but the raster target's port; errors are values |
| **`Macaw.Frame.*`**, here | the components and their contracts: the Frame and its contained value, the Sparkline and the Legend (01); the frame document type (02); coordinate models (03); layer kinds, their registry and kit (04); data and state (05); the Frame's rendering (10); accessibility (11); the catalogs (13) | `macaw_draw`, `macaw_base`, `macaw_layers`, `macaw_units`, `macaw_format`, `macaw_data`, `macaw_component` | components implement `macaw_component`'s contract; documents are `macaw_layers` document types |

- **The split into packages was a rename of nothing.** An app that draws without a component (a chart image on a server, a printout) takes `macaw_draw` alone, and every module name is the one it had here, so a user of `macaw_frame` changes nothing. The catalogs start as `Macaw.Frame.Charts.*`, `Macaw.Frame.Maps.*` and `Macaw.Frame.Diagrams.*` and split out the same way when one needs its own release cadence.
- **`Macaw.Draw` never reaches up.** It holds no component, no slot, no delivery, no event and no state: a scale takes numbers and times, a shape takes points, a renderer takes the scene. The Frame turns a delivery's columns into what `Macaw.Draw` takes (04).
- **Errors are values in both.** Every public function of `Macaw.Draw` is total: it answers every term, a wrong argument type included, with a value, never a clause error (06 §1.2). Every public function that can fail on its input answers `{:ok, _}` or `{:error, faults}`, each fault a `{path, reason}` of `Macaw.Base.Fault`, every one at once, ordered by path; a function raises only as the `!` twin of a value-answering function (macaw spec/00 §4.3). A layer kind, a coordinate model and a component callback may raise as any supplied callback may; the host isolates it by process and nothing in this package catches with `try/rescue`.
- **Names are strings in documents, matched by spelling.** A slot's, a layer's, a scale's, a style's, a variable's and an event's name is a string, and no atom is ever made from one. The library's own vocabularies (layer kinds, coordinate models, merge rules, scale kinds) stay atoms (macaw_layers spec/01 §1–§2).

```test:overview-draw-pure
every public Macaw.Draw function but a ! twin is total over generated terms of any type: over its documented range it answers a value, and over a term of the wrong type in any argument position it answers {:error, faults} with a type fault at that position; it never raises, spawns no process, reads no clock and no application environment, except the raster target's port, which is bounded as 10 says and reads its program from its options
```

```test:overview-names-strings
over generated frame documents whose names are arbitrary strings, validation, composition, compilation and rendering make no atom: the node's atom count is unchanged across them, read outside the test's timing
```

```test:overview-faults-values
every public function of Macaw.Frame and Macaw.Draw that takes a document, a delivery, settings or options answers {:ok, _} or {:error, faults} over generated malformed input, never a raise; ci/raises.exs finds no raise outside its allowlist
```

## 4. The cuts {#overview-cuts}

The work comes in two cuts. **The first cut is copied from visualize along the new seams; the second is new work, specified now so the contracts anticipate it** (macaw#334 §10–§11). A section of this specification that belongs to the second cut says so in its heading.

### 4.1 The first cut {#overview-first-cut}

| Part | Holds | Spec |
|---|---|---|
| **`Macaw.Draw`** | all 13 scales; ticks and axes; number, time and quantity formatting (a domain shown in its unit, D-138; the unit math is `macaw_units`', the number and time writing `macaw_format`'s) | 06 |
| | the 15 shape generators; curves, stack, interpolate, ease; color; text measurement (one estimate, 0.6 × the font size per character, which layout and raster share); polygons; random distributions; lengths with units; the SVG builder; generators (styles and colors a design names and the frame computes at render, D-177) | 07 |
| | the hierarchy (tree, cluster, partition, treemap, pack), force, sankey, chord and hexbin layouts | 08 |
| | projections (five families), clipping, geo path, graticule, tiles, Delaunay, Voronoi, contours, density | 09 |
| | the scene IR; the SVG renderer; motion sheets; the canvas and binary-canvas encoders; the incremental (scrolling) canvas; keyed segments (`Render.Segments`, D-203); the raster target through resvg as a port, with its font configuration | 10 |
| **Frame core** | the Frame and the Sparkline; the contained value; the Frame on a surface | 01 |
| | the frame document type: keys, style grammar, layers, labels, variables and slots, composition, versions and migrations, validation, the map and JSON forms, compilation, functions, presets as registered fragments, inspecting a stack, typed fragments, the theme mode | 02 |
| | the cartesian, polar, geographic and facet models; the layout model over hierarchies and graphs; scale ownership, furniture, clipping, hit-testing | 03 |
| | compile once, tick cheaply; the budget bridge; operations against spatial work; interactions writing state | 05 |
| **Layer kinds** | the sixteen of 04 §4: line, area, band, x_band, rule, percentile_band, symbol, circle, needle, arc, rose, rect, path, text, choose, tiles; the layer-kind contract, registry and kit; gap breaking (visualize's `Board.Rows`, spec/15 §8.5, D-154) as a property of the line, area and percentile_band kinds | 04 |
| **Catalogs** | line, area, stacked area, bar (vertical, horizontal, stacked, grouped), pie and donut, rose, scatter, bubble, heatmap, gauge, radar, percentile band, status timeline, sparkline; tree, treemap, sunburst and icicle, pack, sankey, chord, force graph; the maps: tile basemap, point, hexbin, density, contour and Voronoi layers | 13 |
| **Accessibility** | the text summary assembled from layers' contributions; keyboard reach answered by the frame | 11 |
| **Client side** | the canvas and binary-canvas renderers and the hooks (brush, zoom and pan, crosshair, tooltip, legend toggle, keyboard, resize, sync, announcer), as assets declared through the component contract, each tested in isolation and wired end to end when `macaw_live` exists | 10 |
| **The mark data pipeline, split** | visualize's `chart/transform`: data steps (filter, bin, aggregate, sort, take, window, fold, spectrum, stack, the reducers) are `macaw_data` operations; spatial steps (layouts, projection, pixel binning) stay in the frame, and a stacked layer computes its baselines at draw through `macaw_data`'s `Macaw.Data.Stack`, the family's one stacking implementation | 04, 05 §5 |
| **Test infrastructure, from day one** | SVG goldens; raster goldens with the bundled font; gallery round-trips through composites; the color-positions test; the layer kit's checks; never-raise properties; the benchmark harness behind the gates | 12, 14 |

```test:overview-first-cut-rule
every first-cut item of this table is named by a section of the spec file the table points to, and that section carries at least one test hint
```

### 4.2 The second cut {#overview-second-cut}

| Part | Holds | Spec |
|---|---|---|
| **Diagrams** | each a layout plus node, edge and label kinds plus a text form: first flowchart, sequence, state, class and ER, Gantt, timeline; later mindmap, quadrant, git graph, architecture/C4 | 02 (text forms), 04, 08, 13 |
| **Layouts** | layered DAG with edge routing, sequence lanes, swimlanes, a Gantt time grid, a radial tree | 08 |
| **Chart kinds** | boxplot, violin and density, candlestick/OHLC, error bars, waterfall, funnel, bullet, calendar heatmap, slope and dumbbell, parallel coordinates, ridgeline; their statistics are `macaw_data` operations (macaw_data#309: `first`, `last`, `box`, `density`, `cumulative`, `time_parts`) | 04, 13 |
| **Map layers** | choropleth (regions), routes and flows, marker clustering; vector tiles later | 04, 09, 13 |
| **The shared Legend** | one legend for several Frames, reading the color mapping from the field's declared values, names and colors | 01 §7 |

**The first cut's contracts anticipate the second.** The layer-kind contract (04) already declares node, edge and label roles for the layout model; the frame document type (02) already has a place for text forms; the Legend's reading of the field's declared mapping (01 §7) is fixed now, so a first-cut Frame's legend contribution is the one the shared Legend reads.

```test:overview-second-cut-anticipated
a test layer kind of the second cut's shape (a layout over node and link slots with a text form) registers, validates and renders through the first cut's contracts with no change to them
```

## 5. Prerequisites {#overview-prerequisites}

**Tracked in macaw, all Research when this was written:**

| Issue | What it settles | What here needs it |
|---|---|---|
| macaw#164 | state scopes past `:surface` (`:local` with the client bus, `:page`, `:session`, `:viewer`, `:shared`), links and exports | linked charts, shared hover (05 §6–§7) |
| macaw#165 | pages, cell actions (`navigate`), exports, the page DAG, the print layer | drill, cross-surface reads, printouts (01 §5, 10) |
| macaw#167 | the web plans: CSP, the asset proxy, the client bus, observation | tiles, hooks, generated stylesheets (10) |
| macaw#108 | running sources on pages, pooling across pages | live data, pooled readers (05 §8) |

**Filed with this work:**

| Issue | What it is | What here needs it |
|---|---|---|
| macaw#335 | `macaw_live`'s specification: mounting, contained cells, live data through the DAG's pulses, cross-process edges, the client bus, static hooks, the asset proxy, generated stylesheets | every interactive Frame; the wire budget (12) |
| macaw_data#308 | a static, captured source | printouts and tests fetching frozen data (10) |
| macaw_data#309 | `first`, `last`, `box`, `density`, `cumulative`, `time_parts` | the second cut's chart kinds (04) |

**Settled, with no change needed in `macaw_data`:**
- **The first cut's statistics.** Every `Visualize.Data` function has its Macaw form: a registered operation, `Enum`, or the drawer's ticks (macaw_data spec/04 §5, §6.3). The frame never re-implements one.
- **Graph-shaped data.** A graph is tables bound to slots, never a new data type: a hierarchy is one slot whose rows carry `id` and `parent` roles; a network (force, sankey, chord, and the diagrams) is a `links` slot with `source`, `target` and `value` roles and an optional `nodes` slot. The layer kind declares the slots and roles, and the schema's identity relates them (05 §1.4).

```test:overview-statistics-moved
every statistic a first-cut layer kind or catalog fragment computes is reached through Macaw.Data.Operations or Macaw.Data.Ops by name; no module under lib/macaw/frame defines a quantile, median, mean, bin or aggregate of its own
```

## 6. What is not carried over {#overview-not-carried}

**visualize's board-era mechanisms are replaced, never ported** (macaw#334 §13). Each has a Macaw counterpart, and carrying it over would give the family two of each. visualize keeps them for its own users until its own deprecation path, which is visualize's decision (§7).

| visualize | Module(s) | Replaced by | Specified in |
|---|---|---|---|
| the chart schema, validator, codec and migrations | `Visualize.Chart.Schema`, `Visualize.Chart.Validator`, `Visualize.Chart.Codec`, `Visualize.Chart.Migration` | a `macaw_layers` document type: keys and merge rules, the map and JSON forms, versions and migrations, names as strings, faults with paths, a stacked whole validated as one | 02 |
| the interaction holder | `Visualize.Interaction` | `Macaw.State`: `selection` and `window` are standard state sources, written by the Frame's events and read through bindings | 05 §6–§7 |
| boards | `Visualize.Board`, `Visualize.Board.Codec`, `Visualize.Board.Validator`, `Visualize.Board.Names` | a surface with a grid layout (macaw spec/06 §3); its twelve columns and reflow are `Macaw.Grid`'s | macaw spec/06 |
| board and cell variables, their cascade | `Visualize.Board.vars/2`, `own_vars/1`, `Visualize.Board.Server.Vars` | explicit bindings: a design's variable is a parameter, bound at the use site or to a declared state source; no ambient cascade, so every dependency is an edge of the page DAG | 01 §5.4, 05 §7 |
| the board process, its cells and its turn | `Visualize.Board.Server`, `Visualize.Board.Supervisor`, `Visualize.Board.Cell`, `Visualize.Board.Server.Turn`, `Visualize.Board.Server.Budgets` | `macaw_live`'s generic contained cells around the Frame's contained value; sources run by the page through `Macaw.Data.Monitor` | 01 §3, macaw_live spec/02–03 |
| feeds and the feed monitor | `Visualize.Feed`, `Visualize.Feed.Monitor`, `Visualize.Feed.Combine`, `Visualize.Feed.Window` | Macaw sources (`Macaw.Data.Source`), `Macaw.Data.Monitor`, `Macaw.Data.Window` | macaw_data spec/01 |
| virtual sources | `Visualize.VirtualSource`, `Visualize.VirtualSource.Engine`, `Visualize.VirtualSources` | derived sources (`Macaw.Data.Derived`), on the page DAG | macaw_data spec/02, 05 §5 |
| the binding and its pools | `Visualize.Board.Binding`, `Visualize.Board.required_sources/3` | a cell's slot bindings and their check (`Macaw.Component.Slot.check/3`) | 05 §1 |
| the budget bridge's board side | `Visualize.Board.Budget.feeds/5`, `slots/6` | the host's ceiling and pooling (macaw spec/06 §3.5); the Frame keeps the per-slot derivation as `budget/3` | 05 §2 |
| over budget, as a state | `{:over_budget, rows, ceiling}` of `Visualize.Board.State` | the host's ceiling clamps every slot and reports `reduced_by: :runtime`; a component is never handed more than the ceiling, so no such state exists | 05 §2.4 |
| cell states and their panels | `Visualize.Board.State`, `Visualize.Board.View` | `macaw_component`'s drawn states and their static notice (`Macaw.Component.Drawn`) | 01 §4.3 |
| presets as LiveView function components | `Visualize.Components`, `Visualize.Components.Tree` | registered fragments of the frame document type | 02, 13 |
| atom names | throughout visualize's designs | strings, matched by spelling | 02 |
| sync groups and their bus | `Visualize.Hooks.Sync` (`VisualizeSync`) | declared `:local` keys on the client bus (`window.MacawBus`) | 01 §5.2 |
| drill | `Visualize.Board.drill/3`, the `drill` node | cell actions: `navigate` with params from the event, or `set` | 01 §5.3, macaw spec/06 §5 |
| links between differently named fields | `Visualize.Board.link/2`, `linked/2`, `links` | the surface's `links` (macaw spec/03 §7) | 05 §7 |
| cross-board reads | none in visualize (one board, one process) | exports (macaw spec/03 §5) | 05 §7 |
| the tile proxy | `Visualize.TileProxy`, `Visualize.TileProxy.Plug` | the tile layer kind's `proxy_routes`, served by Macaw's one asset proxy | 10 |
| snapshots and exports | `Visualize.Board.Snapshot`, `Visualize.Board.Export` | printouts as a composition: a surface and its state snapshot in a bundle, a captured static source, a `:socketless` render with the print layer, an output target | 10 |
| the board's LiveView component and its hook | `Visualize.Components.Board`, `Visualize.Hooks.Board` | the surface's render (macaw spec/06 §3.6) and `macaw_live`'s focus, keyboard order and announcer | macaw_live spec/05 |
| the board's announcer and stylesheet server | `Visualize.Hooks.Announcer`, `Visualize.Sheets`, `Visualize.Sheets.Plug` | `macaw_component`'s client module announcer; generated stylesheets (`Macaw.Component.Stylesheet`) served by `macaw_live` | 10, macaw_live spec/06 |
| the observation enable list on a component | `Visualize.Observation.enabled!/1`, the `observe` assign | the Frame's `observes` declaration and the host's observation plan (macaw spec/10 §5); the vocabulary is the same | 01 §2.2 |
| the board's window and zone keys | `window`, `zone` of `%Visualize.Board{}` | the standard `window` state source; the `zone` preference in the context | 05 §6–§7 |
| the board's `stale_after` | `Visualize.Board.State.of/3` | the host's drawn state, from `served.stale` and the source's continuity (macaw_component spec/02 §6) | 01 §4.3 |

```test:overview-not-carried-rule
no module under lib/ is named for or copies a module of the "not carried over" table: a grep of lib/ for Board, Feed, VirtualSource, Interaction, TileProxy, Snapshot and sync-group names finds none, and no function component renders a preset
```

## 7. Out of scope for now {#overview-out-of-scope}

Not needed for Macaw at this time (the owner, 2026-11-16), and not part of this specification:
- **visualize's design builder:** whether it becomes `macaw_edit` or stays in visualize;
- **migrating stored visualize designs and boards** into frame documents and surfaces. Boards are superseded by surfaces as the model, but no migration is specified here; the frame document type's own version line starts at its own version 1 (02);
- **a Macaw examples or gallery app.** The parity gate's scenes come from the frame's own test fixtures (12);
- **visualize's deprecation path:** visualize's own decision. visualize may itself depend on `macaw_frame`.

```test:overview-out-of-scope-rule
no module under lib/ reads a visualize design's map or JSON form, a board, or a board snapshot
```

## 8. Order of work {#overview-order}

**The build runs bottom-up, each step usable and released before the next starts** (macaw spec/00 §5). The implementation proposals are cut along these steps: each step is one proposal or more, and each names the spec files it implements. A step's tests run from its first commit, and the gates of 12 apply from the step that first holds the code they measure.

1. **`Macaw.Draw`.** The drawing library, with no component or document above it:
   - scales, ticks, axes, number, time and quantity formatting — [06-draw-scales.md](https://github.com/dcoai/macaw_draw/blob/main/spec/06-draw-scales.md);
   - shapes, curves, stack, interpolate, ease, color, text measurement, polygons, random, lengths with units, the SVG builder, generators — [07-draw-shapes.md](https://github.com/dcoai/macaw_draw/blob/main/spec/07-draw-shapes.md);
   - the first cut's layouts: hierarchy, treemap, partition, pack, force, sankey, chord, hexbin — [08-draw-layouts.md](https://github.com/dcoai/macaw_draw/blob/main/spec/08-draw-layouts.md);
   - projections, clipping, geo path, graticule, tiles, Delaunay, Voronoi, contours, density — [09-draw-geo.md](https://github.com/dcoai/macaw_draw/blob/main/spec/09-draw-geo.md);
   - the scene IR, the SVG renderer, motion sheets, and the raster target with its fonts — [10-rendering.md](10-rendering.md);
   - the SVG and raster goldens, never-raise properties and the benchmark harness — [14-conformance.md](14-conformance.md), [12-performance.md](12-performance.md).
2. **The frame document type.** The `macaw_layers` document type, with no component yet: the design node, the style grammar, the frame key, layers as data, labels, variables and slots, composition, versions and migrations, validation, the map and JSON forms, compilation, functions, presets as registered fragments, inspecting a stack, typed fragments, the theme mode — [02-document.md](02-document.md); the gallery round-trips and the color-positions test — [14-conformance.md](14-conformance.md). Text forms wait for step 8.
3. **Coordinate models.** Cartesian, polar, geographic, layout and facet: what each owns, furniture, clipping, hit-testing, the window and selection each can write — [03-coordinates.md](03-coordinates.md).
4. **Layer kinds.** The layer-kind contract, the registry, the layer kit; the first cut's kinds and their channels; gap breaking; the mark data pipeline split — [04-layer-kinds.md](04-layer-kinds.md), with the operations-versus-spatial line of [05-data-and-state.md](05-data-and-state.md) §5; the layer kit's checks — [14-conformance.md](14-conformance.md).
5. **The Frame component.** The Frame and the Sparkline, the contained value, the Frame on a surface — [01-components.md](01-components.md); slots, budgets, requests, deliveries and interactions writing state — [05-data-and-state.md](05-data-and-state.md); the text summary and keyboard reach on the server — [11-accessibility.md](11-accessibility.md); compile once, packed columns and the parity gate — [12-performance.md](12-performance.md). The Frame passes `macaw_component`'s kit with the visual check set here, making it the contract's second implementer.
6. **Rendering targets and hooks.** The canvas, binary-canvas and incremental-canvas targets, keyed segments, CSP-safe motion and styles, client hooks declared through the contract, tiles through the proxy, printouts' frame-side part — [10-rendering.md](10-rendering.md); the announcer's and keyboard's client side — [11-accessibility.md](11-accessibility.md); the wire budget — [12-performance.md](12-performance.md). Hooks are tested in isolation here, and wired end to end once `macaw_live` exists (macaw#335).
7. **Catalogs.** The first cut's charts, maps and diagrams of hierarchies and graphs, as registered fragments — [13-catalogs.md](13-catalogs.md), each with its goldens — [14-conformance.md](14-conformance.md).
8. **The second cut.** The diagram layouts — [08-draw-layouts.md](https://github.com/dcoai/macaw_draw/blob/main/spec/08-draw-layouts.md); the second cut's layer kinds and map layers — [04-layer-kinds.md](04-layer-kinds.md), [09-draw-geo.md](https://github.com/dcoai/macaw_draw/blob/main/spec/09-draw-geo.md); text forms — [02-document.md](02-document.md); the shared Legend — [01-components.md](01-components.md) §7; the second cut's catalogs — [13-catalogs.md](13-catalogs.md). It waits on macaw_data#309 for its statistics.

**What each step waits on:** steps 1–4 on nothing beyond the released `macaw_layers`, `macaw_data` and `macaw_component`; step 5 on the contract additions of 01 §9 and 05 §9 for the parts that need them (each part has a stated behavior until then); step 6's end-to-end wiring and wire budget on `macaw_live` (macaw#335) and the web plans (macaw#167); printouts on macaw#165 and macaw_data#308; linked hover and selection on macaw#164.

```test:overview-order-rule
every spec file of this package is named by at least one step of the order of work, and every step names the files it implements
```

## Decisions made in this file {#overview-decisions}

- **The overview's dependency diagram puts `macaw_frame` beside `macaw`, not under it:** both depend on `macaw_component`, and neither on the other, which is goal 6 and macaw#334 §1 read together.
- **`Macaw.Draw` depends on `macaw_layers` and `macaw_data`, never on `macaw_component`** (coordinator's decision), narrower than the package: the primitives read colors and themes from `macaw_layers` and units, formatting and stacking from `macaw_data`, and nothing of components, which is still what lets them split into `macaw_draw` for a non-component consumer (a printout, a Scene) without dragging the component contract along. Since the package split (dco-tek/macaw/macaw#478 steps 3–5, #134) the same narrowing reads `macaw_base`, `macaw_layers`, `macaw_units` and `macaw_format`, and no `macaw_data` at all: units and formatting moved out of it, and stacking is the Frame's to call (07 §8).
- **The frame document type starts its own version line at 1** rather than continuing visualize's schema version: no visualize design or board is migrated (§7), so there is nothing for a continued number to name.
- **The "not carried over" table maps every board-era module,** not only the ten mechanisms the brief lists, so that the implementation proposals can refuse a port by pointing at a row.
</content>
</invoke>
