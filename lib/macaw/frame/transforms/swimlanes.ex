defmodule Macaw.Frame.Transforms.Swimlanes do
  @moduledoc """
  The `swimlanes` step (spec/04 §5.2, §7.2): a layered graph banded into lanes by
  `Macaw.Draw.Layout.Swimlanes` (macaw_draw spec/08 §13), in the plot (`needs: [:frame]`), for the
  `node`, `edge` and `lane` kinds of a process map or an activity diagram.

  It reads the graph as `layered` does (its `fields`, `id`, `label`, `shape`, `nodes`,
  `edges`, `font_size` and `padding`), each node's lane its `lane` column (`"group"`, the
  diagrams' node group, spec/13 §7.3); the lanes are the distinct lanes in order of first
  appearance, a node with none in the lane `""`. `direction` (`lr`, lanes stacked top to
  bottom and the flow left to right, or `tb`), `routing` (`orthogonal`), `rank_sep`,
  `node_sep` and `header` (`30`) reach the layout.

  `output: "nodes"` and `"edges"` answer `layered`'s rows, a node's with its `lane`;
  `output: "lanes"` one row per lane: `id`, `label`, its band `x0`, `y0`, `x1`, `y1` and its
  label's center `label_x`, `label_y`, what a `lane` layer draws.
  """
  @behaviour Macaw.Data.Transform

  alias Macaw.Data.Operations
  alias Macaw.Data.Operations.Option
  alias Macaw.Data.Table
  alias Macaw.Draw.Layout.Swimlanes
  alias Macaw.Frame.Transforms
  alias Macaw.Frame.Transforms.{Diagrams, Layered}

  @impl true
  def name, do: "swimlanes"

  @doc "What the frame is called when a data layer's rows are laid out by this step (spec/11 §2.2)."
  @spec phrase() :: String.t()
  def phrase, do: "swimlane diagram"

  @impl true
  def options,
    do:
      Layered.graph_options() ++
        [
          {"lane", %Option{type: :name, default: "group", doc: "the nodes' lane column"}},
          {"direction",
           %Option{type: {:enum, Swimlanes.directions()}, default: :lr, doc: "the flow's axis"}},
          {"routing",
           %Option{
             type: {:enum, Macaw.Draw.Layout.Layered.routings()},
             default: :orthogonal,
             doc: "the edges' routes"
           }},
          {"header", %Option{type: :number, default: 30, doc: "the lanes' header thickness"}}
        ] ++
        Layered.spacing() ++
        [
          {"output",
           %Option{type: {:enum, [:nodes, :edges, :lanes]}, default: :nodes, doc: "the rows"}}
        ]

  @impl true
  def needs, do: [:frame]

  @impl true
  def reads, do: [:sources]

  @impl true
  def outputs(%{"output" => :lanes}, _columns),
    do:
      [{"id", :term}, {"label", :term}] ++
        Enum.map(~w(x0 y0 x1 y1 label_x label_y), &{&1, :number})

  def outputs(node, columns), do: Layered.graph_outputs(node, columns, [{"lane", :term}])

  @impl true
  def run(node, %Table{} = table, context) do
    columns = outputs(node, Operations.columns(table))

    with {:ok, size} <- Transforms.size(node, context),
         {:ok, graph} <- Layered.graph(node, table, context),
         lane_of = lane_of(node, graph),
         lanes = lanes(lane_of, node, Diagrams.measure(context)),
         {:ok, swimlanes} <- layout(node),
         {:ok, result} <- generate(swimlanes, graph, lanes, lane_of) do
      offset = Diagrams.centered(size, result.width, result.height)

      case node["output"] do
        :lanes -> lanes_table(result.lanes, offset, columns)
        _other -> answer(node, graph, result, lane_of, offset, columns)
      end
    end
  end

  def run(_node, _table, _context), do: {:error, {"op", {:type, :table}}}

  # Each node's lane in node order, `""` for a node without one.
  defp lane_of(_node, %{nodes: nil, graph: graph}), do: List.duplicate("", length(graph.ids))

  defp lane_of(node, %{nodes: nodes}),
    do: nodes |> Transforms.values(node["lane"]) |> Enum.map(&(Diagrams.name(&1) || ""))

  defp lanes(lane_of, node, measure) do
    lane_of
    |> Enum.uniq()
    |> Enum.map(
      &%{id: &1, label: Diagrams.box(&1, nil, node["font_size"], node["padding"], measure)}
    )
  end

  defp layout(node) do
    opts = [
      direction: node["direction"],
      routing: node["routing"],
      rank_sep: node["rank_sep"],
      node_sep: node["node_sep"],
      header: node["header"]
    ]

    case Swimlanes.new(opts) do
      {:ok, swimlanes} -> {:ok, swimlanes}
      {:error, faults} -> Layered.layout_fault(faults)
    end
  end

  defp generate(swimlanes, graph, lanes, lane_of) do
    case Swimlanes.generate(swimlanes, graph.graph, graph.sizes, lanes,
           labels: graph.labels,
           lane_of: lane_of
         ) do
      {:ok, result} -> {:ok, result}
      {:error, faults} -> Layered.layout_fault(faults)
    end
  end

  # The laid nodes are in node order, so each one's lane is its place's.
  defp answer(node, graph, result, lane_of, offset, columns),
    do:
      Layered.answer(node, graph, result.nodes, result.edges, offset, columns, %{
        "lane" => lane_of
      })

  defp lanes_table(lanes, {dx, dy}, columns) do
    values = %{
      "id" => Enum.map(lanes, & &1.id),
      "label" => Enum.map(lanes, & &1.id),
      "x0" => Enum.map(lanes, &(&1.x0 + dx)),
      "y0" => Enum.map(lanes, &(&1.y0 + dy)),
      "x1" => Enum.map(lanes, &(&1.x1 + dx)),
      "y1" => Enum.map(lanes, &(&1.y1 + dy)),
      "label_x" => Enum.map(lanes, &(&1.label_x + dx)),
      "label_y" => Enum.map(lanes, &(&1.label_y + dy))
    }

    Transforms.table(columns, values)
  end
end
