defmodule Macaw.Draw.Layout.Layered.Place do
  @moduledoc false
  # Coordinates across the ranks (spec/08 §11.6): Brandes and Köpf's four alignments, each
  # aligning a node with a median neighbor in the adjacent rank where no type-1 conflict
  # forbids it and compacting its blocks, then the balanced mean of the two middle
  # candidates or one alignment as it is. A port of dagre's position/bk.js, its separation
  # spec/08's: `(width_a + width_b) / 2 + gap`, the gap `node_sep` between two real nodes
  # and `edge_sep` where either is a dummy.
  #
  # `layers` are the ranks' nodes in order, top to bottom; `preds` and `succs` each node's
  # neighbors in the rank above and below (`[{neighbor, weight}]`); `width` each node's
  # width; `dummy?` whether a node is a dummy.

  @typedoc "What the placement reads."
  @type input :: %{
          layers: [[integer()]],
          preds: %{integer() => [{integer(), number()}]},
          succs: %{integer() => [{integer(), number()}]},
          width: %{integer() => number()},
          dummy?: (integer() -> boolean()),
          node_sep: number(),
          edge_sep: number()
        }

  @doc false
  # Each node's x, its center, by `align` (`:balanced`, `:ul`, `:ur`, `:dl`, `:dr`).
  @spec x(input(), atom()) :: %{integer() => float()}
  def x(%{layers: layers}, _align) when layers in [[], [[]]], do: %{}

  def x(input, align) do
    conflicts = conflicts(input)
    preds = fn v -> Enum.map(Map.get(input.preds, v, []), &elem(&1, 0)) end
    succs = fn v -> Enum.map(Map.get(input.succs, v, []), &elem(&1, 0)) end
    down = Enum.reverse(input.layers)

    xss =
      for {name, layering, neighbors, right?} <- [
            {:ul, input.layers, preds, false},
            {:ur, Enum.map(input.layers, &Enum.reverse/1), preds, true},
            {:dl, down, succs, false},
            {:dr, Enum.map(down, &Enum.reverse/1), succs, true}
          ] do
        {root, aligned} = vertical(layering, conflicts, neighbors)
        xs = compact(layering, root, aligned, input)
        {name, if(right?, do: Map.new(xs, fn {v, x} -> {v, -x} end), else: xs)}
      end

    {_name, smallest} = Enum.min_by(xss, fn {_name, xs} -> extent(xs, input.width) end)
    xss = shift(xss, smallest)

    case align do
      :balanced ->
        Map.new(Map.keys(smallest), fn v ->
          [_, a, b, _] = xss |> Enum.map(fn {_name, xs} -> xs[v] end) |> Enum.sort()
          {v, (a + b) / 2}
        end)

      one ->
        xss |> List.keyfind(one, 0) |> elem(1)
    end
  end

  defp extent(xs, width) do
    {lo, hi} =
      Enum.reduce(xs, {nil, nil}, fn {v, x}, {lo, hi} ->
        half = width[v] / 2
        {min_or(lo, x - half), max_or(hi, x + half)}
      end)

    hi - lo
  end

  defp min_or(nil, x), do: x
  defp min_or(a, x), do: min(a, x)
  defp max_or(nil, x), do: x
  defp max_or(a, x), do: max(a, x)

  # Every alignment shifted to the smallest: the left ones to its least x, the right ones
  # to its greatest (dagre's alignCoordinates).
  defp shift(xss, smallest) do
    {lo, hi} = smallest |> Map.values() |> Enum.min_max()

    Enum.map(xss, fn {name, xs} ->
      {xlo, xhi} = xs |> Map.values() |> Enum.min_max()
      delta = if name in [:ul, :dl], do: lo - xlo, else: hi - xhi
      {name, Map.new(xs, fn {v, x} -> {v, x + delta} end)}
    end)
  end

  # Type-1 conflicts: a non-inner segment crossing an inner segment (one between two
  # dummies), as unordered pairs.
  defp conflicts(input) do
    input.layers
    |> Enum.chunk_every(2, 1, :discard)
    |> Enum.reduce(MapSet.new(), fn [prev, layer], conflicts ->
      pos = prev |> Enum.with_index() |> Map.new()
      last = List.last(layer)

      {conflicts, _k0, _scan} =
        layer
        |> Enum.with_index()
        |> Enum.reduce({conflicts, 0, 0}, fn {v, i}, {conflicts, k0, scan} ->
          w = inner(input, v)
          k1 = if w, do: pos[w], else: length(prev)

          if w != nil or v == last do
            conflicts =
              layer
              |> Enum.slice(scan..i//1)
              |> Enum.reduce(conflicts, fn s, conflicts ->
                Enum.reduce(Map.get(input.preds, s, []), conflicts, fn {u, _}, conflicts ->
                  if (pos[u] < k0 or k1 < pos[u]) and
                       not (input.dummy?.(u) and input.dummy?.(s)),
                     do: MapSet.put(conflicts, pair(u, s)),
                     else: conflicts
                end)
              end)

            {conflicts, k1, i + 1}
          else
            {conflicts, k0, scan}
          end
        end)

      conflicts
    end)
  end

  defp inner(input, v) do
    if input.dummy?.(v) do
      input.preds
      |> Map.get(v, [])
      |> Enum.find_value(fn {u, _} -> if input.dummy?.(u), do: u end)
    end
  end

  defp pair(a, b), do: if(a <= b, do: {a, b}, else: {b, a})

  # Vertical alignment: each node aligned with a median neighbor (the lower median first)
  # left of the last aligned position and in no conflict.
  defp vertical(layering, conflicts, neighbors) do
    pos = layering |> Enum.flat_map(&Enum.with_index/1) |> Map.new()
    nodes = List.flatten(layering)
    root = Map.new(nodes, &{&1, &1})
    aligned = root

    Enum.reduce(layering, {root, aligned}, fn layer, acc ->
      {acc, _prev} =
        Enum.reduce(layer, {acc, -1}, fn v, {acc, prev} ->
          case v
               |> neighbors.()
               |> Enum.filter(&Map.has_key?(pos, &1))
               |> Enum.sort_by(&pos[&1]) do
            [] ->
              {acc, prev}

            ws ->
              mp = (length(ws) - 1) / 2
              medians = Enum.slice(ws, floor(mp)..ceil(mp)//1)

              Enum.reduce(medians, {acc, prev}, fn w, {{root, aligned}, prev} ->
                if aligned[v] == v and prev < pos[w] and
                     not MapSet.member?(conflicts, pair(v, w)) do
                  root = Map.put(root, v, root[w])
                  aligned = aligned |> Map.put(w, v) |> Map.put(v, root[w])
                  {{root, aligned}, pos[w]}
                else
                  {{root, aligned}, prev}
                end
              end)
          end
        end)

      acc
    end)
  end

  # Horizontal compaction: the block graph's longest path from the left, then each block
  # pulled right toward its successors (dagre's two passes), every node at its root's x.
  defp compact(layering, root, _aligned, input) do
    {edges, order} =
      Enum.reduce(layering, {%{}, []}, fn layer, {edges, order} ->
        order = Enum.reduce(layer, order, fn v, order -> [root[v] | order] end)

        edges =
          layer
          |> Enum.chunk_every(2, 1, :discard)
          |> Enum.reduce(edges, fn [u, v], edges ->
            key = {root[u], root[v]}
            sep = separation(input, u, v)
            Map.update(edges, key, sep, &max(&1, sep))
          end)

        {edges, order}
      end)

    blocks = order |> Enum.reverse() |> Enum.uniq()

    {ins, outs} =
      edges
      |> Enum.sort()
      |> Enum.reduce({%{}, %{}}, fn {{a, b}, sep}, {ins, outs} ->
        {Map.update(ins, b, [{a, sep}], &[{a, sep} | &1]),
         Map.update(outs, a, [{b, sep}], &[{b, sep} | &1])}
      end)

    topo = topological(blocks, ins, outs)

    xs =
      Enum.reduce(topo, %{}, fn b, xs ->
        x = ins |> Map.get(b, []) |> Enum.reduce(0, fn {a, sep}, x -> max(x, xs[a] + sep) end)
        Map.put(xs, b, x)
      end)

    xs =
      topo
      |> Enum.reverse()
      |> Enum.reduce(xs, fn b, xs ->
        case Map.get(outs, b, []) do
          [] ->
            xs

          succ ->
            least = succ |> Enum.map(fn {c, sep} -> xs[c] - sep end) |> Enum.min()
            Map.put(xs, b, max(xs[b], least))
        end
      end)

    Map.new(List.flatten(layering), fn v -> {v, xs[root[v]] * 1.0} end)
  end

  defp separation(input, u, v) do
    gap =
      if input.dummy?.(u) or input.dummy?.(v), do: input.edge_sep, else: input.node_sep

    (input.width[u] + input.width[v]) / 2 + gap
  end

  # Kahn's order over the block graph, ready blocks taken in first-appearance order.
  defp topological(blocks, ins, outs) do
    degree = Map.new(blocks, fn b -> {b, length(Map.get(ins, b, []))} end)
    rank = blocks |> Enum.with_index() |> Map.new()
    ready = blocks |> Enum.filter(&(degree[&1] == 0)) |> Enum.map(&{rank[&1], &1})
    kahn(:gb_sets.from_list(ready), degree, rank, outs, [])
  end

  defp kahn(ready, degree, rank, outs, acc) do
    if :gb_sets.is_empty(ready) do
      Enum.reverse(acc)
    else
      {{_r, b}, ready} = :gb_sets.take_smallest(ready)

      {ready, degree} =
        outs
        |> Map.get(b, [])
        |> Enum.reduce({ready, degree}, fn {c, _sep}, {ready, degree} ->
          d = degree[c] - 1
          degree = Map.put(degree, c, d)
          if d == 0, do: {:gb_sets.add({rank[c], c}, ready), degree}, else: {ready, degree}
        end)

      kahn(ready, degree, rank, outs, [b | acc])
    end
  end
end
