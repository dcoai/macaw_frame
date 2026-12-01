# 12 — Performance {#frame-performance}

This file states every performance requirement of `macaw_frame` as a **gate**: a bound pinned in **reductions**, the BEAM's count of the work a function executes, with milliseconds reported beside it. A gate is a test in the default suite and holds from the first commit; a time is a `:benchmark` test, run on demand, never a gate. It carries visualize's measured budgets (visualize spec/12 §6, spec/14 §12.6, D-114, D-202, D-203–D-206, D-274, D-277, D-278), its counting discipline (D-313, D-315), and adds the gates the frame proposal names (macaw#334 §9): compile once, read columns, keep hover on the client, and cost no more than visualize. Where 06–10 state a cost as a ratio, this file pins the absolute count beside it (§8).

What is **not** here: the runtime's bounds (a contained cell's process, its heap limit, the cost of the process boundary, backpressure, per-event work independent of the page's cell count), which are `macaw_live` 07's. Where a budget spans both (the 2,500-item move), this file pins the Frame's part (its transitions, its render and its diff) and `macaw_live` the whole.

| Module | What it is | From visualize |
|---|---|---|
| `Macaw.Frame.Benchmark` | the benchmark harness: renders and streams per target, timed on an injectable clock (§6) | `Visualize.Benchmark` |
| `Macaw.Frame.Test.Work` (test support) | the reduction count of a function, run in a fresh, sized process with no collection, run again when a code purge crosses it, on macaw_data's Elixir path when asked (§1) | `Visualize.Work` (`test/support/work.ex`) |
| `Macaw.Frame.Test.Grid` (test support) | the band × band grid of keyed items the move budget is held on (§5.1) | `Visualize.Components.ChartCostTest`'s grid |
| `Macaw.Frame.Test.FrameLoop` (test support) | the live workload: one Frame fed a sliding, chunked window one chunk a frame (§5.5) | `Visualize.Test.FrameLoop` (`test/support/frame_loop.ex`), its Frame-side half |
| `Macaw.Frame.Test.Trace` (test support) | call counts of named functions during a run, for the structural gates (§2–§4) | new |
| `Macaw.Frame.Test.Parity` (test support) and `test/support/parity/` | the parity gate's scenes and visualize's recorded counts and pictures (§7) | new |

## 1. Measuring {#perf-measuring}

### 1.1 Reductions, with milliseconds beside them {#perf-reductions}

**A cost claim is asserted by the work done, never by the clock** (visualize D-114). A wall-clock reading is a claim about the machine: a preemption during the cheaper of two runs flips a ratio, and an absolute bound moves with the box. Reductions are a property of the code. So every gate is a reduction bound, and the time it stands for is reported beside it: by the `:benchmark` test of the same claim, which `mix test --only benchmark` runs and the default suite excludes, and in the gate's failure message.

`Macaw.Frame.Test.Work.reductions(fun)` answers `{reductions, value}`:
1. **A warm run.** `fun` runs once in a spawned process, loading every module it calls, and its traced collections give the words it allocates.
2. **The counted run.** It runs again in a second spawned process with a minimum heap of those words and a margin, and a binary heap no run reaches, so **it collects nothing**; the count is traced to prove it, and a collection in the counted run is an error, not a count.
3. **The result comes back as a message**; a raise in `fun` is raised again in the caller with its stack trace.

A process with a sized heap counts the same work idle or loaded: visualize measured the same render at 2,546,498 to 2,546,545 across four CI jobs, where counts with collections moved by 8.5 % to 39 % (visualize spec/12 §6, #703). The residue left is a yielding BIF's charge, at most 0.18 % measured.

```test:perf-work-stable
reductions/1 of the same function counts within 0.5 % across ten runs, idle and beside four busy loops, and a counted run that collects is an error
```

**A counted run that a code purge crossed is run again** (visualize #1126, D-313). A purge anywhere in the VM sends every process system tasks (`erts_code_purger`'s check for old code, then `erts_literal_area_collector`'s request to copy out released literals), and the BEAM charges a task's work to the process that runs it: one purge injected into a counted run moved a count of 200,017 to as much as 200,766. The suite purges as it runs (the compiler's temporary modules, a doctest's compiled examples), so `reductions/2` finds both cleaners in the process table by their initial calls, reads their status and reductions before the counted process is spawned and once it is down, and **runs the counted run again in the same heap** when either was not waiting at a read or did the work of a walk over the process table, at least a reduction for every process: a task reaches the counted process only in such a walk, and a cleaner wakes for a few reductions, reaching no process, hundreds of times a suite, which under load re-ran a slow gate's counted runs faster than they ended (macaw_frame#85). The reads are taken under one lock every counted run shares, since reads that contend for a cleaner make it work. A crossed run is not judged by its collections either, since the literal copy can force one.

```test:perf-work-purge
a purge injected while the counted run is alive makes reductions/2 run it again, and the answer equals the count of an uncrossed run; an uncrossed run is counted once
```

**The counted function waits on no other process** (visualize #1135, D-315). A `receive` that finds its message already queued costs fewer reductions than one that waits for it, so a wait's count is the race's, not the code's. Everything a gate counts is synchronous work in the calling process; a gate over work that spans processes (a contained cell's turn) is `macaw_live` 07's.

**Gates count macaw_data's Elixir path** (visualize #1056). `reductions(fun, native: :elixir)` sets `Macaw.Data.Native.enter(:elixir)` inside the counted process itself, where it ends with the run; calling `Macaw.Data.Native.elixir/1` inside `fun` would do the work in a process of its own and count only its plumbing. Reductions do not count a native kernel's work, so every gate counts the Elixir path; and since this package builds no native code (00, owner, 2026-11-16), every `:benchmark` test runs that path too. What macaw_data's kernels are worth is macaw_data's to measure, not this package's (§5.5).

```test:perf-work-native
reductions/2 with native: :elixir counts the Elixir path's work in the counted process whether or not the kernels are loaded, and an unknown scope is an error naming it
```

### 1.2 How a gate is pinned {#perf-pinning}

- **Two counts.** A gate counts its function twice; the two must agree within **0.5 %**, else the test fails with both numbers, so a count that is not a property of the code is reported as such and never mistaken for a regression. The bound is asserted on the higher count.
- **A pinned bound** is the count measured when the gate was written, plus a tenth, written in the test with the date and the measured count in a comment. The tenth is under each defect a gate exists for; a gate whose margin would hide its defect states a tighter one.
- **A carried bound** (§5) is visualize's number, held as it is.
- **A structural gate** (§2–§4) is a count of calls, not of reductions: exact, with no margin.
- **One test per scene and target.** No gate test carries the work of several fixtures (visualize #735); a failure names the scene and the target.
- **Raising a bound** is a change to this spec: the bound and its measured count move together, with the reason.

```test:perf-pinning-rule
every gate test counts twice and fails on a disagreement over 0.5 % with both numbers; every pinned bound carries its measured count and date; no gate test covers more than one scene and target
```

### 1.3 The scenes {#perf-scenes}

Every gate runs over the Frame's own fixtures (14 §1): the catalog fixtures of 13, one per catalog fragment with its fixture data, rendered at 700 × 450, plus the grid of §5.1 and the scrolling line of §5.2. A fixture is a frame document, its bindings and its deliveries as captured static sources (macaw_data#308), so a gate fetches frozen data like any page. There is no gallery app (00, out of scope).

## 2. Compile once, tick cheaply {#perf-compile-once}

**Composition, validation, layer-kind resolution and scale setup happen when the document, a binding or the budget changes, never per tick** (macaw#334 §9). A Frame's `init/2` compiles (02 §compilation); `delivery/3` re-maps one slot's data and nothing else; `size/2` re-lays out; `bound/3` takes one changed parameter (01).

**The gate is structural**: over every catalog fixture, `Macaw.Frame.Test.Trace` counts the calls made during `delivery/3` followed by a render, and the count of calls into composition (`Macaw.Layers.Fragment.stack/2`, the use-site resolution), validation (the frame document type's `validate`), layer-kind resolution (the registry's lookup) and scale setup (each scale's construction from a domain declaration) is **zero**. `size/2` may re-lay out but calls no composition, validation or kind resolution either.

**The cost gate**: a delivery of a fixture's whole data, counted, is under its pinned bound (§1.2), and it is **under a third of `init/2`'s count** on the same data, so a tick that silently re-compiled would fail by name before its own bound moved.

```test:perf-compile-structural
delivery/3 and a render of every catalog fixture call no composition, validation, kind resolution or scale construction; size/2 calls no composition, validation or kind resolution
```

```test:perf-compile-cost
a delivery of each catalog fixture is within its pinned bound and under a third of init/2 on the same data
```

## 3. Layers read packed columns {#perf-columns}

**A layer reads a delivery's packed columns, never rows through `Macaw.Data.Table.get/2`** (macaw#334 §9). A generic per-row read cost 1.25× over 100k rows and broke visualize's viewport budget (macaw_data#294). Every layer kind, the crosshair's arrays, the hit index, the incremental strips (`filter_to_regions/3`) and the keyboard's points read columns.

- **Structural**: over every catalog fixture and every layer kind's kit fixtures (04), the count of calls to `Macaw.Data.Table.get/2` and `Macaw.Data.Table.rows/1` during `delivery/3` and a render is **zero**. This is also a layer-kit check (04, 14 §8), so a third-party kind is held to it.
- **Linear**: a line layer's delivery over 100,000 rows counts at most **10.5 times** its delivery over 10,000 rows of the same shape, so no per-row cost hides in a constant.

```test:perf-columns-structural
no catalog fixture and no kit fixture of any registered kind calls Table.get/2 or Table.rows/1 during a delivery or a render
```

```test:perf-columns-linear
a line layer's delivery over 100,000 rows counts at most 10.5 times its delivery over 10,000
```

## 4. Hover stays on the client {#perf-hover}

**Only intent that changes what is asked reaches the server** (macaw#334 §9). A hover, a crosshair's snap, a tooltip, a legend toggle, a received bus value, a brush in progress and a zoom that stays within the drawn domain cost the server nothing: no event, no render, no reduction. A finished brush, a pick, a zoom that needs detail and a declared click do reach it, once per gesture (10 §7).

- **Structural, on the client**: under the hook harness (14 §5), a thousand pointer moves over each hook, a received hover, a brush drag before release and a zoom within the drawn domain push **zero** events; a release pushes exactly one.
- **Structural, on the server**: a Frame's declarations carry no event for hover (01), so there is no handler for it to run.

```test:perf-hover-client
a thousand moves over the tooltip, crosshair, brush and zoom hooks, a received hover and a drag before release push no event, and a brush release pushes exactly one
```

## 5. Carried budgets {#perf-carried}

### 5.1 The interactive grid {#perf-grid}

**A Frame of 2,500 keyed items on two band scales (a 50 × 50 grid, one rect per cell styled by its state, a count on some, a declared click) redraws one move in at most 100 ms on the server and at most 200 KB of changed dynamics on the wire, uncompressed, on SVG, the canvas commands and the binary canvas** (visualize spec/12 §6, D-202). **The 480-item grid (16 × 30) redraws one move in at most 25 ms.**

- **The move** is the Frame's `delivery/3` with the next state's rows, then its render, then LiveView's diff of the render against the one before (`Phoenix.LiveView.Diff`, JSON-encoded, as the socket carries it). Socket compression is the host's option and counts for nothing.
- **The work, in reductions, pinned from visualize's** (`drawn/4` with its caches, #814, a tenth above the count measured):

  | Grid | SVG | Canvas commands | Binary canvas | Stands for |
  |---|---|---|---|---|
  | 50 × 50 (2,500) | 3,350,000 | 3,400,000 | 3,500,000 | ≤ 100 ms |
  | 16 × 30 (480) | 660,000 | 670,000 | 690,000 | ≤ 25 ms |

  These are visualize's bounds for its drawing; the Frame's is the same work under a different module, so it is held to them and, by the parity gate (§7), to no more than visualize's count on the same scene.
- **The bytes**: one move's diff is at most **200 KB** and under **a tenth of the first render's**, so a drawing re-sent whole per move fails by name. visualize measured 1.2–2.5 KB with keyed segments (D-203, D-204), against 1.3–2.8 MB without.
- **The stream's bytes count** (macaw_frame#63): on the binary canvas a move's wire is its diff, which carries each changed segment's key and token, **plus the binary frames** that carry their bytes (macaw_live spec/05 §9.2, header and bytes), as the runtime sends them with the channel joined; the first render's is its markup with every segment in Base64. A changed segment's raw bytes are at most **three quarters** of their Base64, and a connected move calls `Base.encode64` not once.
- **The defects the margin catches** (visualize's measurements at 2,500 cells): a band lookup that walks its domain (+0.9 M), every item serialized again (+1.4 M), the keyboard's points written again (+0.5 M). The band scale's own gate holds a lookup over 1,000 categories to its cost over 10 (06).
- **The milliseconds** are a `:benchmark` test: the median of five moves once the heap has settled, in a process sized as `macaw_live`'s contained cell sizes one (`macaw_live` 02), on an idle host.

```test:perf-grid-work
one move's delivery and render on the 50 x 50 and 16 x 30 grids counts within the table's bound on each target, one test per grid and target
```

```test:perf-grid-wire
one move's LiveView diff on the 50 x 50 grid is at most 200 KB and under a tenth of the first render's, on each target
```

```test:perf-grid-stream
on the binary canvas a move's frames carry its changed segments raw, their bytes at most three quarters of their base64, its wire counting the frames; a connected move calls no Base.encode64 and counts within the grid's bound
```

```test:perf-grid-ms
(benchmark) the median of five moves is at most 100 ms on the 50 x 50 grid and 25 ms on the 16 x 30, on each target
```

### 5.2 The viewport {#perf-viewport}

**A sixteen-times window adds under 60,000 reductions to a delivery** (visualize spec/14 §12.5, #812; visualize's "tick" is a `delivery/3` here, never the `tick/2` callback). A scrolling line on a `:linear` x with a relative window, on a 140 × 100 plot with ten x ticks: a tick over a window of 200 on 280 rows, and a tick over 3,200 on 4,480 rows, each counted after a first tick, differ by **under 60,000 reductions**. visualize measured the difference at 44,000–47,000 on a tick of about 52,000; rebuilding the neighbors as a list per row added about 78,000. The bound is on what the window adds, not on a ratio, since a ratio moves with work the tick does whatever its window. It holds on the packed path (macaw_frame#62): the window column read where it lies, mapped to pixel binaries in one pass (06 §3.3), gap-broken, reduced by M4 and summarized over the binaries and its path written from M4's points (04 §1.12), so the window adds work a row only in single passes over buffers, and terms only for the points drawn; what it allocates is pinned beside the reductions, a regression bound.

At scale **a scroll tick carries its strip, not its window**: a thousand-row window on 100 px scrolled 20 px writes the rows of the strip and their neighbors (about 200 and six), never the 1,001 of a full redraw, counted as the rows `filter_to_regions/3` keeps (10 §4.9).

```test:perf-viewport-window
a delivery over a window sixteen times larger, with sixteen times the rows, adds under 60,000 reductions
```

```test:perf-viewport-strip
a scroll tick of 20 px on a 1,000-row window over 100 px encodes the strip's rows and their neighbors, not the window's
```

### 5.3 Still renders {#perf-still}

**Every catalog fixture's still render at 700 × 450 counts within 4,000,000 reductions** (visualize spec/14 §12.6, #469): `init/2`, the deliveries and a render in socketless mode. A fixture whose purpose is to be expensive declares it in its fixture (`cost: :heavy`) and is held within **40,000,000**, and must exceed the light bound, so a class that no longer describes its fixture fails too.

```test:perf-still-rule
each catalog fixture's still render counts within 4,000,000 reductions, a heavy one within 40,000,000 and over 4,000,000, one test per fixture
```

### 5.4 Bounds of the drawing library {#perf-draw}

**`Macaw.Draw`'s cost claims, their list and their absolute pins moved with it to macaw_draw** ([macaw_draw spec/12 §5.4, §8](https://github.com/dcoai/macaw_draw/blob/main/spec/12-performance.md#perf-draw)), counted there as here (§1). The Frame's own: a 1,000-row scatter's hit index is computed once per drawing (10 §7.3).

### 5.5 The live frame {#perf-live-frame}

**The frame budget is a 60 Hz frame, 16.7 ms** (visualize spec/12 §6, #998): visualize's spec/14 §12.6 states no figure, so this is the figure 08's force tick, 09's triangulating steps and §8 are held inside. It is a target the benchmark reports against, not a gate.

**A live Frame is measured on its real loop** (visualize #988, #998). `Macaw.Frame.Test.FrameLoop` runs one full-width Frame (1,140 px plot, resolution `1`) over a slot holding a sliding window of 50,000 rows of three columns, `t` (integer microseconds one second apart, the window field), `v` and `w` (floats), held in 1,000-row chunks. Each frame delivers the window with one new chunk at its end and one gone from its start, then renders. The charts, one per run: `"dashboard"` (a line at the slot's derived budget, `4 × w` rows, 05), `"line"`, `"area"` and `"point"` (the whole window drawn), and `"lttb"` and `"m4"` (a line whose slot reduces through those operations to the plot). Every layer renders `:svg` (10 §2.7), so the run measures the whole drawing. The loop's other half (the source's merge and trim, the reduction to a budget, the process boundary) is `macaw_live` 07's; this file pins the Frame's part, `delivery/3` and the render.

- **The benchmark** (`:benchmark`) reports the median and 95th-percentile milliseconds of a frame over 30 frames after 5 warm-up, the median reductions (§1.1, `native: :elixir`), the SVG's bytes and the parts of the drawing the delivery reused and computed (10 §6), on macaw_data's Elixir path (§1.1), the one path a pure-Elixir package builds; there is no run with macaw_data's kernels, which this package cannot build (owner, 2026-11-16).
- **The reference** is visualize's last measurement of the cell's share (macaw_data's Elixir path, hooks unarmed, D-277, #1076, #1084), which the parity gate (§7) holds the Frame to on the same workload:

  | Chart | Cell reductions a frame | SVG bytes | Reused / computed |
  |---|---:|---:|---:|
  | `"dashboard"` (line at `4 × w`) | 0.47 M | 44,932 | 0 / 14 |
  | `"line"` | 5.90 M | 79,035 | 10 / 4 |
  | `"area"` | 9.86 M | 1,775,148 | 10 / 4 |
  | `"point"` | 21.63 M | 2,746,712 | 10 / 4 |
  | `"lttb"` | 5.35 M | 24,633 | 5 / 16 |
  | `"m4"` | 5.90 M | 78,971 | 5 / 16 |

  No chart fits the frame budget there; the nearest, a line at its derived budget, took about 100 ms. The table records where the work is, not a promise.
- **The default suite keeps the workload running** at 2,000 rows and 100-row chunks with no clock: every chart's frame draws, the window slides with the holding the same size, and a `"point"` frame draws one circle per held row. **Its pin** is an `"lttb"` Frame at 20,000 rows, 1,000-row chunks: a delivery with one new chunk, from a cache warmed by the delivery before, reuses parts, computes the changed ones, and counts less than the same delivery with no part held.

```test:perf-live-frame-loop
the frame loop at 2,000 rows draws every chart each frame with the window's size steady, and an lttb Frame at 20,000 rows reuses parts on a one-chunk delivery and counts less than the same delivery with nothing held
```

```test:perf-live-frame-ms
(benchmark) the frame loop at 50,000 rows, run inside macaw_data's Elixir path, reports median and p95 ms, median reductions, SVG bytes and reuse for every chart, and no run of it loads macaw_data's kernels
```

### 5.6 Hooks computed on interest {#perf-hooks-interest}

**The server computes a hook's data only while a viewer is using it** (visualize #1062, #1070, D-277, D-278). Profiled on visualize, a 50,000-row line spent 12 M of its 15 M reductions a frame writing its crosshair arrays and keyboard points that no one was reading, and the arrays were 875 KB against a 79 KB SVG. So the crosshair's arrays and the keyboard's reach (10 §7.4, 11) are computed only while the client has said a pointer is over the plot or the keyboard stands on a point; otherwise a delivery computes neither.

- **Unarmed, structural**: a delivery and render of a 50,000-row line with no interest declared calls neither the crosshair's array builder nor the keyboard's reach.
- **Armed**: the crosshair is computed at the plot's resolution (visualize: 0.56 M and 20 KB for a 50,000-row line) and the keyboard answers the one point it stands on, following it each frame: **a followed point costs a 50,000-row line under 300,000 reductions a frame** (visualize: 174 k for the reach indexed, the row found again and the answer), and **one answer under 2,000** (visualize: 0.9 k). The reach reads each row's value once to count the series, so it stays linear in the rows.
- **Both armed add under 1,000,000 reductions** to the unarmed delivery of the 50,000-row line (visualize: 0.73 M).

```test:perf-hooks-unarmed
a delivery and render of a 50,000-row line with no hook interest calls neither the crosshair array builder nor the keyboard reach
```

```test:perf-hooks-armed
on a 50,000-row line a followed keyboard point costs under 300,000 reductions a frame and one answer under 2,000, and crosshair and keyboard armed together add under 1,000,000 to the unarmed delivery
```

### 5.7 Provisional parts {#perf-provisional}

**A claim adds a bounded cost** (visualize #1128, D-274). A layer drawing a delivery with `served.complete_until` (04 §1.12) is counted against the same layer with no claim, by §1.1, one test per kind, over 50,000 rows with the claim at 45,000:

| Bound | Holds |
|---|---|
| a `line` with a claim | under twice the plain line (visualize ×1.62: its dashed tail draws whole where the whole line reduced) |
| an `area`, `circle`, `symbol`, `rect` with a claim | under 1.5 times the plain layer (visualize ×1.24 to ×1.34) |
| the cost follows the rows | 50,000 rows with a claim at 45,000 under 5.5 times 10,000 rows with a claim at 9,000 (visualize ×4.78 to ×4.99; `n log n` would be about ×5.9) |
| a claim past every row | an `area` whose claim no row reaches under its plain count plus 15 reductions a row (visualize about 12 a row) |

A layer drawn once per part would be twice its plain count or more, so the first two rows catch it.

```test:perf-provisional-rule
over 50,000 rows a claim at 45,000 costs a line under 2x and an area, circle, symbol and rect under 1.5x their plain counts; the cost scales under 5.5x for 5x the rows; a claim past every row costs an area under 15 reductions a row more
```

### 5.8 The raster target {#perf-raster}

**The raster target's cost is macaw_draw's** ([macaw_draw spec/12 §5.8](https://github.com/dcoai/macaw_draw/blob/main/spec/12-performance.md#perf-raster)): two port opens a render, the version probe and the render, and nothing held between calls. The Frame's `png/3` (10 §10.2) is that raster of its standalone SVG.

## 6. The benchmark harness {#perf-benchmark}

`Macaw.Frame.Benchmark` measures what the gates count, in time and bytes, so a person can see the trade between targets. It is in `lib/` and reads a clock only through its `clock:` option.

```elixir
@spec run(keyword()) :: {:ok, result()} | {:error, [fault()]}
@spec stream(keyword()) :: {:ok, stream_result()} | {:error, [fault()]}
@spec format(result() | stream_result()) :: String.t()
```

**`run/1`** times a fixture's render per target, after 10 untimed warm-up renders:

| Option | Default | Meaning |
|---|---|---|
| `:fixture` | the line fixture | a catalog fixture's name, or a frame document with its deliveries |
| `:rows` | `500` | rows per render, drawn from the fixture's generator |
| `:iterations` | `100` | timed renders per target |
| `:size` | `{800, 600}` | the frame's size |
| `:targets` | `[:svg, :canvas, :binary, :incremental]` | the targets measured |
| `:clock` | `fn -> System.monotonic_time(:microsecond) end` | a zero-arity monotonic clock |

Its result: `config`, then per target `%{avg_us, renders_per_second, avg_bytes, total_ms, reductions}` (`reductions` by §1.1, one count per target), `incremental` also `scroll_delta` (`20` px), and `comparison` (each target's time as a ratio of SVG's, rounded to two places; the fastest; the smallest per frame).

**`stream/1`** renders deliveries for a fixed duration per target (`:duration_ms`, `5000`) and answers per target `%{frames, fps, rows_per_second, total_bytes, actual_ms}`, with `fps = frames / max(actual_ms / 1000, 0.001)`. The loop reads the clock once at the start and once per iteration, rendering while the reading is under `start + duration_ms`; nothing but clock readings enters the elapsed time (visualize D-39).

**`format/1`** answers fixed-width sections, one per target, then a comparison (fastest, sizes, a hundred frames' bandwidth). A bad option is a fault by path, never a raise.

```test:perf-benchmark-run
run/1 on a fake clock answers every key for every target, ratios from the clock's readings alone, and a bad option as a fault
```

```test:perf-benchmark-stream
stream/1 on a fake clock renders while the reading is under the duration and computes fps from readings alone
```

## 7. The parity gate {#perf-parity}

**The same designs on the same data cost no more through `macaw_frame` than through visualize** (macaw#334 §9). Copying visualize along new seams must not lose the work its milestones bought back (#809, D-203–D-206).

- **The target is recorded.** visualize's side was counted **once**, by §1.1 as the Frame's side is, at visualize's commit 0d8576b against the family commits `macaw_frame` main took at 97f4699 (macaw_data 0.20.1, macaw_layers 93a732e), on Elixir 1.20.4 and OTP 29.0.5, the CI image's, on 2026-12-01 (#136). Two recordings agreed within 0.05 %. The record is `test/support/parity/visualize.exs`, its provenance in it, and visualize's still picture of each scene is `test/support/parity/svg/`. The gate runs in the package's own suite. **visualize is no dependency of the repository**, of any kind or scope: no project, lock or CI job loads it.
- **The scenes** are the 13 Frame fixtures (§1.3) there were at the recording, and the 50 × 50 grid. Each was paired with a hand-written visualize design that draws the same picture (migrating designs is out of scope, 00), and that picture was recorded. A scene whose Frame picture does not match visualize's recorded one fails: their raster at 1× must match within the raster goldens' tolerance (14 §3). A fixture added later has no visualize count; its cost is held by its own pinned bound (§1.2), not by this gate.
- **What is compared**, per scene and target, each by §1.1 in the same way on both sides (visualize's column is what was recorded):

  | Step | `macaw_frame` | visualize |
  |---|---|---|
  | compile | `init/2` | `Visualize.Chart.compile/2` |
  | still render | socketless render | `Visualize.Chart.render/2` |
  | a tick | `delivery/3` and a render | `Visualize.Chart.Compiled.tick/2` |
  | a grid move | §5.1's move | `Visualize.Components.Chart.drawn/4` with its caches |
  | wire bytes | the move's diff | the component's diff |
  | a live frame | §5.5's delivery and render, the Elixir path | the cell's share of `Visualize.Test.FrameLoop`'s frame |

- **The bound**: the Frame's count is at most visualize's recorded count **plus 0.5 %**, the residue of §1.2, and its bytes at most visualize's. A scene the Frame draws on a target visualize does not have (the incremental chain) is held to its own pinned bound instead.
- **The allowances** (macaw_frame#64): the Frame's count leaves out the work of the Macaw model that visualize's step does not do, each part counted in the same test by §1.1 and named in its failure message, and nothing else. They are the data table (11 §4) and the summary's derivation (11 §2.1), which every drawing carries for its accessible path; on a scene of several slots, every delivery before the last, since the contract hands a Frame one slot a delivery (01 §3.3) where visualize ticks all its sources at once; and on the wire, the token (01 §4.4) and the item attributes the contract writes for identity-addressed events and cues (`data-mw-identity`, `data-mw-value`, `data-mw-cue`, 10 §7), left out of the Frame's render before the move is diffed. A cost of the Frame's own code is never an allowance: it is fixed, or the gate fails. The gate is part of the `test` job, which is required.
- **The record is never edited.** visualize is not run again, so a count in it is not a number that can be measured anew. A change to the Elixir or OTP the CI image runs moves the Frame's counts and not the record's. If that takes a step past its bound, the gate fails with both counts like any regression, and the answer is the Frame's code, or a change to this section that names the new toolchain, the Frame's counts measured on it before and after, and the reason (§1.2's rule for raising a bound). It is never a silent edit of `visualize.exs`.

```test:perf-parity-record
the record names its provenance and covers its scenes' compile, still render and tick, every grid size's move, the grid's wire bytes and the live frame, with a picture of every scene; every scene it names is a Frame fixture
```

```test:perf-parity-no-visualize
visualize is no dependency of the repository: no mix file or lock names it
```

```test:perf-parity-scenes
every scene has a recorded visualize picture, and the Frame draws the same picture within the raster tolerance before any count
```

```test:perf-parity-cost
for each scene and target, compile, still render, tick and grid move count at most visualize's recorded count plus 0.5 % beside the named allowances, and wire bytes no more than visualize's
```

## 8. Absolute bounds of the drawing library {#perf-draw-absolute}

**The drawing library's absolute pins moved with it to macaw_draw** ([macaw_draw spec/12 §8](https://github.com/dcoai/macaw_draw/blob/main/spec/12-performance.md#perf-draw-absolute)), with every measured count and date unchanged (dco-tek/macaw/macaw#478 step 7).

## Decisions made in this file {#perf-decisions}

- **The parity gate's target is visualize's recorded counts, frozen** (owner, 2026-12-01; #135, #136). It was first a separate Mix project, `parity/`, that loaded visualize at a pinned commit beside the package. Since a VM loads one copy of each dependency, visualize then had to compile against the exact family commits the package took, so every family rename waited on visualize (#133, dco-tek/visualize#1166). visualize no longer moved the target, so its counts and pictures were recorded once and the repository depends on it in no way (§7).
- **Each parity scene was a hand-written visualize design beside the frame fixture**, checked to draw the same picture by raster before it was counted. The designs are `parity/` at 97f4699, and how they were recorded is on #136. The pictures they drew are recorded, so the raster check still runs (§7).
- **The 2,500-item grid is held to visualize's `drawn/4` bounds as they are** (3.35 M, 3.4 M, 3.5 M; 660 k, 670 k, 690 k), since it is the same work under new modules (§5.1).
- **Compile-once is gated structurally** (zero calls into composition, validation, kind resolution and scale construction per delivery), plus a delivery under a third of `init/2`, rather than by a bound alone (§2).
- **Column reading is gated structurally** (zero `get/2` and `rows/1` calls) and by a linearity bound, 10.5× for 10× the rows (§3).
- **Still renders keep visualize's gallery budgets**, 4 M light and 40 M heavy at 700 × 450, applied to the catalog fixtures (§5.3).
- **The benchmark harness counts reductions beside its times**, so its report and the gates speak one unit (§6).
- **The frame budget is 16.7 ms**, a 60 Hz frame, as visualize took it when its own spec stated none; it is the target 08, 09 and §8 refer to, reported by benchmarks, never a gate (§5.5).
- **Gates and benchmarks run on macaw_data's Elixir path**, since a native kernel's work is not in a reduction count and a pure-Elixir package cannot build the kernels; their worth is macaw_data's to measure (§1.1, §5.5).
- **The raster's version probe runs per call**, one extra port open, rather than a cache in `:persistent_term`, so the raster target reads only its arguments; the cost is gated structurally and timed by a benchmark (§5.8).
- **The live frame keeps visualize's workload** (50,000 rows, 1,000-row chunks, six charts) with only the Frame's half here; the board's half is `macaw_live` 07's (§5.5).
- **Hooks' data is computed on interest**, carried from D-277 and D-278, with visualize's measurements as bounds rounded up (§5.6).
- **The reference sizes of §8 are this file's choice**: the larger size of each ratio claim, or a size the catalog draws, so one run serves both the ratio and the pin (§8).
- **A drawn path cached in data coordinates is not carried over** (visualize #996): it saved about 5 % of a frame, needed `vector-effect: non-scaling-stroke`, an origin offset for single-precision browsers and affine scales, and pays only once a frame no longer walks every row.
