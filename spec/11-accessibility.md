# 11 — Accessibility {#frame-accessibility}

**Accessibility is contract** (frame proposal §8): a Frame's text summary is assembled from its layers' contributions, its keyboard reach is answered by the Frame on the server, its readouts are requested of the page's one announcer, its motion stops for a reader who asks, and a role reads beyond its hue. A layer kind that does not contribute its accessible text fails the layer kit ([04-layer-kinds](04-layer-kinds.md)), as a component that does not fails the component kit.

This file is visualize's accessibility (visualize spec/14 §21, #546, #557–#560, #765, #811, #1070–#1073, D-142, D-198, D-201, D-202, D-278, D-295; spec/10 §17), moved onto Macaw's seams:
- **the announcer is Macaw's**, found and never rendered ([macaw spec/10 §4](https://github.com/dcoai/macaw/blob/main/spec/10-web.md), [macaw_component 02 §8](https://github.com/dcoai/macaw_component/blob/main/spec/02-rendering.md)); visualize's own `VisualizeAnnouncer` is not carried over;
- **a Frame is one visual**, its design's frames summarized in drawing order ([02-document](02-document.md) §4);
- **the keyboard's moves are answered by the Frame's contained value** ([01-components](01-components.md)), over the event path of `macaw_live` ([macaw_live 05](https://github.com/dcoai/macaw_live/blob/main/spec/05-client.md)), never by a board cell.

| Module | What it is | From visualize |
|---|---|---|
| `Macaw.Frame.Summary` | the text summary of a realized Frame: its name, kind, series, rows, axes and extremes, and its sentences (§2) | `Visualize.Chart.Summary` |
| `Macaw.Frame.Summary.Points` | a layer's points read once per series, built only when asked (§5) | `Visualize.Chart.Summary.Points` |
| `Macaw.Frame.Summary.Identities` | the rows of a layer read by identity (§5.2) | `Visualize.Chart.Summary.Identities` |
| `Macaw.Frame.Summary.Table` | the data-table fallback (§4) | `Visualize.Chart.Summary.Table` |
| `Macaw.Frame.Placements` | each item placed once, shared by the drawing and the keyboard (§5.5) | `Visualize.Chart.Placements` |
| `Macaw.Frame.Reach` | the keyboard's points held on the server, answered one at a time (§5) | `Visualize.Chart.Reach`, and the arming and following `Visualize.Visual` does around it |
| `Macaw.Frame.Keyboard` | the keyboard's request and answer, and its hook declared through the component contract (§5.6) | `Visualize.Hooks.Keyboard` |
| `Macaw.Frame.Keyboard.Graph` | a diagram's stops and edges as the keyboard follows them, written for the hook (§5.7) | new: visualize has no move along edges |

## 1. Complete without a socket {#a11y-socketless}

**Every Frame is accessible before any script runs** (frame proposal §8). Its server render ([10-rendering](10-rendering.md)) holds, in every mode a Frame renders in — live, `:socketless`, the print layer, a raster's companion markup:
- **the accessible root** (§3): a name and a description, the description ending with the summary's sentences;
- **the data table** (§4), visually hidden and still read.

**Keyboard reach needs a socket** (visualize #943): a reader's moves are answered by the server (§5). A Frame rendered without one, or in the neutral mode, has no keyboard navigation, and its summary and data table remain the accessible path. A raster (PNG) carries no text of its own: a host that shows one shows the summary beside it as its alternative text, `Macaw.Frame.Summary.text/1`.

```test:a11y-socketless-rule
a Frame rendered :socketless holds its accessible root with the summary in its description and the hidden data table, and declares no keyboard hook; the same Frame live adds the keyboard hook
```

## 2. The text summary {#a11y-summary}

### 2.1 What it is {#a11y-summary-what}

`Macaw.Frame.Summary.new/1` reads a realized Frame — its compiled value over its latest deliveries ([02-document](02-document.md) §12) — into `%Macaw.Frame.Summary{name, frames}`, each of the design's frames in drawing order (`z`, ties by name) as `%{name, kind, series, rows, axes, extremes, panels}`: what a screen reader says for the Frame, **generated rather than written**, so every Frame has one and it follows the data. `text/1` writes it as sentences.

- **The name** is the design's `meta.name`, resolved, else the first frame's kind with its first letter capitalized (`"Line chart"`): every Frame is named.
- **It is assembled from the layers' contributions** (§2.2), never from a list of kinds this file holds, so a registered kind summarizes itself.
- **It is re-derived on each realization** that changes its rows, its domains or its extremes, and never on a hover or a move: a delivery re-maps one slot and the summary of the next render reads it ([05-data-and-state](05-data-and-state.md)).
- **Its values are written as their axes write them** (§2.4), in the viewer's unit system and zone, read from the context's preferences ([macaw_component 02 §2](https://github.com/dcoai/macaw_component/blob/main/spec/02-rendering.md)).

```test:a11y-summary-what-rule
a Frame with no meta.name is named by its kind; a delivery that moves the maximum changes the summary's extremes on the next render; the summary of a design with a registered test kind uses that kind's contribution
```

### 2.2 A layer's contribution {#a11y-contribution}

Each layer kind contributes to the summary through its kind module's `summary/3`, answering `%Macaw.Frame.Layer.Summary{}` ([04-layer-kinds](04-layer-kinds.md) §1.11, which owns the struct). This file reads its fields so:

| Field | What the summary takes from it | visualize's rule it carries |
|---|---|---|
| `auxiliary` | `true` for a layer that annotates rather than draws data (a rule, a band, an x band, a text, tiles): its rows are not counted and it names no kind | the data marks of spec/14 §21.1 |
| `kind` | the word it names its frame by when it is the first data layer, given its model and its steps (`"line chart"`, `"stacked area chart"`, `"grouped bar chart"`, `"heatmap"`, `"donut chart"`) | the first-data-mark rules |
| `series` | its series values in order, by declared names | the series rule |
| `count` | the rows it placed, and so its rows' count; the noun they are called by (`"points"`, `"bars"`, `"cells"`, `"slices"`, `"readings"`, `"shapes"`) follows from its kind | the rows' nouns |
| `extremes` | per series, what is measured (the value channel's field's label) and the rows holding the least and greatest reading, each with where it is (its where channel's reading) | the value and where-a-row-is tables |
| `reach` | the items the keyboard visits (§5) | the points |

**A step contributes too.** A spatial step that lays out the rows ([02-document](02-document.md) §5.4) names the Frame by its layout when it is in a data layer's pipeline, ahead of the layer's own phrase: `"tree diagram"`, `"dendrogram"`, `"circle packing"`, `"treemap"`, `"sunburst"` (a partition under an arc), `"icicle"`, `"chord diagram"`, `"Sankey diagram"`, `"network graph"`, `"contour plot"`, `"density contour plot"`, `"hexbin chart"`, `"Voronoi diagram"`, `"triangulation"`; a `bin` operation names a `"histogram"`, a `spectrum` a `"spectrum"`. Each spatial transform of `macaw_frame`'s package declares its phrase; a data operation's is this table's.

**The kind is the first rule that holds:** a `"geographic"` model is a `"map"`; a data layer whose kind contributes `"gauge"` (the needle) makes a gauge; a layout step's phrase; in a `"polar"` model the first data layer's polar phrase (`"radar chart"`, `"radial bar chart"`); the first data layer's phrase; otherwise `"chart"`.

```test:a11y-contribution-rule
an area layer over a stack step is a stacked area chart; a treemap step names a treemap; a polar line is a radar chart; a frame whose only layers are auxiliary is a chart; every first-cut kind answers its contribution
```

### 2.3 Series, rows, axes and extremes {#a11y-summary-parts}

- **The series** are, in order of first appearance, the series readings of every data layer that has them, a stacked layer's keys, and the value's name of every other layer that draws at least one number; one name is said once.
- **The rows** are the first data layer's rows, else the largest layer's, called by its noun.
- **An axis** says its title and its scale's domain: least to greatest for a numeric or time scale, its categories for a band or ordinal one (all up to ten, else how many with the first and last). Its title is the label anchored at the axis, else the measure's label (from the axis's measure or the bound field's schema), else the fields the layers bind to the scale, else the scale's name.
- **The extremes** are one highest and one lowest per value the Frame draws, with where each is; layers that draw the same value name through the same scale are one value. A value of one row says that row alone.
- **The panels** of a `"facet"` model are counted with the field they are by (`4 panels by host`).

```test:a11y-summary-parts-rule
a two-series line names both series in order, its bottom axis from its least to greatest time, its left axis's title from the bound field's schema label, and one highest and one lowest y with their x; a 26-category band axis says 26 categories with the first and last
```

### 2.4 How a value is written {#a11y-values}

A value is written **as its axis writes it**, to four significant digits rather than at the ticks' step, so an extreme is never rounded to a tick (visualize spec/14 §21.1):
- on a time scale, the axis's own tick format, in the context's zone;
- on any other scale with an axis, by the axis's explicit `format`, else scaled into its measure's display unit under the context's unit system and followed by its symbol ([06-draw-scales](https://github.com/dcoai/macaw_draw/blob/main/spec/06-draw-scales.md)), else to four significant digits, inside the axis's `prefix` and `unit`;
- a value with no axis, and anything not a number, as plain text;
- **a category value is written by its declared name** where the slot's schema gives one (the `names` fact, [02-document](02-document.md) §7.3), so the summary, the data table, the readout and the legend name a value alike.

```test:a11y-values-rule
an extreme of 1,234.5678 on an axis in ms under :metric reads 1.235 s; a time extreme reads in the context's zone; a category value with a declared name reads by its name in the summary, the table and the readout
```

### 2.5 The sentences {#a11y-sentences}

`text/1` writes, in order: the kind with its series — `Line chart, 1 series (y) of 51 points.`, `Line chart, 4 series: a, b, c and d.` (ten at most, then `and n more`), `Map, 127 shapes.` — then one per axis — `Bottom axis x, from 0 to 50.`, `Left axis day, 7 categories: Mon, …`, in a polar model `Angle axis` and `Radius axis` — then one per extreme — `Highest y 101 at x 41; lowest y 15.96 at x 50.` A design of several frames says each frame's name first (`History: Area chart, …`). The words are English; a host that needs another language supplies its own text through the root's `summary:` option (§3).

```test:a11y-sentences-rule
text/1 of a fixture line chart is exactly "Line chart, 1 series (y) of 51 points. Bottom axis x, from 0 to 50. Left axis y, from 15.96 to 101. Highest y 101 at x 41; lowest y 15.96 at x 50."
```

## 3. The accessible root {#a11y-root}

The element that stands for the Frame says its name and its description (visualize spec/14 §21.2, §21.4, D-201):
- **SVG.** The drawing's `<svg>` is `role="img"` with the name as its `aria-label` and `aria-describedby` naming its `<desc>`, which holds the design's `meta.description` followed by the summary's sentences (a full stop between them when the description has none). A root with a description and no name is labeled by the description. **It carries no `<title>`**, which a browser shows as a tooltip that follows the pointer.
- **A canvas, and a page of stacked layers.** A canvas is an image with nothing in it to read. The element that holds the Frame's layers — the canvas, the backdrop, the static and dynamic SVG ([10-rendering](10-rendering.md)) — is the one `role="img"` element, named and described the same way, its description a visually hidden paragraph it points at; every layer inside it is `aria-hidden="true"`.
- **Ids are the component's**: the description's id is `Context.id(context, "desc")` ([macaw_component 02 §2](https://github.com/dcoai/macaw_component/blob/main/spec/02-rendering.md)), unique to the instance and stable across renders, never a hash of the title that two Frames can share.
- **Options** of the render: `title:`, `description:` and `summary:` (`true` by default; a string replaces the generated text; `false` leaves the design's description alone), so a host may speak another language.
- **Visually hidden** text is hidden by a class of the Frame's generated stylesheet, never a `style` attribute ([macaw_component 02 §5](https://github.com/dcoai/macaw_component/blob/main/spec/02-rendering.md)).

```test:a11y-root-rule
an SVG Frame's root is role img with aria-label the name and aria-describedby its desc holding the description and summary, and has no title child; a canvas Frame's container is the one role img element and its layers are aria-hidden; two instances of one design have different description ids
```

## 4. The data table {#a11y-table}

`Macaw.Frame.Summary.table/2` is the data-table fallback: the rows each data layer draws, one `<table>` per layer, a layer whose table repeats another's (a gauge's fill and needle over one reading) left out (visualize spec/14 §21.3).

- **It is beside the root, never inside it**: a `role="img"` element presents its children as one image, so the Frame's markup places the table after the root, visually hidden and still read.
- Each table has a `<caption>` (the summary's name, then `: <slot>` when there are several tables, then `(the first n of m rows)` when cut short), a header row of `<th scope="col">` cells named by field — the field's schema label where its slot has one — and a row of cells per row.
- **The columns** of a stacked layer are its series, its position field and its value; of a layout, the fields its inline label reads and the field it is sized by; of parallel coordinates, the polyline's `id`, its `dimension` and the reading the `parallel` step placed; of any other layer, the fields its label reads, then its channels' fields in the order `series`, `x`, `x0`, `x1`, `y`, `y0`, `y1`, `angle`, `r`, `start`, `end`, `inner`, `outer`, `value`, `median`, a channel only when it reads through a scale or is a series or a share. A layer with no column has no table.
- **Every value is written as §2.4 writes it**, an absent one as an empty cell, all text escaped.
- **It reads the delivery's packed columns**, never rows through `Table.get/2`, and holds at most `limit:` rows a table (`1000` by default).
- Options: `hidden:` (default `true`), `caption:`, `limit:`.

```test:a11y-table-rule
a two-layer Frame's table is two tables beside the root, each captioned with its slot, headed by schema labels, its values written as the summary writes them; a 5,000-row layer's table holds 1,000 rows and says so in its caption; table/2 reads no row through Table.get/2
```

## 5. Keyboard reach {#a11y-keyboard}

A Frame's points are reachable from the keyboard: **one tab stop** in which the arrow keys move between points and series, Enter picks or clicks, and the page's announcer reads the point. The points are the Frame's, held and answered on the server; the hook sends what the reader asks and marks what the server answers (visualize spec/14 §21.5, spec/10 §17, D-278).

### 5.1 The points {#a11y-points}

The points are, per series in the summary's order (§2.3), the rows of the data layers that draw a value — the rows of one series reading or stacked key, or a layer's rows when it has neither — in data order; layers whose series share a name are one series. **Nothing is sampled**: a 50,000-row series has 50,000 points, and its `i of n` counts each.

- **A point's readout** is `<series>, <i> of <n>: <where>, <value name> <value>` — `y, 3 of 51: x 2, y 54.3` — every value written as §2.4 writes it.
- **A point's position** is the center of what it draws in the Frame's own pixels: its `x` and `y` through the frame's scales (the middle of `x0` and `x1` and `y1` for a bar), moved by the margin. A point in a polar or geographic model, or one whose channels do not place it, has no position: it is read and not marked.

```test:a11y-points-rule
a 50,000-row line has 50,000 points and the 3rd reads "y, 3 of 50000: x …, y …"; a point in a polar Frame has no position and is still read
```

### 5.2 A layer read by identity {#a11y-identity}

A data layer that draws no number — a grid of states, a status strip, a row of glyphs — is reached by its rows' **identity**: the slot's declared identity, never an inferred one, since a pick never infers ([01-components](01-components.md) §5.3; visualize #765, D-198 inferred one, which is not carried over). A slot that declares none is read by the layer's tooltip fields alone. Its rows are a series of their own, named by the layer's `id`, else its slot, else its kind, every row in data order. Each point's position is the center of what it draws; its readout is `<series>, <i> of <n>: <identity>, <tooltip>`, the identity as `field value` (a composite's fields in name order) followed by the layer's tooltip template with the row's fields in it, trimmed — `cells, 41 of 81: col 4, row 4, hidden`.

```test:a11y-identity-rule
a band × band grid of states with a declared identity is one series named by the layer's id, each readout naming its cell's identity and its tooltip text
```

### 5.3 A band grid in two dimensions {#a11y-grid}

A series whose layer places both axes on band scales in a cartesian model is a **grid**: each point carries its cell, its column among the series' distinct x positions and its row among its distinct y positions, and the arrows move by column and row (§5.6). **A point of a layer that declares an event carries its key** — the event, the layer's position and the item's key in the drawing, which the reach uses to find the element and never sends — and Enter on it is that click: it emits what a click on the element emits, the row's declared identity and declared fields, never an ordinal ([01-components](01-components.md) §5.3, [02-document](02-document.md) §5.6).

```test:a11y-grid-rule
in a 9×9 band grid ArrowRight moves to the next cell of the row skipping empty cells and stays at the edge; Enter on a point of a layer with event "cell_click" emits the event a click on that cell emits
```

### 5.4 `Macaw.Frame.Reach`: answered on the server {#a11y-reach}

`Macaw.Frame.Reach` holds a Frame's keyboard points as the summary counts them, **without building them** (visualize #1070, #1071, D-278): `new/2` reads each series' value, series and key columns once from the delivery's packed columns and keeps them indexed; a point is built only when asked for, its position read by index from the placements and its readout written for it alone.

```elixir
@type at :: {non_neg_integer(), non_neg_integer()}
@type move :: :next | :previous | :next_series | :previous_series | :first | :last
             | {:at, {number(), number()}} | {:keyed, term()}

@spec new(realized :: term(), Macaw.Frame.Placements.t() | nil) :: Macaw.Frame.Reach.t()
@spec series(Macaw.Frame.Reach.t()) :: [%{name: String.t(), count: non_neg_integer(), grid: boolean()}]
@spec count(Macaw.Frame.Reach.t()) :: non_neg_integer()
@spec point(Macaw.Frame.Reach.t(), at()) :: map() | nil
@spec move(Macaw.Frame.Reach.t(), at() | nil, [move()]) :: at() | nil
@spec identity(Macaw.Frame.Reach.t(), at()) :: term()
@spec find(Macaw.Frame.Reach.t(), identity :: term()) :: at() | nil
@spec nearest(Macaw.Frame.Reach.t(), {number(), number()}) :: at() | nil
@spec keyed(Macaw.Frame.Reach.t(), term()) :: at() | nil
```

| Function | Contract |
|---|---|
| `new/2` | the Frame's points indexed, none built; `placements` the same realization's, or `nil` |
| `series/1`, `count/1` | each series' name, count and whether it is a grid; how many points in all |
| `point/2` | `%{series, index, text, x, y, row, layer, key, cell}`, or `nil` where there is none |
| `move/3` | the moves folded from a point, or from none, as pressing the keys one after another would: next and previous within the series, the next and previous series at the same index clamped to its points, the ends, each stopping at the ends; the first move from none lands on the first point of the first series; in a grid, next and previous by column and the series moves by row, each to the nearest cell holding a point; a pointer's `{:at, xy}` the point a click there picks, `{:keyed, key}` the point a key names, each keeping the point where none is; `nil` for a Frame with no points |
| `identity/2`, `find/2` | what names a point's row, and the same row in a later realization's reach: the same series' row with the same position reading, found by halving when the series is ordered by it, else the nearest, else the same index clamped |
| `nearest/2` | the point a click at a position picks: the least horizontal distance, then of points within half a unit of it the least vertical; `nil` where no point is placed |
| `keyed/2` | the point whose key names that layer and row |

**Its cost is bounded** ([12-performance](12-performance.md)): over a 50,000-row line, indexing reads each row's value once (visualize measured 168k reductions), an answer is about 0.9k reductions wherever the point is, and finding a row again about 5k. **A Frame indexes its reach only while its keyboard is armed**: the hook arms it on focus and disarms it on blur (§5.6), so a page of Frames pays nothing for points nobody reads, and an armed reach follows each realization by `find/2`.

```test:a11y-reach-rule
over a 50,000-row line, new/2 builds no point, point/2 builds one, move/3 of [:next, :next, :last] lands where three key presses would, find/2 follows a row into a reach with ten more rows, and nearest/2 snaps as the crosshair does; an unarmed Frame holds no reach
```

```test:a11y-reach-cost
indexing a 50,000-row series stays within the reductions bound 12-performance pins, and an answer's reductions do not grow with the series' length
```

### 5.5 Placed once {#a11y-placements}

A point's position is the pixels the drawing places its item at, so a realization that draws the Frame and answers the keyboard places each item once (visualize #811, #1064, D-202): `Macaw.Frame.Placements` holds, for every data layer the keyboard reads in a cartesian model, the layer, its rows and each row's pixels, made as the layer is drawn, and the reach reads positions from it by index. A reader uses an entry only for the same layer over the same rows, and places anything else itself (a facet's panels, a polar model, a layer drawn on the canvas this frame), so the placement is a saving and never a different answer.

```test:a11y-placements-rule
a realization that draws a 2,500-cell grid and answers a keyboard move places each cell once; the points read through the placements equal the points placed again
```

### 5.6 The hook, the request and the answer {#a11y-hook}

**`KeyboardHook`** is a client hook the Frame declares through the component contract (`hooks:`, [macaw_component 01 §1.8](https://github.com/dcoai/macaw_component/blob/main/spec/01-contract.md)) and `macaw_live` mounts ([macaw_live 05](https://github.com/dcoai/macaw_live/blob/main/spec/05-client.md)); its behavior is visualize's (spec/10 §17.3), ported as an asset ([10-rendering](10-rendering.md)).

- **The container is one tab stop**: `tabindex="0"`, `role="group"`, and an `aria-label` of `<name>, chart: arrow keys move between points` where the Frame sets none, re-applied after every patch.
- **The keys:** ArrowRight and ArrowLeft move within the series, ArrowDown and ArrowUp across series at the same index (by column and row in a grid), Home and End to the series' ends; Escape hides the marker and forgets the point; Tab is never handled; blur hides the marker and keeps the point; Enter picks a point, or clicks a keyed one; the Menu key or Shift+F10 at a point whose key carries a context event emits that event. A click on the container picks the nearest point; a click that ends a drag is a brush, not a pick.
- **The request** is the `key` request, carried on the runtime's request path (macaw_live 05 §7), with `{from, moves, seq}`: `from` the point the hook stands on or `null`, `moves` the moves of §5.4 as strings (`"next"`, …, `{"at": [x, y]}`, `{"key": key}`), `seq` a counting number. `Macaw.Frame.Keyboard.request/1` reads it to `{:ok, %{from, moves, seq}}`, each move matched from its string and never made an atom, or `:error`.
- **The answer** is `Macaw.Frame.Keyboard.answer(reach, seq, at)`, `%{seq, at, point, series, points}`, pushed to the hook's element (`Macaw.Frame.Keyboard.payload/1` its JSON form). **At most one request is in flight**: keys pressed meanwhile are joined to the next request, so a reader holding a key is answered once a round trip, never by a backlog. An answer numbered below the last request is dropped; one numbered as the last applied is the server **following** the point into a newer realization: the marker moves and nothing is read.
- **The focus marker is the theme's `"focused"` style**, resolved by the Frame and given to the hook as an attribute, over a 2-unit stroke in the theme's text color, dashed `4 2`.
- **Observation:** a point the keyboard reaches is the `focus_item` observation, and Enter on it `activate`, emitted only where the Frame declares them in `observes` and the host enables them, as a recorded event naming the item and never its row (visualize's `Visualize.Observation`, spec/10 §22, D-300; [macaw_component 01 §1.6](https://github.com/dcoai/macaw_component/blob/main/spec/01-contract.md)).
- **Arming:** the hook sends the `arm` request on focus and `disarm` on blur, and the Frame indexes its reach only while armed (§5.4).
- **Selection is state.** A pick writes the `selection` state source when the design declares `pick` ([02-document](02-document.md) §2.8), through an event the host applies, as a pointer's pick does; Enter on a keyed point emits that layer's event as a click does.

```test:a11y-hook-rule
the hook sends key requests with joined moves while a request is in flight and applies only the newest answer; request/1 refuses a payload with an unknown move string and makes no atom; Enter on a keyed point emits the layer's event with the identity and declared fields a click sends, and no ordinal
```

### 5.7 Along a diagram's edges {#a11y-edges}

A diagram is read by its relations, as a sighted reader follows a flowchart's `yes` branch, not only by its nodes in order (frame proposal #14 item 5, #95). **A Frame that lays out a diagram** — a `layered`, `sequence` or `gantt` step, the diagrams of [13-catalogs](13-catalogs.md) §7.3 — keeps the one tab stop of §5.6, and its keys move over the diagram's **stops** along its **edges**:

| Diagram | A stop | Its edges |
|---|---|---|
| a graph (`layered`: a flowchart, a state, class or ER diagram) | a node, in data order | the edge table's rows, `source` to `target`, in edge order |
| a sequence diagram (`sequence`) | a message, in time order | each message to the next one, labeled by the next one's label |
| a Gantt chart or a timeline (`gantt`) | a task or an event, the bars then the milestones in data order | each dependency, the task to the one that waits on it |

- **Arrows follow edges.** From the stop the keyboard stands on, an arrow key follows one of its **outgoing** edges and Shift with an arrow key one of its **incoming** ones. Of a stop's edges, the arrow takes the one whose direction in the layout — the bearing from this stop's center to the other end's — is nearest the arrow's own (right, down, left, up), among those within 90° of it, ties in edge order. Where none lies within 90°, or the layout places neither end, the arrow takes the edges **in edge order**, the first. **An arrow pressed at the stop a Shift+arrow just came back to takes, of its choice, the edge after the one it came back along**, cycling: so going back and pressing the same arrow again tries the next branch, and every outgoing edge is reached from its node.
- **The announcement.** Each move along an edge announces the edge's label and the stop it reached: `yes, to Ship` along an outgoing edge, `yes, from Ready?` along an incoming one, `to Ship` for an edge with no label. A stop's name is its label's first line, else its id; a message's is the participant it is sent to; a task's its label.
- **A dead end.** At a stop with no outgoing edges an arrow announces that it has none — `Done: no outgoing edges` (`no later message` in a sequence, `no dependent task` in a Gantt chart) — and Shift+arrow at one with no incoming edges `no incoming edges` (`no earlier message`, `no prerequisite`); the keyboard stays where it is.
- **In order beside it.** The in-order move of §5.1 stays: **PageDown** and **PageUp** move to the next and previous stop in the table's order, **Home** and **End** to the first and last, each announcing the stop's readout and its place, `Ready?, 2 of 5` (a message's `select orders, API to Database`, a task's `Review, 2026-01-09 to 2026-01-11`). The first arrow or in-order key from no stop lands on the first stop. A diagram's arrow keys follow edges, so they do not also move across series, and a diagram is one series of stops.
- **Cycles never trap focus.** Following edges around a cycle only moves within the tab stop; the in-order keys, Escape (which forgets the stop, §5.6) and Tab (never handled) always leave it, and the edge after the one just come back along takes an arrow out of a cycle's branch.
- **Focus** announces `<name>: <n> nodes, <m> edges.` (`<n> messages.` in a sequence, `<n> tasks, <m> dependencies.` in a Gantt chart, `<n> events.` in a timeline); the element's `aria-label` is `<name>, diagram: arrow keys follow edges`. Enter, the Menu key and Shift+F10 at a stop are §5.6's at its drawn item, and the focus marker is drawn at the stop's center.
- **Written, answered on the client.** A diagram's stops are few — its nodes, not a series' rows — so the Frame writes its walk on the keyboard element as `data-mw-graph` (`Macaw.Frame.Keyboard.Graph`) and the hook answers every diagram move from it, sending no `key` request and arming nothing. For each stop it writes its drawn item's key (`<frame>.<layer>.<row>`), its center in the drawing's pixels, its name and readout, and its outgoing and incoming edges, each `[stop, direction, label, edge]`: the stop at the other end, the bearing towards it in degrees clockwise from the right (`null` unplaced), the label and the edge's number. It is read from the laid-out tables' columns (`Macaw.Frame.Columns`), the positions folded from their packed buffers: no row is read as a map. A newer realization's walk finds the stop stood on again by its item.

```test:a11y-edges-rule
from the flowchart fixture's decision node Ready?, ArrowUp announces "yes, to Ship" and ArrowDown "no, to Backlog"; Shift+ArrowLeft from Ship announces "yes, from Ready?"; every edge of the fixture is followed by some key from its source
```

```test:a11y-edges-choice
an arrow takes the edge nearest its direction within 90°, ties in edge order; with none within 90° or no positions it takes the first in edge order; after Shift+arrow back along an edge the same arrow takes the next edge of its choice
```

```test:a11y-edges-dead-end
at Done, which has no outgoing edges, ArrowRight announces "Done: no outgoing edges" and the keyboard stays on Done; Shift+ArrowLeft at Start announces "Start: no incoming edges"
```

```test:a11y-edges-cycle
following Ready? → Backlog → Ready? around the fixture's cycle keeps returning, and from any stop of the cycle the next branch, PageDown, Home and Escape each leave it; the hook handles no Tab
```

```test:a11y-edges-order
PageDown and PageUp move through the stops in order announcing "Ready?, 2 of 5", Home and End to the ends, and the first key from no stop lands on the first stop; a diagram Frame is named "<name>, diagram: arrow keys follow edges" and a chart keeps its name
```

```test:a11y-edges-messages
in the sequence fixture the arrows walk the messages in time order, "select orders, to Database" after "GET /orders", and the last message announces "no later message"
```

```test:a11y-edges-dependencies
in the Gantt fixture an arrow from Design follows its dependency "to Review" and on to Ship, the milestone, and Shift+arrow walks back "from Test"
```

```test:a11y-edges-written
the keyboard element of a diagram Frame in live mode carries data-mw-graph with each stop's item, center, name, readout and edges, read by column with no row read as a map; a chart writes none; the hook reads it and answers diagram keys without a key request
```

```test:a11y-edges-golden
a scripted walk of the keys over the flowchart, sequence and Gantt fixtures announces the golden texts
```

## 6. The announcer's frame side {#a11y-announcer}

**A page has one announcer** — one polite and one assertive live region with fixed ids — found and never rendered by a component ([macaw spec/10 §4](https://github.com/dcoai/macaw/blob/main/spec/10-web.md), [macaw_component 02 §8](https://github.com/dcoai/macaw_component/blob/main/spec/02-rendering.md)). `macaw_live` provides it; standalone, the first hook to announce creates it through the component client's `findAnnouncer()`. The Frame's side:

- **It declares what it announces**: `announces: ["point"]` in its configured declarations ([02-document](02-document.md) §12.3), rendered as `data-mw-announces` on the hook's element, so the announcer drops any other name.
- **It requests, never owns**: the hook calls the component client's `announce(el, {name: "point", text, politeness: "polite"})`, which dispatches `macaw:announce`. The announcer queues, merges, rate-limits (one request per region per 500 ms) and repeats an identical text so it is read again; none of that is the Frame's.
- **What it announces:** on focus, `<name>: <s> series, <n> points.` from the answer's counts; on each answered move, the point's readout. A following answer (§5.6) announces nothing. A diagram's moves announce what §5.7 says, under the same name.
- **It renders no live region** and sets no `aria-live` on any of its own elements.
- **The neutral mode has no announcer**: no hook runs, and the summary and the table are the reading.

```test:a11y-announcer-rule
a Frame declares announces ["point"] and renders it as data-mw-announces; focusing it requests the counts and moving requests the readout through the client's announce under the name point; the Frame's markup holds no aria-live element
```

## 7. Reduced motion {#a11y-motion}

A reader who asks the system for less motion (`prefers-reduced-motion: reduce`) gets **steps instead**: everything drawn at its target at once, and nothing else changes (visualize spec/14 §21.6, #559, #653).

- **A style's motion** — transitions, animations, enter and exit ([02-document](02-document.md) §3.10–§3.12) — runs in the browser and is stopped there: the Frame's generated stylesheet ends with `prefers-reduced-motion: reduce` rules that make every transition instant and stop every animation and entrance, `!important` so no design beats them; the exit hook plays no exit, and the canvas hooks read the media query at each draw and move nothing while it matches. **A design cannot turn this off.**
- **Server easing** — a scale's or a layer's `transition` drawn over successive frames — exists only once the contract carries an easing clock ([01-components](01-components.md) §3.6, §9); until then all motion is the client's and the rule above stops it. Once it exists, it is eased with a duration of `0` under `motion: :reduce`, its states kept so turning motion back on eases on from where the Frame stands. The page's reduced-motion preference reaches the Frame as the context's `motion:` (`:full` or `:reduce`), a contract addition ([01-components](01-components.md) §9); a viewport's scroll is not easing and scrolls under either.

```test:a11y-motion-rule
the generated stylesheet of a Frame with a transition and an animation holds the reduced-motion rules with !important; under motion: :reduce a moving domain draws its target on the tick it changes and resumes easing when motion returns to :full
```

## 8. Status beyond hue {#a11y-status}

### 8.1 Cues {#a11y-cues}

A role is a meaning, and its color one way of saying it. **Each role carries a cue** besides its hue, a glyph and a dash, fixed by the library as the roles' hue order is (macaw_layers 04 §2.3; visualize #560):

| Role | Glyph | Dash |
|---|---|---|
| `"good"` | `:circle` | solid |
| `"warning"` | `:triangle` | `"6 3"` |
| `"bad"` | `:cross` | `"2 3"` |
| `"info"` | `:square` | `"8 3 2 3"` |
| `"neutral"` | `:diamond` | `"1 4"` |

**A layer draws them through the role its datum has**: a field binding on a marker's `shape` or a stroke's `dash` reads the field and passes it through the layer's color scale; a reading the scale maps to a role draws that role's glyph or dash, any other reading the key's own value, and on a shape a reading that is neither a circle ([02-document](02-document.md) §3.2). In a polar model a symbol keeps its glyph at its bent point. Under forced colors the theme's stylesheet maps the furniture to the user's palette, and a role still reads by its dash and glyph (macaw_layers 04 §6).

```test:a11y-cues-rule
a symbol layer with marker shape {:field, "zone"} through an ordinal color scale onto good, warning and bad draws a circle, a triangle and a cross; a stroke dash bound the same way draws the roles' dashes; a polar symbol keeps its glyph
```

### 8.2 Data colors, never alone {#a11y-data-colors}

A data color — a color in a `:term` column, as data holds no color type, or a page's color for a value — is shown only with a non-color cue (a glyph, a label or a dash) and under a contrast guard (macaw_layers 04 §4; visualize D-233): `Macaw.Layers.Theme.data_color/2` answers the literal where it reaches 3:1 against the theme's background, else a fault the Frame reports in its compiled value's faults and draws the theme's neutral in its place. A layer kind that draws a data color declares the cue it draws beside it ([04-layer-kinds](04-layer-kinds.md)), which the layer kit checks.

```test:a11y-data-colors-rule
a rect layer coloring by a :term field of colors whose value is under 3:1 on the background draws neutral and reports the fault at the layer; the kit refuses a kind that draws a data color with no declared cue
```

### 8.3 Facts and value coverage {#a11y-coverage}

What a feed declares about its values is read, never repeated (visualize #643, #759, #863, D-194, D-224, D-225):
- **Declared names** (the `names` fact) label a value in the summary, the data table, the readout, the legend and the tooltip alike (§2.4).
- **Declared measures** (a field's `unit`, `quantity` and `label`) title an axis and write its values, so a reader hears `request time, 0.4 s`, not `latency 0.4`.
- **Coverage.** A mapping by a field — a style chosen by a field's value, a choice of glyph by a field's value — must cover every value the field declares ([02-document](02-document.md) §7.3, `{:uncovered, field, missing}`). A value with nothing to draw would have no cue at all; coverage is what guarantees every declared state reads beyond hue.

```test:a11y-coverage-rule
a status strip whose style mapping covers ok and warning but the schema also declares down is {:uncovered, "state", ["down"]}; with a declared name "Degraded" for "degraded", the summary, the table and the readout say Degraded
```

## 9. What a layer kind owes {#a11y-kind-contract}

A registered layer kind ([04-layer-kinds](04-layer-kinds.md)) passes the layer kit only when it:
- **contributes its summary** (§2.2): every kind answers `auxiliary`, and a data kind its word, series, count and extremes, for every fixture of its tests;
- **places its items for the keyboard** in a cartesian model (§5.5), or says it is read and not marked;
- **draws its role cues** where it draws a marker or a stroke bound by a field (§8.1);
- **declares the cue** beside any data color it draws (§8.2);
- **carries its items' keys** where its layer declares an event, so Enter is a click (§5.3).

```test:a11y-kind-contract-rule
the layer kit fails a test kind that answers no summary contribution, and passes every first-cut kind's fixtures on all five checks
```

## 10. Functions {#a11y-functions}

| Function | Contract |
|---|---|
| `Macaw.Frame.Summary.new/1` | `new(realized)`: the `%Macaw.Frame.Summary{}` of a realized Frame (§2) |
| `Macaw.Frame.Summary.text/1` | `text(summary_or_realized)`: the sentences (§2.5) |
| `Macaw.Frame.Summary.table/2` | `table(realized, opts)`: `{:ok, html}`, the data-table fallback (§4) |
| `Macaw.Frame.Summary.attrs/2` | `attrs(summary, id)`: `[role: "img", "aria-label": name, "aria-describedby": id]` for the element that stands for the Frame (§3) |
| `Macaw.Frame.Summary.description/2` | `description(summary, id)`: the visually hidden description that `attrs/2` points at |
| `Macaw.Frame.Placements.new/1` | `new(realized)`: each data layer's items placed once (§5.5) |
| `Macaw.Frame.Reach.*` | §5.4 |
| `Macaw.Frame.Keyboard.request/1` | §5.6: `{:ok, %{from, moves, seq}}` or `:error` |
| `Macaw.Frame.Keyboard.answer/3` | `answer(reach, seq, at)`: `%{seq, at, point, series, points}` |
| `Macaw.Frame.Keyboard.payload/1` | the answer as the hook reads it |
| `Macaw.Frame.Keyboard.Graph.new/1` | `new(realized)`: a diagram's walk (§5.7), `nil` for a Frame that lays out none |
| `Macaw.Frame.Keyboard.Graph.payload/2` | `payload(graph, name)`: the walk as the hook reads it, `%{"walk", "intro", "out", "in", "stops"}`, `nil` for none |
| `Macaw.Frame.Keyboard.Graph.attrs/2` | `attrs(graph, name)`: `[{"data-mw-graph", json}]`, `[]` for none |

```test:a11y-functions-rule
every function of the table answers its documented shape for a fixture Frame and never raises on generated malformed input
```

## Decisions made in this file {#a11y-decisions}

- **The summary reads 04's `%Macaw.Frame.Layer.Summary{}`**; a spatial step's phrase is declared by the transform itself, and a data operation's (histogram, spectrum) is this file's.
- **A facet model's panels are counted** in its frame's sentence.
- **Keyboard reach samples nothing** (visualize D-278's server reach), as 04's `reach` field and 10 §7.12 also say; the sampled list visualize wrote before #1073 is not carried over, not even in the fallback that writes the points into the drawing.
- **The description's id is the component's `Context.id/2`**, not visualize's hash of the title and description, so two instances of one design never share it.
- **The reach is indexed only while the keyboard is armed** (focus to blur), for every Frame, not only a board cell as in visualize.
- **The data table's headers use the slot schema's field labels** where they exist, so the table, the axis titles and the summary agree.
- **A data color under the 3:1 guard draws the theme's neutral** and reports a fault, rather than drawing an unreadable color.
- **A diagram's edge moves are answered on the client** from the walk the Frame writes (§5.7), not by the server's reach: a diagram's stops are its few nodes, every move must answer at once to be followed edge by edge, and the walk's relations are the layout's, which the reach does not hold. The arrows follow edges and the in-order move takes PageDown, PageUp, Home and End, rather than a mode the reader would have to switch.
- **Reduced motion reaches server easing as the context's `motion:`**, set from the page's preference: a contract addition listed in [01-components](01-components.md) §9, whose fallback is client-only motion.
