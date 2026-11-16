defmodule Macaw.Draw.Layout.CostTest do
  # The layouts' cost shapes (spec/08 §16) and their absolute pins (spec/12 §8, the layouts
  # row): each ratio gate counts the reductions of an input and of one ten times larger;
  # each pin holds the count at the table row's larger size, the measured count plus a
  # tenth, with that count and its date (spec/12 §1.2).
  use ExUnit.Case, async: true

  alias Macaw.Draw.Layout.{Cluster, Hierarchy, Pack, Partition, Tree, Treemap}
  alias Macaw.Frame.Test.Work

  @moduletag :gate

  # A complete ten-ary hierarchy of `n` rows: row i's parent is row (i - 1) / 10.
  defp rows(n) do
    ids = Enum.to_list(0..(n - 1))
    {ids, Enum.map(ids, fn i -> if i == 0, do: nil, else: div(i - 1, 10) end)}
  end

  defp root(n) do
    {ids, parents} = rows(n)
    {:ok, root, []} = Hierarchy.stratify(ids, parents, [])
    # Leaf weights 1 to 97, varied so the tilings share out unequal areas.
    Hierarchy.sum(root, fn node -> rem(node.data * 7919, 97) + 1 end)
  end

  # The runs of every layout at a size: `{name, bound, fun}`, `bound` the ratio its row
  # states for ten times the input.
  defp runs(n) do
    {ids, parents} = rows(n)
    root = root(n)
    {:ok, tree} = Tree.new(size: {1000, 500})
    {:ok, cluster} = Cluster.new(size: {1000, 500})
    {:ok, pack} = Pack.new(size: {1000, 1000}, padding: 1)
    {:ok, partition} = Partition.new(size: {1000, 500})

    treemaps =
      for tile <- Treemap.tiles() do
        {:ok, treemap} = Treemap.new(size: {1000, 500}, tile: tile)
        bound = if tile == :squarify, do: 14, else: 11
        {:"treemap_#{tile}", bound, fn -> Treemap.generate(treemap, root) end}
      end

    [
      {:stratify, 11, fn -> Hierarchy.stratify(ids, parents, []) end},
      {:tree, 11, fn -> Tree.generate(tree, root) end},
      {:cluster, 11, fn -> Cluster.generate(cluster, root) end},
      {:pack, 14, fn -> Pack.generate(pack, root) end},
      {:partition, 11, fn -> Partition.generate(partition, root) end}
    ] ++ treemaps
  end

  defp ratios(small, large) do
    for {{name, bound, small_fun}, {name, bound, large_fun}} <- Enum.zip(runs(small), runs(large)) do
      {a, _} = Work.gate(small_fun)
      {b, _} = Work.gate(large_fun)
      {name, bound, a, b}
    end
  end

  # layouts-cost-shapes
  @tag verifies: ["spec/08-draw-layouts.md#layouts-cost-shapes"]
  test "for each layout, the reductions of a tenfold input stay within the ratio its row states, measured by the harness, with ms reported beside",
    do: layouts_cost_shapes()

  defp layouts_cost_shapes do
    for {name, bound, small, large} <- ratios(1_000, 10_000) do
      assert large <= bound * small, "#{name}: #{large} over #{bound} times #{small}"
    end
  end

  # {measured, pinned}: the count measured on 2026-11-16 (macaw_frame#29, #30) at 10,000 nodes,
  # and the bound, a tenth above it (spec/12 §1.2).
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
    treemap_slice_dice: {268_983, 295_881}
  }

  for name <-
        [:stratify, :tree, :cluster, :pack, :partition] ++
          Enum.map(Macaw.Draw.Layout.Treemap.tiles(), &:"treemap_#{&1}") do
    @name name
    test "the #{name} layout of a 10,000-node hierarchy counts within its pin" do
      {_name, _bound, fun} = Enum.find(runs(10_000), &(elem(&1, 0) == @name))
      {count, _} = Work.gate(fun)
      {measured, pin} = @pins[@name]
      assert count <= pin, "#{count} over the pin #{pin} (measured #{measured})"
    end
  end
end
