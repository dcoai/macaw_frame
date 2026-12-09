# 01 — Components {#frame-components}

`macaw_frame` ships three components, each an implementation of `macaw_component`'s contract (macaw_component spec/01): the **Frame**, one visual, which every chart, map and diagram is (one component drawing one frame document, whose frames, usually one, sometimes a focus plot and its context, share one summary and one keyboard reach); the **Sparkline**, a Frame with no furniture for a table cell, a stat or a line of prose; and the **Legend**, one legend shared by several Frames. This file is their contract: their parameters and declarations, the Frame's contained value and its transitions, how each renders, and how a Frame takes part in a surface. The document a Frame draws is 02's, its coordinate models 03's, its layers 04's, its data and state 05's, its drawing 10's and its accessible text 11's.

| Module | What it is | From visualize |
|---|---|---|
| `Macaw.Frame` | the Frame: `use Macaw.Component`, its parameters, configured declarations, budget, order, transitions and render (§1–§5) | `Visualize.Visual`, `Visualize.Components.Chart` |
| `Macaw.Frame.Value` | the Frame's contained value and its transitions as pure functions (§3) | `Visualize.Visual` |
| `Macaw.Frame.Declarations` | the configured declarations derived from a compiled frame document (§2.2) | `Visualize.Observation` (`declared/2`), `Visualize.Event` (`declared/1`) |
| `Macaw.Frame.Events` | building the Frame's events and their element, identity and value (§5.3) | `Visualize.Event` |
| `Macaw.Frame.Local` | the Frame's `:local` keys and its adapter for their values on the client bus (§5.2) | `Visualize.Hooks.Sync` |
| `Macaw.Frame.Drawn` | the Frame's own drawn state and how a state other than `live` is drawn over or in place of the drawing (§4.3) | `Visualize.Board.State`, `Visualize.Board.Draw` |
| `Macaw.Frame.Sparkline` | the Sparkline (§6) | new |
| `Macaw.Frame.Legend` | the shared Legend, second cut (§7) | new; its entries are drawn as `Visualize.Chart.Frame.Legend` draws a frame's |
| `Macaw.Frame.Fixtures` | the fixture sets the components run `macaw_component`'s kit over (§10) | new |

## 1. The components {#components-list}

| Component | Name | Kind | Isolation | What it is |
|---|---|---|---|---|
| **Frame** | `"macaw.frame"` | `:content` | `:contained` | one visual: the frames of one frame document (02 §4), each a coordinate model with its layers, axes and legend, placed by the design's layout grid, under one text summary and one keyboard reach |
| **Sparkline** | `"macaw.sparkline"` | `:content` | `:pure` | a minimal Frame with no furniture, rendered as phrasing content |
| **Legend** | `"macaw.legend"` | `:content` | `:pure` | a shared legend for several Frames (second cut) |

- **Each module uses `Macaw.Component`** with its name and its kinds, and declares its client hooks and static assets there (`hooks:`, `assets:`, macaw_component spec/01 §1.8): the Frame's hooks are 10's; the Sparkline and the Legend declare none.
- **Every one is of kind `:content`**, which carries the rendering rules every component does and no rule of its own (macaw_component spec/02 §4). "Block" and "inline" are what each renders, not a kind: the Frame and the Legend render flow content (a `<div>`), the Sparkline phrasing content (a `<span>`), so a prose surface flows it within a line.
- **Names are the package's,** dotted lower-case words prefixed with `macaw` (macaw_component spec/01 §1). A host that enables another package of layer kinds uses a Frame built with that package's kinds (§2.3), under a name of its own.

```test:components-use
each of the three modules is a component: component?/1 holds, info/1 answers its name, [:content] and its hooks and assets; the Frame's isolation is :contained and the Sparkline's and Legend's :pure; the Frame exports init/2, delivery/3, size/2, bound/3, tick_interval/1 and tick/2
```

## 2. The Frame's parameters and declarations {#components-frame-declares}

### 2.1 Parameters {#components-frame-parameters}

**`Macaw.Frame.parameters/0` is static** (macaw_component spec/01 §1.1): it takes no settings, so it cannot list a document's own variables, which §5.4 reaches another way.

| Name | Type | Default | Bindable | Meaning |
|---|---|---|---|---|
| `design` | `{:document, Macaw.Frame.Document}` | required | no | the frame document the Frame draws (02), flattened: an inline document or a composite flattened at deployment (macaw_layers spec/02 §8), never a reference a store must resolve |
| `title` | `:text` | `nil` | yes | the drawing's accessible name, over the document's own (11); `nil` keeps the document's |
| `description` | `:text` | `nil` | yes | the drawing's accessible description, over the summary's first sentence (11) |
| `backend` | `:category`, values `"auto"`, `"svg"`, `"canvas"` | `"auto"` | no | the live render target: `"auto"` lets each layer's budget pick (10); `"svg"` never draws a canvas; `"canvas"` draws every data layer that can be drawn on one on a canvas in live mode. Every other mode draws SVG whatever it says (§4.2) |
| `sync` | `:text` | `nil` | no | the group whose `:local` keys the Frame shares on the client bus (§5.2); `nil` shares none. A frame document names no group (02): which Frames share a hover is the page's to say |
| `view` | `:term` | `nil` | yes | a geographic frame's moved view (03 §8.4): the box `%{west, south, east, north}` in degrees (or the `"view"` event's value, `%{box: box}`, as it is), string or atom keys; every geographic frame shows it in place of its fit, and its tiles are covered again for it. `nil` is the fit. A value of another shape is `{:type, :box}` at `["settings", "view"]` (macaw_frame#163) |

- **`design` is not bindable** because declarations read it: the slots, events and writes a Frame declares follow from its document (§2.2), and a binding may never change a page's shape after validation (macaw_component spec/01 §1.1).
- **`backend` and `sync` are not bindable** for the same reason: the hooks' attributes and the `local` keys follow from them.
- **`title` and `description` are bindable**: a page may name a chart from a state source (a selected host's name), and neither changes a declaration.
- **`view` is bindable**: it is how a map keeps where its viewer moved it. A placement maps the Frame's `"view"` event to a state source and binds `view` to it, so the next render shows the moved view, and a delivery never snaps it back to the fit; mapping `"reset"` to clearing that state returns the map to its fit. It changes no declaration.

```test:components-frame-parameters-rule
parameters/1 of the Frame answers the six parameters, each passing Parameter.check/1; settings without design are :required; a backend outside the three is {:enum, values}; binding title to a :text state validates and binding design, backend or sync is {:not_bindable, name}
```

### 2.2 Configured declarations {#components-frame-declarations}

**`Macaw.Frame.declarations(settings)` reads the `design` setting and nothing else that varies** (macaw_component spec/01 §1.2): it validates the document by its type's reader (02), resolves its layer kinds through the Frame's registry (§2.3), and derives every declaration from the result, through `Macaw.Frame.Declarations.of(document, settings)`. It is pure, so equal settings answer equal declarations, and it reads every bindable parameter at its default (macaw_component spec/01 §1.1). A document that does not validate answers `{:error, faults}`, each fault at `["design" | path]`, `path` the document's own, so a surface's validation reports it at `[:cells, cell, :settings, "design" | path]`.

| Key | The Frame's value |
|---|---|
| `slots` | one slot per slot the document declares (02), each slot's roles the fields its layers read through their channels, with each role's requirement (`type`, `window`, `identity`, `many`, `optional`) from the layer kind's channel declaration (04); 05 §1 |
| `writes` | `%{"selection" => :identity}` when the document's `interaction` enables `pick` and a data layer reads a slot with a declared identity; `%{"window" => :window}` when it enables `brush` or `zoom` on a cartesian frame whose `x` is a `:time` or `:number` scale, or `pan` on a geographic frame once `window` takes a box (§5.1, §9, 05 §6; 02's `interaction`) |
| `local` | with a group (the `sync` setting), the group's keys `"<group>"`, `"<group>.brush"`, `"<group>.item"` and `"<group>.view"` that its frames take, with their domain types (§5.2); `%{}` without one |
| `events` | `"pick"` when `interaction` enables `pick`; `"brush"` when it enables `brush`; `"zoom"` when it enables `zoom` on a cartesian frame; `"reset"` with either; `"view"` when it enables `pan` on a geographic frame; then every event a layer of the document declares, in document order (§5.3) |
| `actions` | `[]`: the Frame sets none of its own parameters from its events; a placement decides what each event means |
| `announces` | `["point"]` when the Frame has keyboard reach (a data layer), `["selection"]` beside it when it writes `selection` (11) |
| `observes` | `view` and `dwell` (observations, not the `"view"` event); `focus_item` with keyboard reach; `hover_item` and `activate` when a layer declares an event; `select` when it writes `selection`; `brush` when it brushes; in the vocabulary's order (`Macaw.Component.observations/0`) |
| `shortcuts` | `[]`: every key the Frame handles is focus-scoped (11) |
| `reading` | `:scan` when the document draws more than one data layer, a layer with a `series` channel, or a facet model; `:glance` otherwise (macaw_component spec/01 §1.7) |
| `words` | `nil` |
| `stylesheets` | the document's generated stylesheets: its motion, its scoped style rules and its dark-mode rule, each a CSS string, content-addressed by `Macaw.Component.Stylesheet.path/1` (10) |
| `proxy_routes` | each tile layer's route, `%{name: "tiles", url: url_template, types: types}`, and any other route a layer kind declares (04, 10) |
| `isolation` | `:contained` |
| `access` | `nil`: a page gates a Frame as it gates any cell |

- **The declaration of an event reserves its name for the Frame:** the reserved names are `"brush"`, `"zoom"`, `"reset"`, `"pick"`, `"view"` and `"locate"` (03 §5.3), and a layer that declares one is a fault of the document, `{:reserved, :event, name}` at the layer's event (macaw_component spec/01 §1.6, visualize D-236); two layers declaring one name declare one event.
- **What a declaration reads of the document is structural,** never data: which layers, which slots, which scales of which kinds, which interactions. A variable's value never reaches a declaration (§5.4).

```test:components-frame-declarations-rule
for every fixture of §10, declarations/2 answers the slots, writes, local keys, events, announcements, observations, reading load, stylesheets and proxy routes this table derives from its document; equal settings answer equal declarations; a document that does not validate answers its faults under ["design"]; a layer declaring a reserved event name is a fault at its path
```

```test:components-frame-declarations-static
for generated values of every bindable parameter and every variable of the fixtures' documents, declarations/2 answers the same declarations as at the defaults
```

### 2.3 The registry a Frame reads {#components-frame-registry}

**A Frame resolves its layer kinds and coordinate models through one registry, fixed by its module**, never read from the application environment or a process (macaw spec/00 §4.4 rule 3). `Macaw.Frame` holds `macaw_frame`'s own package, `Macaw.Frame.Package`: the first cut's layer kinds, the five coordinate models and the spatial transforms (03, 04). The registry, `Macaw.Frame.Layers.registry/1`, and what a package registers are 04's; one list of packages builds both the layer registry and the operations registry the layers' steps run through (04 §2, 05 §5.2).

- **Why the module fixes it:** `declarations/1` is given the settings and nothing else (macaw_component spec/01 §1.2), and the slots it declares follow from the layer kinds, so the registry must be reachable from the module itself; a context's registry would reach the transitions but never the declarations.
- **A host that enables another package of layer kinds builds its own Frame:** `use Macaw.Frame.Component, name: "my_app.frame", packages: [MyApp.FrameKinds]` defines a module that is the Frame in every respect but its name and its registry, which holds `Macaw.Frame.Package` and the packages listed. Its registry is built when the module compiles and refused there with every fault of `Macaw.Frame.Layers.registry/1` (two kinds of one name, a member with no behavior, a module that is no package), named. **`metrics:` names the Frame's text measurer**, a module implementing macaw_layers' `Macaw.Layers.Text.Metrics` (macaw_layers#59): it is resolved once, when the Frame compiles, in the theme's font (`Macaw.Layers.Text.measurer/1`, macaw_layers#63), and every text the Frame lays out is measured on that one resolved measurer (§2.4); without it, on the estimate resolved the same way. It is the module's, as the registry is, and passed down to `Macaw.Frame.Value.init/3` as its `metrics:` option, never read from configuration; a module that is no measurer is the fault `{:type, :metrics}` at `[:context, :metrics]` under `"design"`, held by the value as every compile fault is.
- **A document naming a kind its Frame's registry lacks** is `{:unknown, :layer, name}` at the layer's `kind` (04 §2), from `declarations/2`, so a surface validating the cell reports which kind is missing, never a crash at render.

```test:components-frame-registry-rule
Macaw.Frame resolves every first-cut kind and model; a Frame built with a test package resolves that package's kind as well; a document naming a kind outside the registry is {:unknown, :layer, name} at its path; a package whose kind collides with another's is refused at compile time naming both
```

### 2.4 The Frame's measurer {#components-measurer}

**Every text the Frame lays out is measured by one measurer, the Frame's**, through macaw_draw's `Macaw.Draw.Text` on macaw_layers' seam ([macaw_draw spec/07 §20](https://github.com/dcoai/macaw_draw/blob/main/spec/07-draw-shapes.md#shapes-text)): a legend's layout, a mark label's fit, a coordinate model's margins for its tick labels, a design that sizes a ring for the labels outside it, a diagram step's boxes and a diagram layer's wrapped labels, and the culling of a clipped frame's texts. The Frame's measurer is its module's `metrics:` option (`use Macaw.Frame.Component, metrics: MyApp.Fonts`, §2.3), never configured: it reaches compilation as the context's `metrics` and is resolved there once, in the theme's font (`Macaw.Frame.Text.measurer/2`; a module that is no measurer is `{:type, :metrics}` at `[:context, :metrics]`, never a raise). The compiled value carries the resolved measurer, each realized model holds it as `measurer`, and the layers, the furniture and the steps run over a model measure on it (`Macaw.Frame.Text.measure/2`, `width/3`); a text whose style names its own `font_family` measures on it resolved again in that font (`in_font/2`), once per element laid out, never per text. Without one, the Frame measures on the estimate, resolved the same way. **Where a label goes is decided once, by the Frame's measurer, whatever draws it:** the SVG in a browser, the canvases and the PNG place the same text at the same coordinates with the same anchors, so a label laid out on the server is where the raster draws it.

```test:components-measurer-rule
a Frame built with a measurer lays its legend and its labels' fit out by it, so a wider measurer changes its label layout where the estimate's is unchanged; the estimate named outright draws what the Frame draws without a measurer; a module that is no measurer is a fault at the context's metrics
```

## 3. The contained value {#components-contained}

**The Frame is a contained value** (macaw_component spec/02 §7, spec/01 §1.9): a pure value with transitions, held by its host in a process of its own. Under Macaw that host is `macaw_live`'s contained cell, heap-limited and restarted with a backoff, shown `crashed` meanwhile (macaw_live spec/02); in a test or another adopter's host it is whatever holds it. The value never knows which. It is visualize's `Visualize.Visual`, the runtime as a value with transitions (visualize spec/15 §8.3, #942, D-293), on the contract's four transitions and the two optional tick callbacks macaw_live specifies (macaw_live spec/02 §2.1):

| Transition | Does | visualize |
|---|---|---|
| `init(settings, context)` | compiles the frame document once: composition is done, so validation, variable resolution, layer-kind resolution, coordinate-model and scale setup, static furniture (§3.2) | `Visual.init/2` |
| `delivery(value, slot, delivery)` | re-maps that one slot's data and draws (§3.3) | `Visual.delivery/3` |
| `size(value, size)` | re-lays out at the new size and draws (§3.4) | `Visual.size/3` |
| `bound(value, name, new)` | takes a changed bound parameter or state source (§3.5) | `Visual.state/4` for `:selection`; new for parameters |
| `tick_interval(value)` | the milliseconds to the value's next step, or `nil` (§3.6) | new; the cadence of `Visualize.Layout.Force.Simulation` |
| `tick(value, ms)` | one step of a running simulation at the page's monotonic `ms`, and a draw (§3.6) | `Visualize.Layout.Force.Simulation` (its tick, not its process) |
| `render(kind, assigns)` | draws the value's drawing in the context's mode (§4) | `Visual.render/2` |

### 3.1 The value {#components-value}

`%Macaw.Frame.Value{}` holds what the transitions need and nothing a render could compute:

| Field | Holds |
|---|---|
| `settings` | the validated settings, each bound parameter at its value |
| `context` | the `%Macaw.Component.Context{}` of `init/2`, its `size` replaced by each `size/2` |
| `document` | the validated frame document, every variable resolved |
| `compiled` | the compiled document: one compiled frame per frame of the document, its regions, static furniture and render targets (02's compilation) |
| `compiled_for` | what `compiled` was made for: the size, the document's digest (`Macaw.Base.Encoding.digest/1`) and the schemas' versions |
| `slots` | by slot name, `%{delivery, table, schema}`: the latest delivery, its rows as a `Macaw.Data.Table` (05 §4.2) and the schema it names |
| `cache` | the per-chunk cache of the layers' data steps, a `Macaw.Data.Operations.Cache` (05 §5.4) |
| `layouts` | the warm layouts: each force step's node positions and velocities by node id (§3.6) |
| `selection` | the selection as the host handed it (§3.5), or `nil` |
| `drawing` | the latest drawing: the scene of each frame, its keyed segments and the hooks' attributes (10), or `nil` before one |
| `token` | the drawing's token (§4.4), or `nil` |
| `faults` | the faults of the latest transition that could not draw, by path (§4.3), `[]` otherwise |

```elixir
@spec init(settings :: map(), Macaw.Component.Context.t()) :: Macaw.Frame.Value.t()
@spec delivery(Macaw.Frame.Value.t(), slot :: String.t(), Macaw.Data.Delivery.t()) :: Macaw.Frame.Value.t()
@spec size(Macaw.Frame.Value.t(), {number(), number()}) :: Macaw.Frame.Value.t()
@spec bound(Macaw.Frame.Value.t(), name :: String.t(), new :: term()) :: Macaw.Frame.Value.t()
@spec tick_interval(Macaw.Frame.Value.t()) :: pos_integer() | nil
@spec tick(Macaw.Frame.Value.t(), ms :: integer()) :: Macaw.Frame.Value.t()
```

- **The value is pure.** Equal inputs give equal values: a transition does no I/O, reads no clock, starts no process and sends nothing (macaw_component spec/02 §7). Everything that varies arrives as an argument or in the context.
- **It holds no rows twice.** A slot holds its delivery's table, and the drawing holds the scene drawn from it; the cache holds per-chunk parts, never a tick's rows (visualize D-257, #412).
- **A transition the value cannot draw is a fault it holds, never a raise.** A delivery its slot cannot read, a schema it cannot draw against, data a layer refuses: the value keeps the drawing it holds, sets `faults`, and renders the `invalid` state over it (§4.3). A layer kind's own raise is not caught: it is a crash the host's process takes (macaw_component spec/01 §1).

```test:components-value-pure
for every fixture, the same sequence of init, delivery, size and bound transitions from equal inputs answers equal values, and running them reads no clock, starts no process and sends no message
```

### 3.2 `init/2`: compile once {#components-init}

`init(settings, context)` is the only transition that compiles from nothing. In order:

1. **The document.** The `design` setting is validated by `Macaw.Frame.Document` (02), the same check `declarations/2` made; the host has validated the settings, so a fault here is the document's, held in `faults`.
2. **Variables resolve** at the values the settings give (§5.4): a literal bound at the use site, the value a bound state source had when the host built the settings, else the variable's declared default.
3. **Layer kinds and coordinate models resolve** through the Frame's registry (§2.3), once.
4. **The document compiles** at the context's `size` and `root_font_size`, in its `theme` and `preferences` (`zone` and `units`): static furniture drawn once, dynamic regions as functions of the realized frame (02's compilation, 03).
5. **The bindings are read** from the context: each slot's roles to fields (`Context.field/3`) and each slot's schema (`context.schemas`), so a layer reads its channels by the fields the cell bound, never by a name the document wrote (macaw_component spec/02 §2).

The value after `init/2` holds no delivery; it draws nothing until its first, and the host draws it `loading` meanwhile.

- **Compilation happens on a document or schema change, never per delivery** (§3.3, 12). A `delivery/3` that names the schema version the value compiled for, at the size it compiled at, never compiles.
- **A schema is the context's.** The schemas a Frame compiles against are the ones the static pass checked the bindings with. A delivery naming another version of its slot's schema is §3.3's case.

```test:components-init-rule
init/2 of each fixture compiles once: the compiled frames, their static furniture and render targets are held, faults are [] for a valid document and the document's faults otherwise; no delivery is held and render draws the assigned loading state
```

### 3.3 `delivery/3`: one slot's data {#components-delivery}

`delivery(value, slot, delivery)` **re-maps that one slot's data and nothing else**:

- **The delivery is read** as 05 §4 says: its rows as a `Macaw.Data.Table` (a delivery holding one is used as it is, never copied), named by the slot's bound fields; a delivery its slot cannot read is a fault at `["sources", slot]`, the drawing kept.
- **Its schema version is checked** against the one the value compiled for. A delivery naming another version cannot be drawn against facts that no longer hold (visualize spec/14 §12.1, D-136): the value holds the fault `{:schema_version, slot, compiled, delivered}` at `["sources", slot]` and keeps its drawing until the host initializes it again with a context carrying the new schema (§9's carry).
- **Only what the slot moves is redrawn.** The layers that read the slot run their data steps through the cache (05 §5.4) and are drawn again; a scale whose inferred domain reads the slot is realized again, and so is every layer and piece of furniture that reads that scale. A layer over another slot whose scales did not move is the drawing it was, its keyed segments unchanged (10).
- **The same delivery is no change.** A delivery whose table is `Macaw.Data.Table.equal?/2` to the one held, at the same size, document, variables and selection, draws nothing and answers the value it was given (visualize D-254).
- **The drawing gets a new token** (§4.4) whenever it changes.

```test:components-delivery-one-slot
for a two-slot fixture, a delivery to one slot recomputes only the layers reading it and the furniture of the scales it moves: the other layers' segments are unchanged, nothing compiles, and the cache's parts for the other slot are reused
```

```test:components-delivery-same
a delivery Table.equal? to the one held answers the value unchanged, its token and drawing included, at no more than a pinned count of reductions
```

```test:components-delivery-faults
a delivery its slot cannot read, and one naming another schema version, leave the drawing and token held and set the fault at ["sources", slot]; render draws invalid over the held drawing; the next readable delivery of the compiled version clears the fault
```

### 3.4 `size/2`: re-lay out {#components-size}

`size(value, {width, height})` compiles again at the new size, because a compiled frame's plot is part of it (visualize spec/14 §12.5), and draws the held deliveries at once. **What the drawing had built up is carried** to the new compilation: the warm layouts (§3.6) and the cache's parts, so a resize never reheats a force layout from cold and never recomputes a chunk whose part is held. A size equal to the held one answers the value unchanged.

- **The budget follows the size** (05 §2): the host asks `budget/3` at the new size and refetches when a slot's budget moved (macaw spec/03 §1.4). `size/2` draws what it holds meanwhile; it never refuses a delivery for being above or below the new budget.

```test:components-size-rule
size/2 at a new size compiles once and draws the held deliveries at that size, keeping the warm layouts and the cache's parts; the same size answers the value unchanged
```

### 3.5 `bound/3`: a parameter or a state source {#components-bound}

`bound(value, name, new)` takes one changed input the host resolved (macaw_component spec/01 §1.1, macaw spec/03 §1.4):

| `name` | What it is | What the Frame does |
|---|---|---|
| `"title"`, `"description"` | a bound parameter | the drawing's accessible name or description, re-rendered; nothing redrawn |
| `"vars.<name>"` | a design variable bound to a state source (§5.4) | the variable re-resolved; a variable the static regions read compiles again (as §3.4 does, carrying), one only a dynamic region reads draws again, and one no region reads changes nothing |
| `"selection"` | the standard `selection` state source, as the host hands it to a cell (05 §7.1) | every data layer draws its rows `:selected` and `:muted` by whether they hold the selection, or as before when none does (05 §7.1); nothing compiles |

- **An unknown name is ignored**, the value unchanged: the host calls `bound/3` only for names the Frame's parameters and declarations make bindable, so another name is no input of the Frame's.
- **A value of the wrong type is a fault**, not a raise: the host has judged a bound value against the parameter's type, so this holds only for a value a host built by hand; the Frame keeps its drawing and holds `{:type, type}` at `["settings", name]`.

```test:components-bound-rule
bound/3 of title re-renders the name only; of a variable read by static furniture compiles once, carrying warm state; of a variable read only by a mark draws without compiling; of selection draws held rows selected and muted without compiling; an unknown name answers the value unchanged
```

### 3.6 Server work {#components-server-work}

**Warm layouts are server work the value computes** (macaw#334 §3): a force simulation's positions are part of the value, advanced by each transition that draws the graph, reheated to the step's `alpha` for at most its `ticks` iterations, keyed by the graph (the layer's source, fields, nodes and id), each node by its id, so the state is the size of the graph however long a page runs (visualize spec/14 §12.5, #527, D-132). Where that work runs — the contained cell's process, bounded by its heap limit and its liveness bound — is the host's (macaw_live spec/02). The value never spawns to do it.

**A running simulation steps itself on ticks** (macaw_live spec/02 §2.1). Each transition that draws the graph steps it `ticks` times (08 §9.4); while a simulation is `running?/1`, `tick_interval/1` answers `16`, and `nil` once every simulation of the value has settled, so a settled graph is never ticked. `tick(value, ms)` steps each running simulation once and draws; `ms` is the page's monotonic milliseconds, given, never read, so equal values ticked at equal `ms` are equal. The pace is the value's, the timer the page's (floored at 16 ms), and a value slower than its pace gets one pending tick, never a queue. A host without the tick callbacks (a socketless render, a test) draws the state the transitions reached. Until macaw_component carries the callbacks (§9), macaw_live calls them on a component that exports them.

- **Easing is the client's.** The contract's transitions carry no clock, so the Frame draws each transition at its targets and its motion between drawings is played on the client: CSS transitions and animations from the generated motion sheets on SVG, the canvas frame loop on a canvas (10). visualize's server-side eased domains and mark values (#360, #417) wait for an easing clock in the contract (§9).

```test:components-warm-layout
a force layer's positions after one delivery are the start of the next: two deliveries of the same graph move nodes from where the first left them, a node new to the graph starts cold, a node gone is dropped, and a delivery of another graph starts cold
```

```test:components-tick
a force fixture answers tick_interval 16 while its simulation runs and nil once settled; tick/2 at equal ms from equal values answers equal values and steps once; a fixture with no force layer answers nil
```

### 3.7 `render/2` {#components-render}

`Macaw.Frame.render(:content, assigns)` draws `assigns.value` in `assigns.context.mode` under `assigns.drawn` (§4). It computes nothing a transition could have: it reads the held drawing and its segments and writes them, so a render of an unchanged value writes the same markup and, through keyed segments, LiveView sends nothing for it (10, 12).

```test:components-render-reads
render/2 of a value is a function of the value, the drawn state and the context's mode: two renders of equal assigns are byte for byte equal, and a render performs no data step, no realization and no compilation
```

## 4. Rendering {#components-rendering}

### 4.1 The markup {#components-markup}

A Frame renders one element holding, in order, its drawing, its drawn state's notice and its accessible text:

```html
<div class="mw-frame" id="<instance>-frame" data-mw-token="<token>"
     data-mw-announces='["point"]' data-mw-local='[...]'
     data-mw-instance="<instance>" data-mw-events='["pick", ...]'>
  <div class="mw-frame-drawing" ...hook elements of 10...>
    <svg role="img" aria-label="…" aria-describedby="<instance>-summary">…keyed segments…</svg>
    <!-- live only: the canvas layers of 10 -->
  </div>
  <!-- a drawn state other than live: its notice (§4.3) -->
  <!-- the text summary and the data table of 11 -->
</div>
```

- **The client attributes** are `Macaw.Component.Client.attributes(declarations, context)` on the root, so every hook inside reads its announcements, local keys, instance and events from the nearest element carrying them (macaw_component spec/02 §8.1).
- **The drawing is one tab stop.** The element that takes focus is the hooks' keyboard element (11); the SVG inside it is not focusable.
- **Ids come from `Context.id/2`**, derived from the document's structure (a frame's name, a layer's id), never from a counter, so two Frames on a page never share an id and one Frame's ids are stable across renders (macaw_component spec/02 §5).
- **Nothing inline:** no `style` attribute, no `<style>` element, no inline script. Styles and motion are the declared generated stylesheets; placement inside the drawing is SVG geometry; a layer of the drawing that must be positioned over another is placed by a class the static sheet styles (10).

```test:components-markup-rule
the Frame's render in live mode holds the root with the client attributes, one drawing whose svg is role=img, named and described, the summary and data table, and no style attribute, style element or inline script; ids start with the instance's and are stable across renders
```

### 4.2 Modes {#components-modes}

The four modes are `macaw_component`'s (spec/02 §3); the Frame renders complete in each:

| Mode | Drawing | Hooks and token | Rows |
|---|---|---|---|
| `:live` | SVG, and a canvas where a layer's budget or the `backend` setting asks for one (10) | every hook element, with its arrays while a client has armed it (§9) | as the host handed them |
| `:socketless` | SVG only | the hook elements with their cheap attributes and no arrays, and the token; nothing runs until the socket connects | as the host handed them, budgeted at the declared size (macaw_component spec/02 §5) |
| `:neutral` | SVG only | none: no hook element, no event wire, no token | as `:socketless` |
| `:print` | SVG only, in the context's theme (the print theme the host gives) at the context's size (the print box) | none | as `:socketless`, budgeted at the print box |

- **A canvas is live only** (visualize D-294, amends #913). A layer that asks for a canvas is drawn as SVG in every other mode, and the SVG renderer draws every layer and style key the canvas encoders do (10).
- **The theme and the size are the context's in every mode.** The Frame never swaps in a print theme itself: the host's print mode hands it the print theme and box (macaw_component spec/02 §3), where visualize's value did (visualize spec/15 §8.3).
- **No mode is handed unbudgeted rows**, since the host budgets every slot in every mode (macaw_component spec/02 §5). The Frame does not reduce a delivery itself, as visualize's value did outside live (visualize D-226): that work is the host's here.

```test:components-modes-rule
for every fixture, socketless, neutral and print render an svg and no canvas; neutral and print carry no phx-hook, event wire or data-mw-token; socketless carries the token and the hook elements without arrays; a fixture asking for a canvas draws one only in live
```

### 4.3 Drawn states {#components-drawn}

**Every Frame is in exactly one of `macaw_component`'s eight drawn states** (spec/02 §6). The host assigns one from its fetch (`assigns.drawn`); the Frame adds its own and draws the higher, `Macaw.Component.Drawn.pick([assigned, own])`:

| The Frame's own | When |
|---|---|
| `:invalid` | `faults` is not empty: a delivery its slot cannot read, a schema version it was not compiled for, a document fault, a bound value of the wrong type (§3) |
| `:capped` | a layer drew fewer of its rows than it was handed, by its own point ceiling with no reduction that keeps its picture (04) |
| `:live` | otherwise |

- **A drawing reduced to its pixels is not capped.** A continuous layer that keeps each device pixel column's first, last, least and greatest reading (its drawn reduction, 04) draws the picture its rows make, and stays `live`.
- **How a state is drawn** (visualize spec/15 §8.4, D-232): with a drawing held, the state's notice, `Macaw.Component.Drawn.render(state, context)`, stands before the drawing as a banner, so a person still sees the last data with what is wrong with it; with no drawing, the notice stands in the drawing's place. `:live` draws no notice. The notice is the contract's static one in every mode, never visualize's SVG panels (`Visualize.Board.State`), so its words, glyph and role are every component's.
- **States the host decides stay the host's:** `crashed` (the process died), `down` (a fetch failed), `loading` (a slot not yet delivered), `no_data`, `stale` (the delivery's `served.stale`, or its age against the source's continuity) and the host's `capped` (a source capped or the runtime reduced). The Frame never reads a clock or a source to decide one, and visualize's `stale_after` is not a Frame setting.

```test:components-drawn-rule
each of the eight states assigned renders its notice in every mode, as a banner before a held drawing and in place of none; a Frame holding faults draws invalid over a live assignment, and a loading or down assignment wins over its own invalid by precedence; a layer over its point ceiling draws capped, and a pixel-reduced line draws live
```

### 4.4 Tokens {#components-tokens}

**Each drawing carries a token** (the drawn-token rule, macaw_data spec/01 §8.1, visualize D-170), written as `data-mw-token` on the root in `:live` and `:socketless`:
- **It is content-addressed:** the first twelve lowercase hex digits of `Macaw.Base.Encoding.digest/1` of what the drawing is drawn from — each slot's table identity (its chunks' ids and versions, never its rows), the size, the document's digest, the variables and the selection. So two renders of one value carry one token, and two values drawn from different deliveries carry different ones, which the visual check set holds (macaw_component spec/04 §4).
- **A pointer event is identity-addressed.** The Frame's events carry the item's declared identity, which the server wrote into the drawing (§5.3), never an ordinal into the rows; so an event from a drawing since replaced still names what was acted on, and the token's role is to mark which drawing a client stands on (its hooks' arrays, its keyboard point, 11).

```test:components-token
two renders of one value carry one token; values drawn from deliveries with different contents carry different tokens; a value drawn from a table that differs only in chunking carries the same token; neutral and print carry none
```

## 5. The Frame on a surface {#components-surface}

**A chart is placed, bound and wired like any component. It is never a board in disguise** (macaw#334 §3a). Its declarations (§2.2) are what a surface reads to wire it: the state it writes, the local keys it shares, the events it emits and the parameters a placement may bind.

### 5.1 The state the Frame writes {#components-writes}

**The Frame writes only the standard state sources, and only by emitting events** (macaw_component spec/01 §1.5; macaw spec/03 §1.2):

| State source | Type | Written by | When declared |
|---|---|---|---|
| `selection` | `:identity` | a `pick`, or any event of the Frame's that carries a declared identity | `interaction` enables `pick` |
| `window` | `:window` | a finished brush, or a zoom that needs more detail, on a cartesian frame's `:time` or `:number` `x` | `interaction` enables `brush` or `zoom` there |
| `window` | a box (§9) | `"view"`: a finished pan or zoom on a geographic frame | `interaction` enables `pan` on a geographic frame, once `window` takes a box |
| `window` | cleared | `"reset"`: a double-click on the plot | wherever the Frame writes `window` |

- **What each write means is built in**, so a page gets a brush that moves every chart's window, and a pick that highlights every component sharing the identity, with no wiring (macaw spec/03 §1.2).
- **Every other state is the page author's,** written through a cell action on one of the Frame's events (§5.3). The Frame never names a state source whose meaning it does not own.
- **A value that changes while the page runs is a state source,** never a Frame-private variable: a panel's bounds, a threshold a control moves, a series a legend hides (05 §6).

```test:components-writes-rule
a fixture that picks declares writes of selection and one that brushes a time x writes of window; on a test surface a pick event changes selection and a brush event changes window through Macaw.State.apply/2, and the Frame's other events change neither
```

### 5.2 The `:local` keys {#components-local}

**Hover and an in-progress brush stay in the browser,** shared on the client bus as `:local` keys, domain values only, never pixels, so a map and a chart share a hover (macaw spec/03 §2.1, spec/10 §6). **visualize's sync groups are these keys** (macaw_compose#22, decision 6): the group, the cell's `sync` setting, names the keys the Frame declares. A frame document names no group (02): a board's group replaced its cells' designs' because the board was the page (visualize spec/15 §1.5), and here the page is the one place that says it.

| Key | Domain type | Carries |
|---|---|---|
| `"<group>"` | `:time` or `:number`, the sync frame's `x` scale's | the pointer's `x` in domain units, or `null` when it leaves |
| `"<group>.brush"` | `:window` | the brush band while it is drawn, or `null` when cleared |
| `"<group>.item"` | `:identity` | the declared identity of the item under the pointer or the keyboard's point, or `null` |
| `"<group>.view"` | `:box` | a geographic frame's view while it is panned or zoomed, `%{west, south, east, north}` in degrees, or `null` |

- **Only a frame whose sync frame is cartesian with a `:linear` or `:time` `x` declares the `x` and brush keys** (visualize spec/14 §2.9): the client maps a value through the scale by linear interpolation, which is the scale only for those two. Any frame with a data layer that reads a slot with a declared identity may declare the `item` key, so a map and a chart share the item under the pointer by its identity; a geographic frame with `pan` declares the `view` key (03 §5.2).
- **Values are written by the Frame's adapter** (`Macaw.Frame.Local`, macaw_component spec/02 §8.2): a time as milliseconds since the Unix epoch, a number as itself, a window as `[lo, hi]` in those units, a box as `[west, south, east, north]` in degrees, an identity as an object of field to scalar, a time field's value as its ISO 8601 spelling in UTC. Components that share a key's name share this spelling.
- **Nothing on the bus reaches the server.** A brush that finishes emits `"brush"` (§5.3), which writes `window`; a hover never does. Entering or leaving an item is the `hover_item` observation, emitted only when the host enables it (§2.2).
- **A received value is never re-published,** and the publisher skips its own echo by the source element (macaw_component spec/02 §8.2), as visualize's bus did (visualize spec/10 §4.3).

```test:components-local-rule
a fixture in group "ops" over a time x declares ops as :time, ops.brush as :window and ops.item as :identity; one over a band x declares only ops.item; a panned map declares ops.item and ops.view as :box; one with no group declares no keys; the adapter writes a time as epoch milliseconds, a window as a pair and an identity's time field in UTC ISO 8601
```

### 5.3 Events and cell actions {#components-events}

**The Frame emits every interaction as one `Macaw.Data.Event`, and never decides what it means:** its placement does, by its actions (macaw spec/03 §1.3, spec/06 §5). Each event is declared (§2.2), built through `Macaw.Data.Event.new/1`, with the context's instance, the holder's now and `initiator: :visitor`:

| Event | When | `element` | `identity` | `value` |
|---|---|---|---|---|
| `"pick"` | a click on an item, or Enter on the keyboard's point | the item's frame and its layer's id (else its kind) | the item's row's declared identity, else `nil` | the row's declared fields, a list of `[field, value]` pairs in declared order, `[]` with none |
| `"pick"` (of nothing) | Escape inside the drawing, or a click on no item, while picking | the frame | `nil` | `[]` |
| `"brush"` | a brush ends with a band wider than five pixels | the brush frame | `nil` | `%{from: from, to: to}`, the band in the `x` scale's domain |
| `"zoom"` | a zoom gesture ends needing more detail (below) | the zoomed frame | `nil` | `%{from: from, to: to}` |
| `"reset"` | a double-click on the plot of a frame that brushes or zooms | the frame | `nil` | `nil`, which clears `window` |
| `"view"` | a geographic pan or zoom ends | the geographic frame | `nil` | `%{box: %{west: w, south: s, east: e, north: n}}` |
| `"locate"` | a click or tap on the plot of a geographic frame with `interaction.locate` | the frame | the hit item's declared identity, else `nil` | `[["lon", lon], ["lat", lat]]`, degrees rounded to 1e-6 |
| a layer's declared event | a click on an item of the layer, or Enter on its point | as `"pick"` | as `"pick"` | as `"pick"` |

- **Identity is the declared identity** (macaw_data spec/01 §8.1, visualize D-167, D-236): the row's fields the slot's schema declares `identity`, as a map of field to value, or `nil`. A pick never infers one: a point that names nothing selects nothing. Selecting by inference was a board's fallback (visualize spec/15 §13.2) and is not carried over.
- **A value is never `nil` or a map on an event that must not write `window`.** The core writes `window` from any event of a component declaring it whose identity is `nil` and whose value is `nil` or a map (macaw spec/03 §1.2), so every Frame event but `"brush"`, `"zoom"`, `"reset"` and `"view"` carries a list, which no state reads as a window. A pick of nothing changes no state by itself; a placement maps it to clearing the selection when the page wants a background click to clear (05 §6).
- **The value of a pick-like event is known when the item is drawn,** so the server writes each pickable item's identity and declared fields into the drawing (10's hit attributes and canvas hit index), never a row ordinal, and the hook sends the event with `emit` on the one event wire (macaw_component spec/02 §8.2–§8.3). A brush's, a zoom's and a view's are worked out in the browser and sent the same way.
- **A zoom needs more detail** when the zoomed `x` domain is less than half the served window's span, or reaches outside the served window; inside those bounds it is the client's transform of what is drawn, and nothing reaches the server (hover stays on the client, 12). A finished geographic pan or zoom always emits `"view"`.
- **A click's position is the server's** (`"locate"`, macaw_frame#164): the client holds a projection's parameters, not its inverse, so the tooltip hook sends the click's chart point in the declared `"locate"` request `{frame, x, y}` (the frame named by `data-mw-locate` on the hook element), and the Frame answers `%{"at" => [lon, lat]}` through the frame's projection (`Macaw.Frame.Hooks.View.locate/2`), or `%{"error" => "off_sphere"}` for a point outside the plot or the sphere, which emits nothing. The value is a list so it never writes `window`; a placement reads it with `{event: [value, lon]}` once the core reads a pair list by key (dco-tek/macaw/macaw#508). `"pick"` still fires beside it where the Frame picks.

```test:components-events-locate
locate on a geographic frame declares the locate event and request and writes data-mw-locate on the tooltip hook; the request answers the clicked position through the projection, rounded to 1e-6, and off_sphere outside the plot; locate on a cartesian frame is a fault at the key; the hook requests on a click and emits the answer as lon and lat pairs with the hit identity
```

- **Drill is a cell action** (macaw spec/06 §5): a placement maps a `"pick"` or a layer's event to `navigate`, its params from `{event: identity}` or `{event: [identity, field]}`, or to `set` for a drill to the same page. visualize's `drill` node (`{:datum, field}`) is not carried over.

```test:components-events-rule
each event of the table is built through Event.new/1 with the context's instance, the holder's now and its element, identity and value as the table says; a pick on a row with no declared identity carries identity nil and a list value, and applying it changes neither selection nor window; a click on an item of a layer declaring an event emits that event
```

```test:components-events-wire
in a JS harness, a click on a drawn item emits pick on the mw-event wire with the identity the server wrote for that item; a brush emits brush with its band in domain units; a zoom inside half the served span emits nothing; an undeclared name is refused by the client module
```

### 5.4 Bindable parameters: a design's variables {#components-variables}

**A design's variables are parameters at the use site** (macaw#334 §3a, §6; macaw_component spec/01 §1.1, visualize#889). Each variable the document declares, with its type and default (02), is bound one of two ways:

- **At the use site, as a literal:** the cell's `design` setting is a use site whose `bind` gives the variable its value (macaw_layers spec/02 §7), flattened at deployment. The value is the document's from then on.
- **To a declared state source:** the cell's settings bind the qualified parameter `"vars.<name>"` to `{:state, name}`. `Surface.validate/3` type-checks the state against the variable's declaration as it checks any bindable parameter (macaw spec/03 §1.4): its type, and its values within the variable's. The variable's declared default is its value until the state has one, so a variable with no default cannot be bound to state (`:bindable_without_default`). **A `:term` variable takes literals only:** its type cannot be checked against a state's, so binding it to state is `{:not_bindable, "vars.<name>"}` (02 §7).

- **`Macaw.Frame.variables(settings)`** answers `{:ok, %{"vars.<name>" => Macaw.Data.Parameter.t()}}`, each open variable of the design as a bindable parameter, or the document's faults; it is what the core reads to validate a qualified binding (§9).
- **There is no ambient cascade.** visualize's board and cell variables (a board's value under every cell that declared the name, visualize spec/15 §5) are replaced by explicit bindings: two Frames share a value only by binding to one state source, so every dependency is an edge of the page DAG (macaw spec/03 §6).
- **A derived source's function never sees a variable** (macaw_data spec/02 §2.3): a value it depends on is an input like any other, on a page a state source.

```test:components-variables-rule
variables/1 answers each declared variable of a fixture as a bindable parameter with its type and default; a cell binding vars.threshold to a :number state validates and binding it to a :text state is {:state_type, …}; a variable with no default bound to state is :bindable_without_default; a :term variable bound to state is {:not_bindable, "vars.<name>"}; a change of the state reaches the value through bound/3
```

### 5.5 What this replaces {#components-replaces}

| visualize | Replaced by |
|---|---|
| board and cell variables, the cascade (`Visualize.Board.vars/2`, `own_vars/1`) | explicit bindings (§5.4) |
| the interaction holder (`Visualize.Interaction`) | `Macaw.State`'s `selection` and `window`, written by the Frame's events (§5.1) |
| drill (`Visualize.Board.drill/3`) | cell actions (§5.3) |
| links between differently named identity fields (`links`, `Board.link/2`) | the surface's `links` (macaw spec/03 §7), applied by the host before a selection reaches the Frame (05 §7.1) |
| cross-board reads | exports (macaw spec/03 §5) |
| sync groups (`VisualizeSync`) | `:local` keys on the client bus (§5.2) |
| a board cell's process (`Visualize.Board.Cell`) and the board's turn | `macaw_live`'s contained cell around `Macaw.Frame.Value` |
| `Visualize.Components.Chart`, the plain chart's holder | the Frame as a cell of a surface, or held by a test or an adopter's own host |
| the board's `{:visualize_event, id, event}` and `{:visualize_observation, …}` messages | the one event wire (`mw-event`) and the host's observation plan |

```test:components-no-board
no Macaw.Frame module holds a variable cascade, a selection holder, a drill node, a sync-group bus or a process; the Frame's only inputs are its settings, its context, its deliveries and bound/3
```

## 6. The Sparkline {#components-sparkline}

**The Sparkline is a minimal Frame with no furniture**, for a table cell, a stat or a line of prose: one data layer over one slot, no axes, no legend, no labels, no hooks, drawn as phrasing content (macaw#334 §3). It is `:pure`: it renders in the page's process from its settings and its delivery, and holds no value.

| Parameter | Type | Default | Bindable | Meaning |
|---|---|---|---|---|
| `kind` | `:category`, values `"line"`, `"area"`, `"bar"` | `"line"` | no | the layer kind drawn |
| `label` | `:text` | `nil` | yes | the accessible name; without one, the field's label from the schema (`Context.label/3`) |
| `mark` | `:category`, values `"none"`, `"last"`, `"extremes"` | `"last"` | no | whether the last reading, or the least and greatest, carry a point |
| `design` | `{:document, Macaw.Frame.Document}` | `nil` | no | a frame document to draw instead, its furniture stripped |

- **Its one slot**, `"values"`, has the roles `x` (`:time` or `:number`, `window: true`, so an unbound `x` reads the source's window field) and `y` (`:number`). With `design` given, its slots are the document's, and every axis, legend, label and frame label is dropped before compilation, so it never draws furniture.
- **It renders** `<span class="mw-sparkline" id="<instance>-spark">` holding an `<svg role="img" aria-label="…">` sized to the context's `size`, and a visually hidden sentence: the label, then the first and last readings and the least and greatest, in the field's unit (11). Its height is the context's, which a host sizes to a line of text.
- **Its budget is its pixels:** `budget("values", settings, {w, _h})` is `4 × ceil(w)` for a line or an area and `ceil(w / 2)` for bars (05 §2), so the drawing it compiles and draws on every render is bounded by its width, never by its source.
- **It writes no state, shares no key and emits no event.** A Sparkline is read, not operated; one that should open something sits inside a control of its placement's.
- **Its drawn states** are the contract's notices, in a `<span>` so they stay phrasing content.

```test:components-sparkline-rule
the Sparkline over a delivery renders a span holding a named svg and its sentence in every mode, with no axis, legend, label, hook or event wire; its budget is four rows a pixel for a line and one per two for bars; with a design it draws the design's layers and none of its furniture
```

## 7. The shared Legend (second cut) {#components-legend}

**One legend for several Frames,** for a page whose charts share a color mapping (macaw#334 §3, §11). Specified now so the Frame's legend contribution (04) is the one the Legend reads; built in the second cut.

- **The mapping is data, not a Frame's internals.** The Legend reads one slot, `"entries"`, with the roles `value` (`:category`, required), `label` (`:text`, optional) and `color` (`:term`, optional: a column of colors, as data holds no color type). It is bound to the field the Frames color by, whose schema declares its `values` with their names (macaw_data spec/01 §1.3, visualize D-224, D-225), or to a derived source answering one row per entry. Every Frame whose color scale reads the same field's declared values draws each value in the color the Legend shows, because both read the same declaration; a value with no declared color takes the theme's series color at its declared position in both.
- **A value's declared color** is the page's: the color the page or design declares for it in the render context's `colors` (`%{field => %{value => color}}`, macaw_component 02 §2, macaw#479), else the theme's color of its `status` role (`{:color, role}`, macaw_data spec/01 §1.6), else none (`Macaw.Frame.Fact`'s `:colors`, 02 §7.3). **A schema holds no color** (macaw_data spec/01 §1.7, #123). A field whose meaning names each state's role therefore declares its colors once, in its `status`, and a status timeline (13 §4.13) and the Legend beside it both draw each state in its role's color, or in the page's where the page names one.

```test:components-legend-status
a shared Legend beside a status timeline shows each state's declared name and the color the timeline draws it in, read from the field's status roles; an entry color outranks its status role in both
```
- **Hiding is state.** A click or Enter on an entry emits `"toggle"`, `value` the entry's `value`, `identity` `nil`; a placement maps it to a state source of the hidden values, and each Frame binds a bindable parameter of its own to that state, drawing a hidden series as absent. A set of values as one state source needs multi-valued state (macaw spec/03 §1.7, macaw#164); until then the Legend toggles one value.
- **Its parameters:** `label` (`:text`, default `nil`, bindable), the list's accessible name, without one the `value` field's label from the schema; and `hidden` (`:category`, default `nil`, bindable), bound to the page's state of hidden values, whose entry is drawn not pressed.
- **It renders** a `<ul class="mw-legend">` of entries, each a `<button aria-pressed>` with the entry's glyph or swatch carrying its cue (`data-mw-cue`), never a color alone, and its label.

```test:components-legend-rule
the Legend over a declared field renders one named pressed-state button per value with a cued swatch; a Frame over the same field colors each value as the Legend shows it; a toggle event carries the value and no identity
```

## 8. Scene {#components-scene}

**Scene is not a `macaw_frame` component.** A Scene is a container placing live components as panes in its own coordinates (macaw spec/05 §5): its panes are cells, each with its own process, state and failure isolation, so it needs the core's cell machinery, and belongs to the core or `macaw_live`. A Frame's layers are never panes, and a Scene's panes are never layers (00 §2).

What a Scene draws through `Macaw.Draw`, the part this package owns:
- **its camera:** the transform from scene coordinates to the container's CSS pixels, an `IR.Transform` (10), applied to its own furniture and used to compute each pane's box;
- **its furniture:** backgrounds, grids, connectors between panes and labels, drawn as scene IR by the shapes and the SVG renderer (07, 10), under the same CSP rules as a Frame's;
- **its panes' boxes:** each pane's rectangle in scene coordinates mapped through the camera to the CSS box the container hands that cell as its size, so a pane's component lays out at the size it is shown.

A Scene's `camera` and `breakpoints` are standard state sources, written by its component, and its playhead is `window` with `as_of` (macaw spec/03 §1.7, macaw_component spec/01 §1.5).

```test:components-scene-draw
a scene camera's transform from Macaw.Draw maps a pane's scene rectangle to the CSS box the container would size it at, and the scene's furniture renders as SVG with nothing inline
```

## 9. What the Frame needs from the contract {#components-contract-needs}

Each of these is a proposed addition to `macaw_component` (or the core), named here so the implementation proposals can be filed (00 §1.3). **Until each lands, the Frame's behavior is the one stated**, so step 5 of the order of work is not blocked:

| Need | Why | Until it lands |
|---|---|---|
| **qualified parameters of a document parameter:** a `{:document, type}` parameter's typed open variables as bindable parameters `"<param>.<variable>"`, read through the component (`variables/1`) | parameters are static (spec/01 §1.1), and a design's variables follow from its document | variables are bound at the use site only; `variables/1` is implemented and tested |
| **a slot's reducer:** an optional `reducer(slot, settings, size) :: {name, count} \| :none \| nil`, which the host puts in the slot's request as `reduce:` | a line's picture holds only under M4 at its pixel width (visualize D-268); the request names its reducer (macaw_data#246) | the host's default reducer reduces the slot; the Frame's drawn reduction keeps each pixel column (05 §3.3) |
| **a request transition:** `request(value, request) :: {answer, value}` for what a hook asks the value — the keyboard's moves, arming a hook's arrays, following a point into a new drawing — routed by the host from the hook to the cell | keyboard reach is answered by the frame (11), and a hook's arrays are computed only while armed (visualize D-277) | every hook's arrays are written in every live drawing, as a snapshot writes them, and the keyboard answers on the client from them (11) |
| **an easing clock:** the host's monotonic milliseconds with each transition that draws | server-eased domains and mark values (visualize #360, #417) | motion is played on the client (§3.6) |
| **carrying across a re-initialization:** `init/2` given the value it replaces, as visualize's `init` with `from:` | a schema change or a component swap must keep warm layouts, the cache and the drawing | a re-initialization starts cold, and draws at its first delivery |
| **the device pixel ratio in the context**, from the `ratio` a hook's size report carries (10 §7.11) | budgets, pixel reduction and the crosshair's columns count device pixels (visualize D-266) | budgets count CSS pixels, resolution 1 (05 §2.5) |
| **the window state widened** (macaw spec/03 §1.2): `"window"` taking a numeric range `%{from, to}` of numbers beside UTC times, and a `:point` box `%{box: %{west, south, east, north}}`, routed to slots whose source's window field is `:point` as the request's `box` | a brush over a `:number` `x` writes a numeric window (03 §6.4); geographic panning writes the box `macaw_data` serves (macaw#334 §4) | a brush or zoom over a `:number` `x` declares no `window` write and its event is mapped by a cell action; a geographic Frame declares no `window` write and emits `"view"` for a cell action to map |
| **the reduced-motion preference in the context:** `motion: :full \| :reduce`, from the viewer's `prefers-reduced-motion` and the page's preference state | server easing, once the easing clock lands, is drawn at duration `0` under `:reduce` (11 §7) | motion is the client's alone and stops under the generated sheet's `prefers-reduced-motion` rules and the hooks' `matchMedia` (10 §5, 11 §7) |
| **the tick callbacks:** optional `tick_interval/1` and `tick/2` on a `:contained` component, as macaw_live spec/02 §2.1 specifies | a force simulation settles between deliveries (§3.6, 08 §9.4) | macaw_live calls them on a component that exports them; any other host never ticks, and the graph draws as its transitions left it |
| **a measured size from a hook:** a component's hook reporting its instance's size with a `macaw:size` DOM event, `{width, height}`, which replaces the host's measurement of the cell (macaw_live spec/05 §7) | the plot's container, not the cell's, is what the Frame lays out in (10 §7.11) | the host's measurement of the cell's container is the Frame's size |
| **a hook's request routed to its value** and its answer pushed back (the transport of the request transition above, macaw_live spec/05 §7) | the keyboard's `key`, `arm` and `disarm` requests (11 §5.6) | as the request transition above |
| **observation's transport** (macaw spec/10 §5, macaw#167): a hook's `observes` report carried to the host's observation plan | `hover_item`, `focus_item`, `activate`, `view` and `dwell` (10 §7.3, 11 §5.6) | the hooks report nothing; the Frame still declares its observations |
| **the selection in a cell's fields:** the core hands `bound(value, "selection", selection)` in the shape of 05 §7.1, its fields resolved through the surface's `links` | drawing the selection needs it (macaw spec/03 §1.7) | a Frame draws no selection; picking still writes it |

```test:components-contract-fallbacks
with none of the contract additions present, every fixture passes the kit; the keyboard reaches every point from the written arrays, a geographic fixture and a brush over a number x declare no window write, budgets are counted at resolution 1, a hook reports no observation, and a re-initialization draws at its first delivery
```

## 10. Conformance {#components-conformance}

**The three components run `macaw_component`'s kit with its visual check set** (`check_sets: [:visual]`, macaw_component spec/04 §4), over fixture sets shipped in `Macaw.Frame.Fixtures`: one fixture for each distinct declaration shape (spec/04 §3), which for the Frame is one per layer kind, coordinate model, backend and interaction set, each with deliveries, resolved bindings and schemas, and two deliveries that differ for the `:token` check. The Frame is `macaw_component`'s second implementer, after the core's table: passing the kit is the contract's stability criterion (macaw spec/00 §4).

- **The `:contained` check** drives each Frame fixture through `init/2`, `delivery/3` for each slot, `size/2` and `bound/3` for each bindable parameter at its default, and holds the values equal for equal inputs.
- **The `:bindings` check** renames every bound field and finds the Frame drawing the same: a layer reads its channels through the context's bindings, never a field name of its document's.
- **The frame's own checks** (the layer kit, goldens, round-trips, never-raise properties) are 14's.

```test:components-kit
Macaw.Component.Conformance over the Frame, the Sparkline and the Legend with the visual check set finds nothing for any fixture; a fixture built to break each of the kit's checks is found
```

## Decisions made in this file {#components-decisions}

- **All three components are of kind `:content`.** The proposal's "block" and "inline" are not contract kinds (macaw_component spec/01 §2 has four); what they meant is the element each renders, so the Sparkline renders phrasing content and the others flow content.
- **The registry is fixed by the Frame's module,** not handed in the context: declarations are pure and given only settings, so they cannot read a context's registry, and the slots they declare depend on the kinds. A host enabling other layer kinds builds a Frame of its own with `use Macaw.Frame.Component`, which keeps the registry explicit and default-closed (macaw spec/12) without a contract change.
- **The `design` setting arrives flattened.** Resolving a stored reference is I/O, which a transition may not do; composites are flattened at deployment (macaw_layers spec/02 §8).
- **The token is content-addressed,** a digest of what the drawing is drawn from, rather than visualize's host epoch and frame count: the contract gives the value no epoch, and the visual check set requires equal assigns to carry one token and different deliveries different ones.
- **Events carry identities, not ordinals.** The core's event wire carries a value and an identity and no row (macaw spec/03 §1.6), and has no step that resolves a click against a drawing, so the server writes each pickable item's identity into the drawing and the hook sends it. A stale drawing then still names what was clicked, which is what the drawn-token rule protects.
- **Every Frame event but the window writers (`brush`, `zoom`, `reset`, `view`) carries a list value,** because the core writes `window` from any event with no identity and a `nil` or map value; a pick on a row with no declared identity must not clear a page's window.
- **A pick never infers an identity:** inference was a board fallback, and a Macaw event's identity is the declared one (macaw_data spec/01 §8.1).
- **`sync` is a cell setting, and the only place a group is named:** which Frames share a hover is the page's to decide, as a board's group replaced its cells' designs'; and the group names the keys, `"<group>"`, `"<group>.brush"`, `"<group>.item"` and `"<group>.view"`, so two Frames share by sharing a group and a map shares with a chart through the `item` key.
- **The reserved event names are `"brush"`, `"zoom"`, `"reset"`, `"pick"`, `"view"` and `"locate"`** (coordinator's decision, with 03): visualize's unpick is a pick of nothing (identity `nil`, value `[]`), and a geographic pan is `"view"`, the name of its `:local` key.
- **A pick's value is the row's declared fields as a list of pairs,** never an ordinal or an item's place: a list keeps a pick with no identity from writing `window`, and declared fields still name what was clicked in a replaced drawing.
- **A running force simulation is ticked by the page** through macaw_live's tick callbacks (`tick_interval/1` answers 16 ms while running, `nil` when settled), so a graph settles between deliveries without the value reading a clock.
- **Easing moves to the client** until the contract carries a clock: a pure value with no clock cannot advance an easing.
- **A layer's pixel reduction does not make the Frame `capped`:** the drawn state says the picture is partial, and a reduction that keeps every pixel column's extremes draws the whole picture.
- **The shared Legend's color mapping is the schema's declared values and the page's colors,** read by the Legend and every Frame alike from the same render context, rather than a state source: a mapping is a declaration about the field, and no standard state type holds one; what is state is which entries are hidden.
- **A `status` role is a declared color, below the page's own** (macaw_frame#98, #104, #123): a status names what each state means, and the theme draws a meaning in its role's tones, so reading it as the state's color keeps one declaration for the status timeline and the Legend alike, where a second, parallel mapping from the timeline would let the two disagree. The page's color for a value is the more specific declaration and outranks it. Neither is the schema's: macaw_data refuses a color key on a description and on a value entry, and a role is a word, never a color, until the theme resolves it.
</content>
</invoke>
