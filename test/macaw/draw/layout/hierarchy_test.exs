defmodule Macaw.Draw.Layout.HierarchyTest do
  # The hierarchy every hierarchical layout reads (spec/08 §2), adapted from visualize's
  # test/visualize/layout/hierarchy_test.exs: stratify over role columns, nested data,
  # aggregation and traversal.
  use ExUnit.Case, async: true

  alias Macaw.Draw.Layout.{Cluster, Hierarchy, Tree}

  doctest Hierarchy

  defp ids(nodes), do: Enum.map(nodes, & &1.id)

  defp cousins do
    {:ok, root} =
      Hierarchy.new(%{
        "name" => "root",
        "children" => [
          %{"name" => "A", "children" => [%{"name" => "A1"}, %{"name" => "A2"}]},
          %{"name" => "B", "children" => [%{"name" => "B1"}, %{"name" => "B2"}]}
        ]
      })

    root
  end

  # layouts-hierarchy-parent-snapshot
  @tag verifies: ["spec/08-draw-layouts.md#layouts-hierarchy-parent-snapshot"]
  test "a node's parent is the construction-time snapshot, siblings' parents are equal, and no layout or aggregation rewrites it",
    do: layouts_hierarchy_parent_snapshot()

  defp layouts_hierarchy_parent_snapshot do
    root = cousins()
    [a, b] = root.children
    [a1, a2] = a.children

    assert a1.parent == a2.parent
    assert %Hierarchy{id: "A", children: nil, height: 0, value: nil, x: nil} = a1.parent
    assert a.parent == b.parent
    assert %Hierarchy{id: "root", children: nil, height: 0} = a.parent

    {:ok, tree} = Tree.new(size: {10, 10})
    {:ok, cluster} = Cluster.new()

    for laid <- [
          Hierarchy.sum(root, fn _ -> 1 end),
          Hierarchy.count(root),
          Tree.generate(tree, root),
          Cluster.generate(cluster, root)
        ] do
      parents = laid |> Hierarchy.descendants() |> Enum.map(& &1.parent)
      assert parents == root |> Hierarchy.descendants() |> Enum.map(& &1.parent)
    end
  end

  # layouts-hierarchy-stratify
  @tag verifies: ["spec/08-draw-layouts.md#layouts-hierarchy-stratify"]
  test "stratify attaches every row reachable from the first root whatever the row order, answers unreached rows ascending (an unknown parent, a second root, a cycle), refuses no root and duplicate ids as faults with paths, and new/2 builds from nested maps with string or atom children",
    do: layouts_hierarchy_stratify()

  defp layouts_hierarchy_stratify do
    # The moduledoc example of visualize: a grandchild listed after its parent.
    {:ok, root, []} =
      Hierarchy.stratify(~w(root child1 child2 grandchild), [nil, "root", "root", "child2"], [])

    assert length(Hierarchy.descendants(root)) == 4
    assert root.height == 2
    assert ids(Hierarchy.leaves(root)) == ["child1", "grandchild"]
    assert Enum.map(Hierarchy.descendants(root), & &1.data) == [0, 1, 2, 3]

    # The same tree whatever the input order.
    rows = [{"gc", "c2"}, {"c2", "root"}, {"ggc", "gc"}, {"root", nil}, {"c1", "root"}]

    shape = fn rows ->
      {ids, parents} = Enum.unzip(rows)
      {:ok, root, []} = Hierarchy.stratify(ids, parents, [])

      {root.height,
       root |> Hierarchy.descendants() |> Enum.map(&{&1.id, &1.depth}) |> Enum.sort()}
    end

    assert {3, _} = shape.(rows)
    assert shape.(rows) == shape.(Enum.reverse(rows))
    assert shape.(rows) == shape.(Enum.sort(rows))

    # Children in row order; an unknown parent, a second root and a cycle unreached.
    {:ok, root, unreached} =
      Hierarchy.stratify(
        ~w(b root a orphan second x y),
        ["root", "", "root", "nobody", nil, "y", "x"],
        []
      )

    assert ids(root.children) == ["b", "a"]
    assert length(Hierarchy.descendants(root)) == 3
    assert unreached == [3, 4, 5, 6]

    assert Hierarchy.stratify(["a"], ["b"], []) == {:error, [{[:parent], :no_root}]}
    assert Hierarchy.stratify([], [], []) == {:error, [{[:parent], :no_root}]}

    assert Hierarchy.stratify(~w(r a a a), [nil, "r", "r", "r"], []) ==
             {:error, [{[:ids, 2], {:duplicate, "a"}}, {[:ids, 3], {:duplicate, "a"}}]}

    assert Hierarchy.stratify(~w(r a), [nil], []) == {:error, [{[:parents], {:length, 2}}]}

    # Nested data with string or atom children.
    {:ok, strings} =
      Hierarchy.new(%{
        "id" => "r",
        "children" => [%{"name" => "a"}, %{"name" => "b", "children" => []}]
      })

    assert ids(Hierarchy.descendants(strings)) == ["r", "a", "b"]
    assert Enum.at(strings.children, 1).children == nil

    {:ok, atoms} = Hierarchy.new(%{name: "r", children: [%{id: "a", children: [%{name: "a1"}]}]})
    assert ids(Hierarchy.descendants(atoms)) == ["r", "a", "a1"]
    assert atoms.height == 2

    {:ok, custom} = Hierarchy.new(%{name: "r", kids: [%{name: "k"}]}, children: & &1[:kids])
    assert ids(Hierarchy.descendants(custom)) == ["r", "k"]

    assert Hierarchy.new(3) == {:error, [{[], {:type, :map}}]}

    assert Hierarchy.new(%{name: "r", children: [%{name: "a", children: [1]}, :b]}) ==
             {:error, [{[0, 0], {:type, :map}}, {[1], {:type, :map}}]}
  end

  # layouts-hierarchy-aggregate
  @tag verifies: ["spec/08-draw-layouts.md#layouts-hierarchy-aggregate"]
  test "sum adds each node's own reading to its children's, nil and non-numbers as 0; count counts leaves; sort is stable at every level; copy rebuilds parent links and transforms data",
    do: layouts_hierarchy_aggregate()

  defp layouts_hierarchy_aggregate do
    values = %{"root" => 1, "A" => nil, "A1" => 5, "A2" => "x", "B" => 2, "B1" => 3, "B2" => 4}
    summed = Hierarchy.sum(cousins(), &values[&1.id])
    by_id = summed |> Hierarchy.descendants() |> Map.new(&{&1.id, &1.value})

    assert by_id == %{
             "root" => 15,
             "A" => 5,
             "A1" => 5,
             "A2" => 0,
             "B" => 9,
             "B1" => 3,
             "B2" => 4
           }

    counted = cousins() |> Hierarchy.count() |> Hierarchy.descendants() |> Enum.map(& &1.value)
    assert counted == [4, 2, 1, 1, 2, 1, 1]

    # Stable: children the comparator does not order keep their order, at every level.
    {:ok, root, []} =
      Hierarchy.stratify(~w(r b2 a b1 a1 c), [nil, "r", "r", "r", "a", "a"], [])

    by_first = fn a, b -> String.first(a.id) < String.first(b.id) end
    sorted = Hierarchy.sort(root, by_first)
    assert ids(sorted.children) == ["a", "b2", "b1"]
    assert ids(hd(sorted.children).children) == ["a1", "c"]
    assert Hierarchy.sort(root, fn _, _ -> false end) == root

    copied = Hierarchy.copy(summed, &{:row, &1["name"]})
    assert copied.data == {:row, "root"}

    assert Enum.map(Hierarchy.descendants(copied), & &1.value) ==
             Enum.map(Hierarchy.descendants(summed), & &1.value)

    [a | _] = copied.children
    assert a.parent.data == {:row, "root"}
    assert hd(a.children).parent.data == {:row, "A"}
    assert hd(a.children).parent == List.last(a.children).parent
    assert Hierarchy.copy(cousins()) == cousins()
  end

  # layouts-hierarchy-traversal
  @tag verifies: ["spec/08-draw-layouts.md#layouts-hierarchy-traversal"]
  test "each and each_after visit pre- and post-order, descendants and leaves are pre-order, ancestors stop at the root, links are parent-child pairs, path goes through the lowest common ancestor with path(n, n) == [n]",
    do: layouts_hierarchy_traversal()

  defp layouts_hierarchy_traversal do
    root = cousins()
    parent = self()

    assert Hierarchy.each(root, &send(parent, {:pre, &1.id})) == :ok
    assert Hierarchy.each_after(root, &send(parent, {:post, &1.id})) == :ok
    {:messages, messages} = Process.info(self(), :messages)

    assert for({:pre, id} <- messages, do: id) == ~w(root A A1 A2 B B1 B2)
    assert for({:post, id} <- messages, do: id) == ~w(A1 A2 A B1 B2 B root)

    assert ids(Hierarchy.descendants(root)) == ~w(root A A1 A2 B B1 B2)
    assert ids(Hierarchy.leaves(root)) == ~w(A1 A2 B1 B2)

    [a, b] = root.children
    [a1, a2] = a.children
    [_b1, b2] = b.children

    assert ids(Hierarchy.ancestors(a1)) == ["A", "root"]
    assert Hierarchy.ancestors(root) == []

    assert Enum.map(Hierarchy.links(root), fn {p, c} -> {p.id, c.id} end) ==
             [{"root", "A"}, {"root", "B"}, {"A", "A1"}, {"A", "A2"}, {"B", "B1"}, {"B", "B2"}]

    assert ids(Hierarchy.path(a1, b2)) == ["A1", "A", "root", "B", "B2"]
    assert ids(Hierarchy.path(b2, a1)) == ["B2", "B", "root", "A", "A1"]
    assert ids(Hierarchy.path(a1, a2)) == ["A1", "A", "A2"]
    assert ids(Hierarchy.path(a, a1)) == ["A", "A1"]
    assert ids(Hierarchy.path(a1, a)) == ["A1", "A"]
    assert ids(Hierarchy.path(root, b2)) == ["root", "B", "B2"]
    assert Hierarchy.path(a1, a1) == [a1]
  end
end
