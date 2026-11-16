defmodule Macaw.Draw.Layout.Tree do
  @moduledoc """
  The tidy tree, for node-link diagrams (spec/08 §3.2).

      iex> alias Macaw.Draw.Layout.{Hierarchy, Tree}
      iex> {:ok, root, []} = Hierarchy.stratify(~w(r a b), [nil, "r", "r"], [])
      iex> {:ok, tree} = Tree.new(size: {100, 50})
      iex> tree |> Tree.generate(root) |> Hierarchy.descendants() |> Enum.map(&{&1.x, &1.y})
      [{50.0, 0.0}, {0.0, 50.0}, {100.0, 50.0}]

  `generate/2` sets `x` and `y` on every node: `y` the depth, `x` by the Reingold–Tilford
  algorithm in the linear-time form of Buchheim, Jünger and Leipert, ported from
  d3-hierarchy's `tree`. Children of one parent are placed left to right with the gap
  `separation` gives, each parent centered over its first and last child, and no two nodes
  at one depth closer than `separation` allows.

  Options (§3.1), checked by `new/1`:

  | Option | Type | Default |
  |---|---|---|
  | `size` | `{w, h}` or `[w, h]` of non-negative numbers | `nil` |
  | `node_size` | `{dx, dy}` or `[dx, dy]` of positive numbers | `nil` |
  | `separation` | function of two nodes answering a non-negative number | siblings 1, otherwise 2 |

  `size` and `node_size` are exclusive. Without either, `x` is in separation units with the
  root at 0 and `y` in depth levels; `size` normalizes both into the box, `node_size`
  multiplies them. This is visualize's `Visualize.Layout.Tree`, its setters replaced by
  `new/1` (spec/08 §17).
  """

  alias Macaw.Draw.Layout
  alias Macaw.Draw.Layout.{Hierarchy, Nodes}

  # The root's parent in the layout store: d3's fake TreeNode above the root.
  @fake_root 0

  defstruct size: nil, node_size: nil, separation: &Nodes.separation/2

  @type t :: %__MODULE__{
          size: {number(), number()} | nil,
          node_size: {number(), number()} | nil,
          separation: (Hierarchy.t(), Hierarchy.t() -> number())
        }

  @doc "`new/1` with every option at its default."
  @spec new() :: {:ok, t()}
  def new, do: new([])

  @doc """
  The layout of `opts` (§3.1): `{:ok, tree}`, or `{:error, faults}` with every bad option
  at its path, `{[:node_size], {:exclusive, :size}}` when both sizes are given.
  """
  @spec new(keyword() | map()) :: {:ok, t()} | Layout.error()
  def new(opts) do
    with {:ok, values} <- Nodes.tree_options(opts), do: {:ok, struct(__MODULE__, values)}
  end

  @doc "Every node of `root` positioned by the tidy tree, then scaled (§3.1, §3.2)."
  @spec generate(t(), Hierarchy.t()) :: Hierarchy.t() | Layout.error()
  def generate(%__MODULE__{} = tree, %Hierarchy{} = root) do
    {store, root_id} = build_store(root)

    store =
      store
      |> walk_after(root_id, &first_walk(&1, &2, tree.separation))
      |> then(fn store -> put_in(store, [@fake_root, :m], -store[root_id].z) end)
      |> walk_before(root_id, &second_walk/2)

    root
    |> assign_positions(store, root_id)
    |> Nodes.scale(Map.from_struct(tree))
  end

  def generate(tree, root), do: Layout.types([{tree, {:layout, __MODULE__}}, {root, :node}])

  @doc """
  The columns of a laid-out tree (§3.5): `:nodes`, one row per node in pre-order (`"row"`,
  `"id"`, `"depth"`, `"height"`, `"value"`, `"x"`, `"y"`), or `:links`, one row per
  parent-child pair (`"row"` the child's, `"source"`, `"target"`, `"x0"`, `"y0"`, `"x1"`,
  `"y1"`, `"path"`) with options `shape:` and `orientation:` (`Macaw.Draw.Layout.Links`).
  """
  @spec columns(Hierarchy.t(), atom() | String.t(), keyword()) ::
          %{String.t() => [term()]} | Layout.error()
  def columns(root, output, opts), do: Nodes.columns(root, output, opts, [:x, :y], :oriented)

  # The layout works on a store of plain maps keyed by pre-order index, the analog of d3's
  # TreeNode wrappers: `z` prelim x, `m` modifier, `c` change, `s` shift, `t` thread (an id
  # or nil), `a` ancestor (an id), `anc` default ancestor (an id or nil), `i` the index
  # among siblings, `parent` and `children` as ids, `node` the hierarchy node. The root's
  # parent is a fake node (id 0) with the root as its only child.

  defp build_store(root) do
    fake = %{parent: nil, children: [1], i: 0, z: 0, m: 0, c: 0, s: 0, t: nil, a: 0, anc: nil}
    {store, _next} = add_node(root, @fake_root, 0, %{@fake_root => fake}, 1)
    {neighbors(store), 1}
  end

  # Each entry's left sibling `w`, and its first and last child, so a walk reads them in
  # constant time whatever the number of siblings.
  defp neighbors(store) do
    Map.new(store, fn {id, entry} ->
      children = entry.children
      {id, Map.merge(entry, %{w: nil, first: List.first(children), last: List.last(children)})}
    end)
    |> then(fn store ->
      Enum.reduce(store, store, fn {_id, entry}, acc ->
        entry.children
        |> Enum.zip([nil | entry.children])
        |> Enum.reduce(acc, fn {child, left}, acc -> put_in(acc, [child, :w], left) end)
      end)
    end)
  end

  defp add_node(node, parent_id, i, store, id) do
    entry = %{
      node: node,
      parent: parent_id,
      children: [],
      i: i,
      z: 0,
      m: 0,
      c: 0,
      s: 0,
      t: nil,
      a: id,
      anc: nil
    }

    {store, next, child_ids} =
      (node.children || [])
      |> Enum.with_index()
      |> Enum.reduce({Map.put(store, id, entry), id + 1, []}, fn {child, j}, {st, nxt, ids} ->
        {st, nxt2} = add_node(child, id, j, st, nxt)
        {st, nxt2, [nxt | ids]}
      end)

    {put_in(store, [id, :children], Enum.reverse(child_ids)), next}
  end

  defp walk_after(store, id, fun) do
    store = Enum.reduce(store[id].children, store, &walk_after(&2, &1, fun))
    fun.(store, id)
  end

  defp walk_before(store, id, fun) do
    store = fun.(store, id)
    Enum.reduce(store[id].children, store, &walk_before(&2, &1, fun))
  end

  defp sep(store, a, b, separation), do: separation.(store[a].node, store[b].node)

  defp first_walk(store, v, separation) do
    w = store[v].w

    store =
      case store[v].children do
        [] ->
          if w, do: put_in(store, [v, :z], store[w].z + sep(store, v, w, separation)), else: store

        children ->
          store = execute_shifts(store, v)
          midpoint = (store[hd(children)].z + store[store[v].last].z) / 2

          if w do
            z = store[w].z + sep(store, v, w, separation)
            store |> put_in([v, :z], z) |> put_in([v, :m], z - midpoint)
          else
            put_in(store, [v, :z], midpoint)
          end
      end

    parent = store[v].parent

    {ancestor, store} =
      apportion(store, v, w, store[parent].anc || store[parent].first, separation)

    put_in(store, [parent, :anc], ancestor)
  end

  defp second_walk(store, v) do
    pm = store[store[v].parent].m
    store |> update_in([v, :z], &(&1 + pm)) |> update_in([v, :m], &(&1 + pm))
  end

  defp execute_shifts(store, v) do
    {store, _shift, _change} =
      store[v].children
      |> Enum.reverse()
      |> Enum.reduce({store, 0, 0}, fn w, {st, shift, change} ->
        st = st |> update_in([w, :z], &(&1 + shift)) |> update_in([w, :m], &(&1 + shift))
        change = change + st[w].c
        {st, shift + st[w].s + change, change}
      end)

    store
  end

  defp apportion(store, _v, nil, ancestor, _separation), do: {ancestor, store}

  defp apportion(store, v, w, ancestor, separation) do
    vom = store[store[v].parent].first
    sums = {store[v].m, store[v].m, store[w].m, store[vom].m}
    contour(store, v, {v, v, w, vom}, sums, ancestor, separation)
  end

  # One step along the four contours: vip/vop the inner and outer contour of the subtree at
  # v, vim/vom the inner and outer contour of the subtrees to its left.
  defp contour(store, v, {vip, vop, vim, vom}, {sip, sop, sim, som}, ancestor, separation) do
    vim2 = next_right(store, vim)
    vip2 = next_left(store, vip)

    if vim2 && vip2 do
      vom2 = next_left(store, vom)
      vop2 = next_right(store, vop)
      store = put_in(store, [vop2, :a], v)

      shift = store[vim2].z + sim - store[vip2].z - sip + sep(store, vim2, vip2, separation)

      {store, sip, sop} =
        if shift > 0 do
          store = move_subtree(store, next_ancestor(store, vim2, v, ancestor), v, shift)
          {store, sip + shift, sop + shift}
        else
          {store, sip, sop}
        end

      sums = {sip + store[vip2].m, sop + store[vop2].m, sim + store[vim2].m, som + store[vom2].m}
      contour(store, v, {vip2, vop2, vim2, vom2}, sums, ancestor, separation)
    else
      store =
        if vim2 && next_right(store, vop) == nil do
          store |> put_in([vop, :t], vim2) |> update_in([vop, :m], &(&1 + sim - sop))
        else
          store
        end

      if vip2 && next_left(store, vom) == nil do
        store = store |> put_in([vom, :t], vip2) |> update_in([vom, :m], &(&1 + sip - som))
        {v, store}
      else
        {ancestor, store}
      end
    end
  end

  defp next_left(store, v) do
    case store[v].children do
      [] -> store[v].t
      [first | _] -> first
    end
  end

  defp next_right(store, v) do
    case store[v].children do
      [] -> store[v].t
      _children -> store[v].last
    end
  end

  defp next_ancestor(store, vim, v, ancestor) do
    if store[store[vim].a].parent == store[v].parent, do: store[vim].a, else: ancestor
  end

  defp move_subtree(store, wm, wp, shift) do
    change = shift / (store[wp].i - store[wm].i)

    store
    |> update_in([wp, :c], &(&1 - change))
    |> update_in([wp, :s], &(&1 + shift))
    |> update_in([wm, :c], &(&1 + change))
    |> update_in([wp, :z], &(&1 + shift))
    |> update_in([wp, :m], &(&1 + shift))
  end

  defp assign_positions(%Hierarchy{} = node, store, id) do
    children =
      case node.children do
        kids when kids in [nil, []] -> nil
        kids -> Enum.zip_with(kids, store[id].children, &assign_positions(&1, store, &2))
      end

    %{node | x: store[id].z, y: node.depth, children: children}
  end
end
