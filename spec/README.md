# macaw_frame specification

`macaw_frame` is Macaw's visual component package. It holds the **Frame**, one visual: a coordinate model, its layers, axes, legend, text summary and keyboard reach. Every chart, map and diagram is a Frame. Beside it are the **Sparkline**, a Frame without furniture, and the shared **Legend**. Under the components is **`Macaw.Draw`**, the pure drawing library: scales, shapes, layouts, geo, the scene and its render targets. The package carries visualize's visuals into Macaw's model (dco-tek/macaw/macaw#334). Each Macaw component has its own spec in its own repository; the family's overview, vocabulary and open questions are in [macaw's spec](https://github.com/dcoai/macaw/blob/main/spec/README.md).

| File | Covers | Status |
|---|---|---|
| [00 — Overview](00-overview.md) | place in the family, the two namespaces, the two kinds of composition, the cuts, what isn't carried over, the order of work | specified |
| [01 — Components](01-components.md) | Frame, Sparkline and Legend; the Frame's contained value; the Frame on a surface | specified |
| [02 — The frame document](02-document.md) | the frame document type: keys, the style grammar, layers, variables, composition, versions, validation, forms, compilation, presets | specified |
| [03 — Coordinate models](03-coordinates.md) | cartesian, polar, geographic, layout and facet | specified |
| [04 — Layer kinds](04-layer-kinds.md) | the layer-kind contract, the registry, the layer kit, the first cut's kinds, gap breaking | specified |
| [05 — Data and state](05-data-and-state.md) | slots bound to sources, budgets, operations, interactions writing state | specified |
| [06 — Scales, axes and formatting](06-draw-scales.md) | `Macaw.Draw`'s scales, ticks, axes, formatting and quantity display | specified |
| [07 — Shapes and utilities](07-draw-shapes.md) | shapes, curves, stack, interpolation, easing, color, text measurement, polygons, random, units, the SVG builder, generators | specified |
| [08 — Layouts](08-draw-layouts.md) | hierarchies, force, sankey, chord, hexbin, and the diagram layouts | specified |
| [09 — Geo](09-draw-geo.md) | projections, clipping, paths, tiles, Delaunay, Voronoi, contours, density | specified |
| [10 — Rendering](10-rendering.md) | the scene, SVG and canvas renderers, motion, segments, hooks, tiles, raster, printouts | specified |
| [11 — Accessibility](11-accessibility.md) | the text summary, keyboard reach, facts and coverage | specified |
| [12 — Performance](12-performance.md) | gates, budgets, the benchmark harness, the parity gate | specified |
| [13 — Catalogs](13-catalogs.md) | the charts, maps and diagrams, first and second cut | specified |
| [14 — Conformance](14-conformance.md) | goldens, round-trips, the layer kit, never-raise properties | specified |

Every rule carries a `test:` hint, a fenced block naming what its test asserts. The last column of each file's module table names the visualize module its implementation copies from.
