defmodule Macaw.Draw.Layout.Hierarchy do
  @moduledoc """
  The tree every hierarchical layout reads (spec/08 §2): `Tree`, `Cluster`, `Pack`,
  `Partition` and `Treemap`. A hierarchy is an immutable tree of `%Hierarchy{}` structs;
  every operation answers a new root.

  **From rows with roles** (§2.2). `stratify/3` builds one from a slot's `id` and `parent`
  columns, attaching every row the root reaches, whatever the row order, and answering
  the rows it does not reach:

      iex> alias Macaw.Draw.Layout.Hierarchy
      iex> {:ok, root, unreached} =
      ...>   Hierarchy.stratify(["gc", "root", "c", "lost"], ["c", nil, "root", "nobody"], [])
      iex> {root.id, root.height, unreached}
      {"root", 2, [3]}

  **From nested data**, `new/2` builds one from a nested map, its children under
  `"children"` or `:children`.

  A node's `parent` is the parent as it was built (§2.1.1): its `children` `nil`, its
  `height` 0, its value and layout fields unset. Layouts and aggregations never rewrite it,
  so two siblings' parents are always equal.

  This is visualize's `Visualize.Layout.Hierarchy`, its `stratify/2` reading role columns
  rather than rows, with no root, duplicate ids and unequal lengths as faults and the rows
  it drops answered rather than dropped silently (spec/08 decision 2).
  """

  alias Macaw.Draw.Layout
  alias Macaw.Layers.Fault

  defstruct [
    :data,
    :id,
    :parent,
    :children,
    :value,
    :x,
    :y,
    :x0,
    :y0,
    :x1,
    :y1,
    :r,
    :angle,
    :radius,
    depth: 0,
    height: 0
  ]

  @type t :: %__MODULE__{
          data: term(),
          id: term(),
          parent: t() | nil,
          children: [t()] | nil,
          depth: non_neg_integer(),
          height: non_neg_integer(),
          value: number() | nil,
          x: number() | nil,
          y: number() | nil,
          x0: number() | nil,
          y0: number() | nil,
          x1: number() | nil,
          y1: number() | nil,
          r: number() | nil,
          angle: number() | nil,
          radius: number() | nil
        }

  @typedoc "A refusal: faults with their paths."
  @type error :: {:error, [Fault.t()]}

  # -- construction -----------------------------------------------------------------------

  @doc """
  A hierarchy from the `id` and `parent` columns of one slot (§2.2): row *i* is the node of
  id `ids[i]` whose parent id is `parents[i]`, its `data` the row *i*.

  The root is the first row whose parent is `nil` or `""`. Parent links are resolved over
  the whole input first, so every row the root reaches is attached, children in row
  order. Answers `{:ok, root, unreached}`, `unreached` the rows the root does not reach,
  ascending: a row whose parent names no row, a second root, every row on a cycle. No
  root is `{[:parent], :no_root}`, an id given twice `{[:ids, i], {:duplicate, id}}` for
  each later row, and lists of two lengths `{[:parents], {:length, length(ids)}}`.
  """
  @spec stratify([term()], [term()], keyword()) ::
          {:ok, t(), [non_neg_integer()]} | error()
  def stratify(ids, parents, opts) when is_list(ids) and is_list(parents) and is_list(opts) do
    cond do
      length(ids) != length(parents) ->
        {:error, [{[:parents], {:length, length(ids)}}]}

      (duplicates = duplicates(ids)) != [] ->
        {:error, duplicates}

      true ->
        rows = Enum.zip([Enum.to_list(0..(length(ids) - 1)//1), ids, parents])

        case Enum.find(rows, fn {_i, _id, parent} -> root_parent?(parent) end) do
          nil -> {:error, [{[:parent], :no_root}]}
          root -> stratified(rows, root, length(ids))
        end
    end
  end

  def stratify(ids, parents, opts) do
    faults =
      for {ok?, path} <- [{is_list(ids), []}, {is_list(parents), [1]}, {is_list(opts), [2]}],
          not ok?,
          do: {path, {:type, :list}}

    {:error, faults}
  end

  defp root_parent?(parent), do: is_nil(parent) or parent == ""

  defp duplicates(ids) do
    ids
    |> Enum.with_index()
    |> Enum.reduce({MapSet.new(), []}, fn {id, i}, {seen, faults} ->
      if MapSet.member?(seen, id),
        do: {seen, [{[:ids, i], {:duplicate, id}} | faults]},
        else: {MapSet.put(seen, id), faults}
    end)
    |> elem(1)
    |> Enum.reverse()
  end

  defp stratified(rows, {root_row, _id, _parent} = root, n) do
    children =
      rows
      |> Enum.reject(fn {_i, _id, parent} -> root_parent?(parent) end)
      |> Enum.group_by(fn {_i, _id, parent} -> parent end)

    {node, reached} = build_row(root, nil, 0, children, MapSet.new([root_row]))
    unreached = Enum.reject(0..(n - 1)//1, &MapSet.member?(reached, &1))
    {:ok, node, unreached}
  end

  defp build_row({i, id, _parent}, parent, depth, children, reached) do
    node = %__MODULE__{data: i, id: id, parent: parent, depth: depth}

    case Map.get(children, id, []) do
      [] ->
        {node, reached}

      rows ->
        {kids, reached} =
          Enum.map_reduce(rows, reached, fn {j, _, _} = row, reached ->
            build_row(row, node, depth + 1, children, MapSet.put(reached, j))
          end)

        {%{node | children: kids, height: 1 + max_height(kids)}, reached}
    end
  end

  defp max_height(kids), do: Enum.reduce(kids, 0, &max(&1.height, &2))

  @doc "`new/2` with the default options."
  @spec new(map()) :: {:ok, t()} | error()
  def new(data), do: new(data, [])

  @doc """
  A hierarchy from one nested map (§2.2). Option `children:` is a function of one datum
  answering its child data, `nil` or `[]` for a leaf; by default `"children"`, else
  `:children`. A node's `id` is the datum's `"id"`, else `"name"`, else `:id`, else
  `:name`. A datum that is not a map is `{path, {:type, :map}}` at its path of child
  positions, `[]` for the root; an empty child list makes a leaf.
  """
  @spec new(map(), keyword()) :: {:ok, t()} | error()
  def new(data, opts) when is_list(opts) or is_map(opts) do
    with {:ok, %{children: children}} <-
           Layout.check(opts, [{:children, nil, {:nil_or, {:function, 1}}}]) do
      case nested(data, [], nil, 0, children || (&default_children/1)) do
        {:ok, node} -> {:ok, node}
        {:error, faults} -> {:error, Fault.sort(faults)}
      end
    end
  end

  def new(_data, _opts), do: {:error, [{[1], {:type, :list}}]}

  defp nested(data, path, parent, depth, children_fn) when is_map(data) do
    node = %__MODULE__{data: data, id: nested_id(data), parent: parent, depth: depth}

    case children_fn.(data) do
      list when list in [nil, []] ->
        {:ok, node}

      list when is_list(list) ->
        {kids, faults} =
          list
          |> Enum.with_index()
          |> Enum.reduce({[], []}, fn {child, i}, {kids, faults} ->
            case nested(child, path ++ [i], node, depth + 1, children_fn) do
              {:ok, kid} -> {[kid | kids], faults}
              {:error, more} -> {kids, faults ++ more}
            end
          end)

        case faults do
          [] ->
            kids = Enum.reverse(kids)
            {:ok, %{node | children: kids, height: 1 + max_height(kids)}}

          faults ->
            {:error, faults}
        end

      _other ->
        {:error, [{path, {:type, :list}}]}
    end
  end

  defp nested(_data, path, _parent, _depth, _children_fn), do: {:error, [{path, {:type, :map}}]}

  defp default_children(data) do
    case Map.fetch(data, "children") do
      {:ok, children} -> children
      :error -> Map.get(data, :children)
    end
  end

  defp nested_id(data) do
    Enum.find_value(["id", "name", :id, :name], fn key -> Map.get(data, key) end)
  end

  # -- aggregation ------------------------------------------------------------------------

  @doc """
  Every node's `value` set to `value_fn.(node)` plus its children's values, post-order
  (§2.3); `value_fn` is called for internal nodes and leaves alike, and a `nil` or
  non-numeric reading counts as 0. visualize passed the datum; here the node, so a column
  read by `node.data` and a nested datum read by key are both one argument.
  """
  @spec sum(t(), (t() -> term())) :: t() | error()
  def sum(%__MODULE__{} = node, value_fn) when is_function(value_fn, 1),
    do: sum_node(node, value_fn)

  def sum(node, value_fn), do: types([{node, :node}, {value_fn, :function1}])

  defp sum_node(%__MODULE__{} = node, value_fn) do
    own = number(value_fn.(node))

    case node.children do
      kids when kids in [nil, []] ->
        %{node | value: own}

      kids ->
        kids = Enum.map(kids, &sum_node(&1, value_fn))
        %{node | children: kids, value: Enum.reduce(kids, own, &(&1.value + &2))}
    end
  end

  defp number(v) when is_number(v), do: v
  defp number(_v), do: 0

  @doc "Every leaf's `value` set to 1 and every internal node's to its count of leaves (§2.3)."
  @spec count(t()) :: t() | error()
  def count(%__MODULE__{} = node) do
    case node.children do
      kids when kids in [nil, []] ->
        %{node | value: 1}

      kids ->
        kids = Enum.map(kids, &count/1)
        %{node | children: kids, value: Enum.reduce(kids, 0, &(&1.value + &2))}
    end
  end

  def count(node), do: types([{node, :node}])

  @doc """
  The children of every node sorted stably by `comparator.(a, b)`, true when `a` sorts
  before `b` (§2.3): children the comparator does not order keep their order. Leaves are
  unchanged.
  """
  @spec sort(t(), (t(), t() -> boolean())) :: t() | error()
  def sort(%__MODULE__{} = node, comparator) when is_function(comparator, 2) do
    case node.children do
      kids when kids in [nil, []] ->
        node

      kids ->
        sorted =
          kids
          |> Enum.map(&sort(&1, comparator))
          |> Enum.with_index()
          |> Enum.sort(fn {a, i}, {b, j} ->
            cond do
              comparator.(a, b) -> true
              comparator.(b, a) -> false
              true -> i <= j
            end
          end)
          |> Enum.map(&elem(&1, 0))

        %{node | children: sorted}
    end
  end

  def sort(node, comparator), do: types([{node, :node}, {comparator, :function2}])

  @doc "`copy/2` with no transform."
  @spec copy(t()) :: t() | error()
  def copy(node), do: copy(node, nil)

  @doc """
  The tree rebuilt with fresh parent links, every field copied (§2.3); given `transform`,
  each node's `data` becomes `transform.(data)`.
  """
  @spec copy(t(), (term() -> term()) | nil) :: t() | error()
  def copy(%__MODULE__{} = node, transform) when is_nil(transform) or is_function(transform, 1),
    do: copy_node(node, nil, transform)

  def copy(node, transform), do: types([{node, :node}, {transform, :function1_or_nil}])

  defp copy_node(node, parent, transform) do
    data = if transform, do: transform.(node.data), else: node.data
    snapshot = %__MODULE__{data: data, id: node.id, parent: parent, depth: node.depth}

    children =
      case node.children do
        kids when kids in [nil, []] -> nil
        kids -> Enum.map(kids, &copy_node(&1, snapshot, transform))
      end

    %{node | data: data, parent: parent, children: children}
  end

  # -- traversal --------------------------------------------------------------------------

  @doc "Calls `fun` on every node, pre-order (parent before children), and answers `:ok` (§2.4)."
  @spec each(t(), (t() -> term())) :: :ok | error()
  def each(%__MODULE__{} = node, fun) when is_function(fun, 1) do
    node |> descendants() |> Enum.each(fun)
  end

  def each(node, fun), do: types([{node, :node}, {fun, :function1}])

  @doc "Calls `fun` on every node, post-order (children before parent), and answers `:ok`."
  @spec each_after(t(), (t() -> term())) :: :ok | error()
  def each_after(%__MODULE__{} = node, fun) when is_function(fun, 1) do
    post_order(node, fun)
    :ok
  end

  def each_after(node, fun), do: types([{node, :node}, {fun, :function1}])

  defp post_order(node, fun) do
    Enum.each(node.children || [], &post_order(&1, fun))
    fun.(node)
  end

  @doc "The node and every descendant, pre-order (§2.4)."
  @spec descendants(t()) :: [t()] | error()
  def descendants(%__MODULE__{} = node), do: node |> pre_order([]) |> Enum.reverse()
  def descendants(node), do: types([{node, :node}])

  defp pre_order(node, acc) do
    Enum.reduce(node.children || [], [node | acc], &pre_order/2)
  end

  @doc "The parent, grandparent and so on to the root; `[]` for the root (§2.4)."
  @spec ancestors(t()) :: [t()] | error()
  def ancestors(%__MODULE__{parent: nil}), do: []
  def ancestors(%__MODULE__{parent: %__MODULE__{} = parent}), do: [parent | ancestors(parent)]
  def ancestors(%__MODULE__{}), do: []
  def ancestors(node), do: types([{node, :node}])

  @doc "The descendants whose `children` is `nil` or `[]`, pre-order (§2.4)."
  @spec leaves(t()) :: [t()] | error()
  def leaves(%__MODULE__{} = node) do
    node |> descendants() |> Enum.filter(&(&1.children in [nil, []]))
  end

  def leaves(node), do: types([{node, :node}])

  @doc "`{parent, child}` for every parent-child pair, in pre-order of the parent (§2.4)."
  @spec links(t()) :: [{t(), t()}] | error()
  def links(%__MODULE__{} = node) do
    node
    |> descendants()
    |> Enum.flat_map(fn parent -> Enum.map(parent.children || [], &{parent, &1}) end)
  end

  def links(node), do: types([{node, :node}])

  @doc """
  The shortest path from `source` to `target` through their lowest common ancestor, each
  endpoint once (§2.4): `path(n, n)` is `[n]`. Nodes are matched by the `data` of their
  ancestor chain from the root, so a node equals the snapshot of itself a descendant holds.
  """
  @spec path(t(), t()) :: [t()] | error()
  def path(%__MODULE__{} = source, %__MODULE__{} = target) do
    up = [source | ancestors(source)]
    down = Enum.reverse([target | ancestors(target)])
    common = common_prefix(Enum.reverse(up), down)
    Enum.take(up, length(up) - common + 1) ++ Enum.drop(down, common)
  end

  def path(source, target), do: types([{source, :node}, {target, :node}])

  defp common_prefix([a | as], [b | bs]) when a.data == b.data, do: 1 + common_prefix(as, bs)
  defp common_prefix(_as, _bs), do: 0

  defp types(args), do: Layout.types(args)
end
