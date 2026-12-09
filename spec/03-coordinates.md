# 03 — Coordinate models {#frame-coordinates}

A frame composes layers in **one coordinate system** ([00-overview.md](00-overview.md)); a frame document may hold several frames, each with its own model, drawn by one Frame component under one summary and one keyboard reach ([02-document.md](02-document.md) §4): every layer of a frame is placed by the same scales, projection or layout, drawn under the same axes and legend, clipped to the same plot and hit-tested against the same model. The **coordinate model** is the part of a frame that owns that system. It is pluggable: a model is a registered module implementing one behavior (§1), and the frame asks it, never a `case` over model names, where a channel lands, what furniture to draw and where, what a pointer is over, and what window or selection a gesture writes.

visualize had four frame kinds, `:cartesian`, `:polar`, `:geo` and `:facet`, built into `Visualize.Chart.Frame` and its helpers (visualize spec/14 §4, §4.6). This file splits them along the behavior, adds the **layout** model that visualize expressed as a zero-margin cartesian frame over a layout transform, and lets **facet** wrap any other model rather than only a cartesian one. The scale *math* (the thirteen scales, ticks, axes, formats) is `Macaw.Draw`'s ([06-draw-scales.md](https://github.com/dcoai/macaw_draw/blob/main/spec/06-draw-scales.md)); the projection math is `Macaw.Draw`'s ([09-draw-geo.md](https://github.com/dcoai/macaw_draw/blob/main/spec/09-draw-geo.md)); the frame keys as a document are [02-document.md](02-document.md)'s. What this file specifies is **ownership and placement**: which scales a model builds, how it infers their domains and ranges, where its furniture sits, how it answers a point, and what it writes to the page's state.

| Module | What it is | From visualize |
|---|---|---|
| `Macaw.Frame.Coordinates` | the coordinate-model behavior (§1) and the model registry's lookups (§1.3) | new; the dispatch in `Visualize.Chart.Frame` |
| `Macaw.Frame.Coordinates.Model` | the realized model, the struct every callback after `realize/3` reads (§1.2) | `Visualize.Chart.Frame` (the struct, visualize spec/14 §4.7) |
| `Macaw.Frame.Scales` | scale ownership: realization, inference over packed columns, `:auto` ranges, adoption across frames (§2) | `Visualize.Chart.Frame.Scales` |
| `Macaw.Frame.Furniture` | the grid and the axes placed by a model (§3.1, §3.2) | `Visualize.Chart.Frame.Furniture` |
| `Macaw.Frame.Furniture.Legend` | the legend's layout, extent and omission (§3.3) | `Visualize.Chart.Frame.Legend` |
| `Macaw.Frame.Labels` | the frame's labels at their anchors, and how a text sits on its point (§3.4) | `Visualize.Chart.Frame.Labels`, `Visualize.Chart.Frame.Position`, `Visualize.Chart.Label.Polar` |
| `Macaw.Frame.Clip` | clipping a layer to the plot and culling what a clip would hide (§3.5) | `Visualize.Chart.Frame.Cull`, `Visualize.Chart.Frame.clip_mark/2` |
| `Macaw.Frame.Hit` | hit-testing: the hit index, a pointer resolved to an item, a pixel inverted to a domain point (§4) | `Visualize.Hooks.Tooltip.Items`, `Visualize.Chart.Frame.sync_attrs/1`, `Visualize.Chart.Frame.brush_attrs/1` |
| `Macaw.Frame.Writes` | what a model writes: the `window` and `selection` events, its `:local` keys (§5) | new; replaces `Visualize.Board.Server.brush/2`, `select/2` and the sync bus's payloads |
| `Macaw.Frame.Coordinates.Cartesian` | the cartesian model (§6) | `Visualize.Chart.Frame` (`:cartesian`), `Visualize.Chart.Compiled.Window` (the viewport) |
| `Macaw.Frame.Coordinates.Polar` | the polar model and its bend (§7) | `Visualize.Chart.Frame` (`:polar`), `Visualize.Chart.Mark.Bend` |
| `Macaw.Frame.Coordinates.Geographic` | the geographic model: projection, fit, view (§8) | `Visualize.Chart.Frame` (`:geo`), `Visualize.Geo.Projection`, `Visualize.Geo.Tiles` |
| `Macaw.Frame.Coordinates.Layout` | the layout model: positions assigned by a layout (§9) | new; over `Visualize.Chart.Transform.Layout` and `Visualize.Chart.Transform.Force` |
| `Macaw.Frame.Coordinates.Facet` | the facet model: panels over any model (§10) | `Visualize.Chart.Frame` (`:facet`, `panels/4`) |

## 1. The behavior {#coords-behavior}

### 1.1 Callbacks {#coords-callbacks}

`@behaviour Macaw.Frame.Coordinates`. Every callback is **pure**: no process, no clock, no randomness, no ETS. What varies comes in its arguments. Every callback that can be refused answers `{:ok, _}` or `{:error, faults}`, each fault a `Macaw.Base.Fault` with its path in the frame document; none raises on any input (spec rule: errors are values).

| Callback | Contract |
|---|---|
| `name() :: atom()` | the model's name, unique in a registry (§1.3): `:cartesian`, `:polar`, `:geographic`, `:layout`, `:facet`. A document spells it as a string, read by spelling ([02-document.md](02-document.md)) |
| `keys() :: [{String.t(), Macaw.Data.Operations.Option.t()}]` | the frame keys the model reads beyond the keys every frame has (`margin`, `scales`, `axes`, `legend`, `box`, `cell`, `span`, `z`, `background`, `clip`, `defaults`), each declared as an option is ([macaw_data 04 §1.3](https://github.com/dcoai/macaw_data/blob/main/spec/04-operations.md#operations-options)): `projection` and `fit` for geographic, `layout` for layout, `facet` for facet, `viewport` for cartesian |
| `validate(frame, context) :: [Macaw.Base.Fault.t()]` | the model's own checks of a frame node, after the document type's generic ones: the faults of §6–§10, every one at once, `[]` for a good node |
| `channel_scale(channel, kind, frame) :: String.t() \| :pixels` | the scale family a layer's channel reads through in this model (§2.2), before the layer's own renames; `:pixels` for a channel read as plot pixels |
| `auto_range(scale_name, scale_node, plot) :: {:ok, range} \| :none` | the range of a scale whose `range` is `:auto` (§2.4), or `:none` when the model gives this name no default |
| `realize(frame, inputs, opts) :: {:ok, Model.t()} \| {:error, faults}` | the realized model (§1.2): plot, scales, projection or layout, panels; `inputs` are the layers' rows after their data steps and the deliveries' served facts (§2.3) |
| `context(model) :: map()` | the spatial context the frame's spatial transforms run under ([04-layer-kinds.md](04-layer-kinds.md#layers-pipeline)): `frame: %{width, height, center}`, and `projection` or `prepared` where the model has them |
| `place(model, point) :: {number(), number()} \| nil` | a domain point (the readings of the two position channels) to plot pixels, `nil` for a point the model cannot place |
| `bend(model, element) :: element` | the scene element a layer drew in the model's layout space, turned into plot pixels: the identity for cartesian, geographic and layout; the polar bend (§7.4) for polar |
| `furniture(model, opts) :: {:ok, [Macaw.Draw.IR.Element.t()]} \| {:error, faults}` | the grid, the axes, the legend and the labels as scene elements, placed (§3) |
| `clip(model) :: {:rect, x, y, w, h} \| [clip]` | the plot's clip rectangle in the plot group's own coordinates (§3.5); a facet answers one per panel |
| `invert(model, {px, py}) :: {:ok, domain_point} \| :none` | a plot pixel back to a domain point, where the model's position scales invert (§4.3) |
| `writes(model) :: %{String.t() => :identity \| :window}` | the standard state sources this realized model can write (§5.1) |
| `local(model) :: %{String.t() => atom()}` | the `:local` keys it shares on the client bus under the cell's `sync` group, each with its domain type (§5.2); none without a group |
| `gesture(model, gesture) :: {:ok, Macaw.Component.Event.t()} \| :none` | a finished gesture (a brush, a zoom, a pan) as the event the Frame emits, `value` in domain units (§5.3); `:none` for a gesture the model does not take |
| `summary(model) :: map()` | the model's part of the text summary: its kind word and each axis's description ([11-accessibility.md](11-accessibility.md)) |

```test:coords-callbacks-rule
each of the five models implements every callback; every callback is pure (equal arguments, equal answers, no process started, no clock read); every refusal is a fault value with a path, and over generated frame nodes and inputs no callback raises
```

A model that a frame names but the registry does not hold is `{:unknown, :coordinates, name}` at `["frames", f, "kind"]`, found when the document is validated, never at render.

```test:coords-unknown-model
a frame naming a model the registry lacks is refused at validation with {:unknown, :coordinates, name} at the frame's kind, and nothing renders
```

### 1.2 The realized model {#coords-model}

`%Macaw.Frame.Coordinates.Model{}` is visualize's `%Visualize.Chart.Frame{}` struct (visualize spec/14 §4.7) narrowed to what the model owns:

| Field | Holds |
|---|---|
| `name` | the model's name |
| `frame` | the frame's name in the document, a string |
| `size` | `{width, height}` of the frame's own pixel box (§1.4) |
| `margin` | `%{top, right, bottom, left}` in pixels, after a legend grew it (§3.3) |
| `plot` | `%{width, height}`, the box less the margins |
| `scales` | the realized `Macaw.Draw.Scale` structs by name (§2) |
| `domains` | the extents the model was given rather than inferring: a shared scale's (§2.5) or a viewport's (§6.3); `%{}` when it inferred everything |
| `projection` | a `Macaw.Draw.Geo.Projection` in a geographic model, `nil` otherwise |
| `layout` | the layout's run in a layout model (§9.2), `nil` otherwise |
| `panels` | the facet's panel values in order, `[]` in any other model |
| `inner` | a facet's inner model's name, `nil` otherwise |
| `legend_fit` | `nil`, `%{status: :drawn, entries: n}` or `%{status: :omitted, reason: r, entries: n}` (§3.3.4) |
| `system` | the viewer's unit system the axes read (`:metric`, `:us`, `:uk`, `:as_posted`), from the context's `units` preference ([06-draw-scales.md](https://github.com/dcoai/macaw_draw/blob/main/spec/06-draw-scales.md)) |
| `zone` | the viewer's display zone for time scales, from the context's `zone` preference |

The struct holds no theme, no rows and no scene: those are the Frame's contained value's ([01-components.md](01-components.md)). The model is **rebuilt only when what it owns can change**: on `init` and `size` always, on `delivery` only when a scale it owns infers from that slot or its projection fits it or its layout reads it (§2.3, §8.3, §9.2), never on `render`. A fixed scale is realized once per document change and reused by every later realization.

```test:coords-model-reuse
a delivery to a slot no inferring scale, fit or layout reads leaves the realized model unchanged and realizes nothing; a model whose scales are all fixed realizes them once per document change, counted by realizations
```

### 1.3 The registry {#coords-registry}

Models are members of packages, as layer kinds are ([04-layer-kinds.md](04-layer-kinds.md#layers-registry)): a package's `__members__/0` lists them and the registry is the Frame module's, built from the packages it names in `use Macaw.Frame.Component, packages: [...]`, `macaw_frame`'s own always in ([04-layer-kinds.md](04-layer-kinds.md#layers-registry)); it is never carried in the component context. `Macaw.Frame.Coordinates.fetch(registry, name)` answers `{:ok, module}` or `:error`; two members naming one model are `{[:coordinates, name], {:named_twice, module, other}}` when the registry is built. The five models of this file are `macaw_frame`'s.

```test:coords-registry-rule
the registry holds the five models of macaw_frame's package and the models of the packages listed and no others; a second module naming a model is a fault at build naming both; fetch resolves a name by spelling
```

### 1.4 The frame's box {#coords-box}

A frame's pixel box is resolved before its model is realized, the same way for every model (visualize spec/14 §4.2, #383, #384): `box: [x, y, w, h]` as fractions of the Frame component's measured size (`[0, 0, 1, 1]` by default), or `cell: [column, row]` with `span: [columns, rows]` in the document's `layout` grid of weights (normalized over their sum; the `gap` in pixels taken from the cells, not the grid's outer edges). The pixel box is `[x·W, y·H, w·W, h·H]`; the margins come out of it, so each frame has its own plot. **Margins are pixels and do not scale**: the plot flexes with the size and the furniture's text does not. `Macaw.Frame.Coordinates.box_of(frame, layout, size)` is the one place a cell becomes a box (visualize's `Visualize.Chart.Frame.box_of/3`). Frames draw in `z` order, ties broken by name.

```test:coords-box-rule
a frame's box is its fractions of the size; a cell resolves through normalized weights with the gap taken from the cells; equal weights in two scales give one layout; z orders frames with ties by name; the same design at two sizes draws identical furniture text and two plots
```

## 2. Scale ownership {#coords-scales}

A frame **owns its scales** (visualize spec/14 §4.3, D-60): a scale name belongs to its frame, a layer reads its own frame's scales by name and never builds one, and an axis or a legend draws a scale its frame realized. The model decides which channel reads which scale (§2.2), which ranges are automatic (§2.4) and when a scale is shared (§2.5); `Macaw.Frame.Scales` realizes them through `Macaw.Draw.Scale`'s constructors ([06-draw-scales.md](https://github.com/dcoai/macaw_draw/blob/main/spec/06-draw-scales.md)).

### 2.1 Realization {#coords-scales-realize}

Each scale node is realized once: its kind's constructor; the kind's parameters (`base`, `exponent`, `constant`, `padding`, `padding_inner`, `padding_outer`, `align`, `round`, `unknown`, `zone`); then the domain (§2.3), the range (§2.4), `nice` and `clamp`. On the scale named `color`, and on any scale whose range is a map of colors, an `unknown` the node leaves out is the theme's `axis` role, so a category the domain lacks draws a visible neutral (visualize D-122). A node the constructor refuses (a ramp range on a quantize scale, a color map on a non-ordinal scale, an empty range) is a fault at the node's path, `{:range, reason}`, found at validation where the node alone decides it and at realization otherwise; nothing raises.

```test:coords-scales-realize-rule
each of the thirteen scale kinds realizes from its node with its parameters; an unknown on color defaults to the axis role; a range the kind cannot take is a fault at the range's path from validation or realization, never a raise
```

### 2.2 Which channel reads which scale {#coords-channel-scale}

A layer kind declares each channel's **role** ([04-layer-kinds.md](04-layer-kinds.md#layers-channels)); the model maps a positional role to a scale family. The layer's `scales` node renames a family to another declared scale (`%{"x" => "count"}` sends `x`, `x0` and `x1` through `count`), and its `offset` adds the offset scale inside the band (`x_offset`, `y_offset`). A name the frame does not declare is `{:undeclared, :scale, name}` at the layer's path.

| Channel role | Cartesian, facet over cartesian | Polar | Geographic | Layout |
|---|---|---|---|---|
| `x`, `x0`, `x1` | `x` | `angle` | `:pixels` (from the projection step) | `:pixels` (from the layout) |
| `y`, `y0`, `y1`, `median`, `inner_lo`, `inner_hi`, `outer_lo`, `outer_hi` | `y` | `r` | `:pixels` | `:pixels` |
| `angle`, `start`, `end` | `angle` when declared, else radians | `angle` when declared, else radians | radians | radians |
| `inner`, `outer`, a rose's `value` | `r` | `r` | `:pixels` | `:pixels` |
| `series`, a rect's `value` | `color` | `color` | `color` | `color` |
| a symbol's or circle's `value` | `size` when the frame declares it (a `sqrt` scale to an area or radius), else `:pixels` | the same | the same | the same |
| an arc's `value`, `path` | `:pixels` (a share, a geometry) | the same | the same | the same |

A `{:field, f}` color in a layer's style reads `color`, renamed by the layer's `scales` like any channel (visualize #565, D-143). A channel whose family the frame does not declare is read as pixels. The table is the model's `channel_scale/3`; nothing else in the frame holds it.

```test:coords-channel-scale-rule
each model maps each channel role to the family of the table; a layer's scales rename moves every channel of the family and its style's color; an undeclared rename is a fault at the layer; a channel whose family is undeclared reads pixels
```

### 2.3 Inference {#coords-inference}

A domain of `:auto`, or an extent with `:auto` at one end, is **inferred** from every channel that reads the scale, over the layers' rows after their data steps (visualize spec/14 §4.3, D-62):

- **Only inferring scales read data** (visualize #409). The model gathers columns for the scales that infer and no others, so a frame whose scales are all fixed reads no column to realize.
- **Columns, never rows.** A channel's readings are its column of the layer's table, read through `Macaw.Data.Table.column/2` (or the native extent kernel where present), never row by row through `Macaw.Data.Table.get/2` (macaw_data#294: a per-row read cost 1.25× over 100k rows and broke visualize's viewport budget). A `nil` reading is dropped.
- **A constant is data to inference.** A channel given a number contributes it once the layer has a row; `{:scale, :min}` and `{:scale, :max}` contribute nothing, since they read the domain. A constant on a `text` layer's position feeds the domain and is reported by validation as `{:feeds_domain, scale, n}` (visualize D-124), a warning-level fault the document carries.
- **By kind.** Continuous kinds take the extent `[lo, hi]`; `:diverging` takes `[lo, (lo + hi) / 2, hi]`; `:time` the extent under the values' own ordering; `:quantile` every value as its samples; `:ordinal` and `:band` the distinct values in order of first appearance. A reading of the wrong kind for a time scale is `{[layer, channel], {:reads, :time}}` at realization, a fault the Frame draws as its `error` drawn state, never a raise.
- **`[0, :auto]`** fixes the lower end and infers the upper; `[:auto, hi]` the reverse.
- **A collapsed extent stays `[v, v]`** and maps to the range midpoint (visualize D-49); the model never widens a domain.
- **Nothing bound gives the unit domain:** `[0, 1]` continuous, `[1, 10]` log, `[0, 0.5, 1]` diverging, one day from the epoch for time, `[]` discrete. A frame therefore realizes with no delivery, which is what the first render before data needs.
- **A row a projection clips is still inferred over** (visualize D-130): its other columns feed their domains, so a color domain does not depend on the view.
- **Declared order.** An inferred `:band` or `:point` domain follows its field's declared order: the schema's `order` (a ranking), else its `values` (a listing) ([macaw_data 01](https://github.com/dcoai/macaw_data/blob/main/spec/01-sources.md)). Each observed value takes its declared place, and an observed value the schema does not declare follows them in order of first appearance; a declared value no row holds is not added. A ranking read by a `y` channel is laid out reversed, so its lowest value sits at the bottom of a band `y`, which lists its first value at the top (§2.4); a listing keeps its reading order on both axes, and a ranking runs left to right on `x` (macaw_frame#151).
- **Declared colors.** An `:ordinal` `color` scale with `range: :auto` whose domain is a slot field's declared `values` takes each value's declared color, the page's (the render context's `colors`, carried on the slot's input) else its `status` role's, else the palette position of the value (visualize §4.3, D-224, D-225; a schema holds no color, #123).

```test:coords-inference-rule
an auto domain is the extent, the diverging triple, the time extent, the samples or the distinct values by kind; one end can be fixed; a collapsed extent stays collapsed; nothing bound gives each unit domain; fixed scales read no column; inference reads columns and calls Table.get/2 zero times; a clipped row still feeds its other domains; declared colors fill an auto ordinal color range by position
```

```test:coords-declared-order
a band domain over a field with a declared order lists its observed values in that order, an undeclared one after them, and no unobserved declared value; read by y the ranking is reversed so its first value is at the bottom; a listing keeps reading order on y; on x a ranking runs left to right; a written domain is kept as written
```

### 2.4 Automatic ranges {#coords-ranges}

A `range: :auto` follows the scale's name in the model (`auto_range/3`):

| Name | Cartesian | Polar | Geographic, layout |
|---|---|---|---|
| `x` | `[0, plot.width]` | (none) | (none) |
| `y` | `[plot.height, 0]` for a continuous scale; `[0, plot.height]` for a `band` or `ordinal` one, so categories read top to bottom | (none) | (none) |
| `size` | (none: a `size` scale states its range in pixels) | the same | the same |
| `angle` | (none) | `[start, start + sweep]` in radians clockwise from 12 o'clock, `start: 0`, `sweep: 360` degrees by default (§7.2) | (none) |
| `r` | (none) | `[0, min(plot.width, plot.height) / 2]` | (none) |
| `x_offset`, `y_offset` | `[0, bandwidth]` of the family's outer band scale | the same | (none) |
| `color`, discrete | the theme's series roles in order | the same | the same |
| any `:sequential` or `:diverging` scale | the theme's `sequential` or `diverging` ramp | the same | the same |
| any other name | the span of the first axis naming it (`top`/`bottom` as `x`, `left`/`right` as `y`); else, for a **lane** (a scale an `x`- or `y`-family channel is renamed to), the frame's own automatic range for that family, so `[0, 1]` over a lane spans the plot as `y` does; else `[0, 1]` | the same | the same |

A color range of `{:ramp, name}` spreads an ordinal domain end to end over the ramp, `i / (n − 1)`; `polarity` reorders it (`:higher_is_better` reverses, `:neutral` folds about the middle) (visualize D-143). A range given as a list or a color map is used as it is.

```test:coords-ranges-rule
each auto range is as the table gives per model and name; a band y lists its first category at the top; a size scale with an auto range is a fault at its range; a ramp spreads an ordinal domain end to end and polarity reverses or folds it; an offset scale ranges over its outer band's width; a lane no axis names spans its family's plot range; a given range wins
```

### 2.5 Shared scales across frames {#coords-adoption}

A frame may **adopt** another frame's scale (visualize #384): under a scale name it writes a reference to `frame`'s `scale` ([02-document.md](02-document.md) gives the form), and that name is the same scale. The node is the owner's (kind, `nice`, ticks, declared domain said once); the **domain is shared**, inferred over the channels of every frame taking part; the **range is each frame's own**. A chain resolves to the first declared scale; a cycle is `{:cycle, :scale, name}`; an undeclared frame or scale is `{:undeclared, :frame, f}` or `{:undeclared, :scale, s}`. Resolution is two passes: every frame realizes over its own layers, then each adoption group's domains are united (by extent for continuous, by first appearance for discrete) and its frames realize again with the union in `domains`. Adoption is within one Frame component's document; scales are never shared between components (a page's linked charts share **state**, §5, never scales).

```test:coords-adoption-rule
four frames adopting one y share its inferred domain over all their layers and keep their own ranges; a layer reading an adopted scale declares its field with the owner's type and draws through the Frame; a chain resolves to its owner; a cycle and an undeclared reference are faults at the adopting scale's path; two Frame components never share a scale
```

## 3. Furniture {#coords-furniture}

Furniture is what a frame draws that no layer does: the grid, the axes, the legend and the labels (visualize spec/14 §4.7). It is **placed by the model** and **clipped by nothing**: a frame's `clip` reaches its layers alone. The furniture of a fixed scale is drawn once per document and size change and kept as a static region ([10-rendering.md](10-rendering.md)); the furniture of an inferred scale is redrawn when its domain moves.

The frame's group order is the same in every model: the grid, the layers (a layer kind declaring `order: :beneath` first, the tiles; [04-layer-kinds.md](04-layer-kinds.md#layers-draw)), the axes, the legend, the labels. Grid and axes groups carry `aria-hidden="true"`: the text summary says what they say ([11-accessibility.md](11-accessibility.md)).

```test:coords-furniture-order
every model draws grid, layers (beneath-kinds first), axes, legend, labels in that order; grid and axes are aria-hidden; a frame clip reaches no furniture
```

### 3.1 The grid {#coords-grid}

`grid: true` on an axis draws a line at each of its ticks across the plot (cartesian: the plot's height for a top or bottom axis, its width for a left or right one), in the `grid` style, in one group `class="mw-grid"` behind every layer. Polar grids are §7.3's. Geographic and layout models draw no grid: a graticule is a layer.

```test:coords-grid-rule
a grid line per tick spans the plot across its axis, all in one hidden group behind the layers, in the grid style
```

### 3.2 Axes {#coords-axes}

An axis is `Macaw.Draw.Axis` over the realized scale, oriented by its `side`, with its tick spec, `offset` and the theme applied ([06-draw-scales.md](https://github.com/dcoai/macaw_draw/blob/main/spec/06-draw-scales.md)), placed by the model: in cartesian, `bottom` at `translate(0, plot.height)`, `right` at `translate(plot.width, 0)`, `top` and `left` at the plot's origin. Its **derived defaults** are the model's to compute because they read the model's geometry (visualize D-134): the tick count, when none is given, is the axis's length in pixels at 80 px a tick for a horizontal axis and 35 px for a vertical one, at least 2 and at most 10; the format, when none is given, is `Macaw.Draw.Format.Auto` of the realized scale with that count; with a `measure` (a UCUM unit and quantity) and no format, ticks are written in the display unit that fits the domain under the viewer's unit system and placed at round values in that unit ([06-draw-scales.md](https://github.com/dcoai/macaw_draw/blob/main/spec/06-draw-scales.md), visualize D-138, D-156). An axis whose ticks cannot carry its unit draws a title of the measure's label at the axis title's anchor (§3.4), unless a label of the design already anchors there. The axis group is `class="mw-axis mw-axis-<side>"`.

An axis's identity in a stack is `{scale, side}`: two axes on one scale and side cannot both draw.

Which axes each model takes: cartesian, any side; polar, on `angle` (an arc) and on `r` (a spoke), §7.3, and on any other scale as cartesian; geographic and layout, only on a declared non-position scale (a color scale's axis, rarely wanted), else `{:axis, :model, name}` at the axis's path; facet, the inner model's, drawn per panel.

```test:coords-axes-rule
a cartesian axis sits at its side's translation; the derived count is the axis's length at 80 or 35 pixels a tick clamped to 2..10; the derived format follows the scale; a measure scales ticks into the fitting display unit under the viewer's system; an axis whose ticks can't carry the unit draws the measure's title unless a label anchors there; an axis on a position scale in a geographic or layout frame is refused at its path
```

### 3.3 The legend {#coords-legend}

A frame's legend explains one scale (normally `color`), or a list of declared `values` (visualize spec/14 §4.5, D-194). It is laid out by the frame, so the drawing, the extent, the margin it takes and whether it is drawn come from **one layout** and cannot disagree.

#### 3.3.1 Entries {#coords-legend-entries}

One entry per value of `Macaw.Draw.Scale.ticks/2` of the scale (the domain of a discrete scale, five ticks of a continuous one), or one per declared value with `values` (which wins over `scale`). An entry is a 12 × 12 swatch and, 16 to its right, its label as the axis prints it with the legend's `prefix` and `unit`. The swatch is the scale's value for the entry when that is a color, the fill of the style the value names for a `values` legend, else the theme's series role `i`. A value with a **declared name** in the slot's schema is labeled by the name (visualize D-224, D-225), looked up through the fields the frame's layers show by the legend's scale. Each layer kind says which of its fields those are ([04-layer-kinds.md](04-layer-kinds.md#layers-callbacks)). Every entry's group carries `data-series`, `to_string/1` of the value, the string every element of that series carries, so the legend toggle hides exactly that series.

#### 3.3.2 Placement {#coords-legend-place}

`position` is one of the four corners, `top`, `bottom`, `left`, `right`. Inside the plot (`inside: true`, the default) it sits 8 from the plot's edges: corners and sides stack entries downward, the right-hand ones right to left (the swatch at the edge, the label anchored `end`); `top` and `bottom` lay entries in rows centered on the plot's width, each entry `16 + Macaw.Draw.Text.width(label, font_size, measure)` wide followed by 8. In a margin (`inside: false`) it sits 8 out from the plot's edge on the named side, swatch then label. **A top or bottom row wraps** to the plot's width when `wrap: true` (the default), rows 16 apart, each centered. **A top or bottom margin grows** to hold its legend, `(rows − 1) × 16 + 12 + 8`, and the plot shrinks by the difference; the model realizes once more with the grown margin. `max_label` cuts a label to `max_label − 1` characters and `…`, the full label kept as the entry's `<title>` and `aria-label`. Text widths are the Frame's measurer's (`Macaw.Draw.Text.width/3`, the model's `metrics`, in the legend style's font family, else the theme's), the estimate of 0.6 × the font size per character without one ([07-draw-shapes.md](https://github.com/dcoai/macaw_draw/blob/main/spec/07-draw-shapes.md) §20).

#### 3.3.3 Omission {#coords-legend-omit}

A legend that cannot be laid out in its room is **omitted, not a fault** (visualize D-223, D-231): no group, no margin taken, extent `%{width: 0, height: 0}`. The first reason that holds, in order: `:min_entries` (fewer entries than `min_entries`, 1 by default); `:cell` (wrapping, one entry or the title wider than the plot); `:row` (no wrapping, the row wider than the plot); `:height` (in a top or bottom margin, the grown margin would leave the plot no height); `:width` (in a side margin narrower than 8 plus the legend's estimated width). It is decided at every realization, so a delivery with one series omits a `min_entries: 2` legend and the next with five draws it.

#### 3.3.4 What a frame says about its legend {#coords-legend-fit}

The realized model carries `legend_fit` (§1.2) and `Macaw.Frame.Furniture.Legend.extent/1` answers `%{width, height}` excluding the 8. The Frame exposes both through its drawn state's facts ([01-components.md](01-components.md)), so a page that places a shared Legend ([01-components.md](01-components.md)) when a frame's own is omitted reads them rather than re-estimating text. The legend group is `class="mw-legend"`; each entry `class="mw-legend-item"`.

```test:coords-legend-rule
entries follow the scale's ticks or the declared values; declared names label entries and data-series carries the value; corners stack right to left inside and swatch-first outside; top and bottom rows wrap at the plot's width and grow their margin, realizing once more; max_label cuts with the full label kept; each omission reason holds in its order with no group and no margin; legend_fit and extent come from the one layout
```

### 3.4 Labels {#coords-labels}

A frame label is one text at its anchor (visualize spec/14 §6.3). With `w`, `h` the plot and `m` the margin:

| Anchor | Position | `text-anchor` | Default style |
|---|---|---|---|
| `title` | `(w / 2, −m.top / 2)`, `dy 0.32em` | `middle` | `title` |
| `subtitle` | `(w / 2, −4)` | `middle` | `label` |
| `caption` | `(0, h + m.bottom − 4)` | `start` | `label` |
| axis title, bottom | `(w / 2, h + m.bottom − 5)` | `middle` | `label` |
| axis title, top | `(w / 2, −m.top + 5)`, `dy 0.71em` | `middle` | `label` |
| axis title, left | `rotate(−90)`, `(−h / 2, −m.left + 15)` | `middle` | `label` |
| axis title, right | `rotate(90)`, `(h / 2, −(w + m.right − 15))` | `middle` | `label` |
| frame `top_left`, `top_right` | `(4, 4)`, `(w − 4, 4)`, `dy 0.71em` | `start`, `end` | `label` |
| frame `bottom_left`, `bottom_right` | `(4, h − 4)`, `(w − 4, h − 4)` | `start`, `end` | `label` |
| frame `center` | `(w / 2, h / 2)`: the polar origin in a polar frame | `middle` | `label` |
| data `[a, b]` | `place(model, {a, b})` | `start` | `label` |

The model supplies the two points that differ by model: the **center** (the plot's middle; the polar origin) and **`place/2`** for a data anchor (through `x` and `y`; through `angle` and `r`; through the projection, `[longitude, latitude]`, a clipped point not drawn; through the layout by node identity, `[id]`). An axis title follows the first axis naming its scale (`x` taken as bottom, `y` as left, others bottom when none does). A label's style may set `vertical_align`, `margin_x`, `margin_y` and `text_angle`, applied along the anchor's **outward direction** (away from the plot for titles and captions, into the plot for corners, none for center and data) by `Macaw.Frame.Labels`. `rotate` turns the text about its point, `:tangent` and `:radial` about the model's center with the upright flip.

```test:coords-labels-rule
each anchor lands where the table says in each model; center is the plot's middle and the polar origin; a data anchor goes through each model's place and a clipped point draws nothing; the position keys move along the outward direction; tangent and radial rotate about the center with the upright flip
```

### 3.5 Clipping and culling {#coords-clip}

Layers are **not clipped by default**. With `clip: true` every layer of the frame, its elements and its inline labels, draws only inside `clip(model)`: `[0, 0, w, h]` in cartesian, geographic and layout; `[−w/2, −h/2, w, h]` in the polar model's centered group; each panel's own in a facet (visualize D-212). The clip is on each layer's group (a layer group carrying its own transform is wrapped in a plain group that carries the clip, since a clip is in its element's own user space, visualize D-211), so it travels with every split of a layer across renderers. A clipped frame **culls** before drawing (`Macaw.Frame.Clip`, visualize #839): of a run of path points beyond one edge it keeps the first and last; a shape whose box (widened by twice its stroke width and one pixel) is outside is dropped; what cannot be bounded (a non-translate transform, an effect, a non-numeric width, a moving element) is kept. The culled picture is pixel for pixel the clipped one. A layer kind that clips itself (the tiles) is left as it is.

```test:coords-clip-rule
clip reaches every layer group and its labels and no furniture; the polar clip is centered and a facet's per panel; a transformed layer group is wrapped so the clip stays the plot's; culling keeps run ends, drops shapes wholly outside and keeps what it cannot bound; the culled raster equals the clipped raster
```

## 4. Hit-testing {#coords-hit}

A pointer over a frame is answered **on the client for hover** and **on the server for anything that changes what is asked** ([10-rendering.md](10-rendering.md), [05-data-and-state.md](05-data-and-state.md)): hover never reaches the server.

### 4.1 Keyed elements {#coords-hit-keys}

Every element a layer draws from a row carries its key: the layer group's `data-frame` (the frame's name) and `data-layer` (its position among the frame's layers), and the element's `data-row` (its row's ordinal in the layer's realized rows, before a facet's panel is taken) (visualize D-170). The Frame resolves a key on the server against the realized rows its contained value holds, typed as the delivery holds them, never from the strings the attributes print. A key the value no longer holds (a click on a previous drawing) answers `:none`, and the Frame emits nothing.

```test:coords-hit-keys-rule
every element drawn from a row carries frame, layer and row keys; resolving a key answers the typed row of the realized rows, never the attribute text; a stale key answers none and emits nothing
```

### 4.2 The hit index {#coords-hit-index}

A canvas has no element per datum, so the drawing carries a **hit index** built on the server from the same scene the canvas and the SVG are drawn from (visualize spec/10 §12.5, D-197, `Visualize.Hooks.Tooltip.Items`): one entry per layer with keyed elements, in drawing order, each item its row and its shape in the frame's user units, every group transform composed in:

| Item | Shape |
|---|---|
| `[row, "r", x, y, w, h]` | an axis-aligned rectangle, grown by half its stroke width |
| `[row, "c", cx, cy, r]` | a disc under a uniform scale, grown likewise |
| `[row, "p", x, y, w, h, d, [a, b, c, d, e, f], filled, stroke_width]` | a path: its box, its `d`, the matrix to the frame's units, whether it is filled, its stroke width |

The hit index is **model-independent**: a polar bend, a projection or a layout has already turned every element into plot pixels by the time it is built, so one builder serves every model. The topmost item holding the point wins (the last entry, its last item). The client side lives in the hit-testing hook ([10-rendering.md](10-rendering.md)).

```test:coords-hit-index-rule
the hit index lists exactly the keyed elements of the scene in drawing order with their shapes in frame units, composed through transforms, rectangles and discs grown by half the stroke; a bent, projected and laid-out scene index the same way; the topmost holding item wins
```

### 4.3 Inverting a pixel {#coords-invert}

`invert/2` answers the domain point under a plot pixel where the model's position scales invert: cartesian `x` and `y` that are continuous (`linear`, `time`, `log`, `power`, `sqrt`, `symlog`); polar `angle` and `r` when both are continuous; geographic through the projection's inverse (`[longitude, latitude]`, `:none` outside the sphere); layout and band or ordinal scales `:none`. The model writes the inversion's parameters onto the frame group so hover can run on the client: `data-mw-x="d0,d1,x0,x1,width"` for a linear or time `x` (time in milliseconds since the epoch, the pixels in the component's coordinates including the frame's box offset and left margin), the same for `y` as `data-mw-y`, beside a time scale's `data-mw-x-kind="time"` (or `data-mw-y-kind`) so the client emits instants rather than milliseconds (10 §7.5), and `data-mw-plot="x0,y0,x1,y1"` (visualize D-116, `sync_attrs/1`, `brush_attrs/1`). Only a linear or a time scale writes its parameters, because the client interpolates linearly; any other scale's hover is by item (§4.2) alone.

```test:coords-invert-rule
invert answers the domain point for continuous cartesian and polar scales and through the projection's inverse, none outside or for discrete scales and layouts; data-mw-x and data-mw-y carry exactly the linear interpolation the scale applies, in component pixels, and only for linear or time scales
```

## 5. What a model writes {#coords-writes}

A Frame is a citizen of its surface ([01-components.md](01-components.md)): it changes the page only by **emitting events**, and the host applies them to the page's state ([macaw spec/03 §1.2](https://github.com/dcoai/macaw/blob/main/spec/03-state.md#state-standard), [macaw_component 01 §1.5](https://github.com/dcoai/macaw_component/blob/main/spec/01-contract.md#components-state)). The model decides which writes are possible for a realized frame, and the Frame declares the union over its frames. This replaces visualize's interaction holder, its board's `brush/2` and `select/2`, and the sync bus's pixel-free payloads (visualize spec/15 §13): there is no chart-private interaction state.

### 5.1 Standard writes {#coords-writes-standard}

| Model | `selection` (`:identity`) | `window` (`:window`) |
|---|---|---|
| cartesian | a pick of an element whose row has a declared identity | a brush on a `time` or `number` `x` that reads its slot's window field, finished; a zoom or a pan of that `x` whose new extent needs rows the delivery lacks (§6.4) |
| polar | a pick | none |
| geographic | a pick | a pan or a zoom finished, as a box over the slot's `:point` window field (§8.4) |
| layout | a pick of a node or a link | none |
| facet | the inner model's, the row's identity (the panel value is a field of the row) | the inner model's, shared by every panel |

`writes(model)` answers the map for the realized model: a cartesian frame whose `x` is a band scale writes no `window`; a frame no layer of which reads a slot with a declared identity writes no `selection`. The Frame component's `writes` declaration is the union over its frames at its settings ([01-components.md](01-components.md)).

```test:coords-writes-standard-rule
each model's writes are the table's for a realized frame; a band x writes no window; no declared identity writes no selection; the Frame declares the union over its frames
```

### 5.2 `:local` keys {#coords-writes-local}

What travels between components without the server travels on the client bus as **domain values, never pixels**, so a map and a chart of different sizes and models share a hover (macaw_compose#22, decision 6). This replaces visualize's sync groups (visualize spec/14 §2.9).

The keys are **named by the cell's `sync` setting** ([01-components.md](01-components.md)): a Frame placed with `sync: "ops"` shares the keys below under the group `ops`, and a Frame with no `sync` shares none. Two components share a hover exactly when their placements name one group, which the surface states, so no frame names another.

| Key | Type | Models | Carries |
|---|---|---|---|
| `<group>` | the `x` scale's domain type: `:time` or `:number` | cartesian over a linear or time `x` | the domain value under the pointer, or `nil` |
| `<group>.item` | `:identity` | every model | the declared identity of the item under the pointer, or `nil` |
| `<group>.brush` | `:window` | cartesian over a linear or time `x` | the in-progress brush's extent, so every frame of the group draws the band |
| `<group>.view` | `:box` | geographic | the in-progress view's box during a pan |

A frame **follows** the keys of its group: a `<group>` value draws the crosshair at `place` of that value, a `<group>.item` outlines every element whose row has that identity, a `<group>.brush` draws the band, a `<group>.view` moves a geographic frame's view without a round trip. `:local` keys are page state (macaw spec/03 §2).

```test:coords-writes-local-rule
a frame with a sync group declares the group's keys of the table with their domain types and one without sync declares none; no key's value is a pixel; a hover from a frame of another width lands on the same domain value; following a key draws the crosshair, the outline, the band or the view
```

### 5.3 Gestures as events {#coords-gestures}

`gesture/2` turns a finished gesture, already in domain units from the hooks ([10-rendering.md](10-rendering.md)), into the Frame's event (`instance`, `name`, `value`, `identity`):

| Gesture | Event name | `value` | `identity` |
|---|---|---|---|
| a finished brush on `x` | `"brush"` | `%{from: lo, to: hi}`, in the `x` scale's domain type, ascending | `nil` |
| a zoom or pan of `x` that needs more detail | `"zoom"` | `%{from: lo, to: hi}` | `nil` |
| a reset (double-click on the plot) | `"reset"` | `nil` | `nil` |
| a pick (click, Enter on a focused item) | `"pick"` | the row's declared fields, a list of `[field, value]` pairs ([01-components.md](01-components.md) §5.3) | the row's declared identity, or `nil` |
| a pick of nothing (Escape, a click on no item) | `"pick"` | `[]` | `nil` |
| a geographic pan or zoom finished | `"view"` | `%{box: %{west, south, east, north}}` | `nil` |

The names are the runtime's own and are **reserved**: a layer's declared event may not use them ([04-layer-kinds.md](04-layer-kinds.md#layers-events)). By macaw's rule, an event with an identity writes `selection` and one with no identity and a map or `nil` value writes `window`, each only where the Frame declares the write. A gesture whose extent cannot be inverted (a band `x`, a point off the sphere) is `:none`: nothing is emitted. A brush narrower than one pixel is a pick, not a brush.

```test:coords-gestures-rule
each gesture becomes its event with the value in domain units, ascending; picks carry the declared identity; a gesture that cannot invert emits nothing; a sub-pixel brush is a pick; the five names are reserved
```

## 6. Cartesian {#coords-cartesian}

### 6.1 What it owns {#coords-cartesian-owns}

Position scales `x` and `y`, their offsets `x_offset` and `y_offset`, `color`, and any other scale its axes and layers name. Keys beyond the common ones: `viewport` (§6.3). It is the default model and the one a Sparkline uses ([01-components.md](01-components.md)), with no furniture.

### 6.2 Placement {#coords-cartesian-place}

`place(model, {a, b})` is `{x(a), y(b)}`. Through a `band` scale a position channel lands at the band's center, an edge channel `x0` at the band's start and `x1` at its end (start plus bandwidth); an offset adds the inner band inside it (visualize D-109). A reading a scale cannot place (a `nil`, a category outside a band domain) places nothing: a per-row layer drops the row, a path layer breaks there. The default margin is `%{top: 20, right: 20, bottom: 30, left: 40}`.

```test:coords-cartesian-place-rule
position channels land at band centers and edge channels at band edges, offsets inside; unplaceable readings drop a row or break a path; the default margin is 20, 20, 30, 40
```

### 6.3 The viewport {#coords-cartesian-viewport}

`viewport: %{scale: s, span: n}` makes `s` a **streaming window**: on each delivery its domain is `[hi − n, hi]`, `hi` the newest reading of the channels naming `s`, passed through `domains` so nothing is inferred for it (visualize spec/14 §12.5, `Visualize.Chart.Compiled.Window`). It is a property of the realization, not a separate process: a contained Frame realizes per delivery and copy-shifts what it can ([10-rendering.md](10-rendering.md)). A viewport scale moves; its axis redraws per delivery, every other fixed scale's furniture does not. A `viewport` naming no declared continuous scale is `{:viewport, :scale}` at its path. A viewport is not a `window` step: it selects pixels, a window step selects rows ([04-layer-kinds.md](04-layer-kinds.md#layers-pipeline)).

Carried budget: a viewport 16× wider than its plot adds under 60,000 reductions to a delivery transition (about 2 ms on the reference machine), measured on the gate of [12-performance.md](12-performance.md) (visualize spec/12, D-202).

```test:coords-cartesian-viewport-rule
a viewport scale's domain is the newest reading less the span per delivery and is never inferred; only its furniture redraws; a viewport on an undeclared or discrete scale is a fault; a 16x window adds under 60k reductions to a delivery
```

### 6.4 Brush, zoom and pan {#coords-cartesian-gestures}

A frame takes a brush when its document's interaction says so ([02-document.md](02-document.md)) and its `x` is `linear` or `time`, else `{:brush, :x_scale, kind}` at the interaction's path. The brush covers the plot (`data-mw-plot`) and is inverted on the client by `data-mw-x`. A finished brush emits `"brush"` (§5.3); while it moves only `<group>.brush` travels. **Zoom and pan** change the frame's displayed `x` extent on the client (a transform of the plot group, as visualize's zoom hook, visualize spec/10 §5) and reach the server only as intent that changes what is asked: when the new extent reaches outside the delivery's served window, or narrows below half of its span (where the drawn rows, at a budget of `4 × w`, no longer hold two rows a pixel column; [05-data-and-state.md](05-data-and-state.md) §6.3), the Frame emits `"zoom"` with the extent, which writes `window`. A double-click emits `"reset"` (§5.3). A zoom inside what the delivery already holds re-renders nothing on the server.

```test:coords-cartesian-gestures-rule
a brush on a band or log x is refused at the interaction's path; a moving brush sends only the group's brush key; a finished brush emits brush; a zoom within the served window and resolution emits nothing, one beyond it emits zoom with the extent
```

### 6.5 Hit-testing and summary {#coords-cartesian-hit}

Items by the hit index (§4.2); the crosshair's **nearest datum** per series by `x`, from the data arrays the Frame writes for the crosshair hook (each series' `x` values and `y` values in domain units, visualize spec/10 §13.2). The summary names the model "chart" until a layer kind names it ([04-layer-kinds.md](04-layer-kinds.md#layers-summary)) and describes each axis by its title, scale kind and range.

```test:coords-cartesian-hit-rule
the crosshair's nearest datum per series is found by x from the series arrays in domain units; the summary describes each axis by title, kind and range
```

## 7. Polar {#coords-polar}

### 7.1 What it owns {#coords-polar-owns}

`angle` and `r` as position scales, `color`, and any other declared scale. Its furniture, its layers and its grid sit in a group translated to the plot's center, `translate(w / 2, h / 2)`; `R = min(w, h) / 2` is the outer radius. It serves pie and donut, rose, radar, radial bar, gauge and sunburst.

### 7.2 The angle {#coords-polar-angle}

The `angle` scale's range is a **sweep from a start**: `start` (degrees clockwise from 12 o'clock, `0`) and `sweep` (degrees, `360`; negative is counter-clockwise; `0` or beyond a full turn is `{:sweep, value}` at its path), as `[start, start + sweep]` in radians (visualize #390). A **categorical angle** (a `band` scale) widens its range by half a step at each end so band **centers** span the sweep: on a full turn, `step = sweep / n`, range `[start − step/2, start + sweep − step/2]`, so the ring closes with nothing overlapping; on a partial sweep, `step = sweep / (n − 1)`, range `[start − step/2, start + sweep + step/2]`, ends inclusive (visualize #393). An `arc` layer's `start` and `end` read through `angle` when declared, raw radians otherwise, so a partition's angles land where they were computed.

```test:coords-polar-angle-rule
the angle range is the sweep from the start in radians; a zero or over-full sweep is a fault; a categorical angle's band centers span a full turn without overlap and a partial sweep ends-inclusive; arc angles read raw radians without an angle scale
```

### 7.3 Furniture {#coords-polar-furniture}

An axis on `angle` draws an **arc**: the domain line is the arc of the range at the axis's `radius` (a fraction of `R` when at most 1, else user units; `R` when absent), one `A` command with the large-arc flag past a half turn, a circle on a full turn; at each tick a line outward by the tick size and its label beyond it, anchored `middle`, `dy 0.32em`; `grid: true` adds a spoke per tick from `r`'s inner radius to its outer. An axis on `r` draws a **spoke** in the direction its `side` names or its `at` gives (degrees clockwise from 12 o'clock, winning over `side`), ticks across the spoke, and `grid: true` adds an arc over the sweep at each tick's radius (a circle on a full turn). Groups are `mw-axis-angle` and `mw-axis-r`. Every polar coordinate is rounded to six decimals with negative zero folded, so a right angle lands on the axis, and a grid ring of zero radius is not drawn (visualize D-6). An axis on another scale draws as cartesian outside the centered group.

```test:coords-polar-furniture-rule
an angle axis is an arc at its radius, a circle on a full turn, ticks outward and spokes as its grid; an r axis is a spoke by side or at, ticks across and arcs as its grid; coordinates are rounded to six decimals with negative zero folded; a zero-radius ring is not drawn
```

### 7.4 The bend {#coords-polar-bend}

Every ordinary layer is laid out as in cartesian (`x` through `angle`, `y` through `r`) and then **bent** by `bend/2`, a pure function of the layer's scene group, so every renderer draws the same geometry (visualize #391, `Visualize.Chart.Mark.Bend`):

- a point `(a, r)` goes to `(r · sin a, −r · cos a)`;
- a straight segment (`L`, `H`, `V`, a `line` element) is sampled at no more than 2° of angle and bent point by point; a `C`, `Q` or `A` command is sampled along its parameter; `Z` is kept;
- **over a categorical angle a straight segment is a chord**: the two bent points joined by one `L`, so a line over categories is a radar's polygon; a horizontal run (`H`) is still sampled into an arc at its radius;
- a `rect` becomes an **annular sector**, its `x` extent the angles and its `y` extent the radii;
- a `circle` keeps its radius at its bent center; a symbol keeps its glyph at its bent point; a `text` moves to its bent point; a group's `translate` bends as a point.

Layer kinds that are polar already (`arc`, `rose`, `needle`) and `path` (geometry in plot pixels) declare `bend: false` and are drawn as they are ([04-layer-kinds.md](04-layer-kinds.md#layers-callbacks)). An area's default baseline is `r`'s zero clamped to the `r` range. A `line` or `area` over a categorical full-turn angle closes by default (`closed`).

```test:coords-polar-bend-rule
points, sampled segments, curves, sectors, circles, symbols and texts bend as listed; straight segments over a categorical angle are chords and H runs are arcs; polar-native kinds and paths are not bent; the bend is identical on every renderer
```

### 7.5 The ring rule {#coords-polar-ring}

A ring labeled outside itself (`outward` labels, [04-layer-kinds.md](04-layer-kinds.md#layers-label-anchors)) must leave its labels room inside the plot, and nothing in a layer knows where the plot ends (visualize #489). An `r` scale may therefore state its range as **`ring`**, with an optional inner radius (`%{ring: inner}`, `0` by default; written forms in [02-document.md](02-document.md)): the polar model resolves it at realization to `[inner, min(w, h) / 2 − (4 + dr + t + 4)]`, an `inner` under 1 read as that share of the outer radius, where `dr` is the outward label's `dr` and `t` is the Frame's measure (`Macaw.Draw.Text.width/3`, the estimate without a measurer) of the longest label any `outward` label of the frame draws, at its font size. With no outward label it is `[inner, min(w, h) / 2]`. visualize computed this in its gallery (`Examples.Charts.Design.ring_radius/4`); here the model owns it, so a catalog fragment sized for no particular plot keeps its labels inside every plot. Catalog rings state radii as constants through `r` over the domain `[0, 1]`, so `inner: 0.6` is six tenths of the ring.

```test:coords-polar-ring-rule
a ring range resolves to the inner radius and the half-plot less 4, dr, the longest outward label's estimated width and 4; without outward labels it is the half-plot; every catalog ring's labels lie inside the plot measured on the raster with the bundled font
```

### 7.6 Hit-testing, writes and summary {#coords-polar-hit}

Items by the hit index after the bend. `invert/2` answers `(angle, r)` from `atan2` and the distance from the center when both scales invert. A polar frame writes `selection` by a pick and never `window`; it shares its group's `.item` key. The summary's kind word comes from its layers ("pie chart", "donut chart", "rose chart", "radar chart", "radial bar chart", "gauge", [04-layer-kinds.md](04-layer-kinds.md#layers-summary)).

```test:coords-polar-hit-rule
a pick on a bent sector resolves its row; invert answers angle and radius about the center; a polar frame declares selection and its group's item key and no window
```

## 8. Geographic {#coords-geographic}

### 8.1 What it owns {#coords-geographic-owns}

A **projection** and a **view**. Keys beyond the common ones: `projection` (`type`, required, one of `Macaw.Draw.Geo.Projection`'s types; `scale`, `translate`, `center`, `rotate`, `parallels`, `clip_angle`; defaults the projection's own except `translate`, the plot's center), and `fit` (§8.3). It owns no position scales: positions come from the `projection` spatial step ([04-layer-kinds.md](04-layer-kinds.md#layers-pipeline)), which reads the model's projection through its context. It owns `color` and any other non-position scale. It was visualize's `:geo` kind (visualize spec/14 §4.6).

```test:coords-geographic-owns-rule
a geographic frame realizes its projection from its node with translate defaulting to the plot's center; a projection type the drawing library lacks is a fault at its path; it declares no position scale
```

### 8.2 Clipping is the view's {#coords-geographic-clip}

The projection clips: the orthographic drops the far hemisphere and closes its paths along the horizon; a projection without a clip angle cuts at the rotated antimeridian and closes along the map's edge ([09-draw-geo.md](https://github.com/dcoai/macaw_draw/blob/main/spec/09-draw-geo.md)). **A clip hides a row; it does not drop it** (visualize D-130): the row keeps its place with `nil` positions, so inference and the summary read every row whatever the view, and the layers draw nothing for it.

```test:coords-geographic-clip-rule
a row clipped by the projection keeps its row with nil positions, feeds inference and draws nothing; a turning globe keeps each region's inferred color
```

### 8.3 The fit {#coords-geographic-fit}

`fit` sets the projection's `scale` and `translate` to the plot inset by `padding` (pixels, `0`), over the points of a slot's rows **before** any layer's steps: `fields` (`[longitude, latitude]` roles) or `field` (a geometry role, GeoJSON as `Macaw.Draw.Geo.Path` reads it, every position at any depth). One of `fields` and `field` is required: neither is `{:required, "fields"}`, both `{:invalid_for, :fit}` at `field`. `center` and `rotate` are kept, so a tile-aligned Mercator stays tile-aligned. **`min_span`** (meters, `0`): the fitted points gain four more about their bounds' center, half the span north, south, east and west on a sphere of radius 6,371,008.8 m, so the view shows at least that much ground (visualize D-212). A slot not delivered, or with no point, leaves the projection as its keys give it. The fit is re-run on every delivery to its slot and on `size`.

```test:coords-geographic-fit-rule
a fit by points and by geometry sets scale and translate to the inset plot over every position; neither or both keys is a fault; center and rotate survive; min_span widens coincident points to the span on the mean-Earth sphere; no rows leave the projection unchanged; a delivery refits
```

### 8.4 The view and the box window {#coords-geographic-view}

A geographic frame's **view** is its projection's `scale` and `translate` after the fit, moved by pan and zoom. Panning and zooming run on the client (a transform of the plot group) and share `<group>.view` while they move. A finished pan or zoom emits `"view"` with the view's box: the plot's four corners and its edge midpoints inverted through the projection, the box `%{west, south, east, north}` in degrees enclosing them (latitudes clamped to ±90; `west` east of `east` when the box crosses the antimeridian), the shape `macaw_data` serves for a `:point` window field ([macaw_data 01](https://github.com/dcoai/macaw_data/blob/main/spec/01-sources.md#sources-delivery)). A frame writes `window` from it only when a layer reads a slot whose window field is `:point`, so a map over a streaming source of positions asks only for what is in view. A corner off the sphere (an orthographic view showing space) contributes nothing; a view showing no part of the sphere emits nothing.

The server's next realization reads the new view from the Frame's bound state ([05-data-and-state.md](05-data-and-state.md)), never from the hook's transform: the hook's transform is reset when the server's render arrives. **The bound state is the Frame's `view` parameter** ([01-components.md](01-components.md) §2.1): a box, which every geographic frame shows in place of its fit (`Macaw.Draw.Geo.Viewport.fit_box/3` over the plot), so its tiles are covered again at the moved projection's zoom through the proxy route, and a delivery never refits it. **The box is the server's:** the client holds the projection's parameters (`data-mw-projection`), not its inverse, so at the end of a gesture `FrameZoom` sends the declared `"view"` request `{frame, k, x, y}`, its transform of the zoom group, and the Frame answers `%{"box" => box}` (`%{"error" => …}` for a frame it does not hold or a view of empty space): the moved projection is `scale · k` and `k · translate + k · o + (x, y) − o`, `o` the plot's offset in the drawing, and its box is the one `"view"` carries. The hook then emits `"view"` with it. `pan: true` on a geographic frame also declares `"reset"`, which a double-click emits, so a placement can clear the view. The hook's zoom is clamped so the world stays at least one 256-pixel tile wide and the tiles' zoom stays at most the tiles layer's `max_zoom` (`2^8` times the fitted scale without tiles) (macaw_frame#163).

```test:coords-geographic-view-bound
a bound view box realizes the moved projection and a nil view the fit; a view request's transform answers the moved view's box, across the antimeridian too, and an error for an unknown frame; the tiles' zoom follows the bound view; pan on a geographic frame declares view and reset and the view request, and writes FrameZoom with the projection and its clamp; a view of another shape is a fault at settings view
```

```test:coords-geographic-view-rule
a finished pan emits view with the box enclosing the inverted corners and midpoints, crossing the antimeridian as west east of east; window is written only over a point window field; corners off the sphere contribute nothing and a view of empty space emits nothing; the next render is the server's view and resets the client transform
```

#### 8.4.1 The box a point slot is asked {#coordinates-viewport-box}

**The box is what the geographic model asks a `:point`-windowed slot** (macaw_data spec/01 §2.3), computed by macaw_draw's `Macaw.Draw.Geo.Viewport.box/3` ([macaw_draw spec/09 §8.1](https://github.com/dcoai/macaw_draw/blob/main/spec/09-draw-geo.md#geo-viewport-box)). `macaw_data` checks it against the source's schema, so a box over a slot whose window field is not a `:point` is that slot's window fault (`{:invalid_for, type}`), never a silent empty map, and a source that does not honor `:box` is finished to it, both bounds inclusive and `west > east` read as crossing (visualize D-292). visualize asked the box per feed through `Feed.Monitor.box/3`; here the slot's request carries it (05).

```test:geo-viewport-box-request
a geographic frame's point slot is asked the viewport box; a slot whose window field is not a :point answers the window fault rather than an empty delivery; a box crossing the antimeridian serves rows on both sides
```

### 8.5 Tiles alignment {#coords-geographic-tiles}

A frame holding a `tiles` layer ([04-layer-kinds.md](04-layer-kinds.md#layers-tiles)) must be tile-aligned: `type: "mercator"`, `center` latitude `0`, `rotate` tilt and roll `0`; otherwise `{:tiles, :projection, what}` at the layer's `kind`. The zoom the tiles are drawn at is the projection's scale's (`Macaw.Draw.Geo.Tiles`, [09-draw-geo.md](https://github.com/dcoai/macaw_draw/blob/main/spec/09-draw-geo.md)).

```test:coords-geographic-tiles-rule
a tiles layer under a non-Mercator, offset-center or tilted projection is refused at the layer's kind naming what; a Mercator view's tile zoom follows its scale
```

### 8.6 Hit-testing, writes and summary {#coords-geographic-hit}

Items by the hit index; `invert/2` through the projection's inverse, which the Frame writes to the client as the projection's parameters (`data-mw-projection`, the type and its numbers) so the hover's `[longitude, latitude]` is computed there for the `<group>.item` key. A geographic frame writes `selection` and `window` (§5.1) and shares its group's `.item` and `.view` keys. Its summary's kind is "map", its extent the fitted box in degrees.

```test:coords-geographic-hit-rule
the client's inverse from data-mw-projection equals the server's for the five projection families; the summary names a map and its box
```

## 9. Layout {#coords-layout}

### 9.1 What it owns {#coords-layout-owns}

A **layout** assigns the positions: a hierarchy (`tree`, `cluster`, `pack`, `partition`, `treemap`), a graph (`sankey`, `chord`, `force`) and, in the second cut, a layered DAG, sequence lanes, swimlanes, a Gantt grid and a radial tree ([08-draw-layouts.md](https://github.com/dcoai/macaw_draw/blob/main/spec/08-draw-layouts.md)). visualize drew these as a zero-margin cartesian frame whose layers each ran the layout in their own pipeline, with a special rule that a realization ran each `:force` step once for all the layers that shared it (visualize D-132). The layout model makes that rule the model: **the frame runs its layout once**, and its layers read the layout's outputs.

Key beyond the common ones: `layout`, a node of `op` (a spatial transform's name), its options, and its slots: `nodes` (a hierarchy's single slot, or a graph's node slot, optional for a graph) and `links` (a graph's flows). The roles are the proposal's (frame proposal §12): a hierarchy's rows carry `id` and `parent` roles (and `value`); a network's `links` slot carries `source`, `target` and `value`; its optional `nodes` slot carries `id`. The schema's declared identity relates them. The default margin is zero.

```test:coords-layout-owns-rule
a layout frame declares its layout's slots with the roles of the table; a hierarchy reads id and parent from one slot and a graph source, target and value from links and id from nodes; a layout op the registry lacks is a fault at its path
```

### 9.2 One run per realization {#coords-layout-run}

`realize/3` runs the layout once over its slots' deliveries (through `Macaw.Data.Operations.apply/4` with the frame in the context, the transform's `prepare/3` where it has one) and holds the result as the model's `layout`: one table per **output** the layout yields (`nodes`, `links`, `groups`, `chords`), each keyed by the declared identity. A layer in a layout frame reads an output, not a slot (`data: %{"layout" => "links"}` in [02-document.md](02-document.md)'s form), followed by any data steps of its own (a `filter` on `height` keeps the leaves). So the links and the nodes of one graph are one run, and a link's ends are its nodes' positions in every layer. The run is repeated only on a delivery to a slot the layout reads and on `size`, never on `render`.

**A warm layout** (a force simulation) is server work the contained value computes and carries ([01-components.md](01-components.md)): the value keeps each node's `x`, `y`, `vx`, `vy` by identity, and each realization starts from it, reheated to the step's `alpha` (`0.3`) and run at most `ticks` (`3`) iterations at d3's decay, a new node starting at the mean of its laid-out neighbors offset by its spiral position, a gone node forgotten (visualize D-132). A cold realization (a printout, a static render) runs the default 300 iterations from `alpha` 1, a pure function of the input.

```test:coords-layout-run-rule
the layout runs once per realization and every layer reading its outputs sees one result; links end at their nodes' positions; a render runs nothing; a warm force run continues from the carried positions for at most ticks iterations and a cold one is the same graph twice
```

### 9.3 Placement and furniture {#coords-layout-place}

Positions are plot pixels, so every positional channel is `:pixels` (§2.2), and `place(model, [id])` is a node's position by identity (for a data label at a node). The model draws no axes on positions and no grid; it draws a legend on `color` and labels. A layout's own sizing is the plot: `size` defaults to `[plot.width, plot.height]` and a ring's center is the plot's center (visualize #488: size sets a chord's radius, never its center).

```test:coords-layout-place-rule
a data label at a node id lands on that node; layout positions are pixels in the plot; size defaults to the plot and a chord's center stays the plot's whatever its size
```

### 9.4 Hit-testing, writes and summary {#coords-layout-hit}

Items by the hit index; a pick on a node or a link resolves the output row and emits its declared identity (a link's identity is its `source` and `target` pair when the links slot declares none). `invert/2` is `:none`. With a sync group the model shares `<group>.item`, so hovering a node outlines its links in every layer whose rows carry the node's identity as `source` or `target`. Its summary's kind is the layout's ("tree diagram", "dendrogram", "circle packing", "icicle" or "sunburst" by the layer drawing it, "treemap", "chord diagram", "Sankey diagram", "network graph"), its counts of nodes and links, and for a hierarchy its depth.

```test:coords-layout-hit-rule
a pick on a node emits its identity and on a link its source and target; the group's item key on a node outlines its links; the summary names the layout's kind with node and link counts and a hierarchy's depth
```

## 10. Facet {#coords-facet}

### 10.1 What it owns {#coords-facet-owns}

An **arrangement over any model**: small multiples by a field. Key: `facet`, a node of `by` (a role every faceted slot binds, `:category` or `:text`), `columns` (an integer at least 1, `nil` for one row) and `model` (the inner model's name, `"cartesian"` by default; a facet inside a facet is `{:invalid_for, :facet}`). visualize's facet repeated a cartesian frame only (visualize spec/14 §4.6); here the inner model is any registered model, so a grid of small maps or of small pies is the same key.

```test:coords-facet-owns-rule
a facet names by, columns and an inner model defaulting to cartesian; any registered model can be the inner one; a facet of a facet is refused at its path
```

### 10.2 Panels {#coords-facet-panels}

The panels are the distinct values of `by` over every faceted slot's delivery, in order of first appearance (read from the packed column's dictionary for a category column); a frame with nothing delivered has one panel. They tile the plot in `columns` columns and as many rows as they need, each `w / columns` by `h / rows`. The inner model realizes once **per panel plot** with **shared domains**: every inferring scale infers over all panels' rows (the adoption machinery of §2.5 with the panels as its frames), so every panel is drawn to the same axes. A geographic inner model fits all panels' points once and translates per panel. Each panel is a group `class="mw-panel"` translated to its cell, holding the inner model's grid, layers and axes, and its value written at its top-left in the `label` style, by its declared name where the schema has one. The legend and the frame's labels are drawn once over the whole plot. A layer's rows in a panel are those whose `by` reading is the panel's value; the row keys (§4.1) are the layer's realized rows' ordinals, before the panel is taken.

```test:coords-facet-panels-rule
panels are the distinct by values in first-appearance order, one with nothing delivered; they tile in columns; every panel shares inferred domains; a geographic facet fits once; each panel holds its inner furniture and layers and its title by declared name; the legend is drawn once; row keys are ordinals before the panel is taken
```

### 10.3 Hit-testing, writes and summary {#coords-facet-hit}

A point is first resolved to its panel by cell, then to the inner model at the panel's origin. Writes and local keys are the inner model's (§5.1), shared by every panel: a brush on one panel writes one window, drawn on all. The summary says "small multiples of" the inner kind, by the field, and how many panels.

```test:coords-facet-hit-rule
a point resolves to its panel then to the inner model; a brush on one panel writes the one window and draws on all; the summary names small multiples, the field and the count
```

## Decisions made in this file {#coords-decisions}

- **Coordinate models are registered members, like layer kinds.** The proposal makes the models "pluggable inside the Frame"; the registry and `__members__/0` packaging follow macaw_data's operations registry, so a package can add a model the way it adds a layer kind.
- **Model names are atoms; the document spells `"geographic"`.** visualize's `:geo` is not accepted. Migrating stored visualize designs is out of scope (proposal §14).
- **The layout model owns one layout run per realization.** Layers read its outputs through `data: %{"layout" => output}`, so visualize's force-only "one run" rule (D-132) becomes the model. A layout transform in a layer's own pipeline stays legal in any model, since it is a spatial step. [02-document.md](02-document.md) needs the `layout` frame key and the layout-output form of a layer's `data`.
- **Facet wraps any model** through `facet.model`, with domains shared across panels by the adoption machinery.
- **Row keys use `data-layer`, not visualize's `data-mark`,** because a frame composes layers.
- **Client inversion attributes are `data-mw-x`, `data-mw-y`, `data-mw-plot` and `data-mw-projection`.** They replace visualize's `data-vis-sync-x` and `data-vis-brush-*` and keep the same `d0,d1,x0,x1,width` format.
- **The runtime's reserved event names are `"brush"`, `"zoom"`, `"reset"`, `"pick"`, `"view"` and `"locate"`.** visualize reserved `"brush"`, `"select"` and `"pick"`. Here `"select"` is gone, because a pick's identity writes `selection` by macaw's own rule.
- **The window state accepts a numeric range and a `:point` box** (decided; owner's question answered). A cartesian brush or zoom over a `:number` window field writes `window` as `%{from, to}` numbers, and a geographic pan or zoom writes it as `%{box: %{west, south, east, north}}`, the box macaw_data serves for a `:point` window field. Both arrive through the core amendment to macaw spec/03 §1.2 that [01-components.md §9](01-components.md#components-contract-needs) lists, which widens `window` beyond UTC times; a map's view is not made a separate declared state source. **Until the amendment lands, 01 §9's fallback holds:** a brush or zoom over a `:number` `x` declares no `window` write and its event is mapped by a cell action; a geographic Frame declares no `window` write, and its box travels as the `"view"` event and the `:local` `"<group>.view"` key for a cell action to map.
- **The ring rule belongs to the polar model** as an `r` range of `ring`. visualize computed it in its gallery's helper, and a fragment with no size needs the model to compute it.
- **A band or ordinal `y` reads top to bottom.** Its automatic range is `[0, plot.height]`. visualize ran it upward and fixed the range by hand in its horizontal bar preset (visualize spec/14 §15.3). A list of categories reads downward, as a reader reads one. Goldens ported from visualize for a band `y` change accordingly.
- **A symbol's or circle's `value` reads through a `size` scale when the frame declares one.** visualize read it as pixels only, so its bubble chart precomputed radii. A data-driven size now belongs to the design.
- **A zoom reaches the server only when it needs more detail.** That is when the new extent leaves the served window or spans less than half of it, the rule 01, 05 and 10 share (05's decisions give the reason).

## Questions for the owner {#coords-questions}

- Is the layout model's `data: %{"layout" => output}` the form you want in the frame document, or should layout outputs be named derived slots?
