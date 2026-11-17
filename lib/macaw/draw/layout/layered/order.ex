defmodule Macaw.Draw.Layout.Layered.Order do
  @moduledoc false
  # Crossing reduction (spec/08 §11.5): an initial order by a breadth-first walk, then
  # alternate barycenter sweeps down and up, each followed by a transpose, the crossings
  # counted by Barth, Jünger and Mutzel's accumulator tree, weighted, and the best order
  # seen kept (the first of equals). Swimlanes order within lane groups (§13.2): every
  # rank stays sorted by its nodes' group and only permutations within a group are tried.
  #
  # The input `g` holds `nodes` (every node in node order: real nodes, then dummies),
  # `rank` (node to rank), `preds` and `succs` (node to `[{neighbor, weight}]` in the
  # adjacent rank, in edge order) and `group` (node to its group key, `0` when ungrouped).

  @typedoc "The graph to order."
  @type g :: %{
          nodes: [integer()],
          rank: %{integer() => non_neg_integer()},
          preds: %{integer() => [{integer(), number()}]},
          succs: %{integer() => [{integer(), number()}]},
          group: %{integer() => integer()}
        }

  @doc false
  # The kept order, as one list of nodes per rank from rank 0, and its weighted crossings.
  @spec order(g(), pos_integer()) :: {[[integer()]], number()}
  def order(%{nodes: []}, _passes), do: {[], 0}

  def order(g, passes) do
    layers = initial(g)
    count = crossings(layers, g)
    sweep(layers, g, 0, passes, 0, {layers, count})
  end

  # -- the initial order ------------------------------------------------------------------

  # A breadth-first walk from the rank-0 nodes in node order, each rank's nodes in the order
  # first reached; a node no walk reached starts a walk of its own, in node order.
  defp initial(g) do
    max_rank = g.rank |> Map.values() |> Enum.max()
    starts = Enum.filter(g.nodes, &(g.rank[&1] == 0))
    seen = MapSet.new(starts)
    {reached, seen} = bfs(:queue.from_list(starts), g, seen, [])

    {reached, _seen} =
      Enum.reduce(g.nodes, {reached, seen}, fn v, {reached, seen} ->
        if MapSet.member?(seen, v),
          do: {reached, seen},
          else: bfs(:queue.from_list([v]), g, MapSet.put(seen, v), reached)
      end)

    by_rank =
      reached
      |> Enum.reverse()
      |> Enum.group_by(&g.rank[&1])

    for r <- 0..max_rank,
        do: by_rank |> Map.get(r, []) |> Enum.sort_by(&g.group[&1])
  end

  defp bfs(queue, g, seen, acc) do
    case :queue.out(queue) do
      {:empty, _} ->
        {acc, seen}

      {{:value, v}, queue} ->
        {queue, seen} =
          Enum.reduce(Map.get(g.succs, v, []), {queue, seen}, fn {w, _}, {queue, seen} ->
            if MapSet.member?(seen, w),
              do: {queue, seen},
              else: {:queue.in(w, queue), MapSet.put(seen, w)}
          end)

        bfs(queue, g, seen, [v | acc])
    end
  end

  # -- sweeps -----------------------------------------------------------------------------

  # Alternate sweeps down (even) and up (odd), each followed by a transpose, stopping after
  # `passes` sweeps, four in a row without a new best, or a crossing-free best.
  defp sweep(_layers, _g, i, passes, stall, {best, count}) when i >= passes or stall >= 4,
    do: {best, count}

  defp sweep(_layers, _g, _i, _passes, _stall, {best, 0}), do: {best, 0}

  defp sweep(layers, g, i, passes, stall, {best, best_count}) do
    layers = layers |> barycenters(g, rem(i, 2) == 0) |> transpose(g)
    count = crossings(layers, g)

    if count < best_count,
      do: sweep(layers, g, i + 1, passes, 0, {layers, count}),
      else: sweep(layers, g, i + 1, passes, stall + 1, {best, best_count})
  end

  defp barycenters(layers, g, true) do
    [first | rest] = layers

    {done, _} =
      Enum.map_reduce(rest, first, fn layer, above ->
        layer = reorder(layer, positions(above), g.preds, g.group)
        {layer, layer}
      end)

    [first | done]
  end

  defp barycenters(layers, g, false) do
    layers |> Enum.reverse() |> barycenters(%{g | preds: g.succs}, true) |> Enum.reverse()
  end

  defp positions(layer), do: layer |> Enum.with_index() |> Map.new()

  # A rank reordered by its nodes' barycenters over the fixed rank: a node with no neighbor
  # there keeps its slot, the others fill the remaining slots of their group in a stable
  # sort by barycenter.
  defp reorder(layer, pos, neighbors, group) do
    layer
    |> Enum.chunk_by(&group[&1])
    |> Enum.flat_map(fn block ->
      keyed =
        Enum.map(block, fn v ->
          case Map.get(neighbors, v, []) do
            [] -> {v, nil}
            ns -> {v, Enum.sum(Enum.map(ns, fn {u, _} -> pos[u] end)) / length(ns)}
          end
        end)

      movable = keyed |> Enum.reject(&is_nil(elem(&1, 1))) |> Enum.sort_by(&elem(&1, 1))
      fill(keyed, Enum.map(movable, &elem(&1, 0)))
    end)
  end

  defp fill([], _movable), do: []
  defp fill([{v, nil} | rest], movable), do: [v | fill(rest, movable)]
  defp fill([{_v, _b} | rest], [m | movable]), do: [m | fill(rest, movable)]

  # -- transpose --------------------------------------------------------------------------

  # Adjacent pairs of one group swapped while a swap lowers the crossings between the rank
  # and its two neighbors, rank by rank from the top.
  defp transpose(layers, g) do
    tuple = List.to_tuple(layers)
    last = tuple_size(tuple) - 1

    0..last
    |> Enum.reduce(tuple, fn r, tuple ->
      above = if r > 0, do: positions(elem(tuple, r - 1)), else: %{}
      below = if r < last, do: positions(elem(tuple, r + 1)), else: %{}
      layer = elem(tuple, r)
      put_elem(tuple, r, settle(layer, above, below, g, length(layer)))
    end)
    |> Tuple.to_list()
  end

  defp settle(layer, _above, _below, _g, 0), do: layer

  defp settle(layer, above, below, g, rounds) do
    case pass(layer, above, below, g, false) do
      {layer, false} -> layer
      {layer, true} -> settle(layer, above, below, g, rounds - 1)
    end
  end

  defp pass([v, w | rest], above, below, g, swapped) do
    if g.group[v] == g.group[w] and
         cross(w, v, above, below, g) < cross(v, w, above, below, g) do
      {rest, swapped} = pass([v | rest], above, below, g, true)
      {[w | rest], swapped}
    else
      {rest, swapped} = pass([w | rest], above, below, g, swapped)
      {[v | rest], swapped}
    end
  end

  defp pass(short, _above, _below, _g, swapped), do: {short, swapped}

  # The weighted crossings between the edges of `v` and of `w`, `v` left of `w`, with the
  # ranks above and below.
  defp cross(v, w, above, below, g),
    do: pair(g.preds, v, w, above) + pair(g.succs, v, w, below)

  defp pair(neighbors, v, w, pos) do
    nv = Map.get(neighbors, v, [])
    nw = Map.get(neighbors, w, [])
    for {a, wa} <- nv, {b, wb} <- nw, pos[a] > pos[b], reduce: 0, do: (acc -> acc + wa * wb)
  end

  # -- counting ---------------------------------------------------------------------------

  @doc false
  # The weighted crossings of an order: between each two adjacent ranks, Barth, Jünger and
  # Mutzel's count over an accumulator tree, O(E log V).
  @spec crossings([[integer()]], g()) :: number()
  def crossings(layers, g) do
    layers
    |> Enum.chunk_every(2, 1, :discard)
    |> Enum.reduce(0, fn [north, south], acc -> acc + between(north, south, g.succs) end)
  end

  defp between(north, south, succs) do
    pos = positions(south)

    entries =
      Enum.flat_map(north, fn u ->
        succs |> Map.get(u, []) |> Enum.map(fn {v, w} -> {pos[v], w} end) |> Enum.sort()
      end)

    size = length(south)
    {count, _tree} = Enum.reduce(entries, {0, %{}}, &accumulate(&1, &2, size))
    count
  end

  # A Fenwick tree over the south positions: each entry adds its weight times the weight
  # already placed right of its position.
  defp accumulate({p, w}, {count, tree}, size) do
    total = prefix(tree, size)
    upto = prefix(tree, p + 1)
    {count + w * (total - upto), add(tree, p + 1, w, size)}
  end

  defp prefix(_tree, 0), do: 0
  defp prefix(tree, i), do: Map.get(tree, i, 0) + prefix(tree, i - Bitwise.band(i, -i))

  defp add(tree, i, _w, size) when i > size, do: tree

  defp add(tree, i, w, size),
    do: add(Map.update(tree, i, w, &(&1 + w)), i + Bitwise.band(i, -i), w, size)
end
