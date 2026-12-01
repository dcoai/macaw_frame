defmodule Macaw.Frame.Transforms.Layered do
  @moduledoc """
  The `layered` step (spec/04 §5.2, §7.2): a directed graph laid out in ranks with routed
  edges by `Macaw.Draw.Layout.Layered` (macaw_draw spec/08 §11), in the plot (`needs: [:frame]`), for
  the `node` and `edge` kinds of a flowchart, a state, class or ER diagram.

  A graph is two tables: its **nodes** (`id`, `label`, `shape`, by the options of those
  names) and its **edges** (`fields: [source, target]`, `label`). The step reads one as
  its input and the other from the context's `sources` by naming its slot: `edges: slot`
  with the nodes as input (a node layer, so its rows keep the nodes slot's identity), or
  `nodes: slot` with the edges as input (an edge layer); with neither, the input is the
  edges and the nodes are the ids in order of first appearance, each labeled by its id.

  Each node's box is sized from its label by the text estimate at `font_size` (`12`) with
  `padding` (`8`) around it (the Frame's measurer, `Macaw.Draw.Text.width/3`), squared for a `circle`, widened
  for a `diamond`; each edge label's box likewise. `direction` (`tb`, `bt`, `lr`, `rl`),
  `routing` (`spline`, `polyline`, `orthogonal`), `rank_sep` (`50`) and `node_sep` (`20`)
  reach the layout; the drawing is centered in the plot where it fits. `diagram`
  (`flowchart`, `state`, `class`, `er`, `page_flow`) names the diagram in a summary
  (`phrase/1`) and changes nothing drawn. `shapes`, `[spelling, shape]` pairs (or a map of
  them), reads the `shape` column as a kind each node is drawn by (spec/13 §7.5),
  `[["source", "cylinder"]]`: each node is sized by its kind's shape, a spelling no pair
  names as it is, and the nodes output gains `shape`, the shape each was sized by. A
  document writes the pairs, since a map's keys could be spelled like a document's keys.
  `shapes` that are no such pairs are `{"shapes", {:type, :shapes}}`.

  `output: "nodes"` answers one row per node: the nodes table's columns (or `id`,
  `label`, `shape`, `group` without one) with `x`, `y` (the center), `width`, `height`,
  `x0`, `y0`, `x1`, `y1`, `rank`, `order`. `output: "edges"` answers one row per edge: the
  edges table's columns (or `source`, `target`, `label` without one) with `path` (a
  `Macaw.Draw.IR.Path`), `reversed`, `label_x`, `label_y`, and each end's place and
  bearing (`start_x`, `start_y`, `start_angle`, `end_x`, `end_y`, `end_angle`), so an
  `edge` layer draws its markers without reading the path. An edge naming a node the nodes
  table lacks is `{"fields", {:unknown_node, id}}`, an id given twice
  `{"id", {:duplicate, id}}`.
  """
  @behaviour Macaw.Data.Transform

  alias Macaw.Data.Operations
  alias Macaw.Data.Operations.Option
  alias Macaw.Data.Table
  alias Macaw.Draw.Layout.{Graph, Layered}
  alias Macaw.Frame.Transforms
  alias Macaw.Frame.Transforms.Diagrams

  @node_added ~w(x y width height x0 y0 x1 y1 rank order)
  @edge_added ~w(label_x label_y start_x start_y start_angle end_x end_y end_angle)

  @impl true
  def name, do: "layered"

  @doc "What the frame is called when a data layer's rows are laid out by this step (spec/11 §2.2)."
  @spec phrase() :: String.t()
  def phrase, do: "flowchart"

  @diagrams %{
    flowchart: "flowchart",
    state: "state diagram",
    class: "class diagram",
    er: "ER diagram",
    page_flow: "data flow diagram"
  }

  @doc """
  What the frame is called by this step's node (spec/13 §7.3): the diagram its `diagram`
  option names, a `"flowchart"`, `"state diagram"`, `"class diagram"`, `"ER diagram"` or
  `"data flow diagram"`.
  """
  @spec phrase(map()) :: String.t()
  def phrase(%{"diagram" => diagram}) when is_map_key(@diagrams, diagram),
    do: Map.fetch!(@diagrams, diagram)

  def phrase(%{"diagram" => diagram}) when is_binary(diagram) do
    Enum.find_value(@diagrams, phrase(), fn {name, said} ->
      if Atom.to_string(name) == diagram, do: said
    end)
  end

  def phrase(_node), do: phrase()

  @impl true
  def options,
    do:
      graph_options() ++
        [
          {"direction",
           %Option{type: {:enum, Layered.directions()}, default: :tb, doc: "the rank axis"}},
          {"routing",
           %Option{type: {:enum, Layered.routings()}, default: :spline, doc: "the edges' routes"}},
          {"diagram",
           %Option{
             type: {:enum, Map.keys(@diagrams)},
             default: :flowchart,
             doc: "the diagram the graph is, which names it in a summary"
           }}
        ] ++ spacing() ++ [output()]

  @doc false
  # The options of a layered graph the swimlanes share: its tables and their columns.
  @spec graph_options() :: [{String.t(), Option.t()}]
  def graph_options do
    [
      {"fields",
       %Option{
         type: {:pair, :name},
         default: ["source", "target"],
         doc: "the edges' source and target columns"
       }},
      {"id", %Option{type: :name, default: "id", doc: "the nodes' id column"}},
      {"label",
       %Option{type: :name, default: "label", doc: "the nodes' and edges' label column"}},
      {"shape", %Option{type: :name, default: "shape", doc: "the nodes' shape column"}},
      {"shapes",
       %Option{
         type: :term,
         default: nil,
         doc: "[spelling, shape] pairs: the shape each spelling of the shape column is drawn by"
       }},
      {"nodes",
       %Option{type: :name, default: nil, doc: "the slot of the nodes, the input the edges"}},
      {"edges",
       %Option{type: :name, default: nil, doc: "the slot of the edges, the input the nodes"}}
    ] ++ Diagrams.text_options()
  end

  @doc false
  @spec spacing() :: [{String.t(), Option.t()}]
  def spacing do
    [
      {"rank_sep", %Option{type: :number, default: 50, doc: "the gap between ranks"}},
      {"node_sep", %Option{type: :number, default: 20, doc: "the gap between nodes of a rank"}}
    ]
  end

  defp output,
    do: {"output", %Option{type: {:enum, [:nodes, :edges]}, default: :nodes, doc: "the rows"}}

  @impl true
  def needs, do: [:frame]

  # The graph's other table is read from the context's sources.
  @impl true
  def reads, do: [:sources]

  @impl true
  def outputs(node, columns), do: graph_outputs(node, columns, [])

  @doc false
  # The columns of a layered graph's outputs, `lane` the swimlanes' lane column.
  @spec graph_outputs(map(), [{Table.name(), Table.type()}], [{String.t(), Table.type()}]) ::
          [{Table.name(), Table.type()}]
  def graph_outputs(%{"output" => :edges} = node, columns, _lane) do
    base =
      if edges_input?(node),
        do: columns,
        else: [{"source", :term}, {"target", :term}, {"label", :term}]

    Diagrams.columns(base, [{"path", :term}, {"reversed", :term}] ++ numbers(@edge_added))
  end

  def graph_outputs(node, columns, lane) do
    base =
      if edges_input?(node),
        do: [{"id", :term}, {"label", :term}, {"shape", :term}, {"group", :term}],
        else: columns

    Diagrams.columns(base, numbers(@node_added) ++ lane ++ mapped_shape(node))
  end

  defp mapped_shape(%{"shapes" => shapes}) when shapes != nil, do: [{"shape", :category}]
  defp mapped_shape(_node), do: []

  defp numbers(names), do: Enum.map(names, &{&1, :number})

  # Whether the step's input is the edges: no `edges` slot named.
  defp edges_input?(node), do: Map.get(node, "edges") in [nil, ""]

  @impl true
  def run(node, %Table{} = table, context) do
    columns = outputs(node, Operations.columns(table))

    with {:ok, size} <- Transforms.size(node, context),
         {:ok, graph} <- graph(node, table, context),
         {:ok, layered} <- layout(node),
         {:ok, result} <- generate(layered, graph) do
      offset = Diagrams.centered(size, result.width, result.height)
      answer(node, graph, result.nodes, result.edges, offset, columns, drawn(node, graph, result))
    end
  end

  def run(_node, _table, _context), do: {:error, {"op", {:type, :table}}}

  @doc false
  # The graph a layered step reads: `%{nodes, edges, graph, sizes, labels}`, `nodes` the
  # nodes table or `nil`, `edges` the edges table, or the step's fault.
  @spec graph(map(), Table.t(), map()) :: {:ok, map()} | {:error, {String.t(), term()}}
  def graph(node, table, context) do
    with {:ok, nodes, edges} <- tables(node, table, context),
         {:ok, graph} <- graph_of(node, nodes, edges) do
      fs = node["font_size"]
      pad = node["padding"]
      measure = Diagrams.measure(context)
      labels = node_values(nodes, node["label"], graph.ids)
      spelled = node_values(nodes, node["shape"], List.duplicate(nil, length(graph.ids)))

      with {:ok, shapes} <- shapes(Map.get(node, "shapes"), spelled) do
        sizes =
          Enum.zip_with(labels, shapes, fn label, shape ->
            Diagrams.box(label, shape, fs, pad, measure)
          end)

        edge_labels =
          edges
          |> Transforms.values(node["label"])
          |> Enum.map(&Diagrams.label_box(&1, fs, pad, measure))

        {:ok,
         %{
           nodes: nodes,
           edges: edges,
           graph: graph,
           sizes: sizes,
           shapes: shapes,
           labels: edge_labels
         }}
      end
    end
  end

  # Each node's shape by name: its shape column's spelling, read through `shapes` when the
  # step names its kinds' shapes.
  defp shapes(nil, spelled), do: {:ok, Enum.map(spelled, &Diagrams.name/1)}

  defp shapes(%{} = map, spelled) when not is_struct(map),
    do: shapes(Enum.map(map, fn {k, v} -> [k, v] end), spelled)

  defp shapes(pairs, spelled) when is_list(pairs) do
    named = for [k, v] <- pairs, Diagrams.name(k) != nil and Diagrams.name(v) != nil, do: [k, v]

    if length(named) == length(pairs) do
      by = Map.new(named, fn [k, v] -> {Diagrams.name(k), Diagrams.name(v)} end)
      {:ok, Enum.map(spelled, &Map.get(by, Diagrams.name(&1), Diagrams.name(&1)))}
    else
      {:error, {"shapes", {:type, :shapes}}}
    end
  end

  defp shapes(_other, _spelled), do: {:error, {"shapes", {:type, :shapes}}}

  # The nodes output's `shape` column when the step reads kinds through `shapes`: the shape
  # each laid node was sized by.
  defp drawn(%{"shapes" => given}, %{graph: graph, shapes: shapes}, result) when given != nil do
    by_id = graph.ids |> Enum.zip(shapes) |> Map.new()
    %{"shape" => Enum.map(result.nodes, &Map.get(by_id, &1.id))}
  end

  defp drawn(_node, _graph, _result), do: %{}

  defp tables(node, table, context) do
    case {Map.get(node, "edges"), Map.get(node, "nodes")} do
      {edges, _nodes} when edges not in [nil, ""] ->
        with {:ok, edges} <- Diagrams.source("edges", edges, context), do: {:ok, table, edges}

      {_edges, nodes} when nodes not in [nil, ""] ->
        with {:ok, nodes} <- Diagrams.source("nodes", nodes, context), do: {:ok, nodes, table}

      _neither ->
        {:ok, nil, table}
    end
  end

  defp graph_of(%{"fields" => [source, target]} = node, nodes, edges) do
    ids = if nodes, do: Transforms.values(nodes, node["id"])

    case Graph.new(
           Transforms.values(edges, source),
           Transforms.values(edges, target),
           nil,
           ids,
           1
         ) do
      {:ok, graph} -> {:ok, graph}
      {:error, faults} -> fault(faults)
    end
  end

  defp fault([{[:links, _i, side], {:unknown_node, id}} | _]) when side in [:source, :target],
    do: {:error, {"fields", {:unknown_node, id}}}

  defp fault([{[:nodes, _i], {:duplicate, id}} | _]), do: {:error, {"id", {:duplicate, id}}}
  defp fault([{_path, reason} | _]), do: {:error, {"fields", reason}}

  # A node column's values in node order: the nodes table's, else `default`.
  defp node_values(nil, _field, default), do: default
  defp node_values(nodes, field, _default), do: Transforms.values(nodes, field)

  defp layout(node) do
    opts = [
      direction: node["direction"],
      routing: node["routing"],
      rank_sep: node["rank_sep"],
      node_sep: node["node_sep"]
    ]

    case Layered.new(opts) do
      {:ok, layered} -> {:ok, layered}
      {:error, faults} -> layout_fault(faults)
    end
  end

  defp generate(layered, %{graph: graph, sizes: sizes, labels: labels}) do
    case Layered.generate(layered, graph, sizes, labels: labels) do
      {:ok, result} -> {:ok, result}
      {:error, faults} -> layout_fault(faults)
    end
  end

  @doc false
  # A layout's fault as the step's: at the option it names, else at `op`.
  @spec layout_fault(list()) :: {:error, {String.t(), term()}}
  def layout_fault(faults) do
    Transforms.fault(faults, %{
      direction: "direction",
      routing: "routing",
      rank_sep: "rank_sep",
      node_sep: "node_sep",
      lane_of: "lane"
    })
  end

  @doc false
  # The output's table: the laid nodes or edges moved by `offset`.
  @spec answer(map(), map(), [map()], [map()], {number(), number()}, list(), map()) ::
          Table.t() | {:error, {String.t(), term()}}
  def answer(node, graph, laid_nodes, laid_edges, offset, columns, extra \\ %{})

  def answer(%{"output" => :edges}, graph, _laid_nodes, laid_edges, offset, columns, _extra) do
    {dx, dy} = offset
    paths = Enum.map(laid_edges, &Diagrams.moved(&1.path, offset))
    starts = Enum.map(paths, &Diagrams.start/1)
    ends = Enum.map(paths, &Diagrams.finish/1)

    added = %{
      "path" => paths,
      "reversed" => Enum.map(laid_edges, & &1.reversed),
      "label_x" => Enum.map(laid_edges, &(&1.label && elem(&1.label, 0) + dx)),
      "label_y" => Enum.map(laid_edges, &(&1.label && elem(&1.label, 1) + dy)),
      "start_x" => Enum.map(starts, &elem(&1, 0)),
      "start_y" => Enum.map(starts, &elem(&1, 1)),
      "start_angle" => Enum.map(starts, &elem(&1, 2)),
      "end_x" => Enum.map(ends, &elem(&1, 0)),
      "end_y" => Enum.map(ends, &elem(&1, 1)),
      "end_angle" => Enum.map(laid_edges, & &1.end_angle)
    }

    rows = Enum.map(laid_edges, &(&1.row || &1.index))
    picked = Transforms.picked(graph.edges, rows)
    Transforms.table(columns, Map.merge(fill(columns, picked, length(rows)), added))
  end

  def answer(_node, graph, laid_nodes, _laid_edges, offset, columns, extra) do
    {dx, dy} = offset

    added = %{
      "x" => Enum.map(laid_nodes, &(&1.x + dx)),
      "y" => Enum.map(laid_nodes, &(&1.y + dy)),
      "width" => Enum.map(laid_nodes, & &1.width),
      "height" => Enum.map(laid_nodes, & &1.height),
      "x0" => Enum.map(laid_nodes, &(&1.x - &1.width / 2 + dx)),
      "y0" => Enum.map(laid_nodes, &(&1.y - &1.height / 2 + dy)),
      "x1" => Enum.map(laid_nodes, &(&1.x + &1.width / 2 + dx)),
      "y1" => Enum.map(laid_nodes, &(&1.y + &1.height / 2 + dy)),
      "rank" => Enum.map(laid_nodes, & &1.rank),
      "order" => Enum.map(laid_nodes, & &1.order)
    }

    added = Map.merge(added, extra)

    base =
      case graph.nodes do
        %Table{} = nodes ->
          Transforms.picked(nodes, Enum.map(laid_nodes, & &1.row))

        nil ->
          ids = Enum.map(laid_nodes, & &1.id)
          %{"id" => ids, "label" => ids}
      end

    Transforms.table(columns, Map.merge(fill(columns, base, length(laid_nodes)), added))
  end

  # Every output column the base values lack, `nil` in each row.
  defp fill(columns, values, n) do
    Enum.reduce(columns, values, fn {name, _type}, values ->
      Map.put_new(values, name, List.duplicate(nil, n))
    end)
  end
end
