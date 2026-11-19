# 13 — Catalogs {#frame-catalogs}

A **catalog fragment** is a ready-made frame document, or a ready-made set of layers, registered under a name so a page places a line chart or a sankey diagram without writing one. It is a fragment of the frame document type ([02-document.md](02-document.md)), composed by the kernel's machinery (`ref → local → mask → bind → stack`, [macaw_layers 02](https://github.com/dcoai/macaw_layers/blob/main/spec/02-fragments.md)). Its **parameters** are its free variables, bound at the use site or bound to a state source. Its **slots** are the Frame's data slots, with the roles a surface binds to a source's fields. A catalog fragment holds nothing a document cannot hold, so anything placed from the catalog can be stacked over, masked, inspected and stored like a hand-written design.

This replaces visualize's **presets as LiveView function components** (visualize spec/14 §15, D-64): `Visualize.Components.line_chart/1` and its nine siblings were a preset design plus an *assign mapping* that applied accessor functions to `data` and passed sizes and colors as assigns. Here there are no accessor functions and no assigns. The data reaches the Frame through slots bound to sources, the size is the Frame's measured size, and colors are theme roles. visualize's gallery designs (`Examples.Charts.*`, in its examples app under `examples/lib/examples/charts/`, not its `lib/`) supply what its presets did not cover; the column below names each by its path in the visualize repository.

| Module | What it is | From visualize |
|---|---|---|
| `Macaw.Frame.Catalog` | the catalog-fragment behavior (§1.1), the catalog store (§1.3), use-site checks | `Visualize.Chart.Presets` (`lib/visualize/chart/presets.ex`: `names/0`, `defaults/1`, `design/2`); its assign mapping `sources/2` is not carried over |
| `Macaw.Frame.Charts.Line`, `.Area`, `.StackedArea`, `.Bar`, `.HorizontalBar`, `.StackedBar`, `.GroupedBar`, `.Pie`, `.Rose`, `.Scatter`, `.Bubble`, `.Heatmap`, `.Gauge`, `.Radar`, `.PercentileBand`, `.StatusTimeline`, `.Sparkline` | the first cut's charts (§4) | `Visualize.Chart.Presets` (`lib/visualize/chart/presets.ex`: `line_chart`, `area_chart`, `bar_chart`, `horizontal_bar_chart`, `stacked_bar_chart`, `pie_chart`, `scatter_plot`), `Visualize.Components` (`lib/visualize/components.ex`); the gallery's `examples/lib/examples/charts/stacked_area_chart.ex`, `grouped_bar_chart.ex`, `donut_chart.ex`, `radial_bar_chart.ex`, `bubble_chart.ex`, `heatmap.ex`, `gauge_chart.ex`, `radar_chart.ex`; `Examples.BoardDemo` (`examples/lib/examples/board_demo/latency.ex` and `status.ex`, its latency and status designs) |
| `Macaw.Frame.Charts.Tree`, `.Treemap`, `.Partition`, `.Pack`, `.Sankey`, `.Chord`, `.ForceGraph` | the first cut's hierarchies and graphs (§5) | `Visualize.Chart.Presets` (`lib/visualize/chart/presets.ex`: `tree_diagram`, `treemap_chart`, `sunburst_chart`), `Visualize.Components.Tree` (`lib/visualize/components/tree.ex`); the gallery's `examples/lib/examples/charts/cluster_dendrogram.ex`, `circle_packing.ex`, `sankey_diagram.ex`, `chord_diagram.ex`, `force_graph.ex` |
| `Macaw.Frame.Maps.Map`, `.Tiles`, `.Points`, `.Hexbin`, `.Density`, `.Contour`, `.Voronoi` | the first cut's maps (§6) | the gallery's `examples/lib/examples/charts/marathon.ex` (with `marathon/course.ex` and `marathon/field.ex`), `day_night_gps.ex`, `world_map.ex`, `hexbin_chart.ex`, `contour_plot.ex`, `scatter_plot.ex` (its Voronoi) |
| `Macaw.Frame.Charts.*`, `Macaw.Frame.Maps.*`, `Macaw.Frame.Diagrams.*` (second cut) | fragment contracts (§7) | new |

## 1. What a catalog fragment is {#catalogs-fragment}

### 1.1 The behavior {#catalogs-behavior}

`@behaviour Macaw.Frame.Catalog`. Every callback is pure and answers data, no function and no process.

| Callback | Contract |
|---|---|
| `id() :: String.t()` | the fragment's id in the catalog store, `"<namespace>.<name>"`: `"charts.line"`, `"maps.points"`, `"diagrams.flowchart"` |
| `namespace() :: :charts \| :maps \| :diagrams` | its namespace (§2) |
| `kind() :: :design \| :layers` | `:design` for a whole frame document of one frame (a chart, a map frame, a diagram); `:layers` for layers and the scales, styles and legend they need, landing in a frame they are used in (a map layer) |
| `parameters() :: [{String.t(), Parameter.t()}]` | its parameters in order: each `%{type, default, doc}`, a parameter without a default required at the use site. Types: `:number`, `:integer`, `:boolean`, `:string`, `:text`, `{:enum, [String.t()]}`, `:color` (a theme role or a color term), `:scale_kind`, `:margin` (a margin node), `:url` (a URL given as text, read as `Macaw.Layers.Url` at the use site), `{:list, :number}` and `{:list, :string}`. Each is declared under the fragment's `vars` as the nearest frame document variable type ([02-document.md](02-document.md#document-vars)): a number for `:number` and `:integer`, a text for `:string` and `:text`, a category with its values for an enumeration and a scale kind, and `:term` for the rest, which a placement gives as a literal |
| `slots() :: %{String.t() => Macaw.Component.Slot.t()}` | the data slots it reads and each slot's roles with their requirements ([macaw_component 01 §1.3](https://github.com/dcoai/macaw_component/blob/main/spec/01-contract.md)): what a surface binds |
| `fragment() :: map()` | the fragment itself, string-keyed, its parameters as `Macaw.Layers.Var` holes and its fields as the role names of `slots/0` |
| `fixtures() :: [map()]` | the fixtures its goldens, its gallery round trip and its kit run use: parameter bindings, a static captured delivery per slot ([macaw_data#308](https://github.com/dcoai/macaw_data)), a size and a theme ([14-conformance.md](14-conformance.md)) |
| `doc() :: String.t()` | what it is, for a person and for a builder's library |

`Var.free/1` of `fragment()` is exactly the parameters without defaults plus those with them, each once. A parameter the fragment does not use, or a free variable it does not declare, is a fault the catalog's own test finds (§8). A parameter that decides structure rather than a value (a legend's place, a frame's model, whether a layer draws) reaches the fragment as a choice or a `show` key ([02-document.md](02-document.md#vars-choices)), so a fragment holds no code.

```test:catalogs-behavior-rule
every catalog module declares an id in its namespace, a kind, parameters, slots, a fragment, fixtures and a doc; the fragment holds no function; its free variables are exactly its declared parameters
```

### 1.2 Using a fragment {#catalogs-use}

A page places a Frame whose document is a use site of a catalog fragment ([02-document.md](02-document.md)):

```elixir
%{"ref" => "charts.line",
  "bind" => %{"title" => "CPU", "curve" => "monotone_x", "show_points" => true}}
```

- **Parameters bind at the use site** as variables do ([macaw_layers 02 §5](https://github.com/dcoai/macaw_layers/blob/main/spec/02-fragments.md)), or **to a declared state source** as `{:state, name}`, type-checked by `Surface.validate/3` ([01-components.md](01-components.md)). No ambient value fills a parameter: a board variable's cascade is not carried over, and every dependency is an edge of the page DAG.
- **Slots bind on the surface.** The placement binds each slot to a source and each role to a field ([macaw_component 01 §1.3](https://github.com/dcoai/macaw_component/blob/main/spec/01-contract.md)): `"data" => %{source: "cpu", fields: %{"x" => "timestamp", "y" => "load", "series" => "host"}}`. An optional role left unbound draws without what it adds (a line with no `series` is one line).
- **A fragment reads its slots by their roles.** A fact names a slot's role (`fact("data", "y", :target)`), read from the field the cell binds the role to, as the drawn table's column is; a `many` role named in a step's list option (`stack(fields: ["values"])`) stands for the fields it is bound to, in order; and a layer's leading data steps (those needing no frame) run before its frame is realized, so a scale inferring its domain reads the columns they make (a stack's `y0` and `y1`).
- **Layers stack over it.** A use site may `stack` its own fragments over the catalog's, to add a threshold `rule`, rename a style or replace an axis by its identity `{scale, side}`. That is how a design customizes a catalog chart beyond its parameters.
- **Validation is the document's.** The stacked whole is validated as one ([02-document.md](02-document.md)): an unbound required parameter is `{:unbound, name}` at the use site, a value of the wrong type `{:type, type}` at its binding.

```test:catalogs-use-rule
a use site binds parameters by value or to a typed state source and slots by the surface's bindings; an unbound required parameter and an ill-typed binding are faults at the use site; an optional role left unbound draws without its layer's part; a stacked fragment adds a layer or replaces an axis by its identity
```

### 1.3 The catalog store {#catalogs-store}

`Macaw.Frame.Catalog.store(registry)` presents every catalog module of a Frame module's registry (its `use Macaw.Frame.Component, packages: [...]`) ([04-layer-kinds.md](04-layer-kinds.md#layers-registry)) as a **read-only fragment store** ([macaw_layers 03](https://github.com/dcoai/macaw_layers/blob/main/spec/03-stores.md)): `ref` resolves an id to its `fragment()`, listing answers each id with its `doc`, parameters and slots, and a write is refused. A host layers its own stores over it, so a design library can hold a team's variant of `"charts.line"` under its own id. Two modules declaring one id are `{[:catalog, id], {:named_twice, module, other}}` when the registry is built.

```test:catalogs-store-rule
the catalog store resolves every id of the registry's catalog modules to its fragment, lists each with its doc, parameters and slots, refuses writes, and a duplicate id is a fault at build
```

## 2. The namespaces {#catalogs-namespaces}

| Namespace | Modules | Ids | Holds |
|---|---|---|---|
| charts | `Macaw.Frame.Charts.*` | `charts.<name>` | data charts in cartesian, polar and layout frames, hierarchies and networks included |
| maps | `Macaw.Frame.Maps.*` | `maps.<name>` | a geographic frame (`maps.map`) and the layers placed in one |
| diagrams | `Macaw.Frame.Diagrams.*` | `diagrams.<name>` | the second cut's diagrams: a layout model, node, edge and lane kinds, and a text form (§7.3) |

The three are namespaces of `macaw_frame`'s one package from day one. When one needs its own release cadence it moves to a package of its own (`macaw_frame_maps`) **without renaming a module or an id**: the package lists the same modules, and a host lists the package. This mirrors the drawing library's split into `macaw_draw` ([00-overview.md](00-overview.md)).

```test:catalogs-namespaces-rule
every catalog module lives under its namespace's module prefix with an id of that namespace; the ids are unique across namespaces; moving a namespace's modules to another listed package keeps every id resolving
```

## 3. Conventions every chart shares {#catalogs-conventions}

Unless a fragment's section says otherwise:

| Parameter | Type | Default | Reaches |
|---|---|---|---|
| `title` | `:text` | the chart's kind word | `meta.name`: the accessible name and the `title` label when `show_title` |
| `description` | `:text` | `""` | `meta.description`, before the generated summary ([11-accessibility.md](11-accessibility.md)) |
| `show_title` | `:boolean` | `false` | a frame label at the `title` anchor |
| `legend` | `{:enum, ["auto", "top", "bottom", "left", "right", "none"]}` | `"auto"` | the legend's position, `inside: false`; `auto` is the fragment's own choice; `none` draws none. A cartesian chart's own choice is `top`: a corner or side legend outside the plot sits in that side's margin, which the default margins leave too narrow, while the top row grows its margin ([03-coordinates.md](03-coordinates.md#coords-legend-place)) |
| `margin` | a margin node | the fragment's | the frame's margin |

- **The theme is the context's.** A fragment names no theme. Every color is a theme role (`series_1`…, `good`, `warning`, `bad`, `axis`, `grid`, `background`, `text`) or a parameter of type `:color`, so a theme swap recolors every catalog chart and the kit's `:colors` check holds. visualize's `colors: :category10` assign becomes the theme's series palette.
- **Sizes come from the Frame.** No fragment carries a width or a height. Radii are constants through an `r` scale over `[0, 1]`, and ringed labels use the `ring` range ([03-coordinates.md](03-coordinates.md#coords-polar-ring)).
- **Default margins.** Cartesian `%{top: 20, right: 20, bottom: 30, left: 40}`; polar and layout `0` unless noted.
- **Labels read on their fills.** A label over a filled element is inked `contrast` with a `fit` ([04-layer-kinds.md](04-layer-kinds.md#layers-label-ink)), held to 4.5:1 on the default and the dark theme.
- **Styles are named** with the fragment's id as a prefix where they could collide when stacked (`line.trace`, `pie.slice`), so a use site restyles one by stacking a style of that name.
- **Every chart is keyboard-reachable and summarized** by its layers' contributions; no fragment writes its own summary.

```test:catalogs-conventions-rule
every chart fragment takes title, description, show_title, legend and margin with their defaults; no fragment names a theme, a size or a literal color; every label over a fill reads at 4.5:1 on both built-in themes; restyling by a stacked style of a fragment's style name changes only that style's elements
```

## 4. The first cut's charts {#catalogs-charts}

Each section gives the fragment's own parameters (beyond §3's), its slots and roles, and the document it is. In the slot tables, *opt* marks an optional role and *many* a role taking several fields.

### 4.1 `charts.line` {#catalogs-line}

| Parameter | Type | Default |
|---|---|---|
| `x_scale` | `{:enum, ["time", "linear", "band"]}` | `"time"` |
| `curve` | a curve name | `"linear"` |
| `stroke_width` | `:number` | `2` |
| `show_points` | `:boolean` | `false` |
| `point_radius` | `:number` | `4` |
| `x_label`, `y_label` | `:text` | `nil` (no axis title) |
| `y_zero` | `:boolean` | `false`: `true` makes the `y` domain `[0, auto]` |

Slot `data`: `x` (`time`, `number`, `category`; window), `y` (`number`), `series` (`category`, `text`; opt). Frame: cartesian. Scales: `x` of kind `x_scale` (a `band` with `padding: 0.1`), `y` `linear`, `color` `ordinal` over `series`. Axes: `x` bottom, `y` left. Layers: `line` (`x`, `y`, `series`) styled `line.trace` (`stroke: series_1` when there is no series, `stroke_width`, `curve`); with `show_points`, a `circle` over the same channels with `radius: point_radius`, styled `line.point` (`fill` its series' paint). Legend: on `color`, `top` outside, `min_entries: 2`, so one series draws none. Labels: `x_label` at the `x` axis title, `y_label` at `y`'s. The `x_scale` must match the bound field's type: a `time` scale over a `number` field is `{:scale_type, "x", :number}` at the binding.

```test:catalogs-line-rule
charts.line draws one line per series through the x scale its parameter names, with points on demand, a legend only from two series, axis titles when given, and refuses an x scale that doesn't match the bound field's type; with a single series and no bound series role it matches visualize's line_chart preset's marks
```

### 4.2 `charts.area` {#catalogs-area}

Parameters: `x_scale`, `curve`, `stroke_width` and `x_label`, `y_label` as `charts.line`, plus `fill_opacity` (`:number`, `0.3`). Slot `data` as `charts.line`. Scales as `charts.line` with `y` `[0, auto]`. Layers: `area` (`x`, `y`, `series`) styled `area.fill` (`fill` the series' paint at `fill_opacity`, `curve`), then `line` over the same channels styled `area.edge` (`stroke_width`, `curve`). Gap breaking breaks both together. Legend as `charts.line`.

```test:catalogs-area-rule
charts.area draws a filled area to the clamped zero baseline under its edge line per series, both broken at the same gaps
```

### 4.3 `charts.stacked_area` {#catalogs-stacked-area}

| Parameter | Type | Default |
|---|---|---|
| `offset` | `{:enum, ["none", "expand", "silhouette", "wiggle"]}` | `"none"` (`silhouette` or `wiggle` is a streamgraph) |
| `order` | `{:enum, ["none", "ascending", "descending", "inside_out", "reverse", "appearance"]}` | `"none"` |
| `curve` | a curve name | `"monotone_x"` |
| `opacity` | `:number` | `0.8` |

Slot `data`: `x` (`time`, `number`; window), `values` (`number`; many: the series, one field each). Scales: `x` `linear` or `time` by the bound field, `y` `linear` `[0, auto]` with `nice`, `color` `ordinal` over the bound `values` fields in order. Axes: `x` bottom, `y` left (no `y` axis under `expand`'s fractions unless a `y_label` is given; ticks as percent). Layer: `area` over `stack(fields: <values>, order, offset)` (`macaw_data`'s `stack`), channels `x`, `y: "y1"`, `y0: "y0"`, `series: "key"`, styled `stacked_area.layer` (`opacity`, `curve`, `fill` by `key`). Legend: `top` outside. Summary: "stacked area chart", or "streamgraph" under `silhouette` or `wiggle`.

```test:catalogs-stacked-area-rule
charts.stacked_area stacks its many values role with macaw_data's stack and draws one area per key between y0 and y1; offset and order reach the step; under wiggle or silhouette its summary is a streamgraph
```

### 4.4 Bars: `charts.bar`, `charts.horizontal_bar`, `charts.stacked_bar`, `charts.grouped_bar` {#catalogs-bars}

Shared parameters: `padding` (`:number`, `0.1`; `0.2` for grouped), `corner_radius` (`:number`, `0`), `label_values` (`:boolean`, `false`: an inline label of the value past the bar's end, at the `y1` or `x1` edge anchor, its text empty when off so nothing draws), `value_format` (`:string`, `nil`: the value axis's tick format, derived when `nil`).

| Fragment | Slot `data` roles | Scales | Layer |
|---|---|---|---|
| `charts.bar` | `category` (`category`, `text`), `value` (`number`) | `x` `band` (`padding`); `y` `linear` `[0, auto]`, `nice` | `rect` `x0: category, x1: category, y0: 0, y1: value`, styled `bar.bar` (`fill: series_1`) |
| `charts.horizontal_bar` | as `charts.bar` | `x` `linear` `[0, auto]`, `nice`; `y` `band` (`padding`), reading top to bottom | `rect` `x0: 0, x1: value, y0: category, y1: category`; margin left `100` |
| `charts.stacked_bar` | `category`, `values` (`number`; many) | `x` `band`; `y` `linear` `[0, auto]`; `color` `ordinal` over the `values` fields | `rect` over `stack(fields: <values>)`, `x0: category, x1: category, y0: "y0", y1: "y1"`, `fill` by `key` |
| `charts.grouped_bar` | `category`, `series` (`category`, `text`), `value` (`number`) | `x` `band` (`padding: 0.2`); `x_offset` `band` (`padding: 0.05`) over `series`; `y` `linear` `[0, auto]`, `nice`; `color` `ordinal` over `series` | `rect` `x0: category, x1: category, y0: 0, y1: value`, `offset: %{"x" => series}`, `fill` by `series` |

Axes: the category axis on its side (`bottom`, or `left` for horizontal), the value axis on the other with `ticks: 5` and `grid: true` for stacked and grouped. Legend: on `color`, `top` outside, for stacked and grouped. Summary: "bar chart", "stacked bar chart", "grouped bar chart". A `charts.bar` whose `value` reads a negative number draws its bar down from zero, the domain `[0, auto]` taking the minimum when it is below zero (`[min, max]` when the maximum is not positive, visualize spec/14 §15.3).

```test:catalogs-bars-rule
the four bar fragments draw their rects from the stated channels, scales and steps; horizontal categories read top to bottom; stacked bars stack the many role with macaw_data's stack; grouped bars place each series inside its category by the offset band; value labels sit past each bar's end; with visualize's fixtures, bar, horizontal and stacked bars match the presets' rect geometry
```

### 4.5 `charts.pie`: pie and donut {#catalogs-pie}

| Parameter | Type | Default |
|---|---|---|
| `inner` | `:number` in `[0, 1)` | `0`: a pie; `0.6` is the gallery's donut |
| `pad_angle` | `:number` (radians) | `0.02` |
| `show_labels` | `:boolean` | `true` when a `label` role is bound |
| `center_text` | `:text` | `nil`: a donut's center label, two lines allowed |

Slot `data`: `value` (`number`), `label` (`category`, `text`; opt). Frame: polar, margin `10` on every side (the preset's `R − 10`). Scales: `r` `linear` `[0, 1]` over `[0, R − 10]` (the preset's outer radius); `color` `ordinal` over `label` (or the row's position when unbound). Layer: `arc` `value: value, inner: inner, outer: 1`, `pad_angle`, styled `pie.slice` (`fill` by `label`, `stroke: background`, `stroke_width: 2`); with `show_labels`, label `{label}`, anchor `middle`, `fit: hide`, styled `pie.label` (`fill: contrast`). With `center_text`, a frame label at `center` in `pie.total` (`font_size: 22`, bold). Legend: `"auto"` is `top` outside for a donut (`inner > 0`, a side's margin too narrow for it) and none for a pie. Summary: "pie chart", or "donut chart" when `inner > 0`.

```test:catalogs-pie-rule
charts.pie lays a pie over its values with the pad angle, a ring from inner to the outer radius, contrast labels hidden when they don't fit, a center text in a donut, and names a pie or a donut by inner; a slice of zero value draws nothing and labels nothing
```

### 4.6 `charts.rose` {#catalogs-rose}

| Parameter | Type | Default |
|---|---|---|
| `inner` | `:number` in `[0, 1)` | `0.2` |
| `pad_angle` | `:number` | `0.1` |
| `label_dr` | `:number` | `12` |
| `color_by` | `{:enum, ["value", "category"]}` | `"value"` |
| `center_text` | `:text` | `nil` |

Slot `data`: `category` (`category`, `text`), `value` (`number`). Frame: polar, margin `0`. Scales: `angle` `band` over `category` (a full turn, so the ring closes); `r` `linear` over `[0, auto]` with range `%{ring: inner}` ([03-coordinates.md](03-coordinates.md#coords-polar-ring)); `color` `sequential` over `value` (`[0, auto]`), or `ordinal` over `category`. Layer: `rose` `angle: category, value: value`, `width: 1`, `pad_angle`, styled `rose.petal` (`fill` by `color_by`, `stroke: background`, `stroke_width: 1`), label `{category}` at `outward` with `dr: label_dr`, `rotate: radial`. Legend: on `color` when `color_by` is `category`. Summary: "rose chart".

```test:catalogs-rose-rule
charts.rose draws one petal per category around a full turn out to its value, colored by value or category, with radial outward labels that stay inside the plot by the ring rule
```

### 4.7 `charts.scatter` and 4.8 `charts.bubble` {#catalogs-scatter}

`charts.scatter` parameters: `radius` (`:number`, `5`), `opacity` (`:number`, `0.7`), `x_scale` (`{:enum, ["linear", "time"]}`, `"linear"`: by the bound field, as `charts.line`'s), `x_label`, `y_label`. Slot `data`: `x` (`number`, `time`), `y` (`number`), `series` (`category`, `text`; opt), `label` (`text`; opt). Scales: `x` and `y` `linear` (or `time` by the field), `nice`; `color` `ordinal` over `series`. Layer: `circle` `x, y, series`, `radius`, styled `scatter.point` (`fill` the series' paint, `opacity`). Legend: `top` outside, `min_entries: 2`. Summary: "scatter plot".

`charts.bubble` adds slot role `size` (`number`) and parameters `max_radius` (`:number`, `30`) and `label_points` (`:boolean`, `false`). Scales add `size` `sqrt` over `[0, auto]` to `[0, max_radius]`. Layers: `circle` with `value: size`, drawn largest first (a `sort` step on `size`, descending, so small bubbles stay visible), styled `bubble.bubble` (`fill_opacity: 0.6`, `stroke: background`); with `label_points`, a `text` layer at the same positions with `{label}` anchored `middle`, `fit: hide` against the bubble. Summary: "bubble chart".

```test:catalogs-scatter-rule
charts.scatter draws a circle per row colored by series; charts.bubble sizes each circle through a sqrt size scale, draws the largest first and labels points that fit; their summaries name a scatter plot and a bubble chart
```

### 4.9 `charts.heatmap` {#catalogs-heatmap}

| Parameter | Type | Default |
|---|---|---|
| `scheme` | `{:enum, ["sequential", "diverging"]}` | `"sequential"` |
| `legend_title` | `:text` | `""` |
| `gap` | `:number` | `1` (the cell outline, in the background color) |
| `x_scale` | `{:enum, ["band", "linear"]}` | `"band"`: `linear` reads `x` to `x_end` |

Slot `data`: `x` (`category`, or `number` with `x_end`), `x_end` (`number`; opt: the cell's right edge when `x` is continuous), `y` (`category`, `text`), `value` (`number`). Scales: `x` `band` over `x` (or `linear` with `x_end`); `y` `band`; `color` `sequential` (or `diverging`) over `[0, auto]` (`[auto, auto]` diverging). Axes: `x` bottom (`ticks: 6` when continuous), `y` left. Layer: `rect` `x0: x, x1: x_end or x, y0: y, y1: y, value: value`, styled `heatmap.cell` (`stroke: background`, `stroke_width: gap`). Legend: `top` outside with `legend_title`. Summary: "heatmap".

```test:catalogs-heatmap-rule
charts.heatmap draws a cell per row colored through the sequential or diverging scale, over band or continuous x, with its legend titled on top
```

### 4.10 `charts.gauge` {#catalogs-gauge}

| Parameter | Type | Default |
|---|---|---|
| `min`, `max` | `:number` | `0`, `100` |
| `start`, `sweep` | `:number` (degrees) | `−120`, `240` |
| `warning_at`, `bad_at` | `:number` | `60`, `85` (the zones' boundaries, in the reading's units) |
| `polarity` | `{:enum, ["higher_is_better", "lower_is_better"]}` | `"lower_is_better"` (higher readings are worse) |
| `unit` | `:string` | `""` (or the slot's measure, when the field declares one) |
| `ticks` | `:integer` | `5` |

Slot `data`: `value` (`number`). Frame: polar, margin `20` on every side. Scales: `angle` `linear` `[min, max]` with `start` and `sweep`; `r` `linear` `[0, 1]`; `color` `threshold` over `[warning_at, bad_at]` with range `{:ramp, "status"}` and `polarity`. Axes: `angle` at `radius: 0.85`, `ticks`, `unit`, styled `gauge.dial`. Layers, in order (the gallery's *Gauge*, `Examples.Charts.GaugeChart`): the **zones**, three `rect`s from `min` to `warning_at`, `warning_at` to `bad_at` and `bad_at` to `max` at radii `0.7`–`0.85`, filled by their status role at `opacity: 0.35` and each marked by its role's glyph (the glyph written as the zone's own label at its middle, `●`, `▲`, `✕`: a constant table holds no column to place a `symbol` at), so the zones read in grayscale; the **fill**, a `rect` from `min` to `value` at `0.55`–`0.68` in `series_1` at `0.8`; the **needle** over `take(n: 1)` of the slot (its newest row) at `y: 0.8`, `width: 8`, `tail: 14`, `hub: 7`, `fill: text`, labeled `{value}{unit}` at `dr: 30` in `gauge.reading` (`font_size: 20`, bold). The zones come from the parameters as a constant table (the fragment's own `zones` rows), not a slot. Summary: "gauge", its reading and its zone.

```test:catalogs-gauge-rule
charts.gauge draws three status zones with their glyphs, a fill to the reading and a needle at the newest row over the sweep, labels the reading with its unit, reverses the zone colors with polarity, and its summary names a gauge with the reading and its zone
```

### 4.11 `charts.radar` {#catalogs-radar}

Parameters: `max` (`:number`, `nil`: the `r` domain `[0, auto]`, else `[0, max]`), `fill_opacity` (`:number`, `0.3`), `stroke_width` (`:number`, `2`). Slot `data`: `axis` (`category`, `text`: the spoke), `value` (`number`), `series` (`category`, `text`; opt). Frame: polar, margin `20` on every side, plus the legend's. Scales: `angle` `band` over `axis` (full turn); `r` `linear` `[0, auto]` or `[0, max]`; `color` `ordinal` over `series`. Axes: `angle` with `grid: true` (a spoke per axis), styled `radar.spoke` (`font_size: 11`); `r` on `top` with `ticks: 5` and `grid: true` (rings). Layers: `area` `x: axis, y: value, series`, styled `radar.volume` (`fill_opacity`, `stroke: none`); `line` over the same, styled `radar.edge` (`stroke_width`). Both close over the full categorical turn, as chords, by the polar model ([03-coordinates.md](03-coordinates.md#coords-polar-bend)). Legend: `top` outside. Summary: "radar chart".

```test:catalogs-radar-rule
charts.radar draws each series as a closed polygon of chords over the spokes with its translucent volume beneath, rings and spokes as its grid, and its summary names a radar chart
```

### 4.12 `charts.percentile_band` {#catalogs-percentile-band}

Parameters: `target` (`:number`, `nil`: a dashed `bad` rule at that reading when given), `polarity` (as the gauge's, `"lower_is_better"`), `show_median_points` (`:boolean`, `false`). Slot `data`: `x` (`time`; window), `median`, `p25`, `p75`, `p5`, `p95` (`number`; the four bands opt). Scales: `x` `time`; `y` `linear` `[0, auto]`, `nice`; with `target`, `color` `threshold` over `[target]`, range `{:ramp, "status"}`, `polarity`. Axes: `x` bottom; `y` left, `ticks: 4`, `grid: true`, its `measure` the `median` field's when the schema declares one. Layers: `percentile_band` `x, median, inner_lo: p25, inner_hi: p75, outer_lo: p5, outer_hi: p95` (gap-broken); with `target`, a `rule` at `y: target`, styled `[bad, dashed]`; with `show_median_points`, a `circle` at `x, median`, `radius: 2.5`, colored by the threshold scale so each point says which side of the target it is on. Legend: on `color` when a target is given, `top` outside. Summary: "percentile band chart".

```test:catalogs-percentile-band-rule
charts.percentile_band draws the outer and inner bands and the median, breaks them at gaps, draws the target rule when given and colors median points by the target's side under the polarity
```

### 4.13 `charts.status_timeline` {#catalogs-status-timeline}

Parameters: `band_height` (`:number`, `14`), `brush` (`:boolean`, `true`: the frame's brush on `x`, writing `window`), `legend_title` (`:text`, `"State"`). Slot `data`: `entity` (`category`, `text`: the row, a service), `from` (`time`; window), `to` (`time`), `state` (`category`: a field whose schema declares `values` and `status`). Margin `%{top: 8, right: 16, bottom: 26, left: 40}`. Scales: `x` `time`; `y` `band` over `entity`, `padding: 0.25`, reading top to bottom; `color` `ordinal` whose domain is the `state` field's declared values and whose range is `:auto`, the field's declared colors (01 §7): each state's entry color, else its `status` role's, so the legend lists every state, present or not, every theme draws each meaning in its tones (the gallery's board demo, `Examples.BoardDemo`), and a shared Legend over the field (§7.4) shows the colors the timeline draws. Axes: `x` bottom, `y` left. Layer: `band` `x0: from, x1: to, y: entity`, `height: band_height`, styled `status.stretch` (`fill` by `state`), tooltip `entity`, `state`. Legend: `top` outside, `legend_title`, entries labeled by the states' declared names. A `state` field whose schema declares no `values` is `{:requires, "state", :values}` at the binding. Summary: "timeline", each entity's current state.

```test:catalogs-status-timeline-rule
charts.status_timeline draws a stretch per row at its entity colored by its state's declared role, lists every declared state in its legend by name, brushes x into the window, and refuses a state field without declared values at the binding
```

### 4.14 `charts.sparkline` {#catalogs-sparkline}

The Sparkline component's document ([01-components.md](01-components.md)). Parameters: `x_scale` (`{:enum, ["time", "linear"]}`, `"time"`, as `charts.line`'s), `fill` (`:boolean`, `false`: an area under the line), `stroke_width` (`:number`, `1.5`), `last_point` (`:boolean`, `true`: a dot at the newest reading), `band` (`:boolean`, `false`: a `rule` at the slot's declared target when the field has one). Slot `data`: `x` (`time`, `number`; window), `y` (`number`). Frame: cartesian, margin `%{top: 2, right: 3, bottom: 2, left: 1}`, no axes, no legend, no labels. Scales: `x` of kind `x_scale`, `y` `linear` (auto). Layers: optionally `area` (`fill_opacity: 0.2`), `line` styled `sparkline.trace` (`stroke: series_1`, `stroke_width`), optionally `circle` over `take(n: 1)` (`radius: 2`). Gap-broken like any line. Its accessible name is the bound field's label and its summary its first, last, least and greatest readings.

```test:catalogs-sparkline-rule
charts.sparkline draws a furnitureless line with an optional area, a dot at the newest reading and a target rule, breaks at gaps, and its summary gives the first, last, least and greatest readings under the field's label
```

## 5. The first cut's hierarchies and graphs {#catalogs-layouts}

Each is a **layout** frame ([03-coordinates.md](03-coordinates.md#coords-layout)), margin `0` unless noted. Its layers read the layout's outputs. A hierarchy's slot `nodes` has roles `id` (identity), `parent` (`nil` or `""` for the root), `label` (`text`; opt) and `value` (`number`; opt: counted leaves when unbound). A network's slot `links` has `source`, `target` and `value` (`number`; opt for force), and an optional slot `nodes` with `id`, `label` and `group` (all opt but `id`). The layout colors by `branch`, the root's child a node descends from ([04-layer-kinds.md](04-layer-kinds.md#layers-pipeline-spatial)), through `color` `ordinal` over the branches, the root drawn in the theme's `grid`.

### 5.1 `charts.tree` {#catalogs-tree}

Parameters: `orientation` (`{:enum, ["horizontal", "vertical"]}`, `"horizontal"`), `layout` (`{:enum, ["tree", "cluster"]}`, `"tree"`: `cluster` is a dendrogram), `link` (`{:enum, ["curve", "elbow", "line"]}`, `"curve"`), `node_radius` (`:number`, `6`). Margin `%{top: 20, right: 120, bottom: 20, left: 120}`. Layout: `layout` over `nodes` with `orientation` and `link`, `size` the plot (swapped for horizontal). Layers: `path` over `links`, styled `tree.link` (`fill: none`, `stroke: axis`, `stroke_width: 1.5`); `circle` over `nodes` (`x`, `y` swapped for horizontal), `radius: node_radius`, styled `tree.node` (`fill: background`, `stroke: series_1`, `stroke_width: 2`; an internal node, `height > 0`, filled `series_1` by a style chosen by data), labeled `{label}` at `right` for a leaf and `left` for an internal node (`start`/`end` for vertical). Summary: "tree diagram" or "dendrogram", nodes, links and depth.

```test:catalogs-tree-rule
charts.tree lays out a tree or a cluster in either orientation with curved, elbow or straight links, fills internal nodes, labels leaves outward, and with visualize's fixture matches the tree_diagram preset's paths and circles
```

### 5.2 `charts.treemap` {#catalogs-treemap}

Parameters: `tile` (`{:enum, ["squarify", "binary", "slice", "dice", "slice_dice"]}`, `"squarify"`), `padding` (`:number`, `2`). Layout: `treemap` over `nodes`, `field: value`, `padding`, `tile`. Layer: `rect` over the `nodes` output after `filter(field: "height", test: "eq", value: 0)` (the leaves), `x0, y0, x1, y1`, styled `treemap.cell` (`fill` by `branch`, `stroke: background`, `stroke_width: 1`), labeled `{label}` at `middle`, `fit: truncate`, `fill: contrast`. Summary: "treemap".

```test:catalogs-treemap-rule
charts.treemap tiles the leaves by value with padding and the tile method, colors each by its branch, truncates contrast labels to their cells and draws none on a cell shorter than the font
```

### 5.3 `charts.partition`: sunburst and icicle {#catalogs-partition}

Parameter: `shape` (`{:enum, ["sunburst", "icicle"]}`, `"sunburst"`). Layout: `partition` over `nodes`, `field: value`; for a sunburst `size: [2π, 1]` (angles, and depth over `r`'s `[0, 1]`). Rows kept: `filter(depth > 0)` and `filter(value > 0)`. **Sunburst**: frame polar; `r` `linear` `[0, 1]` over `[0, R]`; layer `arc` with `start: "x0", end: "x1", inner: "y0", outer: "y1"` (raw radians: no `angle` scale), styled `partition.arc` (`fill` by `branch`, `stroke: background`, `stroke_width: 1`), labeled `{label}` at `middle`, `fit: truncate`, `contrast`. **Icicle**: a cartesian frame over the unit square (`x` `[0, 1]`, `y` `[1, 0]`), the partition step's `size` `[1, 1]`, so `shape` chooses the frame's model and the step's size and the rest is shared; layer `rect` `x0, y0, x1, y1`, same style and label. Summary: "sunburst" or "icicle".

```test:catalogs-partition-rule
charts.partition draws a sunburst of arcs on the partition's own angles and radii or an icicle of rects, below the root and only positive values, with truncated contrast labels; the sunburst matches the sunburst_chart preset's arcs on visualize's fixture
```

### 5.4 `charts.pack` {#catalogs-pack}

Parameter: `padding` (`:number`, `3`). Layout: `pack` over `nodes`, `field: value`, `padding`. Layers: `circle` over internal nodes (`filter(height > 0)`), `value: "r"`, styled `pack.group` (`fill: grid`, `fill_opacity: 0.3`, `stroke: axis`, `stroke_width: 1`); `circle` over leaves (`filter(height == 0)`), styled `pack.leaf` (`fill` by `branch`, `stroke: background`), labeled `{label}` at `middle`, `fit: hide`, `contrast`. Summary: "circle packing".

```test:catalogs-pack-rule
charts.pack draws translucent group circles and branch-colored leaves with labels hidden where they don't fit
```

### 5.5 `charts.sankey` {#catalogs-sankey}

Parameters: `node_padding` (`:number`, `8`), `ribbon_opacity` (`:number`, `0.4`). Margin `%{top: 25, right: 90, bottom: 25, left: 60}`. Layout: `sankey` over `links` (and `nodes` when bound), `padding: node_padding`, node width `24`. Layers: `path` over the `links` output, styled `sankey.ribbon` (`fill` by `source`, `fill_opacity: ribbon_opacity`, `stroke: none`); `rect` over the `nodes` output, `x0, y0, x1, y1`, styled `sankey.node` (`fill` by `id`, `stroke: text`, `stroke_width: 0.5`), labeled `{label}` (else `{id}`) at `x1` for a node in the left half and `x0` in the right half. Summary: "Sankey diagram", nodes, flows and total value.

```test:catalogs-sankey-rule
charts.sankey draws ribbons colored by their source under node rects, labels each node outside its rect toward the nearer edge, and names a Sankey diagram with its counts and total
```

### 5.6 `charts.chord` {#catalogs-chord}

Parameters: `pad_angle` (`:number`, `0.05`), `ribbon_opacity` (`:number`, `0.7`), `label_dr` (`:number`, `8`). Frame: polar, margin `0`, so the group arcs' `r` channels and their outward labels read the polar model. Scales: `r` `linear` `[0, 1]` with range `ring` ([03-coordinates.md](03-coordinates.md#coords-polar-ring)), whose resolved outer radius is the chord's `R` (passed as the step's `size`). Layout: `chord` over `links`, `fields: [source, target]`, `field: value`, `padding: pad_angle`. Layers: `arc` over the `groups` output with `start: "start_angle", end: "end_angle"`, `inner: 0.9`, `outer: 1`, styled `chord.group` (`fill` by `id`, `stroke: background`), labeled `{label}` (else `{id}`) at `outward`, `dr: label_dr`, `rotate: radial`; `path` over the `chords` output, styled `chord.ribbon` (`fill` by `source`, `fill_opacity: ribbon_opacity`, `stroke: background`, `stroke_width: 0.5`). The ribbons end on the groups' inner radius at the groups' angles, about the one center. Summary: "chord diagram".

```test:catalogs-chord-rule
charts.chord draws group arcs on the ring and ribbons ending on its inner edge at the groups' angles about one center, labels groups outward inside the plot by the ring rule, and names a chord diagram
```

### 5.7 `charts.force_graph` {#catalogs-force-graph}

Parameters: `strength` (`:number`, `−400`), `distance` (`:number`, `60`), `node_radius` (`:number`, `10`), `alpha` (`:number`, `0.3`), `ticks` (`:integer`, `3`), `show_labels` (`:boolean`, `true`). Layout: `force` over `links` (and `nodes` when bound) with `strength`, `distance`, `alpha` and `ticks`; warm in a live Frame, cold in a printout ([03-coordinates.md](03-coordinates.md#coords-layout-run)). Layers: `path` over the `links` output, styled `force.link` (`fill: none`, `stroke: axis`, `stroke_opacity: 0.6`, `stroke_width: 1.5`); `circle` over the `nodes` output, `radius: node_radius`, styled `force.node` (`fill` by `group`, `stroke: background`, `stroke_width: 2`), labeled `{label}` (else `{id}`) at `middle`, `fit: hide`, `contrast`, font size `10`, bold. Summary: "network graph", nodes and links.

```test:catalogs-force-graph-rule
charts.force_graph runs one force layout per realization shared by links and nodes, warm across deliveries and cold in a printout, with links ending at their nodes and contrast labels hidden where they don't fit
```

## 6. The first cut's maps {#catalogs-maps}

A map is `maps.map`, a geographic frame, with **map layers** (`:layers` fragments) stacked into it: each a use site in the map's site's `stack` (`%{"ref" => "maps.map", "stack" => [%{"ref" => "maps.points", "bind" => …}]}`), its parameters bound there and those not given at their defaults, so two layers never share a variable. A frame has one legend: of two stacked layers bringing one, the later's is drawn. A map has no legend of its own, so of §3's parameters it takes `title`, `description`, `show_title` and `margin`. A map layer reads its own slot. Its positions come from a `projection` step over the slot's `longitude` and `latitude` roles (two `number` fields; a `:point` field read as its two coordinates waits for the projection step to read one), or a geometry role. Map layers name their styles, their layers' ids and their color scales with their id as prefix (`points.color`, read through the layer's `scales: %{"color" => "points.color"}`), so two point layers in one map keep their own colors; a size scale, which a layer cannot rename, is the frame's `size`.

### 6.1 `maps.map` {#catalogs-map}

| Parameter | Type | Default |
|---|---|---|
| `projection` | `{:enum, [the projection types of Macaw.Draw.Geo.Projection]}` | `"mercator"` |
| `rotate` | a list of numbers | `[0, 0, 0]` |
| `fit` | `:string` (a slot name) | `nil`: fit to that slot's points |
| `fit_padding` | `:number` | `16` |
| `min_span` | `:number` (meters) | `500` |
| `clip` | `:boolean` | `true` |
| `pan` | `:boolean` | `true`: pan and zoom, writing the box window over a `:point` window field |

Frame: geographic, margin `0`, `clip`, the `projection` with `rotate`, and `fit: %{data: fit, padding: fit_padding, min_span}` when `fit` is given ([03-coordinates.md](03-coordinates.md#coords-geographic-fit)). It draws nothing of its own; a background of `surface` when no tiles layer is stacked. Summary: "map", its box.

```test:catalogs-map-rule
maps.map is a clipped geographic frame of its projection, fitted with padding and a minimum span to the named slot, panning into the box window, and draws nothing until layers are stacked
```

### 6.2 `maps.tiles`: the tile basemap {#catalogs-tiles}

Parameters: `url` (`:url`, **required**: the provider's template, given as text and read as a URL the host's policy judges), `attribution` (`:text`, **required**), `subdomains` (a list of strings, `["a", "b", "c"]`), `max_zoom` (`:integer`, `19`). Slots: none. Layer: `tiles` with those keys ([04-layer-kinds.md](04-layer-kinds.md#layers-tiles)), beneath every other layer, through the proxy route it declares. The provider and its usage policy are the host's: the fragment has no default URL, so a page that places one has chosen a provider. Stacked into a `maps.map` whose projection is not tile-aligned, it is refused at the layer.

```test:catalogs-tiles-rule
maps.tiles requires a url and an attribution, declares its proxy route, draws beneath every other stacked layer with the attribution, and is refused in a map whose projection isn't tile-aligned
```

### 6.3 `maps.points` {#catalogs-points}

Parameters: `radius` (`:number`, `4`), `max_radius` (`:number`, `20`), `opacity` (`:number`, `0.8`), `marker` (a symbol shape, `nil`: circles), `show_labels` (`:boolean`, `false`). Slot `points`: `position` (`point`; or `longitude` and `latitude`, `number`), `category` (`category`; opt), `size` (`number`; opt), `label` (`text`; opt), the slot's declared identity for picks. Steps: `projection(fields: [longitude, latitude])`. Layer: `circle` (or `symbol` with `marker`) at `x`, `y`, `series: category`, `value: size` through a `points.size` `sqrt` scale to `[radius, max_radius]` when `size` is bound, else `radius`; with `show_labels`, a `text` at `right`, `fit: none`. Scales: `points.color` `ordinal` over `category`, with a legend `bottom_left` inside when bound. A pick writes `selection` with the point's identity. A route is this slot with a `line` instead ([§7.2](#catalogs-second-maps)).

```test:catalogs-points-rule
maps.points projects each point, drops clipped and malformed ones, sizes by a sqrt scale when size is bound, colors by category with its legend, and a pick writes the point's identity
```

### 6.4 `maps.hexbin` {#catalogs-map-hexbin}

Parameters: `radius` (`:number`, `20`, pixels), `opacity` (`:number`, `0.8`), `legend_title` (`:text`, `"Count"`). Slot `points`: `position` (as `maps.points`), `weight` (`number`; opt). Steps: `projection`, then `hexbin(fields: ["x", "y"], radius)`. Layer: `path` over the cells, styled `hexbin.cell` (`fill` by `count` through `hexbin.color` `sequential` `[0, auto]`, `opacity`, `stroke: axis`, `stroke_opacity: 0.5`). Legend on `hexbin.color`, `bottom_left` inside, titled. Re-binned on every view change, since the cells are in pixels.

```test:catalogs-map-hexbin-rule
maps.hexbin bins projected points into pixel hexagons colored by count through a sequential scale and re-bins on a view change
```

### 6.5 `maps.density` {#catalogs-map-density}

Parameters: `bandwidth` (`:number`, `20`), `thresholds` (`:integer`, `20`), `opacity` (`:number`, `0.6`). Slot `points`: `position`, `weight` (`number`; opt). Steps: `projection`, then `density_2d(fields: ["x", "y"], field: weight, bandwidth, thresholds, cell: 6)` (a 6-pixel grid, so a map's still render stays within the light budget of [12-performance.md](12-performance.md)). Layer: `path` over the rings, styled `density.ring` (`fill` by `value` through `density.color` `sequential`, `opacity`, `stroke: none`). Legend on `density.color` when the use site asks for one.

```test:catalogs-map-density-rule
maps.density draws density rings of the projected points, weighted when bound, colored by level through a sequential scale
```

### 6.6 `maps.contour` {#catalogs-map-contour}

Parameters: `columns`, `rows` (`:integer`, **required**: the grid's shape), `bounds` (four numbers, **required**: `[west, south, east, north]` the grid spans), `thresholds` (`:integer`, `10`), `opacity` (`:number`, `0.7`), `legend_title` (`:text`, `""`). Slot `grid`: `value` (`number`), its rows in row-major order. Steps: `contour(field: value, size: [columns, rows], thresholds, bounds)`, answering rings as geometries in degrees, then `projection(field: "geometry")` ([04-layer-kinds.md](04-layer-kinds.md#layers-pipeline-spatial)). Layer: `path` over the rings, styled `contour.band` (`fill` by `value` through `contour.color` `sequential`, `opacity`, `stroke: background`, `stroke_width: 0.3`). Legend `right` outside, titled.

```test:catalogs-map-contour-rule
maps.contour computes rings over its grid spanning the bounds as geometries, projects them through the map's projection, and colors each by its threshold
```

### 6.7 `maps.voronoi` {#catalogs-map-voronoi}

Parameters: `stroke_width` (`:number`, `1`), `fill_by` (`{:enum, ["none", "category"]}`, `"none"`), `show_hull` (`:boolean`, `false`). Slot `points`: `position`, `category` (opt). Steps: `projection`, then `voronoi(fields: ["x", "y"])` bounded by the plot. Layers: `path` over the cells, styled `voronoi.cell` (`fill: none` or by `category` at `fill_opacity: 0.3`, `stroke: axis`, `stroke_width`); with `show_hull`, a `path` over `delaunay(output: "hull")`, styled `voronoi.hull` (`fill: none`, dashed). A pick on a cell writes its point's identity, so the cells are the points' nearest-neighbor hit areas.

```test:catalogs-map-voronoi-rule
maps.voronoi draws each projected point's cell bounded by the plot, optionally filled by category and with the dashed hull, and a pick on a cell writes its point's identity
```

## 7. The second cut {#catalogs-second-cut}

Specified now as **fragment contracts**: id, slots and roles, the kinds and steps they draw with, and the parameters that shape them. Each is built later with its fixtures and goldens. Where a fragment needs a statistic, it is a `macaw_data` operation (macaw_data#309: `first`, `last`, `box`, `density`, `cumulative`, `time_parts`). Where it needs a kind, the kind is [04-layer-kinds.md §5](04-layer-kinds.md#layers-second-cut)'s.

### 7.1 Chart kinds {#catalogs-second-charts}

| Id | Slots and roles | Steps and layers | Parameters |
|---|---|---|---|
| `charts.boxplot` | `data`: `category`, `value` | `aggregate(fn: ["box", "min", "max"], by: category)` → `box` (its whiskers the fenced ends, or the extremes with `"minmax"`); outliers as a `symbol` over the `outliers` step | `whisker` (`"tukey"` 1.5 IQR, `"minmax"`), `show_outliers` |
| `charts.violin` | `data`: `category`, `value` | `density(by: category)` → `violin`; an optional inner `box` over the box plot's `aggregate` | `bandwidth`, `show_box` |
| `charts.density` | `data`: `value`, `series` (opt) | `density` → `area` per series | `bandwidth`, `fill_opacity` |
| `charts.candlestick` | `data`: `t` (window), `price` | `bucket(every: interval)`, then `aggregate(fn: ["first", "max", "min", "last"], by: "bucket")` → `candle` | `interval`, `style` (`"candle"`, `"ohlc"`) |
| `charts.error_bars` | `data`: `x`, `value`, `lo`, `hi`, `series` (opt) | `interval`, and a `symbol` at `value` | `cap`, `orientation` |
| `charts.waterfall` | `data`: `category`, `delta` | `cumulative(before:)` → `rect` from the running total before to after, `good` for a rise and `bad` for a fall (by `filter` on the delta's sign), a total bar last (`sum` folded under `total_label`) | `show_total`, `polarity` |
| `charts.funnel` | `data`: `stage`, `value` | the `funnel` spatial step (centered widths) → `rect`, its conversion share labeled | `neck`, `show_share` |
| `charts.bullet` | `data`: `value`, `target` (opt), `ranges` (many; opt) | `rect` bands for the ranges in `grid` shades, a `rect` for the value, a `rule` at the target | `orientation`, `polarity` |
| `charts.calendar_heatmap` | `data`: `day` (window), `value` | `time_parts(parts: ["week", "weekday", "month"], week_start)` → `rect` on `week` × `weekday` bands; month outlines, the `month_outline` spatial step → `path` | `week_start`, `scheme` |
| `charts.slope` | `data`: `entity`, `before`, `after` | `segment` from `before` to `after` on two band columns, `text` at each end | `labels` |
| `charts.dumbbell` | `data`: `category`, `from`, `to` | `segment` and two `circle`s per row | `orientation` |
| `charts.parallel` | `data`: `dimensions` (many), the declared identity | `fold(fields: dimensions)` → the `parallel` step → `polyline` | `normalize` per dimension (`"extent"`, `"zero"`) |
| `charts.ridgeline` | `data`: `value`, `series` | `density(by: series)`, then the `ridge` spatial step → `area` per series with `y0` its ridge's baseline, overlapping by `overlap` | `overlap`, `bandwidth` |

```test:catalogs-second-charts-rule
each second-cut chart fragment declares the slots, roles and parameters of its contract and draws with the kinds and macaw_data operations it names, computing no statistic of its own
```

### 7.2 Map layers {#catalogs-second-maps}

| Id | Slots and roles | Steps and layers | Parameters |
|---|---|---|---|
| `maps.choropleth` | `regions`: `id` (identity), `geometry` (`term`, GeoJSON); `values`: `id`, `value` | the regions joined to their values by identity (a derived source or the `join` the page binds), `projection(field: geometry)` → `path` filled by `value` through a `sequential` or `threshold` scale | `scheme`, `thresholds`, `polarity` |
| `maps.route` | `track`: `position`, `t` (window), the declared identity (opt) | `projection` → `line`, gap-broken by `t` ([04-layer-kinds.md](04-layer-kinds.md#layers-gaps)), the newest row as a `circle` | `stroke_width`, `head` |
| `maps.flows` | `flows`: `origin`, `destination` (`point`), `value` | `projection` of both ends → `flow`, width by `value` through a `sqrt` scale | `great_circle`, `max_width` |
| `maps.clusters` | `points`: `position`, the declared identity | `projection` → the `cluster` step at the view's zoom → `circle` sized by `count` and a `text` of the count; single points as `maps.points` draws them | `radius` (`40`) |
| `maps.vector_tiles` (later) | none | `vector_tiles` through its proxy route | `url`, `attribution`, `style` roles |

```test:catalogs-second-maps-rule
each second-cut map layer declares its contract's slots and draws with the steps and kinds it names; a route is gap-broken by its window field and clusters re-run on a view change
```

### 7.3 Diagrams {#catalogs-second-diagrams}

A diagram is a **layout** frame, `node`, `edge`, `lane` and `grid` layers ([04-layer-kinds.md](04-layer-kinds.md#layers-second-diagrams)), and a **text form**: an additional form of the frame document type, mermaid-like, each line parsed with positioned faults (`{:parse, line, column, reason}`) and written back canonically ([02-document.md](02-document.md)). The text form fills the diagram's slots with **static rows**, so the same diagram may instead be bound to sources, a flowchart drawn from a live dependency table. Every diagram has slots `nodes` (`id`, `label`, `shape` opt, `group` opt) and `edges` (`source`, `target`, `label` opt, `kind` opt), plus what its row says.

| Id | Layout | Extra slots and roles | Text form |
|---|---|---|---|
| `diagrams.flowchart` | layered DAG with edge routing, `direction` (`"TB"`, `"LR"`, `"BT"`, `"RL"`) | `groups` (subgraphs: `id`, `label`, `parent`) | `flowchart LR` / `A[Label] --> B{Choice}` |
| `diagrams.sequence` | sequence lanes: participants as vertical lanes, messages in order | `messages` (`from`, `to`, `label`, `kind`: sync, async, reply), `notes`, `activations` | `sequenceDiagram` / `A->>B: text` |
| `diagrams.state` | layered DAG, start and end pseudo-states, composite states as groups | as flowchart | `stateDiagram` / `[*] --> Idle` |
| `diagrams.class` | layered DAG with compartmented nodes | `members` (`node`, `text`, `visibility`, `kind`) | `classDiagram` / `A <|-- B` |
| `diagrams.er` | layered DAG with crow's-foot ends | `attributes` (`entity`, `name`, `type`, `key`) | `erDiagram` / `A ||--o{ B : has` |
| `diagrams.gantt` | Gantt time grid over swimlanes | `tasks` (`id`, `label`, `section`, `from`, `to` or `after`, `state`) | `gantt` / `section A` / `Task :a1, 2026-01-01, 3d` |
| `diagrams.timeline` | swimlanes over a time axis | `events` (`t`, `label`, `period` opt) | `timeline` / `2026 : Launch` |
| `diagrams.mindmap` (later) | radial tree | as a hierarchy | `mindmap` with indentation |
| `diagrams.quadrant` (later) | cartesian over `[0, 1]²` with four labeled quadrants | `points` (`x`, `y`, `label`) | `quadrantChart` |
| `diagrams.git_graph` (later) | lanes per branch, commits in order | `commits` (`id`, `branch`, `parents`, `tag`) | `gitGraph` |
| `diagrams.architecture` (later) | layered DAG with nested groups (C4 boundaries) | `groups` | `architecture` / C4 forms |

Each diagram's summary names its kind and walks it: a flowchart by its entry nodes and their paths, a sequence by its messages in order, a Gantt chart by its sections and tasks with their dates ([11-accessibility.md](11-accessibility.md)). Keyboard reach moves along edges, not by position.

**A diagram fragment is its text form's design.** Its slots, their fields and its layers are exactly those its text form reads a text into, with §3's `title`, `description`, `show_title` and `margin` (a diagram draws no legend) and its own parameters (a flowchart's `direction`). The module names its form (`text_form/0`) and the parameters a read text's header sets (`text_bind/1`, a flowchart's direction, a Gantt chart's or a timeline's title), two callbacks only a diagram declares. **A use site authors a diagram as text** by giving `"text"` in place of sources:

```elixir
%{"ref" => "diagrams.flowchart", "text" => "flowchart LR\nA[Start] --> B{Ready?}", "bind" => %{"title" => "Release"}}
```

The text is read by the form into the fragment's slots' static rows, the parameters its header sets bound beneath the site's own `bind`; a syntax fault is `{:parse, reason}` at `["text", line, column]`, and `"text"` at a fragment without a form is `{:no_text_form, id}` at `["text"]`. The text written back is the form's canonical print.

**The walk.** A layered step's `diagram` option (`flowchart`, `state`, `class`, `er`) names the kind a summary says (`"flowchart"`, `"state diagram"`, `"class diagram"`, `"ER diagram"`), and a `gantt` step of milestones alone is a `"timeline"`. After the kind, a summary counts the diagram's nodes, messages, tasks or events and walks it: a layered graph by its entry nodes (those no edge enters) and, breadth first from them, where each node's edges lead with their labels; a sequence diagram by its messages in order; a Gantt chart by its sections and their tasks with their start and end dates, a timeline by its periods and events with their dates; ten steps of a walk at most, then how many more. A diagram says no extremes: its positions are the layout's.

```test:catalogs-second-diagrams-rule
each diagram fragment declares its layout, slots and text form; a text form parses to static rows with positioned faults and writes back canonically; the same fragment bound to sources draws the same picture as from its text; its summary walks the diagram
```

### 7.4 The shared Legend {#catalogs-shared-legend}

The second cut's shared Legend is a **component**, not a catalog fragment ([01-components.md](01-components.md)). It reads the color mapping from the schema of the field the charts color by, its declared values, names and colors (01 §7), so several catalog charts on one surface can drop their own legends (`legend: "none"`) and share one. A fragment needs nothing to take part: the mapping is the field's, and only which entries are hidden is the page's state.

### 7.5 `diagrams.page_flow`: a page's data flow {#catalogs-page-flow}

`Macaw.Frame.Diagrams.PageFlow`, `diagrams.page_flow`, draws how data flows through a Macaw page, from its sources through the state its controls change to the cells that show it, so a host can show a visitor the page's own declaration at work, on a page with no JavaScript (macaw#446, macaw#451). It is a **layered flowchart**: a layout frame of an `edge` and a `node` layer over one `layered` step (`diagram: page_flow`, named `"data flow diagram"`), rendered as SVG on the server.

**Its data is macaw's `Macaw.Page.Graph.describe/1`** ([macaw 06 §1.4](https://github.com/dcoai/macaw/blob/main/spec/06-pages.md#pages-page-describe)), plain data, so neither library depends on the other. That shape, exactly, is `%{nodes, edges}`:
- **`nodes`,** each `%{id, kind, label, surface, rank}`: `kind` one of `:source` (a host source), `:derived` (a derived source), `:state` (a state the controls change), `:export` and `:cell` (a cell that shows what it reads); `id` its kind and name, unique (`"source:services"`, `"state:health.filter"`, `"cell:health.load"`); `label` its name, `"<surface>.<name>"` for a surface's own; `surface` its surface's name or `nil`; `rank` its rank in the page's graph. In rank order.
- **`edges`,** each `%{source, target, kind, label}`, one per binding: its ends' ids, the binding's kind (`:export`, `:mirror`, `:input`, `:slot`, `:request`, `:param`, `:window`, `:selection`) and a label naming it (`"slot rows"`, `"request rows.service"`, `"mirror"`).

**Its slots read part of it:** `nodes` (`id`, the identity, `kind`, `label`) and `edges` (`source`, `target`, `label` opt). A node's `surface` and `rank` and an edge's `kind` are read by nothing: the layout ranks the nodes itself, and an edge's label already names its kind. **`PageFlow.rows/1`** turns the shape into those slots' rows, keys and kinds read by atom or by spelling and each kind written by its spelling: `{:ok, %{"nodes" => rows, "edges" => rows}}`, or every fault at once by path, a shape that is no such map `{[], {:type, :described}}`, an entry that is no map `{[:nodes, i], {:type, :map}}`, an id, label or end that is no text `{:type, :text}` there, an unknown kind `{[:nodes, i, :kind], {:kind, spelling}}`, an id given twice `{:duplicate, id}` and an end naming no node `{[:edges, i, side], {:unknown_node, id}}`. A host binds each slot to a source of those rows.

**Each kind is told apart by its shape and its word, never by color alone:**

| Kind | Shape |
|---|---|
| `source` | `cylinder` |
| `derived` | `hexagon` |
| `state` | `stadium` |
| `export` | `parallelogram` |
| `cell` | `rect` |

The `layered` step reads the `kind` column as each node's shape through its **`shapes`** option, `[spelling, shape]` pairs, a spelling no pair names read as a shape itself: every node is sized by its kind's shape in both layers, so the routes meet the boxes, and the nodes output gains `shape`, the shape each was sized by, which the node layer draws. Pairs, not a map, because a document's map key may not be spelled like one of its keys (`cell`). Pairs that are not two names each are `{"shapes", {:type, :shapes}}`. Each node's kind is written beside it, an inline label of `kind` at its box's left edge (the node's `x0` anchor, [04 §1.8.1](04-layer-kinds.md#layers-label-anchors)), and the fragment's `description` says the shapes in words: "Sources are drawn as cylinders, derived sources as hexagons, states as stadiums, exports as parallelograms and cells as rectangles, each named by its kind on its left."

**Its parameters:** §3's `title` (`"Page data flow"`), `description` (the shapes' sentence), `show_title` and `margin` (`%{top: 8, right: 8, bottom: 8, left: 64}`, room for the leftmost kind words), and `direction` (`"TB"`, `"LR"`, `"BT"`, `"RL"`; `"TB"`, sources at the top and cells at the bottom). The step's `node_sep` is `64`, room for a kind word between two boxes of a rank. **Its summary walks the flow** as §7.3 walks a layered graph, source by source: its entries, the sources and the states nothing writes, then where each node's bindings lead, each with its label.

**Its text form, `pageFlow`** (`Macaw.Frame.TextForms.PageFlow`), is the flow walked as a nested list, source by source: the accessible alternative to the drawing, and how a flow is authored by hand. Like every diagram's, the fragment is the form's design (§7.3), so a use site's `"text"` fills the same slots macaw's rows do, and the picture is one.

```
pageFlow TB
  source services
    input 1 -> derived busy
      slot rows -> cell notes.busy
    slot rows -> cell health.load
    slot rows -> cell notes.latency
  state health.filter
    export -> export health.service
      input 0 -> derived busy
      mirror -> state notes.service
        request rows.service -> cell notes.latency
```

- **The header** is `pageFlow` and its direction (`TB`, `TD`, `BT`, `LR`, `RL`; `TB` by default), the parameter `direction` (`text_bind/1`).
- **A line** names a node by its kind and its name, its id `<kind>:<name>`. An outermost line is an **entry**; a line indented under another is a node the other feeds, the binding's label before an arrow (`slot rows -> cell health.load`, or `-> cell x` for a binding of no label). A node named again is the same node, and it is expanded where it is first written.
- **The walk, `print/1` and `PageFlow.text/2`:** each entry, a node no binding feeds, in the graph's node order (then any node no walk reaches); under a node, the first time it is written, each binding it feeds in the graph's edge order, one level deeper. So a source leads to the state, export or derived source it feeds and on to the cells that show it, each node and each edge written once, and a node fed twice named again under its second binding. `PageFlow.text/2` writes a described flow this way, `{:error, [{[], {:type, :text}}]}` for a name or label holding a line break or an arrow.
- **Its faults,** every one at once at its line and column: `{:direction, word}`, `{:expected, :kind}`, `{:expected, :name}`, `{:unexpected, "->"}` (an arrow on an entry) and `{:expected, "->"}` (an indented line of none).

```test:catalogs-page-flow-drawn
over generated pages' flows, every node is drawn once by its id with its kind's shape and its kind's word, every edge once between its ends with its label, each edge from a lower rank to a higher one down the page and none reversed; shapes that are not pairs of names are a fault at the step
```

```test:catalogs-page-flow-rows
a described flow becomes the slots' rows, keys and kinds read by atom or by spelling and each kind written by its spelling; a malformed flow is every fault at its path
```

```test:catalogs-page-flow-summary
a page's flow renders socketless with no script, its image named and described by its kinds' shapes, its summary naming a data flow diagram and walking it from its sources with each binding's label; the flow written in its text form and placed as text draws it
```

```test:catalogs-page-flow-text
over generated pages' flows, the text form names every node by its kind and name and writes every edge once under its source, the nodes nothing feeds as its entries; read back it is the same nodes and edges and prints the same text
```

```test:catalogs-page-flow-kit
the component kit and its visual set pass over the page flow's fixture and the same design over another page's flow, accessibility among them
```

## 8. Conformance of the catalog {#catalogs-conformance}

Every catalog fragment, first cut and later:

- **Validates whole**: its fragment, bound with each fixture's parameters, stacked into a document, validates with no fault;
- **matches its goldens**: each fixture's SVG and raster render with the bundled font match their goldens ([14-conformance.md](14-conformance.md));
- **round-trips through composites**: stored as a composite and flattened, and decomposed again, it is the same document, and its map, JSON and text forms (where it has one) round-trip;
- **passes the component kit as a Frame**: a Frame placed with each fixture passes `Macaw.Component.Conformance` and its `:visual` set ([macaw_component 04](https://github.com/dcoai/macaw_component/blob/main/spec/04-conformance.md));
- **holds its labels**: every `contrast` label reads at 4.5:1 on its element, and every ringed label lies inside the plot on the raster;
- **costs no more than visualize**: where visualize drew the same design (its presets and gallery), the parity gate holds the fragment's cost in reductions at or below visualize's on the same data ([12-performance.md](12-performance.md)).

```test:catalogs-conformance-rule
every catalog fragment validates bound with each fixture, matches its SVG and raster goldens, round-trips through composites and its forms, passes the component kit and its visual set as a Frame, holds its label contrast and ring bounds, and costs no more reductions than visualize's equivalent design on the same data
```

## Decisions made in this file {#catalogs-decisions}

- **The catalog is a read-only fragment store over the registered catalog modules.** Ids are `"<namespace>.<name>"`, so a use site `ref`s `"charts.line"` like any stored fragment, and a host layers its own stores over it.
- **Hierarchies and networks live in `charts`.** These are tree, treemap, sunburst and icicle, pack, sankey, chord and force graph. `diagrams` holds the second cut's text-form diagrams.
- **visualize's x scale picked by the first datum becomes a parameter.** `x_scale` defaults to `"time"`, and validation refuses a scale that doesn't match the bound field's type. A fragment cannot inspect data.
- **Radii are constants through an `r` scale over `[0, 1]`, and ringed labels use the polar model's `ring` range.** Fragments carry no size, so radii cannot be pixels.
- **`charts.pie` covers pie and donut** through `inner`. **`charts.partition` covers sunburst and icicle** through `shape`.
- **The gauge's zones are parameters** (`warning_at`, `bad_at`, `polarity`) drawn from a constant table, not a slot. A gauge is placed with one value role.
- **`charts.status_timeline` requires a state field that declares `values` and `status`,** so its legend and colors come from the source's meaning.
- **A map is `maps.map` plus stacked `:layers` fragments.** Map layers prefix their styles and scales with their id, so two layers in one map don't share a color scale by accident.
- **`maps.tiles` has no default URL.** The provider and its policy are the host's choice (visualize spec/14 §5.2).
- **Diagrams' text forms fill static rows in the same slots a source could fill.** One fragment draws a diagram from text or from data.
- **A page's data flow keeps a text form** (§7.5): the flow walked as a nested list is the accessible alternative to its drawing, so `diagrams.page_flow` is its form's design like every diagram, though its rows usually come from macaw's `describe/1`. Each kind's shape is the `layered` step's `shapes` pairs over the rows' own `kind`, so the fragment reads macaw's shape unchanged, and a kind's word is drawn beside its box, so no kind is told by color.
- **A diagram fragment carries its text form by module, and a use site carries the text.** The fragment is the form's design with its parameters, so the picture from a text and from sources holding the same rows is one picture; the use site's `"text"` is the authored document, and the form's print writes it back canonically.
- **Fragment style names carry the fragment's id as a prefix,** so stacking two fragments never merges their styles.
- **A ridge's baseline is a band of the series down the plot, placed by the `ridge` spatial step** (macaw_frame#96). The density stays macaw_data's; the step writes each row's baseline pixel and its top, the baseline less the density scaled so the greatest density spans `1 + overlap` bands. The ridges are named by a `text` at each baseline, so the frame declares no `y` scale and the area reads pixels.
- **A calendar's month outline is a stepped closed path around the month's cells** (macaw_frame#96), not a box over its whole weeks, so two months meet along the calendar's own line. The `month_outline` spatial step places the cells on the frame's own unpadded bands. Weeks are numbered within a year, so a calendar spans one year.
- **A waterfall's rises and falls are role-styled layers over `filter`**, not a data color, and an unfilled layer over every step orders the categories and labels each bar with its signed delta.
- **A color read through a continuous scale is a data color with no cue** (a heatmap's cells, a rose colored by value): its value is in the data table and the tooltip, and macaw_component's cue vocabulary (glyph, dash, pattern, label, position) has no word for it, so the component kit's `:colors` check names those fixtures until the contract gives one.
