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
    Gantt,
    Graph,
    Hexbin,
    Hierarchy,
    Layered,
    Pack,
    Partition,
    Radial,
    Sankey,
    Sequence,
    Swimlanes,
    Tree,
    Treemap
  }

  alias Macaw.Draw.Scale.Linear

  alias Macaw.Frame.Test.Work

  @moduletag :gate
  @moduletag timeout: 600_000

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

  # A flowchart of `n` nodes in ranks of ten, each node feeding two of the next rank and
  # every seventh one a node two ranks on, with every edge in node order, as a diagram's
  # text form gives them.
  defp flowchart(n) do
    pairs =
      for v <- 0..(n - 1),
          t <-
            [v + 10 + rem(v * 3, 10) - rem(v, 10), v + 10 + rem(v * 7 + 1, 10) - rem(v, 10)] ++
              if(rem(v, 7) == 0, do: [v + 20], else: []),
          t < n,
          uniq: true,
          do: {v, t}

    {sources, targets} = Enum.unzip(pairs)
    {:ok, graph} = Graph.new(sources, targets, nil, Enum.to_list(0..(n - 1)), 1)
    {graph, List.duplicate({60, 30}, n)}
  end

  # A sequence of `n` events over ten participants: messages between neighbors with
  # labels, a self-message, a note, and a loop fragment every tenth event.
  defp conversation(n) do
    participants = for i <- 0..9, do: %{id: i, width: 60, height: 30}

    events =
      for i <- 0..(n - 1) do
        case rem(i, 10) do
          0 ->
            {:open, %{kind: "loop", label: {40, 12}}}

          4 ->
            {:message, %{from: rem(i, 9), to: rem(i, 9), label: {30, 10}}}

          6 ->
            {:note, %{over: [rem(i, 8), rem(i, 8) + 1], size: {80, 20}}}

          9 ->
            {:close, nil}

          _ ->
            {:message,
             %{from: rem(i * 7, 10), to: rem(i * 3 + 1, 10), label: {rem(i, 50) + 20, 10}}}
        end
      end

    {participants, events}
  end

  # A plan of `n` tasks in sections of twenty, each after the one three before it or
  # following its previous task, a milestone every tenth.
  defp plan(n) do
    for i <- 0..(n - 1) do
      base = %{id: i, row: i, section: "s#{div(i, 20)}", end: {rem(i, 5) + 1, :hour}}

      cond do
        i == 0 -> Map.put(base, :start, 0)
        rem(i, 10) == 0 -> Map.merge(base, %{after: [i - 1], milestone: true})
        i >= 3 and rem(i, 2) == 0 -> Map.put(base, :after, [i - 3])
        true -> base
      end
    end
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
      ] ++ second_cut()
  end

  # The second cut's layouts (spec/08 §16). The layered DAG's crossing reduction is
  # `passes · E log V` and its routing linear in segments plus `tracks · log tracks`, so at
  # fixed passes (four) and the longest-path ranking ten times the flowchart stays under 14
  # times; network simplex is bounded by `simplex_pivots`, not by a ratio, so the default
  # ranking is pinned only (its ratio `nil`). Sequence and gantt are linear in events or
  # tasks plus a log; the radial tree is the tidy tree's, linear. Each is pinned at its
  # gate fixture: a flowchart of 500 nodes, a sequence of 1,000 events, a plan of 1,000
  # tasks, a radial tree of 10,000 nodes.
  defp second_cut do
    fixed = [ranker: :longest_path, crossing_passes: 4]
    {:ok, layered} = Layered.new([routing: :orthogonal] ++ fixed)
    {:ok, spline} = Layered.new(fixed)
    {:ok, lanes} = Swimlanes.new(fixed)
    {:ok, simplex} = Layered.new(routing: :orthogonal)
    {:ok, simplex_lanes} = Swimlanes.new()
    {:ok, sequence} = Sequence.new()
    {:ok, gantt} = Gantt.new()
    {:ok, radial} = Radial.new(radius: 400)
    scale = Linear.new() |> Linear.domain!([0, 3_600_000]) |> Linear.range!([0, 1000])
    lane_list = for id <- ~w(a b c d), do: %{id: id, label: {40, 12}}

    [
      {:layered, 14, {50, 500},
       fn n ->
         {graph, sizes} = flowchart(n)
         fn -> Layered.generate(layered, graph, sizes, []) end
       end},
      {:layered_spline, 14, {50, 500},
       fn n ->
         {graph, sizes} = flowchart(n)
         fn -> Layered.generate(spline, graph, sizes, []) end
       end},
      {:swimlanes, 14, {50, 500},
       fn n ->
         {graph, sizes} = flowchart(n)
         lane_of = for v <- 0..(n - 1), do: Enum.at(~w(a b c d), rem(div(v, 3), 4))
         fn -> Swimlanes.generate(lanes, graph, sizes, lane_list, lane_of: lane_of) end
       end},
      {:layered_simplex, nil, {50, 500},
       fn n ->
         {graph, sizes} = flowchart(n)
         fn -> Layered.generate(simplex, graph, sizes, []) end
       end},
      {:swimlanes_simplex, nil, {50, 500},
       fn n ->
         {graph, sizes} = flowchart(n)
         lane_of = for v <- 0..(n - 1), do: Enum.at(~w(a b c d), rem(div(v, 3), 4))
         fn -> Swimlanes.generate(simplex_lanes, graph, sizes, lane_list, lane_of: lane_of) end
       end},
      {:sequence, 14, {100, 1_000},
       fn n ->
         {participants, events} = conversation(n)
         fn -> Sequence.generate(sequence, participants, events) end
       end},
      {:gantt, 14, {100, 1_000},
       fn n ->
         tasks = plan(n)
         fn -> Gantt.generate(gantt, tasks, scale) end
       end},
      {:radial, 11, {1_000, 10_000},
       fn n ->
         root = root(n)
         fn -> Radial.generate(radial, root) end
       end}
    ]
  end

  # layouts-cost-shapes
  @tag verifies: ["spec/08-draw-layouts.md#layouts-cost-shapes"]
  test "for each layout, the reductions of a tenfold input stay within the ratio its row states, measured by the harness, with ms reported beside",
    do: layouts_cost_shapes()

  defp layouts_cost_shapes do
    for {name, bound, {small, _pin}, run} <- layouts(), bound != nil do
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
    hexbin: {2_155_931, 2_371_525},
    # The second cut's, measured on 2026-11-17 (macaw_frame#86) at their gate fixtures: a
    # flowchart of 500 nodes (four passes and the longest path; and the default network
    # simplex), swimlanes over it in four lanes, 1,000 sequence events, 1,000 Gantt tasks, a
    # radial tree of 10,000 nodes.
    layered: {3_425_464, 3_768_011},
    layered_spline: {3_136_389, 3_450_028},
    swimlanes: {2_760_711, 3_036_783},
    layered_simplex: {26_996_773, 29_696_451},
    swimlanes_simplex: {24_861_478, 27_347_626},
    sequence: {176_406, 194_047},
    gantt: {297_346, 327_081},
    radial: {3_698_232, 4_068_056}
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
