defmodule Macaw.Draw.Layout.GraphTest do
  # A network from a links slot and an optional nodes slot (spec/08 §1.3).
  use ExUnit.Case, async: true

  alias Macaw.Draw.Layout.Graph

  doctest Graph

  # layouts-graph-from-slots
  @tag verifies: ["spec/08-draw-layouts.md#layouts-graph-from-slots"]
  test "without a nodes slot the nodes are the distinct ids in order of first appearance over sources then targets; with one they are its ids in its order with their rows and an unmentioned id isolated; a duplicate node id, an unknown endpoint and a non-numeric value are faults at their paths",
    do: layouts_graph_from_slots()

  defp layouts_graph_from_slots do
    {:ok, graph} = Graph.new(["c", "a", "c"], ["a", "b", "d"], nil, nil, 1)
    assert graph.ids == ["c", "a", "b", "d"]
    assert graph.index == %{"c" => 0, "a" => 1, "b" => 2, "d" => 3}
    assert graph.links == [{0, 1, 1}, {1, 2, 1}, {0, 3, 1}]
    assert graph.node_rows == nil
    assert graph.link_rows == [0, 1, 2]

    {:ok, valued} = Graph.new(["a", "b"], ["b", "a"], [2.5, nil], nil, 0)
    assert valued.links == [{0, 1, 2.5}, {1, 0, 0}]

    {:ok, with_nodes} = Graph.new(["a"], ["b"], [3], ["z", "b", "a"], 0)
    assert with_nodes.ids == ["z", "b", "a"]
    assert with_nodes.node_rows == [0, 1, 2]
    assert with_nodes.links == [{2, 1, 3}]

    assert Graph.new(["a"], ["b"], nil, ["a", "b", "a"], 1) ==
             {:error, [{[:nodes, 2], {:duplicate, "a"}}]}

    assert Graph.new(["a", "x"], ["y", "a"], [1, "two"], ["a"], 1) ==
             {:error,
              [
                {[:links, 0, :target], {:unknown_node, "y"}},
                {[:links, 1, :source], {:unknown_node, "x"}},
                {[:links, 1, :value], {:type, :number}}
              ]}

    assert Graph.new(["a"], [], nil, nil, 1) == {:error, [{[:targets], {:length, 1}}]}
    assert Graph.new(["a"], ["b"], [], nil, 1) == {:error, [{[:values], {:length, 1}}]}
    assert {:ok, %Graph{ids: [], links: []}} = Graph.new([], [], nil, nil, 1)
  end
end
