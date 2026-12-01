# 06 — Draw: scales, ticks, axes and formats {#frame-draw-scales}

**Scales map values from a data domain to a visual range.** `Macaw.Draw.Scale` constructs every kind and dispatches the common operations to the module the scale struct names; ticks pick the values worth labeling; an axis draws a reference line, its ticks and its labels as scene elements; a derived format writes each tick the way its scale's domain wants; and quantity display writes a domain in the unit that fits it, its ticks on round numbers of that unit. This file is visualize's spec/03 (scales) and spec/05 §1, §3 and §4.3 (axes, derived formats, display scaling), carried over under `Macaw.Draw` (macaw#334 §1, §10):

- **`Macaw.Draw` is a library of pure functions.** No process, no ETS, no application environment, no clock: the same arguments give the same answer. The raster target alone runs a program, through a port per call, and it too reads only its arguments (§1.1, [10-rendering.md §9](10-rendering.md#rendering-raster)). It depends on `macaw_base` (names, faults), `macaw_layers` (themes, colors), `macaw_units` for units and quantities and `macaw_format` for number and time formatting, never on `macaw_data` or `macaw_component`, and on nothing else (§1.1);
- **unit math is `macaw_units`' and number formatting `macaw_format`'s.** `Macaw.Units.Unit` and `Macaw.Units.Quantity` are visualize's vocabulary, moved ([macaw_units spec/01](https://github.com/dcoai/macaw_units/blob/main/spec/01-units.md#units-codes)), and `Macaw.Format` writes numbers, times and a measure's default ([macaw_format spec/01](https://github.com/dcoai/macaw_format/blob/main/spec/01-format.md)), `Macaw.Format.Quantity` a quantity's families and label ([macaw_format spec/02](https://github.com/dcoai/macaw_format/blob/main/spec/02-presentation.md)); both were `macaw_data`'s until the package split (dco-tek/macaw/macaw#478 steps 4–5). What stays here is the half that draws: the display unit an axis picks, the ticks it places in that unit, and the tick format derived from a realized scale (§17, §18);
- **errors are values, and every public function is total.** A setter that can refuse what it is given answers `{:ok, scale}` or `{:error, faults}` and has a `!` twin; `apply/2` is total and answers `nil` for a value it cannot place; an argument of the wrong type is `{:error, faults}`, never a clause error (§1.2);
- **names a document writes are strings, read by spelling.** A scale kind, a scheme or an interpolator's name in a frame document is a string; the library's own vocabularies (kinds, schemes, orientations, intervals) stay atoms, and a string is read against them by spelling, never made into an atom (§1.3).

Where the scales sit: a coordinate model owns its scales and realizes them from the frame document and the delivered data ([03-coordinates.md](03-coordinates.md)); a layer kind reads them ([04-layer-kinds.md](04-layer-kinds.md)); the frame document's `scales` node is [02-document.md](02-document.md)'s. Shapes, curves and text measurement are [07-draw-shapes.md](07-draw-shapes.md)'s; the scene elements an axis returns are [10-rendering.md](10-rendering.md)'s.

| Module | What it is | From visualize |
|---|---|---|
| `Macaw.Draw.Scale` | the facade: constructors, the validating builder `new/2`, and dispatch of the common operations (§2, §3) | `Visualize.Scale` |
| `Macaw.Draw.Scale.Behaviour` | the nine callbacks every scale implements, and `normalize/3` (§2.3) | `Visualize.Scale.Behaviour` |
| `Macaw.Draw.Scale.Linear` | continuous, linear (§4) | `Visualize.Scale.Linear` |
| `Macaw.Draw.Scale.Log` | continuous, logarithmic (§5) | `Visualize.Scale.Log` |
| `Macaw.Draw.Scale.Power` | continuous, signed power; `sqrt` is exponent 0.5 (§6) | `Visualize.Scale.Power` |
| `Macaw.Draw.Scale.Symlog` | continuous, symmetric log (§7) | `Visualize.Scale.Symlog` |
| `Macaw.Draw.Scale.Time` | continuous over instants, calendar ticks, a display zone (§8) | `Visualize.Scale.Time` |
| `Macaw.Draw.Scale.Ordinal` | discrete, category to range element (§9) | `Visualize.Scale.Ordinal` |
| `Macaw.Draw.Scale.Band` | discrete, category to band (§10) | `Visualize.Scale.Band` |
| `Macaw.Draw.Scale.Quantile` | discretizing by sample quantiles (§11) | `Visualize.Scale.Quantile` |
| `Macaw.Draw.Scale.Quantize` | discretizing by uniform buckets (§12) | `Visualize.Scale.Quantize` |
| `Macaw.Draw.Scale.Threshold` | discretizing by explicit thresholds (§13) | `Visualize.Scale.Threshold` |
| `Macaw.Draw.Scale.Color` | sequential and diverging color scales and the d3 schemes (§14) | `Visualize.Scale.Color` |
| `Macaw.Draw.Scale.Radial` | continuous, a cyclic quantity to an angle (§15) | `Visualize.Scale.Radial` |
| `Macaw.Draw.Ticks` | the one tick rule (d3's `ticks`, `tickStep` and linear `nice`) and the tick count from an axis length (§16) | `Visualize.Ticks`, `Visualize.Axis` (`tick_count/2`) |
| `Macaw.Draw.Axis` | a reference axis as scene elements (§17) | `Visualize.Axis` |
| `Macaw.Draw.Format` | the tick format derived from a realized scale, as data (§18) | `Visualize.Format.Auto` |
| `Macaw.Draw.Quantity` | quantity display: the display unit, ticks in it, its tick format (§19) | `Visualize.Quantity` (its display half) |
| `Macaw.Draw.Error` | the exception every `Macaw.Draw` `!` twin raises (§1.2) | new |

## 1. Conventions of `Macaw.Draw` {#scales-conventions}

These hold for every `Macaw.Draw` module, in this file and in [07-draw-shapes.md](07-draw-shapes.md), [08-draw-layouts.md](08-draw-layouts.md) and [09-draw-geo.md](09-draw-geo.md).

### 1.1 Pure, and what it depends on {#scales-pure}

**Every function is pure and deterministic.** It reads its arguments and nothing else: no process dictionary, no `:rand` state, no ETS, no `:persistent_term`, no application environment, no clock, no `Regex` compiled at run time. The one host fact any function reads is the time zone database `Calendar` is configured with, which a time scale's zone looks names up in (§8.4, visualize D-115); a randomness the drawing needs is a state the caller threads ([07-draw-shapes.md §22](07-draw-shapes.md#shapes-random)).

**The raster target is the one exception, and only to purity, not to the environment** ([10-rendering.md §9](10-rendering.md#rendering-raster)). `Macaw.Draw.Render.Raster` runs resvg through a port, so its answer depends on the program it runs; but it reads that program and its font directories from its options (`:resvg`, `:fonts`), never from the application environment, and caches nothing between calls, so the package moves to `macaw_draw` unchanged and a host chooses the binary where it calls.

**`Macaw.Draw` depends on `macaw_base`, `macaw_layers`, `macaw_units` and `macaw_format` alone** (macaw#334 §1, dco-tek/macaw/macaw#478 steps 3–5): `Macaw.Base.Fault` for faults and `Macaw.Base.Names` and `Macaw.Base.Vocabulary` for names and closed vocabularies, `Macaw.Layers.Theme` and `Macaw.Layers.Color` for every color and theme slot, and `Macaw.Layers.Words` for the words of layers' own fault reasons, `Macaw.Units.Unit` and `Macaw.Units.Quantity` for units and quantities, and `Macaw.Format` and `Macaw.Format.Quantity` for formatting and a quantity's families. Stacking is the Frame's to call (07 §8). It never calls `macaw_data`, `macaw_component`, `Macaw.Frame.*`, `macaw`, `macaw_live` or a host. A dependency guard in CI reads every `Macaw.Draw` module's remote calls and fails on one outside these packages, Elixir and Erlang.

```test:scales-draw-pure
a scan of every Macaw.Draw module's remote calls finds none outside Macaw.Draw, Macaw.Base, Macaw.Layers, Macaw.Units, Macaw.Format, Elixir's standard library and Erlang's, and none to the process dictionary, :rand's implicit state, ETS, :persistent_term, Application or the system clock; Port and System.find_executable appear in Macaw.Draw.Render.Raster alone
```

### 1.2 Errors are values {#scales-errors}

**Every public function of `Macaw.Draw` is total: it answers every term with a value, never a raise** (macaw_data spec/00 §5, applied to the drawing library). The one exception is a `!` twin, whose raise is its purpose:

- **A setter or constructor that can refuse a value of the right type** — a log domain with zero in it, a padding of 1, a scheme name that names none — answers `{:ok, value}` or `{:error, faults}`, each fault a `Macaw.Base.Fault` `{path, reason}`, the path `[]` for the setter's one argument and `[key]` for an option. Each such function has a `!` twin that answers the value alone or raises `Macaw.Draw.Error` carrying the faults on `:reason`, worded by `Macaw.Base.Fault.format/2` with `Macaw.Layers.Words` for layers' own reasons. The twins are for code that builds a scale from literals it knows are valid.
- **A setter that cannot refuse** — a boolean flag, an ordinal domain of any terms — answers the struct itself for every value of its documented type. Each module's function table says which kind each setter is; "answers the struct" in a table always means for a value of the documented type, the next rule covering the rest.
- **`apply/2` is total.** A value a scale cannot place — a non-positive value on a log scale, a value of the wrong kind, a category the domain lacks — answers `nil`, never a raise. A layer kind reads `nil` as "no position" and draws nothing for that datum ([04-layer-kinds.md](04-layer-kinds.md)). This is visualize's rule since #1115 (visualize spec/03 §1.3, D-306): `Linear`, `Power`, `Symlog`, `Quantize` and `Color` answer `nil` for a value that is not a number, `Log` for one that is not a positive number, and `Time` for one that is not a time value it reads (§8.2); earlier visualize raised `FunctionClauseError` for them.
- **A wrong argument type is `{:error, faults}`, never a clause error.** A map where a scale is taken, a non-list where a list is, a non-boolean given to a flag, a generator of another kind given to a setter it lacks: each answers `{:error, [{path, {:type, expected}}]}`, the path the argument's (`[]` for the subject, `[key]` for an option, `[n]` for the nth positional argument after it). Every public function has a last clause that answers it, so no `FunctionClauseError`, `CaseClauseError` or `ArgumentError` reaches a caller. visualize and macaw_data#130 left the wrong type out of scope as a programming error; here the drawing library is reached from documents and from hosts alike, and a value is cheaper to trace than a crash in a render.
- **No `try`, `rescue` or `catch`** anywhere: nothing specified here needs one. The family's raise guard (`ci/raises.exs`) holds `Macaw.Draw` to its allowlist, whose only classes here are `:bang` twins and `:compile` macro errors.

```test:scales-errors-values
over generated arguments of the right types, every refusable setter and constructor of every scale answers {:ok, scale} or {:error, faults} and never raises, its ! twin raising Macaw.Draw.Error with exactly those faults; apply/2 of every scale over generated terms answers a number, a range element or nil and never raises; every public function of every Macaw.Draw module, given a generated term of the wrong type in each argument position, answers {:error, faults} with a type fault at that position and never raises
```

### 1.3 Names and vocabularies {#scales-names}

A scale's **kind** (`:linear` … `:radial`, §3), a color **scheme** (`:viridis`, §14.4), an axis **orientation** (`:bottom`) and a time **interval unit** (`:day`) are the library's vocabularies: atoms in code. A frame document writes them as strings; every function that takes one takes the atom or its string and reads the string **by spelling** against the vocabulary, so `"viridis"` is `:viridis` and no atom is ever made from a document's string. A spelling no member has is the fault `{:unknown, vocabulary, string}` at the argument's path (`{:unknown, :scheme, "viridiss"}`).

```test:scales-names-spelling
every function that takes a kind, a scheme, an orientation or an interval accepts the atom and its string alike; an unknown spelling is {:unknown, vocabulary, string} and no atom is created reading it
```

### 1.4 A count is a hint {#scales-counts}

A tick count is a request, never a guarantee. **A count is any positive number, not only an integer** (d3 passes real counts, and `Log.ticks/2` does, §5.2), and **a count of zero or below is read as 1** wherever a count is taken (`ticks/2`, `Ticks.ticks/3`, `Ticks.step/3`, `Ticks.nice/3`, `copy_with_domain/3`), except `Radial.ticks/2`, whose count is exact and which answers `[]` for a count below 1 (§15.2). visualize's tick rule answers `[]` for a count at or below zero (visualize spec/03 §1.5, D-308), and before that refused it with a `FunctionClauseError`; a count derived from a narrow axis can reach zero, and the axis should still draw. A positive count below 1 is d3's: the rule retries with twice the count when it finds no tick (§16).

```test:scales-counts-hint
a count of 0 or a negative count gives the ticks of count 1 on every continuous scale and from Ticks.ticks/3; a positive fractional count follows d3's rule; Radial.ticks/2 gives [] below 1
```

## 2. The common model {#scales-model}

### 2.1 Scale families {#scales-families}

| Family | Kinds | Domain | Range | `apply/2` answers |
|---|---|---|---|---|
| Continuous | `:linear`, `:log`, `:power`, `:sqrt`, `:symlog`, `:time`, `:radial` | two numbers (two instants for `:time`) | two numbers (radians for `:radial`) | a float, interpolated |
| Discrete | `:ordinal`, `:band` | a list of categories | a list of values; two numbers for `:band` | a range element; a band's start |
| Discretizing | `:quantile`, `:quantize`, `:threshold` | samples; two numbers; thresholds | a list of values | a range element |
| Color | `:sequential`, `:diverging` | two or three numbers | a scheme, a stop list or a function | a literal `%Macaw.Layers.Color{}` |

**These are the thirteen scales** of macaw#334 §10: twelve modules, `:sqrt` being a power scale of exponent 0.5 (§6) and `:sequential` and `:diverging` the two types of `Macaw.Draw.Scale.Color` (§14), counted as one scale.

### 2.2 Domain and range {#scales-domain-range}

Continuous domains and ranges are **two-element lists** `[d0, d1]` and `[r0, r1]` in every struct that holds one: `Linear`, `Log`, `Power`, `Symlog`, `Time`, `Radial`, `Band`, `Quantize` and `Color` (visualize spec/03 §1.2, D-15). `Power`, `Symlog` and `Quantize` also take a two-tuple and store a list. A list of any other length, or one whose elements are not of the kind the scale reads, is the fault `{[], {:type, :pair}}` or `{[i], {:type, :number}}` (`{:type, :time}` for a time scale). `Macaw.Draw.Axis` reads `scale.range` as a two-element list (§17).

Domains and ranges **may be descending** (`d0 > d1`, `r0 > r1`); every formula below is sign-agnostic. **A collapsed domain never raises:** every continuous scale maps every value to the midpoint of the range, and a collapsed range inverts to the midpoint of the domain, through `normalize/3` (d3-scale's `normalize`, visualize D-49).

```test:scales-collapsed
on every continuous scale a domain with d0 == d1 maps every value to the range's midpoint and a range with r0 == r1 inverts every value to the domain's midpoint; descending domains and ranges map and invert by the same formulas
```

### 2.3 The behavior {#scales-behavior}

`Macaw.Draw.Scale.<op>(scale, …)` calls `scale.__struct__.<op>(scale, …)`. The protocol is `@behaviour Macaw.Draw.Scale.Behaviour`, whose nine callbacks every scale module declares and implements, so a missing operation is a compile error under `--warnings-as-errors` rather than a failed dispatch (visualize D-15):

| Callback | Contract |
|---|---|
| `domain(scale, domain) :: {:ok, scale} \| {:error, faults} \| scale` | sets the domain; refusable where the module's table says |
| `range(scale, range) :: {:ok, scale} \| {:error, faults} \| scale` | sets the range |
| `apply(scale, value) :: term() \| nil` | the range value of a domain value; total (§1.2) |
| `invert(scale, value) :: term() \| nil` | the domain value of a range value; `nil` on every scale that is not continuous |
| `ticks(scale, count) :: [term()]` | representative domain values: ascending for a continuous scale, the domain for a discrete one, the thresholds for a discretizing one |
| `nice(scale) :: scale` | the domain extended outward to round values; identity where it does not apply |
| `padding(scale, p) :: {:ok, scale} \| {:error, faults} \| scale` | band padding; identity on every other scale |
| `bandwidth(scale) :: number()` | a band's width; `0` on every other scale |
| `clamp(scale, boolean) :: scale` | sets clamping; identity where it does not apply |

An operation that does not apply to a kind behaves as **identity** (`nice/1`, `padding/2`, `clamp/2`), answers **`nil`** (`invert/2`) or **`0`** (`bandwidth/1`). The module also defines:

| Function | Contract |
|---|---|
| `Macaw.Draw.Scale.Behaviour.normalize(v, a, b) :: float()` | the position of `v` between two bounds as a fraction, `(v − a) / (b − a)`, or `0.5` when `a == b` (visualize D-49). Every continuous scale's `apply/2` and `invert/2` use it |

What each module defines of the protocol (visualize spec/03 §1.3):

| Module | `apply/2` | `invert/2` | `ticks/2` | `nice/1` | `padding/2` | `bandwidth/1` | `clamp/2` |
|---|---|---|---|---|---|---|---|
| `Linear` | yes | yes | yes | yes | identity | `0` | yes |
| `Log` | yes | yes | yes | yes | identity | `0` | yes |
| `Power` | yes | yes | yes | `Linear`'s | identity | `0` | yes |
| `Symlog` | yes | yes | yes | `Linear`'s | identity | `0` | yes |
| `Time` | yes | yes | yes | yes | identity | `0` | yes |
| `Ordinal` | yes | `nil` | the domain | identity | identity | `0` | identity |
| `Band` | yes | `nil` | the domain | identity | yes | yes | identity |
| `Quantile` | yes | `nil` | the quantiles | identity | identity | `0` | identity |
| `Quantize` | yes | `nil` | the thresholds | identity | identity | `0` | identity |
| `Threshold` | yes | `nil` | the thresholds | identity | identity | `0` | identity |
| `Color` | yes | `nil` | the domain's extent | identity | identity | `0` | yes |
| `Radial` | yes | yes | equal divisions | identity | identity | `0` | yes |

visualize's `scale/2` alias of `apply/2` on `Power`, `Symlog`, `Quantile`, `Quantize` and `Threshold`, kept there for one release, is not carried over.

```test:scales-protocol
every kind is built through the facade and answers all nine operations; the operations that do not apply are identity, nil or 0 as the table says; a module missing a callback fails to compile under warnings-as-errors
```

### 2.4 Clamping {#scales-clamp}

`clamp/2` takes a boolean and answers the struct. It is `false` by default on every scale but `Color`, whose default is `true`. When on, `Linear`, `Log`, `Time`, `Radial` and `Color` clamp the normalized `t` to `[0, 1]` before interpolating; `Power` and `Symlog` clamp the **output** to `[min(r0, r1), max(r0, r1)]`. The two formulations agree for linear interpolation. **`invert/2` never clamps** (visualize spec/03 §1.4).

```test:scales-clamp-forms
with clamping on, a value past either end of the domain maps to the nearer end of the range on every clamping scale, by t for Linear, Log, Time, Radial and Color and by the output for Power and Symlog; invert never clamps
```

## 3. The facade {#scales-facade}

### 3.1 Constructors and dispatch {#scales-facade-functions}

| Function | Contract |
|---|---|
| `Macaw.Draw.Scale.linear/0` | `Linear.new/0`: domain `[0, 1]`, range `[0, 1]` |
| `Macaw.Draw.Scale.log/0` | `Log.new/0`, base 10 |
| `Macaw.Draw.Scale.log/1` | `Log.new/1` with the base: `{:ok, scale}` or `{:error, faults}` (§5.3) |
| `Macaw.Draw.Scale.power/0` | `Power.new/0`, exponent 1 |
| `Macaw.Draw.Scale.sqrt/0` | `Power.sqrt/0`, exponent 0.5 |
| `Macaw.Draw.Scale.symlog/0` | `Symlog.new/0` |
| `Macaw.Draw.Scale.time/0` | `Time.new/0` |
| `Macaw.Draw.Scale.radial/0` | `Radial.new/0`: domain `[0, 1]`, range `[0, 2π]` |
| `Macaw.Draw.Scale.ordinal/0` | `Ordinal.new/0` |
| `Macaw.Draw.Scale.band/0` | `Band.new/0` |
| `Macaw.Draw.Scale.quantize/0` | `Quantize.new/0` |
| `Macaw.Draw.Scale.quantile/0` | `Quantile.new/0` |
| `Macaw.Draw.Scale.threshold/0` | `Threshold.new/0` |
| `Macaw.Draw.Scale.sequential/1` | `Color.sequential/1`: `{:ok, scale}` or `{:error, faults}` |
| `Macaw.Draw.Scale.diverging/1` | `Color.diverging/1`: `{:ok, scale}` or `{:error, faults}` |
| `Macaw.Draw.Scale.domain/2`, `range/2`, `padding/2` | dispatch to the module's; refusable as the module's is |
| `Macaw.Draw.Scale.apply/2` | dispatch; total over every scale this module constructs (§1.2) |
| `Macaw.Draw.Scale.apply_column/2` | a packed column mapped to a pixel binary in one pass (§3.3) |
| `Macaw.Draw.Scale.invert/2` | dispatch; continuous scales only, `nil` on the rest |
| `Macaw.Draw.Scale.ticks/1` | `ticks(scale, 10)` |
| `Macaw.Draw.Scale.ticks/2` | dispatch; `count` a hint (§1.4) |
| `Macaw.Draw.Scale.nice/1`, `bandwidth/1`, `clamp/2` | dispatch |
| `Macaw.Draw.Scale.zone/2` | `Time.zone/2` (§8.4). Not part of the protocol: a zone means something only to a time scale, so any other scale is `{:error, [{[], {:not_time_scale, kind}}]}` |
| `Macaw.Draw.Scale.kind/1` | the kind of a scale struct, an atom of §2.1 (`:sqrt` for a power scale of exponent 0.5) |
| `Macaw.Draw.Scale.kinds/0` | the thirteen kinds, in the order of §2.1 |

Every refusable facade function has its `!` twin (`log!/1`, `domain!/2`, …).

### 3.2 Building a scale in one call {#scales-new}

**`Macaw.Draw.Scale.new(kind, opts)`** builds a scale from a kind (atom or string, §1.3) and a keyword list or a map of options, checking every option at once: `{:ok, scale}`, or `{:error, faults}` with **every** fault at its key, ordered by path. This is what a coordinate model calls when it realizes the scales of a frame document once per document change ([03-coordinates.md](03-coordinates.md)), so a document's every bad scale option is reported in one pass rather than the first one failing a pipe of setters. An option's key may be its atom or its string, read by spelling.

| Option | Kinds | Value |
|---|---|---|
| `domain` | all | as the kind's `domain/2` takes |
| `range` | all | as the kind's `range/2` takes |
| `clamp` | the clamping kinds (§2.4) | a boolean |
| `base` | `:log` | a number above 0, not 1 |
| `exponent` | `:power` | a number |
| `constant` | `:symlog` | a number above 0 |
| `zone` | `:time` | an IANA name or `nil` (§8.4) |
| `unknown` | `:ordinal` | any term |
| `padding`, `padding_inner`, `padding_outer`, `align`, `round` | `:band` | §10.2 |
| `interpolator` | `:sequential`, `:diverging` | §14.2 |

An option the kind does not take is `{[key], :unknown_key}`; options that are no keyword list or map are `{[], {:type, :options}}`; an unknown kind is `{[], {:unknown, :kind, spelling}}`. `new!/2` raises the faults.

```test:scales-new-builder
new/2 builds each kind from its options, a string kind and string keys read by spelling, and equals the setters' result; every bad option is a fault at its key in one answer, an option the kind does not take is unknown_key, and new!/2 raises exactly those faults
```

### 3.3 Mapping a packed column {#scales-apply-column}

**`Macaw.Draw.Scale.apply_column(scale, column)` maps a packed column to a pixel binary in one pass** (macaw_frame#62): the column as macaw_data's packed readers hand it on ([macaw_data spec/01 §1.1.6](https://github.com/dcoai/macaw_data/blob/main/spec/01-sources.md#sources-table-packed)), the answer a binary of float64 slots, so data stays columnar and uncopied from a delivery to its pixels and no list is built:

- **The column** is a buffer of macaw_data's encoding table: `{form, data}` with every slot present, `{form, data, validity}` with its bitmap (least-significant bit first, a set bit present), or a piece `{{form, data, validity}, offset, count}` as `Table.packed/2` and `window/4` answer it, its run the slots `offset` to `offset + count - 1`. `form` is `:int64` or `:float64`, every slot 8 bytes little-endian. A time scale reads int64 slots as integer microseconds since the epoch (§8.2) and places no float.
- **The answer** is a **pixel binary**: float64 little-endian, one slot for each of the run's, each exactly `apply/2` of that slot's value as a float, bit for bit, and a quiet NaN where the value is missing or `apply/2` answers no number (an instant past the years a `DateTime` holds, a band's value outside its domain). A reader matching float slots skips a NaN, so a missing reading never reads as a number.
- **Its cost** is the bare arithmetic on a linear or time scale: the domain's and range's differences taken once, a float written straight into the binary, no term made a row; every other scale maps each value through its own `apply/2`. A column with no missing slot is never copied after the pass; missing slots are written from the bitmap, read a byte at a time.
- Anything that is no such column is `{:error, [{[1], {:type, :column}}]}`, and a scale that is none `{[], {:type, :scale}}` (§1.2).

```test:scales-apply-column-rule
over generated int64 and float64 columns with missing values, whole and as window pieces at every offset, apply_column/2 of every continuous and discrete scale equals mapping apply/2 over the decoded values, bit for bit, NaN where apply/2 answers no number or the value is missing; a time scale reads int64 as microseconds and places no float; a value that is no column is a type fault at it
```

```test:scales-apply-column-cost
apply_column/2 maps 100,000 int64 values through a linear scale, and 100,000 microsecond instants through a time scale, in under 1.2 reductions a value, building no list
```

## 4. `Macaw.Draw.Scale.Linear` {#scales-linear}

### 4.1 Struct {#scales-linear-struct}

`%Macaw.Draw.Scale.Linear{domain: [0, 1], range: [0, 1], clamp?: false}`.

### 4.2 Semantics {#scales-linear-semantics}

(visualize spec/03 §3.2, D-17, D-308)

- **`apply/2`:** `t = normalize(v, d0, d1)`; clamped to `[0, 1]` when `clamp?`; the result is `r0 + t · (r1 − r0)`, always a float. A value that is not a number is `nil`.
- **`invert/2`:** `t = normalize(v, r0, r1)`; the result is `d0 + t · (d1 − d0)`. Never clamps.
- **`ticks/2`** (count `n`): `Macaw.Draw.Ticks.ticks(d0, d1, n)`, the one tick rule (§16). Its factor thresholds are d3's `√2`, `√10` and `√50`; visualize's linear scale used `1.5`, `3` and `7` until #878, so `[0, 1]` at count 7 stepped by `0.1` where d3 steps by `0.2` (visualize D-308). No rounding pass follows: a decimal tick is the double nearest its decimal by construction (§16).
- **`nice/1`:** `Macaw.Draw.Ticks.nice(d0, d1, 10)` (§16): the domain widened to whole steps until the step settles, as floats, in its own orientation (`[10.3, 0.2]` becomes `[11, 0]`).
- A descending domain yields the same ticks in descending order. A degenerate domain (`d0 == d1`) yields `[d0]` from `ticks/2` and leaves `nice/1` unchanged.

```test:scales-linear-map
apply interpolates to a float and clamps t when asked, invert is its inverse and never clamps, and a non-number applies to nil
```

```test:scales-linear-ticks
ticks and nice are Ticks.ticks/3 and Ticks.nice/3 over the domain: [0, 1] at count 7 steps by 0.2, never outside the domain and [] when no multiple lies inside; a descending domain gives them descending and nice keeps it descending ([10.3, 0.2] to [11, 0]); a degenerate domain gives [d0] and nice leaves it unchanged
```

### 4.3 Functions {#scales-linear-functions}

| Function | Contract |
|---|---|
| `new/0` | the default struct |
| `domain/2` | sets the domain, two numbers: `{:ok, scale}` or `{:error, faults}` (§2.2) |
| `range/2` | sets the range, two numbers: `{:ok, scale}` or `{:error, faults}` |
| `clamp/2` | sets `clamp?`; answers the struct |
| `apply/2`, `invert/2` | §4.2; a float or `nil` |
| `ticks/2` | the tick rule's ticks over the domain (§16) |
| `nice/1` | the tick rule's nice at count 10 (§16), keeping the domain's orientation |
| `padding/2` | identity |
| `bandwidth/1` | `0` |

## 5. `Macaw.Draw.Scale.Log` {#scales-log}

### 5.1 Struct {#scales-log-struct}

`%Macaw.Draw.Scale.Log{domain: [1, 10], range: [0, 1], base: 10, clamp?: false}`.

### 5.2 Semantics {#scales-log-semantics}

Every logarithm is `log(x) / log(base)` (visualize spec/03 §4.2, D-17).

- **`domain/2`** requires both bounds `> 0`: a bound at or below zero is `{[i], {:not_positive, value}}` at its index.
- **`apply/2`:** a value `> 0` maps by `t = (log v − log d0) / (log d1 − log d0)`, clamped to `[0, 1]` when `clamp?`, to `r0 + t · (r1 − r0)`. **A value at or below zero answers `nil`** (visualize raised `FunctionClauseError`): it has no position on a log axis, and the layer draws nothing for it.
- **`invert/2`:** `t = normalize(v, r0, r1)`; the result is `base ^ (log d0 + t · (log d1 − log d0))`.
- **`ticks/2`** (count `n`) are d3-scale's log ticks. With `i = log d0` and `j = log d1` (swapped, and the result reversed, when descending): when the base is an integer and `j − i < n`, every `k · base^e` for `1 ≤ k < base` and `e` from `⌊i⌋` to `⌈j⌉` that lies inside the domain (`1, 2, … 9, 10, 20, …`), and, when that yields fewer than `n / 2` values, `Macaw.Draw.Ticks.ticks/3` over the domain instead; otherwise `Ticks.ticks(i, j, min(j − i, n))`, the count the real number d3 passes (visualize D-308; visualize rounded it up with `⌈j − i⌉` before #878), mapped through `base^e`, so many decades thin to about `n` powers. Negative exponents divide (`3 / 10`, not `3 · 0.1`), and bases 10 and 2 use exact logarithms, so the values print as the decimals they are. A sub-decade domain yields linear ticks rather than `[]`; a count of 1 may still yield `[]` when no multiple of the step lies inside the domain.
- **`nice/1`:** the domain becomes `[base^⌊log d0⌋, base^⌈log d1⌉]`.

```test:scales-log-map
a log scale maps positive values by the log of its base, clamps when asked, inverts by the power; a non-positive domain bound is a fault at its index and a non-positive value applies to nil
```

```test:scales-log-ticks
within fewer decades than the count the ticks are the multiples k·base^e inside the domain, falling back to linear ticks when they number under half the count; across many decades they thin to about count powers; 0.3 prints as 0.3; nice extends to integer powers
```

### 5.3 Functions {#scales-log-functions}

| Function | Contract |
|---|---|
| `new/0` | `new(10)` unwrapped: the default struct |
| `new/1` | a log scale of the base, a number `> 0` and `≠ 1`: `{:ok, scale}`, or `{:error, [{[], {:log_base, base}}]}` |
| `domain/2` | sets the domain, both bounds positive: `{:ok, scale}` or `{:error, faults}` |
| `range/2` | sets the range: `{:ok, scale}` or `{:error, faults}` |
| `clamp/2` | sets `clamp?` |
| `apply/2`, `invert/2` | §5.2 |
| `ticks/2` | d3's log ticks |
| `nice/1` | extends the domain to integer powers of the base |
| `padding/2`, `bandwidth/1` | identity, `0` |

## 6. `Macaw.Draw.Scale.Power` {#scales-power}

### 6.1 Struct {#scales-power-struct}

`%Macaw.Draw.Scale.Power{domain: [0, 1], range: [0, 1], exponent: 1, clamp?: false}`. `domain/2` and `range/2` take a two-element list or a two-tuple and store a list (visualize D-15).

### 6.2 Semantics {#scales-power-semantics}

With `e` the exponent and `T(x) = sign(x) · |x|^e` (d3's signed power), inverse `T⁻¹(y) = sign(y) · |y|^(1/e)` (visualize spec/03 §5.2):

- **`apply/2`:** `D = T(d1) − T(d0)`; `t = 0.5` if `D == 0`, else `(T(v) − T(d0)) / D`; the result is `r0 + t · (r1 − r0)`, clamped to the range's bounds in either order when `clamp?`. A domain that includes negatives maps symmetrically: on `[−10, 10]` with `e = 2`, `−5` and `5` sit `0.125` either side of the midpoint.
- **`invert/2`:** `t = normalize(v, r0, r1)`; the result is `T⁻¹(T(d0) + t · D)`, negative when the domain value is.
- **`ticks/2`** are `Linear.ticks/2` over `[d0, d1]` (linear in the domain, not in the transformed space); **`nice/1`** is `Linear.nice/1`'s domain.
- **`sqrt/0`** is `new/0` with exponent 0.5; its kind is `:sqrt`.

```test:scales-power-signed
a power scale maps by the signed power, symmetrically about zero, clamps its output when asked, inverts with the sign, ticks and nices linearly; sqrt is exponent 0.5 and reports kind :sqrt
```

### 6.3 Functions {#scales-power-functions}

| Function | Contract |
|---|---|
| `new/0` | exponent 1 |
| `sqrt/0` | exponent 0.5 |
| `domain/2`, `range/2` | a two-element list or tuple, stored as a list: `{:ok, scale}` or `{:error, faults}` |
| `exponent/2` | sets the exponent, a number; answers the struct |
| `clamp/2` | sets `clamp?` |
| `apply/2`, `invert/2` | §6.2 |
| `ticks/2`, `nice/1` | `Linear`'s over the domain |
| `padding/2`, `bandwidth/1` | identity, `0` |

## 7. `Macaw.Draw.Scale.Symlog` {#scales-symlog}

### 7.1 Struct {#scales-symlog-struct}

`%Macaw.Draw.Scale.Symlog{domain: [−1, 1], range: [0, 1], constant: 1, clamp?: false}`; a list or a tuple for `domain/2` and `range/2`, stored as lists.

### 7.2 Semantics {#scales-symlog-semantics}

The transform is `S(x) = sign(x) · ln(1 + |x| / c)`, inverse `S⁻¹(y) = sign(y) · c · (e^{|y|} − 1)`, `c` the constant, `> 0` (visualize spec/03 §6.2, D-17).

- **`apply/2`:** `t = (S(v) − S(d0)) / (S(d1) − S(d0))` (`0.5` when the denominator is zero); the result is `r0 + t · (r1 − r0)`, clamped to the range's bounds when `clamp?`.
- **`invert/2`:** `t = normalize(v, r0, r1)`; `S⁻¹(S(d0) + t · (S(d1) − S(d0)))`.
- **`nice/1`:** `Linear.nice/1`'s domain.
- **`ticks/2`** (count `n`): with `lo = min(d0, d1)` and `hi = max(d0, d1)`, the ascending, de-duplicated union of: negated decades `−c · 10^k` for `k` in `0, s, 2s, … ≤ ⌈log10(−lo / c)⌉` (only when `lo < 0`); `0` when `lo ≤ 0 ≤ hi`; and decades `c · 10^k` for `k` up to `⌈log10(hi / c)⌉` (only when `hi > 0`), every candidate filtered to `[lo, hi]`. The stride is `s = max(1, ⌊⌈log10(bound / c)⌉ / n⌋)`. The decades start at `c`, where the log region begins; with `c = 1` they are the powers of ten. A domain that contains no decade yields `[]`.

```test:scales-symlog-rule
symlog maps and inverts through its transform with zero and negatives in the domain; its ticks are the signed decades of the constant and zero, strided to about the count; a constant at or below zero is refused
```

### 7.3 Functions {#scales-symlog-functions}

| Function | Contract |
|---|---|
| `new/0` | the default struct |
| `domain/2`, `range/2` | a two-element list or tuple: `{:ok, scale}` or `{:error, faults}` |
| `constant/2` | the transition constant, a number `> 0`: `{:ok, scale}` or `{:error, [{[], {:not_positive, c}}]}` |
| `clamp/2` | sets `clamp?` |
| `apply/2`, `invert/2`, `ticks/2`, `nice/1` | §7.2 |
| `padding/2`, `bandwidth/1` | identity, `0` |

## 8. `Macaw.Draw.Scale.Time` {#scales-time}

### 8.1 Struct {#scales-time-struct}

`%Macaw.Draw.Scale.Time{domain: nil, range: [0, 1], clamp?: false, zone: nil}`. A scale whose domain is `nil` applies every value to `nil` and has no ticks. `zone` is the display zone (§8.4), an IANA name such as `"America/New_York"`, or `nil` for UTC.

### 8.2 Values {#scales-time-values}

Domain bounds and `apply/2` arguments may be a **`DateTime`**, a **`NaiveDateTime`**, a **`Date`**, or an **integer**, mixed freely. **Each is reduced to Unix microseconds**, an integer (visualize spec/03 §7.2):

- a `DateTime` by `DateTime.to_unix(dt, :microsecond)`; a `NaiveDateTime` as if UTC; a `Date` as midnight UTC (days since 1970-01-01 × 86,400,000,000);
- **an integer as microseconds since the Unix epoch**, as it is, which is what a packed time column holds (macaw_data `Table.Chunk.instants/4`, read for a whole table by `Macaw.Data.Derived.Columns.instants/2`), so a layer maps a packed column's instants without building one struct per row (macaw#334 §9);
- **no precision is discarded.** macaw_data's time columns are integer microseconds, and a scale that floored them to seconds would draw two readings 400 ms apart at one position. visualize reduces every value to whole Unix seconds, flooring an instant by 1,000,000 (visualize D-262, its `Scale.Time.apply_instants/2`); this scale does not.

Any other value applies to `nil` (visualize D-306). `invert/2`, `ticks/2` and `nice/1` produce `DateTime` values in the scale's zone, **UTC** when it has none, whatever the domain's type; `invert/2` rounds to the nearest microsecond and answers a `DateTime` of microsecond precision. The reduction never depends on the zone: a zone changes where ticks fall and how values print, never where a value is drawn.

**A column maps in one call.** `apply_instants(scale, instants)` maps a list of integer microseconds, `nil` where a reading is missing, to a list of positions and `nil`s, each exactly `apply/2` of that instant, the domain's ends reduced once for the list rather than once per value (visualize's `apply_instants/2`, D-262, without its flooring). It is not part of the protocol: it is what a layer's channel reads a packed time column through ([04-layer-kinds.md](04-layer-kinds.md)).

```test:scales-time-values-rule
DateTime, NaiveDateTime, Date and integer microseconds reduce to the same Unix microseconds for the same instant and map alike; two instants 400 ms apart map to distinct positions; any other value applies to nil; invert, ticks and nice answer DateTime in the scale's zone, UTC without one, invert at microsecond precision
```

```test:scales-time-instants
apply_instants over generated lists of integer microseconds and nils equals Enum.map with apply/2, nil for nil, clamped alike, and reads the domain's ends once
```

### 8.3 Semantics {#scales-time-semantics}

- **`apply/2`:** linear interpolation over Unix microseconds, exactly as `Linear.apply/2`, clamping `t` when `clamp?`.
- **`ticks/2`** (count `n`): the interval is chosen as §8.3.1 says from `span_seconds / max(n, 1)`, `span_seconds` the span in microseconds over 1,000,000, a float; the ticks are every boundary of that interval (§8.3.2) from `ceil(d0)` up to and including `d1`. Every tick lies on a boundary inside `[d0, d1]`; the first never precedes `d0`. A descending domain gives them descending; a degenerate domain gives `[d0]` when `d0` is a whole second. The finest boundary is a whole second (§8.3.1), so a domain spanning less than a second holds at most one tick; sub-second intervals are not specified.
- **`nice/1`:** the interval for count 10, and the domain becomes `[floor(d0), ceil(d1)]` (`[ceil(d0), floor(d1)]` descending). A domain already on boundaries is unchanged.
- **`interval/2`** (`span_seconds, count`) exposes the choice, for a caller that formats ticks by their interval (§18.1); it is not part of the protocol.

This is d3-time's model (visualize D-16), with Monday-based weeks.

#### 8.3.1 The interval table {#scales-time-intervals}

An interval is `{unit, n}`: `n` units per step. The candidates, with the nominal seconds one step spans (30-day months, 365-day years):

| Interval | Seconds | Boundary |
|---|---|---|
| `{:second, 1}`, `{:second, 5}`, `{:second, 15}`, `{:second, 30}` | 1, 5, 15, 30 | Unix seconds that are a multiple of `n` |
| `{:minute, 1}`, `{:minute, 5}`, `{:minute, 15}`, `{:minute, 30}` | 60, 300, 900, 1800 | Unix seconds that are a multiple of `60·n` |
| `{:hour, 1}`, `{:hour, 3}`, `{:hour, 6}`, `{:hour, 12}` | 3600, 10800, 21600, 43200 | Unix seconds that are a multiple of `3600·n` (aligned to midnight UTC) |
| `{:day, 1}`, `{:day, 2}` | 86400, 172800 | midnight UTC of a day of the month `d` with `(d − 1) mod n = 0` (two-day ticks restart on the 1st) |
| `{:week, 1}` | 604800 | Monday 00:00 UTC |
| `{:month, 1}`, `{:month, 3}` | 2592000, 7776000 | 00:00 UTC on the 1st of a month `m` with `(m − 1) mod n = 0` |
| `{:year, 1}` | 31536000 | 00:00 UTC on 1 January |
| `{:year, k}`, `k > 1` | `k · 31536000` | 00:00 UTC on 1 January of a year `y` with `y mod k = 0` |

**Selection**, with `target = span_seconds / max(n, 1)`: of the two rows whose seconds bracket `target`, the one closer in ratio (`target / below < above / target` picks the row below); a `target` under one second picks `{:second, 1}`. Above one year the interval is `{:year, k}` with `k = max(1, round(f · 10^⌊log10 raw⌋))` for `raw = span_years / n` and `f` from the tick rule's thresholds (`10` if `raw / 10^⌊log10 raw⌋ ≥ √50`, `5` if `≥ √10`, `2` if `≥ √2`, else `1`), so 24 years at count 10 step by 2 and three centuries by 20. `f · 10^⌊log10 raw⌋` is `Ticks.step(0, span_years, n)` (§16), which is what computes it: no other module computes a nice step (visualize spec/03 §1.5, §7.3, D-308). Neighboring rows differ by at most 4.3×, so the tick count is within about 2.2× of `n` either way.

#### 8.3.2 Snapping {#scales-time-snapping}

`floor(t)` is the latest boundary at or before `t`; `ceil(t)` is `floor(t)` when `t` is a boundary, else the next one. Stepping from a boundary: sub-day intervals add `n` units of seconds; `{:day, n}` adds `n` days, or moves to the 1st of the next month when that would pass the month's end; `{:week, 1}` adds seven days; `{:month, n}` adds `n` calendar months; `{:year, k}` adds `k` years. Month arithmetic clamps the day to the target month's length (31 January + 1 month is the last day of February), so no step constructs an invalid date; ticks themselves always land on the 1st. This describes a scale without a zone; a zoned scale reads every boundary in its zone's local calendar (§8.4).

```test:scales-time-ticks
the interval is the bracketing row closer in ratio, {:second, 1} below a second and a nice multiple of years above one; every tick is a boundary inside the domain, the first never before d0; two-day ticks restart on the 1st; month steps clamp the day; nice extends to the count-10 interval's boundaries; d3-time's reference cases hold
```

### 8.4 The display zone {#scales-time-zone}

`zone(scale, name)` sets the zone the scale's ticks are counted in and its values are shown in (visualize #447). The name is an IANA zone, looked up in the host's configured `Calendar.TimeZoneDatabase` through `DateTime.shift_zone/3` and `DateTime.new/4`; the library takes no time zone dependency (visualize D-115). `zone(scale, nil)` removes it.

**Storage does not change.** Values reduce to Unix microseconds exactly as §8.2 says, so `apply/2` is the same function with or without a zone and a position stays linear in real time: a 25-hour day is drawn 25/24 as wide as a 24-hour one. The interval of §8.3.1 is chosen from the span in real seconds.

**Boundaries are local.** With a zone, the boundary column of §8.3.1 is read in the zone's local calendar, the wall-clock time `DateTime.shift_zone/3` gives each instant:

- `{:second, n}`, `{:minute, n}`, `{:hour, n}`: every **real instant** whose local time has the second, or the minute and second, at zero and the field (second, minute or hour of the local day) a multiple of `n`. Across a transition back, the repeated local hour yields its boundaries twice, at distinct instants, in instant order (`01:00 EDT`, then `01:00 EST`); across a transition forward, the skipped local hour's boundaries do not exist and are absent. In a zone whose offset is not a whole hour (`Asia/Kolkata`, `+05:30`; `Asia/Kathmandu`, `+05:45`) the hour boundaries are the local hours.
- `{:day, n}`, `{:week, 1}`, `{:month, n}`, `{:year, k}`: the **local midnight** of every boundary date, the dates chosen by §8.3.2's arithmetic on local dates. A day containing a transition is 23 or 25 hours long and its ticks are spaced accordingly. A local midnight a transition skips is the first instant of that day; one a transition repeats is the earlier instant.

`floor`, `ceil` and the step follow the same reading, so `nice/1` extends to local boundaries. `ticks/2`, `nice/1` and `invert/2` answer `DateTime` values in the zone. Without a zone each is byte for byte what §8.2 and §8.3 say.

**An unknown zone is refused, as a value.** `zone/2` checks the name against the host's database and answers `{:ok, scale}`, or `{:error, [{[], {:zone, name, reason}}]}` with `reason` `:time_zone_not_found` for a name the database does not know, or `:utc_only_time_zone_database` for a host with no database configured. visualize raised `ArgumentError`; the fault is the same, as a value. **There is no fallback to UTC:** a host that asked for New York and silently got UTC would draw every day tick four or five hours from midnight. `check_zone/1` answers `:ok` or `{:error, reason}`, which is what the frame document's validator reports ([02-document.md](02-document.md)).

`local(scale, value)` is a value as the scale shows it: a time value reduced as §8.2 says and shifted to the zone, or the value itself when the scale has none. An axis that formats explicit tick values passes them through it, so its labels read local time like the ticks it computes (§18.1).

```test:scales-time-zone-rule
a zoned scale applies exactly as the unzoned one; its hour ticks follow local hours across both DST transitions and in half-hour zones, its day ticks fall on local midnights with 23- and 25-hour days, nice extends to local boundaries, invert answers a DateTime in the zone; an unknown name and a UTC-only database are faults naming the zone, never a fallback to UTC
```

### 8.5 Functions {#scales-time-functions}

| Function | Contract |
|---|---|
| `new/0` | `domain: nil`, no zone |
| `domain/2` | two time values of §8.2: `{:ok, scale}` or `{:error, faults}`, an element of another kind `{[i], {:type, :time}}` |
| `range/2` | two numbers: `{:ok, scale}` or `{:error, faults}` |
| `clamp/2` | sets `clamp?` |
| `apply/2` | a float, or `nil` (§8.2) |
| `apply_instants/2` | `apply_instants(t(), [integer() \| nil]) :: [float() \| nil]`: a list of integer microseconds mapped as `apply/2` maps each (§8.2) |
| `invert/2` | a `DateTime` in the zone at microsecond precision |
| `ticks/2` | the boundaries of the chosen interval inside the domain, `DateTime` in the zone |
| `nice/1` | extends to the count-10 interval's boundaries |
| `interval/2` | `interval(span_seconds, count) :: {unit, pos_integer()}` (§8.3.1) |
| `zone/2` | §8.4: `{:ok, scale}` or `{:error, faults}` |
| `check_zone/1` | `:ok`, `{:error, :time_zone_not_found}` or `{:error, :utc_only_time_zone_database}` |
| `local/2` | a time value as the scale shows it (§8.4) |
| `padding/2`, `bandwidth/1` | identity, `0` |

## 9. `Macaw.Draw.Scale.Ordinal` {#scales-ordinal}

### 9.1 Struct {#scales-ordinal-struct}

`%Macaw.Draw.Scale.Ordinal{domain: [], range: [], unknown: nil}`.

### 9.2 Semantics {#scales-ordinal-semantics}

(visualize spec/03 §8.2, D-122)

- **`apply/2`:** `unknown` when the range is empty. Otherwise the index `i` of the first domain element equal (`==`) to the value, else of the first element **of the same spelling** (`Macaw.Base.Names.same?/2`: an atom and the string of its name are one category), so a row's `:ok` finds a document's `"ok"` (visualize spec/14 §9.4, #982); when neither is found, `unknown`; else `Enum.at(range, rem(i, length(range)))`: the range **cycles** when the domain is longer. The domain is never extended implicitly.
- `invert/2` is `nil`; `ticks/2` is the domain (the count ignored); `nice/1`, `clamp/2` and `padding/2` are identity; `bandwidth/1` is `0`.
- **`unknown` is d3's `scaleOrdinal.unknown`** without d3's implicit default: `nil` means "no value", and the caller decides what that draws. A scale used for color gives it a color, so a value outside the domain is still drawn, as *not one of the categories*; which color is the frame document's choice ([02-document.md](02-document.md)), visualize's being the theme's `axis` slot. A `nil` value is outside every domain a coordinate model infers, since inference drops `nil`s, so here it maps to `unknown`; the frame reads a `nil` as no value at all and paints nothing.

**The lookup is a map, built once.** `domain/2` stores, beside the list, each category's first index in a map keyed by the category (an integral float keyed as its integer, as `==` equates them), and a second map keyed by `Macaw.Base.Names.category/1` of each category for the spelling match, so `apply/2` costs two map reads at most whatever the domain's length, as `Band`'s does (§10.3). visualize's ordinal searched the list linearly per call, twice on a miss.

```test:scales-ordinal-rule
apply finds the first equal domain element and cycles the range; an absent value and an empty range give unknown; ticks are the domain; 1 finds 1.0; apply over a 1,000-category domain costs the reductions of one over 10
```

```test:scales-ordinal-spelling
over a domain of strings, an atom of the same name applies as the string does, and over a domain of atoms a string does; an exact match wins over a spelling match when both are in the domain; nil, true and false match only themselves
```

### 9.3 Functions {#scales-ordinal-functions}

| Function | Contract |
|---|---|
| `new/0` | the default struct |
| `domain/2` | sets the domain, a list of any terms; answers the struct |
| `range/2` | sets the range, a list; answers the struct |
| `unknown/2` | sets the value for inputs not in the domain (default `nil`); answers the struct |
| `apply/2` | category lookup with a cycling range |
| `invert/2` | `nil` |
| `ticks/2` | the domain |
| `nice/1`, `clamp/2`, `padding/2` | identity |
| `bandwidth/1` | `0` |

## 10. `Macaw.Draw.Scale.Band` {#scales-band}

### 10.1 Struct {#scales-band-struct}

`%Macaw.Draw.Scale.Band{domain: [], range: [0, 1], padding_inner: 0, padding_outer: 0, align: 0.5, round?: false, slots: %{}, layout: {0, 0, 0, false}}`.

`slots` and `layout` are derived, never set: every setter of §10.2 and `domain/2` and `range/2` lays the bands out again (d3-scale's `rescale`) and stores the result. `layout` is `{start, step, bandwidth, reverse}` of §10.3 and `slots` maps each category to its band's slot along the ascending range, so a scale is built once and read many times (visualize #809, D-202). `inspect/1` leaves both out. A struct built by hand rather than by the setters has no slots and places nothing.

### 10.2 Setters and their checks {#scales-band-setters}

| Setter | Holds | Refused as |
|---|---|---|
| `padding/2` | `0 ≤ p < 1`; sets both inner and outer | `{[], {:range, :padding, p}}` |
| `padding_inner/2` | `0 ≤ p < 1` | `{[], {:range, :padding_inner, p}}` |
| `padding_outer/2` | `p ≥ 0`, no upper bound | `{[], {:range, :padding_outer, p}}` |
| `align/2` | `0 ≤ a ≤ 1` | `{[], {:range, :align, a}}` |
| `round/2` | a boolean | — (answers the struct) |

Each refusable setter answers `{:ok, scale}` or `{:error, [fault]}`; visualize failed the guard with `FunctionClauseError`.

### 10.3 Band math {#scales-band-math}

d3-scale's `rescale` (visualize spec/03 §9.3, D-17). With `n = length(domain)`, `pi = padding_inner`, `po = padding_outer`, `reverse = r1 < r0`, `lo = min(r0, r1)`, `hi = max(r0, r1)`:

- `n == 0`: `bandwidth = 0`, `step = 0`, every position `nil`.
- Otherwise `step = (hi − lo) / max(1, n − pi + 2·po)`, floored when `round?`; `start = lo + (hi − lo − step · (n − pi)) · align`; `bandwidth = step · (1 − pi)`; when `round?`, `start` and `bandwidth` are rounded (from the floored step), so every position is an integer-valued float.
- The position of the category at index `i` is `start + i · step`, or `start + (n − 1 − i) · step` when `reverse`: a descending range lays the bands out in reverse, `step` and `bandwidth` positive.
- `step/1` is `step`; `bandwidth/1` is `bandwidth`.

**`apply/2`, `bandwidth/1` and `step/1` cost the same whatever the domain's length** (visualize #809): `apply/2` reads the category's slot from `slots` and answers `start + slot · step`; nothing of the domain is walked and nothing of the layout recomputed per call. A category repeated in the domain keeps its first index's slot, and categories equal by `==` are one category: an integral float is looked up as its integer, so `1` finds `1.0` and `-0.0` finds `0`. `apply/2` answers `nil` for a value not in the domain. `ticks/2` is the domain; `invert/2` is `nil`; `nice/1` and `clamp/2` are identity. Under `round?` the rounded start plus the rounded bandwidth may overshoot the range by under one unit, as in d3.

```test:scales-band-math-rule
bands follow d3's rescale for every padding, align and round, a descending range reversing the order with positive step and bandwidth; an empty domain places nothing; a padding out of its bounds is a fault; apply over a 1,000-category domain costs the reductions of one over 10, a repeated category keeps its first slot and 1 finds 1.0
```

### 10.4 Functions {#scales-band-functions}

| Function | Contract |
|---|---|
| `new/0` | the default struct |
| `domain/2` | sets the categories, any list; answers the struct |
| `range/2` | two numbers: `{:ok, scale}` or `{:error, faults}` |
| `padding/2`, `padding_inner/2`, `padding_outer/2`, `align/2` | §10.2 |
| `round/2` | enables rounding |
| `apply/2` | the band's start, or `nil` |
| `invert/2` | `nil` |
| `bandwidth/1` | the band's width |
| `step/1` | the distance between adjacent band starts |
| `ticks/2` | the domain |
| `nice/1`, `clamp/2` | identity |

## 11. `Macaw.Draw.Scale.Quantile` {#scales-quantile}

### 11.1 Struct {#scales-quantile-struct}

`%Macaw.Draw.Scale.Quantile{domain: [], range: [], thresholds: []}`. `thresholds` is derived and never set.

### 11.2 Semantics {#scales-quantile-semantics}

(visualize spec/03 §10.2)

- `domain/2` takes the samples, numbers, sorts them ascending and recomputes the thresholds; an element that is not a number is `{[i], {:type, :number}}`. `range/2` stores the list and recomputes.
- Thresholds exist only when both are non-empty and `n = length(range) > 1`: for `i` in `1 … n−1`, the `p = i/n` quantile of the sorted samples by linear interpolation at the fractional index `p · (len − 1)`.
- **`apply/2`:** `nil` when the range is empty; the first range element when there are no thresholds; otherwise the range element at the count of thresholds `≤ value` (half-open buckets `[t_{k−1}, t_k)`), so a value at or above the last threshold reaches the last element. A value that is not a number is `nil`.
- **`invert_extent/2`:** `nil` when the domain or range is empty or the value is not in the range; otherwise `{lo, hi}`, `lo` the first sample (bucket 0) or `t_{k−1}`, `hi` the last sample (last bucket) or `t_k`.
- `quantiles/1` is the thresholds; `ticks/2` the same (count ignored). `invert/2` is `nil`; `nice/1`, `padding/2`, `clamp/2` identity; `bandwidth/1` `0`.

```test:scales-quantile-rule
thresholds are the interior quantiles by linear interpolation; apply counts thresholds at or below the value; invert_extent gives the sample bounds of a bucket and nil for an element not in the range; a non-number sample is a fault at its index
```

### 11.3 Functions {#scales-quantile-functions}

| Function | Contract |
|---|---|
| `new/0` | the default struct |
| `domain/2` | the samples, sorted on entry: `{:ok, scale}` or `{:error, faults}` |
| `range/2` | the output list; answers the struct |
| `apply/2` | the bucket's range element |
| `invert_extent/2` | `{lo, hi}` or `nil` |
| `quantiles/1` | the `n − 1` interior thresholds |
| `invert/2` | `nil` |
| `ticks/2` | `quantiles/1` |
| `nice/1`, `padding/2`, `clamp/2` | identity |
| `bandwidth/1` | `0` |

## 12. `Macaw.Draw.Scale.Quantize` {#scales-quantize}

### 12.1 Struct {#scales-quantize-struct}

`%Macaw.Draw.Scale.Quantize{domain: [0, 1], range: []}`; `domain/2` takes a list or a tuple and stores a list.

### 12.2 Semantics {#scales-quantize-semantics}

With `n = length(range)` and `step = (d1 − d0) / n` (visualize spec/03 §11.2):

- **`apply/2`:** `nil` for an empty range or a non-number; `t = (v − d0) / (d1 − d0)` (`0` if degenerate), clamped to `[0, 1]`; bucket `min(⌊t · n⌋, n − 1)`. Values outside the domain map to the first or last element: always clamped.
- `ticks/2` is `thresholds/1` (count ignored); `invert/2` `nil`; `nice/1`, `padding/2`, `clamp/2` identity; `bandwidth/1` `0`.
- **`invert_extent/2`:** `nil` for an empty range or an unknown value; else `{d0 + k·step, d0 + (k+1)·step}`.
- **`thresholds/1`:** `[]` for an empty or one-element range; else `d0 + k·step` for `k` in `1 … n−1`.
- **`bucket_count/1`** is `length(range)`.

```test:scales-quantize-rule
apply buckets uniformly and always clamps; thresholds are the n−1 interior boundaries, [] for fewer than two elements; invert_extent gives a bucket's sub-interval
```

### 12.3 Functions {#scales-quantize-functions}

| Function | Contract |
|---|---|
| `new/0` | the default struct |
| `domain/2` | two numbers as a list or tuple: `{:ok, scale}` or `{:error, faults}` |
| `range/2` | the output list; answers the struct |
| `apply/2`, `invert_extent/2`, `thresholds/1`, `bucket_count/1` | §12.2 |
| `invert/2` | `nil` |
| `ticks/2` | `thresholds/1` |
| `nice/1`, `padding/2`, `clamp/2` | identity |
| `bandwidth/1` | `0` |

## 13. `Macaw.Draw.Scale.Threshold` {#scales-threshold}

### 13.1 Struct {#scales-threshold-struct}

`%Macaw.Draw.Scale.Threshold{domain: [], range: []}`. The range should hold one more element than the domain.

### 13.2 Semantics {#scales-threshold-semantics}

(visualize spec/03 §12.2)

- `domain/2` takes the thresholds, numbers, and sorts them ascending; an element that is not a number is `{[i], {:type, :number}}`. `range/2` stores the list unchecked.
- **`apply/2`:** `nil` for an empty range or a non-number; otherwise `Enum.at(range, k)`, `k` the number of thresholds `≤ value` (binary search; a value equal to a threshold falls in the upper bucket). A range shorter than `length(domain) + 1` gives `nil` for the highest buckets.
- `ticks/2` is the domain (count ignored); `invert/2` `nil`; `nice/1`, `padding/2`, `clamp/2` identity; `bandwidth/1` `0`.
- **`invert_extent/2`:** `nil` for an empty range or an unknown value; bucket 0 → `{:neg_infinity, t_0}` (`{:neg_infinity, :infinity}` with no thresholds); the last bucket → `{t_last, :infinity}`; a middle one → `{t_{k−1}, t_k}`.
- **`thresholds/1`** is the domain.
- **`copy_with_domain/3`** (`scale, data, n`; `n` read as at least 1, §1.4) sorts the numbers of `data` and sets the domain to the de-duplicated values at indices `⌊i · len / (n + 1)⌋` (capped at `len − 1`) for `i` in `1 … n`; `[]` for empty data. The range is untouched. A non-number in `data` is `{[i], {:type, :number}}`.

```test:scales-threshold-rule
apply counts thresholds at or below the value by binary search, equal falling upper; a short range gives nil for the top buckets; invert_extent gives infinite ends; copy_with_domain picks n de-duplicated thresholds at even ranks
```

### 13.3 Functions {#scales-threshold-functions}

| Function | Contract |
|---|---|
| `new/0` | the default struct |
| `domain/2` | the thresholds, sorted on entry: `{:ok, scale}` or `{:error, faults}` |
| `range/2` | the output list; answers the struct |
| `apply/2`, `invert_extent/2`, `thresholds/1` | §13.2 |
| `copy_with_domain/3` | `{:ok, scale}` or `{:error, faults}` (§13.2) |
| `invert/2` | `nil` |
| `ticks/2` | the domain |
| `nice/1`, `padding/2`, `clamp/2` | identity |
| `bandwidth/1` | `0` |

## 14. `Macaw.Draw.Scale.Color` {#scales-color}

### 14.1 Struct {#scales-color-struct}

`%Macaw.Draw.Scale.Color{type: :sequential, domain: [0, 1], interpolator: stops, clamp?: true}`. `diverging/1` sets `type: :diverging` and `domain: [0, 0.5, 1]`. `interpolator` holds the resolved form: a list of literal colors, or a 1-arity function.

### 14.2 Interpolators {#scales-color-interpolators}

`sequential/1`, `diverging/1` and `range/2` take exactly one of:

| Input | Resolution | Refused as |
|---|---|---|
| a scheme name, atom or string | the scheme's stops (§14.4) | `{[], {:unknown, :scheme, spelling}}` |
| a list of colors | evenly spaced stops; each a literal `%Macaw.Layers.Color{}` | `{[i], {:type, :color}}` for an element that is not one; `{[], {:type, :stops}}` for fewer than two |
| a 1-arity function | called with `t ∈ [0, 1]`; must answer a literal color | — (its answer is checked at `apply/2`, §14.3) |

**Colors are literals, never strings** (macaw_layers spec/04 §1.1): a stop is a `%Macaw.Layers.Color{}`, text read into one at the input edge by `Macaw.Layers.Color.parse/1` (the frame document's reader does so, [02-document.md](02-document.md)), and `apply/2` answers a literal. The renderers write it (`Macaw.Layers.Color.to_css/1`, [10-rendering.md](10-rendering.md)). visualize made the same move in #1006: its schemes are held as `%Macaw.Layers.Color{}` terms and its `apply/2` answers one, though it still reads CSS text stops where they enter (`Visualize.Color.CSS.read!/1`, which raises) and lets a function interpolator answer text. Here a text stop is the fault `{[i], {:type, :color}}`, never read and never raised on.

**Stop-list interpolation** (visualize spec/03 §13.2): `n = length − 1`, `i = t · n`, `i0 = clamp(⌊i⌋, 0, n − 1)`, `i1 = min(i0 + 1, n)`, `local = i − i0`; each RGB channel is `round(c0 + (c1 − c0) · local)` clamped to `0…255`, and so is the opacity as a byte (`round(a · 255)` of each stop), the answer's opacity that byte over 255, exactly `1.0` when it is 255: the answer is an 8-bit color, two opaque stops giving an opaque one. With `clamp?` false and `t` outside `[0, 1]`, `local` leaves `[0, 1]` and the end stops extrapolate along their last segment; the channel clamp keeps the result a color. The output equals visualize's answer for the same stops and `t`, and its `to_hex/1` is the lowercase `"#rrggbb"` visualize wrote.

### 14.3 Semantics {#scales-color-semantics}

- **`domain/2`:** a sequential scale takes `[d0, d1]`; a diverging one `[d0, d1, d2]`, `d1` the pivot. Another length is `{[], {:type, :domain, type}}`.
- **`apply/2`:** sequential `t = normalize(v, d0, d1)`, so a collapsed domain answers the middle of the interpolator, as every continuous scale's does (visualize D-49, D-306); diverging `t = 0.5 · (v − d0) / (d1 − d0)` when `v < d1`, `0.5 + 0.5 · (v − d1) / (d2 − d1)` when `v > d1`, else `0.5`, and **a value beyond a collapsed half stands at that half's end**: `0.0` when `v < d1` and `d0 == d1`, `1.0` when `v > d1` and `d2 == d1` (visualize spec/03 §1.3). visualize divided by zero there before #1115. `t` is clamped to `[0, 1]` when `clamp?` (the default), then given to the interpolator. A value that is not a number is `nil`, and so is a function interpolator's answer that is not a literal color.
- **`ticks/2`:** `Linear.ticks/2` over the domain's extent, `[d0, d1]` or `[d0, d2]`.
- `invert/2` `nil`; `nice/1`, `padding/2` identity; `bandwidth/1` `0`.

### 14.4 Schemes {#scales-color-schemes}

The 25 schemes, their stops d3-compatible and held as literal colors; the count of stops is in parentheses:

- **sequential, single hue** (8 each): `:blues`, `:greens`, `:grays` (d3's gray scheme), `:oranges`, `:purples`, `:reds`;
- **sequential, multi-hue:** `:viridis` (9), `:inferno` (10), `:magma` (10), `:plasma` (10);
- **diverging** (9 each unless noted): `:brbg`, `:piyg`, `:prgn`, `:rdbu`, `:rdgy`, `:rdylbu`, `:rdylgn`, `:spectral` (11);
- **categorical:** `:category10` (10), `:accent` (8), `:dark2` (8), `:paired` (10), `:set1` (9), `:set2` (8), `:set3` (10).

A categorical scheme is a stop list like any other: under `sequential/1` it is interpolated, not indexed. To pick categorical colors discretely, give `Color.scheme(name)` as the range of an `Ordinal` scale (§9). These are the data schemes of a scale; a theme's own ramps and series colors are `macaw_layers`' (spec/04 §2.3), and a frame document that wants a theme's colors names its ramp, not a scheme ([02-document.md](02-document.md)).

```test:scales-color-rule
a sequential and a diverging scale interpolate their stops per channel, clamped, the pivot at 0.5; unclamped values extrapolate the end segments with channels clamped; every scheme's stops to_hex to d3's strings and apply answers visualize's colors to_hex byte for byte; an unknown scheme, a stop that is no literal and a wrong-length domain are faults; a function interpolator's non-color answer applies to nil
```

```test:scales-color-collapsed
a sequential scale over a collapsed domain answers the interpolator's middle for every value; a diverging scale with d0 == d1 answers its first stop below the pivot and with d2 == d1 its last stop above it; none divides by zero; stops with alpha interpolate an 8-bit opacity and two opaque stops answer opacity exactly 1.0
```

### 14.5 Functions {#scales-color-functions}

| Function | Contract |
|---|---|
| `sequential/1` | a sequential scale with domain `[0, 1]` from an interpolator (§14.2): `{:ok, scale}` or `{:error, faults}` |
| `diverging/1` | a diverging scale with domain `[0, 0.5, 1]`: `{:ok, scale}` or `{:error, faults}` |
| `domain/2` | two or three numbers by type: `{:ok, scale}` or `{:error, faults}` |
| `range/2` | replaces the interpolator: `{:ok, scale}` or `{:error, faults}` |
| `apply/2` | a literal color, or `nil` |
| `clamp/2` | sets `clamp?` (default `true`) |
| `schemes/0` | the 25 scheme atoms, in the order of §14.4 |
| `scheme/1` | the stop list of a scheme (atom or string), as `%Macaw.Layers.Color{}` literals, or `nil` (visualize #1006) |
| `invert/2` | `nil` |
| `ticks/2` | `Linear.ticks/2` over the domain's extent |
| `nice/1`, `padding/2` | identity |
| `bandwidth/1` | `0` |

## 15. `Macaw.Draw.Scale.Radial` {#scales-radial}

### 15.1 Struct {#scales-radial-struct}

`%Macaw.Draw.Scale.Radial{domain: [0, 1], range: [0, 6.283185307179586], clamp?: false}`. The range is in radians and defaults to one full turn; `range/2` sets any two radians, so a half rose spans `[−π/2, π/2]`.

### 15.2 Semantics {#scales-radial-semantics}

A radial scale maps a cyclic quantity (a compass bearing, an hour of the day, a day of the year) to an angle (visualize D-30). Angles follow `Macaw.Draw.Shape.Arc`'s convention ([07-draw-shapes.md §6](07-draw-shapes.md#shapes-arc)): radians clockwise from 12 o'clock, so a bearing domain `[0, 360]` over the default range puts north at the top and east at the right with no further arithmetic.

- **`apply/2`:** `Linear.apply/2` over the domain and range, clamped when `clamp?`. A value outside the domain extrapolates past a full turn unless clamped; a caller wrapping a cyclic value reduces it modulo the period itself.
- **`invert/2`:** `Linear.invert/2`; never clamps.
- **`ticks/2`** (count `n`): `n` equal divisions from `d0`, `d0 + i · (d1 − d0) / n` for `i` in `0 … n − 1` when the range spans a full turn (`|r1 − r0| ≥ 2π − 1e−9`, where `d1` coincides with `d0` on the circle), and `i` in `0 … n` otherwise. `n < 1` gives `[]`. Unlike `Linear.ticks/2` the count is exact and the values are not rounded to a nice step: a compass asks for 4, 8 or 16 and gets them.
- **`nice/1`:** identity. The domain of a cyclic quantity is its period, already round; extending it would break the cycle.

```test:scales-radial-rule
a radial scale maps linearly to radians clockwise from 12 o'clock, clamps when asked; its ticks are exactly count divisions, the end omitted on a full turn and kept on a partial one, [] below 1; nice is identity
```

### 15.3 Functions {#scales-radial-functions}

| Function | Contract |
|---|---|
| `new/0` | domain `[0, 1]`, range `[0, 2π]` |
| `domain/2`, `range/2` | two numbers: `{:ok, scale}` or `{:error, faults}` |
| `clamp/2` | sets `clamp?` |
| `apply/2`, `invert/2` | §15.2 |
| `ticks/2` | `count` equal divisions |
| `nice/1`, `padding/2` | identity |
| `bandwidth/1` | `0` |

## 16. Ticks {#scales-ticks}

`Macaw.Draw.Ticks` holds the tick computations every scale and axis shares: **the one tick rule** and the tick count from an axis length. The rule is visualize's `Visualize.Ticks` (visualize spec/03 §1.5, #878, D-308), which its `Data.ticks/3`, `Scale.Linear` (and through it `Power`, `Symlog` and `Color`), `Scale.Log` and `Scale.Time`'s year step all call; the count is `Visualize.Axis.tick_count/2`. macaw_data's operations deliberately carry no `ticks` (macaw_data spec/04 §6.3: "a scale's ticks are the drawer's").

**One tick rule.** It is d3-array's `ticks`, `tickIncrement` and `tickStep` and d3-scale's linear `nice`, ported exactly. **No other module computes a nice step:** `Linear` (§4), `Power` (§6), `Symlog`'s nice (§7), `Color` (§14), `Log` (§5) and `Time`'s year step (§8.3.1) call these functions.

- **The step.** For `start < stop` and a count `n > 0`: `raw = (stop − start) / n`, `p = ⌊log10 raw⌋`, `e = raw / 10^p`, and the factor `f` is `10` if `e ≥ √50`, `5` if `e ≥ √10`, `2` if `e ≥ √2`, else `1`: the geometric midpoints of 1, 2, 5 and 10, so the step is the 1-2-5 value nearest `raw` in ratio. When `p < 0` the step is held as its inverse, `k = 10^−p / f` steps per unit, a whole number; otherwise as `s = 10^p · f`.
- **The ticks.** `i1` and `i2` are `start · k` and `stop · k` (or `start / s` and `stop / s`) rounded half toward `+∞`, as JavaScript's `Math.round`; each moves one step inward when its tick falls outside `[start, stop]`. The ticks are `i / k` (or `i · s`) for `i` from `i1` to `i2`, floats. **A tick is a whole number of steps, never a running sum, and there is no rounding pass:** `3 / 10` is the double nearest `0.3`, where `3 · 0.1` is `0.30000000000000004`. When `i2 < i1` and `0.5 ≤ n < 2`, the rule is retried with `2n`; otherwise no multiple of the step lies inside the span and the ticks are `[]`, never a value outside it.
- **The edges.** `start == stop` yields `[start]`; `start > stop` yields the reversed span's ticks in descending order; a count at or below zero is read as 1 (§1.4, where visualize answers `[]`). The count is a hint.
- **The signed step** (`step/3`, d3's `tickStep`) is `s`, or `1 / k`, negated when `start > stop`; a collapsed span has none and answers `0.0`.
- **Nice** (`nice/3`, count `n`): the span is ordered `lo < hi` and, for up to ten passes, its step is taken; when it equals the previous pass's, the answer is `[lo, hi]` in the span's own orientation; otherwise `lo = ⌊lo / s⌋ · s` and `hi = ⌈hi / s⌉ · s` (or `⌊lo · k⌋ / k` and `⌈hi · k⌉ / k`) and the pass repeats, since widening can change the step. A span that has not settled after ten passes, and a collapsed one, is answered as it was (visualize D-17). A descending span stays descending: `[10.3, 0.2]` becomes `[11, 0]`.

**d3 is the reference, and the rule is held to it.** visualize's `test/support/ticks_golden.jsonl` holds d3's own answers for hand-picked and seeded random domains and counts (visualize spec/12 §6); it is copied as this package's fixture, and `Ticks.ticks/3`, `Ticks.nice/3`, `Linear.ticks/2`, `Linear.nice/1` and `Log.ticks/2` must equal it ([14-conformance.md](14-conformance.md)).

**`tick_count(length, orient)`** is the count an axis `length` pixels long asks for (visualize spec/05 §1.5, D-134): `⌊|length| / spacing⌋`, at least 2 and at most 10. The spacing is Observable Plot's: **80 px a tick across** a `:top` or `:bottom` axis, whose labels sit side by side and are as wide as their text, and **35 px down** a `:left` or `:right` one, whose labels stack a line apart. So a 600 px x axis asks for 7, a 240 px one for 3, a 300 px y axis for 8; 10, d3's default, is reached at 800 px across and 350 px down.

| Function | Contract |
|---|---|
| `Macaw.Draw.Ticks.ticks/3` | `ticks(start :: number(), stop :: number(), count :: number()) :: [float()]` |
| `Macaw.Draw.Ticks.step/3` | `step(start :: number(), stop :: number(), count :: number()) :: float()`: the signed step |
| `Macaw.Draw.Ticks.nice/3` | `nice(start :: number(), stop :: number(), count :: number()) :: {number(), number()}`: the span widened to whole steps, in its own orientation |
| `Macaw.Draw.Ticks.tick_count/2` | `tick_count(length :: number(), orient :: orient()) :: 2..10`; the orientation an atom or its string (§1.3) |

```test:scales-ticks-nice
ticks/3 picks the 1-2-5-10 step by d3's thresholds and answers whole numbers of steps inside the span with no rounding pass (0.3, never 0.30000000000000004), [] when none lies inside, [start] for a zero span and descending values for a reversed one; a count between 0.5 and 2 that finds none retries with twice the count
```

```test:scales-ticks-golden
Ticks.ticks/3, Ticks.nice/3, Linear.ticks/2, Linear.nice/1 and Log.ticks/2 equal every row of the d3 golden copied from visualize's ticks_golden.jsonl, hand-picked and seeded random domains and counts alike; nice settles within ten passes or answers the span unchanged, and keeps a descending span descending
```

```test:scales-ticks-one-rule
a scan of Macaw.Draw finds the step thresholds only in Macaw.Draw.Ticks; Time's year step for 24 years at count 10 is 2 and for three centuries 20, each equal to Ticks.step(0, span_years, count)
```

```test:scales-ticks-count
tick_count is floor(length / 80) across and floor(length / 35) down, held to 2..10: 600 across is 7, 240 is 3, 300 down is 8, 800 across and 350 down reach 10
```

## 17. Axes {#scales-axis}

`Macaw.Draw.Axis` builds a reference axis, its domain line, tick marks and labels, for any scale whose `apply/2` answers a position, and answers a scene group ([10-rendering.md](10-rendering.md)). It is visualize's `Visualize.Axis` (spec/05 §1, D-23, D-55, D-56), its colors and font from a `Macaw.Layers.Theme`. A frame's axis furniture is placed by its coordinate model, which builds a `Macaw.Draw.Axis` per axis the document declares ([03-coordinates.md](03-coordinates.md)); this module knows nothing of documents.

### 17.1 Struct {#scales-axis-struct}

```elixir
%Macaw.Draw.Axis{
  scale: nil, orient: :bottom,
  ticks: nil, tick_values: nil, tick_format: nil,
  tick_size_inner: 6, tick_size_outer: 6, tick_padding: 3, offset: 0,
  theme: nil
}
```

`theme` is a `%Macaw.Layers.Theme{}` or `nil`, which stands for `Macaw.Layers.Theme.default/0`. `orient` is `:top`, `:right`, `:bottom` or `:left`.

**An axis takes only a position scale.** The four constructors `top/1`, `right/1`, `bottom/1` and `left/1` answer `{:ok, axis}` for a continuous scale (`Linear`, `Log`, `Power`, `Symlog`, `Time`, `Radial`), a `Band`, or an `Ordinal` whose range is all numbers, and `{:error, [{[], {:not_positional, kind}}]}` for a discretizing scale, a `Color` scale or an ordinal with a non-numeric range, which map values to range elements, not positions. visualize let the axis fail with `ArithmeticError` at the first tick offset. `new(scale, orient)` is the same by orientation (atom or string).

### 17.2 Setters {#scales-axis-setters}

| Setter | Takes | Effect | Answers |
|---|---|---|---|
| `ticks/2` | an integer | the count hint given to `Scale.ticks/2`; ignored when `tick_values` is set | the struct |
| `tick_values/2` | a list, or `nil` | explicit tick values, bypassing the scale's `ticks/2` | the struct |
| `tick_format/2` | a `Macaw.Draw.Format` (§18), a `Macaw.Format`, a `Macaw.Format.Time`, a `Macaw.Format.Measure`, a 1-arity function, or `nil` | how a tick value becomes its label | the struct |
| `tick_size_inner/2` | a number | the length of each tick line | the struct |
| `tick_size_outer/2` | a number | the length of the domain line's end caps | the struct |
| `tick_size/2` | a number | inner and outer together | the struct |
| `tick_padding/2` | a number | the gap between a tick line's end and its label | the struct |
| `offset/2` | a number | added to every tick position (crisp half-pixel alignment) | the struct |
| `theme/2` | a `%Macaw.Layers.Theme{}` or `nil` | the theme the colors, font and size resolve from | the struct |

**A tick format is data where it can be.** A frame builds its tick formats as `Macaw.Draw.Format` and `Macaw.Format` structs, which hold no function, so a compiled frame's axes can be compared and digested and a keyed segment can tell that a format did not change ([10-rendering.md](10-rendering.md)). A 1-arity function is taken for a caller writing an axis by hand; the frame never stores one.

### 17.3 Orientation {#scales-axis-orientation}

| Orient | `k` | Tick axis | Tick group transform | `text_anchor` |
|---|---|---|---|---|
| `:top` | `−1` | x | `translate(pos, 0)` | `:middle` |
| `:bottom` | `+1` | x | `translate(pos, 0)` | `:middle` |
| `:left` | `−1` | y | `translate(0, pos)` | `:end` |
| `:right` | `+1` | y | `translate(0, pos)` | `:start` |

`k` is the direction multiplier: ticks extend away from the plot. **`pos = Scale.apply(scale, value) + offset + c`**, where `c = max(0, bandwidth − 2·offset) / 2` is d3-axis's band centering, `bandwidth` from `Scale.bandwidth/1` (`0` on every scale but `Band`), rounded when the band scale rounds (visualize D-23). `tick_position(axis, value)` answers `pos`, or `nil` for a value the scale places nowhere; a frame's grid lines are drawn at these positions, so the arithmetic lives here once. **A tick whose position is `nil` is not drawn.**

### 17.4 Element structure {#scales-axis-elements}

`generate(axis, opts)` answers `{:ok, group}`, the scene group below, or the faults of resolving its theme slots (`Macaw.Layers.Theme.resolve/3`'s, at `[:theme, slot]`):

```
group  style: %{fill: :none, font_size: <font_size>, font_family: <font_family>, text_anchor: <§17.3>}, attrs: %{aria_hidden: "true"}
├── path   style: %{stroke: <axis>}                   — the domain line
└── group  style: %{class: "tick"}, transform: <§17.3> — one per tick value
    ├── line  attrs: %{x1: 0, y1: 0, x2: …, y2: …}, style: %{stroke: <axis>}
    └── text  attrs: %{x | y, dy}, style: %{fill: <text>}, content: label
```

`<axis>`, `<text>`, `<font_size>` and `<font_family>` are `Macaw.Layers.Theme.resolve/3` of the axis's theme for the slots `"axis"`, `"text"`, `"font_size"` and `"font_family"`, in the mode of the `:resolve` option: `:css` by default, so an SVG axis reads `stroke="var(--mw-axis, #666666)"` and a stylesheet restyles it; `:literal` gives a canvas the plain values (macaw_layers spec/04 §3.1). Nothing in an axis is `currentColor` (visualize D-55). The group's `aria_hidden` renders `aria-hidden="true"` (visualize D-56): an axis is decoration a screen reader skips, the frame's text summary carrying its meaning ([11-accessibility.md](11-accessibility.md)).

**The domain line**, `[r0, r1]` the scale's range and `o = tick_size_outer`:

- `:top`/`:bottom`: `M r0,k·o V 0 H r1 V k·o`;
- `:left`/`:right`: `M k·o,r0 H 0 V r1 H k·o`.

**A tick line** runs `:top`/`:bottom` from `(0, 0)` to `(0, k·inner)`, `:left`/`:right` from `(0, 0)` to `(k·inner, 0)`.

**A tick label**, `i = tick_size_inner`, `p = tick_padding`:

| Orient | Attributes |
|---|---|
| `:top` | `y: k·(i + p)` (`−9` at defaults), `dy: "0em"` |
| `:bottom` | `y: k·i + p` (`9`), `dy: "0.71em"` |
| `:left` | `x: k·i − p` (`−9`), `dy: "0.32em"` |
| `:right` | `x: k·i + p` (`9`), `dy: "0.32em"` |

Every label sits `i + p` beyond its tick, away from the plot, as in d3-axis (visualize D-23).

```test:scales-axis-golden
the rendered SVG of every orientation over a linear, a band and a rounded band scale matches visualize's axis golden byte for byte with --mw- property names; the domain line, tick lines and label offsets follow the tables; a tick the scale places nowhere is not drawn
```

```test:scales-axis-positional
top/1, right/1, bottom/1, left/1 and new/2 answer an axis for every continuous scale, a band and a numeric ordinal, and {:not_positional, kind} for quantile, quantize, threshold, color and a non-numeric ordinal
```

```test:scales-axis-theme
an axis in css mode carries var(--mw-axis, …), var(--mw-text, …) and the font slots with literal fallbacks, in literal mode the plain values, never currentColor; the group is aria-hidden
```

### 17.5 Tick values and labels {#scales-axis-labels}

Tick values are `tick_values` when set, else `Scale.ticks(scale, ticks || 10)`. On a `Band` or `Ordinal` scale that is the domain, and on a `Band` each tick is centered in its band by `c` (§17.3).

**The default label**, with no `tick_format` (`default_label/1`): a float is rounded to 6 decimal places and printed in plain decimal notation with trailing zeros and a trailing `.` removed (`2.0 → "2"`, `0.1 + 0.2 → "0.3"`, `1000.0 → "1000"`, `0.00001 → "0.00001"`), never in exponent form and never `-0` (visualize #354, D-12); any other value is `to_string/1` (a `DateTime` prints ISO 8601). A format's label is `Macaw.Draw.Format.write/2`, `Macaw.Format.number/2`, `Macaw.Format.time/2` or `Macaw.Format.measure/2` by the format's struct, and a function's is its answer, which must be a string: a function answering anything else draws the default label for that tick.

**An axis built by hand is d3's axis**: ten ticks, the default label. A frame's axis derives its count from its length (`Ticks.tick_count/2`, §16) and its format from its scale (§18) where its document gives neither ([03-coordinates.md](03-coordinates.md)); a caller gets the same with `ticks(Ticks.tick_count(length, orient))` and `tick_format(format)`, `format` from `Macaw.Draw.Format.for_scale/2`.

```test:scales-axis-default-label
the default label rounds a float to six decimals in plain notation with no trailing zeros, no exponent and no -0, and prints any other value with to_string; each format struct and a function label the ticks, a function's non-string answer falling back to the default label
```

### 17.6 Rendering {#scales-axis-render}

`render(axis, opts)` is `generate/2` followed by `Macaw.Draw.Render.to_string/2` with the same options ([10-rendering.md](10-rendering.md)): `{:ok, string}` or the faults of either. `:backend` names a renderer; `:resolve`, when omitted, is the renderer's theme mode, so an SVG axis carries CSS references and a canvas axis literals without the caller saying so. visualize read a default backend from its application environment; `Macaw.Draw` reads none (§1.1), and the default is the SVG renderer.

### 17.7 Functions {#scales-axis-functions}

| Function | Contract |
|---|---|
| `top/1`, `right/1`, `bottom/1`, `left/1` | `{:ok, axis}` or `{:error, faults}` for a scale (§17.1) |
| `new/2` | `new(scale, orient)`, the orientation an atom or its string |
| `ticks/2`, `tick_values/2`, `tick_format/2`, `tick_size_inner/2`, `tick_size_outer/2`, `tick_size/2`, `tick_padding/2`, `offset/2`, `theme/2` | §17.2; each answers the struct |
| `generate/1` | `generate(axis, resolve: :css)` |
| `generate/2` | `{:ok, group}` or `{:error, faults}` (§17.4) |
| `render/1`, `render/2` | §17.6 |
| `tick_position/2` | `pos` of a value, or `nil` (§17.3) |
| `default_label/1` | the default label of a value (§17.5) |

Every function answering `{:ok, _}` has its `!` twin.

## 18. Formats {#scales-formats}

### 18.1 What comes from `macaw_format` {#scales-formats-data}

**`macaw_format` writes every number and time** ([macaw_format spec/01](https://github.com/dcoai/macaw_format/blob/main/spec/01-format.md), macaw_data#251, which wrote them before the package split moved them, dco-tek/macaw/macaw#478 step 5): a d3-format specifier read once into `%Macaw.Format{}` and written by `number/2`; a strftime pattern read once into `%Macaw.Format.Time{}` and written by `time/2`, a `DateTime` by its own wall clock and zone; a measure's default, `%Macaw.Format.Measure{}`, with the axis notations `:plain`, `:grouped`, `{:si, e}` and `:si`, by magnitude or by a domain; and the locale, `%Macaw.Format.Locale{}` ([macaw_format spec/01 §3](https://github.com/dcoai/macaw_format/blob/main/spec/01-format.md#format-locale)). `Macaw.Draw` never writes digits itself: every label below is one of those calls.

visualize's `Visualize.Format` convenience functions are **not carried over**; each has its `macaw_format` form, which a frame document writes as a specifier:

| visualize | `macaw_format` form |
|---|---|
| `number/2` with `precision: p` | specifier `",.<p>f"` |
| `number/1` (automatic precision by magnitude) | the measure default with no measure, `for_measure(%{}, [])`, which writes by notation ([macaw_format spec/01 §6](https://github.com/dcoai/macaw_format/blob/main/spec/01-format.md#format-default)) |
| `si/2` | specifier `".<p>s"` |
| `percent/2` | specifier `".<p>%"` |
| `fixed/2` | specifier `".<p>f"` |
| `currency/2` with `symbol:` | specifier `"$,.<p>f"` under a locale whose `currency` is the symbol |
| `currency/2` with `code:` | the measure `%{unit: "{iso4217:<code>}"}`'s default |
| `formatter/1` | `Macaw.Format.parse/2` |
| `time/2` | `Macaw.Format.parse_time/2` and `time/2` |
| `duration/1` | the measure `%{quantity: :duration}` with `style: :magnitude` |
| `duration/2`, `style: :compound` | the measure `%{quantity: :duration}`'s default |
| `exponential/2` (Erlang's `1.23e3`) | none: specifier `".<p>e"` writes JavaScript's `1.23e+3` |

### 18.2 The derived tick format {#scales-formats-derived}

**A realized scale knows its domain and its tick count, so it knows how its ticks should read** (visualize spec/05 §3, #532, D-134). `Macaw.Draw.Format` derives that format, as data: `%Macaw.Draw.Format{kind, format, zone, labels}`, where `kind` is `:time`, `:number` or `:quantity`, `format` the `macaw_format` struct that writes a value, `zone` the scale's display zone, and `labels` the round-number labels of a quantity's placed ticks (§19.3). It holds no function, so two derivations from one scale, count and locale are equal.

**Time: from the span and the interval.** `time_pattern(domain, opts)` is the strftime pattern for a time domain `[t0, t1]` (any of §8.2's values, either order), `count:` the tick count (default 10). The span is `|t1 − t0|` in seconds; the interval is the one `Time.interval/2` chooses for that span and count (§8.3.1), **sub-day** when its unit is `:second`, `:minute` or `:hour`:

| Span | Sub-day interval | Longer interval |
|---|---|---|
| ≤ 1 day | `%H:%M` (`%H:%M:%S` when the interval is in seconds) | — |
| ≤ 7 days | `%a %H:%M` (`Tue 12:00`) | `%a %d` (`Tue 05`) |
| ≤ 92 days | `%b %d %H:%M` (`Mar 05 12:00`) | `%b %d` (`Mar 05`) |
| longer | `%b %Y` (`Mar 2024`) | `%b %Y`; `%Y` when the interval is whole years |

Clock times within a day, days within a week, dates within a season and months beyond, each with the time of day while the ticks fall within a day. **One pattern serves every tick of the axis**, unlike d3's multi-scale `tickFormat`: an axis whose labels share one shape reads as one scale.

**Numbers: from the magnitude.** `notation(domain)` classifies a numeric domain by its magnitude `m`, the greatest `|d|` among its numbers: `:plain` below 1,000; `:grouped` from 1,000 below 10⁶; `{:si, e}` from 10⁶, `e` the exponent of the largest SI prefix from `M` (6) to `Y` (24) not above `m`, so **one prefix serves every tick** (`0.5M, 1M, 1.5M`, never `500k, 1M, 1.5M`). The notation is written by `macaw_format`'s measure default with no measure (`for_measure(%{}, notation: notation, locale: locale)`), which writes these notations byte for byte as visualize's `Format.Auto.number/2` did ([macaw_format spec/01 §6](https://github.com/dcoai/macaw_format/blob/main/spec/01-format.md#format-default)).

**One scale.** `for_scale(scale, opts)` (`count:`, default 10; `locale:`, a `Macaw.Format.Locale`, English by default) answers `{:ok, format | nil}`:

- `Time`: `kind: :time`, the pattern of `time_pattern/2` read by `Macaw.Format.parse_time/2`, `zone` the scale's; `write/2` shifts each tick into the zone by `Time.local/2` first, so a zoned axis reads local time (§8.4); a value that is no time writes as `to_string/1`;
- `Linear`, `Power`, `Radial`: `kind: :number`, the measure default of `notation/1` of the domain;
- `Log`, `Symlog`: `kind: :number`, the notation `:si` (each value its own prefix from `k` up) when the domain's notation is `{:si, e}`, else the domain's notation;
- any other scale (`Band`, `Ordinal`, the discretizing scales): `nil`, the default label (§17.5).

A locale that is no `Locale` is `{[:locale], {:type, :locale}}`, and the faults of `macaw_format`'s readers pass through at their keys. visualize took a locale name and raised for any but `"en"`; a locale here is `macaw_format`'s struct, any locale `Locale.new/1` builds. **The functions are pure:** the same domain, count and locale give the same format, so a frame re-derives it on every realization and an axis on a moving domain follows it, at no cost a document change did not already pay ([05-data-and-state.md](05-data-and-state.md)).

```test:scales-format-time
time_pattern names the units the span and interval need, per the table, with seconds when the interval is; one pattern serves every tick; a zoned time scale's format writes each tick in the zone's wall clock
```

```test:scales-format-number
notation is plain below 1,000, grouped below a million and one SI prefix from a million; for_scale writes linear, power and radial ticks by the domain's notation, log and symlog by per-value SI when the domain reaches a million, and answers nil for band, ordinal and the discretizing scales; every case of visualize's Format.Auto tests writes byte for byte what visualize wrote
```

### 18.3 Functions {#scales-formats-functions}

| Function | Contract |
|---|---|
| `Macaw.Draw.Format.for_scale/1` | `for_scale(scale, [])` |
| `Macaw.Draw.Format.for_scale/2` | `{:ok, format \| nil}` or `{:error, faults}` (§18.2) |
| `Macaw.Draw.Format.time_pattern/1,2` | the strftime pattern of a time domain's span and interval |
| `Macaw.Draw.Format.notation/1` | `:plain`, `:grouped` or `{:si, e}` of a numeric domain |
| `Macaw.Draw.Format.write/2` | `write(format, value) :: String.t()`: a value by a derived format; never raises, a value of the wrong kind written as `to_string/1` |

## 19. Quantity display {#scales-quantity}

**A domain is shown in the unit that fits it, its ticks on round numbers of that unit** (visualize spec/05 §4.3, D-138, D-156). The vocabulary this reads is `macaw_units`' and `macaw_format`'s: a measure `%{unit: code | nil, quantity: atom | nil}` completed by `Macaw.Units.Quantity.resolve/1` ([macaw_units spec/01 §6](https://github.com/dcoai/macaw_units/blob/main/spec/01-units.md#quantities)), its families and conventions by `Macaw.Format.Quantity.family/3` under a unit system (`:metric`, `:us`, `:uk`, `:as_posted`) ([macaw_format spec/02](https://github.com/dcoai/macaw_format/blob/main/spec/02-presentation.md)), conversions by `Macaw.Units.Unit.conversion/2` and `convert/3` (which answer `{:ok, _}` or `{:error, reason}`), currencies' minor units by `Macaw.Units.Unit.minor_units/1`, and symbols by `Macaw.Units.Unit.symbol/2` ([macaw_units spec/01 §1–§5](https://github.com/dcoai/macaw_units/blob/main/spec/01-units.md#units-codes)). All of it was `macaw_data`'s (macaw_data spec/03) until the package split moved it (dco-tek/macaw/macaw#478 steps 4–5). visualize made the same split (#970, visualize spec/05 §4, D-243): its `Visualize.Unit` and the facts of `Visualize.Quantity` are deprecated delegates to what was then macaw_data's unit and quantity vocabulary, and only the display half (`display_unit`, `formatter`, `ticks`, `suffix`, `format`) stays visualize's. That half is what this section carries over; none of the delegates is. **`Macaw.Draw.Quantity` only draws:** which member of the family an axis is drawn in, the ticks it places in it, and the tick format that labels them. One value's label or tooltip is `macaw_format`'s measure default (§19.4), and a title's word is `Macaw.Format.Quantity.label/1`.

### 19.1 The display unit {#scales-quantity-unit}

`display_unit(domain, measure, opts)` (`system:`, `:as_posted` by default) answers `{:ok, code | nil}`: the member of the family the system chooses (`Macaw.Format.Quantity.family(quantity, unit, system)`) that fits the domain's magnitude `M`, the greatest `|d|` among its numbers, converted into each member: **the largest member in which `M` is at least 1, else the smallest.** So 0–1,500 `ms` is shown in `s`, 0–900 `ms` in `ms`, 0–90 `s` in `min`, 0–1,500,000 `By` in `MBy`, 0–0.5 `/s` in `/min`, 0–3,000 `W` in `kW`, 0–0.5 `m` in `cm`; and under `:us`, 0–80 `kg` in `[lb_av]`, 0–5,000 `m` in `[mi_i]`, 0–20 `l` in `[gal_us]`, `Cel` in `[degF]`, and 950–1,050 `hPa` in `[in_i'Hg]`. A family of one member is that member. A measure whose unit belongs to no family under the system, one with no quantity, and a unit without a factor (`Cel`) in its own family keep the unit; at `M = 0` the unit is kept when it is in the family, else the member nearest it by factor is taken. A measure with no unit is `nil`. A measure `resolve/1` refuses is `{:error, [{[:measure], reason}]}`, and a system none of `systems/0` `{[:system], {:unknown_system, system}}`.

```test:scales-quantity-display-unit
display_unit picks the largest member the magnitude fills to at least 1, else the smallest, for each example of the section under as_posted and us; a unit no family holds, a unit with no factor and a measure with no quantity keep the unit; M = 0 keeps a member unit; a refused measure and an unknown system are faults
```

### 19.2 Ticks in the display unit {#scales-quantity-ticks}

When the display unit differs from the scale's unit (a family scaled, 0–100 `s` shown in `min`; or a system switched, 0–40 `kg` shown in `[lb_av]` under `:us`), **the round numbers are chosen in the display unit** (visualize #594, D-156). `ticks(scale, measure, opts)` (`count:`, default 10; `system:`) answers `{:ok, ticks | nil}`: `Scale.ticks/2` at that count over the scale's domain converted into the display unit (the scale's own domain is not niced again, since it is the data's), each tick converted back into the scale's unit for placement. 0–40 `kg` under `:us` ticks at `0 lb`, `20 lb`, … `80 lb`, placed at 0, 9.0718474, 18.1436948, … `kg`; 0–100 `s` ticks at `0 min`, `0.2 min` … `1.6 min`, placed at 0, 12, … 96 `s`; never `88.184905 lb` or `1.6667 min`.

`ticks/3` is `{:ok, nil}`, the scale's own ticks, when the display unit is the unit; when the measure has no unit or quantity; for a `:currency`, which never converts; and on any scale but `Linear`, `Power` and `Radial`: a `Log` or `Symlog` scale keeps its powers of ten and gives each its own unit (§19.3).

```test:scales-quantity-ticks-rule
ticks are round numbers in the display unit placed back in the scale's unit, as the kg-to-lb and s-to-min examples give; nil when the display unit is the unit, with no unit or quantity, for a currency, and on scales other than linear, power and radial
```

### 19.3 The tick format {#scales-quantity-format}

`formatter(scale, measure, opts)` (`count:`, `locale:` as `Format.for_scale/2`, `system:` as `display_unit/3`) answers `{:ok, %Macaw.Draw.Format{kind: :quantity}}` writing every tick in the display unit:

- on `Linear`, `Power` and `Radial`: the domain converted into the display unit, its `Format.notation/1`, with `{:si, 3}` in place of `:grouped` for a `:count`, whose family is SI from a thousand (`1.2k`, `90k`), one prefix for the axis; each tick converted and written by that notation, then the display unit's suffix: `0 s`, `0.5 s`, `1 s`, `1.5 s` for 0–1,500 `ms`;
- on `Log` and `Symlog`, whose ticks are powers of ten in the scale's unit: each tick in its **own** display unit, the largest in which it is at least 1 among the family members a power of ten from the unit, so a tick lands on a round number (`1 ms`, `10 ms`, `100 ms`, `1 s`, `10 s`, `100 s`, `1k s`, never `1.67 min`), written in per-value SI; `0`, and a quantity with no family, keep the unit;
- on any other scale: `Format.for_scale/2`, the measure unused.

**A placed tick is labeled with the round number it came from**, not with the value converted back again (`20 lb`, never `19.999999999999996 lb`): the format holds, under `labels`, each placed value of `ticks/3` at the same scale, measure, count and system, mapped to its round number's label, and `write/2` reads it there first. **The suffix** (`suffix(code)`) is the symbol after a space (`1.5 s`, `20 °C`, `2.5 MB`), directly after the number for `%`, `°` and a symbol beginning with `/` (`45%`, `350°`, `12/s`), and nothing for an empty symbol (`1`, `{request}`). **A `:currency` measure in one code is written as money** (visualize #593, D-155): the domain's notation, `{:si, 3}` in place of `:grouped`, then the code's symbol in the locale before the number and after its sign (`$0`, `$0.5k`, `$1.5k`, `-€2M`), or the code after the number for a code the locale has no symbol for (`1.5k CHF`). A value that is no number writes as `to_string/1`. A refused measure is the fault of §19.1; visualize raised `ArgumentError`.

```test:scales-quantity-formatter
the formatter writes ticks in the display unit with its suffix and one notation, a count by SI from a thousand, log ticks each in its own unit at round numbers, currency as money by the locale's symbol or the code after; a placed tick of ticks/3 is labeled with its round number; every case of visualize's Quantity.formatter tests writes byte for byte what visualize wrote
```

### 19.4 One value, and a title {#scales-quantity-value}

One value for a label or a tooltip is **`macaw_format`'s measure default**, `Macaw.Format.for_measure(measure, opts)` and `measure/2` ([macaw_format spec/01 §6](https://github.com/dcoai/macaw_format/blob/main/spec/01-format.md#format-default)), so a stat tile and a frame's tooltip over one field write it alike. visualize's `Visualize.Quantity.format/3` is not carried over: macaw_data#251 chose where the two differ (a value rescaled within its family under every system, a ratio written as a percent, no sign on a negative zero), macaw_format kept those choices, and a frame follows them. A title's word for a measure is `Macaw.Format.Quantity.label/1` ([macaw_format spec/02 §5](https://github.com/dcoai/macaw_format/blob/main/spec/02-presentation.md#quantities-label)): the unit, else the quantity, else nothing.

### 19.5 Functions {#scales-quantity-functions}

| Function | Contract |
|---|---|
| `Macaw.Draw.Quantity.display_unit/2,3` | `{:ok, code \| nil}` or `{:error, faults}` (§19.1) |
| `Macaw.Draw.Quantity.ticks/2,3` | `{:ok, [term()] \| nil}` or `{:error, faults}` (§19.2) |
| `Macaw.Draw.Quantity.formatter/2,3` | `{:ok, %Macaw.Draw.Format{}}` or `{:error, faults}` (§19.3) |
| `Macaw.Draw.Quantity.suffix/1` | the tick suffix of a display unit, `""` for `nil` or an empty symbol; `{:error, reason}` of `Macaw.Units.Unit.symbol/2` for a code that does not read |

Each has its `!` twin.

## 20. Cost {#scales-cost}

**A scale is built once and applied many times.** Building a scale (`new/2`, the setters) happens when a frame document or its realized domain changes, never per datum; `apply/2` is the per-datum cost, and it is constant in the size of the domain on every kind (macaw#334 §9).

- `Band.apply/2` and `Ordinal.apply/2` read a map built by `domain/2`: applying over a 1,000-category domain costs the reductions of applying over 10, within 5% (visualize #809, D-202).
- `Linear`, `Power`, `Symlog`, `Log`, `Time`, `Radial` and `Color` apply in a fixed number of arithmetic steps. A layer maps a packed float column through a continuous scale in reductions linear in the column's length: mapping 100,000 values through `Linear.apply/2` costs at most 1.1× the reductions of the bare arithmetic over the same column, ms reported beside it; [12-performance.md](12-performance.md) pins the absolute bound.
- `Time.apply/2` of integer instants (§8.2) builds no struct, and `Time.apply_instants/2` reduces the domain's ends once per column: mapping a packed time column of 100,000 instants through `apply_instants/2` costs at most 1.2× `Linear.apply/2` over the same count of floats.
- `apply_column/2` maps a packed column at the bare arithmetic of a linear or time scale, a float written a slot and no term a row (§3.3).
- Ticks and a derived format are computed per realization, once per axis, never per datum.

```test:scales-cost-apply
apply over a 1,000-category band and ordinal domain costs the reductions of one over 10 within 5%; Linear over 100,000 floats is within 1.1x the bare arithmetic and Time.apply_instants over 100,000 integer instants within 1.2x Linear, in reductions, ms reported beside
```

## Decisions made in this file {#scales-decisions}

- **Every public function is total.** A wrong argument type is `{:error, faults}` with a type fault at its path, not a guard failure, where visualize and macaw_data#130 left it out of scope; only a `!` twin raises (§1.2).
- **Refusable setters answer `{:ok, scale}` or `{:error, faults}` and have `!` twins; the rest answer the struct.** macaw_data's rule (spec/00 §5) applied to visualize's guard-checked setters (log domain, band paddings, symlog constant, zone, color interpolator, domain shapes). `new/2` builds a scale from options in one call so a coordinate model reports every bad option at once.
- **`apply/2` is total and answers `nil` for a value it cannot place** (a non-positive log value, a value of the wrong kind), as visualize does since D-306, and also on `Quantile`, `Threshold`, `Ordinal` and `Band`, which D-306 does not list. A layer draws nothing for `nil`.
- **A count of zero or below is read as 1** (except `Radial`, exact), where visualize's tick rule answers `[]` (D-308) and before it refused the count; positive counts, fractional ones included, follow d3 exactly.
- **A time scale keeps microsecond precision.** It reduces every value to Unix microseconds and reads integers as microseconds since the epoch, a packed time column's instants, as they are. visualize floors to whole seconds (D-262); macaw_data's time columns are integer microseconds, and flooring would draw readings within a second at one position. `apply_instants/2` maps a column with the domain's ends read once. The interval table still bottoms out at one second, as visualize's does.
- **`Ordinal` looks categories up in a map built by `domain/2`**, as `Band` already does, so `apply/2` is constant in the domain's length; a second map keyed by spelling carries visualize's #982 match of an atom to its string.
- **The one tick rule is `Macaw.Draw.Ticks`**, visualize's `Visualize.Ticks` (D-308) made public, since this package has no `Data.ticks/3` to front it; the d3 golden is copied as a fixture.
- **The color scale's stops and output are literal `%Macaw.Layers.Color{}`, never strings**, per macaw_layers spec/04 §1.1; the output equals visualize's (a `%Macaw.Layers.Color{}` there too since #1006) and its `to_hex/1` is the string visualize wrote; a text stop is a fault, never read. The 25 d3 schemes stay with the scale; theme ramps stay in `macaw_layers`.
- **An axis refuses a non-positional scale at construction**, `{:not_positional, kind}`, where visualize failed with `ArithmeticError` at the first tick.
- **A derived tick format is data** (`%Macaw.Draw.Format{}` over `macaw_format`'s format structs), not a closure, so a compiled frame's axes can be compared and digested; an axis still takes a function from a hand-built caller.
- **visualize's `Visualize.Format` convenience functions and `Visualize.Quantity.format/3` are not carried over:** `macaw_format` writes every number and time, and one value's label is its measure default (macaw_data#251's choices, which macaw_format kept). `Macaw.Draw` keeps only the scale-derived formats and the display unit, ticks and tick format of quantity display, as macaw_data spec/03 said the drawing library keeps.
- **A locale is `Macaw.Format.Locale`**, not visualize's locale name that refused all but `"en"`.
- **visualize's `scale/2` aliases and the application-environment default backend are not carried over.**
