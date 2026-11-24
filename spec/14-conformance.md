# 14 — Conformance {#frame-conformance}

This file is how `macaw_frame` shows it meets its specification: the fixtures every test draws from, the **SVG goldens** and the **raster goldens** with the bundled font, the **round-trips through composites**, the **color-positions test**, the **hook harness**, the **layer kit and the component kit run as tests**, and the **never-raise properties**. It is visualize's spec/12 (testing and conformance) carried into Macaw's model, with Macaw's family gates (spec traceability, spelling, atoms, raises, advisories) in place of visualize's own (`mix vis.surface`, `vis.headings`, `vis.citations`). Every rule of every file has a `test:` hint, and the family's traceability gate holds each hint to a test that verifies it.

What it rests on: the gates of 12 (performance), the checks of 04's layer kit, macaw_component 04's component kit, and the tests 10 names for its renderers and hooks. This file says how they run; their content is theirs.

| Module | What it is | From visualize |
|---|---|---|
| `Macaw.Frame.Fixtures` (test support) | the catalog fixtures: a frame document, bindings and captured deliveries per catalog fragment (§1) | `Visualize.Designs` (`test/support/designs.ex`) |
| `Macaw.Frame.Test.Golden` (test support) | the golden writer and comparer: render, compare byte for byte, regenerate on purpose (§2) | the `write!/0` functions of visualize's golden tests |
| `Macaw.Frame.Test.PNG` (test support) | a PNG decoder to RGBA pixels, the pixel tolerance and the ink comparison (§3) | `Visualize.PNGPixels` |
| `Macaw.Frame.Test.CanvasReplay` (test support) | a binary stream's decoded records replayed as an SVG document, so a raster test reads what a stream draws (§3) | `Visualize.CanvasReplay` (`test/support/canvas_replay.ex`) |
| `Macaw.Frame.Test.JsHooks` (test support) | the node driver for the hooks (§5) | `Visualize.JsHooks` |
| `test/support/js/dom_stub.js` | the recording DOM and canvas stub (§5) | visualize's `test/support/js/dom_stub.js` |
| `Macaw.Frame.Test.Encoders` (test support) | the list of canvas encoders and the hook that replays each (§5) | `Visualize.CanvasEncoders` |
| `Macaw.Frame.Test.PaintTable` (test support) | what SVG draws against what each canvas draws: paints, text placement and fonts, one table over every drawn element type (§5) | `Visualize.Test.PaintTable` (`test/support/paint_table.ex`) |
| `Macaw.Frame.Test.Loading` (test support) | the suite's preload of every module before the tests run (§7) | `Visualize.Test.Loading` (`test/support/loading.ex`) |
| `Macaw.Frame.Test.Mailbox` (test support) | a call from another process seen arriving in a server's mailbox (§7) | `Visualize.Test.Mailbox` (`test/support/mailbox.ex`) |
| `ci/test_verdict.exs` | runs `mix test` and fails a run that ended without ExUnit's result (§6) | visualize's `scripts/test_verdict.exs` |
| `Macaw.Frame.LayerKit` | the layer kit, as checks and as `use` in a test module (§8) | new (visualize's style-key and encoder guards, generalized) |
| `Macaw.Frame.Test.Generators` (test support) | `StreamData` generators: scenes, paths, documents, deliveries, byte streams (§9) | `Visualize.ChartGen`, `Visualize.PathGen` |
| `ci/*.exs` | the family's gates: spelling, atoms, raises, advisories, spec links (§6) | visualize's `mix vis.*` tasks |

## 1. Fixtures {#conformance-fixtures}

**Every test draws from one set of fixtures**, `Macaw.Frame.Fixtures`: for each catalog fragment of 13 (the first cut's charts, maps and diagrams), a frame document using it, its bindings (the shape of the component context's `bindings`, macaw_component 02 §2), its slots' schemas, and a delivery per slot as a **captured static source** (macaw_data#308), so every test fetches frozen data the way a page does. A fixture has a name (`"line"`, `"stacked_area"`, `"world_hexbin"`), a size (`{700, 450}` unless it says otherwise) and an optional `cost: :heavy` (12 §5.3). `Fixtures.names/0` lists them; `Fixtures.get/1` answers one or `:error`.

- **The fixtures are the catalog.** `names/0` holds exactly one fixture per catalog fragment of 13, by name: a fragment added without a fixture, or a fixture left behind by a removed fragment, fails.
- **The fixtures are the component kit's fixture set** (macaw_component 04 §3, §8 here), and the scenes of the goldens (§2–§3), the round-trips (§4), the performance gates (12 §1.3) and the parity gate (12 §7). There is no gallery app (00).
- **One test per fixture**, generated at the module's top, its body a helper the generated test calls, so a failure names the fixture and no test carries more than one fixture's work (visualize #735). No test loops over the fixtures inside its body; a scan of the test files refuses one (§7).

```test:conformance-fixtures-catalog
Fixtures.names/0 holds exactly one fixture per catalog fragment of 13, each with a document, bindings, schemas and captured deliveries, and get/1 answers :error for an unknown name
```

## 2. SVG goldens {#conformance-svg-goldens}

**A golden is a render compared byte for byte** with a committed file. It catches every change to a picture, and a change on purpose regenerates it in the same commit.

| Golden | What it records | Owner |
|---|---|---|
| `test/support/golden/frames/<fixture>.svg` | each catalog fixture's socketless render, the Frame's whole markup | 01, 10 |
| `test/support/golden/frames/<fixture>.binary` | each fixture's binary canvas stream in live mode, decoded to records as text by the reference decoder | 10 §4 |
| `test/support/golden/axis.txt` | every axis orientation and tick format over fixed scales | 06 |
| `test/support/golden/ticks.jsonl` | d3's own `ticks`, `tickStep`, linear `nice` and log `ticks` answers over hand-picked and seeded random domains and counts, copied from visualize's `ticks_golden.jsonl` with its writer `ticks_golden.mjs` | 06 §16 (`scales-ticks-golden`) |
| `test/support/golden/curves.txt` | every curve generator over fixed points | 07 |
| `test/support/golden/layouts/<layout>.txt` | the tree, treemap, pack, partition, sankey and chord layouts over fixed hierarchies and graphs | 08 |
| `test/support/golden/projections.txt` | every projection type, forward and inverse, over the 9 × 9 grid of longitudes `[-170, -120, -60, -15, 0, 15, 60, 120, 170]` and latitudes `[-80, -60, -30, -5, 0, 5, 30, 60, 80]` at `scale(100)`, nine decimals, negative zero folded | 09 |
| `test/support/golden/geo/clip.jsonl`, `circle.jsonl` | d3-geo's own output for the clip and the circle cases, generated once by hand against d3-geo outside the repository | 09 |
| `test/support/golden/contours.txt` | contours and density over fixed grids and points | 09 |

- **Byte equality.** A golden test renders and compares the whole text; a difference fails with the first differing line.
- **Drift.** The set of golden files of each kind equals the set of things it records (fixtures, layouts, projection types), so a fixture added without a golden, or a golden left behind, fails.
- **Regeneration is on purpose.** Each golden module documents its command, `MIX_ENV=test mix run -e '<Module>.write!()'`, run only when the picture changes on purpose, and the regenerated file is committed with the change that caused it. A golden is never regenerated to make a failing test pass without the spec or the code changing on purpose.
- **Every `d` attribute** in a frame golden has the form `Macaw.Draw.IR.Path.to_string/1` writes (no space inside a `d`), so no component reacquires a serializer of its own (visualize D-71).
- **A golden of a third party's output** (d3-geo's) is compared within a numeric tolerance stated by its owner (09), not byte for byte, and its header names the generator's version and command; the test never runs node.
- **The ticks golden is held exactly** (visualize #878): it is d3's output, one JSON case per line with every number as `JSON.stringify` writes it, and the port is the same arithmetic on the same doubles, so every case equals (06 §16). Its header names the d3-array and d3-scale versions; it is regenerated by hand with its `.mjs` writer against d3 installed outside the repository, only when the rule changes on purpose or d3 moves to a later release, and the test never runs node.

```test:conformance-ticks-golden-provenance
the ticks golden's header names the d3-array and d3-scale versions and its writer, the file is in the drift set of section 2, and no test runs node to read it
```

```test:conformance-svg-goldens-rule
each catalog fixture's socketless render equals its committed SVG golden byte for byte, and its binary stream's decoded records equal theirs
```

```test:conformance-golden-drift
the golden files of each kind are exactly the things they record, so a missing or left-behind golden fails by name
```

```test:conformance-golden-path-form
every d attribute in every frame golden is in the form IR.Path.to_string/1 writes
```

## 3. Raster goldens {#conformance-raster-goldens}

**Every catalog fixture has a raster golden** (visualize spec/12 §6, #474), `test/support/golden/raster/<fixture>.png`: the fixture's `Macaw.Frame.Output.png/3` (10 §10.2) at `scale: 1` and `background: "#ffffff"`, with the **default font configuration**, the bundled faces with the system's fonts off (10 §9.6).

- **The bundled font.** The goldens see only `priv/fonts/`, **DejaVu Sans regular and bold, and no other face**, so they do not depend on the host's fonts, and the CI image has none. Serif and monospace faces are a later addition, bundled only if a catalog design asks for one; until then a fixture that names a serif or monospace family is drawn in the bundled sans and is not a raster fixture. The faces ship in the package, under the Bitstream Vera license with DejaVu's changes in the public domain, their notice `priv/fonts/LICENSE`. The regular face is copied from visualize's `test/support/fonts/`, which holds no other; the bold face comes from the DejaVu fonts release, under the same license, beside it (10 §9.6).
- **No warnings.** Each fixture answers `{:ok, png, []}`: no family missing against the bundled faces, nothing else resvg reports. A fixture that gains a family the configuration lacks fails here, not in a host's alert.
- **Within a per-pixel tolerance.** Both PNGs are decoded to RGBA by `Macaw.Frame.Test.PNG` (inflate the `IDAT` data, undo the five scanline filters of PNG §9). They have the same width and height; a pixel matches when each of its four channels is within **8** of the golden's; a fixture matches when at most **0.1 %** of its pixels do not. The tolerance absorbs anti-aliasing that moves a step between rasterizer builds; a mark that moves, recolors or disappears exceeds it.
- **The rasterizer is pinned.** The goldens are rendered by the CI's pinned resvg (§6) and hold on the supported minimum (10 §9.4) with no pixel outside the tolerance; moving either pin is regenerating against it.
- **Drift.** The set of raster goldens equals the set of fixtures.
- **Decode once.** A test reads pixels from the decoded image, `PNG.pixel/3` taking the decoded `{width, height, pixels}`, never the PNG: decoding per read cost visualize a test its timeout (#732). Passing a PNG to `pixel/3` is a type warning, and the suite compiles with warnings as errors.
- **Regeneration** names the binary: `MACAW_FRAME_RESVG=/path/to/resvg MIX_ENV=test mix run -e '…RasterGoldenTest.write!()'`, documented in the test module, run only when a picture changes on purpose (its SVG golden changes with it) or a new resvg release moves pixels beyond the tolerance, and committed with the change.

```test:conformance-raster-goldens-rule
each catalog fixture rasterized with the default fonts answers no warnings and matches its golden with at most 0.1 percent of pixels outside 8 per channel
```

```test:conformance-png-decoder
the decoder reads a two-by-two image built by hand, one row unfiltered and one Sub-filtered, and pixel/3 refuses a point off the image
```

```test:conformance-raster-fonts
priv/fonts holds DejaVu Sans regular and bold and no other face, its LICENSE carries the Bitstream Vera notice covering both, and every raster fixture names only the sans family
```

**A reduced drawing keeps its ink where the whole one is** (visualize #1035, D-268). The device-pixel rules of 04 §1.12 and the `4 × w` budget of 05 are close to drawing every row, not equal, and the raster is where that is held. Tagged `:resvg`, so the `test` job runs it: two seeded 10,000-row series (a noisy sine and a near-flat line with rare spikes), drawn whole and drawn reduced to `4 × w` rows on a 150-high plot with no margin, at 200 px and 1× and at 150 px and 2×, are rasterized on white, and `PNG.ink_beyond/3` answers the fraction of one image's inked pixels with no ink of the other within one device pixel, counted both ways. The bounds are a little wider than visualize measured (04 §1.12 gives the measurements, 0.08 % lost and 0.03 % invented for M4), since a resvg release moves anti-aliasing, not where a line is:

| Drawing | Lost | Invented |
|---|---|---|
| a line reduced by `m4` | ≤ 0.2 % | ≤ 0.2 % |
| a line reduced by `lttb` | ≤ 4 % | ≤ 4 % |
| an area reduced by `m4` | ≤ 0.4 % | ≤ 3 %, on the sine only (a one-row spike is a sliver the reduced area draws a column wide) |

The same comparison holds the Frame's own device-pixel rules (a straight line at its device pixels, covered points left out, 04 §1.12) against drawing every row, one test per series, size and rule.

```test:conformance-raster-ink-bound
for both seeded series at both sizes a line reduced by m4 stays within 0.2 percent lost and invented ink beyond one device pixel, by lttb within 4 percent, an area by m4 within 0.4 percent lost and 3 percent invented on the sine, and the device-pixel line and covered-point rules within the m4 line's bound, counted both ways by ink_beyond/3
```

**A stream's raster is read through its replay** (visualize #1052, D-324). `Macaw.Frame.Test.CanvasReplay.svg/3` takes a binary stream's records as the reference decoder answers them (10 §4.8) and writes the SVG a canvas would draw from them: the style, paint state, transform, `save`/`restore`, path, `circles`, `rects`, `fill` and `stroke` records, from a canvas's defaults (black paints, a 1-wide butt-capped stroke with miter joins limited at 10, no dash), and with `clip: {x, y, w, h}` every draw clipped to that rectangle as an incremental region is. **A record it does not replay is a fault naming it**, so a picture is never compared with something missing from it. Rasterized, it holds an incremental scroll to the full redraw: the strip drawn over the shifted pixels, its clearing record (10 §4.9) included, matches the full redraw at the same window within the raster tolerance.

```test:conformance-canvas-replay
an incremental scroll replayed over the shifted previous frame, its clearing record included, rasterizes within the tolerance of the full redraw; a record the replay does not draw is a fault naming it
```

## 4. Round-trips through composites {#conformance-round-trips}

**Every catalog fragment and every fixture document round-trips through the kernel's sites** (visualize spec/12 §6, D-187). A frame document is a `macaw_layers` document type (02), so composition is the kernel's (macaw_layers 02 §8): `Macaw.Layers.Composite.decompose/1` cuts a whole document into inline sites, one kind each, and flattening them again answers the **canonical** document.

- **For every fixture**: `decompose/1` then flatten equals the fixture's canonical document.
- **For every catalog fragment** of 13, used at a use site with its parameters bound to their defaults: the stack flattened, decomposed and flattened again is the same document.
- **Every key of the type is covered**: the type's decomposition is checked against its schema description when the package compiles, so a key added to the frame document without a place in decomposition fails the build (visualize D-187).
- **The forms round-trip too**: each fixture's map form and JSON form read back to an equal document (02).

```test:conformance-round-trip-fixtures
decompose then flatten answers the canonical document for every fixture, and every catalog fragment's stack survives a second decompose and flatten unchanged
```

```test:conformance-round-trip-forms
every fixture document written to its map and JSON forms reads back equal, names as strings and no atom made
```

## 5. The hook harness {#conformance-hooks}

**The hooks are executed, not only read** (visualize spec/12 §6, #458). `Macaw.Frame.Test.JsHooks` writes the hook modules of `priv/static/macaw_frame/`, the client module of `macaw_component`, the stub and one scenario to a temporary `.mjs` file, runs `node` on it with `System.cmd/3`, and decodes the log the scenario prints as JSON; the assertions are ordinary ExUnit. No npm, no jsdom, no build step.

**The stub**, `test/support/js/dom_stub.js`, dependency-free, records what a browser would do:
- elements with `dataset`, attributes, `querySelector`, `querySelectorAll` and `closest` over tag, class, attribute and descendant selectors, `classList`, `contains`, `insertBefore`, `appendChild`, and a `getBoundingClientRect` the scenario sets; `Stub.markup(tag, attributes, children)`, and `JsHooks.markup/1`, which builds the tree from a render's SVG so a scenario runs over the markup the Frame rendered, not an imitation;
- `<svg>` elements answering `createSVGPoint` and `getScreenCTM` from their `viewBox` and rectangle;
- a canvas whose context records every method call and property assignment, scopes assigned properties with `save` and `restore` as a browser does, and records with each draw (`fill`, `stroke`, `fillText`, `strokeText`, `drawImage`, the rect calls) the transform, `globalAlpha`, `fillStyle`, `strokeStyle`, `lineWidth`, `lineCap`, `lineJoin`, the dash, the shadow, the `filter`, the `globalCompositeOperation` and the clips it ran in; gradients and patterns that record their construction and stops; width and height setters that record a clear;
- `document` as an event target that records dispatches and counts listeners per name; `window.MacawBus` and the announcer's regions as the client module creates them;
- the hooks' `pushEvent`, recorded; `setTimeout`, `clearTimeout`, `performance.now()` and `requestAnimationFrame` (a 16 ms timer) on a **manual clock** the scenario advances; `window.matchMedia`, set by a scenario to answer the reduced-motion query; `ResizeObserver`, driven by the scenario.

**Tags.** Hook tests are tagged `:js`; the test helper excludes them, saying so in one line, when no `node` is on the path, so `mix test` never needs node; CI runs them (§6). A test that replays a hook and compares with resvg's raster is tagged `:js_resvg` and runs only when both are present.

**The encoders' list.** `Macaw.Frame.Test.Encoders` lists every canvas encoder (the scene's canvas commands, the scene's binary stream, the SVG builder's binary stream, the incremental full redraw) with the hook that replays it, and every module under `Macaw.Draw.Render` is either in the list or named as no encoder, so a new encoder cannot skip the guards of 10 §4.4.

**A canvas draws what SVG draws: the paint table** (visualize #934, #933, #1150, D-320–D-322). `Macaw.Frame.Test.PaintTable` is one table over the same trees read by every target, and the guard shape any later parity rule extends with rows or columns:

| Rows | What each column reads | Agreement |
|---|---|---|
| **paints**: every drawn element type (`:path`, `:rect`, `:circle`, `:ellipse`, `:line`, `:polyline`, `:polygon`, `:text`, a `:text` of lines, `:image`) in each paint case: its own fill `none` under a filled group, its own stroke `none` under a stroked group, a group setting `none` between the paint and the leaf (fill and stroke), the group's fill and stroke inherited | whether the leaf's fill and stroke are painted: SVG's off the markup by SVG's inheritance (initial fill black, stroke `none`; a `<line>`'s fill and an `<image>`'s paints paint nothing), the canvas commands' `fill`/`fillText` and `stroke`/`strokeText`, the binary stream's (no text, 10 §4.6), and under `:js` each encoder's draws on the stub | every row agrees, and the table holds every drawn type |
| **placements**: a text of one line and the line split's of two and three, with no `dy`, each alignment (`top`, `middle`, `bottom`) and a numeric one, at its own and a group's font size and its own line height | each line's baseline: SVG's by SVG's rule (a line's `dy` its `tspan`'s, an `em` at the nearest `font-size`), the canvas commands' `fillText` points, the hook's text draws | equal, and SVG's held to the block rule: a top block's first baseline 0.71 em below its point, a middle block centered on 0.32 em, a bottom block's last baseline 0.25 em above |
| **fonts**: a text of one line and one of lines with no font, its own, a group's, a group's partly overridden, two nested groups each giving part, and a group's `text_anchor` with and without its own | the font shorthand and `textAlign` each line is drawn in: SVG's nearest `font-style`, `font-weight`, `font-size`, `font-family` and `text-anchor` (canvas defaults `10px sans-serif`, `start`), the state at each canvas command `fillText`, the hook's text draws | equal |

For it the stub records with each text draw its point, `font` and `textAlign`, from a browser's initial `10px sans-serif` and `start`.

```test:conformance-paint-table
on every row of the paint table SVG, the canvas commands, the binary stream and each encoder's replay agree on which paints are painted, where each line's baseline is and which font and alignment it is drawn in, and the table covers every drawn element type
```

**`:js_resvg` stands outside a `:js` scope** (visualize #1116). A test inherits every tag of its `describe` and module, and `--only js` includes it if any is `:js`, whatever the helper excludes; so a `:js_resvg` test stands in a describe with no `:js` tag, and an audit over every loaded test module (`__ex_unit__/0`) fails a test carrying both.

```test:conformance-js-tags
no loaded test carries both the js and js_resvg tags through its own, its describe's or its module's tags
```

**What stays a reading of the source**: that every hook is declared once and each file exists (10 §7), that no top-level object defines a key twice, that each decoder has a case for every opcode, sub-opcode and transform kind (an exhaustiveness claim no finite stream proves), and the listener discipline (each handler bound once and removed by its kept reference, D-47).

```test:conformance-hooks-harness
the driver runs a scenario in node over the stub and decodes its log; a test tagged js is excluded with one line when node is absent; js_resvg runs only with node and resvg
```

```test:conformance-hooks-markup
markup/1 builds the stub tree of a Frame's rendered SVG, and a scenario over it finds every element the render holds by the selectors the hooks use
```

```test:conformance-encoders-listed
every module under Macaw.Draw.Render is in the encoders' list with its replaying hook or named as no encoder
```

## 6. CI and the family's gates {#conformance-ci}

| Stage | Jobs |
|---|---|
| `check` | `mix format --check-formatted`; `mix compile --warnings-as-errors`; `mix test --warnings-as-errors --cover`, with the pinned resvg downloaded first |
| `verify` | the family's gates (below); `verify:hooks`, `mix test --only js --include js_resvg` with node and the pinned resvg; `verify:parity`, the parity project (12 §7); the consumer compile (below) |
| `quality` | `mix credo --strict`; `mix docs --warnings-as-errors` |

- **Two warning gates**, both required (visualize D-91): `mix compile --warnings-as-errors` reads `lib` and `test/support`, never a `*_test.exs`; `mix test --warnings-as-errors` fails on a warning raised compiling the suite.
- **The pinned resvg.** The `test` and `verify:hooks` jobs download one resvg release by its URL, check it against a SHA-256 written in the CI file, extract the binary and set `MACAW_FRAME_RESVG`; a tarball that does not match fails the job before any test runs. Moving the pin is the URL and the checksum together, and the raster goldens regenerated when pixels move beyond the tolerance.
- **The test helper reads `MACAW_FRAME_RESVG`**: set, every raster test passes it as the `:resvg` option (10 §9.2; the raster reads no application environment, so nothing is configured), and a value naming no executable stops the suite with an error rather than skipping; unset, the option is left out and the `PATH`'s binary is used; none, the `:resvg` tests are excluded with one line. The absent branch (`:no_rasterizer`) runs everywhere through the availability argument (10 §9.4).
- **The CI image has no system fonts**, so every raster test draws with the bundled faces.
- **The consumer compile.** A throwaway project depending on `macaw_frame` by path and nothing else compiles in `MIX_ENV=prod`; it asserts the package's test-only and dev-only dependencies (`StreamData`, `LazyHTML`, visualize, `surfex`) cannot be loaded and its runtime modules can, and that `Macaw.Frame.Output.png/3` answers `{:error, :no_rasterizer}` with no setting and an empty `PATH`.
- **The family's gates**, the `ci/*.exs` scripts every Macaw package runs:
  - **spec traceability**: every `test:` hint of `spec/` is verified by a test that names it, through `surfex`, and every public function is cited by a section;
  - **spelling**: American spelling in `lib/`, `test/`, `spec/`, `priv/` and the README, with its allowlist;
  - **atoms**: no call that makes an atom from a string, and no interpolated atom, in `lib/`, outside a reasoned allowlist (visualize D-195);
  - **raises**: every `raise` and bang function in `lib/` is on a reasoned allowlist naming the invariant it guards, and none is reachable from input (§9);
  - **advisories**: `mix hex.audit` in the package and in `parity/`, with a reasoned allowlist that fails on a stale entry (visualize D-207). Every lock in the repository is audited in its own project's directory against that project's allowlist (`parity/ci/advisories_allowlist.exs` beside the package's), and `ci/audit_coverage.exs` fails when a tracked `mix.lock` has no audit line, so a new sub-project's lock can't go unaudited (macaw_frame#120);
  - **spec links**: every citation names a heading that exists.

- **A test run says how it ended** (visualize #1034, D-285). Every job that runs ExUnit (`test`, `verify:hooks`, `verify:parity`) runs `mix test` through `ci/test_verdict.exs`, which runs the command in a port with its output passed through unchanged, sets `ERL_CRASH_DUMP` to `erl_crash.dump` in the run's directory unless set, and reads the output for ExUnit's `Result:` line (ANSI colors removed, a line split across reads taken whole). A run that printed its result keeps its own exit status. **A run that ended without it fails**, with status 1 if the command exited 0, and one message names the command, how it ended (its exit status, or the signal when the status is 128 plus a signal: `killed by signal 11 (SIGSEGV), exit status 139`), the `Slogan:` of a crash dump the run wrote and the core files it left; a dump or core older than the run is not named. Each such job keeps `erl_crash.dump` and `core*` as artifacts on failure. So a VM that dies mid-run is a named failure, never an `exit code 1` retried away.
- **The package is pure Elixir and builds no native code** (owner, 2026-11-16). It has no NIF, no Zig or Rust toolchain and no native-build switch, and its lock carries none; Nx is not a dependency (07 §10). macaw_data's optional kernels are macaw_data's concern: every job here runs macaw_data's Elixir path, which gives the same answers, and the gates of 12 count it (12 §1.1). The raster target's resvg is an external program reached through a port, never linked (10).
- **The advisory gate also runs on a schedule** (visualize #950, #1000). The advisory database moves without a push, so a gate run only on push blames the next change for a new advisory. A daily pipeline schedule on `main` runs the whole pipeline, its failures notifying the schedule's owner. The schedule is a project setting, not a file, so a comment above the advisories job is its record in the repository.

```test:conformance-test-verdict
the verdict script keeps the exit status of a run that printed its result, fails a run that ended without one even at exit 0, and names the signal, the crash dump's slogan and new core files, ignoring older ones
```

```test:conformance-pure-elixir
macaw_frame's dependencies, optional ones included, carry no NIF, Zig or Rust toolchain and no native-build switch; its lib/ loads no NIF; the suite runs macaw_data's Elixir path
```

```test:conformance-ci-resvg
the test helper passes the binary MACAW_FRAME_RESVG names as the resvg option of every raster test, sets no application environment, stops the suite when it names nothing executable, and excludes the resvg tests with one line when no binary exists
```

```test:conformance-consumer
a consumer depending on macaw_frame alone compiles in prod, loads no test-only dependency, and gets no_rasterizer from png/3 with no binary
```

## 7. Test discipline {#conformance-discipline}

The suite is held to rules that keep it from failing under load, each enforced by a test that scans the test files (visualize spec/12 §6, D-114, D-148):

- **No default-suite test reads the clock.** A cost claim is counted (12 §1); a timing is a `@tag :benchmark` test, excluded by default. The scan fails on `:timer.tc`, a monotonic, system or OS time, `:os.timestamp` or wall-clock statistics outside a test tagged `:benchmark` or a module tagged so.
- **No test waits on the clock.** `assert_receive` names no timeout (the suite's own, 60 s, bounds it, and the test helper passes `ExUnit.start/1` `timeout: 60_000` and `assert_receive_timeout: 60_000`); a `receive` has no `after` but `0`; `refute_receive` does not wait (absence is asserted after a synchronizing call with `refute_received`); nothing sleeps. Where code decides by time, the test drives it: a clock passed in, `now` in the context. Code given a short timeout to prove it fires (the raster's 1 ms) is not a wait.
- **No test file reaches into another.** A remote call from one test file into a module another defines, or a `Code.require_file` of a `*_test.exs`, fails; what files share is test support.
- **No test loops over the fixtures in its body** (§1): a comprehension or `Enum` call over `Fixtures.names/0` inside a test fails, unless it does no work per fixture and is on the scan's reasoned list.
- **Documented examples run.** Every module whose documentation carries an `iex>` example is named by a `doctest`, and every `elixir` block of `spec/` is evaluated under the heading it sits under, unless a `<!-- not run: <reason> -->` marker directly above it says why.
- **The suite runs a case per scheduler** (`max_cases: System.schedulers_online()`), so a job beside others oversubscribes its runner half as much.
- **The suite loads its code before the tests run** (visualize #1129, D-314). Every module load in interactive mode passes one code barrier through the one code server; on a loaded host visualize saw a load take up to 1.5 s and tests time out queued on the code server. `Macaw.Frame.Test.Loading.preload/0` loads every module of the package, its dependencies and the runtime the suite calls into with `:code.ensure_modules_loaded/1`, one barrier for the set, and the test helper calls it before `ExUnit.start/1`; a module that does not load is named there. A test that reads documentation reads it from the `.beam` `:code.which/1` names, never through `Code.fetch_docs/1`'s code-server call.
- **A call from another process is seen arriving, never assumed** (visualize #1122, D-311). A test that starts a process to make a call and orders its own messages against that call waits until the call is in the server's mailbox: `Macaw.Frame.Test.Mailbox.watch/2` traces the server's receipt of that one request in a trace session of the test's own, filtered by a match spec, and `await/2` takes one trace message per call and ends the session. Nothing else orders them.
- **No test draws a heavy fixture more than once** (visualize #1145, D-318). A fixture marked `cost: :heavy` (12 §5.3) costs its data times the host's load, so a test that draws it several times has no bound that holds on a busy runner. Every drawing of a fixture's deliveries emits `[:macaw_frame, :test, :drawn]` with its fixture and cost; a test-only handler attributes each heavy draw to its test (the process ExUnit labels, or the root of a process's `$callers`) and ends the test on the second draw with an exit naming the fixture, the count and the test. A test whose claim is the heavy work itself (the still-render gate counts twice, 12 §1.2) raises its own limit where it is made, and a claim about anything but the heavy rows is held on a light fixture.
- Each scan has its own tests: fixtures it must reject and fixtures it must pass; an allowlist entry that matches nothing fails, so the lists shrink with the code.

```test:conformance-no-clock
the scan fails on a clock read outside a benchmark test, an assert_receive naming a timeout, a receive after other than 0, a waiting refute_receive and a sleep, and passes their allowed forms
```

```test:conformance-no-cross-calls
the scan fails on a call into another test file's module and a require of a test file, and passes calls into test support
```

```test:conformance-no-fixture-loops
the scan fails on a loop over the fixtures inside a test body and passes tests generated per fixture
```

```test:conformance-preload
the test helper preloads every module of the package, its dependencies and the runtime in one ensure_modules_loaded call before ExUnit starts, a module that fails to load is named, and no test reads docs through Code.fetch_docs
```

```test:conformance-mailbox-watch
Mailbox.await answers once the watched call is in the server's mailbox, also into a suspended server, and a test that orders messages against another process's call waits on it
```

```test:conformance-heavy-draws
a second draw of a heavy fixture in one test ends it naming the fixture, count and test; a task's draw counts toward the test that started it; an allowance holds to its count; a light fixture's draws pass
```

```test:conformance-spec-examples
every elixir block of spec/ evaluates under its heading or carries a not-run marker with a reason, and every iex example is doctested
```

## 8. The kits as tests {#conformance-kits}

### 8.1 The layer kit {#conformance-layer-kit}

**Every registered layer kind passes the layer kit** (04), as every component passes the component kit. `Macaw.Frame.LayerKit` ships in `lib/`, so a third-party kind's package runs it, and references no ExUnit function itself. Its checks, each a test:

| Check | Holds |
|---|---|
| `:socketless` | the kind renders in socketless, neutral and print as SVG with no canvas, no hook and no script (10 §10.1) |
| `:budget` | over a delivery larger than its budget the kind draws no more than its budget allows, at three sizes (05) |
| `:text` | the kind contributes its accessible text to the summary, non-empty for a non-empty delivery (11) |
| `:roles` | every color it writes is a theme role (`var(--mw-…)`, `currentColor`, `none`) or carries `data-mw-cue` naming its cue (macaw_component 02 §5) |
| `:delivery` | no `style` attribute, `<style>`, inline script, `on…` attribute or another origin's URL (10 §3.6) |
| `:columns` | no call to `Macaw.Data.Table.get/2` or `rows/1` while it draws (12 §3) |
| `:targets` | it draws the same picture on SVG, the canvas commands and the binary canvas, outside text and images, on the recording stub (10 §2.3) |
| `:golden` | each of its fixtures matches its SVG golden (§2) |
| `:never_raises` | generated malformed deliveries and channel bindings answer faults or the `invalid` drawn state, never a raise (§9) |

`use Macaw.Frame.LayerKit, kind: Module, fixtures: [...]` inside an `ExUnit.Case` module writes one test per check in a `describe` block. `check(kind, opts)` and `check(check, kind, opts)` answer findings, `{check, {fixture, what}}`, `[]` for a kind that passes; `format/1` words one. **The kit's misuse is a finding, never a raise**: an unknown check, a module that is not a layer kind, bad fixtures, each `{:kit, {path, fault}}`, all at once (as macaw_component 04 §1).

```test:conformance-layer-kit-rule
every first-cut layer kind passes every check of the layer kit; a kind built to break each check is found by that check with the finding that names the rule; misuse is a finding by path
```

### 8.2 The component kit {#conformance-component-kit}

**The Frame, the Sparkline and the Legend each run `macaw_component`'s kit** (macaw_component 04) with its `:visual` check set, over the fixture set of §1: one fixture per catalog fixture, plus one per coordinate model, per renderer target and per bound parameter shape, so every distinct declaration shape is checked (macaw_component 04 §3). The `:token` check gets its pair: two fixtures of equal settings and different deliveries. This makes `macaw_frame` the component contract's second kit implementer.

```test:conformance-component-kit-rule
the Frame, Sparkline and Legend pass every check of the component kit and its visual set over the fixture set, the token check given a pair of deliveries
```

### 8.3 The color positions {#conformance-color-positions}

**Every color position takes every color** (visualize spec/12 §6, D-185). One list in the test names every place a frame document holds a color: each style part's color (a fill's and a stroke's, a paint's `color` and `background`, a gradient stop's, an effect's), a frame's `background`, a scale's list range on an ordinal and on a sequential scale and its map of colors, a legend's swatch, and every color key a registered layer kind's channels declare. For each position the test puts **a typed color and a color transform** (macaw_layers' color forms), and asserts:
- the document validates;
- its canonical form keeps both typed, and a bare name there is typed;
- the render draws the color the theme resolves: `var(--mw-…, literal)` in `:css`, the literal on the canvas commands and the binary stream.

**The list is checked against the schema**: every key of the frame document type whose type holds a color, a theme color, a color map or a color range (the type's schema description over all its node kinds) must be in it, so a color position added without a row fails by name.

```test:conformance-color-positions-rule
every color position takes a typed color and a transform, validates, stays typed in canonical form and renders the theme's color on SVG and both canvases; every color-typed key of the schema is in the list
```

## 9. Never-raise properties {#conformance-never-raise}

**Nothing raises on input** (the family's rule, macaw_data spec/04 and macaw_component 01 §1): a public function answers `{:ok, _}`, `{:error, reason}` or faults with paths. The implementation never uses `try`, `catch` or `rescue`, so this is shown by construction and by property, never by a guard that hides a raise.

**Properties**, with `StreamData` (a test dependency), each over generated input of the right type and of the wrong one:

| Property | Over | Holds |
|---|---|---|
| documents | generated frame documents, valid and mutated (unknown keys, wrong types, bad names, deep nesting) | validation answers `{:ok, _}` or faults with paths, never a raise; reading N fresh documents makes no atom (the node's atom count unchanged) |
| deliveries | generated tables bound to every slot of every fixture, wrong widths and types, empty, a million rows of one value | a transition answers a value that renders, its drawn state `invalid` where it cannot draw |
| scenes | generated scenes, valid and malformed (unknown types, missing attributes, non-numbers) | every renderer answers output or faults (10 §2.5) |
| byte streams | streams the encoder wrote, cut at every offset, with bytes flipped | the reference decoder answers records or an error naming the offset (10 §4.8) |
| options | generated option lists for the raster, the benchmark and every renderer | an option error by key, before any binary or clock is touched |
| scales and shapes | generated domains, ranges and data with `NaN`-free extremes, empty and degenerate inputs | `Macaw.Draw` answers a value; its own invalid input is `{:error, _}` (06–09) |
| events | generated wire values for every hook's event | the Frame's resolution answers an event or drops it, never a raise (10 §7.1) |

**The raises allowlist** (§6) lists every `raise` and bang function left in `lib/` with the invariant it guards: a programming error (a wrong call, as `Context.id/2` raises on a bad local part, macaw_component 02 §2), never data. A property that finds a raise reachable from input fails, and so does an allowlist entry whose site is gone.

```test:conformance-never-raise-documents
generated valid and mutated frame documents validate to a value or faults with paths, never a raise, and reading them makes no atom
```

```test:conformance-never-raise-render
generated malformed scenes, deliveries, option lists and byte streams answer values or errors on every renderer, the decoder, the raster and the benchmark, never a raise
```

```test:conformance-never-raise-events
generated event values for every declared event resolve to an event or are dropped, never a raise
```

```test:conformance-no-rescue
no file of lib/ contains try, catch or rescue, and every raise left is on the raises allowlist with its invariant
```

## Decisions made in this file {#conformance-decisions}

- **The catalog fixtures are the one fixture set**, shared by goldens, round-trips, both kits, the performance gates and the parity gate, one per catalog fragment, with data as captured static sources (§1).
- **Binary goldens are written as the reference decoder's records in text**, so a stream's golden is readable and diffable (§2).
- **Raster goldens use the package's default font configuration**, the bundled faces with the system's fonts off, not a test-only font, because the default is what a host draws with (§3).
- **Property testing is `StreamData`**, a test dependency, for the never-raise properties (§9).
- **The environment variable is `MACAW_FRAME_RESVG`**, visualize's `VISUALIZE_RESVG` renamed (§6).
- **visualize's `mix vis.*` tasks are replaced by the family's `ci/*.exs` gates and `surfex` traceability** (§6).
- **The raster target bundles DejaVu Sans regular and bold only**; serif and monospace are a later addition, bundled if a catalog design asks (§3).
- **The ticks golden is copied from visualize, not regenerated**, with its writer, so 06's rule is held to the same d3 answers visualize was (§2).
- **The heavy-draw guard uses a telemetry event**, `[:macaw_frame, :test, :drawn]`, in place of visualize's gallery counter, since there is no gallery app (§7).
- **No native build** (owner, 2026-11-16): visualize's `VISUALIZE_NATIVE` switch and `test:native` job are not carried over; the package is pure Elixir (§6).
- **The layer kit adds a `:targets` check and a `:never_raises` check** to the seven the proposal lists, so a third-party kind is held to the binary canvas and to errors as values like a built-in one (§8.1).
