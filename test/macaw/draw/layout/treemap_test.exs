defmodule Macaw.Draw.Layout.TreemapTest do
  # Treemaps and partitions (spec/08 §5, §6), adapted from visualize's
  # test/visualize/layout/treemap_golden_test.exs. test/support/golden/layouts/treemap.txt
  # is visualize's test/support/treemap_golden.txt as it is: every tiling and the partition
  # over one six-node hierarchy that carries a zero-valued child. layouts/partition.txt is
  # new: icicles with padding and rounding, and a sunburst.
  use ExUnit.Case, async: true

  alias Macaw.Draw.Layout.{Hierarchy, Partition, Treemap}
  alias Macaw.Frame.Test.Golden

  doctest Treemap
  doctest Partition

  defp hierarchy(data) do
    {:ok, root} = Hierarchy.new(data)
    Hierarchy.sum(root, &(&1.data[:value] || 0))
  end

  defp root do
    hierarchy(%{
      name: "root",
      children: [
        %{name: "A", value: 100},
        %{name: "B", value: 0},
        %{name: "C", children: [%{name: "C1", value: 50}, %{name: "C2", value: 75}]}
      ]
    })
  end

  defp treemap!(opts) do
    {:ok, treemap} = Treemap.new(opts)
    treemap
  end

  defp partition!(opts) do
    {:ok, partition} = Partition.new(opts)
    partition
  end

  defp rows(prefix, root) do
    root
    |> Hierarchy.descendants()
    |> Enum.map(&"#{prefix} #{&1.id} #{fmt(&1.x0)} #{fmt(&1.y0)} #{fmt(&1.x1)} #{fmt(&1.y1)}\n")
  end

  defp fmt(x) when is_float(x), do: :erlang.float_to_binary(x, decimals: 9)
  defp fmt(x) when is_integer(x), do: fmt(x * 1.0)

  defp render_treemap do
    treemaps =
      for tile <- Treemap.tiles() do
        opts = [size: [400, 300], tile: tile, padding: 2, padding_inner: 1]
        rows("treemap #{tile}", Treemap.generate(treemap!(opts), root()))
      end

    partition = Partition.generate(partition!(size: [400, 300], padding: 2), root())
    treemaps ++ [rows("partition", partition)]
  end

  defp render_partition do
    for {label, opts} <- [
          icicle: [size: {400, 300}, padding: 2],
          rounded: [size: {400, 300}, padding: 3, round: true],
          sunburst: [size: {2 * :math.pi(), 150}, padding: 0.01]
        ] do
      rows("partition #{label}", Partition.generate(partition!(opts), root()))
    end
  end

  defp by_id(root), do: root |> Hierarchy.descendants() |> Map.new(&{&1.id, &1})

  # layouts-treemap-golden
  @tag verifies: ["spec/08-draw-layouts.md#layouts-treemap-golden"]
  test "every tiling and the partition over visualize's six-node hierarchy with a zero-valued child match the treemap golden; inverted paddings collapse to midpoints; every descendant has a rectangle; an unknown tile spelling is a fault",
    do: layouts_treemap_golden()

  defp layouts_treemap_golden do
    Golden.assert("layouts/treemap.txt", render_treemap())

    # A padding wider than a tile collapses it to a point instead of inverting it, and a
    # node whose paddings invert its inner rectangle collapses that to its midpoint.
    two = hierarchy(%{name: "r", children: [%{name: "a", value: 1}, %{name: "b", value: 1000}]})

    a =
      by_id(Treemap.generate(treemap!(size: [100, 100], tile: :dice, padding_inner: 4), two))["a"]

    assert a.x0 == a.x1
    assert a.y0 < a.y1

    inverted = Treemap.generate(treemap!(size: [10, 10], padding_left: 8, padding_right: 6), two)
    for kid <- inverted.children, do: assert({kid.x0, kid.x1} == {6.0, 6.0})

    # Every descendant has a rectangle: a zero-valued child, and a nil-valued subtree.
    for tile <- Treemap.tiles() do
      nodes = by_id(Treemap.generate(treemap!(size: [400, 300], tile: tile), root()))
      b = nodes["B"]
      assert (b.x1 - b.x0) * (b.y1 - b.y0) == 0
      assert b.x0 >= 0 and b.x1 <= 400 and b.y0 >= 0 and b.y1 <= 300
      a = nodes["A"]
      assert_in_delta (a.x1 - a.x0) * (a.y1 - a.y0), 400 * 300 * 100 / 225, 1.0e-6
    end

    weightless =
      hierarchy(%{
        name: "r",
        children: [%{name: "a", value: 3}, %{name: "z", children: [%{name: "z1"}]}]
      })

    nodes = by_id(Treemap.generate(treemap!(size: [10, 10]), weightless))
    assert nodes |> Map.keys() |> Enum.sort() == ["a", "r", "z", "z1"]
    assert Enum.all?(Map.values(nodes), &(&1.x0 != nil and &1.y1 != nil))
    assert nodes["z1"].x0 == nodes["z1"].x1 and nodes["z1"].y0 == nodes["z1"].y1

    assert Treemap.new(tile: "spiral") == {:error, [{[:tile], {:unknown, :tile, "spiral"}}]}
    assert {:ok, %Treemap{tile: :slice_dice}} = Treemap.new(%{"tile" => "slice_dice"})

    rounded = Treemap.generate(treemap!(size: [10, 7], tile: :slice, round: true), root())
    assert Enum.all?(Hierarchy.descendants(rounded), &is_integer(&1.y1))
  end

  # layouts-partition-rule
  @tag verifies: ["spec/08-draw-layouts.md#layouts-partition-rule"]
  test "partition splits each parent by weight with padding between siblings, keeps zero-weight children as zero-width rectangles at their running offset, rounds when asked, and reads {2π, r} as a sunburst's angles",
    do: layouts_partition_rule()

  defp layouts_partition_rule do
    Golden.assert("layouts/partition.txt", render_partition())

    nodes = by_id(Partition.generate(partition!(size: [400, 300], padding: 2), root()))
    # 396 shared out after two gaps: A 100/225, B 0, C 125/225.
    assert_in_delta nodes["A"].x1 - nodes["A"].x0, 396 * 100 / 225, 1.0e-9
    assert nodes["B"].x0 == nodes["B"].x1
    assert nodes["B"].x0 == nodes["A"].x1 + 2
    assert nodes["C"].x0 == nodes["B"].x1 + 2
    assert nodes["C"].x1 == 400.0
    assert {nodes["C1"].y0, nodes["C1"].y1} == {200.0, 300.0}

    weightless =
      hierarchy(%{name: "r", children: [%{name: "a"}, %{name: "b"}]})
      |> Hierarchy.sum(fn _ -> 0 end)

    spread = by_id(Partition.generate(partition!(size: [10, 10], padding: 1), weightless))
    assert {spread["a"].x0, spread["a"].x1, spread["b"].x0, spread["b"].x1} == {0, 0, 1, 1}
    assert spread["a"].y0 == 5.0 and spread["a"].y1 == 10.0

    rounded = Partition.generate(partition!(size: [400, 300], padding: 3, round: true), root())
    assert Enum.all?(Hierarchy.descendants(rounded), &(is_integer(&1.x0) and is_integer(&1.x1)))

    sunburst = by_id(Partition.generate(partition!(size: {2 * :math.pi(), 150}), root()))
    assert sunburst["root"].x1 == 2 * :math.pi()
    assert_in_delta sunburst["A"].x1, 2 * :math.pi() * 100 / 225, 1.0e-12
    assert {sunburst["C2"].y0, sunburst["C2"].y1} == {100.0, 150.0}
  end
end
