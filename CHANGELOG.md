# Changelog

## Unreleased

- The package skeleton: the family's CI gates, the dependency, namespace, not-carried-over and pure-Elixir guards (macaw_frame#15).
- The test infrastructure: reductions counted without collections (`Test.Work`), golden files, the totality helper and shared generators (macaw_frame#16).
- spec/06 is traced: every test declares the hint it verifies, and each module and function its section; hint slugs no longer reuse their section's anchor (macaw_frame#20).
- Continuous scales: the `Macaw.Draw.Scale` facade and `new/2` builder, the behavior, `Linear`, `Log`, `Power`, `Symlog`, `Time` (microsecond instants, a display zone), `Radial`, the one tick rule `Macaw.Draw.Ticks` held to the d3 golden, and `Macaw.Draw.Error`; every public function total, with pinned apply and ticks counts (macaw_frame#17).
- Discrete and color scales: `Ordinal` (constant-cost lookup by value and by spelling), `Band`, `Quantile`, `Quantize`, `Threshold` and `Color` with the 25 d3 schemes as literal colors, built through the facade and `new/2` (macaw_frame#18).
- Ticks, axes, formats and quantity display: `Ticks.tick_count/2`, `Macaw.Draw.Axis` as scene elements (its SVG byte for byte visualize's axis golden), the derived tick format `Macaw.Draw.Format` as data over `Macaw.Data.Format`, `Macaw.Draw.Quantity` over `Macaw.Data.Unit`/`Quantity`, and the IR core the axis needs (`IR.Element`, `IR.Path`, `IR.Transform`, an SVG `Render`) (macaw_frame#19).
