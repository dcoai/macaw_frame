defmodule Macaw.Draw.Layout.CostTest do
  # The layouts' cost shapes (spec/08 §16) and their absolute pins (spec/12 §8, the layouts
  # row). Each ratio gate counts the reductions of an input and of one ten times larger;
  # each pin holds the count at the table row's larger size, the measured count plus a
  # tenth, with that count and its date (spec/12 §1.2).
  use ExUnit.Case, async: true

  alias Macaw.Draw.Layout.{
    Chord,
    Cluster,
    Force,
    Graph,
    Hexbin,
    Hierarchy,
    Pack,
    Partition,
    Sankey,
    Tree,
    Treemap
  }

  alias Macaw.Frame.Test.Work

  @moduletag :gate

  # A complete ten-ary hierarchy of `n` rows (row i's parent is row (i - 1) / 10), its leaf
  # weights 1 to 97, varied so the tilings share out unequal areas.
  defp rows(n) do
    ids = Enum.to_list(0..(n - 1))
    {ids, Enum.map(ids, fn i -> if i == 0, do: nil, else: div(i - 1, 10) end)}
  end

  defp root(n) do
    {ids, parents} = rows(n)
    {:ok, root, []} = Hierarchy.stratify(ids, parents, [])
    Hierarchy.sum(root, fn node -> rem(node.data * 7919, 97) + 1 end)
  end

  # A flow graph of `n` nodes in five layers and `m` links, each from a node of one layer
  # to one of the next, so a node's distinct neighbors stay about `2m / n` at every size.
  defp layered(n, m) do
    per = div(n, 5)

    {sources, targets, values} =
      for i <- 0..(m - 1), reduce: {[], [], []} do
        {ss, ts, vs} ->
          k = rem(i, 4)
          s = k * per + rem(i * 7, per)
          t = (k + 1) * per + rem(i * 11 + div(i, per), per)
          {[s | ss], [t | ts], [rem(i * 31, 17) + 1 | vs]}
      end

    {:ok, graph} =
      Graph.new(
        Enum.reverse(sources),
        Enum.reverse(targets),
        Enum.reverse(values),
        Enum.to_list(0..(n - 1)),
        0
      )

    graph
  end

  # A force simulation of `n` nodes and `2n` links, every option at its default.
  defp network(n) do
    sources = for i <- 0..(2 * n - 1), do: rem(i, n)
    targets = for i <- 0..(2 * n - 1), do: rem(i * 7 + 1, n)
    {:ok, graph} = Graph.new(sources, targets, nil, Enum.to_list(0..(n - 1)), 1)
    {:ok, sim} = Force.new(nodes: graph)
    sim
  end

  # `n` points spread over a 700 by 450 plot.
  defp points(n) do
    for i <- 0..(n - 1),
        do: {rem(i * 7919, 700) + rem(i, 13) / 13, rem(i * 104_729, 450) + rem(i, 7) / 7}
  end

  # An n-by-n flow matrix of small varied entries.
  defp matrix(n), do: for(i <- 0..(n - 1), do: for(j <- 0..(n - 1), do: rem(i * 7 + j * 3, 11)))

  # Every gated layout: its name, the ratio its row of §16 allows for ten times the input,
  # the small and the pinned input's sizes (the ratio's large input is ten times the
  # small), and the run over an input of a size.
  defp layouts do
    hierarchy = fn build -> fn n -> build.(root(n)) end end
    {:ok, tree} = Tree.new(size: {1000, 500})
    {:ok, cluster} = Cluster.new(size: {1000, 500})
    {:ok, pack} = Pack.new(size: {1000, 1000}, padding: 1)
    {:ok, partition} = Partition.new(size: {1000, 500})
    {:ok, sankey} = Sankey.new(iterations: 6)
    {:ok, chord} = Chord.new(pad_angle: 0.01)

    treemaps =
      for tile <- Treemap.tiles() do
        {:ok, treemap} = Treemap.new(size: {1000, 500}, tile: tile)
        bound = if tile == :squarify, do: 14, else: 11
        run = hierarchy.(fn root -> fn -> Treemap.generate(treemap, root) end end)
        {:"treemap_#{tile}", bound, {1_000, 10_000}, run}
      end

    [
      {:stratify, 11, {1_000, 10_000},
       fn n ->
         {ids, parents} = rows(n)
         fn -> Hierarchy.stratify(ids, parents, []) end
       end},
      {:tree, 11, {1_000, 10_000},
       hierarchy.(fn root -> fn -> Tree.generate(tree, root) end end)},
      {:cluster, 11, {1_000, 10_000},
       hierarchy.(fn root -> fn -> Cluster.generate(cluster, root) end end)},
      {:pack, 14, {1_000, 10_000},
       hierarchy.(fn root -> fn -> Pack.generate(pack, root) end end)},
      {:partition, 11, {1_000, 10_000},
       hierarchy.(fn root -> fn -> Partition.generate(partition, root) end end)}
    ] ++
      treemaps ++
      [
        # Nodes and links grow together, five links a node; pinned at 100 nodes, 500 links.
        {:sankey, 14, {100, 100},
         fn n ->
           graph = layered(n, 5 * n)
           fn -> Sankey.compute(sankey, graph) end
         end},
        # n² in the matrix side: ten times the side under 110 times; pinned at 20 groups.
        {:chord, 110, {20, 20},
         fn n ->
           m = matrix(n)
           fn -> Chord.generate(chord, m) end
         end},
        # n² in nodes plus linear in links: ten times both under 110 times; one tick
        # pinned at 1,000 nodes and 2,000 links.
        {:force_tick, 110, {100, 1_000},
         fn n ->
           sim = network(n)
           fn -> Force.step(sim, 1) end
         end},
        # Linear in points plus cells · log cells: ten times the points under 14 times;
        # pinned at 100,000 points.
        {:hexbin, 14, {10_000, 100_000},
         fn n ->
           p = points(n)
           fn -> Hexbin.bin(p, 8) end
         end}
      ]
  end

  # layouts-cost-shapes
  @tag verifies: ["spec/08-draw-layouts.md#layouts-cost-shapes"]
  test "for each layout, the reductions of a tenfold input stay within the ratio its row states, measured by the harness, with ms reported beside",
    do: layouts_cost_shapes()

  defp layouts_cost_shapes do
    for {name, bound, {small, _pin}, run} <- layouts() do
      {a, _} = Work.gate(run.(small))
      {b, _} = Work.gate(run.(10 * small))
      assert b <= bound * a, "#{name}: #{b} at ten times the input, over #{bound} times #{a}"
    end
  end

  # {measured, pinned}: the count measured on 2026-11-16 (macaw_frame#29 to #32) at the
  # pinned size, and the bound, a tenth above it (spec/12 §1.2): hierarchies of 10,000
  # nodes, a sankey of 100 nodes and 500 links at 6 iterations, a chord of 20 groups, one
  # force tick of 1,000 nodes and 2,000 links, a hexbin of 100,000 points.
  @pins %{
    stratify: {647_411, 712_152},
    tree: {3_607_842, 3_968_626},
    cluster: {537_353, 591_088},
    pack: {5_367_465, 5_904_212},
    partition: {135_995, 149_595},
    treemap_squarify: {542_719, 596_991},
    treemap_binary: {616_954, 678_649},
    treemap_slice: {268_983, 295_881},
    treemap_dice: {268_983, 295_881},
    treemap_slice_dice: {268_983, 295_881},
    sankey: {4_199_446, 4_619_391},
    chord: {12_078, 13_286},
    force_tick: {6_060_207, 6_666_228},
    hexbin: {2_155_931, 2_371_525}
  }

  for name <- Map.keys(@pins) do
    @name name
    test "the #{name} layout at its pinned size counts within its pin" do
      {_name, _bound, {_small, size}, run} = Enum.find(layouts(), &(elem(&1, 0) == @name))
      {count, _} = Work.gate(run.(size))
      {measured, pin} = @pins[@name]
      assert count <= pin, "#{count} over the pin #{pin} (measured #{measured})"
    end
  end
end
