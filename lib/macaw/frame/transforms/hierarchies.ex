defmodule Macaw.Frame.Transforms.Hierarchies do
  @moduledoc false
  # What the hierarchy steps share (spec/04 §7.2): `tree`, `cluster`, `pack`, `partition`
  # and `treemap` stratify the rows by `id` and `by` (`Macaw.Draw.Layout.Hierarchy`), sum
  # `field` or count the leaves, lay the tree out with the layout of `Macaw.Draw.Layout`,
  # and answer one row per node in pre-order (`output: "nodes"`) or one per parent–child
  # pair (`output: "links"`). This is visualize's `Visualize.Chart.Transform.Layout`
  # hierarchy steps, over columns, with faults where it raised.

  alias Macaw.Data.Operations
  alias Macaw.Data.Operations.Option
  alias Macaw.Data.Table
  alias Macaw.Draw.Layout.{Cluster, Hierarchy, Pack, Partition, Tree, Treemap}
  alias Macaw.Frame.Transforms

  @layouts %{
    tree: Tree,
    cluster: Cluster,
    pack: Pack,
    partition: Partition,
    treemap: Treemap
  }

  # The positions each layout gives a node (macaw_draw spec/08 §3.5).
  @positions %{
    tree: ~w(x y),
    cluster: ~w(x y),
    pack: ~w(x y r),
    partition: ~w(x0 y0 x1 y1),
    treemap: ~w(x0 y0 x1 y1)
  }

  # The option keys of `Macaw.Draw`'s faults, as the step spells them.
  @keys %{
    size: "size",
    padding: "padding",
    tile: "tile",
    shape: "link",
    orientation: "orientation"
  }

  @doc false
  @spec options(atom()) :: [{String.t(), Option.t()}]
  def options(op) do
    [
      {"id", %Option{type: :field, default: "id", doc: "the column naming each node"}},
      {"by",
       %Option{type: :field, default: "parent", doc: "the column naming each node's parent"}},
      {"field",
       %Option{
         type: :field,
         default: nil,
         doc: "the column summed up the tree; leaves counted without"
       }},
      {"size",
       %Option{
         type: {:pair, :number},
         default: nil,
         doc: "the [width, height] laid out in; the plot's by default"
       }}
    ] ++
      padding(op) ++
      tile(op) ++
      [{"output", %Option{type: {:enum, outputs(op)}, default: :nodes, doc: "the rows answered"}}] ++
      links(op)
  end

  defp padding(op) when op in [:pack, :partition, :treemap],
    do: [{"padding", %Option{type: :number, default: 0, doc: "the gap between nodes"}}]

  defp padding(_op), do: []

  defp tile(:treemap),
    do: [{"tile", %Option{type: {:enum, Treemap.tiles()}, default: :squarify, doc: "the tiling"}}]

  defp tile(_op), do: []

  defp outputs(op) when op in [:tree, :cluster, :pack], do: [:nodes, :links]
  defp outputs(_op), do: [:nodes]

  defp links(op) when op in [:tree, :cluster, :pack] do
    [
      {"orientation",
       %Option{
         type: {:enum, [:vertical, :horizontal]},
         default: :vertical,
         doc: "the links' direction"
       }},
      {"link",
       %Option{type: {:enum, [:curve, :elbow, :line]}, default: :curve, doc: "the links' shape"}}
    ]
  end

  defp links(_op), do: []

  @doc false
  @spec outputs(atom(), map(), Macaw.Data.Transform.columns()) :: Macaw.Data.Transform.columns()
  def outputs(_op, %{"output" => :links, "id" => id}, columns) do
    t = Transforms.type_of(columns, id)

    [{"source", t}, {"target", t}] ++
      Enum.map(~w(x0 y0 x1 y1), &{&1, :number}) ++ [{"path", :term}]
  end

  def outputs(op, _node, columns), do: Transforms.merged(columns, added(op))

  defp added(op),
    do: Enum.map(~w(depth height value branch) ++ Map.fetch!(@positions, op), &{&1, :number})

  @doc false
  @spec run(atom(), map(), Table.t(), map()) :: Table.t() | {:error, {String.t(), term()}}
  def run(op, node, %Table{} = table, context) do
    columns = outputs(op, node, Operations.columns(table))

    with {:ok, size} <- Transforms.size(node, context),
         size = across(op, node, size) do
      if Table.size(table) == 0,
        do: Transforms.table(columns, Map.new(columns, &{elem(&1, 0), []})),
        else: laid(op, node, table, size, columns)
    end
  end

  # A horizontal tree or dendrogram is laid out across the plot: its breadth the plot's
  # height and its depth the plot's width, as its links are drawn (macaw_draw spec/08 §3), unless the
  # node gives its `size`.
  defp across(op, node, {w, h}) when op in [:tree, :cluster] do
    horizontal? = node["orientation"] in [:horizontal, "horizontal"]
    if horizontal? and not is_list(node["size"]), do: {h, w}, else: {w, h}
  end

  defp across(_op, _node, size), do: size

  defp laid(op, node, table, size, columns) do
    ids = Transforms.values(table, node["id"])
    parents = Transforms.values(table, node["by"])

    with {:ok, root} <- stratified(ids, parents),
         {:ok, root} <- valued(root, node, table),
         {:ok, layout} <- layout(op, node, size) do
      laid = Map.fetch!(@layouts, op).generate(layout, root)
      answer(op, node, table, laid, columns)
    end
  end

  # The tree the rows make, or why they make none: a second root, a parent that is no
  # node, a cycle, no root at all, an id given twice (spec/04 §7.2).
  defp stratified(ids, parents) do
    case Hierarchy.stratify(ids, parents, []) do
      {:ok, root, []} ->
        {:ok, root}

      {:ok, _root, [row | _rows]} ->
        {:error, {"by", {:hierarchy, unreached(row, ids, parents)}}}

      {:error, [{[:ids, _i], {:duplicate, id}} | _faults]} ->
        {:error, {"id", {:hierarchy, {:duplicate, id}}}}

      {:error, [{_path, reason} | _faults]} ->
        {:error, {"by", {:hierarchy, reason}}}
    end
  end

  # Why the root does not reach a row: up its parents, a row with a root's parent is a
  # second root, a parent naming no row is no node, and coming back to a row is a cycle.
  defp unreached(row, ids, parents) do
    ids = List.to_tuple(ids)
    parents = List.to_tuple(parents)
    rows = ids |> Tuple.to_list() |> Enum.with_index() |> Map.new()
    walk(row, ids, parents, rows, MapSet.new())
  end

  defp walk(row, ids, parents, rows, seen) do
    parent = elem(parents, row)

    cond do
      MapSet.member?(seen, row) -> {:cycle, elem(ids, row)}
      is_nil(parent) or parent == "" -> {:two_roots, elem(ids, row)}
      not Map.has_key?(rows, parent) -> {:no_node, parent}
      true -> walk(Map.fetch!(rows, parent), ids, parents, rows, MapSet.put(seen, row))
    end
  end

  # Values: `field` summed up the tree, a `nil` reading 0; else the leaves counted.
  defp valued(root, %{"field" => nil}, _table), do: {:ok, Hierarchy.count(root)}

  # A `field` the table lacks (a value role the cell left unbound) counts the leaves too.
  defp valued(root, %{"field" => field}, table) do
    if Transforms.name_in(Table.names(table), field),
      do: summed(root, field, table),
      else: {:ok, Hierarchy.count(root)}
  end

  defp summed(root, field, table) do
    values = Transforms.values(table, field)

    if Enum.all?(values, &(is_nil(&1) or is_number(&1))) do
      values = List.to_tuple(values)
      {:ok, Hierarchy.sum(root, &(elem(values, &1.data) || 0))}
    else
      {:error, {"field", {:reads, :number}}}
    end
  end

  defp layout(op, node, size) do
    opts =
      [size: size] ++
        if(op in [:pack, :partition, :treemap], do: [padding: node["padding"]], else: []) ++
        if op == :treemap, do: [tile: node["tile"]], else: []

    case Map.fetch!(@layouts, op).new(opts) do
      {:ok, layout} -> {:ok, layout}
      {:error, faults} -> Transforms.fault(faults, @keys)
    end
  end

  defp answer(op, %{"output" => :links} = node, _table, laid, columns) do
    opts = [shape: node["link"], orientation: node["orientation"]]

    case Map.fetch!(@layouts, op).columns(laid, :links, opts) do
      %{} = links -> Transforms.table(columns, links)
      {:error, faults} -> Transforms.fault(faults, @keys)
    end
  end

  defp answer(op, _node, table, laid, _columns) do
    case Map.fetch!(@layouts, op).columns(laid, :nodes, []) do
      %{"row" => rows} = nodes ->
        Transforms.joined(table, added(op), rows, Map.put(nodes, "branch", branches(laid)))

      {:error, faults} ->
        Transforms.fault(faults, @keys)
    end
  end

  # The zero-based index of the root's child each node descends from, in pre-order:
  # `nil` for the root (visualize D-46).
  defp branches(%Hierarchy{children: children}) do
    [nil] ++
      (children
       |> List.wrap()
       |> Enum.with_index()
       |> Enum.flat_map(fn {child, k} ->
         List.duplicate(k, length(Hierarchy.descendants(child)))
       end))
  end
end
