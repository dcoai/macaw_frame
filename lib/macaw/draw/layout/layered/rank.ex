defmodule Macaw.Draw.Layout.Layered.Rank do
  @moduledoc false
  # The layered layout's graph normalization and rank assignment (spec/08 §11.3, §11.4):
  # self-loops set aside, cycles broken by a depth-first search in node and edge order,
  # parallel edges merged for ranking, connected components found in first-node order, and
  # each component ranked by the longest path or by Gansner et al.'s network simplex, every
  # tie broken by order.
  #
  # Nodes are the graph's positions `0..n-1`. An edge is `{source, target, weight}`, its
  # index its position. A **group** is the merged edge of one ordered pair after reversal:
  # `%{s, t, weight, minlen, edges}`, `edges` the input edges it holds in edge order. Maps
  # here are keyed by integers and never iterated for an order: every order is a list.

  @typedoc "A merged edge of one ordered pair."
  @type group :: %{
          s: non_neg_integer(),
          t: non_neg_integer(),
          weight: number(),
          minlen: pos_integer(),
          edges: [non_neg_integer()]
        }

  # -- normalization (§11.3) ---------------------------------------------------------------

  @doc false
  # The normalized graph of `n` nodes and `edges` with their `minlens`: the self-loops' edge
  # indices, the reversed edges' indices (a MapSet) and the groups in order of their first
  # edge.
  @spec normalize(non_neg_integer(), [{integer(), integer(), number()}], [pos_integer()]) ::
          %{loops: [non_neg_integer()], reversed: MapSet.t(), groups: [group()]}
  def normalize(n, edges, minlens) do
    indexed = Enum.with_index(Enum.zip(edges, minlens))
    loops = for {{{s, t, _w}, _m}, i} <- indexed, s == t, do: i
    proper = for {{{s, t, w}, m}, i} <- indexed, s != t, do: {i, s, t, w, m}
    reversed = break_cycles(n, proper)

    {index, order} =
      Enum.reduce(proper, {%{}, []}, fn {i, s, t, w, m}, {index, order} ->
        pair = if MapSet.member?(reversed, i), do: {t, s}, else: {s, t}

        case Map.fetch(index, pair) do
          {:ok, group} ->
            {Map.put(index, pair, merge(group, w, m, i)), order}

          :error ->
            {a, b} = pair

            {Map.put(index, pair, %{s: a, t: b, weight: w, minlen: m, edges: [i]}),
             [pair | order]}
        end
      end)

    groups = order |> Enum.reverse() |> Enum.map(&finish(Map.fetch!(index, &1)))

    %{loops: loops, reversed: reversed, groups: groups}
  end

  defp merge(group, w, m, i),
    do: %{
      group
      | weight: group.weight + w,
        minlen: max(group.minlen, m),
        edges: [i | group.edges]
    }

  defp finish(group), do: %{group | edges: Enum.reverse(group.edges)}

  # A depth-first search over the nodes in node order, following each node's out-edges in
  # edge order: an edge to a node on the search stack is reversed.
  defp break_cycles(n, proper) do
    out =
      proper
      |> Enum.reverse()
      |> Enum.reduce(%{}, fn {i, s, t, _w, _m}, out ->
        Map.update(out, s, [{i, t}], &[{i, t} | &1])
      end)

    {_visited, reversed} =
      Enum.reduce(0..(n - 1)//1, {MapSet.new(), MapSet.new()}, fn v, {visited, reversed} ->
        if MapSet.member?(visited, v),
          do: {visited, reversed},
          else: visit(v, out, MapSet.new(), visited, reversed)
      end)

    reversed
  end

  defp visit(v, out, stack, visited, reversed) do
    stack = MapSet.put(stack, v)
    visited = MapSet.put(visited, v)

    Enum.reduce(Map.get(out, v, []), {visited, reversed}, fn {i, t}, {visited, reversed} ->
      cond do
        MapSet.member?(stack, t) -> {visited, MapSet.put(reversed, i)}
        MapSet.member?(visited, t) -> {visited, reversed}
        true -> visit(t, out, stack, visited, reversed)
      end
    end)
  end

  # -- components ---------------------------------------------------------------------------

  @doc false
  # The connected components of `n` nodes under `groups`, each its nodes ascending, the
  # components in order of their first node.
  @spec components(non_neg_integer(), [group()]) :: [[non_neg_integer()]]
  def components(n, groups) do
    adjacent =
      Enum.reduce(groups, %{}, fn %{s: s, t: t}, adj ->
        adj |> Map.update(s, [t], &[t | &1]) |> Map.update(t, [s], &[s | &1])
      end)

    {components, _seen} =
      Enum.reduce(0..(n - 1)//1, {[], MapSet.new()}, fn v, {components, seen} ->
        if MapSet.member?(seen, v) do
          {components, seen}
        else
          {nodes, seen} = flood([v], adjacent, MapSet.put(seen, v), [v])
          {[Enum.sort(nodes) | components], seen}
        end
      end)

    Enum.reverse(components)
  end

  defp flood([], _adjacent, seen, acc), do: {acc, seen}

  defp flood([v | rest], adjacent, seen, acc) do
    {new, seen} =
      Enum.reduce(Map.get(adjacent, v, []), {[], seen}, fn w, {new, seen} ->
        if MapSet.member?(seen, w), do: {new, seen}, else: {[w | new], MapSet.put(seen, w)}
      end)

    flood(new ++ rest, adjacent, seen, new ++ acc)
  end

  # -- ranking (§11.4) ----------------------------------------------------------------------

  @doc false
  # The ranks of one component's `nodes` under its `groups` (every group's ends in the
  # component): `{ranks, bounded}`, `ranks` a map from node to rank with the least 0.
  @spec rank([non_neg_integer()], [group()], :longest_path | :network_simplex, pos_integer()) ::
          {%{non_neg_integer() => non_neg_integer()}, boolean()}
  def rank(nodes, groups, ranker, pivots) do
    ranks = longest_path(nodes, groups)

    {ranks, bounded} =
      if ranker == :network_simplex and groups != [],
        do: simplex(nodes, groups, ranks, pivots),
        else: {ranks, false}

    least = ranks |> Map.values() |> Enum.min(fn -> 0 end)
    {Map.new(ranks, fn {v, r} -> {v, r - least} end), bounded}
  end

  @doc false
  # Each node at the greatest over its in-edges of the source's rank plus the edge's
  # minimum length, sources at 0.
  @spec longest_path([non_neg_integer()], [group()]) :: %{non_neg_integer() => integer()}
  def longest_path(nodes, groups) do
    ins = Enum.reduce(groups, %{}, fn g, ins -> Map.update(ins, g.t, [g], &[g | &1]) end)
    Enum.reduce(nodes, %{}, fn v, ranks -> elem(path_rank(v, ins, ranks), 1) end)
  end

  defp path_rank(v, ins, ranks) do
    case Map.fetch(ranks, v) do
      {:ok, r} ->
        {r, ranks}

      :error ->
        {r, ranks} =
          Enum.reduce(Map.get(ins, v, []), {0, ranks}, fn g, {r, ranks} ->
            {rs, ranks} = path_rank(g.s, ins, ranks)
            {max(r, rs + g.minlen), ranks}
          end)

        {r, Map.put(ranks, v, r)}
    end
  end

  # -- network simplex ------------------------------------------------------------------------
  #
  # The state: `es` a tuple of the groups (an edge's index its position in the tuple), `inc`
  # each node's incident edge indices in edge order, `ranks`, and the spanning tree: `tree`
  # its edge indices (a MapSet), `adj` each node's tree edges in edge order, `parent` (node
  # to `{parent, edge}`, the root to nil), `low` and `lim` (the postorder numbering, `at`
  # the node of each number), `cut` (tree edge to cut value) and `negative` (the tree
  # edges of negative cut value, a :gb_sets).
  #
  # A pivot updates the state where the exchange changes it (Gansner et al. §2.4): the
  # ranks of the subtree that moves, the parents along the path that turns, the postorder
  # numbers under the least common ancestor, and the cut values around the cycle the
  # entering edge closes. A full recount would answer the same state.

  defp simplex(nodes, groups, ranks, pivots) do
    es = List.to_tuple(groups)
    m = tuple_size(es)

    inc =
      Enum.reduce((m - 1)..0//-1, %{}, fn e, inc ->
        g = elem(es, e)
        inc |> Map.update(g.s, [e], &[e | &1]) |> Map.update(g.t, [e], &[e | &1])
      end)

    root = hd(nodes)
    {tree, ranks} = feasible_tree(nodes, es, inc, root, ranks)

    adj =
      Map.new(nodes, fn v -> {v, Enum.filter(Map.get(inc, v, []), &MapSet.member?(tree, &1))} end)

    state = %{
      es: es,
      inc: inc,
      root: root,
      tree: tree,
      adj: adj,
      ranks: ranks,
      parent: %{root => nil},
      low: %{},
      lim: %{},
      at: %{},
      cut: %{},
      negative: :gb_sets.new()
    }

    {state, _next} = number(state, root, nil, 1)
    post = Enum.map(1..length(nodes), &state.at[&1])
    state = Enum.reduce(post, state, &recut/2)
    pivot(state, pivots)
  end

  defp slack(es, ranks, e) do
    g = elem(es, e)
    ranks[g.t] - ranks[g.s] - g.minlen
  end

  defp other(g, v), do: if(g.s == v, do: g.t, else: g.s)

  # A tight spanning tree: tight edges grown from the tree's nodes, and while it does not
  # span, the ranks of the tree's nodes shifted by the least slack of an edge leaving it
  # (the first such edge in edge order).
  defp feasible_tree(nodes, es, inc, root, ranks) do
    size = length(nodes)
    grow_tree(es, inc, ranks, size, MapSet.new([root]), MapSet.new(), [root])
  end

  defp grow_tree(es, inc, ranks, size, in_tree, tree, order) do
    {in_tree, tree, order} = walk_tight(order, es, inc, ranks, in_tree, tree, [])

    if MapSet.size(in_tree) >= size do
      {tree, ranks}
    else
      e =
        Enum.min_by(
          for(
            e <- 0..(tuple_size(es) - 1),
            g = elem(es, e),
            MapSet.member?(in_tree, g.s) != MapSet.member?(in_tree, g.t),
            do: e
          ),
          &slack(es, ranks, &1)
        )

      g = elem(es, e)
      delta = if MapSet.member?(in_tree, g.s), do: slack(es, ranks, e), else: -slack(es, ranks, e)

      ranks =
        Enum.reduce(in_tree, ranks, fn v, ranks -> Map.update!(ranks, v, &(&1 + delta)) end)

      grow_tree(es, inc, ranks, size, in_tree, tree, order)
    end
  end

  # Tight edges reached from the tree's nodes, in the order the nodes joined it; answers
  # every node walked, in that order.
  defp walk_tight([], _es, _inc, _ranks, in_tree, tree, walked),
    do: {in_tree, tree, Enum.reverse(walked)}

  defp walk_tight([v | rest], es, inc, ranks, in_tree, tree, walked) do
    {added, in_tree, tree} =
      Enum.reduce(Map.get(inc, v, []), {[], in_tree, tree}, fn e, {added, in_tree, tree} ->
        w = other(elem(es, e), v)

        if not MapSet.member?(in_tree, w) and slack(es, ranks, e) == 0,
          do: {[w | added], MapSet.put(in_tree, w), MapSet.put(tree, e)},
          else: {added, in_tree, tree}
      end)

    walk_tight(Enum.reverse(added) ++ rest, es, inc, ranks, in_tree, tree, [v | walked])
  end

  # Postorder numbers from `next` over the subtree of `v`, entered from `from` (its parent
  # edge's `{parent, edge}`), children in tree-edge order; sets parents on the way down.
  defp number(state, v, from, next) do
    state = %{state | parent: Map.put(state.parent, v, from)}
    up = from && elem(from, 1)

    {state, after_children} =
      state.adj
      |> Map.get(v, [])
      |> Enum.reduce({state, next}, fn e, {state, n} ->
        if e == up,
          do: {state, n},
          else: number(state, other(elem(state.es, e), v), {v, e}, n)
      end)

    state = %{
      state
      | low: Map.put(state.low, v, next),
        lim: Map.put(state.lim, v, after_children),
        at: Map.put(state.at, after_children, v)
    }

    {state, after_children + 1}
  end

  # The cut value of `child`'s parent edge recomputed from its children's (dagre's
  # calcCutValue), and the negative set kept in step.
  defp recut(child, state) do
    case state.parent[child] do
      nil ->
        state

      {parent, te} ->
        value = cut_value(state, child, parent, te)

        negative =
          if value < 0,
            do: :gb_sets.add(te, state.negative),
            else: :gb_sets.del_element(te, state.negative)

        %{state | cut: Map.put(state.cut, te, value), negative: negative}
    end
  end

  defp cut_value(state, child, parent, te) do
    g = elem(state.es, te)
    child_is_tail = g.s == child

    Enum.reduce(Map.get(state.inc, child, []), g.weight, fn e, acc ->
      edge = elem(state.es, e)
      w = other(edge, child)

      if w == parent do
        acc
      else
        points_to_head = edge.s == child == child_is_tail
        acc = if points_to_head, do: acc + edge.weight, else: acc - edge.weight

        if MapSet.member?(state.tree, e),
          do: if(points_to_head, do: acc - state.cut[e], else: acc + state.cut[e]),
          else: acc
      end
    end)
  end

  # Exchanges while a tree edge has a negative cut value, at most `pivots` times: the
  # leaving edge the first such in edge order.
  defp pivot(state, pivots) do
    cond do
      :gb_sets.is_empty(state.negative) ->
        {state.ranks, false}

      pivots == 0 ->
        {state.ranks, true}

      true ->
        e = :gb_sets.smallest(state.negative)

        case entering(state, e) do
          nil -> {state.ranks, false}
          f -> pivot(exchange(state, e, f), pivots - 1)
        end
    end
  end

  defp desc?(state, v, tail),
    do: state.low[tail] <= state.lim[v] and state.lim[v] <= state.lim[tail]

  # The non-tree edge of least slack that reconnects the tree split at `e`, the first in
  # edge order of equal slack (dagre's enterEdge): read from the edges of the smaller side.
  defp entering(state, e) do
    g = elem(state.es, e)
    {tail, flip} = if state.lim[g.s] > state.lim[g.t], do: {g.t, true}, else: {g.s, false}
    {lo, hi} = {state.low[tail], state.lim[tail]}
    total = map_size(state.lim)

    side =
      if hi - lo + 1 <= total - (hi - lo + 1),
        do: Enum.to_list(lo..hi),
        else: Enum.to_list(1..(lo - 1)//1) ++ Enum.to_list((hi + 1)..total//1)

    candidates =
      for n <- side,
          f <- Map.get(state.inc, state.at[n], []),
          h = elem(state.es, f),
          flip == desc?(state, h.s, tail) and flip != desc?(state, h.t, tail),
          uniq: true,
          do: {slack(state.es, state.ranks, f), f}

    case candidates do
      [] -> nil
      candidates -> candidates |> Enum.min() |> elem(1)
    end
  end

  defp exchange(state, e, f) do
    g = elem(state.es, e)
    h = elem(state.es, f)
    # `c` heads the subtree cut off by `e`, `op` its old parent; `a` is the entering edge's
    # end inside the subtree, `b` its end outside.
    {c, op} = if state.lim[g.s] < state.lim[g.t], do: {g.s, g.t}, else: {g.t, g.s}
    {a, b} = if desc?(state, h.s, c), do: {h.s, h.t}, else: {h.t, h.s}

    # The subtree moves so the entering edge is tight.
    delta =
      if a == h.t, do: -slack(state.es, state.ranks, f), else: slack(state.es, state.ranks, f)

    moved = Enum.map(state.low[c]..state.lim[c], &state.at[&1])

    ranks =
      Enum.reduce(moved, state.ranks, fn v, ranks -> Map.update!(ranks, v, &(&1 + delta)) end)

    # The least common ancestor of `op` and `b` in the tree without the subtree.
    lca = ancestor(state, op, state.lim[b])

    # The path from `a` up to `c` turns: each node's old parent becomes its child.
    path = climb(state, a, c, [])

    {parent, _} =
      Enum.reduce(path, {state.parent, {b, f}}, fn v, {parent, from} ->
        {_old, old_edge} = state.parent[v]
        {Map.put(parent, v, from), {v, old_edge}}
      end)

    adj =
      state.adj
      |> Map.update!(g.s, &List.delete(&1, e))
      |> Map.update!(g.t, &List.delete(&1, e))
      |> Map.update!(h.s, &Enum.sort([f | &1]))
      |> Map.update!(h.t, &Enum.sort([f | &1]))

    state = %{
      state
      | ranks: ranks,
        parent: parent,
        adj: adj,
        tree: state.tree |> MapSet.delete(e) |> MapSet.put(f),
        cut: Map.delete(state.cut, e),
        negative: :gb_sets.del_element(e, state.negative)
    }

    {state, _} = number(state, lca, state.parent[lca], state.low[lca])

    # The cut values around the cycle, children before parents: the turned path from `c`
    # up to `a` and its entering edge, then `b` and `op` each up to the ancestor.
    turned = Enum.reverse(path)
    chains = turned ++ climb_to(state, b, lca, []) ++ climb_to(state, op, lca, [])
    Enum.reduce(chains, state, &recut/2)
  end

  # The ancestor of `v` (itself included) whose postorder range holds `lim`.
  defp ancestor(state, v, lim) do
    if state.low[v] <= lim and lim <= state.lim[v],
      do: v,
      else: ancestor(state, elem(state.parent[v], 0), lim)
  end

  # The nodes from `v` up to `top` along the old parents, both included, `v` first.
  defp climb(_state, v, v, acc), do: Enum.reverse([v | acc])
  defp climb(state, v, top, acc), do: climb(state, elem(state.parent[v], 0), top, [v | acc])

  # The nodes from `v` up to `top`, `top` excluded, `v` first.
  defp climb_to(_state, top, top, acc), do: Enum.reverse(acc)
  defp climb_to(state, v, top, acc), do: climb_to(state, elem(state.parent[v], 0), top, [v | acc])
end
