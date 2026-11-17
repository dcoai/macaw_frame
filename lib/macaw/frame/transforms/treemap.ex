defmodule Macaw.Frame.Transforms.Treemap do
  @moduledoc """
  The `treemap` step (spec/04 §7.2): nested rectangles by value, `x0`, `y0`, `x1`, `y1` per node, `padding` and `tile` (`squarify`), laid out by `Macaw.Draw.Layout.Treemap` in the
  plot (`needs: [:frame]`).

  `id` and `by` (the parent, `nil` or `""` for the root) stratify the rows; `field` is
  summed (`nil` as `0`), else leaves are counted; `size` defaults to the plot.
  `output: "nodes"` answers one row per node in pre-order, the input's columns with
  `depth`, `height`, `value`, `branch` (the root's child it descends from, `nil` for
  the root) and the layout's positions; `output: "links"` one row per parent–child pair,
  `source`, `target`, both ends and the link's `path`, where the layout has links. A
  cycle, a second root or a parent that is no node is `{"by", {:hierarchy, reason}}`.
  """
  @behaviour Macaw.Data.Transform

  alias Macaw.Frame.Transforms.Hierarchies

  @impl true
  def name, do: "treemap"

  @doc "What the frame is called when a data layer's rows are laid out by this step (spec/11 §2.2)."
  @spec phrase() :: String.t()
  def phrase, do: "treemap"

  @impl true
  def options, do: Hierarchies.options(:treemap)

  @impl true
  def needs, do: [:frame]

  @impl true
  def outputs(node, columns), do: Hierarchies.outputs(:treemap, node, columns)

  @impl true
  def run(node, table, context), do: Hierarchies.run(:treemap, node, table, context)
end
