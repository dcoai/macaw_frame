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
    "spec/04-layer-kinds.md",
    "spec/01-components.md",
    "spec/05-data-and-state.md",
    "spec/11-accessibility.md",
    "spec/12-performance.md",
    "spec/13-catalogs.md"
  ],
  heading_ids: ~r/\{#(?<id>[a-z0-9-]+)\}\s*$/,
  tests: ["test/**/*_test.exs", "parity/test/**/*_test.exs"],
  require: [code: [:implements, :excuses], test_hint: [:verifies]],
  adoption: :trust,
  classes: [
    {"type", "types document the functions' contracts, which carry the relation"},
    {"index", "a namespace's root module: documentation that maps the library, no behavior"}
  ],
  rules: [
    %{class: "type", kinds: [:type]},
    %{class: "index", kinds: [:module], name: ~r/\AMacaw\.Draw\z/}
  ],
  issues: [
    command: ["glab", "issue", "view", "{n}", "--repo", "{project}", "-F", "json"],
    state: "state",
    project: "dco-tek/macaw/macaw_frame"
  ]
]
