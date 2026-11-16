defmodule Macaw.Draw.Layout.SankeyTest do
  # Flow diagrams (spec/08 §8), adapted from visualize's
  # test/visualize/layout/sankey_golden_test.exs. test/support/golden/layouts/sankey.txt is
  # visualize's test/support/sankey_golden.txt as it is: one five-node graph under every
  # alignment, each node's depth, height, column and rectangle and each link's width and
  # top offsets.
  use ExUnit.Case, async: true

  alias Macaw.Draw.Layout.{Graph, Sankey}
  alias Macaw.Frame.Test.Golden

  doctest Sankey

  # a feeds c and the sink g; c feeds d; f is a second source feeding only d. So g is a
  # sink short of the last column and f a source that could sit later: the four
  # alignments give four different column assignments.
  defp graph do
    {:ok, graph} = Graph.new(~w(a a c f), ~w(c g d d), [10, 4, 15, 3], ~w(a c d f g), 0)
    graph
  end

  defp layout(align, opts \\ []) do
    {:ok, sankey} =
      Sankey.new([size: {400, 300}, node_width: 20, node_padding: 10, node_align: align] ++ opts)

    Sankey.compute(sankey, graph())
  end

  defp render do
    for align <- Sankey.alignments(), sankey = layout(align) do
      Enum.map(sankey.nodes, fn n ->
        "#{align} node #{n.id} d#{n.depth} h#{n.height} L#{n.layer} " <>
          "#{fmt(n.x0)} #{fmt(n.x1)} #{fmt(n.y0)} #{fmt(n.y1)}\n"
      end) ++
        Enum.map(sankey.links, fn l ->
          "#{align} link #{l.source}->#{l.target} #{fmt(l.width)} #{fmt(l.y0)} #{fmt(l.y1)}\n"
        end)
    end
  end

  defp fmt(x) when is_float(x), do: :erlang.float_to_binary(x, decimals: 9)
  defp fmt(x) when is_integer(x), do: fmt(x * 1.0)

  defp columns(sankey), do: Map.new(sankey.nodes, &{&1.id, &1.layer})

  # layouts-sankey-golden
  @tag verifies: ["spec/08-draw-layouts.md#layouts-sankey-golden"]
  test "a five-node graph under every alignment matches visualize's sankey golden; link widths tile each node exactly; a cyclic graph terminates with its nodes at depth n and cyclic? true; link_sort is applied once and kept",
    do: layouts_sankey_golden()

  defp layouts_sankey_golden do
    Golden.assert("layouts/sankey.txt", render())

    assert columns(layout(:left)) == %{"a" => 0, "c" => 1, "d" => 2, "f" => 0, "g" => 1}
    assert columns(layout(:right)) == %{"a" => 0, "c" => 1, "d" => 2, "f" => 1, "g" => 2}
    assert columns(layout(:center)) == %{"a" => 0, "c" => 1, "d" => 2, "f" => 1, "g" => 1}
    assert columns(layout("justify")) == %{"a" => 0, "c" => 1, "d" => 2, "f" => 0, "g" => 2}

    # One scale: a link's width is its value share, and the links leaving a node and those
    # entering it tile its height exactly, top to bottom, in the settled order.
    sankey = layout(:justify)
    ky = Enum.find(sankey.links, &(&1.source == "c")).width / 15

    for link <- sankey.links, do: assert_in_delta(link.width, link.value * ky, 1.0e-9)

    # Each side's links are stacked from the node's top without gaps; the side carrying
    # the node's value covers its height exactly.
    for node <- sankey.nodes,
        {links, top} <- [{node.source_links, :y0}, {node.target_links, :y1}],
        links != [] do
      ends = Enum.map(links, &Enum.at(sankey.links, &1))
      tops = Enum.map(ends, &Map.fetch!(&1, top))
      bottoms = Enum.map(ends, &(Map.fetch!(&1, top) + &1.width))
      assert_in_delta hd(tops), node.y0, 1.0e-9
      for {b, t} <- Enum.zip(bottoms, tl(tops)), do: assert_in_delta(b, t, 1.0e-9)
      assert_in_delta node.y1 - node.y0, node.value * ky, 1.0e-9

      if Enum.sum(Enum.map(ends, & &1.value)) == node.value,
        do: assert_in_delta(List.last(bottoms), node.y1, 1.0e-9)
    end

    # A cycle terminates: the walk stops after n rounds, so its nodes sit at depth n.
    {:ok, cycle} = Graph.new([1, 2], [2, 1], [1, 1], nil, 0)
    {:ok, default} = Sankey.new()
    cyclic = Sankey.compute(default, cycle)
    assert Enum.map(cyclic.nodes, & &1.depth) == [2, 2]
    assert Enum.map(cyclic.nodes, & &1.layer) == [2, 2]
    assert Sankey.cyclic?(cyclic)
    refute Sankey.cyclic?(sankey)

    # link_sort orders every node's links once and keeps them; otherwise the neighbor order.
    sorted = layout(:justify, link_sort: fn x, y -> x.value < y.value end)
    a = Enum.find(sorted.nodes, &(&1.id == "a"))
    assert Enum.map(a.source_links, &Enum.at(sorted.links, &1).target) == ["g", "c"]
    a = Enum.find(sankey.nodes, &(&1.id == "a"))
    assert Enum.map(a.source_links, &Enum.at(sankey.links, &1).target) == ["c", "g"]

    # Depth is the longest path from a source, whatever the input order.
    {:ok, chain} = Graph.new([1, 1, 2], [3, 2, 3], [1, 1, 1], [3, 1, 2], 0)
    laid = Sankey.compute(default, chain)
    assert Map.new(laid.nodes, &{&1.id, &1.depth}) == %{1 => 0, 2 => 1, 3 => 2}
    assert Map.new(laid.nodes, &{&1.id, &1.height}) == %{1 => 2, 2 => 1, 3 => 0}

    {:ok, empty} = Graph.new([], [], nil, nil, 0)
    assert %Sankey{nodes: [], links: []} = Sankey.compute(default, empty)

    assert Sankey.new(node_align: "middle") ==
             {:error, [{[:node_align], {:unknown, :node_align, "middle"}}]}
  end

  # layouts-sankey-paths-rule
  @tag verifies: ["spec/08-draw-layouts.md#layouts-sankey-paths-rule"]
  test "the link path is the two cubics and two verticals of the ribbon, node and link columns follow node and input order with their rows",
    do: layouts_sankey_paths_rule()

  defp layouts_sankey_paths_rule do
    sankey = layout(:left)

    for link <- sankey.links do
      x0 = link.source_node.x1
      x1 = link.target_node.x0
      xi = (x0 + x1) / 2
      %{y0: y0, y1: y1, width: w} = link

      assert Sankey.link_path(link).commands == [
               {:M, x0, y0},
               {:C, xi, y0, xi, y1, x1, y1},
               {:L, x1, y1 + w},
               {:C, xi, y1 + w, xi, y0 + w, x0, y0 + w},
               :Z
             ]
    end

    nodes = Sankey.columns(sankey, :nodes)
    assert nodes["id"] == ~w(a c d f g)
    assert nodes["row"] == [0, 1, 2, 3, 4]
    assert nodes["index"] == [0, 1, 2, 3, 4]
    assert nodes["y0"] == Enum.map(sankey.nodes, & &1.y0)

    links = Sankey.columns(sankey, "links")
    assert links["row"] == [0, 1, 2, 3]
    assert {links["source"], links["target"]} == {~w(a a c f), ~w(c g d d)}
    assert links["x0"] == Enum.map(sankey.links, & &1.source_node.x1)
    assert links["x1"] == Enum.map(sankey.links, & &1.target_node.x0)
    assert links["path"] == Enum.map(sankey.links, &Sankey.link_path/1)

    assert Enum.map(Sankey.nodes_by_layer(sankey), fn layer -> Enum.map(layer, & &1.id) end) ==
             [~w(a f), ~w(c g), ~w(d)]

    assert Sankey.columns(sankey, :ribbons) ==
             {:error, [{[:output], {:unknown, :output, :ribbons}}]}
  end
end
