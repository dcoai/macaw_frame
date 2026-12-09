# 02 — The frame document {#frame-document}

A Frame draws a **design**: a value that names its data slots, its coordinate model, its layers and its labels without a function anywhere in it, so that it can be stored, diffed, shared, built by a tool, written as text and drawn against different data. The design is a document of one **`macaw_layers` document type**, `Macaw.Frame.Document`. This file is that type's contract: every key with its type, default and merge rule; the style grammar; the frame key; layers naming registered kinds; labels; variables as parameters; composition, versions and migrations; validation; the map, JSON and text forms; compilation; presets; inspection; typed fragments; and the theme mode's frame side.

It is visualize's declarative chart (visualize spec/14 §1–§15, §17, §19, §20), moved onto Macaw's seams:
- **visualize's chart schema, validator, codec and migrations are replaced by a `macaw_layers` document type** (frame proposal §6, §13). The kernel ([macaw_layers 01](https://github.com/dcoai/macaw_layers/blob/main/spec/01-kernel.md)) owns names, faults, version lines, gates, forms, tags and the digest; the fragment machinery ([macaw_layers 02](https://github.com/dcoai/macaw_layers/blob/main/spec/02-fragments.md)) owns compose, stack, masks, variables, use sites and composites; the store ([macaw_layers 03](https://github.com/dcoai/macaw_layers/blob/main/spec/03-stores.md)) owns ids and bundles; the theme ([macaw_layers 04](https://github.com/dcoai/macaw_layers/blob/main/spec/04-themes.md)) owns colors, roles, ramps and the palette. This type supplies only what its keys mean. visualize#977 and #980 already moved visualize's chart onto these behaviors (`Visualize.Chart.Type`, D-239, D-287), and the implementation copies that module's callbacks.
- **visualize's closed mark list is replaced by registered layer kinds** (§5). The per-kind channels, options and keys live in [04-layer-kinds](04-layer-kinds.md); this file says how a layer names its kind and how the kind validates what is its own.
- **visualize's board variables are replaced by parameters at the use site** (§7), bindable to state sources ([macaw spec/03 §1.4](https://github.com/dcoai/macaw/blob/main/spec/03-state.md)).
- **visualize's presets as LiveView function components are replaced by registered fragments** (§14).
- **A design is one visual** (§4): it holds its frames by name, usually one, sometimes several (a focus plot over its context, an inset over a plot, a row of windows) placed by the design's layout grid, drawn by one Frame component as one picture with one summary and one keyboard reach. "One visual" means one component, not one coordinate system: each frame has its own. A page composes Frame components, and a frame composes layers ([00-overview](00-overview.md)).

Names in a design are strings, matched by spelling. The library's own vocabularies (node keys, enumerations, units, scale kinds, theme slots, merge rules) stay atoms, read from a document only by lookup in a closed table (macaw_layers 01 §2).

| Module | What it is | From visualize |
|---|---|---|
| `Macaw.Frame.Document` | the document type: `Macaw.Layers.Document`, `Version`, `Fragment` and `Form`; `read/2`, `check/2`, `compile/3` and the public functions of §13 | `Visualize.Chart.Type`, `Visualize.Chart` |
| `Macaw.Frame.Document.Schema` | the key specs of every node kind, as data, built once at compile time | `Visualize.Chart.Schema` |
| `Macaw.Frame.Document.Schema.Design`, `.Frame`, `.Layer`, `.Spec` | the tables of the design-level, frame-level and layer-level kinds, and the spec builder | `Visualize.Chart.Schema.Design`, `Schema.Frame`, `Schema.Mark`, `Schema.Spec` |
| `Macaw.Frame.Document.Validator` | `validate/1`: every fault of a value by path | `Visualize.Chart.Validator` |
| `Macaw.Frame.Document.Validator.*` | the validator's parts: bindings, colors, context, cycles, defaults, domain, frames, generators, held, motion, palette, types, units, words | `Visualize.Chart.Validator.Bindings`, `.Colors`, `.Context`, `.Cycles`, `.Defaults`, `.Domain`, `.Frames`, `.Generators`, `.Held`, `.Motion`, `.Palette`, `.Types`, `.Units`, `.Words` |
| `Macaw.Frame.Document.Migration` | the version line's steps and `canonical/1` | `Visualize.Chart.Migration.canonical/1`, `Migration.Named` (the steps themselves are new: the line starts at 1, §9) |
| `Macaw.Frame.Document.Tags` | the type's `$` tag table (`use Macaw.Layers.Tags`) | `Visualize.Chart.Type.Tags`, `Visualize.Chart.Codec.Tags` |
| `Macaw.Frame.Document.Words` | `keys/0` and `atoms/0`, the closed vocabularies a reader looks words up in | `Visualize.Chart.Words` (lookups through `Macaw.Base.Vocabulary`) |
| `Macaw.Frame.Document.Limits` | the type's counts: ticks, iterations and the counts a step reads | `Visualize.Chart.Limits` (`counts/2`; `structure/2` is `Macaw.Layers.Limits`) |
| `Macaw.Frame.Text` | a text's parts, holes and lines; widths through `Macaw.Draw.Text.width/2,3` on the Frame's resolved measurer: `measurer/2` resolves it, `measure/2` reads it and `in_font/2` sets it in a style's font (07 §20) | `Visualize.Chart.Text` |
| `Macaw.Frame.Style` | style resolution, merge, projection and binding | `Visualize.Chart.Style` |
| `Macaw.Frame.Style.Parts`, `.Defaults`, `.Sizes`, `.Motion`, `.Generated`, `.Inherited`, `.Explain` | the parts and their shorthands, defaults by container, unit sizes, motion parts, generator results, inherited keys, and `explain/2` of an element | `Visualize.Chart.Style.Parts`, `.Defaults`, `.Sizes`, `.Motion`, `.Generated`, `.Inherited`, `.Explain` |
| `Macaw.Frame.Fact` | a schema fact in a design | `Visualize.Chart.Fact` |
| `Macaw.Frame.Document.Facts` | the contract and the facts, resolved against slot schemas | `Visualize.Chart.Facts` |
| `Macaw.Frame.Document.Coverage` | coverage of a field's declared values | `Visualize.Chart.Coverage` |
| `Macaw.Frame.Document.Types` | the type check of a binding | `Visualize.Chart.Types` |
| `Macaw.Frame.Document.Apply` | application: variables resolved, slots bound, facts resolved | `Visualize.Chart.Template`, `Visualize.Chart.Bound` |
| `Macaw.Frame.Document.Composite` | placement of a site by its kind, scoping, reference inlining | `Visualize.Chart.Composite`, `Visualize.Chart.Refs` |
| `Macaw.Frame.Document.FreeVars` | the variables a stack still demands, with their parameter declarations and expectations | `Visualize.Chart.FreeVars` |
| `Macaw.Frame.Compiled` | the compiled design a Frame's `init/2` holds (§12) | `Visualize.Chart.Compiled` (its struct; regions and targets are [10-rendering](10-rendering.md)'s) |
| `Macaw.Frame.TextForm` | the text-form behavior, its registry, and positioned faults (§11.3) | new |
| `Macaw.Frame.Preset` | the preset behavior and registry: presets as registered fragments (§14) | `Visualize.Chart.Presets` |
| `Macaw.Frame.ThemeSheet` | the fixed samples a theme is judged on, drawn under it (§17) | `Visualize.Chart.Builder.ThemeSheet` |

## 1. The document type {#document-type}

### 1.1 One value, judged by its type {#document-value}

**A design is a BEAM term**, its forms adapters at the edge (macaw_layers 00 §2). `Macaw.Frame.Document` implements four behaviors:

| Behavior | What it supplies | § |
|---|---|---|
| `Macaw.Layers.Document` | `validate/1`: every fault of a value, ordered by path | 10 |
| `Macaw.Base.Version` | `current/0` and `step/2`, the type's own version line | 9 |
| `Macaw.Layers.Fragment` | `root/0`, `key/2`, `identity/2`, `kinds/0`, `wrapper/1`, `place/3`, `holes/3`, `bind_holes/4`, `normalize/4`, `under/3`, `scope/3`, `place_whole/2`, `inline/2`, `decompose/1` | 8, 16 |
| `Macaw.Layers.Form` | `tags/0`, `keys/0`, `atoms/0`, `encode_value/1`, `decode_value/2`, `name_map?/1` | 11 |

- **The root kind is `:design`.** A whole document is a `:design` node; any part of one is a fragment of the type (macaw_layers 02 §1).
- **`Document.check(value, Macaw.Frame.Document)` judges a value built in Elixir** with no encoding and no limit; a document from elsewhere is read through the gates (`Macaw.Layers.Form.read/3`) and judged the same way (macaw_layers 01 §5).
- **The value carries no `version` key.** The version is the kernel's stamp, `"$version"`, written by the forms and read before anything else of a document (macaw_layers 01 §4). A value built in Elixir is at the current version by construction.
- **Nothing raises on input.** Every public function of this file that takes a document, a fragment, a binding or a host's option answers `{:ok, value}`, `:ok` or `{:error, faults}`, every fault by path (macaw_layers 00 §3). A raise is asked for by name, as a `!` twin of the same name and arity. A host's generator that raises (§3.13) is a host bug and surfaces as one: nothing catches it.

```test:document-behaviors
Macaw.Frame.Document implements Macaw.Layers.Document, Version, Fragment and Form, its root/0 is :design, and Document.check/2 of a valid design built in Elixir is {:ok, design} with no form written
```

```test:document-no-raise
over generated malformed designs, fragments, bindings and options, every public function of Macaw.Frame.Document and Macaw.Frame.TextForm answers {:ok, _}, :ok or {:error, faults}, never a raise
```

### 1.2 Four levels {#document-levels}

The map has four levels and nothing deeper. Every node kind is listed by `Macaw.Frame.Document.Schema.kinds/0`, `:design` first (visualize spec/14 §1.2).

| Level | Nodes | Node kinds |
|---|---|---|
| 1 | the design | `:design` |
| 2 | meta, slots, vars, theme, styles, defs, defaults, the layout grid, interaction, frames, layers, labels | `:meta`, `:slot`, `:var`, `:theme`, `:style`, `:paint`, `:defaults`, `:grid`, `:interaction`, `:frame`, `:layer`, `:label` |
| 3 | a frame's margin, scales, axes, legend, projection, fit, facet, layout, viewport; a layer's data, channels, scales, offset, options, inline label and tooltip, and the keys its kind adds (§5.3); a style's parts (§3.1); a paint's stops; the defaults of a frame, a layer, a label and an axis, and a container's defaults for one layer kind (§3.8) | `:margin`, `:scale`, `:axis`, `:legend`, `:projection`, `:fit`, `:facet`, `:layout`, `:viewport`, `:data`, `:channels`, `:layer_scales`, `:layer_offset`, `:options`, `:layer_label`, `:tooltip`, `:stroke`, `:font`, `:text_layout`, `:effect`, `:marker`, `:curve`, `:stop`, `:style_transition`, `:part_transition`, `:style_animation`, `:style_enter`, `:style_exit`, `:kind_defaults`, `:transition` |
| 4 | tick specs, an axis's measure, a step of a layer's data, the parts of a text, the stops of a gradient written in a style | `:ticks`, `:measure`, `:step`, and the `:text` type of §1.4 |

Collections are lists (`layers`, `labels`, `axes`, a data node's `steps`); named declarations are maps keyed by name (`slots`, `vars`, `styles`, `defs`, a frame's `scales`). A layer references scales, styles and slots by name, never by nesting: that is what makes fragments composable (§8) and a design diffable (visualize D-57).

```test:document-kinds
Schema.kinds/0 lists every node kind of the table, :design first, and describe/1 answers a key spec for every key of every kind
```

### 1.3 Facets {#document-facets}

Every key carries one of five **facets**, read from the schema and never from a hand-written list (visualize spec/14 §1.3). A container's facet is the facet of what it holds.

| Facet | Keys that |
|---|---|
| `:binding` | name a slot, a variable or a field, or say how much of a slot to ask for: `slots`, `vars`, `budget`, `data`, `slot`, `steps`, `field`, `by` |
| `:channel` | map a field onto a scale: `layers`, `channels` and every key of a channels node |
| `:geometry` | fix a size, position, extent, angle, scale or tick geometry: `frames`, `layout`, `kind` of a frame, `box`, `cell`, `margin`, `scales`, `axes`, `side`, `ticks`, `options`, `render` |
| `:style` | choose presentation: `theme`, `styles`, `defs`, `defaults`, `style` and every key of the style grammar (§3) |
| `:content` | carry text, formats and identification: `meta`, `labels`, `text`, `format`, `label`, `id` |

`Schema.keys(kind, facet)` answers one kind's keys of a facet, in table order. A tool that groups keys (a form, a theme's overridable slots, the compiler's static split) reads it.

```test:document-facets-rule
every key spec carries exactly one of the five facets, and Schema.keys/2 answers a kind's keys of a facet in table order
```

### 1.4 Types {#document-types}

The schema types every key with one of these terms; `Schema.describe/1` answers them as data.

| Type | Accepts |
|---|---|
| `:integer`, `:number`, `:boolean`, `:string` | the term of that name (`:number` is an integer or a float) |
| `:name` | a non-empty string naming a slot, a variable, a style, a paint, a scale or a field; an atom given in Elixir is read as its string (macaw_layers 01 §1) |
| `{:enum, [a, …]}` | one of the listed atoms; a document's string is looked up, never made an atom |
| `{:list, t}`, `{:map, t}` | a list of `t`; a name map of `t` |
| `{:node, kind}` | a node of `kind`, validated recursively |
| `{:one_of, [t, …]}` | any of the listed types |
| `{:ref, :scale \| :style \| :slot \| :var \| :paint}` | a name declared under the frame's `scales`, or under `styles` (or the theme's palette, §3.3), `slots`, `vars` or `defs`; an id `{kind, n}` of that kind (§16.2); or, at a style site, an inline node |
| `:layer_kind` | a registered layer kind's name, a string (§5.2) |
| `:model` | a registered coordinate model's name, a string (§4.1) |
| `:field` | a name of a field of the layer's slot (§5.4) |
| `:field_ref` | `{:field, f}` with `f` a `:field`: how a per-datum value reaches a style or a text |
| `:channel` | a `:field`, a number (a constant channel), a `:field_ref` or `{:scale, :min \| :max}` (§5.3) |
| `:generator` | `{:generate, name, args}`: a host generator's call resolved at render (§3.13) |
| `:extent` | `:auto`; a two-element list of numbers, `DateTime`s or `:auto`; or a list of categories; a member may be a variable or a fact |
| `:range` | a list of positions (numbers, `DateTime`s, variables, facts) or of color positions (§4.3) |
| `:key_order` | `{:keys, [name, …]}`: a stacking order fixed by the series keys, bottom first |
| `:adopted` | `{:frame, f, s}`: the scale `s` of the frame `f`, written under a scale name in place of a node (§4.3) |
| `:budget` | a positive integer of rows, or `{:per_px, k}` with `k` a positive number (§2.9) |
| `:text` | a string with holes: `#{var(name)}`, `#{field(name)}`, `#{fact(slot, field, key)}`; a literal `#{` is `\#{` (§7.4) |
| `:anchor` | `:title`, `:subtitle`, `:caption`; `{:axis, s}`; `{:frame, c}` with `c` one of `:top_left`, `:top_right`, `:bottom_left`, `:bottom_right`, `:center`; `{:data, [x, y]}` (§6.3) |
| `:color` | a typed color of macaw_layers 04 §1.3: `{:color, name}` of the theme's color table, `{:series, i}`, `{:ramp, name, t}`, `{:contrast, :under \| c}`, a transform of colors; `:none`; a literal `%Macaw.Layers.Color{}` where the profile allows it (§1.6) |
| `:ramp` | `{:ramp, name}`, a whole ramp of the theme, its name a string: `"status"`, `"thermal"`, `"diverging"`, `"sequential"` (a color's names are strings, macaw_layers 04 §1.3) |
| `:color_map` | a map from a category to a `:color` |
| `:size` | a number, a theme slot, or a unit value `{n, unit}` (§3.9) |
| `:length` | a number or a unit value, never a slot |
| `:font` | a string or a theme slot |
| `:slot` | a theme slot: `:axis`, `:grid`, `:text`, `:background`, `:surface`, `:font_family`, `:font_size`, `:label_size`, `:title_size`, a role, `{:series, i}` |
| `:url` | a `%Macaw.Layers.Url{}` (macaw_layers 01 §8.2) |
| `:term` | any value with a document form: a number, string, boolean, `nil`, atom, `DateTime`, or a list or name map of those |

**A variable is accepted at any position** (§7.1), in place of a value of any type or of a whole node; its value is typed at application, at the path where it stood. **A fact is accepted wherever a value is** (§7.3).

```test:document-types-rule
each type of the table accepts its examples and refuses a value of another type with {:type, type} at its path; a variable and a fact are accepted at every position before application
```

### 1.5 Merge rules {#document-merge}

Every key declares how two fragments combine under it, as one of macaw_layers 02 §2's rules, answered by the type's `key/2` (visualize spec/14 §1.5, D-58, D-65, D-81).

| Rule | Keys | Effect |
|---|---|---|
| `:concat` | every list of elements: `layers`, `labels`, `axes`, a data node's `steps` | the later fragment's elements follow the earlier's; under `stack`, an element whose identity a lower one has replaces it in place (§8.3) |
| `:union` | every name-keyed declaration: `slots`, `vars`, `styles`, `defs`, a frame's `scales` | the union; a name both declare differently is `:conflict` under `compose`, the higher entry whole under `stack` |
| `:deep` | `frames`, the one name map whose entries are assembled from fragments | the union, and a frame both declare merges as a node, key by key, rather than conflicting |
| `:override` | every scalar and every other node | the later value; a node both give as a map merges key by key under its kind |
| `{:type, :style}` | a style's parts (`fill`, `stroke`, `font`, `text`, `effect`, `marker`, `curve`, the motion parts) | the merge rule of §3.5, through the type's `normalize/4` and `under/3` |

A frame is assembled from fragments — one gives its kind, another a scale, another an axis — so two fragments naming one frame are parts of it, not a disagreement.

```test:document-merge-rule
key/2 answers the rule of the table for every key; two fragments each giving part of frames.main compose into one frame, their scales united and their axes concatenated
```

### 1.6 The color profile {#document-profile}

**Literal colors are a profile's** (macaw_layers 04 §4). A design read for a Macaw page validates under `:roles`: a color position holding a literal `%Color{}` is `{:literal_color, value}` at its path, so every color a page draws is a theme role, a token or a value derived from one, and contrast is checked on the theme. A design read standalone (a test, an adopter's own host) validates under `:open`, which allows literals. The profile is the reader's option, `profile:`, never derived from the document; it defaults to `:roles`.

```test:document-profile-rule
a design holding a literal %Color{} in a fill validates under profile: :open and is {:literal_color, value} at that path under the default :roles
```

### 1.7 A struct is a leaf {#document-structs}

No walk over a design descends into a struct or merges one as a map (visualize D-92, macaw_layers 02 §1). The structs a design may hold are `%Macaw.Layers.Var{}`, `%Macaw.Frame.Fact{}`, `%Macaw.Layers.Use{}`, `%Macaw.Layers.Url{}`, `%Macaw.Layers.Color{}` and `DateTime`. The two id walks read a use site's parts by name (macaw_layers 02 §6.2).

```test:document-struct-leaf
a variable standing for a whole node is never merged, validated inside or encoded as a map by compose, stack, validate or the forms
```

## 2. The design node {#document-design}

### 2.1 Keys {#document-design-keys}

The `:design` node is the top level (visualize spec/14 §2.1). `frames` is the only required key.

| Key | Type | Facet | Default | Merge |
|---|---|---|---|---|
| `meta` | `{:node, :meta}` | `:content` | `%{}` | `:override` |
| `slots` | `{:map, {:node, :slot}}` | `:binding` | `%{}` | `:union` |
| `vars` | `{:map, {:node, :var}}` | `:binding` | `%{}` | `:union` |
| `theme` | `{:one_of, [:name, {:node, :theme}]}` | `:style` | `nil`, the context's theme (§2.5) | `:override` |
| `styles` | `{:map, style entry}`, an entry a style node, a reference, or a list of them (§2.6) | `:style` | `%{}` | `:union` |
| `defs` | `{:map, {:node, :paint}}` | `:style` | `%{}` | `:union` |
| `defaults` | `{:node, :defaults}` | `:style` | `nil` | `:override` |
| `interaction` | `{:node, :interaction}` | `:binding` | `%{}` | `:override` |
| `budget` | `:budget` | `:binding` | `nil` | `:override` |
| `layout` | `{:node, :grid}` | `:geometry` | `%{}` | `:override` |
| `frames` | `{:map, {:node, :frame}}` | `:geometry` | required | `:deep` |
| `layers` | `{:list, {:node, :layer}}` | `:channel` | `[]` | `:concat` |
| `labels` | `{:list, {:node, :label}}` | `:content` | `[]` | `:concat` |

What visualize's design held that this one does not, and what replaces it:

| visualize key | Here |
|---|---|
| `version` | the kernel's `"$version"` stamp (§1.1, §9) |
| `sources` | `slots`: the same declarations, named as the component contract names them (§2.3) |
| `marks` | `layers`, each naming a registered kind (§5) |
| `interaction.sync` | `:local` keys on the client bus (§2.8) |

**The `:grid` node** (`layout`) is the grid a design's frames are placed on, so "the cell to the right of that one" is a layout rather than arithmetic (visualize #384): `columns` and `rows` (`{:list, :number}`, `[1]`), each a list of **weights** normalized over their sum, and `gap` (`:number`, `0`), pixels between cells taken out of the cells and not the grid's edges. Every key is `:geometry` and `:override`. A weight that is not positive is `{:weight, :columns}` or `{:weight, :rows}` at `[:layout]`. A frame placed by `cell` and `span` takes the columns and rows they name ([03-coordinates](03-coordinates.md)).

```test:document-design-keys-rule
a design with only frames validates and reads every other key at its default; a key of the table given the wrong type is {:type, type} at [key]; marks and sources are :unknown_key; a layout weight of 0 is {:weight, :columns}
```

### 2.2 Meta {#document-meta}

`:meta` identifies the design. Nothing renders from it except the accessible name and description (11 §3) and a label that quotes it.

| Key | Type | Facet | Default | Merge |
|---|---|---|---|---|
| `name` | `:text` | `:content` | `nil` | `:override` |
| `description` | `:text` | `:content` | `""` | `:override` |

```test:document-meta-rule
meta's name and description accept a text with a variable hole, and a field hole there is {:invalid_for, :meta}
```

### 2.3 Slots {#document-slots}

A **slot** is a typed input the design reads, the design's side of a component slot ([macaw_component 01 §1.3](https://github.com/dcoai/macaw_component/blob/main/spec/01-contract.md)): the fields it reads, what each field is, and what it requires of the bound source's schema (visualize spec/14 §2.3, §7.2, D-136). The Frame's `declarations/1` turns each into a component slot ([01-components](01-components.md)), so a surface binds a source to it and checks the binding before data flows.

| Key | Type | Facet | Default | Merge |
|---|---|---|---|---|
| `fields` | `{:list, :name}` | `:binding` | required | `:override` |
| `types` | `{:map, {:enum, [:time, :number, :category, :text, :color, :point]}}` | `:binding` | `%{}` | `:override` |
| `requires` | `{:map, {:list, {:enum, fact keys}}}` | `:binding` | `%{}` | `:override` |
| `optional` | `{:list, :name}` | `:binding` | `[]` | `:override` |
| `many` | `{:list, :name}` | `:binding` | `[]` | `:override` |
| `rows` | `{:list, :term}` | `:content` | `nil` | `:override` |
| `doc` | `:string` | `:content` | `nil` | `:override` |

- **`fields` are the slot's roles.** On a surface each is bound to a field of the source by the placement (`fields: %{role => field}`), and the Frame reads rows by the bound field ([macaw_component 02 §2](https://github.com/dcoai/macaw_component/blob/main/spec/02-rendering.md)). Standalone, a role is the field of the same name.
- **`types` is what a field is,** one of the six data-model types. A name under `types` that `fields` does not list is `{:undeclared, :field, field}` at `[:slots, slot, :types, field]`. A field with no type is any type. Rendering reads no type: a scale says how a column maps to the plot; the type says what the column is, which is what lets a tool derive the scale a person did not write.
- **`requires` states a contract:** each listed field maps to the fact keys (§7.3) the bound schema must give it. `:identity` among them makes the role an identity role and `:window` a window role of the component slot. A name `fields` does not list is `{:undeclared, :field, field}` at `[:slots, slot, :requires, field]`.
- **`optional` and `many`** list roles the placement may leave unbound, and roles that take a list of fields (a chart's series columns). A name `fields` does not list is the same fault at the key.
- **`rows` are static rows**, each a map of the slot's fields: what a text form fills a diagram's slots with ([13-catalogs](13-catalogs.md#catalogs-second-diagrams)). A name `fields` does not list is the same fault at `[:slots, slot, :rows, i, name]`, and a row that is no map `{:type, :row}` at `[:slots, slot, :rows, i]`. The Frame reads them as the delivery a source of the slot's own schema would make (each field at its declared type, `:text` where none is declared, its identity from `requires`), packed column by column with no row built, when the cell binds no source to the slot; a source bound to it replaces them.
- visualize's `default` (a pool entry a slot falls back to) is not carried over: a surface's placement binds every slot explicitly, and a standalone host binds by name.

```test:document-slots-rule
a slot's types, requires, optional and many may name only its fields, each other name {:undeclared, :field, f} at its path; a slot's component requirement carries each field's type, identity and window from types and requires
```

### 2.4 Vars {#document-vars}

A **variable declaration is a parameter declaration** ([macaw_data 01 §2.2](https://github.com/dcoai/macaw_data/blob/main/spec/01-sources.md)): `Macaw.Data.Parameter`'s shape, under the variable's name. The `%Macaw.Layers.Var{}` term that uses it carries the name alone, so two fragments cannot disagree about a default (visualize D-59). §7 says how a variable is bound at the use site.

| Key | Type | Facet | Default | Merge |
|---|---|---|---|---|
| `type` | a parameter type: a data-model type, `{:document, type}`, or `:term` | `:binding` | `:term` | `:override` |
| `default` | a value of `type` | `:binding` | absent: the variable must be supplied | `:override` |
| `values` | `{:list, :term}` | `:binding` | `nil` | `:override` |
| `legal_for` | `{slot, field, fact}` | `:binding` | `nil` | `:override` |
| `doc` | `:string` | `:content` | `nil` | `:override` |

- A declaration is checked by `Macaw.Data.Parameter.check/1`, its faults under `[:vars, name]`. **`:color` is the Frame's own type** (#123, #127): macaw_data holds no color, so a `:color` variable is a `:term` one to it, and its default, its `values` and a given value are judged here as color values (a literal, or a theme's color or a transform of one, never a string), `{:type, :color}` at their path; unlike a `:term` variable it binds to state, so a style's color follows a page's state. It has no `bindable` key: **every variable is bindable at its use site** ([01-components](01-components.md) §5.4), the Frame offering it as the parameter `"vars.<name>"`, bindable.
- **A variable bound to a state source needs a default**, its value until the state has one: binding one without is `:bindable_without_default` at the binding's path.
- `:term` is the type a variable without one declares, for designs that say nothing more (visualize's untyped variables); a new design types its variables. A `:term` variable is given literals only: a state source's type cannot be checked against it, so binding one to state is `{:not_bindable, "vars.<name>"}` at the binding's path.

```test:document-vars-rule
a var declaration is checked by Parameter.check/1 under [:vars, name]; binding a var without a default to state is :bindable_without_default, and a :term var {:not_bindable, "vars.<name>"}
```

```test:document-vars-color
a :color var takes a literal and a theme color and refuses a string at its default, its values and a given value, {:type, :color}; it binds to state; an unknown type lists :color among the types; no module of macaw_frame calls Schema.value_colors/2 or color?/1, and a :color column type is refused by the schema
```

### 2.5 Theme {#document-theme}

`theme` names a theme, or gives one inline as a theme node of macaw_layers 04 §2 (its fields, `ramps`, `colors`, `styles` and `defaults`, names as strings). **One theme per page** (macaw_layers 04 §3.3): a Frame on a page draws in the context's theme ([macaw_component 02 §2](https://github.com/dcoai/macaw_component/blob/main/spec/02-rendering.md)), and the design's `theme` is an override the page masks. Standalone, the design's theme applies over the context's; with neither, the default theme.

- A name is a built-in theme's (`"default"`, `"dark"`, `"color_safe"`, `"print"`) or one the host resolves; the validator accepts any name, and an unknown one is `{:unknown_theme, name}` at `[:theme]` from compilation (§12) when it applies.
- An inline theme is checked by `Macaw.Layers.Theme.Document`'s rules: its contracts are `{:contract, message}` at `[:theme, :ramps, name]`, `[:theme, :colors, name]` or `[:theme, :styles, name]`, its untrusted strings `{:unsafe, kind}` at their paths.
- Slots and palette names a design names (§3.2, §3.3) are checked against the theme when it is built-in or inline, else against the default theme's.

```test:document-theme-rule
on a page the context's theme draws and the design's theme is masked; standalone the design's inline theme draws; an inline theme breaking a ramp's contract is {:contract, message} at [:theme, :ramps, name]
```

### 2.6 Styles {#document-styles}

`styles` declares named styles (§3). A layer, an axis, a legend or a label references one through its `style` key; no other node carries a color, a font or a curve. An entry is a style node, a reference to another style, or a list of references and nodes stacked left to right by the merge rule (§3.5): `styles: %{"bad_bold" => ["bad", "bold"], "alert" => "bad"}` (visualize #658, D-172).

```test:document-styles-rule
a styles entry may be a node, a reference or a list; a list entry stacks left to right; an entry that reaches itself through references, lists or extends is :cycle at [:styles, name]
```

### 2.7 Defs {#document-defs}

`defs` declares the design's **paints**: named gradients and hatches a `fill` or a `stroke` draws as `{:paint, name}` (visualize spec/14 §2.7, #133, D-172).

| Key | Type | Facet | Default | Notes |
|---|---|---|---|---|
| `type` | `{:enum, [:linear, :radial, :hatch]}` | `:style` | required | a declared paint is a gradient or a hatch |
| `stops` | `{:list, {:node, :stop}}` | `:style` | required for a gradient | at least two, in `at` order; `color: [a, b, …]` is evenly spaced stops |
| `angle` | `:number` | `:geometry` | `180` | a linear gradient's direction, degrees clockwise from up as CSS has it; a hatch's line direction, degrees clockwise from horizontal, `45` |
| `center` | `{:list, :number}` | `:geometry` | `[0.5, 0.5]` | a radial gradient's center, fractions of the shape's box |
| `radius` | `:number` | `:geometry` | `0.5` | a radial gradient's radius, a fraction of the box |
| `pattern` | `{:enum, [:lines, :crosshatch, :dots]}` | `:style` | `:lines` | a hatch's marks |
| `spacing` | `:size` | `:style` | `6` | a hatch's period |
| `width` | `:size` | `:style` | `1` | a hatch's line width, a dot's radius |
| `color` | `:color` | `:style` | — | a hatch's color |
| `background` | `:color` | `:style` | `nil` | a hatch's ground; absent, the shape shows through |

A `:stop` is `at` (`:number`, required, `0` to `1`), `color` (`:color`, required) and `opacity` (`:size`, `1`). A gradient's units are the shape's bounding box, so one gradient fits any layer; from the angle θ a linear gradient runs from `(½ − ½ sin θ, ½ + ½ cos θ)` to `(½ + ½ sin θ, ½ − ½ cos θ)`. A hatch is laid in the user space of the element it fills, from its origin, so neighboring bars hatched alike line up. A declared paint with no `type` is `:required` at its `type`, and a gradient with no `stops` is `:required` at `stops`. How a paint is emitted (ids hashed from what it draws, so two Frames on a page collide only when their paints are equal) is [10-rendering](10-rendering.md)'s.

```test:document-defs-rule
a declared gradient needs a type and two stops, a hatch needs neither stops nor center, and a {:paint, name} naming no defs entry is {:undeclared, :paint, name} at its name
```

### 2.8 Interaction {#document-interaction}

`interaction` says what a Frame's pointer gestures write. The Frame writes state only by emitting events, and the host applies them ([macaw_component 01 §1.5](https://github.com/dcoai/macaw_component/blob/main/spec/01-contract.md)); this node says which gestures the Frame offers, and so what its `writes`, `local` and `events` declarations hold ([01-components](01-components.md)). Every key is `:binding` and `:override`.

| Key | Type | Default | Meaning |
|---|---|---|---|
| `frame` | `:name` | `nil`: the first frame by name | the frame the brush, the zoom, the reset and the pan act on |
| `brush` | `{:enum, [:x]}` | `nil` | `:x` brushes a window of that frame's `x` scale: a finished brush emits `"brush"`, which writes the standard `window` state source; an in-progress one is the `:local` key `"<group>.brush"`; a double-click on the plot emits `"reset"`, which clears `window` |
| `zoom` | `{:enum, [:x]}` | `nil` | a zoom along `x` that asks for data the delivery does not hold emits `"zoom"`, which writes `window`; a double-click emits `"reset"` |
| `pan` | `:boolean` | `false` | a finished pan or zoom of a geographic frame emits `"view"`, which writes `window` as a box once `window` takes one ([01-components](01-components.md) §9); while it moves the view is the `:local` key `"<group>.view"` |
| `pick` | `:boolean` | `false` | a click on an item, or Enter on the keyboard's point, emits `"pick"`, which writes the standard `selection` state source with the row's declared identity; Escape, or a click on no item, emits `"pick"` with no identity, which a placement may map to clearing the selection |
| `locate` | `:boolean` | `false` | on a geographic frame, a click or tap on the plot also emits `"locate"` with the clicked position, `[["lon", lon], ["lat", lat]]` in degrees, and the hit item's declared identity or `nil` ([01-components](01-components.md) §5.3); any other frame is `{:locate, :model, kind}` |
| `hover` | `:boolean` | `true` | the pointer's position is shared as the `:local` keys `"<group>"` (its `x`) and `"<group>.item"` (the item's declared identity), domain values, never pixels |

- **visualize's sync group is these `:local` keys** (macaw_compose#22, decision 6): Frames on one page share hover, an in-progress brush and a moving map view through the client bus by key, so a map and a chart share a hover. The keys are `"<group>"`, `"<group>.brush"`, `"<group>.item"` and `"<group>.view"`, `<group>` the cell's `sync` setting; there is no group name in a design: which Frames share a key is the page's. The events and writes are [01-components](01-components.md)'s (§5) and the model's ([03-coordinates](03-coordinates.md) §5).
- **A brush and a zoom need a scale they can invert linearly**: the acting frame must be `"cartesian"`, else `{:brush, :model, kind}` or `{:zoom, :model, kind}` at the key, and its `x` `:linear` or `:time` through any adoption, else `{:brush, :x_scale, kind}` (`nil` when it declares no `x`). A pan needs a `"geographic"` frame, else `{:pan, :model, kind}`. A `frame` naming no frame is `{:undeclared, :frame, name}`.

```test:document-interaction-rule
brush: :x over a cartesian frame with a time x validates, and over a polar frame or a band x is a fault at [:interaction, :brush]; pan over a cartesian frame is {:pan, :model, "cartesian"}; a design with no interaction node declares hover only
```

### 2.9 Budget {#document-budget}

`budget` is the design's own say in how many rows each slot is asked for (visualize spec/14 §2.10, #760, #864, D-226). The Frame's `budget/3` derives every slot's budget from what it draws at its size (the plot width of each layer reading the slot, and the layer kind's budget hint, [05-data-and-state](05-data-and-state.md)); a design gives `budget` only to say otherwise.

| Value | The slot's budget |
|---|---|
| `nil` | derived |
| `n`, a positive integer | `n` rows for every slot |
| `{:per_px, k}`, `k` a positive number | `ceil(k × w)` rows, at least `1`, `w` the plot width the derivation reads |

**The host's ceiling still clamps it** ([macaw_component 01 §1.4](https://github.com/dcoai/macaw_component/blob/main/spec/01-contract.md)). Any other value is `{:type, :budget}` at `[:budget]`.

```test:document-budget-rule
budget 500 asks every slot for 500 rows, {:per_px, 0.5} asks ceil(0.5 × plot width), nil derives, and a negative or zero budget is {:type, :budget}
```

## 3. The style grammar {#document-style}

A style is the look of an element: what it is filled and stroked with, its font, where its text sits, its effect, its marker, its curve, its motion. It is declared once under `styles`, derived with `extends`, stacked at the site that uses it, defaulted by its containers and resolved through the theme. This section is visualize spec/14 §3 (#649, #651–#654, #658, #670, D-171–D-177, D-186) with the theme's names Macaw's (macaw_layers 04).

### 3.1 Keys: a style in compound parts {#style-parts}

A `:style` node holds its look in **parts**, each a node of its own, beside the keys that are the whole element's. Every key is `:style` and merges by §3.5's rule; every one is optional with no default: an absent key is decided by the defaults the element inherits (§3.8), never by the schema.

```elixir
%{
  extends: "warning",
  fill:   %{type: :solid, color: {:color, "bad"}, opacity: 0.8},
  stroke: %{type: :solid, color: {:color, "bad"}, width: 2, dash: [4, 2],
            join: :round, cap: :butt, placement: :center},
  font:   %{family: "Inter", size: 12, weight: :bold, style: :italic, line_height: 1.2},
  text:   %{anchor: :middle, baseline: :middle, offset: [4, 0], angle: 0},
  effect: %{type: :shadow, radius: 3},
  opacity: 1, blend: :normal,
  marker: %{shape: :circle, size: 64},
  curve:  %{type: :monotone_x, tension: 0.5, alpha: 0.5},
  class:  "critical"
}
```

| Key | Type | Notes |
|---|---|---|
| `extends` | `{:one_of, [{:ref, :style}, {:list, {:ref, :style}}]}` | the style this one derives from, or a list stacked left to right (§3.5) |
| `fill` | `{:node, :paint}` | what an area is filled with |
| `stroke` | `{:node, :stroke}` | what a line or an outline is drawn with, and the line itself |
| `font` | `{:node, :font}` | a text's face |
| `text` | `{:node, :text_layout}` | where a text sits on its point (§5.5, §6.3) |
| `effect` | `{:node, :effect}` | a shadow or a blur |
| `opacity` | `:size` | the whole element's, `0` to `1`, after fill and stroke |
| `blend` | `{:enum, [:normal, :multiply, :screen, :overlay, :darken, :lighten]}` | how the element composites with what is under it |
| `marker` | `{:node, :marker}` | the symbol a layer draws at a point |
| `curve` | `{:node, :curve}` | the interpolation a layer draws a path in |
| `transition` | `{:node, :style_transition}` | how a change of fill, stroke or opacity is reached (§3.10) |
| `animation` | `{:node, :style_animation}` | a motion the element runs while the style holds (§3.11) |
| `enter`, `exit` | `{:node, :style_enter}`, `{:node, :style_exit}` | how an element arrives and leaves (§3.12) |
| `class` | `:string` | a CSS class added to the element |

**A paint** (`:paint`) is what an area is filled with or a line drawn with:

| Key | Type | Default | Notes |
|---|---|---|---|
| `type` | `{:enum, [:none, :solid, :linear, :radial, :hatch, :paint]}` | — | which keys the paint reads: `color` for `:solid`; `stops` and the geometry for `:linear` and `:radial`; the hatch keys for `:hatch`; `name` for `:paint`; nothing for `:none`. A stroke's `type` is every one but `:hatch` |
| `color` | `{:one_of, [:color, :generator]}` | — | a solid paint's color (§3.2) |
| `stops` | `{:list, {:node, :stop}}` | — | a gradient's stops |
| `angle`, `center`, `radius` | as §2.7 | as §2.7 | a gradient's geometry |
| `name` | `{:ref, :paint}` | — | the declared paint a `:paint` paint draws |
| `pattern`, `spacing`, `width`, `background` | as §2.7 | as §2.7 | a hatch's keys |
| `opacity` | `:size` | — | the paint's opacity, `0` to `1` |

**A stroke** (`:stroke`) is a paint's keys (but the hatch's) and the line it draws:

| Key | Type | Notes |
|---|---|---|
| `width` | `:size` | user units or a unit value (§3.9) |
| `dash` | `{:one_of, [:string, {:list, :length}, :field_ref]}` | the dash pattern; a field binding reads a role's cue (§3.2, 11 §7) |
| `join` | `{:enum, [:miter, :round, :bevel]}` | |
| `cap` | `{:enum, [:butt, :round, :square]}` | |
| `placement` | `{:enum, [:center, :inside, :outside, :double]}` | how the stroke sits on the edge, drawn by the layer kit ([04-layer-kinds](04-layer-kinds.md)) |
| `non_scaling` | `:boolean` | the width stays its size on screen under a scale or zoom (§3.9) |

**The other parts:**

| Part | Kind | Keys |
|---|---|---|
| `font` | `:font` | `family` (`:font`), `size` (`:size`), `weight` (an integer, or `:light`, `:normal`, `:medium`, `:bold`: 300, 400, 500, 700), `style` (`:normal`, `:italic`), `line_height` (`:number`, a factor of the size, `1.2` when absent) |
| `text` | `:text_layout` | `anchor` (`:start`, `:middle`, `:end`), `baseline` (`:top`, `:middle`, `:baseline`, `:bottom`), `offset` (`{:list, :length}`, `[x, y]` along the anchor's outward direction), `angle` (`:number`, degrees clockwise about the anchor point) |
| `effect` | `:effect` | `type` (`:none`, `:shadow`, `:blur`), `radius` (`:size`, `3`), and for a shadow `offset` (`{:list, :length}`, half the radius each way when absent) and `color` (`:color`, black at 0.35 when absent) |
| `marker` | `:marker` | `shape` (a symbol type of [07-draw-shapes](https://github.com/dcoai/macaw_draw/blob/main/spec/07-draw-shapes.md), or a `:field_ref` read through a role's cue), `size` (`:size`, an area in square user units; a unit value is the side of the square) |
| `curve` | `:curve` | `type` (a curve type of [07-draw-shapes](https://github.com/dcoai/macaw_draw/blob/main/spec/07-draw-shapes.md)), `tension`, `alpha` (`:number`) |

**Shorthands, normalized on read.** A part may be written short; the value is held in the full shape (`Macaw.Frame.Style.Parts.normalize/1`), so a tool reads one shape:
- `fill: <color>` is `%{type: :solid, color: <color>}`, and `stroke` likewise; `:none` is `%{type: :none}`; `{:paint, name}` is `%{type: :paint, name: name}`.
- A part written as a map with a single `color` and no `type` is `:solid`.
- A gradient's `color: [a, b, …]` is its stops, evenly spaced; `stops` wins where both are given. A `color` list in a paint with no `type` is stops whose type comes from the part it is laid over (D-186).
- `curve: :step` is `%{type: :step}`; `effect: :shadow` is `%{type: :shadow}`.
- A value in a part's place that is neither a part nor a shorthand is left where it stands, for the validator to name there.

visualize's flat keys of its version 2 (`fill_opacity`, `stroke_width`, `font_size`, …) are not read: a design of this type is never in them (§9).

```test:document-style-parts
every key and part of the tables validates its examples; fill: {:color, "bad"} reads as a solid paint, a single-color map as solid, a color list as stops, curve: :step and effect: :shadow as their parts; a stroke with type :hatch is {:enum, _}
```

### 3.2 Values {#style-values}

A value inside a part is one of these, and which a key accepts follows from its type:
- **a literal** of the key's type: `2`, `:step_after`, `"Inter"`; a literal color only under the `:open` profile (§1.6);
- **a typed color** for a `:color` key: `{:color, name}` of the theme's table, the furniture names and the roles `"good"`, `"warning"`, `"bad"`, `"info"`, `"neutral"` among them; `{:series, i}`; a ramp position `{:ramp, name, t}`; a transform (`{:lighten, c, t}`, `{:intensity, c, t}`, `{:blend, [c, …]}`, `{:shade, c, step}`, …) of macaw_layers 04 §1.3. A role promises a meaning, a series slot only a distinct color: a design that colors by meaning writes roles;
- **a theme slot** for a `:size` or `:font` key: `:font_size`, `:font_family`;
- **a variable** for any key (§7);
- **a unit value** for a `:size` or `:length` key (§3.9);
- **a paint** in a `fill`'s or `stroke`'s place: a declared one, `{:paint, name}`, or a gradient or hatch written in place. The frame holds a gradient written in place under a hash of the node as the element's style resolved it (D-186), so one gradient reached twice is one definition;
- **the contrast ink** `{:contrast, :under}`: the theme's `text` or `background`, whichever reads better on the color the text is drawn on (macaw_layers 04 §3.2), chosen per element for a layer's inline label (§5.5) and against the background elsewhere, always a literal; or `{:contrast, c}` over a color of the design's choosing (D-123);
- **a field binding** `{:field, f}` for any key of a part: the value is read from the datum at render, per element for a kind that draws one element per datum and from the series' first datum for one that draws one path per series, a `:color` key's reading passed through the layer's color scale when the frame declares one. A reading the scale's domain lacks is the scale's `unknown` color, never a dropped key; a missing reading is `:none` (D-122). On `marker.shape` and `stroke.dash` a reading the color scale maps to a role is drawn with the role's cue (11 §7);
- **a generator** `{:generate, name, args}` for a `:color` key (§3.13).

**A binding is read where a datum is** (visualize #766, D-196). Of the style sites (§3.6), a layer's `style`, a choice's `style` (a kind's own site, [04-layer-kinds](04-layer-kinds.md)) and a layer label's `style` read a binding per row; a frame label's, an axis's and a legend's have no datum, and a bound value there is `{:invalid_for, kind}` at the path that holds it.

**A `:color` key never holds a bare atom in a value.** `:none` is the one bare word it keeps; the forms' readers turn a string at a color position into the color it names (§9.2), and a value built in Elixir with a bare atom `a` is canonicalized to `{:color, Atom.to_string(a)}`. Every name of a typed color is checked against the color table (`Macaw.Layers.Theme.color_names/1`) of **the theme the design draws in**, and a name it lacks is `{:undeclared, :color, name}`. Compilation knows that theme (on a page the context's, standalone the design's over it, §2.5), so a Frame whose theme lacks a name it reads draws `invalid` with that fault, and never substitutes a series color for it: a host's theme carries its own names (`chart_rain` in a weather app's theme) and its designs read them. Read with no theme given (`Document.check/2` without `theme:`, the declarations of `Macaw.Frame.declarations/1`), a design that carries its own theme, built-in or inline, is checked against it, and one that carries none draws in a host's theme no reader knows yet, so a well-formed name passes and a name that is no word is `{:type, :color}`; a transform of a shape macaw_layers 04 §1.3 refuses is `{:type, :color}`. A slot of a `:size` or `:font` key is checked against the theme's slots and reported `{:undeclared, :slot, name}`.

```test:document-style-values
each value kind resolves as listed; a field binding at a frame label's style is {:invalid_for, :label}; {:color, "nope"} is {:undeclared, :color, "nope"} against the theme the design draws in or carries, passes in a design read with no theme, and draws the Frame invalid in a context theme lacking it while a theme defining it draws its custom property; a bound color reading outside the scale's domain draws the scale's unknown and a nil reading draws :none
```

### 3.3 The furniture styles and the palette {#style-palette}

**Every palette name of the theme is a style reference** (visualize #637, D-171; macaw_layers 04 §2.4): the style series `"style_1"` …, the roles, the states (`"hover"`, `"focused"`, `"selected"`, `"active"`, `"disabled"`, `"muted"`, `"emphasis"`, `"breakpoint"`), the furniture (`"axis"`, `"grid"`, `"label"`, `"title"`, …) and the modifiers (`"bold"` … `"outline"`), and the names a registered extension adds. A name resolves against the design's `styles` first and then the palette of the theme the Frame draws in, so a design's entry of a palette name wins for that design and a palette name it does not declare draws as the theme says: a theme swap restyles every element that names one. A role's entry arrives with its cue in it.

- **The furniture names are always declared:** `"axis"`, `"grid"`, `"label"` and `"title"`, the theme's entries (D-171). A `styles` entry of the same name replaces one whole for the design.
- **macaw_frame registers its own palette names** through a `Macaw.Layers.Theme.Extension` (macaw_layers 04 §3.4), `Macaw.Frame.Theme`, with its default entries and its words (the parts' keys and enumerations), so a theme document holding a frame style reads back with the extension given. Its style type is `Macaw.Frame.Style.Parts`, a fragment type with this file's `normalize/4` and `under/3`, so a theme's palette entries stack by §3.5's rule (macaw_layers 04 §3.4).
- A name neither declared nor in the palette is `{:undeclared, :style, name}` at its path.
- **A layer's own paint** — the theme's `{:series, i}` for its one-based position among the design's layers — is what the theme's root gives a layer when no style sets its paint key ([04-layer-kinds](04-layer-kinds.md)).

```test:document-style-palette
style: "warning" draws the theme's warning entry, a design entry "warning" wins over it, a theme swap restyles an element naming a palette name, and an undeclared name is {:undeclared, :style, name}
```

### 3.4 Resolution: one node, two outputs {#style-resolution}

A style node resolves to an element's style through `Macaw.Frame.Style.resolve/3` in the **mode** of the render target (visualize D-55, D-63; macaw_layers 04 §3.1): `:css` for SVG and HTML, where a theme name is `var(--mw-<name>, <literal>)` that a stylesheet class (`.mw-theme-<name>`) overrides; `:literal` for a canvas and a raster, where it is the literal. Its parts are first **projected** onto the flat element keys the drawing layer reads (`fill`, `fill_opacity`, `stroke`, `stroke_width`, `stroke_dasharray`, `stroke_linejoin`, `stroke_linecap`, `stroke_opacity`, `font_family`, `font_size`, `font_weight`, `font_style`, `line_height`, `text_anchor`, `opacity`, `blend`, `effect` with its radius, offset and color, `vector_effect`, `class`), and `curve`, `marker`, `placement` and the text layout reach the generator and the placement, never an element (D-172). A `{:field, f}` survives resolution and is bound per datum by `Macaw.Frame.Style.bind/4`; a variable reached at resolution is a fault of compilation, never a raise, since variables resolve before it (§7).

**A color is never dropped** (visualize #487, D-122): a color key's reading the color scale's domain lacks is the scale's `unknown`, and a missing reading is `:none`, because the backends disagree about an absent color and agree about `:none`.

```test:document-style-resolution
one style resolves to var(--mw-…, literal) under :css and to the literal under :literal, its parts projected to the element keys; bind/4 reads a field binding from a datum, an unknown category to the scale's unknown and nil to :none
```

### 3.5 Derivation: `extends`, and the merge rule {#style-extends}

A style may name a parent under `extends`: the lookup flattens the parent first and lays the child over it by **the merge rule** (visualize D-80, D-172), so `%{extends: "axis", stroke: %{width: 2}}` is the axis heavier, its color kept.

**The merge rule** (`Macaw.Frame.Style.merge/2`), the one way a style is laid over another — by `extends`, in a stack, in a default and in the fragment cascade (the type's `{:type, :style}` rule, with `normalize/4` and `under/3`, macaw_layers 02 §3.3): every top-level key of the later wins, except a **part**, which merges key by key. When the two name **different `type`s** of one part, the later part replaces the earlier and keeps of it only what no type decides: a paint's `opacity`, and a stroke's `width`, `dash`, `join`, `cap` and `placement`. A partial part with no `type` keeps the type under it.

- A chain of any length resolves, each link flattened over the one above; the palette ends every chain, since a palette entry is flat.
- `extends` may name a list, stacked first.
- **A cycle** — a style that reaches itself through `extends`, a reference or a list — is `:cycle` at its path in `styles`; a design entry of a palette name that extends the same name names itself.
- Derivation is within a style; composition (§8) is between fragments, and the two never meet: `compose` unites two `styles` maps and reports `:conflict` where they declare one name differently.

```test:document-style-extends
extends keeps the parent's stroke color under a child's width; a solid fill over a linear one replaces the type and keeps the opacity; a partial part keeps the type under it; a two-style cycle is :cycle at both paths
```

### 3.6 The style stack at a site {#style-stack}

A **site** is a key that takes a style: a layer's `style`, a layer label's `style`, a label's `style`, an axis's `style`, a legend's `style`, and a site a layer kind declares (a choice's `style`, [04-layer-kinds](04-layer-kinds.md)). `Schema.style_sites/0` lists them, derived from the tables. Each takes a reference, an inline node, or a **list** of them, which cascades left to right, the later winning, each entry resolved through its own `extends` chain first (visualize #98, D-98). A bare reference is a stack of one.

- **The local style.** The last entry may be an inline node: where an edit made at the site lands, so editing one site never restyles another that names the same style. It is anonymous: nothing can refer to it, and `explain/2` names it from its place (`layers[0].style.local`), a display name and never a reference.
- **A field entry** `{:field, f}` lays the style **named by the datum's value** of `f`, where it stands (visualize #637, #644, D-171). The value is matched by spelling against the design's `styles` and the palette, never made an atom. A `nil` value, one naming no style, or a value of another type lays nothing: never a crash, never a fault at render. It is read per datum by §3.2's rule; a kind drawing one path per series takes its series' first datum, and the keys read once per series (the curve, the stroke's placement, the text part) always do. Where there is no datum (a frame label, an axis, a legend) it lays nothing. A field `f` the layer's slot does not declare is `{:undeclared, :field, f}` at the entry.
- **A generator entry** `{:generate, name, args}` lays the style a host's generator returns (§3.13), where it stands.
- A stack at a site cannot introduce a cycle, since a site is not a name.

A design whose stacks hold no field or generator entry draws byte for byte as one whose sites name single styles: the per-datum path is taken only by a layer whose stack holds one.

```test:document-style-stack
[:series, :emphasis] lays emphasis over series; a trailing inline node edits only its site; {:field, "health"} lays the style its value names per datum, nothing for nil or an unknown name; an undeclared field in an entry is a fault at the entry
```

### 3.7 Precedence {#style-precedence}

The look of an element is laid from these layers, each over the ones before by the merge rule, lowest first (visualize #658, #670, D-172, D-174, D-177):

| | Layer | Where it comes from |
|---|---|---|
| 1 | theme root defaults | the theme's `defaults` over the base of §3.8 |
| 2 | container defaults | the part defaults of the design's, the frame's and the element's own `defaults` (§3.8) |
| 3 | kind defaults | a container's entry for the element's layer kind (§3.8) |
| 4 | named and stacked styles, with `extends` | the site's stack (§3.6); the palette under a name the design does not declare |
| 5 | the field-chosen style | a `{:field, f}` entry |
| 6 | generator results | a `{:generate, name, args}` entry |
| 7 | view states | `"hover"`, `"focused"`, `"selected"`, `"muted"`: laid by the Frame from its state ([01-components](01-components.md)) and by the client hooks |
| 8 | the site's local edit | the inline node a stack ends with |

View states sit above data styles, so feedback stays visible over whatever the data chose, and the local edit above everything. A stack an author writes is laid in the order written; the order above is the one the library keeps where it adds a layer itself (`Macaw.Frame.Style.with_state/2` puts a state entry after the stack's names, field and generator entries and before a trailing inline node). Layers 2 and 3 are laid container by container, nearest last.

```test:document-style-precedence
a selected state lays over a field-chosen style and under a trailing local edit; a nearer container's part default is over a farther one's kind entry
```

### 3.8 Defaults, inherited by container and layer kind {#style-defaults}

A style says what it changes. What it does not say comes from **defaults** inherited from the containers the element sits in (visualize #651, #670, D-174).

**A `:defaults` node** holds a style's parts — `fill`, `stroke`, `font`, `text`, `effect`, `marker`, `curve`, `opacity`, `blend` and the motion parts — each typed as the style's key of that name, and **one key per registered layer kind** (the kind's name, a string) whose value is a `:kind_defaults` node of the same parts, applied to that kind's elements alone. It has no `extends` and no `class`. A key that is neither a part nor a registered kind is `:unknown_key` at its path.

| Container | Where its defaults are written |
|---|---|
| the theme | its root `defaults` (layer 1) |
| the design | `defaults` (§2.1) |
| a frame | `frames.<f>.defaults` (§4.1) |
| a layer, a label, an axis | its own `defaults`, which a composite writes onto what it places (§8.4) |

**Resolution.** An element's defaults are its containers' in order, farthest first; for each, its part defaults, then its entry for the element's kind; the site's stack is laid over the result. A layer of kind `k` takes the `k` entry; a label, an axis and a legend take the part defaults alone. A part a kind does not draw is ignored, whether a default or a style gave it ([04-layer-kinds](04-layer-kinds.md)). A furniture style is layer 4 and wins over a default.

**The theme's root defaults are every part, defined** (`Macaw.Frame.Style.Defaults.base/0` under the theme's own `defaults`):

| Part | Base |
|---|---|
| `fill` | `%{opacity: 1}` |
| `stroke` | `%{opacity: 1, width: 1, join: :miter, cap: :butt, placement: :center}` |
| `font` | `%{family: :font_family, size: :font_size, weight: :normal, style: :normal, line_height: 1.2}` |
| `text` | `%{offset: [0, 0], angle: 0}` |
| `effect` | `%{type: :none, radius: 3}` |
| `marker` | `%{shape: :circle, size: 64}` |
| `curve` | `%{type: :linear}` |
| `opacity`, `blend` | `1`, `:normal` |

**The base is never written onto an element**: it is what the backends and generators already draw when a key is absent, so writing it would change bytes and no drawing. A paint's color and a text's anchor and baseline have no base: the layer's series paint and each placement's own decide them.

```test:document-style-defaults
a design default stroke width reaches every stroked layer, a "line" kind entry reaches line layers only, a frame default is nearer than the design's, a style beats every default, and a design with no defaults draws byte for byte as one without the key
```

### 3.9 Sizes in units, and strokes that do not scale {#style-units}

A size is written in any common unit (`{1.5, :pt}`, `{1.2, :em}`, `{2, :mm}`) and a bare number keeps its meaning, user units (visualize #651, #671, D-174). The units are `macaw_data`'s length units ([07-draw-shapes](https://github.com/dcoai/macaw_draw/blob/main/spec/07-draw-shapes.md) lengths). Every backend gets a number: the conversion happens when the style resolves.

| Where | Accepts | Absolute | `em` | `pct` |
|---|---|---|---|---|
| `stroke.width`, `effect.radius` | `:size` | converted | × the element's font size | `{:no_box, key}` |
| an `effect.offset` member, a `stroke.dash` member | `:length` | converted | × the element's font size | `{:no_box, key}` |
| a hatch's `spacing`, `width` | `:size` | converted | × the theme's `font_size` | `{:no_box, key}` |
| `font.size` | `:size` | converted | × the inherited font size | % of the inherited font size |
| a `text.offset` member | `:length` | converted | × the element's font size | % of the labeled box: its width for `x`, height for `y` |
| `marker.size` | `:size` | the side of the square of the area | the side, × the element's font size | the side, % of the layer's band |
| any opacity | `:size` | `{:no_unit, key}` | `{:no_unit, key}` | `{:no_unit, key}` |

- **`em` resolves at compile time**, never written as a CSS `em`, so a canvas and SVG agree: the inherited font size is the defaults' (each container's relative size against the one before), else the theme's `font_size`.
- **`pct` only where a size has a box.** A marker's `pct` is of the band of the layer's `x` scale, else its `y` scale; with neither a band, it is `{:no_box, :size}` at compilation.
- **A stroke that does not scale,** `non_scaling: true`, keeps its width on screen under a zoom: SVG's `vector-effect="non-scaling-stroke"` on each shape, a canvas dividing the width by `√|det|` of its transform ([10-rendering](10-rendering.md)).
- A unit outside the length units is `{:type, :size}` or `{:type, :length}`.

```test:document-style-units
pt, mm and em convert to the same user units on SVG and canvas, em against the inherited font size; pct at a stroke width is {:no_box, :width}, a unit at an opacity {:no_unit, :opacity}, and a pct marker size reads the layer's band
```

### 3.10 Motion: transitions {#style-transitions}

When a datum's style changes, its new look may be reached over time (visualize #653, #676, D-176). The part (`:style_transition`):

| Key | Type | Notes |
|---|---|---|
| `duration` | `:number` | milliseconds, `300` when absent; range `0`–`5000` |
| `easing` | `{:enum, Ease.names()}` | a curve of [07-draw-shapes](https://github.com/dcoai/macaw_draw/blob/main/spec/07-draw-shapes.md)'s ease, `:cubic_in_out` when absent |
| `fill`, `stroke`, `opacity` | `{:node, :part_transition}` | one property's own `duration` and `easing` |

The part's own `duration` or `easing` moves all three properties; a part entry moves that property alone. A `duration` of `0` moves nothing. The fill moves its color and opacity, the stroke its color, width and opacity; a gradient or a hatch is not interpolated. **Geometry is not a style's to move**: a layer's own `transition` eases its readings (§5.1). Colors move in OKLab.

**Identity keys motion.** An element of a **moving** layer — one whose stack carries a motion part, or names a style by data where any style the frame knows carries one — carries its row's identity, so a canvas and a patched SVG know what they showed. The identity is the slot's declared identity, else the row's ordinal (visualize D-167). A layer with no motion carries none, and draws byte for byte as before.

**Motion is a generated stylesheet, never an inline `<style>`.** Each distinct resolved transition, animation, enter and exit is a class whose rule goes into the Frame's generated stylesheet (`Macaw.Component.Stylesheet`, content-addressed and served from the page's origin), so a Frame draws under a strict CSP; the rule set and the canvas's motion spans are [10-rendering](10-rendering.md)'s. This replaces visualize's `<style>` element first in a frame's group (macaw_layers 04 §6: never a `<style>` element per component).

**Reduced motion** is honored by the stylesheet's `prefers-reduced-motion` rules and by the hooks, and a design cannot turn it off (11 §6).

Validation: an unknown key is `:unknown_key`, an easing that is no curve `{:enum, names}`, a negative `duration` `:negative`.

```test:document-style-transitions
transition: %{fill: %{duration: 400}} moves the fill alone; a duration of 0 moves nothing; an element of a layer with no motion part carries no identity; the rule is in the Frame's generated stylesheet and no <style> element is in the drawing
```

### 3.11 Motion: animations {#style-animations}

A style may carry a motion the element runs on its own while the style holds (visualize #677). The part (`:style_animation`):

| Key | Type | Notes |
|---|---|---|
| `name` | `{:one_of, [{:enum, [:pulse, :blink, :shake, :spin]}, :string]}` | a built-in, or a host's keyframes by name; without one the part runs nothing |
| `duration` | `:number` | one iteration in milliseconds, `1000` when absent |
| `easing` | `{:enum, Ease.names()}` | `:linear` when absent |
| `iterations` | `{:one_of, [:number, {:enum, [:infinite]}]}` | `:infinite` when absent |
| `delay` | `:number` | `0` when absent |

| Built-in | Keyframes |
|---|---|
| `:pulse` | `opacity` 1 at 0, 0.35 at 0.5, 1 at 1 |
| `:blink` | `opacity` 1 at 0 and 0.4999, 0 at 0.5 and 1 |
| `:shake` | `x` 0, −3, 3, −3, 3, 0 at 0, 0.2, 0.4, 0.6, 0.8, 1 |
| `:spin` | `rotate` 0 at 0, 360 at 1, about the center of the element's box as drawn |

A string name is one CSS identifier (`Macaw.Layers.Untrusted` `:identifier`), else `{:unsafe, :animation}`; a negative `duration`, `delay` or `iterations` is `:negative`. An animation is each element's: a row whose data chose an animated style runs it alone.

```test:document-style-animations
each built-in's keyframes are the table's; a string name that is no CSS identifier is {:unsafe, :animation}; iterations 0 runs nothing
```

### 3.12 Motion: enter and exit {#style-enter-exit}

An element whose row appears may arrive, and one whose row is gone may leave, over time (visualize #678). Which row is which is its identity (§3.10).

| Key | Type | Notes |
|---|---|---|
| `name` | enter: `{:one_of, [{:enum, [:fade, :grow]}, :string]}`; exit: `{:one_of, [{:enum, [:fade, :shrink, :explode]}, :string]}` | a built-in or a host's keyframes |
| `duration` | `:number` | `400` when absent |
| `easing` | `{:enum, Ease.names()}` | `:cubic_out` when absent |

`:fade` is opacity 0 to 1 entering and 1 to 0 leaving; `:grow` is scale 0 to 1 about the element's box center and `:shrink` 1 to 0; `:explode` cuts the element's box into a 4 × 4 grid of pieces that fly outward from the box's center, each to `(0.6 + 0.4·hᵢ)·(1.5·max(w, h) + 20)` with `hᵢ = ((7·i) mod 16) / 15`, turning by `((37·i) mod 90) − 45` degrees and fading, so an explosion is the same on every run and backend. A leaving element is played by the client hook outside the patched subtree ([10-rendering](10-rendering.md)). Validation is §3.11's.

```test:document-style-enter-exit
enter and exit parts resolve with their defaults in place; :explode's piece distances and turns are the formula's for i in 0..15; a name that is no part's built-in nor a string is a fault
```

### 3.13 Generators: styles and colors resolved at render {#style-generators}

A style that depends on the row, the viewer or anything learned later is a **call** the design stores and the Frame resolves at render (visualize #654, #680, D-177).

**Generators have one home, `Macaw.Draw.Generators`** ([07-draw-shapes.md §25](https://github.com/dcoai/macaw_draw/blob/main/spec/07-draw-shapes.md#shapes-generators)): the stored call `{:generate, name, args}` and its JSON form, the host module's `use Macaw.Draw.Generators` and `defgenerator/2`, the context a generator receives, and the registry built from an explicit list of modules (`registry/1`, `lookup/3`, `check/2`, `call/4`) are specified there and nowhere else; this package defines no second generator module. What follows is the frame document's part: where a call may stand, how its arguments are read, what it must return, and how it is validated.

- **Registration.** The generator modules a host lists in the `generators:` option of `read/2` and `compile/3` and in the Frame's host configuration ([01-components](01-components.md)) are handed to `Macaw.Draw.Generators.registry/1`; its faults are the read's. A design names a generator by string, matched by spelling, never code.
- **Arguments** are literal terms or field bindings, read from the datum by §3.2's rule through the reader the Frame hands `Macaw.Draw.Generators.call/4`, `nil` where there is no datum.
- **Typed results.** A generator in a stack returns a style (a name, a node or a list of them, with no generator and no gradient written in place); one in a `:color` position returns a typed color or `:none`. A result of another type is a **fault at that site that applies nothing**, the layers under it showing through, reported in the compiled value's faults (§12.3) at the site's path; it never fails the render.
- **A generator that raises is a host bug and surfaces as one**: nothing rescues it (07 §25.2).
- **Caching.** A generator is called once per distinct `(name, arguments)` within one site's drawing, the context fixed within a render, so it must be pure in its arguments and context.
- **Validation.** Each `{:generate, name, args}` is checked against the registry the read was given, by `Macaw.Draw.Generators.check/2`: `{:undeclared, :generator, name}`, `{:arity, :generator, name, n}`, `{:type, :generator}`. A fragment validated alone does not look names up. A generator is accepted in a stack and in a solid paint's or an effect's `color`; anywhere else (a gradient's stops, `defs`, a theme, a defaults node, a scale's range) it is that position's type fault.

```test:document-style-generators
a generator entry lays its result per datum and is called once per distinct argument list in a site; a result that is no style applies nothing and is a fault in the compiled value at the site's path; an unregistered name is {:undeclared, :generator, name}; no module of this package but Macaw.Draw.Generators defines __using__ for generators or a generator registry
```

## 4. The frames {#document-frame}

### 4.1 Keys {#frame-keys}

A **frame** is a coordinate system and its furniture: its model, box, margins, scales, axes and legend. It owns its scales and injects them into the layers it holds, so a layer declares channels and never applies a scale itself (visualize spec/14 §1.1, §4). **A design holds its frames by name** (visualize #383): `frames` is a name map, so `frames.history` and `frames.now` are two plots of one visual over the same slots, placed by their boxes or the layout grid; a design of one frame names it whatever it likes. What a model owns, how it places furniture and hit-tests, and the window and selection it writes are [03-coordinates](03-coordinates.md)'s; this section is the frame node's keys.

| Key | Type | Facet | Default | Merge |
|---|---|---|---|---|
| `kind` | `:model` | `:geometry` | required | `:override` |
| `box` | `{:list, :number}` | `:geometry` | `[0, 0, 1, 1]` | `:override` |
| `cell` | `{:list, :integer}` | `:geometry` | `nil` | `:override` |
| `span` | `{:list, :integer}` | `:geometry` | `nil`: `[1, 1]` with a `cell` | `:override` |
| `z` | `:integer` | `:geometry` | `0` | `:override` |
| `margin` | `{:node, :margin}` | `:geometry` | `%{top: 20, right: 20, bottom: 30, left: 40}` | `:override` |
| `scales` | `{:map, {:one_of, [{:node, :scale}, :adopted]}}` | `:geometry` | `%{}` | `:union` |
| `axes` | `{:list, {:node, :axis}}` | `:geometry` | `[]` | `:concat` |
| `legend` | `{:node, :legend}` | `:geometry` | `nil` | `:override` |
| `projection` | `{:node, :projection}` | `:geometry` | `nil`; a `"geographic"` model's | `:override` |
| `fit` | `{:node, :fit}` | `:binding` | `nil`; a `"geographic"` model's | `:override` |
| `layout` | `{:node, :layout}` | `:geometry` | `nil`; a `"layout"` model's | `:override` |
| `facet` | `{:node, :facet}` | `:binding` | `nil`; a `"facet"` model's | `:override` |
| `viewport` | `{:node, :viewport}` | `:geometry` | `nil` | `:override` |
| `background` | `:color` | `:style` | `nil` | `:override` |
| `clip` | `:boolean` | `:geometry` | `false` | `:override` |
| `defaults` | `{:node, :defaults}` | `:style` | `nil` | `:override` |

- **`kind` names a registered coordinate model**, a string matched by spelling ([03-coordinates](03-coordinates.md) §1): the first cut's `"cartesian"`, `"polar"`, `"geographic"`, `"layout"` and `"facet"`. A name no model registers is `{:unknown, :coordinates, name}` at `[:frames, f, :kind]`. A key another model owns (`projection` on a cartesian frame) is `{:invalid_for, model}` at its path; the model validates its own nodes.
- **`box`** is the frame's share of the Frame's size, `[x, y, w, h]` as fractions, so the same design fills whatever container it is given; **`cell`** and **`span`** place it on the design's `layout` grid instead. Giving both `box` and `cell` is `:both` at the frame, a `cell` or `span` past the grid `:outside`. **`z`** orders the drawing, ties broken by name; an overlapping frame hides only what its `background` paints.
- **`clip: true`** draws every layer and its inline labels only inside the plot area, each layer culled to it first (visualize #828, #839, D-212); furniture stays unclipped.
- **`background`** is a color painted under the frame's contents; `nil` is transparent.

```test:document-frame-keys
a frame of each first-cut model validates with only its kind; an unknown model is {:unknown, :coordinates, name} at [:frames, f, :kind]; a projection on a cartesian frame is {:invalid_for, "cartesian"} at its path; a frame giving box and cell is :both
```

### 4.2 Size and margin {#frame-size}

**A design records no size** (visualize #383, #427). How big a Frame is is a property of where it is shown, so its size comes from the context ([macaw_component 02 §2](https://github.com/dcoai/macaw_component/blob/main/spec/02-rendering.md)) and its `size/2` transition. A frame's pixel box is its `box` (or its cell's share) of that size, and its plot area is its box less its margins: it is the plot that flexes while tick text and gutters stay the size they are read at, so the same design at two sizes draws byte-identical furniture text and two plot boxes.

`:margin` has `top`, `right`, `bottom` and `left`, each `:number` (pixels), `:geometry`, `0` when a margin node omits it. A top or bottom legend outside the plot grows its margin to its rows (§4.5); a design's margin is otherwise the margin drawn.

```test:document-frame-size
the same design compiled at two sizes draws identical furniture text and plot areas that differ by the size difference; a size key on the frame is :unknown_key
```

### 4.3 Scales {#frame-scales}

A `:scale` node is one of the kinds of [06-draw-scales](https://github.com/dcoai/macaw_draw/blob/main/spec/06-draw-scales.md), with the kind's parameters; every key is `:geometry` and `:override` (visualize spec/14 §4.3). **A scale name belongs to its frame**: `frames.history.scales.x` and `frames.now.scales.x` are two scales; a layer's channels name scales of its own frame by the model's channel table, renamed by the layer's `scales` node (§5.1). In place of a node, a frame may write `{:frame, f, s}` under a scale name: it **adopts** frame `f`'s scale `s`, whose node is the owner's and whose domain is shared over every adopting frame's layers, each keeping its own range ([03-coordinates](03-coordinates.md) §2.5, visualize #384). A cycle of adoptions is `{:cycle, :scale, name}` at the closing scale; an undeclared frame or scale is `{:undeclared, :frame, f}` or `{:undeclared, :scale, s}` at the adopting scale.

| Key | Type | Default | Applies to |
|---|---|---|---|
| `kind` | `{:enum, [:linear, :log, :power, :sqrt, :symlog, :time, :ordinal, :band, :quantize, :quantile, :threshold, :sequential, :diverging, :radial]}` | required | every scale |
| `domain` | `:extent` | `:auto` | every scale |
| `range` | `{:one_of, [:range, :ramp, :color_map, :name]}` | `:auto` | a list of positions or colors; a scheme's name; a theme ramp on a color scale; a map of colors on an `:ordinal` scale |
| `nice` | `:boolean` | `false` | continuous |
| `clamp` | `:boolean` | `false` | continuous, color |
| `base` | `:number` | `10` | `:log` |
| `exponent` | `:number` | `1` | `:power` |
| `constant` | `:number` | `1` | `:symlog` |
| `padding`, `padding_inner`, `padding_outer` | `:number` | `0`, `nil`, `nil` | `:band` |
| `align` | `:number` | `0.5` | `:band` |
| `round` | `:boolean` | `false` | `:band` |
| `unknown` | `:term` | `nil`: on a color scale, the theme's `axis` color (D-122) | `:ordinal`: what a value outside the domain maps to |
| `polarity` | `{:enum, [:higher_is_better, :lower_is_better, :neutral]}` | `nil` | a color scale over a ramp: which end of the domain is better (D-143) |
| `transition` | `{:node, :transition}` | `nil` | continuous: how a moving domain eases (§4.7) |
| `start`, `sweep` | `:number` | `0`, `360` | the `angle` scale: where its range begins, degrees clockwise from 12 o'clock, and how far it runs |
| `zone` | `:string` | `nil`: the context's zone | `:time`: the display zone, an IANA name |

**Domain inference.** `:auto`, or `:auto` at one end, is inferred from every layer channel that names the scale, over the bound delivery, by the scale's kind: an extent for a continuous scale, `[lo, mid, hi]` for `:diverging`, the time extent under the values' own ordering for `:time`, every value for `:quantile`, the distinct values in order of first appearance for `:ordinal` and `:band`. A collapsed extent stays `[v, v]` (D-49). Nothing bound gives the unit domain. **A fixed scale reads no column** (visualize #409): only scales that infer one gather values. **A constant is data to inference** (D-124): a text layer at a literal position on an inferred domain is `{:feeds_domain, scale, n}`; `{:scale, :min}` and `{:scale, :max}` channels read the domain and add nothing to it. Inference reads packed columns, never rows ([05-data-and-state](05-data-and-state.md)).

**Range.** `:auto` follows the scale's name in the model's table ([03-coordinates](03-coordinates.md)): `x` the plot's width, `y` its height upward, `angle` the sweep, `r` the radius, `color` the theme's series slots on a discrete scale and its `sequential` or `diverging` ramp on a color scale. **A range over a ramp** spreads an ordinal domain end to end, `{:ramp, name, i / (n − 1)}`, and a threshold's `k + 1` buckets the same way; a ramp on a quantize or quantile scale, or on a position scale, is `{:ramp, :kind}` at the `range`. **A range of colors is color positions**: every typed color and transform a style takes (D-185). **A map of colors** pins categories by name on an `:ordinal` scale (`{:color_map, kind}` on any other). **Declared colors** of a field's values fill an `:auto` `color` range over `fact(slot, field, :values)` (D-224, D-225, §7.3). **`polarity`** orders a ramp by worth, and on any other range is `{:polarity, :range}`. **A range is never styles** (D-171): a style name that is no color is `{:undeclared, :slot, name}`.

**A zone the host cannot show** is `{:zone, name, reason}` at the `zone` (D-115). The context's preference supplies the zone when the scale gives none.

Two **Frame components** never share a scale: two visuals that must read against one domain bind the scale's `domain` to a variable, bound at each use site to one state source (§7.2).

```test:document-frame-scales
an :auto linear domain infers the bound column's extent, a fixed domain reads no column, a ramp range on an ordinal scale spreads its domain over the ramp, a color map on a band scale is {:color_map, :band}, and a text layer at x: 0 on an inferred x is {:feeds_domain, "x", 0}
```

### 4.4 Axes and tick specs {#frame-axes}

An `:axis` node draws a scale on a side of the plot (visualize spec/14 §4.4).

| Key | Type | Facet | Default | Merge |
|---|---|---|---|---|
| `scale` | `{:ref, :scale}` | `:geometry` | required | `:override` |
| `side` | `{:enum, [:top, :right, :bottom, :left]}` | `:geometry` | required (or `at` on an `r` axis) | `:override` |
| `ticks` | `{:one_of, [:integer, {:list, :term}, {:node, :ticks}]}` | `:geometry` | `nil`: derived from the axis's length | `:override` |
| `format` | `{:one_of, [:string, {:enum, [:duration]}]}` | `:content` | `nil`: derived from the domain | `:override` |
| `prefix`, `unit` | `:string` | `:content` | `nil` | `:override` |
| `measure` | `{:node, :measure}` | `:content` | `nil`: the bound field's, from its schema | `:override` |
| `grid` | `:boolean` | `:geometry` | `false` | `:override` |
| `offset` | `:number` | `:geometry` | `0` | `:override` |
| `radius` | `:number` | `:geometry` | `nil` | `:override`, an `angle` axis's arc |
| `at` | `:number` | `:geometry` | `nil` | `:override`, an `r` axis's spoke, degrees |
| `style` | a style stack (§3.6) | `:style` | `"axis"` | `:override` |
| `defaults` | `{:node, :defaults}` | `:style` | `nil` | `:override` |

- **`:ticks`** is `count`, `values`, `size_inner` and `size_outer` (`6`) and `padding` (`3`). Explicit values beat a count, and a count beats the derived count.
- **Derived defaults** (D-134): the count is the axis's length at 80 px a tick across and 35 up, between 2 and 10; the format is the domain's ([06-draw-scales](https://github.com/dcoai/macaw_draw/blob/main/spec/06-draw-scales.md)). Both are re-derived on every realization, so a moving domain re-derives them.
- **A measure** (`unit`, a UCUM code, and `quantity`) says what the values are (D-138, D-156). With no `format`, a numeric axis writes its ticks in the display unit that fits the domain, round in that unit, under the viewer's unit system — the context's `units` preference, never the design's. Without a measure the axis reads its bound field's `unit` and `quantity` from the slot's schema, and the axis's own wins. A unit that does not read is `{:unit, code, reason}`; one of another dimension than its quantity `{:quantity, quantity, code}`. The unit math is `macaw_data`'s ([06-draw-scales](https://github.com/dcoai/macaw_draw/blob/main/spec/06-draw-scales.md)).
- **The axis says its measure once**: in the ticks when they carry the unit, else as a title.
- **Identity.** An axis's identity in a stack is `{scale, side}` (§8.3).

```test:document-frame-axes
an axis with no ticks derives its count from its length within 2..10; an axis over a field whose schema gives unit "ms" writes seconds once the domain passes 1,500 ms; a measure unit "By" with quantity :duration is {:quantity, :duration, "By"}
```

### 4.5 Legend {#frame-legend}

A `:legend` node explains a scale, or a mapping by value (visualize spec/14 §4.5, #630, #761, #861, #876, D-169, D-222, D-223, D-231).

| Key | Type | Facet | Default | Merge |
|---|---|---|---|---|
| `scale` | `{:ref, :scale}` | `:geometry` | required unless `values` | `:override` |
| `values` | `{:list, :term}` | `:content` | `nil` | `:override` |
| `position` | `{:enum, [:top_left, :top_right, :bottom_left, :bottom_right, :top, :bottom, :left, :right]}` | `:geometry` | `:top_right` | `:override` |
| `inside` | `:boolean` | `:geometry` | `true` | `:override` |
| `title` | `:text` | `:content` | `""` | `:override` |
| `prefix`, `unit` | `:string` | `:content` | `nil` | `:override` |
| `style` | a style stack | `:style` | `"label"` | `:override` |
| `wrap` | `:boolean` | `:geometry` | `true` | `:override` |
| `max_label` | `:integer` | `:geometry` | `nil` | `:override` |
| `min_entries` | `:integer` | `:geometry` | `1` | `:override` |

- One entry per value of the scale's ticks (its domain when discrete), or per declared value with `values`, labeled by the value's **declared name** where its schema gives one.
- **A legend that cannot be laid out is omitted, never a fault**, for the first reason that holds: `:min_entries`, `:cell`, `:row`, `:height`, `:width` (D-231). Whether a legend fits depends on the data; the compiled value reports it per realization ([03-coordinates](03-coordinates.md)).
- A `max_label` or `min_entries` that is not an integer at least 1 is `{:type, :pos_integer}` at its key.
- A shared Legend across Frames is a component of its own ([01-components](01-components.md)), reading the color mapping from the field's declared values, names and colors.

```test:document-frame-legend
a legend below min_entries is omitted with reason :min_entries and takes no margin; a legend of values labels each by its declared name; max_label: 0 is {:type, :pos_integer}
```

### 4.6 Model-specific nodes {#frame-model-nodes}

Each node below is its model's, validated by the model ([03-coordinates](03-coordinates.md)); this table gives their keys.

| Node | Keys |
|---|---|
| `:projection` | `type` (a projection of [09-draw-geo](https://github.com/dcoai/macaw_draw/blob/main/spec/09-draw-geo.md), required), `scale`, `translate`, `center`, `rotate`, `parallels`, `clip_angle` |
| `:fit` | `slot` (`{:ref, :slot}`, required), `fields` (`[longitude, latitude]`) or `field` (a geometry per row), `padding` (`0`, pixels), `min_span` (`0`, meters): one of `fields` and `field` (`:required` at `fields`; both, `{:invalid_for, :fit}` at `field`) |
| `:layout` | `kind` (a registered layout of [08-draw-layouts](https://github.com/dcoai/macaw_draw/blob/main/spec/08-draw-layouts.md), required) and the layout's own options, validated by it |
| `:facet` | `by` (`:field`, required), `columns` (`:integer`, `nil` for one row), `model` (the model each panel draws in, `"cartesian"` by default) |
| `:viewport` | `scale` (`{:ref, :scale}`, required), `span` (`:number`, required): a streaming window over the scale ([05-data-and-state](05-data-and-state.md)) |

```test:document-frame-model-nodes
a fit with neither fields nor field is :required at fields and with both {:invalid_for, :fit} at field; a facet with no by is :required; a viewport naming an undeclared scale is {:undeclared, :scale, name}
```

### 4.7 The transition node {#frame-transition}

A `:transition` node has `duration` (`300` ms), `easing` (`:cubic_in_out`) and `shrink_after` (`0` ms). On a scale it eases a moving domain toward its new extent, a shrink taken only once every inferred extent has stayed inside for `shrink_after` (visualize #360); on a layer it eases the layer's readings, identity the row's position (#417). It says nothing to a static render: a transition is a property of a run, held by the compiled value ([05-data-and-state](05-data-and-state.md)).

```test:document-frame-transition
a transition node's defaults are 300, :cubic_in_out and 0; a static render of a design with transitions draws the targets
```

## 5. Layers {#document-layers}

A **layer** binds fields of a slot to the frame's scales and draws them as one kind of thing. It is visualize's mark (visualize spec/14 §5), naming a **registered layer kind** instead of one of a closed list (frame proposal §5). A layer is never a component: it shares the frame's scales, axes, clipping, legend, hit-testing, drawing and text summary.

### 5.1 Keys {#layer-keys}

Every layer has these keys, whatever its kind; a kind adds its own (§5.3).

| Key | Type | Facet | Default | Merge |
|---|---|---|---|---|
| `kind` | `:layer_kind` | `:channel` | required | `:override` |
| `data` | `{:one_of, [{:ref, :slot}, {:node, :data}]}` | `:binding` | required unless the kind reads no rows | `:override` |
| `channels` | `{:node, :channels}` | `:channel` | `%{}` | `:override` |
| `scales` | `{:node, :layer_scales}` | `:channel` | `%{}` | `:override` |
| `offset` | `{:node, :layer_offset}` | `:channel` | `%{}` | `:override` |
| `options` | `{:node, :options}` | `:geometry` | `%{}` | `:override` |
| `style` | a style stack (§3.6) | `:style` | `nil`: the layer's paint (§3.3) | `:override` |
| `label` | `{:node, :layer_label}` | `:content` | `nil` | `:override` |
| `tooltip` | `{:node, :tooltip}` | `:content` | `nil` | `:override` |
| `render` | `{:enum, [:auto, :svg, :canvas, :binary]}` | `:geometry` | `:auto` | `:override` |
| `transition` | `{:node, :transition}` | `:geometry` | `nil` | `:override` |
| `id` | `:name` | `:content` | `nil` | `:override` |
| `frame` | `:name` | `:binding` | the design's one frame | `:override` |
| `defaults` | `{:node, :defaults}` | `:style` | `nil` | `:override` |

- **`frame`** is the frame the layer is drawn in, **required when the design has more than one** (`:required` at `[:layers, i, :frame]`); a name `frames` lacks is `{:undeclared, :frame, name}`. Scale names resolve inside it.
- **`scales`** renames which scale a channel family reads through: keys are the model's scale names (`x`, `y`, `angle`, `r`, `color`, `x_offset`, `y_offset`), each `{:ref, :scale}`; `scales: %{"x" => "count"}` sends the layer's `x`, `x0` and `x1` through the scale `count` (D-67). A name the frame does not declare is `{:undeclared, :scale, name}`.
- **`offset`** is a band within a band (visualize #132, D-109): `x` and `y`, each a `:field` placing the datum within its outer band through the `x_offset` or `y_offset` scale.
- **`render`** overrides the target the budget picks ([10-rendering](10-rendering.md)); a kind that draws only text or images draws to SVG whatever it says.
- **`id`** is the layer's identity in a stack (§8.3); nothing renders from it. It names the layer's series where its rows carry an identity (11 §5).

```test:document-layer-keys
a layer with only a kind and data validates; scales: %{"x" => "count"} reads x through count, and naming an undeclared scale is {:undeclared, :scale, "count"}; render: :canvas on a kind that draws text alone still draws SVG
```

### 5.2 Naming a kind {#layer-kind-name}

**`kind` is a string naming a registered layer kind**, matched by spelling against the Frame's layer-kind registry ([04-layer-kinds](04-layer-kinds.md)); an atom given in Elixir is read as its string, and no atom is made from a document's spelling (macaw_layers 01 §2).

- The first cut's kinds have bare names: `"line"`, `"area"`, `"band"`, `"rule"`, `"percentile_band"`, `"symbol"`, `"needle"`, `"arc"`, `"rect"`, `"text"`, `"choose"`, `"tiles"`, and the layout and path kinds of [04-layer-kinds](04-layer-kinds.md). A package's kinds are named with its prefix, in the component-name grammar (`"my_charts.candlestick"`), so two packages never claim one name.
- **The registry is explicit and default closed**, built from the packages a Frame module lists (`use Macaw.Frame.Component, packages: [...]`, [01-components](01-components.md) §2.3), as `macaw_data`'s operations are (macaw_data 04 §2): `macaw_frame`'s own kinds are always in; any other only when its package is listed. It is fixed per Frame module, never carried in the component context.
- **A name the registry lacks** is `{:unknown, :layer, name}` at `[:layers, i, :kind]` ([04-layer-kinds](04-layer-kinds.md) §2); a kind whose models do not include its frame's is `{:invalid_for, name}` there. A fragment validated alone does not look names up (§16.1); a design read for a Frame does, against the registry it is given.
- **New chart types are packages registering kinds,** never edits to this schema: nothing in this file lists a kind's channels.

```test:document-layer-kind-name
kind: :line reads as "line" and resolves through the registry; "my_charts.candlestick" resolves only when its package is listed; an unlisted name is {:unknown, :layer, name} at [:layers, i, :kind] and makes no atom
```

### 5.3 Kind-specific keys, validated by the kind {#layer-kind-keys}

**A layer's channels, options and own keys are its kind's**, declared by the kind module ([04-layer-kinds](04-layer-kinds.md)) and read by this type's validator through the registry. The validator holds the common keys of §5.1 itself and hands the rest to the kind:

- **Channels.** The kind declares its required and optional channels, each a `:channel` (§1.4). A channel the kind does not read is `{:invalid_for, kind}` at `[:layers, i, :channels, name]`; a missing required one is `:required` there. Every channel value is typed by this file's `:channel` type before the kind sees it: a field, a number, `{:field, f}`, or `{:scale, :min | :max}`, a channel at its scale's own end (visualize #420).
- **Options.** The kind declares its option keys with types and defaults, as key specs of the shape `Schema.describe/1` answers; an option it does not read is `{:invalid_for, kind}` at `[:layers, i, :options, key]`.
- **Own keys.** A kind may declare keys of the layer node beside the common ones (the tiles kind's `tiles`, the choose kind's `on`, `cases` and `else`), each a key spec with a type, facet, default and merge rule. A key neither common nor declared by the kind is `:unknown_key`. A kind's own key may be a style site, which `Schema.style_sites/0` then lists.
- **The kind's own check.** Beyond types, a kind may judge the layer in its frame (a needle needs a polar model, tiles a tile-aligned projection, an arc's `start` requires its `end`), answering faults at their paths under `[:layers, i]`, every one at once. The kind never raises on a layer.
- **The model's scale table** says which scale each channel names; the kind says which channels exist. A channel the model maps to no scale is read as pixels.

The merge rule of a kind's own key is the kind's spec's; an element of a kind's own list is matched by the identity the kind declares, else none.

```test:document-layer-kind-keys
a line layer with a value channel is {:invalid_for, "line"} at the channel; a tiles layer's url and attribution are validated by the tiles kind; a needle in a cartesian frame is the needle kind's fault at its type; a key neither common nor the kind's is :unknown_key
```

### 5.4 Data: a slot and its steps {#layer-data}

`data` names a slot, or is a `:data` node: `slot` (`{:ref, :slot}`, required) and `steps` (`{:list, {:node, :step}}`, `[]`, `:concat`). A **step** is a node naming an operation, `%{"op" => name, …options}`, run in order over the slot's delivery, each step's output the next one's input (visualize spec/14 §5.4, frame proposal §7, §10).

- **One registry of operations.** A step's `op` names a transform of the operations registry ([macaw_data 04 §2](https://github.com/dcoai/macaw_data/blob/main/spec/04-operations.md)): `macaw_data`'s table operations (`filter`, `take`, `window`, `lttb`, `m4`, `sort`, `fold`, `stack`, `bin`, `aggregate`, `sum`, `spectrum`, and the second cut's of macaw_data#309) and `macaw_frame`'s **spatial transforms**, which declare `needs: [:frame]` or `[:projection]` (the layouts, `projection`, `delaunay`, `voronoi`, `contour`, `density_2d`, `hexbin`, `force`) and are listed in `macaw_frame`'s package. Which work is a data operation and which spatial is [05-data-and-state](05-data-and-state.md)'s; the document holds both as steps.
- **Validated by `Macaw.Data.Operations.validate/3`** with the context the frame supplies (its plot, its projection), every fault re-rooted under `[:layers, i, :data, :steps]`: `{:unknown, :transform, name}`, `:required`, `{:invalid_for, op}`, `{:type, type}`, `{:needs, need}`.
- **A step's columns are the operation's `outputs/2`.** A field a channel, a label text, a tooltip or a later step reads is checked against the slot's `fields` when the layer reads the slot directly, and against the outputs of the steps when it reads through them (`{:undeclared, :field, f}`).
- **Frame-bound options** (`lttb`'s `n`, `m4`'s `width`) may be `"plot"`: the plot's width, resolved at each realization.
- **A step reads packed columns** (`Macaw.Data.Table`), never rows through `Table.get/2`.
- **Data work the page shares belongs in a derived source.** A step in a layer is the layer's own; a computation two layers or two Frames read is a derived source the page binds, so it is computed once ([05-data-and-state](05-data-and-state.md)).

```test:document-layer-data
a data node's steps validate through the operations registry with faults re-rooted at [:layers, i, :data, :steps, j, key]; a treemap step without a frame context is {:needs, :frame}; a channel reading a step's output column validates and one reading a column no step makes is {:undeclared, :field, f}
```

### 5.5 Inline label {#layer-label}

A `:layer_label` node labels the layer from its own data (visualize spec/14 §5.5, #134, #137, #138, #485, #486, #489, #497).

| Key | Type | Facet | Default |
|---|---|---|---|
| `text` | `:text` | `:content` | required |
| `anchor` | `{:enum, [:top, :bottom, :left, :right, :start, :middle, :end, :x0, :x1, :y0, :y1, :outward, :inward]}` | `:geometry` | `:top` |
| `style` | a style stack | `:style` | `"label"` |
| `dx`, `dy`, `dr` | `:number` | `:geometry` | `0` |
| `rotate` | `{:one_of, [:number, {:enum, [:tangent, :radial]}]}` | `:geometry` | `nil` |
| `fit` | `{:enum, [:none, :truncate, :hide]}` | `:geometry` | `:none` |

- A `#{field(f)}` hole in `text` reads the datum; a binding in `style` reads the same datum.
- **A label is drawn in its own style, never its layer's** (D-235): it sits beside the layer's elements, so a slice's separator never outlines a glyph. A stroke in a label's style is a halo under the glyphs.
- **`{:contrast, :under}` inks a label against its element's fill**, composited over the background (D-123); `fit` keeps a label inside the element it is inked for.
- **`fit`** compares the text's width by the Frame's measurer (`Macaw.Draw.Text.width/3`, the estimate of 0.6 × the font size a character without one, [07-draw-shapes](https://github.com/dcoai/macaw_draw/blob/main/spec/07-draw-shapes.md) §20) with the element's width; on a rectangle a fit other than `:none` also needs the element as tall as the font.
- Each kind declares its anchor point and which anchors it reads ([04-layer-kinds](04-layer-kinds.md)); the polar anchors place a label along the ray from the center.

```test:document-layer-label
a field hole reads the datum, a contrast fill inks dark on a pale element and light on a dark one, fit: :hide draws no label on an element narrower than its text, and a label's style never inherits its layer's stroke
```

### 5.6 Tooltip and events {#layer-tooltip}

A `:tooltip` node asks the layer to carry each datum's fields on its elements for the client's tooltip, and names the events a gesture on an item emits (visualize spec/14 §5.7, #627, #767, #803, #958, D-170, D-199, D-200, D-236).

| Key | Type | Facet | Default |
|---|---|---|---|
| `fields` | `{:list, :field}` | `:binding` | `[]`: every field |
| `template` | `:string` | `:content` | `nil` |
| `event` | `:name` | `:binding` | `nil` |
| `context_event` | `:name` | `:binding` | `nil` |
| `show` | `:boolean` | `:content` | `true` |

- A written field shows its value's **declared name** where its schema gives one (D-224, D-225).
- **`event` and `context_event` are the Frame's events**, declared in its `events` ([01-components](01-components.md)) so a placement's cell actions decide what each means. A gesture on an item emits a `Macaw.Data.Event` naming the event, its element, the row's declared identity and its declared fields, typed as the source holds them, never the row's ordinal (D-236; [01-components](01-components.md) §5.3).
- **The Frame's own event names are reserved**: `"brush"`, `"zoom"`, `"reset"`, `"pick"`, `"view"` and `"locate"` ([01-components](01-components.md) §2.2, [03-coordinates](03-coordinates.md) §5.3). A layer's `event` or `context_event` spelling one is `{:reserved, :event, name}` at its key (visualize #958, D-236). `event` and `context_event` the same is `{:same_name, :event}` at `context_event`.
- **Event names are unique within a design** across its layers' tooltips only when they mean the same: two layers may name one event, and the event's element tells them apart.
- `show: false` keeps the events and the keyboard readout and shows nothing under the pointer.

```test:document-layer-tooltip
a layer with event "point_click" declares it among the Frame's events; event "brush" is {:reserved, :event, "brush"}; event and context_event alike is {:same_name, :event}; a field with a declared name carries the name beside the value
```

## 6. Labels {#document-labels}

### 6.1 Keys {#label-keys}

A `:label` is a text of the frame — a title, a caption, an axis title, an annotation at a data point — rather than of a datum (visualize spec/14 §6).

| Key | Type | Facet | Default | Merge |
|---|---|---|---|---|
| `anchor` | `:anchor` | `:content` | required | `:override` |
| `text` | `:text` | `:content` | required | `:override` |
| `style` | a style stack | `:style` | `"label"`, `"title"` at the `:title` anchor | `:override` |
| `dx`, `dy` | `:number` | `:geometry` | `0` | `:override` |
| `rotate` | `{:one_of, [:number, {:enum, [:tangent, :radial]}]}` | `:geometry` | `nil` | `:override` |
| `id` | `:name` | `:content` | `nil` | `:override` |
| `frame` | `:name` | `:binding` | the design's one frame | `:override` |
| `defaults` | `{:node, :defaults}` | `:style` | `nil` | `:override` |

`frame` is the frame the label belongs to, on a layer's rule (§5.1). A label's `{:axis, s}` and `{:data, [x, y]}` anchors read its own frame's scales; `s` is checked as a scale reference. `id` is its identity in a stack (§8.3).

```test:document-label-keys
a label at {:axis, "y"} validates against the frame's scales and at {:axis, "nope"} is {:undeclared, :scale, "nope"}; a label's default style is "title" at :title and "label" elsewhere
```

### 6.2 Text {#label-text}

A label's text is a `:text` (§7.4): its variable and fact holes resolve at application. **A label has no datum**: a `#{field(f)}` hole is `{:invalid_for, :label}` at its `text`. A newline breaks a text into lines, each a `tspan` at `line_height` em below the last, in every text the frame draws (D-210, D-234).

```test:document-label-text
a label's text with a variable hole resolves at application; a field hole is {:invalid_for, :label}; a text with a newline draws two lines in one text element
```

### 6.3 Placement {#label-placement}

The frame draws each label as one text in its style at the anchor's position, `dx` and `dy` added. With `w` and `h` the plot area and `m` the margin:

| Anchor | Position | `text_anchor` |
|---|---|---|
| `:title` | `(w / 2, −m.top / 2)`, `dy: "0.32em"` | `:middle` |
| `:subtitle` | `(w / 2, −4)` | `:middle` |
| `:caption` | `(0, h + m.bottom − 4)` | `:start` |
| `{:axis, s}` on `:bottom` | `(w / 2, h + m.bottom − 5)` | `:middle` |
| `{:axis, s}` on `:top` | `(w / 2, −m.top + 5)`, `dy: "0.71em"` | `:middle` |
| `{:axis, s}` on `:left` | `rotate(−90)`, `(−h / 2, −m.left + 15)` | `:middle` |
| `{:axis, s}` on `:right` | `rotate(90)`, `(h / 2, −(w + m.right − 15))` | `:middle` |
| `{:frame, :top_left}` | `(4, 4)`, `dy: "0.71em"` | `:start` |
| `{:frame, :top_right}` | `(w − 4, 4)`, `dy: "0.71em"` | `:end` |
| `{:frame, :bottom_left}` | `(4, h − 4)` | `:start` |
| `{:frame, :bottom_right}` | `(w − 4, h − 4)` | `:end` |
| `{:frame, :center}` | `(w / 2, h / 2)`, the polar origin in a polar model | `:middle` |
| `{:data, [x, y]}` | the point through the model's position mapping; a point the projection clips is not drawn | `:start` |

Each placement has a baseline and an outward direction; the label's style's `text` part replaces the baseline (`baseline`), moves the point along the outward direction (`offset`) and rotates the text about it (`angle`). An axis title follows the side of the first axis on its scale, else `x` at the bottom and `y` at the left. The same keys reach a layer's inline label, outward being its anchor's direction.

```test:document-label-placement
each anchor of the table places its text at the listed position for a 600×400 frame with the default margin; a caption with text offset [0, 6] sits 6 lower; {:frame, :center} is the polar origin in a polar frame
```

## 7. Variables, parameters and facts {#document-variables}

visualize's board variables, its cascade of board and cell variables and its interaction holder are not carried over (frame proposal §3a, §7). A design's variables are **parameters at the use site**: each is given a value, or bound to a state source, by the placement that uses the design, and every dependency is an edge of the page DAG ([macaw spec/03 §6](https://github.com/dcoai/macaw/blob/main/spec/03-state.md)). There is no ambient value a design can read.

### 7.1 The variable term {#vars-term}

`%Macaw.Layers.Var{name: name}` (macaw_layers 02 §5), written `var("unit")` (`Macaw.Frame.Document.var/1`), stands wherever a value can: a style value, a channel, a domain's member, a whole node (`margin: var("margin")`), and inside a text as `#{var(unit)}`. It carries only its name, a string; its declaration is under `vars` (§2.4).

- **Every variable used is declared**: an undeclared one is `{:undeclared, :var, name}` at its path. The validator does not type a variable's value before application: it types the value at the path where the variable stood once it is resolved.
- **Resolution is single level** (visualize §7.1): a value that is itself a variable is `{:var_binding, name}` at every path the variable stood. A variable nested inside another's value is not resolved, and is reported as undeclared once the declarations are dropped.

```test:document-vars-term
an undeclared variable is {:undeclared, :var, name}; a variable whose value is a variable is {:var_binding, name} at every use; a variable standing for a whole margin node takes a map value typed as a margin
```

### 7.2 Bound at the use site {#vars-binding}

**A design's variables are given at the use site.** Wherever a design is used, its variables are given values there, and nowhere else:

| Use site | How a variable is given |
|---|---|
| a Frame placed on a surface | a literal through the `design` setting's use site (its `vars`); or the qualified bindable parameter `"vars.<name>"` bound to `{:state, name}`, a state source ([macaw spec/03 §1.4](https://github.com/dcoai/macaw/blob/main/spec/03-state.md), [01-components](01-components.md) §5.4) |
| a composite's site | the site's `vars` (macaw_layers 02 §5.1): a literal sets, another `var/1` renames (§8.2) |
| a standalone host | `compile/3`'s `vars:` option (§12) |

- **A state binding is type-checked by `Macaw.Surface.validate/3`** against the variable's declaration, as `Macaw.Frame.variables/1` answers it: an unknown state, a `:term` variable, a state of another type, or a state whose values are not among the variable's are faults at the setting's path ([macaw spec/03 §1.4](https://github.com/dcoai/macaw/blob/main/spec/03-state.md)). The Frame's declarations read a bound variable at its default, so a binding never changes a page's shape.
- **A change to a bound variable reaches the Frame through `bound/3`**, which re-applies the design with the new value (§12.4); it never re-fetches unless the slot's budget changes.
- **A literal given for a variable** is checked against its declaration by `Macaw.Data.Parameter.validate/2`, its faults under the use site's path.
- **A variable with no value and no default** is `{:unresolved, :var, name}` at every path it stands, at application.
- **What visualize carried in variables that changes while a page runs** (a panel's bounds, a window, a selection) is a state source, never a variable with a default the runtime rewrites ([macaw_data spec/02 §2.3](https://github.com/dcoai/macaw_data/blob/main/spec/02-derived.md)).

```test:document-vars-binding
a placement giving vars %{"unit" => "ms"} draws the design with "ms" where var("unit") stood; "vars.unit" bound to a state source of its type validates and one of another type is {:state_type, …}; a :term var bound to state is {:not_bindable, "vars.<name>"}; a change of the state reaches the Frame through bound/3 with no re-fetch
```

### 7.3 Facts and the contract {#vars-facts}

A source's schema describes its fields ([macaw_data 01](https://github.com/dcoai/macaw_data/blob/main/spec/01-sources.md)). A design does not carry those facts as variables a host computes: it **states a contract** (a slot's `requires`) and **reads facts** from the bound schema (visualize spec/14 §7.4, #552, D-136, D-224, D-225).

**A fact** is `%Macaw.Frame.Fact{slot, field, key}`, written `fact("primary", "latency", :unit)`: the attribute `key` of `field` in the schema bound to `slot`. It stands wherever a value can, and in a text as `#{fact(primary, latency, unit)}`. The fact keys and their shapes (`Macaw.Frame.Fact.keys/0`, `shape/1`):

| Key | Shape | Its value |
|---|---|---|
| `type` | scalar | one of the six field types |
| `unit` | scalar | a UCUM code |
| `quantity` | scalar | a quantity's name |
| `label` | scalar | a string |
| `order` | list | the states in order |
| `status` | map | each state's role |
| `polarity` | scalar | one of the three polarities |
| `target` | scalar | a number |
| `continuity` | scalar | a positive number |
| `window` | scalar | a boolean |
| `metric_kind` | scalar | one of the metric kinds |
| `bounds` | list | `[min, max]`, either `nil` |
| `identity` | scalar | a boolean |
| `values` | list | the bare declared values |
| `names` | map | each named value's display name, derived |
| `colors` | map | each colored value's color, derived |

- **Checked before application.** The slot must be declared (`{:undeclared, :slot, slot}`), the field one of its `fields` (`{:undeclared_field, slot, field}`) and the key a fact key (`{:enum, keys}`). In a text only a **scalar** key is a word; a list or map key there is `{:invalid_for, :text}`.
- **Reading a fact is a requirement.** A slot's contract is its `requires` together with every attribute a fact of it reads; `Macaw.Frame.Document.contract/1` answers it, `%{slot => %{field => [key, …]}}` in `keys/0` order, so a placement's binding can be checked against a source's schema before data flows.
- **Resolved at compilation** against the schema in the context ([macaw_component 02 §2](https://github.com/dcoai/macaw_component/blob/main/spec/02-rendering.md)) for each bound slot, or a delivery's schema standalone: a missing schema is `{:no_schema, slot}`, a missing attribute `{:missing_attribute, slot, field, key}` at the requirement or the fact, a type the slot's `types` disagrees with `{:schema_type, field, declared, described}`. A derived fact is given only when not empty. `:values` is the bare values, never a value entry's map. Every fault of every slot is reported.
- **A schema change recompiles** (§12.4): a fact is drawn into static regions, so a delivery naming another schema version than the one compiled against is a document change.
- **Declared colors** fill an `:auto` ordinal `color` range over `fact(slot, field, :values)`, one entry per declared value, its declared color (the page's in the render context's `colors`, else its `status` role's; `Macaw.Frame.Fact`'s `:colors`) else `{:series, i}` at its position (D-225, #123).

**A field read through a scale has the type its scale needs** (visualize D-153, D-215, D-233): a `:time` scale needs `:time`, a numeric scale `:number`, a band or ordinal scale `:category` or `:text`; a channel read with no scale between needs `:number`; a `:term` field, which a column of colors is (data holds no color type), satisfies no need. A field whose schema type does not satisfy its need is `{:invalid_for, type}` at the read (`type` the field's schema type, the path naming the layer's channel), the one fault name for a scale and type that do not pair, as [09-draw-geo](https://github.com/dcoai/macaw_draw/blob/main/spec/09-draw-geo.md) and macaw_data spec/01 spell it. `Macaw.Frame.Document.check_types/2` is the pure check, total over any map.

**Coverage of declared values** (visualize #643, D-194). A mapping by a field — a style stack's `{:field, f}` entry at a layer's `style`, and a kind's own mapping such as the choose kind's `on` — is checked against the field's declared `values` wherever the slot's schema declares them: every value must name a style (the design's or the palette's) or a case, else `{:uncovered, f, missing}` at the layer's `style` or the kind's key, `missing` in declared order. A field with no declared values is not checked. Coverage is also accessibility's: a value with no style has no cue beyond hue (11 §7).

```test:document-vars-facts
a label reading fact("primary", "latency", :label) draws the schema's label; a fact of an undeclared field is {:undeclared_field, slot, field}; a list fact in a text is {:invalid_for, :text}; a schema without the attribute is {:missing_attribute, …}; a category field on a linear scale is {:invalid_for, :category} at the channel; a style mapping missing a declared value is {:uncovered, f, missing}
```

### 7.4 Texts and their holes {#vars-text}

A `:text` is one string with holes: `#{var(name)}` a variable, `#{field(name)}` a datum's field (inline labels and tooltips only), `#{fact(slot, field, key)}` a scalar fact; `\#{` is a literal `#{` (visualize spec/14 §7.1). `Macaw.Frame.Text`:

| Function | Contract |
|---|---|
| `parse/1` | `{:ok, parts}`, the string as strings, variables, fields and facts; `{:error, :unterminated}` or `{:error, {:hole, text}}` |
| `unparse/1` | parts as the string, a literal `#{` escaped |
| `template?/1` | whether a string carries a hole |
| `lines/1` | parts as lines, split at every newline of a string part |
| `width/2` | the estimated width at a font size, 0.6 × the size a character: the one estimate the library makes, which layout and the raster target share ([10-rendering](10-rendering.md)) |

- **A text's variables stand at the key** (`labels[0].text`), each named once however many holes name it; the type's `holes/3` and `bind_holes/4` let the fragment machinery find and substitute them (macaw_layers 02 §5).
- A hole naming none of the three, or one never closed, is `{:template, reason}` at the key.
- A resolved number or atom is written with `to_string/1`; a string stands as it is.

```test:document-vars-text
parse/1 and unparse/1 are inverses over generated texts with every hole kind and escaped #{; Var.free reports a text's variable once at its key; an unclosed hole is {:template, :unterminated}
```

### 7.5 Choices and shown parts {#vars-choices}

A parameter sometimes decides a value it is not itself: a legend's position for a chart's `"auto"`, a frame's model for a partition's shape, whether a layer draws at all ([13-catalogs](13-catalogs.md) §3). Two terms say it, both resolved at application with the variables, so a fragment stays data and its free variables stay its parameters.

- **A choice** `{:case, var(name), cases}`, written `Macaw.Frame.Document.choose/2`, stands where a value can and is the value `cases` gives the variable's value: a key matched by spelling (an atom's string, a string, a boolean, `nil`), and `:else` for every value no other key names. A case is a value, never a node: the map form writes the choice as `{"$case": [on, [[key, value], …], else]}`. A case may hold a variable or another choice, resolved in turn. A value no case names is `{:no_case, value}` at the choice's path; before application the validator reads a choice as the variable it is on, so it is typed where its value stands once resolved (§7.1). `Var.free` reports a choice's variables at its key (§8.4's `holes/3`).
- **`show`** (`:boolean`, `:content`, default `true`, merged `:override`) is a key of a layer, a label and a legend: `false` draws nothing of it, and a layer not shown reads no rows and adds nothing to a scale's domain. A boolean parameter reaches it as a variable.
- **A member of an enumeration may be spelled as a string** wherever a variable stands for it: a `:category` variable's `"monotone_x"` at a curve's `type` reads as the member it spells, and no atom is made.

```test:document-vars-choices
a choice on a variable resolves to the case of its value, its else case for any other and {:no_case, value} where none names it; its variables are free at its key and bound with the rest; it round-trips through the map and JSON forms; a layer, a label or a legend with show false draws nothing and its layer reads no rows; a string at an enumeration's place reads as the member it spells
```

## 8. Composition and the stack {#document-composition}

**Composition is the kernel's** (frame proposal §6): fragments, use sites (`ref → local → mask → bind → stack`), `compose`, `stack`, masks, `Var.free` and composites are `macaw_layers` 02's, run with `Macaw.Frame.Document` as the type. This section is what the type supplies (visualize spec/14 §8, §19, D-81–D-84, D-92, D-98–D-104, D-244).

### 8.1 The two operations {#composition-ops}

| Operation | Through | Meaning |
|---|---|---|
| the union | `Macaw.Layers.Fragment.compose(Macaw.Frame.Document, a, b)` | assembles one design from parts meant to be disjoint; a name two parts declare differently is `:conflict` at its path |
| the cascade | `Macaw.Layers.Fragment.stack(Macaw.Frame.Document, layers)` | layers designs meant to overlap (a house look, a shared frame, a placement's overrides); the higher layer's word wins and nothing fails |

Neither validates nor defaults: a result becomes a design through `read/2` or `check/2`, where it validates whole. **A stacked whole is validated as one**: faults are reported against the stacked result, and `explain/2` (§15) says which layer set the faulty value.

```test:document-composition-ops
compose of two fragments declaring style "series" differently is :conflict at [:styles, "series"]; stack of the same two takes the higher; neither validates, and check/2 of the stacked result reports its faults by path
```

### 8.2 Use sites and bindings {#composition-use}

A use site (`%Macaw.Layers.Use{}`) resolves `ref → local → mask → bind`: the referenced fragment fetched from the store, the site's local node cascaded over it, masked paths removed, variables substituted, then cascaded with the sites around it. A **binding** at a site sets a variable to a literal, or renames it to another variable — legal here and refused at application, since substitution has already rewritten one name into the other. A composite placed inside another is bound again, so bindings nest like function application. A **missing reference** masks what it would have given; the site's local still stands, and the miss is reported, never a failed render.

```test:document-composition-use
a site referencing a style with a local opacity, a mask of stroke and vars renaming color draws the referenced style's fill at the local opacity with the lower layer's stroke showing through; a missing ref is reported and its local still applies
```

### 8.3 Element identity {#composition-identity}

The type's `identity/2` says which elements of a `:concat` list a higher layer replaces in place (visualize #98, D-82):

| Element | Identity |
|---|---|
| a layer | its `id`, when it has one |
| a label | its `id`, when it has one |
| an axis | `{scale, side}`, always |
| a step | none: a pipeline is a sequence |
| a kind's own list element | the identity the kind declares, else none |

An element with no identity appends. A matched element is replaced **whole**, never merged key by key: a layer's meaning is its whole node. The stacked list holds each identity at its first position with its last value, whichever way the layers are grouped.

```test:document-composition-identity
a higher layer with a lower layer's id replaces it in place; an axis on the same scale and side replaces the lower axis; layers without ids append; grouping the stack differently gives the same list
```

### 8.4 The type's hooks {#composition-hooks}

| Callback | This type's answer |
|---|---|
| `root/0` | `:design` |
| `key/2` | the key's merge rule, its node kind and its elements' kind, read from the schema (§1.5); a layer's kind-specific key read from its kind's spec |
| `kinds/0` | §16.1's kinds |
| `wrapper/1` | the singular wrapper keys of §16.1 |
| `normalize/4` | on a style's `fill`, `stroke`, `curve` and `effect`, a shorthand on one side expanded to the part the other gives (§3.1) |
| `under/3` | a part whose `type` changes keeps only what no type decides (§3.5, D-172) |
| `holes/3`, `bind_holes/4` | a text's variable holes (§7.4) |
| `place/3` | where a site of each kind lands (§16.4) |
| `scope/3` | a composite's `defaults` written under what each site places, the composite's farther and the node's nearer (D-174) |
| `place_whole/2` | a keyed whole-design contribution placed under its key: a design of one frame lands as `frames[key]`, of several as `frames["<key>_<name>"]`, its layers and labels retargeted, its adoptions following the rename, and its layers' and labels' ids prefixed by the key, so two copies of one saved design never merge (§16.4, visualize #384) |
| `inline/2` | ids left at reference sites resolved through the fetch: a style inlined, a scale or slot declared under a synthesized key `"scale:4"` (D-103) |
| `decompose/1` | a whole design as inline sites, one kind each, keyed where the design keyed them |

```test:document-composition-hooks
stack of stroke: {:color, "red"} under stroke: %{width: 2} merges into one solid red stroke of width 2; a dashed stroke under a linear-gradient stroke keeps its width and its dash, which no stroke type decides (§3.5); a composite's defaults reach each placed layer under the layer's own
```

## 9. Versions and migrations {#document-versions}

### 9.1 The version line {#versions-line}

**`Macaw.Frame.Document` has its own version line, starting at 1** (macaw_layers 01 §4). visualize's line (now at 3) and its migrations (v1's singular `frame`, v2's flat style keys and filled lines) are not carried over: migrating stored visualize designs is out of scope (frame proposal §14), and a frame document is never in visualize's shapes.

- `current/0` is `1` until a change needs a migration; `step/2` is the pure step from one version to the next, registered per step, each MUST produce a value that validates at its target.
- **A document with no stamp reads as current.** **A newer stamp is refused by name**, `{[], {:newer_schema, needs, this}}`, before anything else of it is read.
- **Within a version, a read value is canonical** (`Macaw.Frame.Document.Migration.canonical/1`): names as strings, a style's shorthands as its parts, a text given as parts as its string, a bare color atom as its typed color. A value built in Elixir is canonicalized by `check/2`'s caller through `canonical/1`; `check/2` itself judges what it is given.

```test:document-versions-line
current/0 is 1; an unstamped document reads as current; a stamp of 2 is {[], {:newer_schema, 2, 1}} with no other fault; canonical/1 turns atom names into strings and shorthands into parts, and is idempotent
```

### 9.2 Limits on a document from elsewhere {#versions-limits}

A design read from elsewhere passes the kernel's gates: `bytes`, `depth` and `items`, the version, the migration and the recount (macaw_layers 01 §5). Beside them the type bounds what rendering it can be made to cost (visualize spec/14 §9.2, #541, D-137), checked over the migrated value by the schema (`Macaw.Frame.Document.Limits.counts/2`):

| Limit | Default | What it bounds |
|---|---|---|
| `ticks` | `1_000` | an axis's tick count |
| `iterations` | `10_000` | a layout's iterations: a force step's `ticks` |
| `counts` | `1_000_000` | every other count a step reads: thresholds, samples, `n`, `width`, a grid's dimensions |

A value over a limit is `{path, {:limit, name, max, given}}`. A host tightens a limit, or raises one only by naming the raise (`{:raise, max}`), through `limits:` as the kernel's are; a variable is not a literal and is not checked. A limit is a sanity value, not a budget: rendering's budgets are [12-performance](12-performance.md)'s.

```test:document-versions-limits
an axis asking 5,000 ticks is {:limit, :ticks, 1000, 5000} at its ticks; limits: [ticks: 100] tightens it; {:raise, 5_000} admits it; every gallery design passes the defaults
```

### 9.3 No atom from a document {#versions-atoms}

A reader makes no atom from a string a document controls (visualize #779, #780, D-195; macaw_layers 01 §2, §6). Keys are decoded against `keys/0`; a closed vocabulary's member against `atoms/0`; a layer kind's, a model's, an operation's and a generator's name stays a string, matched against its registry by spelling; a category value is the library's atom when a vocabulary has it and its string otherwise. The theme's series and style slots are read through the bound `series_k`, `style_k` up to the default `items` limit.

```test:document-versions-atoms
reading 2,000 documents with fresh key, kind, op, generator and category spellings makes no atom; an unknown key stays its string and is :unknown_key at its spelling
```

## 10. Validation {#document-validation}

### 10.1 The fault and its order {#validation-faults}

`validate/1` answers `:ok` or `{:error, faults}` with **every** fault, each `{path, reason}` (`Macaw.Base.Fault`), ordered by path. The path runs from the design to the value: `[:layers, 1, :channels, "y"]`, `[:styles, "series", :stroke]`, `[:frames, "main", :axes, 0, :scale]`, `[]` for the design. A key the type does not know stays its string. `Macaw.Frame.Document.format/1` words a fault through `Macaw.Base.Fault.format/2` with `root: "design"` and, as `words:`, layers' words for layers' own reasons (`Macaw.Layers.Words`) first, so such a reason reads one way whatever the type, then this type's words for its own reasons; base words the general ones.

For every node, in order: unknown keys; required keys; the type of every present value, recursing; enumerations; references (a scale against the frame's `scales`, a style against `styles` and the palette, a slot against `slots`, a variable against `vars`, a field against the slot or the steps' outputs, a paint against `defs`, a slot of the theme against its slots); then each layer kind's and the model's own checks. A variable is accepted after its declaration is checked; nothing under it is examined.

```test:document-validation-faults
a design with four faults in four nodes answers all four, ordered by path; format/1 words each as "path: words" with the root named design
```

### 10.2 The reasons {#validation-reasons}

The general reasons (macaw_base 01 §3, worded by `Macaw.Base.Fault`), layers' own (macaw_layers 01 §3, worded by `Macaw.Layers.Words`) and `Macaw.Data.Parameter`'s keep their words. This type's own:

| Reason | Meaning |
|---|---|
| `{:undeclared, kind, name}` | a reference of `kind` (`:scale`, `:style`, `:slot`, `:var`, `:field`, `:paint`, `:color`, `:generator`, `:frame`) to a name nothing declares; checked against an empty set when the declaring map is absent |
| `{:unknown, :layer, name}`, `{:unknown, :coordinates, name}` | a kind or model no registry entry has (§5.2, §4.1) |
| `{:cycle, :scale, name}` | scale adoptions that return to themselves (§4.3) |
| `{:weight, key}`, `:both`, `:outside` | a layout weight not positive; a frame giving `box` and `cell`; a cell or span past the grid (§2.1, §4.1) |
| `{:invalid_for, what}` | a channel, option, key, text part or binding the kind, model, step or site does not read |
| `{:ref_kind, wanted, given}` | an id of another kind at a reference (§16.2) |
| `:cycle` | a style that reaches itself (§3.5) |
| `:conflict` | a union name declared differently by two fragments (§8.1) |
| `{:color_map, kind}`, `{:polarity, :range}`, `{:ramp, :kind}` | a range a scale's kind cannot take (§4.3) |
| `{:zone, name, reason}` | a zone the host's time zone database cannot show |
| `{:brush, …}`, `{:zoom, …}` | an interaction its frame cannot invert (§2.8) |
| `{:feeds_domain, scale, n}` | a text layer at a literal position on an inferred domain (§4.3) |
| `{:outside_domain, scale, what}` | a constant, or a typed column, that a declared ordinal color domain can be seen not to hold (D-122) |
| `{:unit, code, reason}`, `{:quantity, quantity, code}` | an axis's measure (§4.4) |
| `{:no_box, key}`, `{:no_unit, key}` | a unit where it has no box, or at an opacity (§3.9) |
| `:negative` | a motion part's duration, delay or iterations below zero |
| `{:arity, :generator, name, n}`, `{:type, :generator}` | a generator call the registry does not define so, or malformed (§3.13) |
| `{:template, reason}` | a text that does not read (§7.4) |
| `{:unresolved, :var, name}`, `{:var_binding, name}` | a variable with no value, or bound to a variable (§7) |
| `{:undeclared_field, slot, field}`, `{:no_schema, slot}`, `{:missing_attribute, slot, field, key}`, `{:schema_type, field, declared, described}` | the contract and the facts (§7.3); a field type its scale does not take is `{:invalid_for, type}` (§7.3) |
| `{:uncovered, field, missing}` | a mapping that does not cover a field's declared values (§7.3) |
| `{:reserved, :event, name}`, `{:same_name, :event}` | an event name the Frame raises itself, or both of a layer's events alike (§5.6) |
| `{:literal_color, value}` | a literal color under the `:roles` profile (§1.6) |
| `{:unsafe, kind}`, `{:url, reason}` | an untrusted string or URL (§10.3) |
| `{:unknown_theme, name}` | a theme name nothing resolves, at compilation (§2.5) |

```test:document-validation-reasons
each reason of the table is produced by a fixture design at the documented path, and format/1 words every one without falling back to inspect/1
```

### 10.3 Untrusted strings and URLs {#validation-untrusted}

A design may come from a tenant or a store, so a string it sends to CSS, SVG or a canvas, and every URL it holds, is untrusted (visualize #660, D-172; macaw_layers 01 §8):

- **A font family** is `Macaw.Layers.Untrusted`'s `:font_family`, **a class** its `:class`, **a keyframes name** its `:identifier`, each refused as `{:unsafe, kind}` at its path, judged on the value.
- **A URL is a `%Macaw.Layers.Url{}`** (the tiles kind's template among them), well formed by construction, and **allowed or not by the host's policy** (`Macaw.Layers.Url.Policy`): `read/2` and `compile/3` take `urls:`, closed when not given, and every refused URL is `{:url, reason}` at its path, never quoting the URL. A tile URL is never fetched by the Frame: tiles go through the host's proxy route ([10-rendering](10-rendering.md)).
- Every string reaching an output is escaped for its context there ([10-rendering](10-rendering.md)).

```test:document-validation-untrusted
a font family holding a brace is {:unsafe, :font_family}, a class with a dot {:unsafe, :class}; a tiles url reads under a policy allowing its host and is {:url, :host} under the empty policy, the fault naming no URL
```

## 11. Forms {#document-forms}

### 11.1 The map and JSON forms {#forms-map-json}

**A design has one value and two representations, made by the kernel's JSON adapter** (macaw_layers 01 §6): `Macaw.Layers.Form.to_map/3` and `from_map/3`, `to_json/3`, `gates/3` and `read/3`, with `Macaw.Frame.Document` as the type. visualize's positional JSON codec (`Visualize.Chart.Codec`), which read each value by its schema position, is not carried over: every value of the map form says what it is (visualize spec/14 §11.3, #980, D-287).

- **Keys** are this type's `keys/0`, read as atoms; any other key stays its string for the validator to name.
- **Name maps** — `slots`, `vars`, `styles`, `defs`, a frame's `scales`, a slot's `types` and `requires`, a theme's maps, a color map's categories, a layer's kind-specific name maps — have string keys whatever they spell (`name_map?/1` through `Macaw.Layers.Fragment.name_map?/2`).
- **Atoms** are `{"$atom": spelling}` read through `atoms/0`; a time is `$time`; a URL `$url`.
- `from_map(to_map(v)) == {:ok, v}` for every design and every fragment of every kind, and `read(to_json(v))` reads it back.

```test:document-forms-map-json
over generated designs and fragments of every kind, Form.from_map(to_map(v)) is {:ok, v} and Form.read(to_json(v)) is {:ok, v}; a name map holding a style named "fill" round-trips as its string
```

### 11.2 The tag table {#forms-tags}

`Macaw.Frame.Document.Tags` (`use Macaw.Layers.Tags`) lists every tag the type writes; the kernel's `$atom`, `$time`, `$version` and `$url` are live in it, and the fragment machinery's `$var`, `$id` and `$use` (macaw_layers 02 §9). The type's own, read by `decode_value/2` and written by `encode_value/1`:

| Value | Map form |
|---|---|
| `{:field, "sha"}` | `{"$field": "sha"}` |
| `%Macaw.Frame.Fact{}` | `{"$fact": ["primary", "latency", "unit"]}` |
| `{:generate, "tenant_style", args}` | `{"$generate": ["tenant_style", [arg, …]]}` |
| `{:series, 3}` | `{"$series": 3}` |
| `{:scale, :min}` | `{"$scale": "min"}` |
| `{:paint, "fade"}` | `{"$paint": "fade"}` |
| `{:color, "red"}`, each transform, `{:blend, [c, …]}`, `{:contrast, c}`, `{:shade, c, n}` | the theme's color tags (macaw_layers 04 §5): `$color`, `$lighten`, `$darken`, `$alpha`, `$intensity`, `$saturate`, `$blend`, `$contrast`, `$shade` |
| `%Macaw.Layers.Color{}` | `{"$rgb": …}` |
| `{:ramp, "status", 0.5}`, `{:ramp, "status"}` | `{"$ramp": ["status", 0.5]}`, `{"$ramp": "status"}` |
| a map of colors | `{"$pairs": [[k, v], …]}` |
| `{12, :pt}` | `{"$unit": [12, "pt"]}` |
| `{:axis, "y"}`, `{:frame, :top_left}`, `{:data, [x, y]}` | `$axis`, `$frame`, `$data` |
| `{:per_px, 0.5}` | `{"$per_px": 0.5}` |
| `{:frame, "year", "y"}`, an adopted scale | `{"$adopted": ["year", "y"]}` |
| `{:keys, ["pop", "rock"]}` | `{"$keys": ["pop", "rock"]}` |
| `{:state, "agg"}` at a use site | `{"$state": "agg"}` |
| `%{ring: 0.2}`, a ring range ([03-coordinates](03-coordinates.md#coords-polar-ring)) | `{"$ring": 0.2}` |
| a theme slot outside `atoms/0` | `{"$slot": "series_200"}` |

An unknown tag is `{:unknown_tag, tag}` at its object's path, never read as data; a data key starting with `$` is escaped. A spelling in a payload is looked up in a closed table (units, ramps, frame points, fact keys, kinds), never made an atom.

```test:document-forms-tags
each value of the table writes its tag and reads back equal; an unknown $feild object is {:unknown_tag, "$feild"} at its path; a data map key "$price" round-trips escaped
```

### 11.3 Text forms {#forms-text}

**A text form is an additional form of the type** (frame proposal §6, §11): a notation a person types, mermaid-like, read into a fragment of the frame document type and judged as any value is. A text form never defines a second document type: what it reads is a design, a composite or a fragment of a kind of §16.1, and from there everything in this file applies.

A text form is a module implementing `Macaw.Frame.TextForm`:

| Callback | Contract |
|---|---|
| `name() :: String.t()` | the form's name, unique in a registry (`"flowchart"`, `"sequence"`), the first word of a document written in it |
| `parse(text :: String.t(), opts) :: {:ok, fragment, source_map} \| {:error, [positioned_fault]}` | the text read into a fragment, and where each path of it was written |
| `print(fragment) :: {:ok, String.t()} \| :error` *(optional)* | the fragment written back in the form, where it can be |
| `vocabulary() :: %{keywords: [String.t()]}` *(optional)* | the words the form reserves, for an editor's completion |

- **The registry is explicit and default closed**, built from the packages a host lists (`Macaw.Frame.TextForm.registry/1`), as layer kinds are; a name two forms claim is a fault of the registry.
- **A source map** is `%{path => {line, column, length}}`: for every path of the fragment the parser wrote, where in the text it came from, lines and columns from 1, columns in grapheme clusters.
- **A positioned fault** is a kernel fault `{[:text, line, column], reason}`: its path names the position, so the one formatter words it (`Macaw.Frame.TextForm.format/1` spells it `line 3, column 5: …`). A syntax fault is the parser's reason at the position it found it.
- **`Macaw.Frame.TextForm.read(text, registry, opts)`** reads a text: the form named by its first word (`{[:text, 1, 1], {:unknown, :text_form, name}}` when none is registered), the kernel's `bytes` limit on the text first, `parse/2`, then `check/2` of the fragment with the reader's options. **Every fault of the value is re-rooted at its position**: a validator fault at `path` becomes `{[:text, line, column], {:at, path, reason}}`, the position the source map gives for `path` or its nearest ancestor, and the document's first line where none is mapped. It answers `{:ok, fragment}` or every fault, ordered by position.
- **Never a raise, never an atom.** A parser answers faults for any text, and makes no atom from it: kinds, models and ops it names are strings.
- **A round trip where it can be.** For a form with `print/1`, `parse(print(f))` reads back a fragment equal to `f` for every fragment `print/1` answers `{:ok, _}` for.

The first cut specifies the contract; the forms themselves (flowchart, sequence, state, class and ER, Gantt, timeline) come with the second cut's diagram kinds ([13-catalogs](13-catalogs.md)), each read into a composite of a layout model, node, edge and label layers.

```test:document-forms-text
a registered test form reads a text into a fragment and its source map; a syntax error is {[:text, line, column], reason}; a validator fault of the read fragment is re-rooted at the line and column its path was written at; an unregistered first word is {:unknown, :text_form, name}; over generated texts read/3 answers a value and makes no atom
```

## 12. Compilation {#document-compilation}

### 12.1 Once per document change, never per tick {#compile-once}

`Macaw.Frame.Document.compile/3` compiles a design the way HEEx compiles a template: everything that does not depend on the data is decided once, and a delivery, a resize or a tick pays none of it (visualize spec/14 §12.1, D-66; frame proposal §3, §9). It is what the Frame's `init/2` calls ([01-components](01-components.md)), and its result is the Frame's contained value's core.

```elixir
@spec compile(design :: map(), Macaw.Component.Context.t(), keyword()) ::
        {:ok, Macaw.Frame.Compiled.t()} | {:error, [Macaw.Base.Fault.t()]}
```

Options: `vars:` (the values of the design's variables, bound ones at their current state value), `fetch:` (a store's fetch, for a composite's references), `registry:` (the layer kinds, models, operations, text forms and presets; for a Frame, the registry its module fixes, [01-components](01-components.md) §2.3), `generators:`, `urls:`, `profile:`, `limits:`, `ceiling:` (the point count above which a layer leaves SVG, `1000`), `motion:` (`:full` or `:reduce`).

**The steps**, each reporting every fault it finds and stopping the steps after it, so a binding fault is never mixed with a validator fault:

1. **Flatten.** A composite is flattened through `fetch:` (macaw_layers 02 §8.1), every site placed by its kind and every id inlined; a missing reference is reported in `missing` and masks what it would have given. A cycle is `{:cycle, chain}` at `[]`.
2. **Resolve variables.** Every variable is replaced by its value from `vars:`, else its default; `{:unresolved, :var, name}` and `{:var_binding, name}` as §7. The paths each bound variable stood at are kept, for `bound/3` (§12.4).
3. **Resolve facts.** Each slot's contract is checked against its schema in the context and every fact replaced (§7.3); declared colors are written into their ranges.
4. **Validate the whole.** `validate/1` over the resolved design, with the layer-kind and model registries, the generator registry, the URL policy and the profile: every fault of §10.
5. **Resolve the theme.** The context's theme, masked by nothing on a page; the design's over it standalone (§2.5); the palette names and colors checked against it.
6. **Resolve layer kinds and the model.** Each layer's kind module and the frame's model module from the registry, each layer's channels mapped to the scale names they read through the model's table and the layer's `scales` renames, each layer's steps checked by `Macaw.Data.Operations.validate/3` with the frame's needs.
7. **Resolve styles.** Every site's stack flattened through `extends`, the palette and the defaults to one resolved node per site and kind (§3.5–§3.8), with its per-datum entries (field and generator) kept as a lookup to run per row. Paints written in place and effects are collected for the frame's definitions; motion parts into the generated stylesheet ([10-rendering](10-rendering.md)).
8. **Set up the scales.** Each scale's node realized as far as the data allows: a scale with a fixed domain is built once; one that infers is marked with the channels it infers from. The coverage check (§7.3) runs once the theme is known.
9. **Plan regions and targets.** The static and dynamic regions and each layer's target rule ([10-rendering](10-rendering.md)), and the declarations the Frame reads (§12.2).

```test:document-compile-once
compiling a design then delivering 1,000 deliveries, 20 resizes and 1,000 ticks runs flatten, variable resolution, validation, kind resolution and style resolution once each; a tick's reductions do not grow with the design's number of styles or palette names
```

```test:document-compile-steps
a design with an unresolved variable and a validator fault reports only the unresolved variable; fixed, it reports the validator fault; a composite with a missing reference compiles and reports the reference in missing
```

### 12.2 What it produces {#compile-result}

`%Macaw.Frame.Compiled{}` is a value with no closure in it: equal inputs give equal values, so it can be held by any host and compared.

| Field | What it holds |
|---|---|
| `design` | the concrete design: flattened, variables and facts resolved, canonical, validated |
| `bound` | each bound variable's name and the paths it stood at |
| `theme` | the `%Macaw.Layers.Theme{}` it draws in |
| `model` | the coordinate model's module and its compiled state ([03-coordinates](03-coordinates.md)) |
| `layers` | per layer, in design order: its kind module, its compiled channels and scale names, its checked steps, its resolved style per site with its per-datum entries, its label and tooltip compiled, its render override and its budget hint |
| `scales` | each scale's node and, for a fixed scale, the realized scale; for an inferring one, the channels it reads |
| `styles` | the resolved site styles, the paints and effects collected, the motion classes |
| `regions` | the static and dynamic regions in drawing order, each with its reason ([10-rendering](10-rendering.md)) |
| `declarations` | what the Frame declares: its slots' requirements, `writes`, `local` keys, `events`, `announces`, `stylesheets`, `proxy_routes` (§12.3) |
| `contract` | each slot's contract (§7.3) |
| `versions` | the schema version each slot was compiled against |
| `faults` | what applied nothing at render (a generator's wrong-typed result, a legend omitted for room), by path, replaced at each realization |
| `options` | `ceiling`, `motion`, the registries' digests |

What depends on the size — the plot area, the ranges, the derived tick counts and formats, the legend's fit and margin, the static furniture drawn — is computed by `Macaw.Frame.Compiled.size/2` at the context's size and again at each `size/2` transition; it is never part of compilation. What depends on the data — inferred domains, layer geometry, the summary's extremes — is each realization's ([05-data-and-state](05-data-and-state.md)).

```test:document-compile-result
compile/3 answers a %Compiled{} with no function in it, equal for equal inputs; resizing changes the plot and the derived tick counts and leaves design, layers, styles and declarations untouched
```

### 12.3 Declarations from the design {#compile-declarations}

The Frame's configured declarations ([macaw_component 01 §1.2](https://github.com/dcoai/macaw_component/blob/main/spec/01-contract.md)) follow from its design, with every bindable variable at its default, so a binding never changes a page's shape. `Macaw.Frame.Document.declarations/2` (`declarations(design, registry)`) answers them without a context, as `declarations/1` must be pure:

| Declaration | From the design |
|---|---|
| `slots` | each slot of §2.3: each field a role, its type from `types` (else every type), `identity` and `window` from `requires`, `optional` and `many` from the slot |
| `writes` | `"window"` with a brush or a zoom, and with a pan once `window` takes a box; `"selection"` with `pick` (§2.8) |
| `local` | none without the cell's `sync` setting; with group `g`, `"g"` and `"g.item"` unless `hover: false`, `"g.brush"` with a brush, `"g.view"` with a pan ([01-components](01-components.md) §5.2); the design gives the shape, the setting the name |
| `events` | `"pick"` with `pick`; `"brush"` with a brush and `"zoom"` with a zoom, `"reset"` with either; `"view"` with a pan; then every layer's `event` and `context_event`, in document order, each once ([01-components](01-components.md) §2.2 is authoritative) |
| `announces` | `"point"`, the keyboard's readout (11 §6) |
| `stylesheets` | the generated stylesheet of the motion and state classes its styles name |
| `proxy_routes` | each layer kind's routes (the tiles kind's) |
| `isolation` | `:contained` for a Frame, `:pure` for a Sparkline ([01-components](01-components.md)) |

```test:document-compile-declarations
a design with brush: :x, one layer event and a tiles layer declares writes window, local hover and brush, the layer's event, the tiles proxy route and announces point; changing a bindable variable's value changes no declaration
```

### 12.4 What each transition recompiles {#compile-transitions}

| Change | What runs |
|---|---|
| the design, or a literal variable's value, in the settings | `compile/3` again (a document change) |
| a bound variable's state value (`bound/3`) | the compiled design re-resolved at the variable's paths only, each new value validated where it stands; what reads those paths (a style, a scale, a step) is re-derived; nothing is flattened, read or re-validated elsewhere |
| a delivery naming another schema version than the slot was compiled against | step 3 onward for that slot's facts, then the regions they reach |
| the context's theme | steps 5, 7 and 9 |
| the size (`size/2`) | the size-dependent part of §12.2; no compilation |
| a delivery, a tick, a pointer intent | no compilation: a realization over the compiled value ([05-data-and-state](05-data-and-state.md)) |

Compilation's cost and a `bound/3`'s are held to bounds in reductions, with ms beside them, by [12-performance](12-performance.md)'s gates.

```test:document-compile-transitions
a bound variable that stands in a style restyles without re-flattening or re-validating the design; a delivery naming a new schema version re-resolves that slot's facts; a resize recompiles nothing
```

## 13. Functions {#document-functions}

### 13.1 `Macaw.Frame.Document` {#functions-document}

```elixir
@type design :: map()
@type fragment :: map()
@type fault :: Macaw.Base.Fault.t()

@spec read(String.t() | map(), keyword()) :: {:ok, design} | {:error, [fault]}
@spec check(term(), keyword()) :: {:ok, design} | {:error, [fault]}
@spec validate(term()) :: :ok | {:error, [fault]}
@spec compile(design, Macaw.Component.Context.t(), keyword()) :: {:ok, Macaw.Frame.Compiled.t()} | {:error, [fault]}
@spec declarations(design, registry :: term()) :: {:ok, keyword()} | {:error, [fault]}
@spec compose(fragment, fragment) :: {:ok, fragment} | {:error, [fault]}
@spec stack([fragment | {term(), fragment}]) :: fragment
@spec flatten(fragment, fetch :: (term() -> {:ok, fragment} | :error)) ::
        {:ok, design, %{missing: list(), keyless: list()}} | {:error, {:cycle, list()}}
@spec explain([fragment | {term(), fragment}]) :: [map()]
@spec free_vars(fragment | [fragment]) :: [map()]
@spec contract(design) :: %{String.t() => %{String.t() => [atom()]}}
@spec check_types(map(), %{String.t() => Macaw.Data.Schema.t() | map()}) :: :ok | {:error, [fault]}
@spec var(String.t() | atom()) :: Macaw.Layers.Var.t()
@spec fact(String.t() | atom(), String.t() | atom(), atom()) :: Macaw.Frame.Fact.t()
@spec format(fault) :: String.t()
```

| Function | Contract |
|---|---|
| `read/2` | a design's JSON text or map form through the gates and judged (`Macaw.Layers.Form.read/3` with this type), then canonical: `limits:`, `urls:`, `profile:`, `vocabulary:`, `registry:`, `generators:` |
| `check/2` | a value built in Elixir canonicalized and judged, with the same options but `limits:` |
| `validate/1` | the type's `validate/1`: every fault by path |
| `compile/3` | §12 |
| `declarations/2` | §12.3 |
| `compose/2`, `stack/1` | `Macaw.Layers.Fragment.compose/3` and `stack/2` with this type (§8) |
| `flatten/2` | `Macaw.Layers.Composite.flatten/3` with this type (§16.4) |
| `explain/1`, `free_vars/1` | §15 |
| `contract/1`, `check_types/2` | §7.3 |
| `var/1`, `fact/3` | the terms of §7.1, §7.3 |
| `format/1` | one fault as a line, the root named `design` |

`to_map/1`, `to_json/1` and the forms are `Macaw.Layers.Form`'s, called with this type; the type adds no encoder of its own.

```test:document-functions-document
read/2 of to_json/1 of a design is {:ok, design}; check/2 of a malformed value answers faults; every function of the table answers its documented shape for a fixture and never raises on generated input
```

### 13.2 `Macaw.Frame.Document.Schema` {#functions-schema}

| Function | Contract |
|---|---|
| `kinds/0` | every node kind, `:design` first |
| `describe/1` | a kind's key specs in table order: `%{key, type, facet, default, required, merge, range}`; `range` a `{min, max, step}` for a control, never a bound the validator enforces |
| `key/2` | one key spec, or `nil` |
| `keys/2` | a kind's keys of a facet |
| `default/2` | a key's default, `nil` when none or required |
| `style_sites/0` | every `{kind, key}` whose type is a style stack, derived from the tables and the registered kinds |
| `column_types/0` | the six data-model types |

The tables are constants built at compile time (visualize #704, D-184); a registered kind's key specs are read from the kind, never copied into them.

```test:document-functions-schema
describe/1 answers every kind's specs in table order with the documented fields, and key/2 is a table lookup that builds no table per call
```

### 13.3 `Macaw.Frame.Style` {#functions-style}

| Function | Contract |
|---|---|
| `resolve/3` | `resolve(node, theme, mode)`: `{:ok, element_style}`, the node projected and every theme name resolved in `mode`; a field binding kept for `bind/4` |
| `bind/4` | `bind(style, datum, scales, mode)`: the element style with every binding read from the datum, a color through the color scale, a missing color `:none` |
| `merge/2` | the merge rule of §3.5 |
| `normalize/1` | a style node in its parts |
| `project/1` | a node's parts as the flat element keys |
| `drawn/2` | a resolved style without the parts a layer kind does not draw |
| `with_state/2` | a stack with a view-state entry laid at its layer |
| `explain/2` | §15.3 |

```test:document-functions-style
resolve/3 of a node holding a variable answers a fault, never a raise; merge/2 is the §3.5 rule over generated part pairs; drawn/2 removes the fill of a line kind's style
```

## 14. Presets as registered fragments {#document-presets}

visualize's presets are LiveView function components, each a preset design plus an assign mapping (visualize spec/14 §15, D-64). **A preset here is a registered fragment** (frame proposal §6): a stored composite or design fragment with variables, found by name, placed as any fragment is. Nothing is a function component.

A preset is a module implementing `Macaw.Frame.Preset`:

| Callback | Contract |
|---|---|
| `name() :: String.t()` | the preset's name, unique in a registry (`"line_chart"`) |
| `fragment() :: fragment` | the fragment: a composite, or a design, with its variables declared as parameters (§2.4) and its slots (§2.3) |
| `doc() :: String.t()` | what it draws, for a person and a catalog |

- **The registry is explicit and default closed** (`Macaw.Frame.Preset.registry/1`), built from the packages a host lists; a name two presets claim is a fault of the registry.
- **A preset is used by its fragment**: `Macaw.Frame.Preset.fetch(registry, name)` answers `{:ok, fragment}` or `:error`. A host stacks it under a design's own layers (`stack([preset, overrides])`), binds its variables at a site (`Use.over/3` with `vars:`), or copies it into its store, where it becomes a library entry with an id like any other. A preset is never referenced by name from inside a document: an id is the store's (§16.2). A preset's fragment is checked with its kind's per-kind validity when the registry is built, every fault reported under the preset's name.
- **The assign mapping is replaced by a slot binding and variables.** What a component's accessors computed per row (`x.(d)`, `value.(d)`) is a placement's binding of roles to fields; what its assigns chose (sizes, margins, colors, curve, padding) is the preset's variables. A choice that depended on the first datum (a line chart's time or numeric `x`) is a variable the placement gives, or a fact the slot's schema answers (`fact(slot, "x", :type)`).
- visualize's ten presets become ten registered presets with the names and variables of this table; their designs are the catalog's ([13-catalogs](13-catalogs.md)):

| Preset | Slot roles | Variables (each with its default) |
|---|---|---|
| `line_chart` | `x`, `y` | `x_kind`, `stroke`, `stroke_width`, `curve`, `show_points`, `x_label`, `y_label`, `margin` |
| `bar_chart` | `x`, `y` | `fill`, `padding`, `margin` |
| `horizontal_bar_chart` | `x`, `y` | `fill`, `padding`, `margin` |
| `pie_chart` | `value`, `label` | `colors`, `inner_radius`, `outer_radius`, `pad_angle`, `show_labels` |
| `scatter_plot` | `x`, `y`, `r` | `fill`, `opacity`, `margin` |
| `area_chart` | `x`, `y` | `x_kind`, `fill`, `fill_opacity`, `stroke`, `stroke_width`, `curve`, `margin` |
| `stacked_bar_chart` | `x`, the stacked keys (a `many` role) | `colors`, `padding`, `margin` |
| `tree_diagram` | `id`, `parent`, `label` | `orientation`, `node_radius`, `node_fill`, `node_stroke`, `link_stroke`, `margin` |
| `treemap_chart` | `id`, `parent`, `label`, `value` | `colors`, `padding`, `tile` |
| `sunburst_chart` | `id`, `parent`, `label`, `value` | `colors` |

```test:document-presets-rule
every registered preset's fragment passes per-kind validity; fetch/2 of "bar_chart" placed at a site with vars %{"fill" => {:color, "info"}} compiles to bars in the info color; a preset name two packages claim is a registry fault
```

## 15. Inspecting a stack {#document-explain}

Three readings of a stack, none of which renders or validates (visualize spec/14 §17, D-83, D-84, D-172).

### 15.1 Provenance: `explain/1` {#explain-provenance}

`Macaw.Frame.Document.explain/1` is `Macaw.Layers.Fragment.explain/2` with this type: for the layers of a stack, one entry per leaf of the stacked result — `path`, `value`, the `layer` that set it (its name or position) and the layers it `overrode` at that path, lowest first. It recomputes the stack from the layers by the same merge, so it cannot drift from `stack/1`. A normalized part's leaf is reported with the layer that set it.

```test:document-explain-provenance
explain of a house look, a shared frame and a placement's overrides gives each leaf the layer that set it and the layers it overrode, and its values are exactly stack/1's result
```

### 15.2 The variables still open: `free_vars/1` {#explain-free-vars}

`Macaw.Frame.Document.free_vars/1` is `Macaw.Layers.Var.free/2` with this type, each entry completed from the stacked `vars` declarations: `name`, the variable's **parameter declaration** (§2.4), `required` (no default), and its `uses`, each `path`, `expects` (the schema's type at the path, which a form chooses a control by) and `layer`. It lists exactly the variables compilation will demand, and is what a placement's settings form is built from ([01-components](01-components.md)).

```test:document-explain-free-vars
free_vars lists a variable once with its declaration, required true without a default, and each use's path, expected type and layer; a higher literal over a lower variable removes that use
```

### 15.3 Where an element's look came from: `explain/2` {#explain-element}

`Macaw.Frame.Style.explain(compiled, at: path, datum: datum, state: state)` explains one element's style: `at` the path of the layer, layer label, label, axis or legend; `datum` the row a field or generator entry reads; `state` a view state laid at its layer. It answers `%{at, kind, state, parts}`, for each part the resolved `value`, whether the kind `drawn` it, and its `chain` of contributions lowest first, each `%{layer, container, style, via, field, value, set, generators}` with the layers of §3.7 (`:theme`, `:defaults`, `:kind`, `:layer`, `:palette`, `:style`, `:field`, `:generator`, `:state`, `:inline`, `:local`). A generator is called as the Frame calls it, and a result that applied nothing is `{:fault, reason}` in its chain.

```test:document-explain-element
explain/2 of a bar whose fill came from a field-named style over a design style shows the theme root, the design style and the field entry in order, with the datum's reading; a part the kind does not draw is explained with drawn false
```

## 16. Typed fragments {#document-fragments}

### 16.1 Kinds and wrappers {#fragments-kinds}

A fragment's kind is derived, never stored (macaw_layers 02 §6.1; visualize spec/14 §19.2, §19.8): walk down while the fragment sets one key. `kinds/0`:

| Kind | Singular wrapper | Lands at (§16.4) |
|---|---|---|
| `:design` | — (the root) | the whole design |
| `:composite` | `composite` | flattened first, then each of its sites |
| `:frame` | — (`%{frames: %{name => node}}`, one entry) | `frames[name]`, merged as a node |
| `:layer` | `layer` | appended to `layers` |
| `:label` | `label` | appended to `labels` |
| `:axis` | `axis` | appended to the frame's `axes` |
| `:scale` | `scale` | the frame's `scales[key]` |
| `:style` | `style` | `styles[key]` |
| `:paint` | `paint` | `defs[key]` |
| `:slot` | `slot` | `slots[key]` |
| `:var` | `var` | `vars[key]` |
| `:theme` | `theme` | `theme` |
| `:meta`, `:interaction`, `:defaults`, `:budget` | their key | the design key of that name |

A fragment that branches at the top derives to no kind and is refused by a store. **Per-kind validity** is the validator restricted to a kind: a fragment of a kind validated alone needs no key and looks up no reference (`Macaw.Frame.Document.validate(fragment, kind)`).

```test:document-fragments-kinds
%{style: node} is :style, %{layer: node} :layer, %{composite: %{uses: []}} :composite, a whole design :design, and %{theme: t, styles: s} no kind; validate/2 of a style fragment with a reference to an undeclared style passes
```

### 16.2 Three tiers of identity, and ids {#fragments-ids}

A thing sits in the lowest tier that serves it (visualize §19.1): **inline** at its site, as values; a **local key** declared once in a document and referenced by its name; a **library entry** in a store, referenced by an id `{kind, n}` the store issued (macaw_layers 03 §2). An id stands at a `{:ref, kind}` position beside a local key: the validator accepts it by its tag and refuses one of the wrong kind before resolution, `{:ref_kind, wanted, given}`. An id the store no longer holds is transparent: a mask at its site, reported, never a failed render. A name is never an identity: an entry's name and group are attributes.

```test:document-fragments-ids
an id {:style, 3} at a layer's style validates and {:scale, 4} there is {:ref_kind, :style, :scale}; a deleted entry's id masks at its site and is reported in missing
```

### 16.3 The store {#fragments-store}

The store, its ids, bundles and import as a relocation are macaw_layers 03's. A bundle of frame fragments carries each entry in this type's map form and migrates each by this type's line; `Macaw.Frame.Document` is registered with a store as the type of the kinds of §16.1.

```test:document-fragments-store
a bundle exported with a composite and its referenced style and scale imports into a second memory store with every id relocated and the composite flattening to the same design
```

### 16.4 Composites and placement {#fragments-composites}

A composite (macaw_layers 02 §8) holds `uses`, `vars`, and this type's own key `defaults`. Flattening places each site's contribution by its kind as §16.1's last column says, a name-keyed kind under the site's `key` (`:keyless` without one, reported). A composite's `defaults` are written under what each site places (`scope/3`), so a composite is how a layer or a group of layers says "every stroke in here is 2 wide". A **keyed whole-design contribution** — a saved design placed under a key — lands its frames as that key (one frame as `frames[key]`, several as `frames["<key>_<name>"]`), its layers and labels retargeted to them and its adoptions following, and its layers' and labels' ids prefixed by the key (`gauge_needle`), so two copies of one saved design never merge (visualize #384). Every id inside the placed design is resolved through the fetch by `inline/2`: a style inlined, a scale or slot declared under a synthesized key (D-103).

```test:document-fragments-composites
a composite of a frame site, two layer sites and a keyed style site flattens to a design with the frame, both layers and styles[key]; a keyless style site is reported; a composite's defaults reach both layers; two copies of one design placed under keys a and b keep both sets of layers
```

## 17. The theme mode {#document-theme-mode}

visualize's theme mode is its builder's editor for a stored theme (visualize spec/14 §20, #534, #563, D-139). The editor is out of scope (frame proposal §14); **its frame side is in scope**: what an editor of any kind (macaw_edit later, a host's own) needs from `macaw_frame` to show what a theme does to a Frame.

- **A theme is a document of its own**, `Macaw.Layers.Theme.Document` (macaw_layers 04 §5), read and written with the frame's extension given (§3.3) so a theme's frame palette entries read back. This type adds no theme document.
- **`Macaw.Frame.ThemeSheet.samples/0`** is the fixed set a theme is judged on, each `%{id, title, design, rows}`: *series* (eight lines in the categorical series over axes), *status* (five bars in the five roles), *thermal* (cells on a sequential scale over the thermal ramp), *diverging* (bars either side of zero over the diverging ramp), *axes, grid and text* (a titled line chart with both axes, a grid and an axis label), and a *chrome* card of every series color and the furniture colors as swatches.
- **`Macaw.Frame.ThemeSheet.render(theme, opts)`** draws every sample under the theme in `:literal` mode, so no page stylesheet re-points a slot under it, each with its frame's background, as `{:ok, [%{id, title, svg}]}`. A theme that breaks a contract still draws (built unchecked by `Macaw.Layers.Theme`); a ramp that cannot be drawn at all draws as the default theme's, and the contract's faults are answered beside the drawings.
- **`vision:`** (`:normal`, `:deuteranopia`, `:protanopia`, `:tritanopia`) draws every sample as the deficiency sees it, through `Macaw.Layers.Color.Vision` (Machado, Oliveira and Fernandes 2009 at severity 1.0); since the sheet is literal, every color drawn is simulated.
- **`designs:`** adds a host's designs to the sheet, each compiled under the theme with its own rows; one that does not compile answers its faults in its card.

```test:document-theme-mode-rule
render/2 of the default theme draws the five samples and the chrome card in literal colors; a theme whose status ramp breaks its contract still draws and answers {:contract, message}; vision: :deuteranopia recolors every drawn color
```

## Decisions made in this file {#document-decisions}

- **A design keeps visualize's `frames` map, layout grid and adoption** (one visual of several plots, as 01 and 03 assume); the design-level grid's node kind is `:grid` so it does not collide with a frame's `layout` model node. Two Frame components never share a scale; they share a domain only through a variable bound to one state source.
- **`sources` is renamed `slots`,** to match the component contract, and a slot loses visualize's `default` pool name: a placement binds every slot explicitly. A slot gains `optional` and `many`, so it can say everything a component slot requires.
- **The value carries no `version` key;** the version is the kernel's `"$version"` stamp only. The type's line starts at 1, and visualize's migrations are not carried.
- **A variable declaration is a `Macaw.Data.Parameter` declaration without `bindable`** (type, default, values, legal_for, doc): every variable is bindable at its use site as `"vars.<name>"` when it has a default, and a `:term` variable takes literals only.
- **Layer kind and model names are strings** matched against explicit, default-closed registries; the first cut's kinds and models take bare names and a package's take its prefix in the component-name grammar.
- **A layer's data is a slot and a list of steps through one operations registry**: macaw_data's table operations and macaw_frame's spatial transforms (`needs: [:frame]`) share `Macaw.Data.Operations`' registry and validation.
- **`interaction` declares gestures, not groups:** `frame`, `brush`, `zoom`, `pan`, `pick` and `hover`. visualize's `sync` is gone: hover and an in-progress brush are `:local` keys, and which Frames share them is the page's.
- **The default color profile is `:roles`;** `:open` is a reader's option for standalone use.
- **A parameter that decides structure is a choice or a `show` key, resolved with the variables** (§7.5): no conditional nodes and no code in a fragment, so a catalog fragment's free variables are exactly its parameters.
- **Motion is a generated stylesheet,** never a `<style>` element in the drawing.
- **What visualize raised at realization, and can be judged from the design, is a fault of validation or compilation:** a ramp on a quantize or position scale (`{:ramp, :kind}`), an unknown theme (`{:unknown_theme, name}`), a pct marker size with no band (`{:no_box, :size}`).
- **Text forms read into fragments of this type,** with positioned faults as kernel faults at `[:text, line, column]` and a validator fault re-rooted as `{:at, path, reason}` at its source position.
- **Presets are a `Macaw.Frame.Preset` behavior with a registry,** fetched by name and stacked, bound at a site or copied into a store, never referenced by name from inside a document; an assign mapping becomes a slot binding and variables.
- **The theme mode's frame side is `Macaw.Frame.ThemeSheet`:** the fixed samples drawn literally under a theme, with color-vision simulation; the editor stays out of scope.
- **The Frame's reserved event names** follow [01-components](01-components.md) and [03-coordinates](03-coordinates.md): `"brush"`, `"zoom"`, `"reset"`, `"pick"`, `"view"`, `"locate"`, refused as `{:reserved, :event, name}`.
