defmodule Macaw.Frame.Transforms.Force do
  @moduledoc """
  The `force` step (spec/04 §7.2, spec/05 §5.3): a force-directed layout of the flows, a
  `Macaw.Draw.Layout.Force` simulation in the plot (`needs: [:frame]`).

  `fields: [source, target]`, and `field` the flow's value (`1` by default; the layout
  reads only the links); the nodes are the distinct ids in order of first appearance, or
  the `nodes` table's rows keyed by `id`, a node row with numeric `x` and `y` starting
  there. `strength` (`-30`) is the many-body force, `distance` (`30`) the links', centered
  on the middle of `size` (the plot by default). `output: "nodes"` answers one row per
  node, `id`, `x`, `y`; `"links"` one row per flow, `source`, `target`, both ends and the
  straight `path`.

  **One simulation per graph** (`prepare/3`). Every layer reading one graph (the same node
  but for `output`) reads one simulation: `prepare/3` lays out each distinct graph of the
  nodes it is given, and `run/3` reads its own from the context's `prepared`, else lays it
  out cold. Cold is d3's 300 ticks from alpha 1. Warm, from the simulation the last
  delivery prepared (the context's `warm`, as `prepare/3` answered it), the graph starts
  where it was, rescaled to a new plot size, reheated to `alpha` (`0.3`) for `ticks` (`3`)
  (spec/03 §9.2, `Macaw.Draw.Layout.Force.warm/3`).
  """
  @behaviour Macaw.Data.Transform

  alias Macaw.Data.Operations
  alias Macaw.Data.Operations.Option
  alias Macaw.Data.Table
  alias Macaw.Draw.Layout.Force, as: Simulation
  alias Macaw.Frame.Transforms
  alias Macaw.Frame.Transforms.Graphs

  @typedoc "One graph's layout: the simulation, the plot size it is in, and its key."
  @type prepared :: %{key: map(), simulation: Simulation.t(), size: {number(), number()}}

  @keys %{forces: "strength", nodes: "fields", alpha: "alpha"}

  @impl true
  def name, do: "force"

  @doc "What the frame is called when a data layer's rows are laid out by this step (spec/11 §2.2)."
  @spec phrase() :: String.t()
  def phrase, do: "network graph"

  @impl true
  def options do
    Graphs.options(1) ++
      [
        {"strength", %Option{type: :number, default: -30, doc: "the many-body force"}},
        {"distance", %Option{type: :number, default: 30, doc: "the links' length"}},
        {"alpha", %Option{type: :number, default: 0.3, doc: "a warm run's reheat"}},
        {"ticks", %Option{type: {:integer, 0}, default: 3, doc: "a warm run's ticks"}},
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
      Enum.map(~w(x0 y0 x1 y1), &{&1, :number}) ++ [{"path", :term}]
  end

  def outputs(node, columns),
    do: [{"id", Graphs.ids(columns, node)}, {"x", :number}, {"y", :number}]

  @doc """
  The graph a node lays out, whatever it outputs: the key its simulation is prepared and
  carried under.
  """
  @spec key(map()) :: map()
  def key(node) when is_map(node), do: Map.delete(node, "output")

  @doc """
  Every distinct graph of `nodes` laid out once over `table` (spec/05 §5.3): a map from
  each graph's `key/1` to its `t:prepared/0`, or the first graph's fault. A graph the
  context's `warm` holds (the map an earlier `prepare/3` answered) continues from it.
  """
  @impl true
  @spec prepare([map()], Table.t(), map()) ::
          %{map() => prepared()} | {:error, {String.t(), term()}}
  def prepare(nodes, %Table{} = table, context) when is_list(nodes) do
    warm =
      case Map.get(context, :warm) do
        %{} = warm when not is_struct(warm) -> warm
        _none -> %{}
      end

    nodes
    |> Enum.uniq_by(&key/1)
    |> Enum.reduce_while(%{}, fn node, prepared ->
      case graphed(node, table, context, Map.get(warm, key(node))) do
        {:ok, layout} -> {:cont, Map.put(prepared, key(node), layout)}
        {:error, fault} -> {:halt, {:error, fault}}
      end
    end)
  end

  @impl true
  def run(node, %Table{} = table, context) do
    columns = outputs(node, Operations.columns(table))

    with {:ok, %{simulation: simulation}} <- prepared(node, table, context),
         do: Graphs.answer(columns, Simulation.columns(simulation, node["output"]))
  end

  # The context's prepared layout of this graph when it holds one of these ids, else one
  # laid out cold.
  defp prepared(node, table, context) do
    with {:ok, graph, nodes} <- Graphs.graph(node, table, context, 1) do
      case context |> Map.get(:prepared) |> held(key(node)) do
        %{simulation: %Simulation{} = sim} = layout ->
          if Enum.map(Simulation.nodes(sim), & &1.id) == graph.ids,
            do: {:ok, layout},
            else: laid(node, graph, nodes, context, nil)

        _none ->
          laid(node, graph, nodes, context, nil)
      end
    end
  end

  defp held(%{} = prepared, key) when not is_struct(prepared), do: Map.get(prepared, key)
  defp held(_prepared, _key), do: nil

  defp graphed(node, table, context, warm) do
    with {:ok, graph, nodes} <- Graphs.graph(node, table, context, 1),
         do: laid(node, graph, nodes, context, shared(warm, graph))
  end

  # A warm layout is the start of the next only for a graph that keeps some of its nodes:
  # another graph starts cold (spec/01 §3.6).
  defp shared(%{simulation: %Simulation{} = sim} = warm, graph) do
    ids = MapSet.new(graph.ids)
    if Enum.any?(Simulation.nodes(sim), &MapSet.member?(ids, &1.id)), do: warm, else: nil
  end

  defp shared(_warm, _graph), do: nil

  defp laid(node, graph, nodes, context, warm) do
    with {:ok, size} <- Transforms.size(node, context),
         {:ok, simulation} <- simulate(node, graph, seeds(node, nodes), size, warm) do
      {:ok, %{key: key(node), simulation: simulation, size: size}}
    end
  end

  defp simulate(node, graph, seeds, {w, h} = size, warm) do
    forces = [
      {:center, [x: w / 2, y: h / 2]},
      {:many_body, [strength: node["strength"]]},
      {:link, [distance: node["distance"]]}
    ]

    case warm do
      %{simulation: %Simulation{} = previous, size: from} ->
        with {:ok, sim} <-
               checked(
                 Simulation.warm(Simulation.rescale(previous, from, size), graph,
                   seeds: seeds,
                   alpha: node["alpha"],
                   forces: forces
                 )
               ),
             do: {:ok, Simulation.step(sim, node["ticks"])}

      _cold ->
        with {:ok, sim} <-
               checked(Simulation.warm(%Simulation{}, graph, seeds: seeds, forces: forces)),
             do: {:ok, Simulation.run(sim)}
    end
  end

  defp checked({:ok, sim}), do: {:ok, sim}
  defp checked({:error, faults}), do: Transforms.fault(faults, @keys)

  # The nodes table's rows with numeric `x` and `y`, by id: where those nodes start.
  defp seeds(_node, nil), do: %{}

  defp seeds(node, nodes) do
    ids = Transforms.values(nodes, node["id"])
    xs = Transforms.values(nodes, "x")
    ys = Transforms.values(nodes, "y")

    for {id, {x, y}} <- Enum.zip(ids, Transforms.points(xs, ys)), into: %{}, do: {id, {x, y}}
  end
end
