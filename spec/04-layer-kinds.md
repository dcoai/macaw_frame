# 04 — Layer kinds {#frame-layers}

A frame composes **layers** ([00-overview.md](00-overview.md)). A layer is visualize's *mark* (visualize spec/14 §5): it binds fields of its data to the frame's scales and draws them with one of `Macaw.Draw`'s generators, in the frame's coordinate model ([03-coordinates.md](03-coordinates.md)). **A layer is never a component.** It has no region, no budget of its own on the page, no state and no failure isolation: it shares its frame's scales, axes, clip, legend, hit-testing, drawing and text summary.

What a layer can be is a **layer kind**: a registered module implementing one behavior (§1). visualize held a closed list of sixteen mark types in one schema module (`Visualize.Chart.Schema.Mark`) and one dispatch (`Visualize.Chart.Mark`). Here each kind declares its own channels, options, scales, legend and summary contributions, budget, validation and drawing. A new chart type is a package registering kinds (§2), never an edit to a central schema. Every kind passes the **layer kit** (§3), as every component passes the component kit.

This file specifies the behavior, the registry and the kit, every first-cut kind in full (§4), the second cut's kinds as contracts (§5), gap breaking (§6), and how visualize's mark data pipeline splits between `macaw_data` operations and the frame's spatial steps (§7).

| Module | What it is | From visualize |
|---|---|---|
| `Macaw.Frame.Layer` | the layer-kind behavior (§1.1) and the checked layer every callback is given (§1.6) | new; the per-type tables of `Visualize.Chart.Schema.Mark` |
| `Macaw.Frame.Layer.Channel` | a channel declaration: role, types, requirement, scale family (§1.2) | `Visualize.Chart.Schema.Mark` (`@marks`), `Visualize.Chart.Mark.Channels` |
| `Macaw.Frame.Layer.Read` | reading channels from a layer's packed columns through the frame's scales as pixel columns (§1.3, §1.12) | `Visualize.Chart.Mark.Channels`, `Visualize.Chart.Mark.Pixels` |
| `Macaw.Frame.Layer.Device` | device-pixel reduction of straight lines, covered points, provisional parts and the boundary cut (§1.12) | `Visualize.Chart.Mark.M4`, `Visualize.Chart.Mark.Covered`, `Visualize.Chart.Mark.Provisional`, `Visualize.Chart.Mark.Cut` |
| `Macaw.Frame.Layers` | the layer registry: packages, lookup, digest (§2) | new |
| `Macaw.Frame.Layer.Draw` | the drawing rules every kind shares: the group, series, paint, parts, stroke placement, keys (§1.7) | `Visualize.Chart.Mark`, `Visualize.Chart.Mark.Series`, `Visualize.Chart.Mark.Strokes`, `Visualize.Chart.Mark.Styled`, `Visualize.Chart.Mark.Identity` |
| `Macaw.Frame.Layer.Label` | a layer's inline label: anchors, fit, contrast ink (§1.8) | `Visualize.Chart.Mark.Label`, `Visualize.Chart.Label.Polar` |
| `Macaw.Frame.Layer.Tooltip` | a layer's datum attributes, declared events and hover text (§1.9) | `Visualize.Chart.Mark` (tooltip), `Visualize.Hooks.Tooltip` |
| `Macaw.Frame.LayerKit` | the layer kit: the checks, fixtures, `use` (§3) | new; mirrors `Macaw.Component.Conformance` |
| `Macaw.Frame.Layers.Line`, `.Area`, `.Band`, `.XBand`, `.Rule`, `.PercentileBand`, `.Symbol`, `.Circle`, `.Needle`, `.Arc`, `.Rose`, `.Rect`, `.Path`, `.Text`, `.Choose`, `.Tiles` | the first cut's kinds (§4) | `Visualize.Chart.Mark.Shapes`, `Visualize.Chart.Mark.Generic`, `Visualize.Chart.Mark.Tiles`, `Visualize.Chart.Mark` (`:choose`, `:text`) |
| `Macaw.Frame.Gaps` | gap breaking over packed columns (§6) | `Visualize.Board.Rows` |
| `Macaw.Frame.Transforms.*` | the frame's spatial steps as `Macaw.Data.Transform` members (§7.2) | `Visualize.Chart.Transform.Layout`, `Visualize.Chart.Transform.Force`, `Visualize.Chart.Transform.Geo` |
| `Macaw.Frame.Pipeline` | running a layer's steps with the frame's context, once per delivery (§7.3) | `Visualize.Chart.Transform`, `Visualize.Chart.Mark.rows/3` |

## 1. The layer-kind behavior {#layers-behavior}

### 1.1 Callbacks {#layers-callbacks}

`@behaviour Macaw.Frame.Layer`. Every callback is pure (no process, clock, randomness or ETS) and none raises on any input. A refusal is a list of `Macaw.Base.Fault`s, each at its path in the frame document.

| Callback | Contract |
|---|---|
| `name() :: atom()` | the kind's name, unique in the registry (§2); a document spells it as a string, matched by spelling ([02-document.md](02-document.md)) |
| `channels() :: [Channel.t()]` | every channel the kind reads, in order, each a typed declaration with its role (§1.2) |
| `options() :: [{String.t(), Macaw.Data.Operations.Option.t()}]` | the kind's geometry scalars (a bar's corner radius, a needle's width), each declared as a `macaw_data` operation option is ([macaw_data 04 §1.3](https://github.com/dcoai/macaw_data/blob/main/spec/04-operations.md#operations-options)), with its default |
| `models() :: [atom()] \| :any` | the coordinate models the kind draws in: `[:polar]` for the needle, `[:geographic]` for the tiles, `:any` for most |
| `scales(layer, model) :: %{String.t() => String.t() \| :pixels}` | the scale each of its channels reads, by the model's table ([03-coordinates.md](03-coordinates.md#coords-channel-scale)) and the layer's renames; the frame realizes exactly the scales some layer needs |
| `parts() :: [:fill \| :stroke \| :marker \| :font \| :text]` | the style parts the kind draws (§1.7.3); a part a style sets that the kind does not draw is ignored, never a fault |
| `paint() :: :fill \| :stroke \| nil` | which key its series color and default color reach: `:fill` for a filled kind, `:stroke` for a stroked one, `nil` for one that paints nothing of its own (the tiles) |
| `closed?() :: boolean()` | whether its elements are closed shapes, for stroke placement (§1.7.4) |
| `bend?() :: boolean()` | whether a polar frame bends it; `false` for the kinds already polar and for geometry already in pixels ([03-coordinates.md](03-coordinates.md#coords-polar-bend)) |
| `order() :: :beneath \| :normal` | `:beneath` draws before every `:normal` layer of its frame whatever the document's order (the tiles); `:normal` otherwise |
| `targets() :: [:svg \| :canvas \| :binary]` | the renderers it can draw on; a kind drawing text alone or images is `[:svg]` ([10-rendering.md](10-rendering.md)) |
| `validate(layer, context) :: [Fault.t()]` | its own checks of a layer node beyond the generic ones (§1.5) |
| `budget(layer, width) :: pos_integer() \| nil` | its **budget hint**: rows it needs at a plot width in pixels; `nil` for a kind that reads no rows (§1.10) |
| `legend(layer, scale) :: %{fields: [String.t()], swatch: :fill \| :stroke}` | its **legend contribution**: the fields it shows by the scale the legend explains (for declared names, [03-coordinates.md](03-coordinates.md#coords-legend-entries)) and how its swatch reads |
| `summary(layer, table, model) :: Summary.t()` | its **text-summary contribution** (§1.11) |
| `draw(layer, table, model) :: {:ok, Macaw.Draw.IR.Element.t()} \| {:error, [Fault.t()]}` | its **draw into the scene**: one group in the plot's coordinates, before the polar bend, every element keyed (§1.7) |
| `anchor(element) :: {x, y} \| {x, y, radii}` *(optional)* | the inline label's anchor point of one drawn element (§1.8); without it the element's own position |
| `extent(element, at) :: number() \| :none` *(optional)* | the width a label fits into on this element at the label's point (§1.8.2); `:none` fits everything |
| `assets(layer) :: %{proxy_routes: [map()], hooks: [String.t()]}` *(optional)* | media and hooks the kind needs, folded into the Frame's declarations (the tiles' proxy route, §4.16); `%{proxy_routes: [], hooks: []}` without it |

```test:layers-callbacks-rule
every first-cut kind implements every required callback; each callback is pure and answers equal results for equal arguments; over generated layer nodes, tables and models no callback raises and every refusal is a fault with a path
```

### 1.2 Channels: typed slots with roles {#layers-channels}

A channel is a `%Macaw.Frame.Layer.Channel{}`:

| Field | Holds |
|---|---|
| `name` | the channel's name, a string: `"x"`, `"y0"`, `"value"`, `"series"`, `"path"` |
| `required` | `true`, `false`, or `{:unless, [names]}` (required unless all of those are given), or `{:one_of, [names]}` (one of a group is required, a rule's `x` or `y`) |
| `role` | what the reading is: `:position` (placed through a position family), `:edge` (a band's start or end), `:size` (a radius or area, pixels), `:share` (a pie's value), `:angle` (radians unless an `angle` scale is declared), `:radius` (through `r`), `:color` (through `color`), `:series` (read raw, never mapped), `:geometry` (a path in pixels), `:text` (shown) |
| `family` | the scale family a `:position`, `:edge`, `:radius` or `:color` channel reads by default (`"x"`, `"y"`, `"angle"`, `"r"`, `"color"`), mapped by the model ([03-coordinates.md](03-coordinates.md#coords-channel-scale)) |
| `types` | the `macaw_data` types a field read by the channel may hold: `[:time, :number, :category]` for an `x`, `[:number]` for a `y`, `[:category, :text, :number]` for a `series`, `[:term]` for a `path` |
| `constant` | whether a number may stand in for a field (`y0: 0`): `true` for positional channels, `false` for `series` and `path` |
| `scale_end` | whether `{:scale, :min}` and `{:scale, :max}` may be given (§1.3) |
| `doc` | its meaning, for a person |

**Channels declare the Frame's slot roles.** A layer reads a slot ([05-data-and-state.md](05-data-and-state.md)). Every field a layer's channels and its steps' field options read from the slot **before any step derives a column** becomes a **role** of that slot in the Frame's declarations ([macaw_component 01 §1.3](https://github.com/dcoai/macaw_component/blob/main/spec/01-contract.md)). The role's name is the field name the document writes. Its `type` is the intersection of the channels' `types` that read it. `window: true` is set where the frame's viewport or a gap-breaking kind reads it as the time axis (§6). `many: true` is set for a step's list option (`fold`'s `fields`), and `optional: true` where every channel reading it is optional. A surface binds those roles to the source's actual fields, so a design written against `"t"` and `"cpu"` reads a source whose fields are `"timestamp"` and `"load"`, and the kit's `:bindings` check holds the Frame to reading through the bindings. Columns a step derives (a bin's `"x0"`, a stack's `"y1"`, a layout's `"path"`) are the step's outputs ([macaw_data 04 §1.1](https://github.com/dcoai/macaw_data/blob/main/spec/04-operations.md#operations-transform)), not roles. A channel reading one is checked against `Macaw.Data.Operations.outputs/4` when the document is validated.

```test:layers-channels-roles
a layer's channels and step fields declare its slot's roles with the intersected types, window and many and optional as given; columns derived by steps are checked against the steps' outputs, not declared as roles; a binding of the roles to differently named fields draws the same picture
```

```test:layers-channels-types
a field whose schema type is not among a channel's types is refused when the surface binds it, with the role and the type named; a constant on a channel that takes none and a scale end on one that takes none are faults at the channel
```

### 1.3 Reading a channel {#layers-read}

A channel's value in a checked layer is one of `{:field, name}`, a number, or `{:scale, :min | :max}` ([02-document.md](02-document.md) gives the written forms). `Macaw.Frame.Layer.Read` reads it for every row at once, **from the packed column**, **never row by row through `Macaw.Data.Table.get/2`** (macaw_data#294). A `:number` field, and a `:time` field through a time scale, is read where it lies (`Macaw.Frame.Columns.numbers/2`, macaw_data spec/01 §1.1.6) and mapped by `Macaw.Draw.Scale.apply_column/2` to a **pixel binary** in one pass, float64 a row and NaN where unplaced, no value decoded (macaw_frame#62). A `:category` field held as a dictionary of strings, through a band or a color scale, is read from that dictionary: each chunk's entries placed or colored once, then its codes written in one pass over the code buffer (a band's into a pixel binary, NaN where a slot is missing or unplaced; a color's one color a row, `nil` where missing), no string decoded a row (macaw_frame#82). Any other field (a category in another form, a raw reading) is decoded once through `Macaw.Frame.Columns.read/3`:

- a field reads its column, then maps it through the channel's scale when the frame declares that scale, else reads it as pixels;
- a number is the constant, mapped likewise, repeated for every row;
- `{:scale, :min}` and `{:scale, :max}` are the low and the high end of the domain of the channel's own scale (by value where numeric, the first and last member where discrete), mapped like a reading, so `y0: {:scale, :min}` fills to the axis's bottom whatever the domain (visualize #420); a channel whose scale is not declared places nothing;
- `{:scale, :boundary}` is the slot's delivery's `served.complete_until` (the source's claim, below which it expects no further change) through the channel's scale, in plot pixels. It reads no field and feeds no domain. A layer whose channels use it draws **one element, not one per row**, from its slot's first row, and draws nothing with no claim or one the scale cannot place. So a `rule` at `x: {:scale, :boundary}` marks the boundary and an `x_band` from it to `{:scale, :max}` shades what is still settling (visualize spec/14 §5.2, D-274);
- through a `band` scale, a `:position` channel is the band's center and an `:edge` channel its start (`x0`, `y0`) or end (`x1`, `y1`, the start plus the bandwidth); an `offset` adds the inner band (`x_offset`, `y_offset`) inside it (visualize D-109);
- a reading the scale cannot place (`nil`, a category outside the domain) is **unplaced**: the result is a pixel binary holding NaN there, or a float column with an unplaced mask, never a raise.

The read is one pass per channel per delivery, cached in the Frame's contained value until the next delivery to the slot or a change of the scales it read through. A render reads the cache.

```test:layers-read-rule
a field, a constant and a scale end each read through the channel's scale; band positions land at centers and edges at starts and ends; an offset reads inside the band; unplaceable readings are masked; reading a channel calls Table.get/2 zero times and is one pass per channel per delivery
```

```test:layers-read-dictionary
a category column held as a dictionary reads through a band and a color scale from its dictionary, equal to the read by value with missing slots and across chunks, and decodes no column
```

### 1.4 Common layer keys {#layers-keys}

Every layer, whatever its kind, takes the keys of [02-document.md](02-document.md): `kind`, `data` (a slot, a slot with steps, or in a layout frame a layout output), `channels`, `scales` (renames), `offset`, `options`, `style`, `label` (§1.8), `render` (`auto`, `svg`, `canvas`, `binary`), `transition`, `tooltip` (§1.9), `id` (identity in a stack), `frame` (required when the document has several), `defaults`. A kind adds keys only through `options/0` and, for `choose` and `tiles`, through the two kind-owned nodes its section names (`cases`/`else`/`on`, `tiles`). A key a kind does not read is `{:invalid_for, kind}` at its path.

```test:layers-keys-rule
every kind takes the common keys; a kind's options are its declared ones with defaults filled; a key a kind does not read is invalid_for the kind at its path
```

### 1.5 Validation {#layers-validate}

A layer is checked when its document is, every fault at once, in this order: the kind is registered (`{:unknown, :layer, name}` at `kind`); the frame's model is among the kind's `models/0` (`{:invalid_for, name}` at `kind`); required channels are given (`:required` at `channels.<name>`); every given channel is declared (`{:invalid_for, name}`); every option holds its type ([macaw_data 04 §1.3](https://github.com/dcoai/macaw_data/blob/main/spec/04-operations.md#operations-options)); the steps validate against the operations registry with the frame's context ([macaw_data 04 §3.1](https://github.com/dcoai/macaw_data/blob/main/spec/04-operations.md#operations-validate)); every scale a rename names is declared; then the kind's own `validate/2`. Validation never reads data. What only data decides (a reading of the wrong type) is a fault at realization, carried in the Frame's drawn state, never a raise.

```test:layers-validate-rule
an unknown kind, a model the kind does not draw in, a missing required channel, an undeclared channel, an ill-typed option, a refused step and an undeclared rename are each reported at their path, every one at once, before the kind's own checks; validation reads no data
```

### 1.6 The checked layer {#layers-checked}

Every callback after validation is given a **checked layer**: a map with string keys, the kind resolved to its module, every option present with its default, channels in their checked forms (§1.3), the style resolved to its node ([02-document.md](02-document.md)), the label and tooltip nodes checked, its position among its frame's layers (`index`) and among the document's (`path`). A kind never reads the unchecked document.

### 1.7 Drawing {#layers-draw}

#### 1.7.1 The group {#layers-draw-group}

`draw/3` answers one scene group in the plot's coordinates, untranslated (the frame places it; a centered kind, an arc or a rose outside a polar frame, translates its own group to the model's center):

```
group  class="mw-layer mw-layer-<kind>[ <style class>]", the resolved style   data-frame, data-layer
└── <element>   one per row, or one per series for a path-per-series kind
```

A layer with an inline label (§1.8) is a **wrapper** of two sibling groups, so labels never inherit the layer's style (visualize #485):

```
group  class="mw-layer mw-layer-<kind>"                 data-frame, data-layer, tooltip attributes
├── group  class="mw-layer-elements", the resolved style
│   └── <element> …
└── group  class="mw-layer-labels"
    └── text  class="mw-layer-label", the label's style
```

Whether a layer is wrapped is the document's to say (it has a `label`), never the data's: a labeled layer with no rows is the wrapper with two empty groups. The kind's elements are `Macaw.Draw`'s generators' own, so a layer is byte for byte the direct call with the same numbers (visualize D-61).

```test:layers-draw-group-rule
a layer draws one untranslated group with its class and keys; a labeled layer is the wrapper with an elements group and a labels group and the labels carry none of the layer's style; a layer's elements equal the generator's direct call with the same numbers
```

#### 1.7.2 Series {#layers-series}

`series` is a channel of every kind that draws rows except `percentile_band` and `tiles` (visualize D-126). It is read raw. On a path-per-series kind (`line`, `area`) it splits the rows, one path per distinct value in order of first appearance. On every other kind each row is its own element and the channel names its series. Every element a series draws, every inline label drawn for it, and the second element of an outside or double stroke carries `data-series`, `to_string/1` of the value: the whole contract the legend toggle hides by. A `nil` series names none. Each such element is painted the series' color: the frame's `color` scale's value for the series value when the frame declares the scale (a value outside its domain takes the scale's `unknown`), else the theme's series role `j`, the series' position among the layer's series values. Anything more specific wins (an element's own paint key, a `{:field, f}` binding of it).

```test:layers-series-rule
series splits a path-per-series kind in first-appearance order and names every other kind's elements; every element and label of a series carries data-series and the series' color unless something more specific paints it; a nil series names none; percentile_band and tiles take no series
```

#### 1.7.3 Paint and parts {#layers-paint}

A layer's **paint** is the color its elements draw in: the style's key named by `paint/0`. When the style leaves it out, the paint is the theme's series role for the layer's one-based position among the document's layers, set on the group as that key, and a stroked kind also takes `fill: none`. A kind draws only the **parts** it declares (visualize D-172): `stroke` for `line` and `rule`; `fill` and `stroke` (as outline) for the filled kinds; `fill`, `stroke` and `marker` for `symbol`; `fill` (the glyphs), `stroke` (a **halo** under the glyphs, `paint-order="stroke"`), `font` and `text` for `text` and every label (visualize D-235). `opacity`, `blend`, `effect` and `class` reach every kind; `curve` every kind that draws a curve. Every color is a **theme role** or a value bound from data. A layer writes no literal color of its own and no `style` attribute: resolved styles are generated stylesheet rules and attributes ([10-rendering.md](10-rendering.md)), and a literal from data carries its cue (`data-mw-cue`) as macaw_component's `:colors` check requires. A `{:field, f}` color reading `nil` is `none` on the element: no paint, on every renderer (visualize D-122).

```test:layers-paint-rule
an unstyled layer's paint is its position's series role on its paint key and a stroked kind takes no fill; a kind draws only its declared parts and ignores the rest; a text stroke is a halo under the glyphs; no layer writes a literal color without a cue or a style attribute; a nil field color is no paint
```

#### 1.7.4 Stroke placement {#layers-strokes}

A style's stroke `placement` (`center`, `inside`, `outside`; `double`) is drawn by the kind, not written as an attribute (visualize spec/14 §5.6): `center` as the element is; `inside` at twice the width clipped to its own shape; `outside` as the fill alone then the outline at twice the width clipped to everything but the shape; `double` as the element then its outline at a third of the width in the fill color (the theme's background when the paint is the stroke). `inside` and `outside` apply to closed kinds (`closed?/0`) and draw as `center` on open ones, with no fault, since a style reaches kinds of every sort by name.

```test:layers-strokes-rule
inside clips a doubled stroke to the shape, outside draws fill then a doubled outline clipped outside, double overlays a third-width outline in the fill color; open kinds draw inside and outside as center without a fault
```

#### 1.7.5 Keys and identity {#layers-keys-identity}

Every element drawn from a row carries its row key ([03-coordinates.md](03-coordinates.md#coords-hit-keys)): `data-row` on the element, `data-frame` and `data-layer` on the group. A layer whose style carries motion (a transition, an animation, enter and exit) also writes `data-mw-id` on each element, `<frame>.<layer>.<identity>`, the row's declared identity written `field=value` joined by `&` in name order, else `#n`, its ordinal, so motion keys by the thing drawn rather than by its position (visualize D-176).

```test:layers-identity
every row element carries its row key; a moving layer's elements carry data-mw-id by declared identity in name order, else by ordinal
```

### 1.8 Inline labels {#layers-labels}

A layer's `label` labels each element from its own row: `text` (a text with `{:field, f}` holes), `anchor`, `style` (`label` by default), `dx`, `dy`, `dr`, `rotate` (degrees, `tangent` or `radial`), `fit` (`none`, `truncate`, `hide`). One text per element, per series at its last point for a path-per-series kind, drawn in the labels group (§1.7.1).

#### 1.8.1 Anchors {#layers-label-anchors}

Each kind gives an **anchor point** through `anchor/1`: the row's position for a symbol, a circle and a text; the end of a line's or an area's series; the center of a rect's or a band's bounds; the arc's centroid about the center for an arc and a rose; the tip for a needle; the first point of a path.

| Anchor | Position | `text-anchor` |
|---|---|---|
| `top` | `(px, py − 4)` | `middle` |
| `bottom` | `(px, py + 4)`, `dy 0.71em` | `middle` |
| `left`, `right` | `(px ∓ 4, py)`, `dy 0.32em` | `end`, `start` |
| `start`, `middle`, `end` | `(px, py)`, `dy 0.32em` | as named |
| `x0`, `x1` | the bounds' left or right edge midpoint, 4 outside | `end`, `start` |
| `y1`, `y0` | the top or bottom edge midpoint, 4 outside (`y0` with `dy 0.71em`) | `middle` |
| `outward`, `inward` | 4 + `dr` along the ray from the model's center through the point, beyond the rim or inside it | by side: `start` right of center, `end` left, `middle` on the vertical |

The edge anchors belong to the rectangular kinds (`rect`, `band`) and a diagram's `node`, whose box they read. On any other kind they fall back to the side of the same name (`x0` to `left`, `x1` to `right`, `y1` to `top`, `y0` to `bottom`), so the list stays total. `rotate: :radial` runs the text along the ray, `:tangent` across it, with the half-turn flip that keeps it upright. A `text-anchor` in the label's style replaces the anchor's. A `rule` and an `x_band` label themselves through their generator's own label, at the right of the upper end ([07-draw-shapes.md](https://github.com/dcoai/macaw_draw/blob/main/spec/07-draw-shapes.md)), lifted into the labels group.

```test:layers-label-anchors-rule
each anchor places the text as the table says on each kind; edge anchors fall back to sides on non-rectangular kinds; outward and inward run along the ray beyond or inside the rim; radial and tangent rotations stay upright; rule and x_band labels are the generator's text lifted into the labels group
```

#### 1.8.2 Fit {#layers-label-fit}

`fit` decides what happens when the text is wider than the element: `none` draws it; `truncate` cuts it to the characters that fit and `…`, nothing when not one fits; `hide` draws nothing unless the whole text fits. The element's width is the kind's `extent/2`: a rect's or band's width, a circle's diameter, an arc's or rose's arc length at the label's radius; `:none` (symbol, line end, text) fits everything. A label inside a rect or band also needs the element's **height** to be at least its font size under any fit but `none` (visualize #497). The text's width is the Frame's measurer's (`Macaw.Draw.Text.width/3`, macaw_layers' seam), by default the estimate of 0.6 × the font size per character, which the layout and the raster share ([07-draw-shapes.md](https://github.com/dcoai/macaw_draw/blob/main/spec/07-draw-shapes.md) §20); `truncate` under the estimate keeps `capacity/2` characters, and under another measurer the longest prefix whose width with the `…` fits.

```test:layers-label-fit-rule
truncate cuts to what fits with an ellipsis and none when nothing fits, hide draws all or nothing; each kind's extent is its width, diameter or arc length; a rect too short for the font draws no fitted label; widths use the one text estimate
```

#### 1.8.3 Ink {#layers-label-ink}

A label color of `contrast` is resolved per label against **the color under it**: the element's own fill once its bindings are read, else the layer's paint when the kind is filled, a translucent fill composited over the theme's background first, a gradient by its first stop, a hatch by its background. A label with nothing under it (a stroked element, a text layer, a rule's label) takes the background's ink. The ink is the theme's `ink` of that color ([macaw_layers 04](https://github.com/dcoai/macaw_layers/blob/main/spec/04-themes.md)), written as a role reference, never a literal (visualize D-123). Every `contrast` label of the catalog's pies, sunbursts and treemaps reads at 4.5:1 on its element on the default and the dark theme ([13-catalogs.md](13-catalogs.md)).

```test:layers-label-ink-rule
a contrast label's ink is the theme's ink of the composited color under it, of the background where nothing is under it; every contrast label of the catalog's pie, sunburst and treemap reads at 4.5:1 on its element under both built-in themes
```

### 1.9 Tooltip and events {#layers-events}

A layer's `tooltip` node (`fields`, `template`, `event`, `context_event`, `show`) asks it to carry each row's fields on its elements for the tooltip hook to show with no round trip (visualize D-75, D-170, D-199, D-200). Each named field is written as `data-datum-<field>` (`_` as `-`), `to_string/1` of its value, and its declared name beside it as `data-named-<field>` where the slot's schema names the value. `[]` writes every column in sorted order. The group carries `data-tooltip-template` and, when given, `data-tooltip-event` and `data-tooltip-context-event`. `show: false` keeps the keys and events and shows nothing on hover; with it, only `fields` are written.

`event` and `context_event` are names the **Frame declares as its events** ([01-components.md](01-components.md)): a click on an element of the layer emits an event of that name, its `identity` the row's declared identity (or `nil`), its `value` the row's declared fields as a list of `[field, value]` pairs, never a row ordinal ([01-components.md](01-components.md) §5.3). The page's cell actions decide what it means. Drill is a cell action, not a layer key. The two names may not be equal (`{:same_name, :event}` at `context_event`). A name the runtime reserves (`"brush"`, `"zoom"`, `"reset"`, `"pick"`, `"view"`, [03-coordinates.md](03-coordinates.md#coords-gestures)) is `{:reserved, :event, name}`.

```test:layers-events-rule
tooltip fields are written as datum attributes with declared names beside them and every column when none are named; show false keeps keys and events only; a declared event is a Frame event with the row's identity and declared fields; equal or reserved names are refused at their key
```

### 1.10 The budget hint {#layers-budget}

`budget/2` is the rows a kind needs at a plot width `w` in whole pixels, from which the Frame answers macaw_component's `budget/3` for each slot: the largest need of the layers reading the slot, or the document's own `budget` where it declares one ([05-data-and-state.md](05-data-and-state.md), visualize D-226). The host's ceiling still caps it.

| Kinds | Rows at width `w` |
|---|---|
| `line`, `area`, `percentile_band` | `4 × w`: M4's lossless bound, a first, last, minimum and maximum per pixel column |
| `rect`, `band`, `rose` | `ceil(w / 2)`: a bar per two pixels |
| `x_band`, `rule`, `symbol`, `circle`, `needle`, `arc`, `path`, `text`, `choose` | `w` |
| `tiles` | `nil`: reads no rows |

A kind's hint is monotone non-decreasing in `w` and at least 1 for every `w ≥ 1`. The hint feeds the request's budget and window ([macaw_data 04 §7](https://github.com/dcoai/macaw_data/blob/main/spec/04-operations.md#operations-reducers)).

**The triangulating steps cap their points at 2,000.** A layer whose steps include `delaunay` or `voronoi` asks its slot for at most **2,000 rows**, whatever its kind's hint, since the first cut's construction is quadratic in points ([09-draw-geo.md](https://github.com/dcoai/macaw_draw/blob/main/spec/09-draw-geo.md) §9.2). This is the cap 09's cost gate pins `Delaunay.new/1` at, beside 1,000 points, and the cap's construction must fit one frame's render budget there; when it no longer does, the sweep-hull construction replaces the quadratic one and the cap stays (09 §9.2: a cap is never lowered below what the catalog draws). The slot is still whole below the cap (a triangulation is not reduced); a delivery of more rows than the cap is triangulated over its first 2,000 in the slot's order and the layer draws `capped` ([01-components.md](01-components.md) §4.3).

**Each slot is reduced by what preserves its picture** (visualize spec/15 §8.2, #1075, #1081). The Frame also answers the slot's **reducer**, decided from the layers that read it, the most demanding deciding:
- **whole** (no reduction; the host ceiling still bounds it, unless the document declares a budget) when any layer reading the slot passes its rows through a step that needs every row: any step but `filter`, `sort`, `window`, `lttb`, `m4` and `projection`. A `sum`, a `bin`, a `stack` or a layout counts, sums or aligns rows, and a reduced input gives it a different answer, not a coarser picture;
- **`"m4"`** when any layer reading it is `line`, `area` or `percentile_band`: at `4 × w` it is the reducer whose line keeps its ink;
- **the host's default reducer** (`"lttb"`) otherwise: kinds that draw one element per row, for which neither reducer preserves more.

```test:layers-budget-rule
each kind's hint is the table's at widths 320, 640 and 1280, monotone and at least one; a layer through a delaunay or voronoi step asks at most 2,000 rows and draws capped over more; a slot's budget is the largest of its readers' or the document's own; tiles read no rows; a slot read through a whole-needing step is unreduced, one read by a continuous kind reduces by m4, any other by lttb
```

### 1.11 The summary contribution {#layers-summary}

A frame's text summary is assembled from its layers' contributions ([11-accessibility.md](11-accessibility.md)). `summary/3` answers `%Macaw.Frame.Layer.Summary{}`:

| Field | Holds |
|---|---|
| `kind` | the chart word the layer gives its frame when it is the first data layer, or `nil`: §4 gives each kind's |
| `auxiliary` | `true` for a kind that annotates rather than draws data (`rule`, `band`, `x_band`, `text`, `tiles`): its rows are not counted and it names no kind |
| `series` | its series values in order, by declared names where the schema has them |
| `count` | the rows it drew (placed rows, not the delivery's) |
| `extremes` | per series, the label of what is measured (the value channel's field's label or name) and the rows holding the least and the greatest reading of it, by declared identity where there is one |
| `reach` | the items keyboard reach visits for this layer, in order: per series, its rows by `x`, every row, unsampled ([11-accessibility.md](11-accessibility.md); visualize D-278) |

The frame's kind word is decided across layers: a geographic frame is a map; any `needle` makes a gauge; a layout names its layout; otherwise the first non-auxiliary layer's `kind`. A kind reading its numbers from packed columns computes its extremes with the extent kernel, never per row.

```test:layers-summary-rule
each kind contributes its word, auxiliary flag, series by declared name, placed count, extremes and reach; a needle makes the frame a gauge; auxiliary layers are not counted; extremes are computed from columns
```

### 1.12 Device pixels, covered points and provisional parts {#layers-device}

visualize's current drawing rules for dense and still-settling data (visualize spec/14 §5.2, D-263–D-274) are the kinds' too. Each is **close, not identical**, to drawing every row, and each is held to the ink bound of visualize spec/15 §8.2 (D-268), measured on the raster: beyond one device pixel, at most 0.08% of the ink lost and 0.03% invented.

- **Pixels are columns** (D-263, D-264, D-271–D-273). Every kind zips the pixel columns of §1.3 into its elements in one pass, never transposing them into a map per row. Only an edge that names a row reads it, by its index: a tooltip's datum, an inline label's holes, a moving element's identity, `data-row`, an event's row and a style chosen by data. A spatial step's output reaches its layer as the step's table, read the same way.
- **A straight line draws at its device pixels** (D-269). A `line` in a cartesian frame whose curve is `linear` draws a defined run of more than `4 × w` points (`w` the plot's width in device pixels, `ceil(width × resolution)`, the resolution the Frame's context gives, `1` by default) as M4 over the points already scaled: the first, last, lowest and highest point of each device pixel column of the root the run visits. A run within the limit, any other curve, a dashed stroke, an `area`, a `percentile_band` and any other model draw every point. Only the path's points are reduced. Everything that names a row (datum, keys, crosshair, keyboard, summary) reads the whole layer, and a reduced line counts its kept points toward the point ceiling.
- **A covered point is not drawn** (D-270). A `circle` or `symbol` layer in a cartesian frame placing more than `4 × w` points leaves out a point when a later point of the layer stands in the same device pixel of the root with the same glyph, size, resolved style and series, and that style is fully opaque: opacities `1` or unset, solid paints, the default blend, no effect, a center stroke and no class. The point drawn last is kept. A left-out row has no element, so the pointer reaches the kept point, and the keyboard still reaches the row. A layer with an inline label, motion or a `transition` draws every point.
- **What a source has not settled is drawn provisional** (D-274). With a delivery's `served.complete_until` (its claim), a value at or after the claim is provisional. A `line`, an `area` and a `percentile_band` in a cartesian or facet frame generate their curve over the whole run and then **cut** it at the claim's `x` (an `L` or `H` by interpolation, a cubic by de Casteljau), so no curve changes shape. Each series draws its settled part and then its provisional part, joined at the boundary, both carrying the series' first datum, row and `data-series`, its label on the tail. A `symbol`, `circle`, `rect`, `band` and a `choose` child take the state per row (a bar is provisional when its `x0` is at or after the claim or its `x1` after it). `provisional` is a name of the theme's style palette laid at the data-style layer ([02-document.md](02-document.md)), so a theme restyles it and a document's own `provisional` wins. A layer reads the claim only when its rows keep their `x` from the source (through `filter`, `take`, `window`, `lttb`, `m4`, `sort`, `fold`, `stack`) and its `x` is the slot's window field. Each part of a reduced line reduces on its own. A provisional point never covers a settled one. The keys, summary, keyboard and data table read the rows and not the state. A delivery with no claim draws byte for byte as before.

- **A line draws from its pixel binaries** (macaw_frame#62). A `line` of one series in a cartesian frame, in its rows' order and with no claim, draws from its channels' pixel binaries (§1.3): its runs found in one pass, broken at an unplaced row and before every gap (§6, the gaps read from the window column's buffer in one pass), each run over the limit reduced by M4 over the binaries, so it makes terms for the points it draws and none for the rows it reads. Its summary's count, extremes and reach are read so too: one pass over its pixel binaries, one over its value column's buffer. Either draws byte for byte as the per-row drawing does.

```test:layers-device-packed
over generated pixel binaries with unplaced rows and gaps, the runs and M4 points read from the binaries are the per-row drawing's at every limit; a line drawn from its binaries writes the per-row path, and its summary the per-row count, extremes and reach
```

```test:layers-device-columns
every kind draws from pixel columns in one pass with no map per row, reading a row by index only for an edge that names it; the elements equal the per-row drawing
```

```test:layers-device-line
a linear cartesian line of more than 4w points draws M4 of its device pixel columns at the context's resolution within the ink bound; within the limit, under any other curve, dashed, or in another model it draws every point; keys, crosshair, keyboard and summary read every row
```

```test:layers-device-covered
an opaque circle or symbol layer past 4w points leaves out a point covered in its device pixel by a later identical one of the same series and keeps the last; a translucent, blended, labeled, moving or transitioning layer keeps every point; the keyboard still reaches a left-out row
```

```test:layers-device-provisional
values at or after complete_until are provisional: a line, an area and a percentile band are cut at the claim's x with no curve changing shape into a settled and a provisional element sharing the series' keys; points and bars take the state per row; a step that does not keep x makes a layer wholly settled; the boundary channel draws one element at the claim and nothing without one; with no claim the drawing is unchanged
```

### 1.13 Drawing through macaw_draw {#kinds-draw}

**A layer kind draws with macaw_draw's functions**: its scales, shapes, layouts and geo, and the scene they build ([macaw_draw spec/00](https://github.com/dcoai/macaw_draw/blob/main/spec/00-overview.md)). macaw_draw specifies each function against its arguments alone; what this section holds is the Frame's side of the seam: the columns it hands Draw, the stacking it does before Draw sees the series, and when it runs a layout.

#### 1.13.1 Packed columns {#kinds-columns}

**A layer hands Draw macaw_data's packed columns as they are.** `Macaw.Draw.Scale.apply_column/2` maps a packed buffer or window piece in macaw_data's encoding to a pixel binary ([macaw_draw spec/06 §3.3](https://github.com/dcoai/macaw_draw/blob/main/spec/06-draw-scales.md#scales-apply-column)); the Frame's deliveries are macaw_data's own packing, `Table.packed/2` whole and `Table.window/4` in pieces, and the two meet here. No layer reads a row through `Macaw.Data.Table.get/2` on its drawing path (12 §3).

```test:kinds-draw-columns
over generated int64, float64 and instant columns with missing values that macaw_data packs, whole and as window pieces at every offset, apply_column/2 of every continuous and discrete scale equals mapping apply/2 over the decoded values, bit for bit
```

#### 1.13.2 Stacks {#kinds-stack}

**There is one stacking implementation in the family, macaw_data's `Macaw.Data.Stack`, and the Frame calls it; Draw does not** ([macaw_draw spec/07 §8](https://github.com/dcoai/macaw_draw/blob/main/spec/07-draw-shapes.md#shapes-stack), macaw_frame#124). A layer that stacks the row places it draws calls `stacked/2`, as the `stack` step does, and hands Draw's generators the stacked series, plain values. Stacking stays in the frame (macaw#334 §7, §10): it is spatial, run by a layer over the rows it draws after the delivery's data steps (05). Where a frame stacks and where a derived source stacks, they call the same implementation, so a stacked area drawn from either agrees.

```test:kinds-stack-one-implementation
no Macaw.Frame module defines a stack order or offset of its own; a stacked area drawn from a frame-side stack and from a derived source's stack step over the same rows draws the same path
```

#### 1.13.3 When a layout runs {#kinds-layouts}

A layout is spatial work, so it stays inside the Frame (macaw#334 §7); data work (binning, aggregating, KDE of values) is `macaw_data`'s operations. Draw's layouts are pure functions of their columns, options and size ([macaw_draw spec/08](https://github.com/dcoai/macaw_draw/blob/main/spec/08-draw-layouts.md#layouts-when)). In the Frame's contained value (01):

| Transition | What it reruns |
|---|---|
| `init` | nothing here: options are checked when the frame document compiles (02), once per document change |
| `delivery` of a slot a layout reads | that layout, over the new columns |
| `size` | every layout sized to the plot (all but the force simulation's own coordinates, which are rescaled, macaw_draw spec/08 §9.5) |
| `bound` of an option a design binds | that layout |
| `render` | nothing: it reads the last columns |

A layout is never recomputed per tick when its inputs have not changed: the Frame keys each layout's result by its options, its plot size and its input columns' chunk identities and versions, and reuses it when they are equal.

```test:layouts-run-once
a frame whose delivery changes one slot reruns only the layouts reading that slot; a size reruns sized layouts; an unchanged input reuses the result by key
```

## 2. The registry {#layers-registry}

Layer kinds are **members of packages**, as `macaw_data`'s operations are ([macaw_data 04 §2](https://github.com/dcoai/macaw_data/blob/main/spec/04-operations.md#operations-registry)): a package is a module whose `__members__/0` lists its modules, and a member's behavior is read from its `@behaviour`s. `Macaw.Frame.Layers.registry(packages)` builds `%Macaw.Frame.Layers.Registry{}` from an explicit list:

- **Default closed.** `macaw_frame`'s own package (`Macaw.Frame.Package`: the sixteen kinds of §4, the five coordinate models, the spatial transforms of §7.2 and the catalogs' fragments, [13-catalogs.md](13-catalogs.md)) is always in. Anything else is in only when listed. A merely loaded module is not reachable, and no application environment is read.
- **Duplicates fail at build:** two kinds of one name are `{[:layer, name], {:named_twice, module, other}}`; a listed module implementing none of the frame's or macaw_data's behaviors is `{[package, member], :no_behavior}`; a module that is not a package `{[module], :not_a_package}`. Every fault is answered at once.
- **Names are strings, matched by spelling.** `fetch(registry, name)` answers `{:ok, module}` or `:error`; `kinds/1` every name sorted; `digest/1` the kernel's term digest of every member's name and module, which the Frame's compile cache keys by, independent of registration order.
- **The spatial transforms register into the operations registry.** The same package's `Macaw.Data.Transform` members are in `Macaw.Data.Operations.registry(packages)` when the host lists `Macaw.Frame.Package`, so one list of packages builds both registries.
- **New chart types are packages.** A package adding a kind ships its kind, its kit fixtures and goldens (§3), and optionally its catalog fragments. It never edits this package.

**The registry is fixed per Frame module.** A Frame component is a module written with `use Macaw.Frame.Component, packages: [...]` ([01-components.md](01-components.md)), and its registry is built from that list when the module is compiled. The registry is not carried in the component context and not chosen per page: two Frame modules with different package lists are two components, each declaring exactly the kinds, models, steps and catalog fragments its packages hold. A build fault of the list (a duplicate, a module that is no package) fails that module's compilation with the faults worded. A document naming a kind the Frame module's packages do not hold is refused at validation: `{:unknown, :layer, name}`, worded with the providing package when the host's macaw registry knows it ("layer \"violin\" is not available: enable macaw_frame_stats").

```test:layers-registry-rule
the registry holds macaw_frame's package and exactly the packages listed; duplicates, behaviorless members and non-packages are faults at build, all at once; fetch resolves by spelling; the digest ignores registration order and changes with membership; one package list builds the layer and operations registries
```

```test:layers-registry-closed
a Frame module built with use Macaw.Frame.Component, packages: [...] holds exactly those packages' kinds; a document naming a kind outside them is refused at validation naming the kind, never at render; a bad package list fails the module's compilation
```

## 3. The layer kit {#layers-kit}

Every kind passes one kit, `Macaw.Frame.LayerKit`, as every component passes `Macaw.Component.Conformance` ([macaw_component 04](https://github.com/dcoai/macaw_component/blob/main/spec/04-conformance.md)), and it is shaped the same way: it ships in `lib/` so a package author runs it in their own CI; `check(check, kind, opts)` answers one check's findings, `[]` for a kind that passes; `check(kind, opts)` runs every check of `checks/0`; `format/1` words a finding as one line; `use Macaw.Frame.LayerKit, kind: …` writes one test per check. A misuse of the kit (an unknown check, a module that is not a kind, bad fixtures) is a finding `{:kit, {path, fault}}`, never a raise. The kit renders through the scene and the SVG renderer ([10-rendering.md](10-rendering.md)) and reads SVG with `lazy_html` when present. The infrastructure behind the goldens is [14-conformance.md](14-conformance.md)'s.

**Fixtures.** A kind ships a fixture set: one fixture per distinct shape of its declarations, and at least one per model it draws in and per renderer it targets. A fixture is `%{name, layer, model, rows, schema, size, theme}`: the layer node, the frame's model and its scales, the rows as a `Macaw.Data.Table` (the kit also builds the same rows as a chunked table of several chunks), the slot's schema, the size, and the theme (`Macaw.Layers.Theme.default()` and the dark theme both run).

`checks/0`, in order:

| Check | Holds |
|---|---|
| `:declarations` | `channels/0` are well formed (names unique strings, roles and families known, types `macaw_data`'s); `options/0` declare types and defaults; `models/0`, `parts/0`, `paint/0`, `targets/0` hold their vocabularies; two calls answer equal declarations |
| `:validation` | every fixture's layer validates; a layer missing each required channel, giving an undeclared one, or drawn in a model outside `models/0` is a fault at its path, never a raise |
| `:socketless` | the kind **renders without a socket**: `draw/3` over each fixture is a complete scene the SVG renderer serializes with no hook, no `<script>`, no `<canvas>` and no reference to a client asset; drawing twice gives byte-identical SVG |
| `:budget` | the kind **honors its budget**: `budget/2` at 320, 640 and 1280 is the §1.10 class's, monotone, at least 1 (or `nil` for a rowless kind); drawn over a fixture of exactly its budget's rows it draws at most one element per row (or per series for a path-per-series kind) plus its labels, and its reductions grow at most linearly with the rows (measured at ×1 and ×4) |
| `:summary` | the kind **contributes its accessible text**: `summary/3` answers its word or `auxiliary`, a placed count equal to its keyed elements, extremes over the value channel, and reach items each naming a keyed element; and every element drawn from a row carries its row key |
| `:theme_roles` | the kind **uses theme roles only**: every color in its scene is a theme role reference, `none`, `currentColor`, or a data color on an element carrying `data-mw-cue`; switching the theme between the two built-in themes changes no geometry |
| `:no_inline_style` | the kind **emits no inline style**: no `style` attribute, no `<style>` element, no `on…` attribute in its SVG |
| `:columns` | the kind **reads columns**: drawn over a table instrumented to count `Macaw.Data.Table.get/2`, `row/2` and `rows/1` calls, it makes none; its reads are `column/2` or the native kernels |
| `:no_decode` | the kind **places its numbers packed** (macaw_frame#62): drawn over each fixture and its chunked table, instrumented to trace `Macaw.Data.Table.column/2`, it decodes no `:number`, `:time` or `:point` column a channel places; it maps them from their packed columns (`Macaw.Frame.Columns`, `Macaw.Draw.Scale.apply_column/2`). A raw reading (a series, a text, a geometry, a color) is a term and may be decoded, and a gather of the rows an edge names decodes those rows only |
| `:series` | every element of a series and its labels carry `data-series`; rows with no series carry none |
| `:never_raises` | over generated layer nodes, tables (wrong types, `nil`s, empty, a single row, non-finite numbers rejected by the table) and sizes (including zero), every callback answers or refuses; none raises |
| `:golden` | the kind **matches its golden**: each fixture's SVG equals its stored golden byte for byte, and on the canvas targets its scene equals its stored scene ([14-conformance.md](14-conformance.md)) |

Findings are `{check, {where, what}}`, `where` naming the fixture, the model, the renderer and the theme: `{:columns, {{"fixture 2", :polar, :svg, :default}, {:row_read, :get, 412}}}`.

```test:layers-kit-checks
every check is failed by a kind built to break it with the finding that names the rule, and every first-cut kind passes every check over its fixtures, on both themes and every renderer it targets
```

```test:layers-kit-use
use writes one test per check; check/3 answers one check and check/2 all; an unknown check, a module that is not a kind and bad fixtures are kit findings by path, never a raise; findings format as lines
```

## 4. The first cut's kinds {#layers-first-cut}

The first cut carries **all sixteen** of visualize's mark types as kinds (visualize spec/14 §5.2–§5.6), so the first cut's catalog ([13-catalogs.md](13-catalogs.md)) draws exactly what visualize's gallery draws. That is the twelve the proposal names (line, area, band, rule, percentile band, symbol, needle, arc, rect, text, choose, tiles) and four the catalog cannot be drawn without: `x_band` (event spans), `rose` (the rose chart), `path` (sankey, chord, contour, hexbin, Voronoi, tree links, map regions) and `circle` (scatter, bubble, pack, force nodes).

In each table, *req* marks a required channel; every positional channel takes a field, a constant or a scale end unless the row says otherwise; `series` is optional wherever it is listed.

### 4.1 line {#layers-line}

| Channel | Role, family | Types | |
|---|---|---|---|
| `x` | position, `x` | time, number, category | req |
| `y` | position, `y` | number, category | req |
| `series` | series | category, text, number | |

A category `y` is placed at its band's center, as a category `x` is, so a step line (`curve: step`, `step_before`, `step_after`) over an ordinal field's states steps between them in the field's declared order, its lowest state at the bottom ([03-coordinates.md](03-coordinates.md) §2.3) (metresis's ordinal metrics, macaw_frame#151).

```test:layers-line-category-y
a step line over states declared in the order idle, low, high places each row at its state's band center with idle lowest and high highest; an observed state the schema does not declare is placed above the declared ones; an area over a band y fills to the range's start
```

Options: `closed` (boolean; `true` by default on a full turn over a categorical angle, else `false`). Parts: `stroke`, `curve`. Paint: `stroke` (`fill: none`). Draws one path per series through `Macaw.Draw.Shape.Line` in the style's curve (type, `tension`, `alpha`). A row whose `x` or `y` is unplaced, or where gap breaking breaks (§6), breaks the path. A series none of whose rows is placed draws no element at all, never an empty `d` (visualize D-130). With `closed` in a polar frame the first row is appended after the last at its angle plus the sweep. A closed curve (`cardinal_closed`, `basis_closed`) closes itself and is not appended to. Anchor: the series' last placed point. Extent: `:none`. Budget: `4 × w`. Legend swatch: `stroke`. Summary word: "line chart", "radar chart" in a polar frame. Gap breaking: yes. Targets: SVG, canvas, binary.

```test:layers-line-rule
a line draws one path per series in its curve, breaks at unplaced rows and at gaps, draws nothing for a wholly unplaced series, closes over a full categorical turn by appending its first row at angle plus sweep, and is labeled at each series' last point
```

### 4.2 area {#layers-area}

| Channel | Role, family | Types | |
|---|---|---|---|
| `x` | position, `x` | time, number, category | req |
| `y` | position, `y` | number, category | req |
| `x0`, `x1` | position, `x` | as `x` | |
| `y0`, `y1` | position, `y` | number | |
| `series` | series | category, text, number | |

Options: `closed`. Parts: `fill`, `stroke` (outline), `curve`. Paint: `fill`. Draws one path per series through `Macaw.Draw.Shape.Area`: `x0`/`x1` and `y0`/`y1` when given, else `x` and `y` with the baseline at the `y` scale's zero **clamped to its range**, so a domain excluding zero fills to the nearer plot edge, never into the margin (visualize #420); on a band `y`, whose zero is unplaced, the baseline is the range's start. A given baseline (a field, a constant, `{:scale, :min}`) is placed as given (a ridgeline's per-ridge `y0`). In polar the baseline is `r`'s zero clamped to the `r` range. The area under a line is an `area` beneath it with the same channels; there is no filled line (visualize D-172). Breaks as line. Budget: `4 × w`. Summary word: "area chart"; "stacked area chart" after a `stack` step; "streamgraph" after a stack with `wiggle` or `silhouette`; "radar chart" in polar. Gap breaking: yes.

```test:layers-area-rule
an area fills to the clamped zero baseline when none is given and to a given one as given, one path per series, breaking as a line; its summary word follows a stack step's offset
```

### 4.3 band {#layers-band}

| Channel | Role, family | Types | |
|---|---|---|---|
| `x0`, `x1` | edge, `x` | time, number, category | req |
| `y` | position, `y` | category, number | |
| `series` | series | category, text, number | |

Options: `height` (number, `10`). Parts: `fill`, `stroke`. Paint: `fill`. Draws one rectangle per row through `Macaw.Draw.Shape.Band` from `x0` to `x1` at `y` (`0` when absent, centered on `y`'s band), `height` tall: a stretch in a status timeline. In polar it bends to a sector band. Anchor: the rectangle's center; edge anchors apply. Extent: its width. Budget: `ceil(w / 2)`. Auxiliary in the summary unless its frame has no other data layer, when it is "timeline". Not gap-broken: each row is its own rectangle.

```test:layers-band-rule
a band draws one rectangle per row from x0 to x1 at y with its height, bends to a sector in polar, fits labels by its width and is auxiliary beside a data layer
```

### 4.4 x_band {#layers-x-band}

| Channel | Role, family | Types | |
|---|---|---|---|
| `x0`, `x1` | edge, `x` | time, number, category | req |
| `series` | series | category, text, number | |

Draws one group per row through `Macaw.Draw.Shape.XBand` spanning the plot height (in polar, the `r` range: a wedge), **clamped** to `[0, plot.width]` in cartesian, and nothing for a row wholly outside (visualize #565), with its fill keys and paint on the rectangle. Labels through the generator's own text. Budget: `w`. Auxiliary.

```test:layers-x-band-rule
an x band spans the plot's height clamped to its width and draws nothing wholly outside; in polar it is a wedge over the r range; its label is the generator's
```

### 4.5 rule {#layers-rule}

| Channel | Role, family | Types | |
|---|---|---|---|
| `x` | position, `x` | time, number, category | one of `x`, `y` |
| `y` | position, `y` | number | one of `x`, `y` |
| `series` | series | category, text, number | |

Parts: `stroke`. Paint: `stroke` (`fill: none`), set on the rule's line. Draws one group per row through `Macaw.Draw.Shape.Rule`: at `x`, a vertical line across the plot height; at `y` in cartesian, a horizontal line across the plot width with its label at the left end, 3 in and 3 above (visualize #565). A rule outside the plot draws nothing (with its label). In polar, `x` is a spoke over the `r` range and `y` an arc over the sweep at `r(y)`. A rule's reading feeds its scale's domain, so a threshold is always in view. Budget: `w`. Auxiliary.

```test:layers-rule-rule
a rule at x spans the plot height and at y the plot width with its label at the left end; outside the plot it draws nothing; in polar x is a spoke and y an arc; its reading feeds the domain
```

### 4.6 percentile_band {#layers-percentile-band}

| Channel | Role, family | Types | |
|---|---|---|---|
| `x` | position, `x` | time, number | req |
| `median` | position, `y` | number | req |
| `inner_lo`, `inner_hi` | position, `y` | number | |
| `outer_lo`, `outer_hi` | position, `y` | number | |

Parts: `fill`, `stroke`, `curve`. Paint: `fill` for the bands, `stroke` for the median. Draws through `Macaw.Draw.Shape.PercentileBand`: the outer band (`class="outer"`, the paint at `fill-opacity` `0.2`, no stroke), the inner band (`class="inner"`, `0.4`), then the median line (`class="median"`, stroked, no fill). A band whose two channels are absent is not drawn. No series: it draws one band from all its rows. Budget: `4 × w`. Summary word: "percentile band chart"; extremes over `median`. Gap breaking: yes, all three paths break together.

```test:layers-percentile-band-rule
a percentile band draws the outer band, the inner band and the median in that order at their opacities, omits a band whose channels are absent, takes no series, and breaks all three paths at a gap
```

### 4.7 symbol {#layers-symbol}

| Channel | Role, family | Types | |
|---|---|---|---|
| `x` | position, `x` | time, number, category | req |
| `y` | position, `y` | number, category | req |
| `value` | size (area, pixels²) | number | |
| `series` | series | category, text, number | |
| `rotate` | angle (degrees clockwise from up, read raw, no scale) | number | |

Parts: `fill`, `stroke`, `marker`. Paint: `fill`. Draws one path per row through `Macaw.Draw.Shape.Symbol` in the style's marker `shape` (`circle` by default) and `size` (`64`), or `value`, translated to the row's position and turned about it by the row's `rotate` when it reads a number (a missing reading turns nothing), so a direction draws as a turned glyph: the `arrow` symbol points the way its row reads ([07-draw-shapes.md](https://github.com/dcoai/macaw_draw/blob/main/spec/07-draw-shapes.md) §9). `value` is an area in square pixels, read through the frame's `size` scale when it declares one ([03-coordinates.md](03-coordinates.md#coords-channel-scale)). In polar it keeps its glyph at the bent point. The marker shapes are the status glyphs too, so a status reads in grayscale (visualize spec/14 §21.7). Budget: `w`. Summary word: "scatter plot", "bubble chart" with `value`.

```test:layers-symbol-rule
a symbol draws its marker shape at each row's position, sized by value as an area else by the style's size, turned by a numeric rotate reading and not by a missing one, keeps its glyph upright when bent, and names a scatter plot or with value a bubble chart
```

### 4.8 circle {#layers-circle}

| Channel | Role, family | Types | |
|---|---|---|---|
| `x` | position, `x` | time, number, category | req |
| `y` | position, `y` | number, category | req |
| `value` | size (radius, pixels) | number | |
| `series` | series | category, text, number | |

Options: `radius` (number, `3`, when `value` is absent). Parts: `fill`, `stroke`. Paint: `fill`. One `circle` per row at its position with `r` the `value` (through the frame's `size` scale when it declares one, so a bubble's radius follows its data) or `radius`: a pack's or a force graph's node, a scatter's point. Extent: its diameter. Budget: `w`. Summary word as `symbol`; in a layout frame it names nothing (the layout does).

```test:layers-circle-rule
a circle draws one disc per row with its value as radius else the radius option, fits labels to its diameter and names a scatter or bubble chart outside a layout
```

### 4.9 needle {#layers-needle}

| Channel | Role, family | Types | |
|---|---|---|---|
| `x` | position, `angle` | number | req |
| `y` | radius, `r` | number | |
| `series` | series | category, text, number | |

Models: `[:polar]`; elsewhere `{:invalid_for, :needle}` at `kind`. Options: `inner_radius` (`0`), `width` (`6`), `tail` (`0`), `hub` (`width` when absent), `cap` (`point`, `round`, `flat`; `point`). Parts: `fill`, `stroke`. Not bent: drawn in the plane through `Macaw.Draw.Shape.Needle`, a filled tapered path from the hub to the tip at `angle(x)` and `r(y)` (the outer radius when `y` is absent), plus the hub circle, both in the style (fill both, stroke outlines). One needle per row. Anchor: the tip, `outward` by default, radii `{inner_radius, length}`. Budget: `w`. Makes its frame a "gauge".

```test:layers-needle-rule
a needle draws a tapered pointer and its hub per row at the angle and length, is refused outside polar at its kind, anchors its label at the tip outward, and makes its frame a gauge
```

### 4.10 arc {#layers-arc}

| Channel | Role, family | Types | |
|---|---|---|---|
| `value` | share | number | req unless `start` and `end` |
| `start`, `end` | angle | number | each requires the other |
| `inner`, `outer` | radius, `r` | number | |
| `series` | series | category, text, number | |

Options: `inner_radius` (`0`), `outer_radius` (`R = min(w, h) / 2`), `corner_radius` (`0`), `pad_angle` (`0`), `start_angle` (`0`), `end_angle` (`2π`). Parts: `fill`, `stroke`. Paint: `fill`. Not bent; about the model's center (translated there outside polar). With `value`: `Macaw.Draw.Shape.Pie` over the values with the angle options, then one path per row through `Macaw.Draw.Shape.Arc` with the radii. With `start` and `end`: no pie, one arc per row on its own angles (read through `angle` when declared, raw radians otherwise), `pad_angle` the arc's own (visualize D-69). `inner` and `outer` replace the radius options per row. A given `start` without `end` (or the reverse) is `:required` at the missing one. Anchor: the centroid; extent: the arc length at the label's radius. Budget: `w`. Summary word: "pie chart", "donut chart" with an inner radius or `inner`; "sunburst" over a partition.

```test:layers-arc-rule
an arc lays a pie over its values or draws each row on its own angles and radii, reads angles raw without an angle scale, requires start and end together, centers outside polar, and names a pie, a donut or a sunburst
```

### 4.11 rose {#layers-rose}

| Channel | Role, family | Types | |
|---|---|---|---|
| `angle` | position, `angle` | number, category | req |
| `value` | radius, `r` | number | |
| `series` | series | category, text, number | |

Options: `width` (`1`, in the angle scale's domain units), `inner_radius` (`0`), `outer_radius` (the `value` reading, else `R`), `pad_angle` (`0`). Parts: `fill`, `stroke`. Not bent; one sector per row through `Macaw.Draw.Shape.Rose` about the center, the `angle` scale as its scale. Anchor: the centroid; `outward` labels sized by the ring rule of [13-catalogs.md](13-catalogs.md). Budget: `ceil(w / 2)`. Summary word: "rose chart".

```test:layers-rose-rule
a rose draws one sector per row from its angle over width out to its value's radius, about the center, and names a rose chart
```

### 4.12 rect {#layers-rect}

| Channel | Role, family | Types | |
|---|---|---|---|
| `x0`, `x1` | edge, `x` | time, number, category | req |
| `y0`, `y1` | edge, `y` | number, category | req |
| `value` | color, `color` | number, category | |
| `series` | series | category, text, number | |

Options: `corner_radius` (`0`). Parts: `fill`, `stroke`. Paint: `fill`; `value` reaches the color scale as the element's own fill. One `rect` per row: `x = min(x0, x1)`, `width = |x1 − x0|`, likewise `y` and `height`, `rx` and `ry` when the corner radius is positive. A bar over categories is `x0` and `x1` on the same field. Grouping is `offset: %{"x" => series}` with an `x_offset` band scale. In polar it bends to an annular sector: a radial bar, a gauge's zone. Anchor: the center; edge anchors apply. Extent: its width, and its height must hold the font (§1.8.2). Budget: `ceil(w / 2)`. Summary word: "bar chart"; "grouped bar chart" with an offset; "stacked bar chart" after a stack; "heatmap" when both families read fields at both ends and `value` is given; "rectangle chart" otherwise; "radial bar chart" in polar; "treemap" or "icicle" over those layouts.

```test:layers-rect-rule
a rect draws its normalized bounds with rounded corners when asked, colors by value, groups by an offset band, bends to a sector in polar, and names bar, grouped, stacked, heatmap or radial bar by its channels, steps and model
```

### 4.13 path {#layers-path}

| Channel | Role, family | Types | |
|---|---|---|---|
| `path` | geometry, `:pixels` | term (a `Macaw.Draw.IR.Path`) | req |
| `series` | series | category, text, number | |

Parts: `fill`, `stroke`. Paint: `fill`. Not bent. One path element per row, the row's path in plot pixels as it is: a layout's link, a chord's ribbon, a contour ring, a hexagon, a Voronoi cell, a projected region. A `nil` path draws nothing (a clipped region, visualize D-130). A path is a filled kind, so an open link sets `fill: none` in its style (visualize #345). Anchor: the path's first point. Budget: `w`. Names nothing: its frame's layout or its step names the chart.

```test:layers-path-rule
a path draws each row's geometry in pixels as given, nothing for a nil path, is filled unless styled none, and names nothing of its own
```

### 4.14 text {#layers-text}

| Channel | Role, family | Types | |
|---|---|---|---|
| `x` | position, `x` | time, number, category | req |
| `y` | position, `y` | number, category | req |
| `value` | text | any | |
| `series` | series | category, text, number | |
| `rotate` | angle (degrees clockwise from up, read raw, no scale) | number | |

Targets: `[:svg]`. Parts: `fill`, `stroke` (halo), `font`, `text`. One text per row at its position: its content the layer's `label` text read from the row, else `value` as a string, anchored by the label's `anchor` and turned about its position by the row's `rotate` when it reads a number, in the layer's own style (a text layer is its label). A constant position on a text layer feeds its scale's domain and is reported as `{:feeds_domain, scale, n}`: a text that should stand at an edge reads `{:scale, :min}` or `{:scale, :max}`, and one with no datum is a frame label ([03-coordinates.md](03-coordinates.md#coords-labels)). Budget: `w`. Auxiliary.

```test:layers-text-rule
a text draws its label or value at each row's position in its own style on SVG only, turned about it by a numeric rotate reading; a constant position is reported as feeding the domain; it is auxiliary
```

### 4.15 choose {#layers-choose}

| Channel | Role, family | Types | |
|---|---|---|---|
| `x` | position, `x` | time, number, category | req |
| `y` | position, `y` | number, category | req |
| `series` | series | category, text, number | |

Keys of its own: `on` (a field, required), `cases` (a map from a value's spelling to a **choice**), `else` (a choice, optional). A choice is a node of `kind` (one of `circle`, `symbol`, `text`, `rect`), `channels`, `options`, `style` and `label`, with no `data` and no `frame`: its channels are the choose layer's with its own over them (visualize D-194). The value names a case by its spelling, as a style name is matched, never made into an atom. A value no case names draws `else`, and with no `else` nothing: the row is skipped, never a fault. **Drawing**: the rows are split by case; each case's rows are drawn by its child kind over exactly those rows; the cases are drawn in the order of their names, then `else`, inside one group `class="mw-layer mw-layer-choose"`. **Coverage**: an `on` field whose schema declares `values` needs a case for each, or an `else`; a missing one is `{:uncovered, values}` at `cases`, checked when the slot's schema is known ([05-data-and-state.md](05-data-and-state.md)). Legend: the declared values, each swatched by its case's style. Budget: `w`. Summary word: the first case kind's.

```test:layers-choose-rule
a choose layer draws each row by the case its on value spells, else by else, else nothing; cases draw in name order then else in one group; children inherit and override its channels; a declared value with no case and no else is reported at cases
```

### 4.16 tiles {#layers-tiles}

Channels: none. Rows: none (`data` not required; one given is checked and read by nothing). Models: `[:geographic]`, tile-aligned ([03-coordinates.md](03-coordinates.md#coords-geographic-tiles)). Order: `:beneath`. Targets: `[:svg]`. Key of its own: `tiles`, a node of `url` (required: the provider's template with `{z}`, `{x}`, `{y}` and optionally `{s}`), `attribution` (required, text), `subdomains` (`["a", "b", "c"]`) and `max_zoom` (`19`).

**Tiles go through the proxy.** The kind's `assets/1` declares a proxy route for the template, `%{name: "tiles", url: <url>, types: ["image/png", "image/jpeg", "image/webp"]}`, and an image's `href` is the route's same-origin path for the tile, never the provider's URL. The host mounts Macaw's one proxy and enables the provider's origin ([macaw spec/10 §1.1](https://github.com/dcoai/macaw/blob/main/spec/10-web.md)). Tiles are assets, never data. visualize's `TileProxy` route is not carried over. Two `tiles` layers in one Frame with different templates declare routes `"tiles"` and `"tiles-2"`, in document order.

**Drawing.** From the model's projection: the zoom, the tiles covering the plot, and each one's path (`{s}` is `subdomains[rem(x + y, n)]` over the wrapped column) from `Macaw.Draw.Geo.Tiles` ([09-draw-geo.md](https://github.com/dcoai/macaw_draw/blob/main/spec/09-draw-geo.md)):

```
group  class="mw-layer mw-layer-tiles", clip: rect 0 0 width height (inside)
├── image  href=<proxy path>, x, y, width, height        one per tile, row then column
└── text   x: width − 4, y: height − 4, text-anchor end, class="mw-attribution"   the attribution
```

The tiles are **clipped to the plot** (visualize D-209), so one frame's basemap never paints over another's. **The attribution is always drawn**, in the plot's bottom-right corner, in the layer's style over the `label` style, `text-anchor` `end` whatever the style says. The library never fetches a tile: the browser loads each image, and a broken template shows as broken images, not a fault. The images carry no style. Legend: none. Budget: `nil`. Auxiliary. On a page with a canvas, the tiles are the **backdrop** document beneath the canvas and the attribution sits in the SVG layer above it ([10-rendering.md](10-rendering.md)). A whole-chart canvas is not a basemap's renderer, so a frame with tiles renders its other layers to SVG or to a canvas stacked over the backdrop (visualize D-120).

```test:layers-tiles-rule
a tiles layer declares its proxy route and writes same-origin proxy paths, never the provider's URL; it draws the covering tiles row then column clipped to the plot, under every other layer whatever the document order, with the attribution in the bottom-right corner; it reads no rows and is refused under a non-aligned projection
```

### 4.17 Polar and geographic placement of every kind {#layers-model-placement}

In a geographic frame the positional channels of `line`, `area`, `symbol`, `circle`, `text`, `choose` and `rect` read the pixel columns the `projection` step adds (`"x"`, `"y"`, §7.2): a route is a `line` over a projected track, a city a `symbol`. A row the projection clips places nothing, so a per-row kind drops it and a line breaks there. In a layout frame they read the layout's pixel columns. The polar bend is the model's ([03-coordinates.md](03-coordinates.md#coords-polar-bend)), applied to the kinds with `bend?/0`.

```test:layers-model-placement-rule
in a geographic frame line, symbol and circle place at projected pixels and drop or break at clipped rows; in a layout frame they place at the layout's pixels
```

## 5. The second cut's kinds {#layers-second-cut}

Specified as contracts now, so the behavior anticipates them. Each is built later as a kind of `macaw_frame`'s package (or a package of its own), passes the kit, and ships its fixtures. Where it needs a statistic, that is a `macaw_data` operation (macaw_data#309), never the kind's own arithmetic.

### 5.1 Chart kinds {#layers-second-charts}

| Kind | Channels (req in bold) | Draws | Needs | Budget |
|---|---|---|---|---|
| `box` | **`x`** (category), **`q1`**, **`median`**, **`q3`**, `lo`, `hi` (whiskers), `series` | a box from `q1` to `q3` across the band, the median line, whiskers to `lo` and `hi`; outliers are a `symbol` layer over the `box` step's outlier output | the `box` aggregate (macaw_data#309) | `ceil(w / 2)` |
| `violin` | **`x`** (category), **`y`** (number), **`density`** (number), `series` | a mirrored area per category, its half-width the density scaled to the band | the `density` operation (macaw_data#309) | `4 × w` |
| `candle` | **`x`** (time), **`open`**, **`high`**, **`low`**, **`close`** | a body from open to close (the theme's `good` when close ≥ open, else `bad`, each with its glyph) and a wick from low to high; an `ohlc` option draws ticks instead of a body | `first`, `last`, `min`, `max` per bucket (macaw_data#309) | `ceil(w / 3)` |
| `interval` | **`x`**, **`lo`**, **`hi`**, `y`, `series` | an error bar: a line from `lo` to `hi` at `x` with caps of `cap` width; horizontal with `y` given instead | none | `w` |
| `segment` | **`x0`**, **`y0`**, **`x1`**, **`y1`**, `series` | a straight segment per row: slope charts and dumbbells (with `circle` or `symbol` layers at each end) | none | `w` |
| `polyline` | **`dimension`** (category), **`value`** (number), **`id`** (identity) | one polyline per `id` across the dimensions, each dimension's value through its own scale: parallel coordinates | the `parallel` spatial step (§7.2), which maps each dimension through its own declared scale, a frame concern | `w` |

The remaining second-cut chart types are **catalog fragments over existing kinds**, with no new kind: waterfall (`rect` over the `cumulative` operation), funnel (`rect` centered by a `funnel` spatial step), bullet (`rect` and `rule`), calendar heatmap (`rect` over the `time_parts` operation), density (`area` over `density`), ridgeline (`area` with per-ridge `y0` over `density`), dumbbell and slope (`segment` and `circle`) ([13-catalogs.md](13-catalogs.md#catalogs-second-cut)).

```test:layers-second-charts-rule
each second-cut chart kind declares the channels, models and budget of its contract and passes the layer kit over its fixtures; a statistic it needs is a macaw_data operation and is never computed by the kind
```

### 5.2 Diagram kinds {#layers-second-diagrams}

A diagram is a **layout** model ([03-coordinates.md](03-coordinates.md#coords-layout)) plus these kinds plus a **text form** ([02-document.md](02-document.md)). The layout assigns every position. The kinds draw what it assigned.

| Kind | Channels (req in bold) | Options | Draws |
|---|---|---|---|
| `node` | **`x`**, **`y`**, **`width`**, **`height`** (pixels, the layout's), **`label`** (text), `shape` (category), `series` | `shape` default (`rect`, `round`, `stadium`, `circle`, `diamond`, `hexagon`, `parallelogram`, `cylinder`, `actor`, `note`), `padding` (`8`) | the shape at its box and its label inside it, wrapped to the box by the Frame's measurer (the text estimate without one); one per row |
| `edge` | **`path`** (the layout's routed path), `label` (text), `head`, `tail` (category: `none`, `arrow`, `open`, `diamond`, `circle`, `cross`), `line` (category: `solid`, `dashed`, `dotted`, `thick`), `series` | — | the routed path with its markers, its label at the path's midpoint on a background-colored box |
| `lane` | **`y0`**, **`y1`**, **`label`**, `series` | `header` (`120` px) | a horizontal band per row with its header: swimlanes, sequence participants' lifelines (vertical with `x0`, `x1`) |
| `grid` | **`x0`**, **`x1`**, `label` | — | the Gantt time grid's columns and their headers (a calendar's days, weeks or months) |

The layouts they read (the layered DAG with edge routing, sequence lanes, swimlanes, the Gantt grid, the radial tree) are [08-draw-layouts.md](https://github.com/dcoai/macaw_draw/blob/main/spec/08-draw-layouts.md)'s, run as spatial steps (§7.2). Each output carries `x`, `y`, `width`, `height` for nodes and `path` for edges in pixels. A node's and an edge's identity are the diagram's ids, so a pick writes `selection` with the node's id and hover outlines a node's edges ([03-coordinates.md](03-coordinates.md#coords-layout-hit)).

```test:layers-second-diagrams-rule
node, edge, lane and grid draw at the layout's pixels with their shapes, markers and fitted labels, and pass the layer kit; a pick on a node writes its id
```

### 5.3 Map kinds {#layers-second-maps}

| Kind or step | Contract |
|---|---|
| choropleth | a fragment, not a kind: a `path` layer over a `projection` step of a region geometry role, its fill a `color` scale over a value role joined by the regions' identity ([13-catalogs.md](13-catalogs.md#catalogs-second-cut)) |
| `flow` (kind) | **`x0`**, **`y0`**, **`x1`**, **`y1`** (projected ends), `value` (width), `series`: a curved arc per row from origin to destination, its width scaled by `value`; a `great_circle` option samples the geodesic before projecting |
| route | a fragment, not a kind: a `line` over a projected track, gap-broken by its window field (§6) |
| `cluster` (spatial step) | points in pixels grouped within `radius` (`40`) by a grid-and-merge pass at the view's zoom, yielding one row per cluster with `x`, `y`, `count` and the member identities, drawn by `circle` and `text` layers; re-run on every view change |
| `vector_tiles` (kind, later) | a basemap of vector tiles through a proxy route (`types: ["application/vnd.mapbox-vector-tile"]`), styled by theme roles, beneath every other layer as `tiles` is; specified when built |

```test:layers-second-maps-rule
a flow draws one arc per row from its projected origin to its destination with width by value and follows the geodesic when asked; the cluster step groups pixel points within its radius at the view's zoom and re-runs on a view change
```

## 6. Gap breaking {#layers-gaps}

A series is **placed by its window field and broken at every gap longer than the source's continuity, or the delivery's resolution if that is larger** (visualize spec/15 §8.5, D-154, `Visualize.Board.Rows`). This is a property of the `line`, `area` and `percentile_band` kinds (the kinds that draw one path through many rows), read from the delivery and the slot's schema, never a board's or a surface's. A gap in the data is drawn as a gap, never as a straight line across it.

1. **The axis.** The field the layer's `x` reads, when it is the slot's window field (a `:time` or `:number` field the schema marks `window`). A line over a `projection` step's pixels (a route, §5.3) is placed by the slot's window field, its value fields the projected longitude and latitude. Any other layer whose `x` is not the window field is not gap-broken.
2. **Order.** The layer's rows are placed in window-field order. A delivery whose window column is already non-decreasing (one pass over the packed column checks it) is used as it is; otherwise the layer uses a stable sort permutation of the column, computed once per delivery and cached in the Frame's value. The delivery is never rewritten.
3. **Series.** Gaps are measured within a series: the layer's `series` channel's field when it has one, else the slot's declared identity, else the whole delivery.
4. **The threshold**, per value field the layer reads (`y` for a line; `y`, `y0`, `y1` for an area; `median` and the four band fields for a percentile band): `max(continuity, resolution)`. `continuity` is the field's schema `continuity`, in seconds for a `:time` window field and in the field's own units for a `:number` one. `resolution` is the delivery's `served.resolution` in the same units: a number as it is, a name as its seconds (`second` 1, `minute` 60, `hour` 3,600, `day` 86,400, `week` 604,800), an unknown name or `nil` as `0`. A field with no `continuity` is never broken: the delivery's resolution alone does not say where data is missing.
5. **The measure.** An instant is measured in seconds (a `DateTime` by its epoch microseconds over 10⁶, a `NaiveDateTime` likewise, a `Date` by its days × 86,400); a number as itself.
6. **The break.** Between two consecutive placed rows of a series whose window readings differ by more than a field's threshold, the field's path breaks. A path layer breaks where **any** of its value fields breaks, since a path cannot be half defined. The break is a mask over the packed columns given to the generator's `defined`. **No row is inserted**: visualize's break rows (a copy of the earlier row with the field `nil`) become a boolean column the generator reads.
7. **Reductions.** A reduced delivery (`reduced_with: m4` or `lttb`) keeps each run's first row through its gaps ([macaw_data 04 §4.4](https://github.com/dcoai/macaw_data/blob/main/spec/04-operations.md#operations-lttb)), so a gap survives a reduction and the resolution it reports is the spacing it served.

Breaks are computed once per delivery to the slot, in one pass over the window column per series, linear in the rows, and reused by every render until the next delivery.

```test:layers-gaps-rule
a line over a window field breaks where consecutive readings of a series differ by more than the larger of the field's continuity and the served resolution, a named resolution read in seconds; a field with no continuity never breaks; a numeric window field measures in its own units; series are the series channel, else the declared identity, else all rows
```

```test:layers-gaps-order
an out-of-order delivery is drawn in window order through a stable permutation without rewriting the delivery; an ordered one is used as it is; ties keep their order
```

```test:layers-gaps-columns
breaks are a mask over packed columns with no row inserted, computed once per delivery in one linear pass, and an area or a percentile band breaks all its paths where any of its fields breaks; a gap survives an m4 or lttb reduction
```

## 7. The data pipeline, split {#layers-pipeline}

visualize ran a mark's data through one pipeline, `Visualize.Chart.Transform`, mixing **data steps** (filter, bin, aggregate) with **spatial steps** (layouts, projections, pixel binning) (visualize spec/14 §5.4, D-62). Macaw splits them along what they read:

- **Data steps are `macaw_data` operations.** They read a table and answer a table, with no geometry, so the same computation runs in a frame and in a derived source unchanged ([macaw_data 04](https://github.com/dcoai/macaw_data/blob/main/spec/04-operations.md)). A page author may move one into a derived source.
- **Spatial steps stay in the frame.** They read the plot, the projection or a layout, so they need the frame's context. They implement the same `Macaw.Data.Transform` behavior, declaring `needs/0` ([macaw_data 04 §1.1](https://github.com/dcoai/macaw_data/blob/main/spec/04-operations.md#operations-transform)), and so are unreachable from a derived source, which has no frame.

### 7.1 Where each of visualize's steps goes {#layers-pipeline-map}

| visualize op | Macaw | Needs |
|---|---|---|
| `filter`, `take`, `window`, `sort`, `fold`, `bin`, `spectrum` | the `macaw_data` operation of that name | none |
| `sum` | `macaw_data`'s `sum` (and `aggregate` with `fn`) | none |
| `lttb`, `m4` | the `macaw_data` operations, their `n` and `width` frame-bound (`"plot"`) | the frame's width, resolved before the step runs |
| `stack` | `macaw_data`'s `stack` (its implementation `Macaw.Data.Stack`, ported from `Visualize.Shape.Stack`) | none: it reads values, not geometry |
| `tree`, `cluster`, `pack`, `partition`, `treemap` | `Macaw.Frame.Transforms.Tree`, `.Cluster`, `.Pack`, `.Partition`, `.Treemap` | `[:frame]` |
| `chord`, `sankey` | `Macaw.Frame.Transforms.Chord`, `.Sankey` | `[:frame]` |
| `force` | `Macaw.Frame.Transforms.Force`, with `prepare/3` for the one run per realization | `[:frame]` |
| `contour`, `density` (named `density_2d`), `hexbin` | `Macaw.Frame.Transforms.Contour`, `.Density`, `.Hexbin` | `[:frame]` |
| `delaunay`, `voronoi` | `Macaw.Frame.Transforms.Delaunay`, `.Voronoi` | `[:frame]` (the Voronoi's bounds) |
| `projection` | `Macaw.Frame.Transforms.Projection` | `[:projection]` |
| (new) `parallel`, `funnel`, `ridge`, `month_outline`, `cluster` (points) and the second cut's diagram layouts | `Macaw.Frame.Transforms.*` | `[:frame]` |

```test:layers-pipeline-map-rule
every visualize op resolves in the registry to the macaw_data operation or the frame transform of the table; data steps declare no needs and spatial steps declare theirs; a spatial step in a derived source is refused with its need
```

### 7.2 The spatial steps {#layers-pipeline-spatial}

Each is visualize's step (visualize spec/14 §5.4.2–§5.4.4) with Macaw's conventions: it reads and answers a `Macaw.Data.Table`, its options are declared `Option`s, its added columns are **strings** (`"x"`, `"y"`, `"x0"`, `"path"`, `"depth"`), a `path` column is `:term` holding `Macaw.Draw.IR.Path`s, and it refuses what it cannot read with a fault, never a raise ([macaw_data 04 §3.1](https://github.com/dcoai/macaw_data/blob/main/spec/04-operations.md#operations-validate)):

- **Hierarchies** (`tree`, `cluster`, `pack`, `partition`, `treemap`): `id` and `by` (the parent, `nil` or `""` for the root) stratify the rows; `field` is summed (`nil` as `0`), else leaves are counted; `size` (default the plot) and `padding` (`0`) reach the layout, `tile` (`squarify`) the treemap's. `output: "nodes"` (default) is one row per node in pre-order with `depth`, `height`, `value`, `branch` (the zero-based index of the root's child the node descends from, `nil` for the root: what a hierarchy is colored by, visualize D-46, carried by visualize's presets' row mapping and here by the step) and the layout's positions (`x`, `y`; `x`, `y`, `r`; `x0`, `y0`, `x1`, `y1`). `output: "links"` (tree, cluster, pack) is one row per parent–child pair with `source`, `target`, both ends and `path`, the link of `orientation` (`vertical`) and `link` (`curve`, `elbow`, `line`). A cycle in the parent relation, two roots or a parent that is no node is `{[i, "by"], {:hierarchy, reason}}`.
- **Graphs** (`chord`, `sankey`, `force`): `fields: [source, target]` and `field` the flow's value (required by chord and sankey, `1` by default for force); the nodes are the distinct ids in order of first appearance, or the rows of the `nodes` table in the context's `sources` (keyed by `id`). A flow naming a node the table lacks is `{[i, "fields"], {:unknown_node, id}}`. Chord: `padding` the pad angle; `output: "groups"` or `"chords"`; the radius from `size`, the center always the frame's (visualize #488). Sankey: `padding` (`8`) the node gap, node width `24`; `output: "nodes"` or `"links"` with each link's ribbon `path`. Force: `strength` (`−30`), `distance` (`30`), `alpha` (`0.3`), `ticks` (`3`); a node row with numeric `x` and `y` starts there; its warm run is the layout model's ([03-coordinates.md](03-coordinates.md#coords-layout-run)).
- **Geographic** (`projection`, `delaunay`, `voronoi`, `contour`, `density_2d`, `hexbin`): `projection` reads `fields: [longitude, latitude]` (adding `x`, `y`) or `field`, a geometry (adding `path`, `x`, `y` as its centroid). A clipped row keeps its place with `nil`s (visualize D-130). Bad data (a missing or non-numeric coordinate, a geometry that is no map) is dropped. The others read pixel `fields: [x, y]` and drop a `nil` point: `delaunay` (`triangles`, `hull`), `voronoi` (`cells` bounded by the plot, `edges`), `contour` (`field` over a `size: [columns, rows]` grid, `thresholds` `10`, rings stretched to the plot; or, with `bounds: [west, south, east, north]`, rings as GeoJSON polygons in degrees under `geometry`, the grid spanning the bounds, for a following `projection` step to draw on a map), `density_2d` (`bandwidth` `20`, `thresholds` `20`, cell `4`, weight `field`; visualize's `density`, renamed so it never collides with `macaw_data`'s `density`, 05 §5.3), `hexbin` (`radius` `20`; `cells` with `count` and `path`, or `points` with `cx`, `cy`, `count`).

Every spatial step's `outputs/2` names its columns and their types, and `outputs/2` agrees with `run/3` on every fixture.

```test:layers-pipeline-spatial-rule
each spatial step answers visualize's rows with string column names and Macaw.Draw.IR.Path paths, refuses a malformed hierarchy or an unknown node as a fault at its option, keeps clipped rows with nils, drops bad coordinates, and its outputs agree with its run on every fixture
```

### 7.3 Running a layer's steps {#layers-pipeline-run}

A layer's steps are one list, data and spatial steps in any order, validated together by `Macaw.Data.Operations.validate/3` against the host's registry with the frame's context when the document is validated. They run through `Macaw.Data.Operations.apply/4` (through `Operations.Cache` where the step is column-native, so a delivery of a chunked table re-runs only the chunks that changed) with the context `%{frame: %{width, height, center}, projection, now, schema, sources, prepared}` from the model's `context/1` ([03-coordinates.md](03-coordinates.md#coords-callbacks)):

- **once per delivery to the slot**, or a change of the plot's size for a step that reads the frame, never per render;
- **shared** between layers whose step lists up to some step are identical (by `step_digest/2`): two layers over `stack(fields)` of one slot run the stack once;
- **answered as values:** a step's fault stops that layer's pipeline and is carried in the Frame's drawn state at the layer's path ([01-components.md](01-components.md)); the other layers draw.

`now` is the surface's now as the contained value was given it, never a clock read, so a relative `window` step reads the same rows on every render of one delivery.

```test:layers-pipeline-run-rule
a layer's steps run once per delivery and on a resize only when one reads the frame, never per render; layers sharing a step prefix run it once; a step's fault stops only its layer, carried at its path; now is the surface's
```

## Decisions made in this file {#layers-decisions}

- **The first cut carries all sixteen of visualize's mark types.** The proposal lists twelve, but its own first-cut catalog cannot be drawn without `x_band`, `rose`, `path` and `circle` (§4).
- **Channels declare the Frame's slot roles.** A field a channel or a step option reads before any step becomes a role named by its document spelling, and the surface binds it. Columns a step derives are checked against `outputs/2` and are not roles (§1.2).
- **Layer options reuse `Macaw.Data.Operations.Option`.** One option vocabulary serves steps and layers.
- **Gap breaking applies to `line`, `area` and `percentile_band`.** The proposal's "band" is read as the band-shaped path kind. visualize's per-row `band` (a status stretch) draws one rectangle per row and has no path to break.
- **Gap breaking needs a field's continuity.** The delivery's resolution only raises the threshold. A field with no continuity never breaks, since a resolution alone does not say data is missing.
- **Gap breaking groups series by the layer's `series` channel,** then the declared identity, then the whole delivery. visualize used every `:category` field of the schema; the layer's own series is the narrower and correct grouping for one layer.
- **Gaps are a mask, not inserted rows.** The delivery is never rewritten, and layers read packed columns.
- **`stack` is `macaw_data`'s `stack` operation, not a frame step.** The proposal places stacking with the spatial steps, but `macaw_data` already ports it (macaw_data 04 §4.8). It reads values, not geometry, so it needs no frame.
- **The spatial steps are `Macaw.Data.Transform` members with `needs/0`.** They register through the same package list as the layer kinds.
- **Waterfall, funnel, bullet, calendar heatmap, density, ridgeline, dumbbell and slope are fragments over existing kinds.** Only `box`, `violin`, `candle`, `interval`, `segment` and `polyline` are new chart kinds.
- **The hierarchy steps output `branch`.** visualize's presets computed it in their assign mapping, which Macaw does not have.
- **The `contour` step takes `bounds`** and answers geographic rings for a projection, so a map's contour layer is a contour step followed by a projection (13-catalogs.md).
- **Layer CSS classes are `mw-layer mw-layer-<kind>`, and data attributes use `data-mw-`.** This follows Macaw's prefix.
- **A tiles layer's proxy route is named `"tiles"`,** with `"tiles-2"` and on for further templates in document order.
