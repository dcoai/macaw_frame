# Surfex keeps macaw_frame's spec, tests and code aligned (macaw spec/00 §4.1). Spec units
# are the spec's headings, identified by their `{#anchor}`; each carries its test hints.
#
# A spec file joins `sources` when the work item that builds it lands, so the status
# judges only what is built: a test hint can't be deferred, and the spec is written ahead
# of the code (spec/00 §8, the order of work). Each later proposal adds its files.
[
  sources: [
    "spec/README.md",
    "spec/06-draw-scales.md",
    "spec/07-draw-shapes.md",
    "spec/08-draw-layouts.md",
    "spec/09-draw-geo.md",
    "spec/10-rendering.md",
    "spec/03-coordinates.md",
    "spec/02-document.md",
    "spec/04-layer-kinds.md"
  ],
  heading_ids: ~r/\{#(?<id>[a-z0-9-]+)\}\s*$/,
  tests: ["test/**/*_test.exs"],
  require: [code: [:implements, :excuses], test_hint: [:verifies]],
  adoption: :trust,
  classes: [
    {"type", "types document the functions' contracts, which carry the relation"},
    {"index", "a namespace's root module: documentation that maps the library, no behavior"},
    {"benchmark",
     "the benchmark harness core of spec/12 §6, deferred to the first scene by #16; traced when spec/12 joins the sources"}
  ],
  rules: [
    %{class: "type", kinds: [:type]},
    %{class: "index", kinds: [:module], name: ~r/\AMacaw\.(Draw|Frame)\z/},
    %{class: "benchmark", kinds: [:module], name: ~r/\AMacaw\.Frame\.Benchmark\z/},
    %{class: "benchmark", kinds: [:function], parent: ~r/\AMacaw\.Frame\.Benchmark\z/}
  ],
  issues: [
    command: ["glab", "issue", "view", "{n}", "--repo", "{project}", "-F", "json"],
    state: "state",
    project: "dco-tek/macaw/macaw_frame"
  ]
]
