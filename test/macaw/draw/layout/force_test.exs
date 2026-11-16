defmodule Macaw.Draw.Layout.ForceTest do
  # The force simulation as a pure value and its seven forces (spec/08 §9), adapted from
  # visualize's test/visualize/layout/force/forces_test.exs; its simulation_test.exs is
  # about the GenServer's timer and subscribers, which are not carried over (spec/08 §17).
  # test/support/golden/layouts/force.txt was recorded from visualize's own
  # Visualize.Layout.Force.run/1 (main) over a six-node graph, every option at its default.
  use ExUnit.Case, async: true

  alias Macaw.Draw.Layout.{Force, Graph}
  alias Macaw.Draw.Layout.Force.Forces

  doctest Force

  defp node(id, x, y), do: %{id: id, x: x, y: y, vx: 0, vy: 0, fx: nil, fy: nil}

  defp graph do
    pairs = [{"a", "b"}, {"a", "c"}, {"b", "c"}, {"c", "d"}, {"d", "e"}, {"e", "f"}, {"f", "d"}]
    {sources, targets} = Enum.unzip(pairs)
    {:ok, graph} = Graph.new(sources, targets, nil, ~w(a b c d e f), 1)
    graph
  end

  defp sim!(opts) do
    {:ok, sim} = Force.new(opts)
    sim
  end

  defp apply!(type, nodes, links, alpha, opts) do
    result = Forces.apply(type, nodes, links, alpha, opts)
    assert is_list(result), inspect(result)
    result
  end

  # layouts-force-forces-rule
  @tag verifies: ["spec/08-draw-layouts.md#layouts-force-forces-rule"]
  test "each force moves velocities or positions exactly as its row says on fixed fixtures; collision is order-independent with zero net momentum; an unknown force type or option is a fault from new/1",
    do: layouts_force_forces_rule()

  defp layouts_force_forces_rule do
    two = [node(:a, 0, 0), node(:b, 6, 8)]

    # center: positions, not velocities, translated by the mean's offset times strength.
    [a, b] = apply!(:center, two, [], 0.5, x: 10, y: 0, strength: 0.5)
    assert {a.x, a.y, b.x, b.y} == {3.5, -2.0, 9.5, 6.0}
    assert {a.vx, a.vy} == {0, 0}

    # many_body: v += (other − node) · strength · alpha / d², d = 10.
    [a, b] = apply!(:many_body, two, [], 0.5, strength: -30)
    assert_in_delta a.vx, 6 * -30 * 0.5 / 100, 1.0e-12
    assert_in_delta b.vy, -8 * -30 * 0.5 / 100, 1.0e-12
    assert apply!(:many_body, two, [], 0.5, distance_max: 10) == two
    [near, _] = apply!(:many_body, [node(:a, 0, 0), node(:b, 0.5, 0)], [], 1, distance_min: 1)
    assert_in_delta near.vx, 0.5 * -30 / 1, 1.0e-12

    # link: k = (d − distance) / d · alpha · strength over pos + vel, d = 10.
    [a, b] = apply!(:link, two, [%{source: 0, target: 1}], 0.5, distance: 5)
    k = (10 - 5) / 10 * 0.5
    assert_in_delta a.vx, 6 * k, 1.0e-12
    assert_in_delta b.vy, -8 * k, 1.0e-12
    [a, _b] = apply!(:link, two, [%{source: 0, target: 1, distance: 10}], 0.5, distance: 5)
    assert a.vx == 0.0

    # x, y and radial pull toward their targets.
    [a, b] = apply!(:x, two, [], 0.5, x: 2, strength: 0.1)
    assert_in_delta a.vx, 2 * 0.1 * 0.5, 1.0e-12
    assert_in_delta b.vx, -4 * 0.1 * 0.5, 1.0e-12
    [a, _b] = apply!(:y, two, [], 0.5, y: fn n -> if n.id == :a, do: 4, else: 0 end)
    assert_in_delta a.vy, 4 * 0.1 * 0.5, 1.0e-12
    [_a, b] = apply!(:radial, two, [], 1, radius: 20, strength: 0.1)
    assert_in_delta b.vx, 6 * (20 - 10) / 10 * 0.1, 1.0e-12

    # collision: two overlapping nodes receive equal and opposite velocities, each half of
    # (r − d) / d · strength · alpha along the axis.
    [a, b] = apply!(:collision, [node(:a, 0, 0), node(:b, 6, 0)], [], 1, radius: 5)
    assert_in_delta a.vx, -b.vx, 1.0e-12
    assert_in_delta b.vx, 6 * (10 - 6) / 6 * 0.5, 1.0e-12
    assert a.vy == 0 and b.vy == 0

    nodes = [node(:a, 0, 0), node(:b, 4, 1), node(:c, 1, 5)]
    pushed = apply!(:collision, nodes, [], 0.7, radius: 4, strength: 0.8)
    assert_in_delta Enum.reduce(pushed, 0, &(&1.vx + &2)), 0, 1.0e-12
    assert_in_delta Enum.reduce(pushed, 0, &(&1.vy + &2)), 0, 1.0e-12
    reversed = apply!(:collision, Enum.reverse(nodes), [], 0.7, radius: 4, strength: 0.8)
    assert Enum.sort_by(reversed, & &1.id) == Enum.sort_by(pushed, & &1.id)

    assert apply!(:collision, [node(:a, 0, 0), node(:b, 30, 0)], [], 1, radius: 5) == [
             node(:a, 0, 0),
             node(:b, 30, 0)
           ]

    assert Force.new(forces: [{:gravity, []}, {:link, [distance: "far", wat: 1]}]) ==
             {:error,
              [
                {[:forces, 0], {:unknown, :force, :gravity}},
                {[:forces, 1, :distance], {:type, :number}},
                {[:forces, 1, :wat], :unknown_key}
              ]}

    assert Forces.apply(:gravity, two, [], 1, []) ==
             {:error, [{[], {:unknown, :force, :gravity}}]}

    assert Forces.apply(:link, two, [%{source: 0, target: 5}], 1, []) ==
             {:error, [{[2, 0], {:type, :link}}]}

    assert Forces.types() == [:center, :many_body, :link, :collision, :x, :y, :radial]
  end

  # layouts-force-value-rule
  @tag verifies: [
         "spec/08-draw-layouts.md#layouts-force-value-rule",
         "spec/08-draw-layouts.md#layouts-force-nodes"
       ]
  test "new then run with defaults matches visualize's cold run node for node; step(sim, 0) is identity; step is deterministic; alpha and its target clamp to [0, 1]; running? follows alpha and the target; pin and unpin an unknown id answer an error",
    do: layouts_force_value_rule()

  defp layouts_force_value_rule do
    cold = Force.run(sim!(nodes: graph()))

    recorded =
      "test/support/golden/layouts/force.txt"
      |> File.read!()
      |> String.split("\n", trim: true)
      |> Enum.map(fn line ->
        ["cold", id | numbers] = String.split(line, " ")
        {id, Enum.map(numbers, &String.to_float/1)}
      end)

    for {node, {id, [x, y, vx, vy]}} <- Enum.zip(Force.nodes(cold), recorded) do
      assert node.id == id

      for {mine, theirs} <- [{node.x, x}, {node.y, y}, {node.vx, vx}, {node.vy, vy}] do
        assert_in_delta mine, theirs, 1.0e-9
      end
    end

    sim = sim!(nodes: graph())
    assert Force.step(sim, 0) == sim
    assert Force.step(sim, 5) == Force.step(sim, 5)
    assert Force.step(Force.step(sim, 2), 3) == Force.step(sim, 5)

    assert Force.reheat(sim, 1.7).alpha == 1
    assert Force.reheat(sim, -2).alpha == 0
    assert Force.target(sim, 3).alpha_target == 1
    assert Force.target(sim, -1).alpha_target == 0

    assert Force.running?(sim)
    cooled = Force.reheat(sim, 0.0001)
    refute Force.running?(cooled)
    assert Force.tick_interval(sim) == 16
    assert Force.tick_interval(cooled) == nil
    held = Force.target(cooled, 0.3)
    assert Force.running?(held)
    assert Force.step(held, 50).alpha > held.alpha_min
    assert Force.run(cooled) == cooled

    assert Force.pin(sim, "zz", 1, 2) == {:error, {:unknown_node, "zz"}}
    assert Force.unpin(sim, "zz") == {:error, {:unknown_node, "zz"}}
    {:ok, pinned} = Force.pin(sim, "c", 5, 6)
    stepped = Force.step(pinned, 4)
    assert %{x: 5, y: 6, vx: 0, vy: 0} = Enum.at(Force.nodes(stepped), 2)
    {:ok, free} = Force.unpin(stepped, "c")
    refute Enum.at(Force.nodes(Force.step(free, 1)), 2).x == 5
  end

  # layouts-force-warm-rule
  @tag verifies: ["spec/08-draw-layouts.md#layouts-force-warm-rule"]
  test "warm keeps known nodes' motion, seeds unknown seeded nodes, places other new nodes about their laid-out neighbors offset by their spiral, forgets gone nodes, reheats to alpha with d3's decay, and is cold when nothing is known; two layers over one graph share one simulation",
    do: layouts_force_warm_rule()

  defp layouts_force_warm_rule do
    previous = Force.step(sim!(nodes: graph()), 30)
    by_id = Map.new(Force.nodes(previous), &{&1.id, &1})

    # a goes; g joins linked to b; h joins seeded; i joins with no links.
    {:ok, changed} =
      Graph.new(~w(b c d e f b), ~w(c d e f d g), nil, ~w(b c d e f g h i), 1)

    {:ok, warm} =
      Force.warm(previous, changed, seeds: %{"h" => {7, 8}, "b" => {0, 0}}, alpha: 0.4)

    nodes = Map.new(Force.nodes(warm), &{&1.id, &1})

    refute Map.has_key?(nodes, "a")
    assert Map.take(nodes["b"], [:x, :y, :vx, :vy]) == Map.take(by_id["b"], [:x, :y, :vx, :vy])
    assert {nodes["h"].x, nodes["h"].y} == {7, 8}

    spiral = fn i ->
      r = :math.sqrt(0.5 + i) * 10
      a = i * :math.pi() * (3 - :math.sqrt(5))
      {r * :math.cos(a), r * :math.sin(a)}
    end

    {gx, gy} = spiral.(5)
    assert {nodes["g"].x, nodes["g"].y} == {by_id["b"].x + gx, by_id["b"].y + gy}

    laid = Enum.map(~w(b c d e f), &by_id[&1])
    {ix, iy} = spiral.(7)
    mx = Enum.sum(Enum.map(laid, & &1.x)) / 5
    my = Enum.sum(Enum.map(laid, & &1.y)) / 5
    assert_in_delta nodes["i"].x, mx + ix, 1.0e-9
    assert_in_delta nodes["i"].y, my + iy, 1.0e-9

    assert warm.alpha == 0.4
    assert warm.alpha_decay == 1 - :math.pow(0.001, 1 / 300)
    assert warm.node_rows == Enum.to_list(0..7)

    # Nothing known: cold, as new/1 builds it at alpha 1, seeds honored.
    {:ok, strangers} = Graph.new(["x"], ["y"], nil, nil, 1)
    {:ok, cold} = Force.warm(previous, strangers, seeds: %{"y" => {3, 4}})
    {:ok, fresh} = Force.new(nodes: [%{id: "x"}, %{id: "y", x: 3, y: 4}], links: [{0, 1}])
    assert %{cold | link_rows: [], node_rows: nil} == %{fresh | link_rows: []}
    assert cold.alpha == 1.0

    # Equal previous values, graphs and options give equal simulations, so two layers over
    # one graph share one (the Frame keys it by the slots read and the options).
    assert Force.warm(previous, changed, alpha: 0.4) == Force.warm(previous, changed, alpha: 0.4)

    assert Force.warm(previous, changed, seeds: %{"h" => :x}) ==
             {:error, [{[:seeds, "h"], {:type, :point}}]}
  end

  # layouts-force-rescale
  @tag verifies: ["spec/08-draw-layouts.md#layouts-force-rescale"]
  test "rescale maps positions and velocities by the size ratio, moves the center force, and leaves alpha unchanged",
    do: layouts_force_rescale()

  defp layouts_force_rescale do
    sim = sim!(nodes: graph(), forces: [{:center, x: 200, y: 100}, {:link, []}]) |> Force.step(3)
    {:ok, sim} = Force.pin(sim, "a", 10, 20)
    scaled = Force.rescale(sim, {400, 200}, {800, 100})

    for {before, now} <- Enum.zip(Force.nodes(sim), Force.nodes(scaled)) do
      assert now.x == before.x * 2
      assert now.vx == before.vx * 2
      assert now.y == before.y * 0.5
      assert now.vy == before.vy * 0.5
    end

    assert {hd(Force.nodes(scaled)).fx, hd(Force.nodes(scaled)).fy} == {20.0, 10.0}
    assert [{:center, %{x: 400.0, y: 50.0}}, {:link, _}] = scaled.forces
    assert scaled.alpha == sim.alpha
  end

  test "columns answer node and link rows, links as straight lines" do
    sim = Force.step(sim!(nodes: graph()), 2)
    nodes = Force.columns(sim, :nodes)
    assert nodes["id"] == ~w(a b c d e f)
    assert nodes["row"] == [0, 1, 2, 3, 4, 5]
    links = Force.columns(sim, "links")
    assert links["row"] == Enum.to_list(0..6)
    assert {hd(links["source"]), hd(links["target"])} == {"a", "b"}
    [a, b | _] = Force.nodes(sim)
    assert hd(links["path"]).commands == [{:M, a.x, a.y}, {:L, b.x, b.y}]
    assert Force.columns(sim, :edges) == {:error, [{[:output], {:unknown, :output, :edges}}]}

    assert Force.new(nodes: [%{id: 1}], links: [{0, 3}]) ==
             {:error, [{[:links, 0, :target], {:unknown_node, 3}}]}
  end
end
