# Changelog

## Unreleased

- The package skeleton: the family's CI gates, the dependency, namespace, not-carried-over and pure-Elixir guards (macaw_frame#15).
- The test infrastructure: reductions counted without collections (`Test.Work`), golden files, the totality helper and shared generators (macaw_frame#16).
- Continuous scales: the `Macaw.Draw.Scale` facade and `new/2` builder, the behavior, `Linear`, `Log`, `Power`, `Symlog`, `Time` (microsecond instants, a display zone), `Radial`, the one tick rule `Macaw.Draw.Ticks` held to the d3 golden, and `Macaw.Draw.Error`; every public function total, with pinned apply and ticks counts (macaw_frame#17).
