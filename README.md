# macaw_frame

Macaw's visual components: the **Frame** (one visual: a coordinate model, its layers, axes, legend, text summary and keyboard reach; every chart, map and diagram), the **Sparkline** and the shared **Legend**. They draw with **`Macaw.Draw`**, the pure drawing library (scales, shapes, layouts, geo, the scene and its render targets), which is its own package, [macaw_draw](https://github.com/dcoai/macaw_draw).

It carries visualize's visuals into Macaw's model ([dco-tek/macaw/macaw#334](https://gitlab.conet.yarina.org/dco-tek/macaw/macaw/-/issues/334)). It is pure Elixir. The specification is in [spec/](https://github.com/dcoai/macaw_frame/blob/main/spec/README.md); the build follows its order of work ([spec/00 §8](https://github.com/dcoai/macaw_frame/blob/main/spec/00-overview.md#overview-order)).

> **This software is a very early release, and not ready for general use.**

## Installation

Seven runtime dependencies, all Macaw packages: `macaw_base`, `macaw_layers`, `macaw_units`, `macaw_format`, `macaw_draw`, `macaw_data` and `macaw_component`. From Hex:

```elixir
{:macaw_frame, "~> 0.2.2"}
```

Part of [Macaw](https://github.com/dcoai/macaw).

## License

MIT; see the LICENSE file.
