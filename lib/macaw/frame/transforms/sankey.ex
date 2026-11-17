defmodule Macaw.Frame.Transforms.Sankey do
  @moduledoc """
  The `sankey` step (spec/04 §7.2): a flow diagram of the flows, laid out by
  `Macaw.Draw.Layout.Sankey` in the plot (`needs: [:frame]`).

  `fields: [source, target]` and `field` (required) the flow's value; the nodes are the
  distinct ids in order of first appearance, or the `nodes` table's rows keyed by `id`.
  `padding` (`8`) is the gap between nodes, a node `24` wide; `size` defaults to the plot.
  `output: "nodes"` answers one row per node, `id`, `index`, `depth`, `height`, `layer`,
  `value`, `x0`, `x1`, `y0`, `y1`; `"links"` one row per flow, `source`, `target`,
  `value`, `width`, both ends and the ribbon's `path`. A flow naming a node the nodes
  table lacks is `{"fields", {:unknown_node, id}}`.
  """
  @behaviour Macaw.Data.Transform

  alias Macaw.Data.Operations
  alias Macaw.Data.Operations.Option
  alias Macaw.Draw.Layout.Sankey
  alias Macaw.Frame.Transforms
  alias Macaw.Frame.Transforms.Graphs

  @impl true
  def name, do: "sankey"

  @doc "What the frame is called when a data layer's rows are laid out by this step (spec/11 §2.2)."
  @spec phrase() :: String.t()
  def phrase, do: "Sankey diagram"

  @impl true
  def options do
    Graphs.options(:required) ++
      [
        {"padding", %Option{type: :number, default: 8, doc: "the gap between nodes"}},
        {"output",
         %Option{type: {:enum, [:nodes, :links]}, default: :nodes, doc: "the rows answered"}}
      ]
  end

  @impl true
  def needs, do: [:frame]

  # A graph reads its nodes table from the context's sources.
  @impl true
  def reads, do: [:sources]

  @impl true
  def outputs(%{"output" => :links} = node, columns) do
    t = Graphs.ids(columns, node)

    [{"source", t}, {"target", t}] ++
      Enum.map(~w(value width x0 y0 x1 y1), &{&1, :number}) ++ [{"path", :term}]
  end

  def outputs(node, columns),
    do:
      [{"id", Graphs.ids(columns, node)}] ++
        Enum.map(~w(index depth height layer value x0 x1 y0 y1), &{&1, :number})

  @impl true
  def run(node, table, context) do
    columns = outputs(node, Operations.columns(table))

    with {:ok, size} <- Transforms.size(node, context),
         {:ok, graph, _nodes} <- Graphs.graph(node, table, context, 0),
         {:ok, sankey} <- layout(node, size) do
      case Sankey.compute(sankey, graph) do
        %Sankey{} = laid -> Graphs.answer(columns, Sankey.columns(laid, node["output"]))
        {:error, faults} -> Transforms.fault(faults, %{})
      end
    end
  end

  defp layout(node, size) do
    case Sankey.new(size: size, node_padding: node["padding"]) do
      {:ok, sankey} -> {:ok, sankey}
      {:error, faults} -> Transforms.fault(faults, %{size: "size", node_padding: "padding"})
    end
  end
end
