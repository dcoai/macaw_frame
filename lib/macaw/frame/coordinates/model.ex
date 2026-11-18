defmodule Macaw.Frame.Coordinates.Model do
  @moduledoc """
  The realized model (spec/03 §1.2): what every callback after `realize/3` reads.

  visualize's `%Visualize.Chart.Frame{}` narrowed to what the model owns:

    * `name` - the model's name; `module` the module that realized it;
    * `frame` - the frame's name in the document, a string;
    * `size` - `{width, height}` of the frame's own pixel box (§1.4), and `box` that box as
      `[x, y, w, h]` in the component's pixels, `component` the component's own size;
    * `margin` - `%{top, right, bottom, left}` in pixels, after a legend grew it (§3.3);
    * `plot` - `%{width, height}`, the box less the margins;
    * `scales` - the realized `Macaw.Draw.Scale` structs by name (§2);
    * `domains` - the extents the model was given rather than inferring (§2.5, §6.3);
    * `projection` - a `Macaw.Draw.Geo.Projection` in a geographic model;
    * `layout` - the layout's run in a layout model (§9.2);
    * `panels` - the facet's panel values in order; `inner` its inner model's name, and
      `panel_model` the inner model realized over one panel's plot;
    * `legend_fit` - `nil`, `%{status: :drawn, entries: n}` or `%{status: :omitted,
      reason: r, entries: n}` (§3.3.4);
    * `measurer` - the Frame's resolved text measurer, which everything laid out over the
      model measures on (a `Macaw.Layers.Text.Measurer`, macaw_layers#63), `nil` for a
      model realized outside a Frame, which measures by the estimate;
    * `system` and `zone` - the viewer's unit system and display zone;
    * `node` - the frame node it was realized from, `reads` the slots a delivery to which
      realizes it again (§1.2), `realized` the scales this realization built rather than
      reused, `layers` what the model knows of its layers (kinds, readings and labels,
      never their rows), `writes_from` what its writes depend on (§5.1), `sync` the
      cell's group, and `warnings` the warning-level faults it found (§2.3).

  It holds no theme, no rows and no scene: those are the Frame's contained value's.
  """

  defstruct name: :cartesian,
            module: nil,
            frame: nil,
            size: {600, 400},
            box: [0, 0, 600, 400],
            component: {600, 400},
            margin: %{top: 20, right: 20, bottom: 30, left: 40},
            plot: %{width: 540, height: 350},
            scales: %{},
            domains: %{},
            projection: nil,
            layout: nil,
            panels: [],
            inner: nil,
            panel_model: nil,
            legend_fit: nil,
            measurer: nil,
            system: :as_posted,
            zone: nil,
            node: %{},
            scale_nodes: nil,
            reads: [],
            realized: [],
            layers: [],
            writes_from: %{},
            sync: nil,
            warnings: []

  @type t :: %__MODULE__{
          name: atom(),
          module: module() | nil,
          frame: String.t() | nil,
          size: {number(), number()},
          box: [number()],
          component: {number(), number()},
          margin: %{top: number(), right: number(), bottom: number(), left: number()},
          plot: %{width: number(), height: number()},
          scales: %{String.t() => struct()},
          domains: %{String.t() => term()},
          projection: struct() | nil,
          layout: map() | nil,
          panels: [term()],
          inner: atom() | nil,
          panel_model: t() | nil,
          legend_fit: map() | nil,
          measurer: Macaw.Layers.Text.Measurer.t() | nil,
          system: atom(),
          zone: String.t() | nil,
          node: map(),
          reads: [String.t()],
          realized: [String.t()],
          layers: [map()],
          writes_from: map(),
          sync: String.t() | nil,
          warnings: [Macaw.Layers.Fault.t()]
        }
end
