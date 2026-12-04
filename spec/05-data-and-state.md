# 05 — Data and state {#frame-data}

A Frame reads data through **slots** bound to Macaw sources and writes interaction into **state sources**; it holds neither data of its own nor state of its own (macaw#334 §7). This file is how each data role becomes a slot, how a slot's budget follows from the pixels it is drawn in, what the Frame asks of a request, how a delivery reaches the drawing, which work is a `macaw_data` operation and which stays in the frame, and how interaction becomes state. The contained value that holds the deliveries is 01's; the layer kinds that declare channels are 04's; the costs these rules bound are pinned in 12.

| Module | What it is | From visualize |
|---|---|---|
| `Macaw.Frame.Slots` | the slots a frame document declares and each slot's roles and requirements, from its layers' channels (§1) | `Visualize.Board` (`required_sources/3`), `Visualize.Chart` (`contract/1`, `check_types/2`) |
| `Macaw.Frame.Budget` | `budget/3`: each slot's rows from its layers' plot widths and kinds (§2) | `Visualize.Board.Budget` (`slot/5`) |
| `Macaw.Frame.Requests` | what a slot asks of its request: its order and its reducer (§3) | `Visualize.Board.Budget` (`reducer/2`) |
| `Macaw.Frame.Read` | a delivery read into its slot's table, named by its bound fields (§4) | `Visualize.Chart.Compiled.Sources`, `Visualize.Data.Same` |
| `Macaw.Frame.Pipeline` | a layer's steps run with the frame's context, specified in 04 §7; this file is the data rules it keeps: operations by name through the per-chunk cache (§5) | `Visualize.Chart.Transform`, `Visualize.Chart.Partials` |
| `Macaw.Frame.Transforms.*` | the frame's spatial steps, `Macaw.Data.Transform` members of `Macaw.Frame.Package`, each needing the frame (§5.3; 04 §7.2) | `Visualize.Chart.Transform.Layout`, `Visualize.Chart.Transform.Force`, `Visualize.Chart.Transform.Geo` |
| `Macaw.Frame.Selection` | the selection as a cell's fields hold it, and the view-state column each data layer draws it through (§7.1) | `Visualize.Interaction` (`selection_fields/1`, `holds?/2`), `Visualize.Visual` (its selection) |

## 1. Slots bound to sources {#data-slots}

### 1.1 Each data role is a slot {#data-slot-role}

**Every source a frame document reads is a slot of the Frame** (macaw#334 §7; macaw_component spec/01 §1.3): a typed input with roles, bound by the cell to a Macaw source — a feed, a derived source, a declared state source or an export (macaw spec/03 §1.4, §5). The document names its slots and the fields it reads from each (02); the cell binds each slot to a source and each role to a field of it (macaw spec/06 §3.2). A Frame never fetches, never names a source and never sees a source configuration: it is handed deliveries.

- **A slot is the document's word, a source the page's.** One document drawn in two cells is two sets of slots, each bound to its own source: "made for `{a, b, c}` but showing `{d, e, f}`" is one rebinding (visualize spec/14 §7.2). visualize namespaced a board's slots per cell (`{cell, slot}`, visualize spec/15 §4.1); a surface's cells are that namespace already.
- **A slot with no role reads whole rows**, as a slot with no declared fields did in visualize; a layer reading such a slot names its fields by the source's own names, which the `:bindings` check of the kit cannot rename, so first-cut catalog fragments always declare roles (13).

```test:data-slot-per-source
each slot a fixture's document declares is a slot of the Frame's declarations, and the cell's binding of it reaches the value through the context; one document in two cells over two sources draws each cell from its own source
```

### 1.2 A slot's roles come from its layers {#data-slot-roles}

**A slot's roles are the fields its layers read through their channels**, each with what the channel requires of it (04's channel declarations), computed by `Macaw.Frame.Slots.of(document, registry)` at declaration time:

| A channel's declaration (04) | The role's requirement (macaw_component spec/01 §1.3) |
|---|---|
| a channel read through a scale of kind `:time` | `type: :time` |
| through a numeric scale (`:linear`, `:log`, `:power`, `:sqrt`, `:symlog`, `:radial`, `:quantize`, `:quantile`, `:threshold`, `:sequential`, `:diverging`), or as a number with no scale between (a radius, a size, a share) | `type: :number` |
| through `:band` or `:ordinal` | `type: [:category, :text]` |
| a projection's position | `type: :point` |
| a layer's `series` channel | `type: [:category, :text]`, `optional` when the channel is |
| the frame's `x` channel over the slot's window field | `type: [:time, :number]`, `window: true` |
| a channel the layer kind reads as the item's identity (a graph's `id`, a link's `source` and `target`) | the kind's type, `identity: true` where the kind says the field names a thing |
| a channel a layer reads as several fields (a fold's columns, a parallel-coordinates axis list) | `many: true` |

- **Two layers reading one role agree or the document is refused:** a role whose two readings require different types is `{:role_type, slot, role, a, b}` at the second layer's channel (02's validation), so a slot's requirements are one per role.
- **The role's type is what the field means, the schema's** (visualize spec/14 §7.4, D-153): a `:time` field on a numeric scale, a `:number` on a band, a `:term` field (a column of colors, data holding no color type) through any scale and a `:point` through anything but a projection are refused when the cell binds the slot, by `Macaw.Component.Slot.check/3`, before any data flows (§1.3), each as `{:invalid_for, type}` at its role, `type` the field's schema type: the one fault name for a scale and type that do not pair, as 02 §7.3 and [09-draw-geo.md](https://github.com/dcoai/macaw_draw/blob/main/spec/09-draw-geo.md) spell it. visualize found these at application and drew `{:invalid, …}`; here the surface's validation finds them.
- **What a step makes is not a role.** A field a data step produces (a bin's `x0`, a stack's `y1`, a layout's `x`) is the step's output (macaw_data spec/04 §1.1 `outputs/2`), read by the layer after the step and never asked of the source; only fields a layer reads from the slot's own rows, or that a step reads from them, are roles.

```test:data-slot-roles-rule
for each first-cut layer kind, a fixture's slot declares exactly the roles its channels read with the requirements of this table; two layers requiring different types of one role are refused at the second's channel; a field only a step produces is no role; a channel through an adopted scale requires the owner's type
```

### 1.3 Binding and its check are the host's {#data-binding}

**Binding a slot, and checking the binding, are the host's** (macaw spec/06 §3.4; macaw_component spec/01 §1.3): `Macaw.Component.Slot.check/3` holds a binding to the slot's roles against the source's schema, every fault at its role at once — `:unbound`, `{:missing, field}`, `{:type, wanted, got}`, `:not_window`, `:not_identity`, `{:quantity, wanted, got}`, `:many`, `{:duplicate, field}` — so a page shows a wrong binding before any data flows, as visualize's connector check did (visualize spec/15 §4.3, D-153). **A `window` role left unbound reads the schema's window field**, so a time series binds by its data alone.

- **A document's contract on a slot's facts** (`requires`, a fact a label reads: a unit, a label, an `order`, declared `values`, visualize spec/14 §7.4, D-136) is checked against the slot's schema by the document type when the Frame compiles (02): the schema is in the context (macaw_component spec/02 §2), so a missing fact is the Frame's `invalid` with the fault at `["sources", slot, "requires", field]` before anything draws.
- **What this replaces:** visualize's `Visualize.Board.Binding` (the connector's binding, its pools and `check/3`, `check_types/3`) and `Visualize.Board.required_sources/3`. A cell's slot bindings are the binding, the surface's validation is the check, and the page's sources are the pool.

```test:data-binding-rule
on a test surface, binding a fixture's slot to a source whose schema lacks a role's field, gives it another type or misses its window field is each a validation fault at the cell's slot and role, all at once, and the cell renders invalid with nothing fetched; an unbound window role reads the window field; a document requiring a fact the schema lacks is the Frame's invalid at the slot
```

### 1.4 Graph-shaped data {#data-graphs}

**A graph is tables bound to slots, never a new data type** (macaw#334 §12):
- **A hierarchy is one slot** whose rows carry the roles `id` (`identity: true`) and `parent` (the same type, `optional`: a root has none), and whatever value roles the layer reads (a treemap's `value`). The layout step builds the tree from them (08).
- **A network is a `links` slot** with the roles `source`, `target` and `value` (`:number`, `optional`), **and an optional `nodes` slot** whose rows carry `id` (`identity: true`) and the nodes' own roles (a label, a group). Force, sankey, chord and the second cut's diagrams read them so. A link's `source` and `target` name a node's `id`; nodes with no `nodes` slot are the distinct ends of the links.
- **The layer kind declares the slots and roles** (04), and **the schema's identity relates them**: a `nodes` slot's declared identity field is what a link's ends name, so a pick on a node and a pick on a table row of the same source write one selection.
- **A link naming no node** is drawn as no edge and counted in the layer's text-summary contribution, never a raise (04, 11).

```test:data-graphs-rule
a hierarchy fixture binds one slot with id and parent roles and draws its tree; a network fixture binds links with source, target and value and an optional nodes slot; without nodes the nodes are the links' distinct ends; a link to a missing node draws no edge and is counted, never raised; a pick on a node carries the node slot's declared identity
```

## 2. Budgets from pixel extent {#data-budgets}

**A slot's budget follows from the pixels it is drawn in** (macaw#334 §7; macaw_component spec/01 §1.4): a chart that draws a mark per row needs as many rows as its plot has pixels to fill, no more (visualize spec/15 §8.2, #760, #864, D-226). The derivation is the Frame's; clamping, pooling and fetching are the host's.

### 2.1 `budget/3` {#data-budget-callback}

`Macaw.Frame.budget(slot, settings, {width, height})` answers the slot's rows as a positive integer, or `nil` (macaw_component spec/01 §1.4):

```elixir
@spec budget(slot :: String.t(), settings :: map(), {number(), number()}) :: pos_integer() | nil
```

- **The layers that read the slot** are those whose data names it, as the slot itself or as the source of their data steps. Each is drawn in its frame (the one it names, or the document's only frame), and the layer's **plot width** `w` is that frame's box at the given size less its left and right margins, rounded up to whole pixels and at least 1: the arithmetic the coordinate model realizes the plot by (03), read from the compiled document without drawing. A legend grows only a top or a bottom margin (visualize D-169), so this is the width the layer is drawn at.
- **Each layer needs rows by its kind** at its plot width, the kind's **budget hint** (04, §2.2).
- **The slot's budget is the largest of its layers' needs**, not their sum: layers on one slot read the same rows, so the most demanding one's rows serve every other (visualize spec/15 §8.2).
- **A slot no layer reads by rows, or one a layer must read whole** (§2.2's `:whole`), answers `nil`, which the host reads at its ceiling.
- **It is called at runtime**, so it reads the current values of the bindable parameters and variables in `settings` (macaw_component spec/01 §1.4): a margin or a box a variable gives is read at its value.
- **It is cheap:** read from the compiled document's frames and layers, never applying the document to data; its cost is pinned in 12.

```test:data-budget
for a line over a frame of 560 by 200 with margins 40 and 20, budget/3 answers 2000; a bar layer over the same plot answers 250; a symbol layer 500; a slot read by a line and a symbol answers the line's; a slot only a tiles layer reads answers nil; a margin a variable gives is read at the variable's value in the settings
```

### 2.2 Needs by layer kind {#data-budget-needs}

**Each layer kind declares its budget hint** (04's contract); the first cut's are visualize's (visualize spec/15 §8.2, D-226, D-268):

| Layer kinds | Rows at plot width `w` | Why |
|---|---|---|
| `line`, `area`, `percentile_band` | `4 × w` | a continuous shape: four rows a pixel column, what M4 keeps of one (its first, last, least and greatest) |
| `rect`, `band`, `rose` | `ceil(w / 2)` | a bar: one per two pixels, the narrowest bar that reads as one with a gap beside it |
| `x_band`, `rule`, `symbol`, `circle`, `needle`, `arc`, `path`, `text`, `choose` | `w` | one item per pixel |
| `tiles` | none | a basemap draws no rows |

- **`:whole`: a layer whose data steps need every row.** A layer that passes its rows through any step but `filter`, `sort`, `window`, `lttb`, `m4` and a projection — a sum, a bin, a stack, a layout — counts, sums or aligns rows, and a reduced input gives it a different answer, not a coarser picture (visualize spec/15 §8.2, #1081). Such a layer needs every row: its slot's budget is `nil` unless the document declares one (§2.3), and the slot is never reduced (§3.3). **A triangulating step is the exception:** a layer through `delaunay` or `voronoi` asks at most 2,000 rows, unreduced below that and drawn `capped` above it ([04-layer-kinds.md](04-layer-kinds.md) §1.10, 09 §9.2).
- **What `4 × w` holds:** a reduced line's ink stays where the whole line's is, at most 0.08% lost and 0.03% invented within one device pixel by M4 (visualize D-268); an area's fill is not held on a spiked series, and keeps `4 × w` and M4 because more rows do not buy a truer fill (visualize #1081). These are the raster harness's bounds (14).

```test:data-budget-needs-rule
each first-cut kind's budget hint is this table's; a layer whose data steps include a sum, a bin, a stack or a layout makes its slot whole, budget nil; filter, sort, window, lttb, m4 and projection do not
```

### 2.3 A document's own budget {#data-budget-document}

**A document may say otherwise** with its `budget` key (02; visualize spec/14 §2.10): `n`, a positive integer, is every slot's budget whatever its width; `{:per_px, k}` is `ceil(k × w)` with `w` the widest plot width among the slot's layers, at least 1. **Declared intent wins over the derivation, never over the host's ceiling.** A slot whose layers are `:whole` and whose document declares a budget is asked that budget, and still never reduced by a reducer (§3.3): the source caps it, or the ceiling does.

```test:data-budget-document-rule
a document budget of 300 makes every slot's budget 300 at any size; per_px 2 makes it twice the widest plot width; the host's ceiling still clamps both
```

### 2.4 The ceiling and pooling are the host's {#data-budget-host}

- **The host ceiling clamps every slot** (macaw_component spec/01 §1.4; macaw_data spec/01 §6.1): a slot whose budget exceeds it reads at the ceiling, reported as `reduced_by: :runtime`, and draws those rows. **A Frame is never handed more rows than the ceiling, and never nothing because it asked for too much.** visualize's `{:over_budget, rows, ceiling}` cell state, which withheld an oversized delivery (visualize spec/15 §8.4, D-227), is not carried over: the clamp is the host's, before the Frame sees a row.
- **Sources are pooled at the largest budget** among their readers, and each reader is reduced to its own (macaw_data spec/01 §6.1; macaw spec/06 §3.5). Two Frames over one source and request cost one fetch, which visualize's board did per feed (visualize spec/15 §8.2).
- **The budget holds in every mode** (macaw_component spec/02 §5), evaluated at that mode's size: the declared size before the first measurement, the measured container in live, the print box in print. So the Frame never reduces a delivery itself, as visualize's value did outside live (visualize D-226).
- **A size that moves a budget refetches** (macaw spec/03 §1.4): after `size/2` the host asks `budget/3` again, and a slot whose budget moved is fetched at the new one. A budget that did not move fetches nothing.

```test:data-budget-host-rule
on a test surface with a ceiling of 1000, a line slot whose budget is 2000 is fetched at 1000 with reduced_by runtime and drawn whole; two Frames over one source are fetched once at the larger budget and each handed its own; in print the budget is the print box's
```

### 2.5 Resolution {#data-budget-resolution}

**The needs count device pixels** where the host knows them (visualize D-266): `w` is the plot width times the display's pixel ratio, rounded up, so a line in a 500-pixel plot on a 2× display needs `4 × 1000` rows. The contract's context carries no pixel ratio (01 §9), so **until it does, `budget/3` counts CSS pixels, resolution 1**, which is what visualize read before its first push and in every static render; a live display at 2× then draws a line from half the rows its pixels could show, its picture coarser in proportion, never wrong.

```test:data-budget-resolution-rule
with the context carrying no ratio, budget/3 counts CSS pixels; given a ratio of 2 through the test hook that stands for the contract addition, the same line slot's budget doubles
```

## 3. Requests {#data-requests}

**The host builds each slot's request** (macaw spec/06 §3.5): its params from the binding and bound state, its window from `window`, its budget from `budget/3` under the ceiling, its order from `order/2`. The Frame says what the request should ask through its callbacks, and nothing else.

### 3.1 Order {#data-request-order}

**A slot whose layer shows the first rows in an order asks for that order** (macaw_component spec/01 §1.4; macaw_data spec/01 §2.3), so a delivery capped at the budget holds the first rows in it, not a sorted sample. `Macaw.Frame.order(slot, settings)` answers it:

```elixir
@spec order(slot :: String.t(), settings :: map()) :: Macaw.Component.order()
```

- **The order is read from the document:** a layer whose data steps begin with a `sort` followed by a `take` (a top-ten bar chart) asks `[{{:role, field}, direction}]` for the sort's field, as a role so the cell's binding decides the source field. Any other slot answers `[]`, and the source's own order stands.
- **Two layers on one slot asking different orders** answer the first layer's in document order, and the other layer sorts what it is handed (macaw_data's `sort` step); a slot pools only with readers asking the same order, so a document that wants both asks them of two slots.

```test:data-order
a slot whose layer sorts by latency descending and takes ten answers [{{:role, "latency"}, :desc}]; a slot with no leading sort answers []; resolved through the cell's binding the order names the bound field, and a capped delivery holds the first rows in it
```

### 3.2 The window {#data-request-window}

**The window is state, never the Frame's** (macaw spec/03 §1.2): a slot whose source's schema has a `:time` window field carries the surface's `window` in its request, resolved against the surface's now; a slot without one ignores it. The Frame reads the window only as its deliveries carry it:

- **The served window** (`served.window`, macaw_data spec/01 §3) is the extent the delivery answers for. A coordinate model may take a time scale's domain from it, so an axis spans the window asked even where the data inside it is sparse (03): a scale whose document says its domain follows the window reads the slot's served window, and one whose domain is `:auto` infers from the rows as before.
- **A trailing window slides with the page's pulses**, not with a Frame's clock: each pulse's now resolves `%{last: s}` again, and the deliveries it fetches are the Frame's next `delivery/3`s. The Frame reads no clock.
- **A geographic slot's window is a box** over its `:point` window field (macaw_data spec/01 §1.5), which a request carries as `box`; the standard `window` does not yet take one (01 §9).
- **What this replaces:** visualize's board `window` key and its resolution at the board's now (`Visualize.Board.window/2`, `Visualize.Interaction.resolved_window/1`); the board re-asking every feed on a new window is the core's `affected/2` naming every slot with a time window field (macaw spec/03 §1.5).

```test:data-window
on a test surface, setting window re-fetches exactly the slots whose source has a time window field and leaves a category-only slot unfetched; a time scale following the window spans the served window though the rows cover half of it; the Frame never reads a clock
```

### 3.3 The reducer {#data-request-reducer}

**A slot is reduced by what preserves its picture** (visualize spec/15 §8.2, #1075, #1081, #1046), decided from the layers that read it, the most demanding one deciding, by `Macaw.Frame.Requests.reducer(slot, settings, size)`:

| The slot's layers | Reducer |
|---|---|
| any layer `:whole` (§2.2) | `:none`: never reduced; the budget is only a ceiling |
| any continuous layer (`line`, `area`, `percentile_band`) | `{"m4", w}`, `w` the widest such layer's plot width in pixel columns |
| otherwise | `nil`: the host's default reducer (`"lttb"`) |

- **The request names it** (`reduce:`, macaw_data spec/01 §2.3, macaw_data#246), so pooled readers with different reducers still share one fetch, each reduced its own way from one answer (macaw_data spec/01 §6.1). The contract has no callback to hand it to the host yet (01 §9); **until it does, the host's default reducer reduces every slot**, and a continuous layer's own drawn reduction (04) keeps each pixel column's first, last, least and greatest of whatever it is handed, so its ink is never invented by the Frame.
- **Chunk by chunk:** a reducer the request names is run by finishing through the caller's `Operations.Cache` (macaw_data spec/01 §2.4, #247), so a live slot's warm reduction costs the chunks that changed and the merge, not the rows. That cache is the host's for its fetches; the Frame's own per-chunk cache is §5.4's.

```test:data-reducer
a slot read by a line over a 500-pixel plot asks {"m4", 500}; one read by bars asks nil; one read by a sum asks :none; with a stand-in for the contract addition, a host's request carries the slot's reducer and two Frames pooled on one source are each reduced their own way
```

## 4. Deliveries {#data-deliveries}

### 4.1 One slot at a time {#data-delivery-one}

**A delivery reaches the value through `delivery(value, slot, delivery)`, one slot at a time** (01 §3.3): the host calls it for each slot a pulse delivered, and the Frame re-maps that slot's data and nothing else. A pulse that changes three slots is three transitions; the drawing after the third is the drawing of all three. The order in which a host hands a pulse's slots never changes the final drawing.

```test:data-delivery-order
for a three-slot fixture and generated deliveries, handing a pulse's slots in any order answers the same final drawing and token
```

### 4.2 Packed columns {#data-delivery-columns}

**Layers read a delivery's packed columns, never rows through `Macaw.Data.Table.get/2`** (macaw#334 §9). A generic per-row read cost 1.25× over 100,000 rows and broke visualize's viewport budget (macaw_data#294).
- **A delivery whose rows are a `Macaw.Data.Table`** is held as that table: no copy, no repack, its chunks' identities kept, so the per-chunk cache (§5.4) reuses every unchanged chunk's part (macaw_data spec/01 §1.1.3, §2.4).
- **Any other rows** are packed once, at the delivery, by `Macaw.Data.Delivery.table/2` with the slot's declared types; a tensor or tuple rows are named by the slot's bound fields first (visualize spec/14 §7.3, D-214, D-232). Rows that do not pack, or a tensor of another width or rank, are the fault `{:rows, reason}` at `["sources", slot]` (01 §3.3), the held drawing kept.
- **Readers:** a layer reads a column through `Macaw.Frame.Columns`, over macaw_data's packed readers (`Table.packed/2`, `window/4`, `fold_column/4`, `extent/2`, `count_valid/2`, macaw_data spec/01 §1.1.6), which hand on the chunks' own buffers: a number or a time is mapped to pixels from them, never decoded (macaw_frame#62), and only a term (a category, a text) is decoded, through `Table.column/2`; a scale's domain is the chunks' extremes from the cache. **`Table.get/2`, `Table.rows/1` and `Delivery.named_rows/1` are read only at the edges:** an event's row is never read (the wire carries identity, 01 §5.3), and the data table of 11 reads its rows once per drawing at most.
- **A table sorted by its window field** (`Table.sorted/1`) is read so: its newest reading is its last row, and a window over it is a binary search (macaw_data spec/01 §2.4).

```test:data-delivery-packed
Columns.numbers/2 hands on every int64, float64 and time buffer of every chunk as the chunk holds it, a window's as sub-binaries of the chunk's, and a date, a union or a list form as int64 or float64 of the same values; Columns.read/3 is the one decode, and pick/3 and gather/2 read named rows without decoding a column
```

```test:data-delivery-columns-rule
a delivery holding a table is held as that very table; a tick of a line, an area and a symbol over a 100,000-row table calls no Table.get/2, Table.rows/1 or Delivery.named_rows/1 (traced) and costs no more reductions than a pinned bound per row; rows that do not pack are a fault at the slot with the drawing kept
```

### 4.3 What a delivery says beside its rows {#data-delivery-served}

**The Frame reads a delivery's served facts where they change the picture**, never to decide a drawn state (that is the host's, 01 §4.3):

| Fact | The Frame reads it as |
|---|---|
| `served.window` | the slot's window extent, for a scale that follows the window (§3.2) |
| `served.resolution` | the spacing of the rows, for gap breaking (§4.4) |
| `served.reduced_with` | the reducer that shaped the rows; a continuous layer handed rows reduced by `"m4"` at its pixel width draws them without reducing again |
| `served.complete_until` | the provisional tail: rows past it are drawn in the layer kind's provisional look (04), and a claim that moves redraws the old tail (10) |
| `schema` (a version) | checked against the schema the value compiled for (01 §3.3) |
| `served.stale`, `capped`, `reduced_by` | not read: the host's drawn state (macaw spec/06 §3.5) |

```test:data-served
a time scale following the window reads served.window; rows past complete_until are drawn provisional; rows already reduced by m4 at the layer's width are drawn without another reduction; stale and capped change no pixel of the drawing
```

### 4.4 Gap breaking {#data-gaps}

**A series is placed by its window field and broken at every gap longer than the field's continuity or the delivery's resolution, if larger** (macaw#334 §10; visualize spec/15 §8.5, D-154). It is a property of the line, area and band layer kinds (04), read from the delivery and the slot's schema, never a board's or a surface's: visualize's `Visualize.Board.Rows.place/2` did it for a board's cells only, so a chart outside a board drew a straight line across a gap.

- **The threshold** is the larger of the window field's `continuity` (macaw_data spec/01 §1.2) and `served.resolution` when it is a number of seconds or of the field's units. With neither, nothing breaks.
- **A series** is the rows that share every `:category` field the layer's `series` channel reads, walked in window-field order.
- **A gap is measured on the instant scale** for a `:time` field (`Macaw.Data.Source.Order.instant/1`, microseconds, compared in seconds) and in the field's own units for a `:number` one, read from the packed column (§4.2).
- **The break is drawn, not inserted:** the layer's path ends at the reading before the gap and starts again at the one after, which a break row with a `nil` reading did in visualize; here it is the layer's segmentation of its packed column, adding no row to the table.

The layer kinds' channels and the drawing are 04's; this is the data rule they read.

```test:data-gaps-rule
a line over readings a minute apart with continuity 90 seconds breaks exactly where two readings are further apart; served resolution of 300 seconds raises the threshold to 300; series break independently; a number window field breaks in its own units; no row is added to the table
```

## 5. Operations and spatial work {#data-operations}

### 5.1 The line {#data-operations-line}

**Data work is done by derived sources and registered operations; only spatial work stays inside the frame** (macaw#334 §7). visualize's mark data pipeline (`Visualize.Chart.Transform`, spec/14 §5.4) is split along that line:

| visualize's step | Is | Run by |
|---|---|---|
| `filter`, `sort`, `take`, `window`, `lttb`, `m4`, `fold`, `bin`, `sum`, `spectrum` | data work | `macaw_data`'s table operations by name (macaw_data spec/04 §4), through the per-chunk cache (§5.4) |
| aggregates and statistics (`Visualize.Data`'s quantile, median, mean, extent, slope, delta …) | data work | `macaw_data`'s statistics through `aggregate` (macaw_data spec/04 §5, §6.3) |
| `tree`, `cluster`, `pack`, `partition`, `treemap`, `chord`, `sankey`, `force` | spatial: positions in the plot | the frame's drawing transforms (§5.3) |
| `projection` | spatial: positions from a projection | the frame's drawing transforms |
| `delaunay`, `voronoi`, `contour`, `density` (as `density_2d`), `hexbin` | spatial: in plot coordinates or projected positions | the frame's drawing transforms |
| a stacked layer's stacking | spatial: baselines in the frame's value coordinates, ordered by the layers composed | the layer kind, through `Macaw.Data.Stack` (§5.3) |
| the second cut's statistics (`first`, `last`, `box`, `density` for violins and ridgelines, `cumulative`, `time_parts`) | data work | `macaw_data` operations (macaw_data#309) |

- **A data step is never re-implemented in the frame.** A step a layer's pipeline names that `macaw_data`'s registry holds is run through `Macaw.Data.Operations` by its name, with the node a document writes (macaw_data spec/04 §6: "options are the nodes a design writes"), so a step moves between a document and a derived source unchanged.
- **A spatial step is never reachable from a derived source.** Each declares what it needs (`needs: [:frame]`, `[:projection]`, `[:text]`, macaw_data spec/04 §1.1), and a derived source has no frame, so its checker refuses it by name (macaw_data spec/04 §6.1).

```test:data-operations-line-rule
every data step of the table, written in a layer's pipeline, runs through Macaw.Data.Operations and answers the table the operation answers on the same node; every spatial step is a registered transform declaring its need, and a derived source's function naming one is refused at its line
```

### 5.2 Data steps {#data-steps}

**A layer's pipeline is a list of nodes** (02), run in order over its slot's table by `Macaw.Frame.Pipeline.run(pipeline, table, context)`:
- **The registry is the Frame's operations registry:** `macaw_data`'s own package, `Macaw.Frame.Package` (whose spatial transforms are §5.3's) and the packages the Frame was built with, built once by `Macaw.Data.Operations.registry/1` from the same package list as the layer registry (04 §2) when the Frame's module compiles (01 §2.3). A host's enabled operation packages reach the Frame through the Frame it builds (01 §2.3), never through the application environment.
- **Nodes are checked once, at compile** (`Operations.validate/3`), every fault at its layer's path, so a tick pays no validation (macaw_data spec/04 §3.1; 12).
- **The context** is plain data: `now` the context's now, `schema` the slot's schema (whose declared identity a `window` step's `latest` groups by), `frame` the layer's plot (`%{width, height, center}`), `scale` the `x` scale's kind (the space M4's and LTTB's ladder lies in), `level` the ladder level the last run used, `projection` in a geographic frame, `prepared` what a step's `prepare/3` computed for every layer reading it (a force layout's positions), and `sources`, the other slots' tables by name, for a step that reads a second one (a graph's nodes) (macaw_data spec/04 §3.2).
- **A frame-bound option** (`lttb`'s `n`, `m4`'s `width`) written `"plot"` is the layer's plot width in whole pixels, resolved before the step runs, so a reduction follows the plot when it is resized (macaw_data spec/04 §3.2).
- **A step's fault over its input is a value** (`{:error, faults}` at the step's index, macaw_data spec/04 §3.1): the value holds it at `["layers", i, "data", j | path]` and draws `invalid` over its held drawing (01 §4.3). No step raises on data.

```test:data-steps-rule
a pipeline's nodes are checked once at init and a delivery runs none of the checks; a step refusing its input (a window over a column of no time) is a fault at the layer's step path with the drawing kept; m4 with width plot resolves to the layer's plot width
```

### 5.3 Spatial steps {#data-spatial}

**`Macaw.Frame.Transforms.*` are `macaw_data` transforms that draw**, members of `Macaw.Frame.Package` (macaw_data spec/04 §2; 04 §7.2): each implements `Macaw.Data.Transform` (`name/0`, `options/0`, `needs/0`, `outputs/2`, `run/3`, and `prepare/3` where a layout is shared), and calls the layouts and geo algorithms of `Macaw.Draw` (08, 09):

| Name | Needs | Over |
|---|---|---|
| `tree`, `cluster`, `partition`, `treemap`, `pack` | `[:frame]` | a hierarchy slot (§1.4) |
| `chord`, `sankey` | `[:frame]` | a links slot, and nodes where given |
| `force` | `[:frame]`, with `prepare/3` | a links slot and nodes; one simulation per graph shared by every layer reading it, warm across transitions (01 §3.6) |
| `projection` | `[:projection]` | a `:point` role |
| `delaunay`, `voronoi`, `hexbin` | `[:frame]` | positions in plot coordinates |
| `contour`, `density_2d` | `[:frame]` | positions in plot coordinates, a 2-D estimate on the plot's grid |

- **Pixel binning is spatial:** a hexbin's cells are in pixels, and a continuous layer's drawn reduction to its pixel columns (04) reads the scale, so neither is a data step.
- **Stacking is spatial** (macaw#334 §7): a stacked area or bar stacks its series in the frame's `y` coordinates, in the order and with the offset its layers declare, through `Macaw.Data.Stack`, the one stacking routine of the family (`Macaw.Data.Stack.generate/2`, ported from `Visualize.Shape.Stack`, macaw_data spec/04 §4.8). The layer calls it at draw over its packed columns; it never writes its own. A `stack` step written in a pipeline is still `macaw_data`'s operation and answers the same.
- **A spatial step's name is never a data operation's** (#56). Both kinds resolve by name in one registry, so the frame's two-dimensional density over pixels is `density_2d`, and `density` stays `macaw_data`'s estimate along one field, the violins' and ridgelines'.
- **A spatial step's output is a table** (`outputs/2` its columns: a layout's `x`, `y`, `x0`, `y1`, a path), so a data step may follow it and the layer reads it as columns.

```test:data-spatial-rule
each spatial member declares its need, is refused without it, and lays out its fixture as the Macaw.Draw layout it calls; a stacked area's baselines equal Macaw.Data.Stack.generate/2's over the same series under every order and offset; two layers over one force graph read one simulation
```

```test:data-spatial-names
no spatial step of the frame's package is named as an operation or an aggregate of macaw_data's own registry; the two-dimensional density is density_2d and draws the same rings
```

### 5.4 The per-chunk cache {#data-cache}

**The value carries a `Macaw.Data.Operations.Cache`** (macaw_data spec/04 §1.5), a plain value held from transition to transition, as visualize's compiled chart carried its partials (visualize spec/14 §12.1, #996, D-257):
- **What it holds:** per-chunk parts keyed `{chunk id, version, step key}`: each chunk's extremes for a scale's domain, M4's and LTTB's ladder partials at their level, and each per-row step's output through a chain. It never holds a delivery's rows.
- **How a delivery uses it:** each layer's steps reuse every unchanged chunk's part, compute the parts of new or changed chunks, and merge; the layer's rows equal a run with no cache, given the same ladder level (macaw_data spec/04 §1.5). A live slot whose source appends a chunk a pulse costs that chunk and the merge, not the window.
- **How it is bounded:** after each delivery, `Cache.prune/2` given the slot's table drops the parts of chunks that left it; compaction keeps every part, since it changes no digest.
- **It is carried across a re-layout** (01 §3.4), since a part depends on a chunk and the context it resolved under, not on the plot.

```test:data-cache-rule
over a 50,000-row holding with one chunk appended per delivery, each delivery reuses every unchanged chunk's part and computes only the new chunk's, its layers' rows equal a run without a cache, and the cache holds no part of a chunk that left the table; a resize keeps the parts
```

### 5.5 Shared data work is a derived source {#data-derived}

**Work that several Frames, or several layers on different slots, would repeat is a derived source** (macaw_data spec/02): a trend over twenty values, a per-host health computed once and shown in five places (visualize spec/15 §14, #643). It is defined on the page, at its scope, and each Frame binds a slot to it like any source; its output is reduced to each slot's own budget by the host (§2.4), as visualize's board reduced a virtual source's output per slot (visualize D-230).
- **A derived source's function never sees a Frame's variable,** a selection or a clock (macaw_data spec/02 §2.3): what it depends on is an input, on a page a state source.
- **Joined fields** (a per-identity source's output on its input's rows, `"<id>.<field>"`, macaw_data spec/02 §1.4) are fields of the slot's schema like any other, which a layer's style or `choose` reads by name (visualize spec/15 §14.7).
- **What this replaces:** visualize's virtual sources (`Visualize.VirtualSource`, run by `Visualize.VirtualSource.Engine` in the board process) and their context's variables (visualize D-228, D-229).

```test:data-derived-rule
a slot bound to a derived source draws its output; two Frames over one derived source cost one evaluation per pulse; a joined field is styled by name; a derived source whose function reads a variable is refused by its checker
```

## 6. Interactions write state {#data-interaction}

**Interaction is state, and state is a source** (macaw spec/03): the Frame emits events (01 §5.3), the host applies them to `Macaw.State`, and every component reading the state re-fetches or re-renders. **There is no chart-private interaction holder and there are no board variables** (macaw#334 §7).

### 6.1 A brush writes `window` {#data-brush}

**A finished brush on a cartesian frame's `:time` or `:number` `x` emits `"brush"`, `value: %{from, to}`**, which writes the standard `window` (macaw spec/03 §1.2). The host's `affected/2` then names every slot of the surface whose source has a time window field, each is fetched for the new window, and each reading Frame — the brushed one and every other — draws its new deliveries.
- **The band is in the `x` scale's domain:** two instants (milliseconds since the Unix epoch on the client, ISO 8601 on the wire, `DateTime`s in the state) or two numbers, `from` not after `to`.
- **While it is drawn** the band is the `"<group>.brush"` `:local` key, never a request (01 §5.2): a group of Frames shows one band and the server hears of the window once, at the end (visualize spec/10 §6.4).
- **Rapid brushes are coalesced by the page's pulse**, debounced and ranked (macaw spec/03 §6), not by a Frame: visualize's board debounce (`debounce:`, visualize spec/15 §13.1) is the DAG's.
- **Clearing a band changes nothing:** a click on the plot is a brush too small to keep, and must not throw away a window a person chose (visualize spec/15 §13.1). **A double-click is the deliberate reset:** it emits `"reset"`, `value: nil`, which clears `window` by macaw's rule (03 §5.3); a page control may also reset the window by a cell action on its own state (macaw spec/03 §1.7, `moved`).

```test:data-brush-rule
on a test surface of two Frames over time sources, a brush event on one writes window and both Frames' time slots are re-fetched for the band and drawn from it; a band under five pixels emits nothing; a Frame over a category-only source is neither fetched nor redrawn
```

### 6.2 A click writes `selection` {#data-pick}

**A pick (a click on an item, or Enter on the keyboard's point) emits `"pick"` with the item's declared identity**, which writes `selection` (macaw spec/03 §1.2). Every component on the surface that reads the selection draws it (§7.1): a table highlights the row, another chart its datum, a map its region, none knowing the others.
- **A pick that names nothing** (a row with no declared identity) writes nothing (01 §5.3).
- **Escape, or a click on no item, emits `"pick"` with identity `nil` and value `[]`**, a pick of nothing, which writes nothing by itself; a placement maps it to clearing the selection (`set: "selection", value: {event: identity}`), so the page decides whether a background click clears.

```test:data-pick-rule
on a test surface of a Frame and the built-in table over one source with a declared identity, a pick on a datum writes selection with that identity, and the table renders the row selected; a pick of nothing mapped by a cell action clears it
```

### 6.3 A zoom that needs more detail writes `window` {#data-zoom}

**A zoom is a client transform until it needs more detail** (01 §5.3): within the served window, at a span of at least half of it, the drawn rows already hold what the zoomed plot shows, and the client scales what it drew. Past that — a span under half, or reaching outside the served window — the hook emits `"zoom"`, `value: %{from, to}`, which writes `window` as a brush does, and the slots are fetched at their budgets for the narrower window: a narrower window is served at a finer resolution, so the zoomed plot draws real detail rather than stretched pixels.

```test:data-zoom-rule
a zoom to 60% of the served span emits nothing and redraws on the client; a zoom to 40% emits zoom with the domain, writes window, and the slot is re-fetched at its budget over the narrower window
```

### 6.4 A pan writes the geographic window {#data-pan}

**A geographic frame's pan or zoom ends with `"view"`, `value` the viewport's box** `%{box: %{west, south, east, north}}` in degrees (03 §8), crossing the antimeridian when `west` is east of `east` (macaw_data spec/01 §2.3). It is the `:point` box window `macaw_data` serves (macaw#334 §4): a slot whose source's window field is `:point` asks the box, and a source that honors `:box` serves only the positions inside it.
- **Until the standard `window` takes a box** (01 §9), the Frame declares no `window` write for it, and a placement maps `"view"` to a declared state source the slot's request param is bound to, so a map still fetches what it shows.
- **Tiles are assets, never data:** a basemap follows the viewport through its proxy route (10), never a slot.

```test:data-pan-rule
a view event carries the viewport's box, across the antimeridian too; mapped by a cell action to a state bound into the request, the point slot is fetched for the box and the tiles follow without a fetch of data
```

### 6.5 Linking is the page's {#data-linking}

**Linking charts is the page's state, never chart internals** (macaw#334 §7). Two Frames are linked when they write and read the same state sources: the standard `selection` and `window` by default on one surface, any other through bindings and cell actions, across surfaces through exports (macaw spec/03 §5). A Frame never names another component, never reads another component's value and never holds what another wrote.
- **A value that changes while the page runs is a state source** (macaw_data spec/02 §2.3): a panel's bounds, a threshold a slider moves, the series a legend hides. A Frame reads it through a bound parameter or variable (01 §5.4) or a slot bound to the state, and a control writes it through an event and a cell action.
- **What this replaces:** visualize's interaction holder (`Visualize.Interaction`: its selection, window, variables and links), the board's shared state on its process (visualize spec/15 §13), and board and cell variables (visualize spec/15 §5).

```test:data-linking-rule
a Frame's value holds no reference to another instance, and two Frames on one surface share a selection only through Macaw.State; a threshold bound to a state source moves a rule layer when a control's event sets the state
```

## 7. Reading state {#data-reading}

### 7.1 The selection {#data-selection}

**A Frame draws the selection it is handed, never one it holds**: the host hands the standard `selection` to each cell that reads it through `bound(value, "selection", selection)` (01 §3.5), in the cell's own fields:

```elixir
@type selection :: nil | [%{fields: [String.t()], value: term()}]
```

- **One entry per field of the identity**, in field-name order, each with the fields of the cell's slots that link to it — the field itself and every field the surface's `links` make the same (macaw spec/03 §7) — and the value. A single field's selection is one entry; a composite identity is one per field (visualize spec/10 §21.4, `selection_fields/1`).
- **A row holds the selection** when, for every entry, one of its fields has the entry's value (visualize spec/15 §13.2, D-167). Computed per slot over the packed columns by `Macaw.Frame.Selection.column(table, selection)`, never row by row.
- **A Frame showing the selection** (a row of any slot holds it) draws every data layer's rows through the style grammar's per-datum state (02): a row that holds it `:selected`, every other row `:muted`, the names resolving as every palette name does, so a document or a theme restyles them (visualize spec/15 §13.2, D-171). The state is a column added to the slot's table as a view, never a copy of its rows. **A Frame that does not show it is drawn exactly as before,** byte for byte.
- **The selection is never applied to a fetch by the Frame.** A page that wants a filtered fetch binds a request param to the state (macaw spec/03 §1.4).
- **Until the core hands the selection to cells** (macaw spec/03 §1.7, 01 §9), a Frame draws none.

```test:data-selection-rule
handed a single-field selection, rows whose field holds the value draw selected and the rest muted; a composite selection is held only by rows holding every field; a linked field holds it as the canonical one does; a selection no row holds leaves the drawing byte for byte as before; the state column is computed from the packed columns without Table.get/2
```

### 7.2 The window {#data-window-read}

**The Frame reads `window` only through its deliveries** (§3.2): it never receives the window as a value, so a Frame over a source with no time window field is untouched by it, and a Frame over one draws whatever its slot was fetched for.

### 7.3 Links and exports {#data-links}

- **Links are the surface's** (macaw spec/03 §7): the host applies them when it writes `selection` and when it hands it to a cell (§7.1), so a Frame never reads a `links` declaration. visualize's `Visualize.Board.link/2` and `linked/2` are the core's here.
- **Cross-surface reads go through exports** (macaw spec/03 §5): a Frame binds a parameter, a variable or a slot to another surface's export as it binds a state source of its own surface; it never reads another surface's internals.

### 7.4 Preferences {#data-preferences}

**The viewer's preferences reach the Frame in its context** (macaw_component spec/02 §2), never as settings or state the Frame writes:
- **`zone`** is the time zone a time scale shows its ticks and labels in, written into every `:time` scale that names no zone of its own when the Frame compiles; a scale naming its own keeps it (visualize spec/15 §1.5, D-115). The data stay in UTC.
- **`units`** is the unit system a quantity is shown in (06's quantity display, visualize D-138, D-156).
- **`theme`** is the theme every role, style and palette name resolves against (02, macaw_layers spec/04).

A change of any is a new context; the host initializes the value again (01 §9's carry).

```test:data-preferences-rule
a time axis with no zone of its own labels in the context's zone, one naming its own keeps it, and the rows stay UTC; a latency in milliseconds is shown in the context's unit system
```

## 8. Live data and its cost {#data-live}

### 8.1 Pulses {#data-pulses}

**Live data reaches a Frame as deliveries, one transition per slot per pulse** (01 §3.3): pushing, polling, pooling and finishing are the host's (`Macaw.Data.Monitor`, macaw_data spec/01 §6.3; macaw_live spec/03), and a delivery that does not change its slot's table draws nothing (01 §3.3). **The document compiles once per document change, never per pulse** (macaw#334 §9): a pulse is data steps through the cache, a realization of the scales that moved and a draw of the regions that read them.
- **Backpressure is the host's.** A Frame slower than its source's pulses is handed the latest delivery of each slot, never a queue of them (macaw_live spec/02), as visualize's cell coalesced its mailbox (visualize spec/15 §8.3).
- **Hover stays on the client.** Only intent that changes what is asked — a finished brush, a zoom needing detail, a pan, a pick — reaches the server (macaw#334 §9).

### 8.2 The viewport: a streaming window {#data-viewport}

**A frame with a viewport** (a scale windowed to the newest span of its slot's data, 02, 03; visualize spec/14 §12.5) reads the window field's newest reading from the packed column — the last row of a table sorted by it (§4.2) — and the rows inside the span by a binary search over the sorted chunks, so its cost follows the chunks the span touches, not the rows held. **A 16× window adds under 60,000 reductions to a delivery** of a viewport chart against the same chart over its plain window (macaw#334 §9, macaw_data#294), pinned in 12 with the milliseconds reported beside it.

```test:data-viewport-rule
a viewport line over a holding 16 times its span costs at most 60,000 reductions more per delivery than over a holding of its span alone, reported with milliseconds; reading the newest reading touches the last chunk only
```

### 8.3 The carried budgets {#data-carried-budgets}

The data path of a Frame is held to visualize's measured budgets (visualize spec/12, D-202), pinned in 12 and run against both canvases and SVG:
- **an interactive grid of 2,500 keyed items redraws one move in at most 100 ms on the server and at most 200 KB of changed dynamics on the wire;**
- **compile once:** a delivery of an unchanged schema at an unchanged size never compiles, which 12 counts;
- **packed columns:** no per-row read on a delivery's path (§4.2);
- **parity:** the same designs on the same data cost no more through `macaw_frame` than through visualize (12).

```test:data-carried-budgets-rule
over the parity fixtures, a delivery compiles nothing at an unchanged size and schema, and the 2,500-item grid's move stays under 100 ms of server work and 200 KB of changed dynamics, measured as 12 says
```

## 9. What data and state need from the contract {#data-contract-needs}

The data side of 01 §9's table, each with its behavior until it lands:

| Need | Until it lands |
|---|---|
| a slot's reducer in its request (§3.3) | the host's default reducer reduces every slot; a continuous layer's drawn reduction keeps each pixel column |
| the device pixel ratio in the context (§2.5) | budgets count CSS pixels |
| `window` taking a numeric range and a `:point` box (§6.1, §6.4) | a brush over a number `x` and `"view"` are mapped by a cell action to a declared state bound into the request |
| the selection handed to a cell in its fields (§7.1) | a Frame draws no selection |
| re-initializing with the value replaced, for a schema or preference change (§4.3, §7.4) | a re-initialized Frame starts cold and draws at its first delivery |

```test:data-contract-fallbacks
with none of the additions present, a fixture of each case fetches, draws and emits as the second column says
```

## Decisions made in this file {#data-decisions}

- **A slot whose layers need every row answers `nil` from `budget/3`,** which the host reads at its ceiling: that is the contract's meaning of `nil` and visualize's `:whole` slot exactly, with no new value.
- **The Frame asks an order only for a layer that sorts and then takes,** since only then does a capped delivery's head matter; any other slot keeps its source's order and pools freely.
- **Stacking is the layer's, through `Macaw.Data.Stack`:** "stacking stays in the frame" (macaw#334 §7) is read as the stacked layer computing its own baselines at draw, while the one stacking routine stays `macaw_data`'s, so the family has one stack, not two.
- **A time scale may take its domain from the delivery's served window,** so a brushed or trailing window is the axis even where data is sparse; this is the data side of a scale key 02 and 03 own, and `:auto` stays as before.
- **Gap breaking segments the layer's path instead of inserting break rows:** an inserted row is a copy of the table, which a packed delivery must never pay for, and the drawn result is the same.
- **A zoom needs more detail below half the served span or outside it:** the drawn rows at a budget of `4 × w` hold at least two rows a pixel column at half the span, so the client's scaling of them is still true; below that, or outside the data, the server must fetch.
- **The selection is handed in the cell's fields,** links already applied by the host, so the Frame holds no `links` and the rule of one place applying links (the surface) holds.
- **The Frame's spatial steps are `macaw_data` transforms in `Macaw.Frame.Package`,** registered from the one package list that builds the layer registry, so a document's spatial steps are validated and run by the same `Operations.validate/3` and `apply/4` as its data steps, and are refused from derived sources by their declared needs.
</content>
</invoke>
