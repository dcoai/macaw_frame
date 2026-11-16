defmodule Macaw.Draw.Layout.TreeTest do
  # The tidy tree, the dendrogram, their links and columns (spec/08 §3), adapted from
  # visualize's test/visualize/layout/tree_golden_test.exs. The golden
  # test/support/golden/layouts/tree.txt is visualize's test/support/tree_golden.txt as it
  # is: the seven-node cousin case and an unbalanced tree whose contours exercise the
  # threads, raw, with size and with node_size.
  use ExUnit.Case, async: true

  alias Macaw.Draw.IR.Path
  alias Macaw.Draw.Layout.{Cluster, Hierarchy, Links, Pack, Partition, Tree, Treemap}
  alias Macaw.Frame.Test.{Golden, Total}

  doctest Tree
  doctest Cluster
  doctest Links

  defp hierarchy(data) do
    {:ok, root} = Hierarchy.new(data)
    root
  end

  defp trees do
    [
      cousins: %{
        name: "root",
        children: [
          %{name: "A", children: [%{name: "A1"}, %{name: "A2"}]},
          %{name: "B", children: [%{name: "B1"}, %{name: "B2"}]}
        ]
      },
      unbalanced: %{
        name: "r",
        children: [
          %{name: "A", children: [%{name: "A1", children: [%{name: "A1a"}, %{name: "A1b"}]}]},
          %{name: "B"},
          %{name: "C", children: [%{name: "C1"}, %{name: "C2"}, %{name: "C3"}]}
        ]
      }
    ]
  end

  defp tree!(opts) do
    {:ok, tree} = Tree.new(opts)
    tree
  end

  defp cluster!(opts) do
    {:ok, cluster} = Cluster.new(opts)
    cluster
  end

  defp render do
    layouts = [raw: [], size: [size: [400, 200]], node_size: [node_size: [10, 20]]]

    for {tree_name, data} <- trees(), {layout_name, opts} <- layouts do
      tree!(opts)
      |> Tree.generate(hierarchy(data))
      |> Hierarchy.descendants()
      |> Enum.map(&"#{tree_name} #{layout_name} #{&1.id} #{fmt(&1.x)} #{fmt(&1.y)}")
    end
    |> List.flatten()
    |> Enum.map(&[&1, "\n"])
  end

  defp fmt(x) when is_float(x), do: :erlang.float_to_binary(x, decimals: 9)
  defp fmt(x) when is_integer(x), do: fmt(x * 1.0)

  # layouts-tree-options-rule
  @tag verifies: ["spec/08-draw-layouts.md#layouts-tree-options-rule"]
  test "size and node_size scale as stated and together are a fault; raw coordinates put the root at 0 with negative x allowed; a zero extent maps to 0",
    do: layouts_tree_options_rule()

  defp layouts_tree_options_rule do
    cousins = hierarchy(trees()[:cousins])

    sized = Tree.generate(tree!(size: [400, 200]), cousins)
    xs = sized |> Hierarchy.descendants() |> Enum.map(& &1.x)
    ys = sized |> Hierarchy.descendants() |> Enum.map(& &1.y)
    assert {Enum.min(xs), Enum.max(xs)} == {0.0, 400.0}
    assert {Enum.min(ys), Enum.max(ys)} == {0.0, 200.0}

    fixed = Tree.generate(tree!(node_size: {10, 20}), cousins)
    assert Enum.map(Hierarchy.leaves(fixed), & &1.x) == [-20.0, -10.0, 10.0, 20.0]
    assert Enum.map(Hierarchy.leaves(fixed), & &1.y) == [40, 40, 40, 40]

    raw = Tree.generate(tree!([]), cousins)
    assert raw.x == 0
    assert Enum.any?(Hierarchy.descendants(raw), &(&1.x < 0))

    for module <- [Tree, Cluster] do
      assert module.new(size: {1, 1}, node_size: {1, 1}) ==
               {:error, [{[:node_size], {:exclusive, :size}}]}
    end

    # A lone node has a zero extent on both axes, which maps to 0.
    lone = Tree.generate(tree!(size: {400, 200}), hierarchy(%{name: "solo"}))
    assert {lone.x, lone.y} == {0, 0}

    chain =
      Tree.generate(tree!(size: {400, 200}), hierarchy(%{name: "a", children: [%{name: "b"}]}))

    assert Enum.map(Hierarchy.descendants(chain), &{&1.x, &1.y}) == [{0, 0.0}, {0, 200.0}]
  end

  # layouts-tree-tidy-rule
  @tag verifies: ["spec/08-draw-layouts.md#layouts-tree-tidy-rule"]
  test "the tidy tree matches the golden of two fixed trees in raw, size and node_size modes (visualize's tree_golden), places the four-leaf example's leaves at -2, -1, 1, 2, centers parents over their children and keeps every depth's nodes at least their separation apart",
    do: layouts_tree_tidy_rule()

  defp layouts_tree_tidy_rule do
    Golden.assert("layouts/tree.txt", render())

    root = Tree.generate(tree!([]), hierarchy(trees()[:cousins]))
    assert Enum.map(Hierarchy.leaves(root), & &1.x) == [-2.0, -1.0, 1.0, 2.0]

    unbalanced = Tree.generate(tree!([]), hierarchy(trees()[:unbalanced]))
    assert unbalanced.x == 0

    for node <- Hierarchy.descendants(unbalanced), node.children do
      assert_in_delta node.x, (hd(node.children).x + List.last(node.children).x) / 2, 1.0e-9
    end

    sep = fn a, b -> if a.parent == b.parent, do: 1.5, else: 3 end
    spread = Tree.generate(tree!(separation: sep), hierarchy(trees()[:unbalanced]))

    spread
    |> Hierarchy.descendants()
    |> Enum.group_by(& &1.depth)
    |> Enum.each(fn {_depth, nodes} ->
      nodes
      |> Enum.sort_by(& &1.x)
      |> Enum.chunk_every(2, 1, :discard)
      |> Enum.each(fn [l, r] -> assert r.x - l.x >= sep.(r, l) - 1.0e-9 end)
    end)
  end

  # layouts-tree-cluster-rule
  @tag verifies: ["spec/08-draw-layouts.md#layouts-tree-cluster-rule"]
  test "cluster leaves share the deepest row in pre-order spaced by separation, internal nodes sit at the midpoint of their first and last child, and scaling applies as for the tree",
    do: layouts_tree_cluster_rule()

  defp layouts_tree_cluster_rule do
    root = Cluster.generate(cluster!([]), hierarchy(trees()[:unbalanced]))
    leaves = Hierarchy.leaves(root)

    assert Enum.map(leaves, & &1.id) == ~w(A1a A1b B C1 C2 C3)
    assert Enum.uniq(Enum.map(leaves, & &1.y)) == [root.height]
    # A1a-A1b siblings (1), A1b-B cousins (2), B-C1 (2), then siblings.
    assert Enum.map(leaves, & &1.x) == [0, 1, 3, 5, 6, 7]

    for node <- Hierarchy.descendants(root), node.children do
      assert node.x == (hd(node.children).x + List.last(node.children).x) / 2
      assert node.y == node.depth
    end

    sized = Cluster.generate(cluster!(size: {70, 30}), hierarchy(trees()[:unbalanced]))
    xs = sized |> Hierarchy.descendants() |> Enum.map(& &1.x)
    assert {Enum.min(xs), Enum.max(xs)} == {0.0, 70.0}
    assert sized |> Hierarchy.leaves() |> Enum.map(& &1.y) |> Enum.uniq() == [30.0]

    fixed = Cluster.generate(cluster!(node_size: {10, 5}), hierarchy(trees()[:unbalanced]))
    assert fixed |> Hierarchy.leaves() |> Enum.map(& &1.x) == [0, 10, 30, 50, 60, 70]
  end

  # layouts-tree-link-paths
  @tag verifies: ["spec/08-draw-layouts.md#layouts-tree-link-paths"]
  test "each shape and orientation answers the path of its row exactly, horizontal swaps the axes of the path only, and a pack link is the straight segment",
    do: layouts_tree_link_paths()

  defp layouts_tree_link_paths do
    from = {1, 2}
    to = {5, 10}

    expected = %{
      {:curve, :vertical} => [{:M, 1, 2}, {:C, 1, 6.0, 5, 6.0, 5, 10}],
      {:curve, :horizontal} => [{:M, 2, 1}, {:C, 6.0, 1, 6.0, 5, 10, 5}],
      {:elbow, :vertical} => [{:M, 1, 2}, {:H, 5}, {:V, 10}],
      {:elbow, :horizontal} => [{:M, 2, 1}, {:V, 5}, {:H, 10}],
      {:line, :vertical} => [{:M, 1, 2}, {:L, 5, 10}],
      {:line, :horizontal} => [{:M, 2, 1}, {:L, 10, 5}]
    }

    for shape <- Links.shapes(), orientation <- Links.orientations() do
      assert %Path{commands: commands} = Links.path(shape, orientation, from, to)
      assert commands == expected[{shape, orientation}]

      assert Links.path(Atom.to_string(shape), Atom.to_string(orientation), from, to).commands ==
               commands
    end

    assert Links.path(:spiral, :vertical, from, to) ==
             {:error, [{[], {:unknown, :shape, :spiral}}]}

    assert Links.path(:line, "diagonal", from, to) ==
             {:error, [{[1], {:unknown, :orientation, "diagonal"}}]}

    # A pack's link is the straight segment between the centers whatever the shape asked.
    {:ok, pack} = Pack.new(size: {100, 100})
    root = hierarchy(%{name: "r", children: [%{name: "a"}, %{name: "b"}]}) |> Hierarchy.count()
    links = Pack.columns(Pack.generate(pack, root), :links, shape: :curve)

    for {path, x0, y0, x1, y1} <-
          Enum.zip([links["path"], links["x0"], links["y0"], links["x1"], links["y1"]]) do
      assert path.commands == [{:M, x0, y0}, {:L, x1, y1}]
    end
  end

  # layouts-tree-columns-output
  @tag verifies: ["spec/08-draw-layouts.md#layouts-tree-columns-output"]
  test "node columns are pre-order with the layout's own fields; link columns follow links/1 with the parent's and child's positions and an oriented path; a links output of partition or treemap is a fault, never a raise",
    do: layouts_tree_columns_output()

  defp layouts_tree_columns_output do
    {:ok, root, []} = Hierarchy.stratify(~w(r a b a1), [nil, "r", "r", "a"], [])

    for module <- [Tree, Cluster] do
      {:ok, layout} = module.new(size: {100, 50})
      laid = module.generate(layout, root)
      nodes = module.columns(laid, :nodes, [])
      descendants = Hierarchy.descendants(laid)

      assert Map.keys(nodes) |> Enum.sort() == ~w(depth height id row value x y)
      assert nodes["row"] == [0, 1, 3, 2]
      assert nodes["id"] == ~w(r a a1 b)
      assert nodes["x"] == Enum.map(descendants, & &1.x)
      assert nodes["y"] == Enum.map(descendants, & &1.y)

      links = module.columns(laid, "links", shape: "elbow", orientation: :horizontal)
      pairs = Hierarchy.links(laid)
      assert links["row"] == [1, 2, 3]
      assert links["source"] == ~w(r r a)
      assert links["target"] == ~w(a b a1)
      assert links["x0"] == Enum.map(pairs, fn {p, _} -> p.x end)
      assert links["y1"] == Enum.map(pairs, fn {_, c} -> c.y end)

      for {{p, c}, path} <- Enum.zip(pairs, links["path"]) do
        assert path.commands == [{:M, p.y, p.x}, {:V, c.x}, {:H, c.y}]
      end

      assert module.columns(laid, :cells, []) ==
               {:error, [{[:output], {:unknown, :output, :cells}}]}
    end

    {:ok, pack} = Pack.new(size: {10, 10})
    packed = Pack.columns(Pack.generate(pack, Hierarchy.count(root)), :nodes, [])
    assert Map.keys(packed) |> Enum.sort() == ~w(depth height id r row value x y)

    counted = Hierarchy.count(root)

    for module <- [Partition, Treemap] do
      {:ok, layout} = module.new(size: {10, 10})
      laid = module.generate(layout, counted)
      nodes = module.columns(laid, :nodes, [])
      assert Map.keys(nodes) |> Enum.sort() == ~w(depth height id row value x0 x1 y0 y1)
      assert nodes["x1"] == Enum.map(Hierarchy.descendants(laid), & &1.x1)

      assert Total.assert_total(&module.columns/3, [laid, :links, []]) ==
               {:error, [{[:output], {:unknown, :output, :links}}]}
    end
  end
end
