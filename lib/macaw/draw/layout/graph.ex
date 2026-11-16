defmodule Macaw.Draw.Layout.Graph do
  @moduledoc """
  A network from a `links` slot and an optional `nodes` slot (spec/08 §1.3): the one graph
  every network layout reads (chord, sankey and force; the layered layouts of the second
  cut).

  A graph is tables bound to slots, never a new data type. The Frame reads the links
  slot's `source`, `target` and `value` role columns, and the nodes slot's `id` column
  when there is one, and passes them as lists:

      iex> {:ok, graph} = Macaw.Draw.Layout.Graph.new(["a", "a"], ["b", "c"], [3, nil], nil, 1)
      iex> {graph.ids, graph.links}
      {["a", "b", "c"], [{0, 1, 3}, {0, 2, 1}]}

  - **Nodes.** Without `node_ids`, the distinct ids over every source and then every
    target, in order of first appearance. With them, those ids in the nodes slot's order,
    each node's row the nodes slot's row it came from; a node no link mentions is isolated.
    An id given twice is `{[:nodes, i], {:duplicate, id}}`.
  - **Links.** Link *i* is `{source_position, target_position, value}`, the value the
    column's reading, or `default_value` with no value column or a `nil` reading. An
    endpoint the nodes slot lacks is `{[:links, i, :source], {:unknown_node, id}}` (or
    `:target`), a value that is no number `{[:links, i, :value], {:type, :number}}`.
  - **Rows.** `node_rows` is the nodes slot's row of each node, or `nil` without a nodes
    slot; `link_rows` the links slot's row of each link. Every output column a network
    layout answers carries them, so the Frame joins a node's own columns back by row.

  This is visualize's `Visualize.Chart.Transform.Layout` `flows/3`, `nodes/3` and
  `with_node/2`, over columns rather than rows, with faults where it raised.
  """

  alias Macaw.Layers.Fault

  defstruct ids: [], index: %{}, links: [], node_rows: nil, link_rows: []

  @type t :: %__MODULE__{
          ids: [term()],
          index: %{term() => non_neg_integer()},
          links: [{non_neg_integer(), non_neg_integer(), number()}],
          node_rows: [non_neg_integer()] | nil,
          link_rows: [non_neg_integer()]
        }

  @typedoc "A refusal: faults with their paths."
  @type error :: {:error, [Fault.t()]}

  @doc """
  The graph of `sources`, `targets` and `values` (lists of one length; `values` may be
  `nil`), with the nodes slot's `node_ids` or `nil`, reading a missing value as
  `default_value` (§1.3). Answers `{:ok, graph}` or `{:error, faults}`, every fault at
  once.
  """
  @spec new([term()], [term()], [number() | nil] | nil, [term()] | nil, number()) ::
          {:ok, t()} | error()
  def new(sources, targets, values, node_ids, default_value)
      when is_list(sources) and is_list(targets) and (is_list(values) or is_nil(values)) and
             (is_list(node_ids) or is_nil(node_ids)) and is_number(default_value) do
    n = length(sources)

    lengths =
      if(length(targets) == n, do: [], else: [{[:targets], {:length, n}}]) ++
        if is_nil(values) or length(values) == n, do: [], else: [{[:values], {:length, n}}]

    case lengths do
      [] -> build(sources, targets, values || List.duplicate(nil, n), node_ids, default_value)
      faults -> {:error, faults}
    end
  end

  def new(sources, targets, values, node_ids, default_value) do
    faults =
      for {ok?, path, type} <- [
            {is_list(sources), [], :list},
            {is_list(targets), [1], :list},
            {is_list(values) or is_nil(values), [2], :list},
            {is_list(node_ids) or is_nil(node_ids), [3], :list},
            {is_number(default_value), [4], :number}
          ],
          not ok?,
          do: {path, {:type, type}}

    {:error, faults}
  end

  defp build(sources, targets, values, nil, default_value) do
    ids = Enum.uniq(sources ++ targets)
    index = ids |> Enum.with_index() |> Map.new()
    links(ids, index, nil, sources, targets, values, default_value, [])
  end

  defp build(sources, targets, values, node_ids, default_value) do
    {index, duplicates} =
      node_ids
      |> Enum.with_index()
      |> Enum.reduce({%{}, []}, fn {id, i}, {index, duplicates} ->
        if Map.has_key?(index, id),
          do: {index, [{[:nodes, i], {:duplicate, id}} | duplicates]},
          else: {Map.put(index, id, map_size(index)), duplicates}
      end)

    # The node order is the nodes slot's, each id at its first row.
    {ids, rows} =
      node_ids
      |> Enum.with_index()
      |> Enum.uniq_by(&elem(&1, 0))
      |> Enum.unzip()

    links(ids, index, rows, sources, targets, values, default_value, Enum.reverse(duplicates))
  end

  defp links(ids, index, rows, sources, targets, values, default_value, faults) do
    {links, faults} =
      [sources, targets, values]
      |> Enum.zip()
      |> Enum.with_index()
      |> Enum.reduce({[], faults}, fn {{s, t, v}, i}, {links, faults} ->
        endpoints = [{:source, s}, {:target, t}]

        unknown =
          for {role, id} <- endpoints,
              not Map.has_key?(index, id),
              do: {[:links, i, role], {:unknown_node, id}}

        bad_value =
          if is_nil(v) or is_number(v), do: [], else: [{[:links, i, :value], {:type, :number}}]

        case unknown ++ bad_value do
          [] -> {[{index[s], index[t], v || default_value} | links], faults}
          more -> {links, faults ++ more}
        end
      end)

    case faults do
      [] ->
        {:ok,
         %__MODULE__{
           ids: ids,
           index: index,
           links: Enum.reverse(links),
           node_rows: rows,
           link_rows: Enum.to_list(0..(length(sources) - 1)//1)
         }}

      faults ->
        {:error, Fault.sort(faults)}
    end
  end
end
