defmodule Macaw.Frame.Transforms.Partition do
  @moduledoc """
  The `partition` step (spec/04 §7.2): the adjacency diagram (an icicle; a sunburst in polar), `x0`, `y0`, `x1`, `y1` per node, `padding` between siblings, laid out by `Macaw.Draw.Layout.Partition` in the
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
  def name, do: "partition"

  @doc "What the frame is called when a data layer's rows are laid out by this step (spec/11 §2.2)."
  @spec phrase() :: String.t()
  def phrase, do: "icicle"

  @impl true
  def options, do: Hierarchies.options(:partition)

  @impl true
  def needs, do: [:frame]

  @impl true
  def outputs(node, columns), do: Hierarchies.outputs(:partition, node, columns)

  @impl true
  def run(node, table, context), do: Hierarchies.run(:partition, node, table, context)
end
