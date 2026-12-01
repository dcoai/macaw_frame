# macaw_frame

Macaw's visual components: the **Frame** (one visual: a coordinate model, its layers, axes, legend, text summary and keyboard reach; every chart, map and diagram), the **Sparkline** and the shared **Legend**. They draw with **`Macaw.Draw`**, the pure drawing library (scales, shapes, layouts, geo, the scene and its render targets), which is its own package, [macaw_draw](https://github.com/dcoai/macaw_draw).

It carries visualize's visuals into Macaw's model ([dco-tek/macaw/macaw#334](https://gitlab.conet.yarina.org/dco-tek/macaw/macaw/-/issues/334)). It is pure Elixir. The specification is in [spec/](https://github.com/dcoai/macaw_frame/blob/main/spec/README.md); the build follows its order of work ([spec/00 §8](https://github.com/dcoai/macaw_frame/blob/main/spec/00-overview.md#overview-order)).

Status: in development.
