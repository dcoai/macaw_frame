defmodule Macaw.Frame.Transforms.Graphs do
  @moduledoc false
  # What the graph steps share (spec/04 §7.2): `chord`, `sankey` and `force` read each row
  # as a flow, `fields: [source, target]` and `field` its value, into a
  # `Macaw.Draw.Layout.Graph`, its nodes the distinct ids in order of first appearance or
  # the rows of the `nodes` table in the context's `sources` keyed by `id`. This is
  # visualize's `Visualize.Chart.Transform.Layout` `flows/3` and `nodes/3`, over columns,
  # with faults where it raised.

  alias Macaw.Data.Operations.Option
  alias Macaw.Data.Table
  alias Macaw.Draw.Layout.Graph
  alias Macaw.Frame.Transforms
  alias Macaw.Layers.Names

  @doc false
  # The options every graph step reads; `field` required unless `default` is given.
  @spec options(:required | number()) :: [{String.t(), Option.t()}]
  def options(value) do
    field =
      case value do
        :required -> %Option{type: :field, required: true, doc: "the column of each flow's value"}
        _default -> %Option{type: :field, default: nil, doc: "the column of each flow's value"}
      end

    [
      {"fields",
       %Option{type: {:pair, :field}, required: true, doc: "the source and target columns"}},
      {"field", field},
      {"nodes",
       %Option{
         type: :name,
         default: nil,
         doc: "the source in the context's sources holding the nodes"
       }},
      {"id", %Option{type: :name, default: "id", doc: "the nodes table's id column"}},
      {"size",
       %Option{
         type: {:pair, :number},
         default: nil,
         doc: "the [width, height] laid out in; the plot's by default"
       }}
    ]
  end

  @doc false
  # The type of the graph's ids: its fields' when they agree.
  @spec ids([{Table.name(), Table.type()}], map()) :: Table.type()
  def ids(columns, %{"fields" => fields}), do: Transforms.ids_type(columns, fields)

  @doc false
  # The graph the rows make, with the nodes table's rows: `{:ok, graph, nodes}`, `nodes`
  # the nodes table or `nil`; or the step's fault.
  @spec graph(map(), Table.t(), map(), number()) ::
          {:ok, Graph.t(), Table.t() | nil} | {:error, {String.t(), term()}}
  def graph(%{"fields" => [source, target]} = node, table, context, default) do
    values = if node["field"], do: Transforms.values(table, node["field"])

    with {:ok, nodes} <- nodes(node, context) do
      ids = if nodes, do: Transforms.values(nodes, node["id"])

      case Graph.new(
             Transforms.values(table, source),
             Transforms.values(table, target),
             values,
             ids,
             default
           ) do
        {:ok, graph} -> {:ok, graph, nodes}
        {:error, faults} -> fault(faults)
      end
    end
  end

  defp nodes(%{"nodes" => nil}, _context), do: {:ok, nil}

  defp nodes(%{"nodes" => name}, context) do
    sources = Map.get(context, :sources) || %{}

    case Enum.find(sources, fn {key, _source} -> Names.same?(key, name) end) do
      {_key, %Table{} = nodes} ->
        {:ok, nodes}

      {_key, source} ->
        case Table.from(source) do
          {:ok, nodes} -> {:ok, nodes}
          {:error, _faults} -> {:error, {"nodes", :not_a_table}}
        end

      nil ->
        {:error, {"nodes", {:unknown, :source, Names.name(name)}}}
    end
  end

  defp fault([{[:links, _i, side], {:unknown_node, id}} | _]) when side in [:source, :target],
    do: {:error, {"fields", {:unknown_node, id}}}

  defp fault([{[:links, _i, :value], _reason} | _]), do: {:error, {"field", {:reads, :number}}}
  defp fault([{[:nodes, _i], {:duplicate, id}} | _]), do: {:error, {"id", {:duplicate, id}}}
  defp fault([{_path, reason} | _]), do: {:error, {"fields", reason}}

  @doc false
  # The rows of a graph layout's columns, of the step's `columns`.
  @spec answer([{Table.name(), Table.type()}], map() | {:error, list()}) ::
          Table.t() | {:error, {String.t(), term()}}
  def answer(columns, %{} = layout), do: Transforms.table(columns, layout)
  def answer(_columns, {:error, faults}), do: Transforms.fault(faults, %{output: "output"})
end
