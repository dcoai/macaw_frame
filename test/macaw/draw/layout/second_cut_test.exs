defmodule Macaw.Draw.Layout.SecondCutTest do
  # The second cut's diagram layouts (spec/08 §11–§15): the layered DAG, sequence lanes,
  # swimlanes, the Gantt time grid and the radial tree. Each test is named by its hint's
  # slug, as the planned relations of macaw_frame#14 name them.
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Macaw.Draw.Layout.{Gantt, Graph, Hierarchy, Layered, Links, Radial, Sequence, Swimlanes}
  alias Macaw.Draw.Scale.{Linear, Time}

  doctest Layered
  doctest Swimlanes
  doctest Sequence
  doctest Gantt
  doctest Radial

  @eps 1.0e-6

  defp graph(sources, targets, nodes \\ nil) do
    {:ok, graph} = Graph.new(sources, targets, nil, nodes, 1)
    graph
  end

  defp layered(graph, opts \\ [], edge_opts \\ [], size \\ {40, 20}) do
    {:ok, layered} = Layered.new(opts)
    n = length(graph.ids)
    {:ok, result} = Layered.generate(layered, graph, List.duplicate(size, n), edge_opts)
    result
  end

  defp node(result, id), do: Enum.find(result.nodes, &(&1.id == id))
  defp ranks(result), do: Map.new(result.nodes, &{&1.id, &1.rank})

  # Σ weight · span over the proper edges, the cost network simplex minimizes.
  defp cost(result) do
    for e <- result.edges, e.source != e.target, reduce: 0 do
      acc -> acc + abs(node(result, e.target).rank - node(result, e.source).rank)
    end
  end

  # Random graphs over up to eight nodes, cycles, self-loops and parallels included.
  defp graphs do
    gen all(
          n <- StreamData.integer(2..8),
          pairs <-
            StreamData.list_of(
              StreamData.tuple({StreamData.integer(0..(n - 1)), StreamData.integer(0..(n - 1))}),
              min_length: 1,
              max_length: 14
            )
        ) do
      {sources, targets} = Enum.unzip(pairs)
      graph(sources, targets, Enum.to_list(0..(n - 1)))
    end
  end

  defp on_box?({x, y}, n) do
    {x0, x1, y0, y1} =
      {n.x - n.width / 2, n.x + n.width / 2, n.y - n.height / 2, n.y + n.height / 2}

    inside = x >= x0 - @eps and x <= x1 + @eps and y >= y0 - @eps and y <= y1 + @eps

    inside and
      (abs(x - x0) < @eps or abs(x - x1) < @eps or abs(y - y0) < @eps or abs(y - y1) < @eps)
  end

  # -- §11 the layered DAG ------------------------------------------------------------------

  # layouts-layered-normalize-rule
  @tag verifies: ["spec/08-draw-layouts.md#layouts-layered-normalize-rule"]
  test "layouts-layered-normalize-rule", do: layouts_layered_normalize_rule()

  defp layouts_layered_normalize_rule do
    # a → b, b → c, c → a closes a cycle; a second a → b is parallel; b → b a self-loop.
    g = graph(~w(a b c a b), ~w(b c a b b))
    r = layered(g, [routing: :polyline], min_lengths: [1, 1, 1, 3, 1])

    # The depth-first search from a, out-edges in edge order, reverses exactly c → a.
    assert Enum.map(r.edges, & &1.reversed) == [false, false, true, false, false]

    # Parallel edges merge for ranking at the greatest min length; the self-loop takes no
    # part, so the ranks are those of the graph without it.
    assert ranks(r) == %{"a" => 0, "b" => 3, "c" => 4}
    without = layered(graph(~w(a b c a), ~w(b c a b)), [], min_lengths: [1, 1, 1, 3])
    assert ranks(without) == ranks(r)

    # A reversed edge is drawn in its own direction: from c's box to a's.
    [reversed] = Enum.filter(r.edges, & &1.reversed)
    assert on_box?(hd(reversed.points), node(r, "c"))
    assert on_box?(List.last(reversed.points), node(r, "a"))

    # The self-loop is routed last, on b's trailing side.
    loop = Enum.at(r.edges, 4)
    b = node(r, "b")
    assert Enum.all?(loop.points, fn {x, _} -> x >= b.x + b.width / 2 - @eps end)

    # The set reversed is a function of node and edge order: from c first, b → c closes it.
    from_c = layered(graph(~w(a b c), ~w(b c a), ~w(c a b)))
    assert Enum.map(from_c.edges, & &1.reversed) == [false, true, false]

    # A label doubles every min length and halves rank_sep; it sits on its middle dummy.
    labeled =
      layered(
        graph(~w(a), ~w(b)),
        [rank_sep: 40, routing: :polyline],
        [labels: [{6, 4}]],
        {10, 10}
      )

    assert ranks(labeled) == %{"a" => 0, "b" => 2}
    [edge] = labeled.edges
    # Bands: a (10 thick), 20, the label dummy (4), 20, b.
    assert node(labeled, "a").y == 5.0
    assert node(labeled, "b").y == 10 + 20 + 4 + 20 + 5.0
    assert elem(edge.label, 1) == 10 + 20 + 2.0
  end

  # layouts-layered-rank-rule
  @tag verifies: ["spec/08-draw-layouts.md#layouts-layered-rank-rule"]
  test "layouts-layered-rank-rule", do: layouts_layered_rank_rule()

  defp layouts_layered_rank_rule do
    # Every edge spans at least its min length, and network simplex never costs more than
    # the longest path.
    check all(
            g <- graphs(),
            lengths <- StreamData.list_of(StreamData.integer(1..3), length: length(g.links))
          ) do
      simplex = layered(g, [], min_lengths: lengths)
      longest = layered(g, [ranker: :longest_path], min_lengths: lengths)

      for r <- [simplex, longest], {e, m} <- Enum.zip(r.edges, lengths), e.source != e.target do
        span = node(r, e.target).rank - node(r, e.source).rank
        span = if e.reversed, do: -span, else: span
        assert span >= m
      end

      assert weighted(simplex, lengths) <= weighted(longest, lengths)
      refute simplex.bounded
    end

    # Known optima: d floats down to rank 1 beside b (cost 3, the longest path's 4).
    chain = graph(~w(a b d), ~w(b c c))
    assert ranks(layered(chain)) == %{"a" => 0, "b" => 1, "c" => 2, "d" => 1}
    assert ranks(layered(chain, ranker: :longest_path))["d"] == 0
    assert cost(layered(chain)) == 3
    assert cost(layered(chain, ranker: "longest_path")) == 4

    # y → x → d beside a → b → c → d: the longest path costs 6, the optimum 5.
    long = graph(~w(a b c x y), ~w(b c d d x))
    assert cost(layered(long, ranker: :longest_path)) == 6
    assert cost(layered(long)) == 5

    # A tie keeps the order's choice: x may sit at rank 1 or 2 between a and z at equal
    # cost; the longest-path start keeps it at 1, the same on every run.
    tie = graph(~w(a p q a x), ~w(p q z x z))
    assert ranks(layered(tie))["x"] == 1
    assert layered(tie) == layered(tie)

    # A pivot bound keeps a feasible ranking and says so: this weighted graph needs two
    # pivots from its tight tree.
    {:ok, pivoting} =
      Graph.new(
        [1, 1, 0, 2, 3, 1, 3, 0],
        [5, 2, 4, 4, 5, 6, 6, 6],
        [1, 4, 2, 1, 3, 3, 3, 1],
        Enum.to_list(0..6),
        1
      )

    lengths = [1, 1, 3, 1, 2, 2, 1, 3]
    bounded = layered(pivoting, [simplex_pivots: 1], min_lengths: lengths)
    free = layered(pivoting, [], min_lengths: lengths)
    assert bounded.bounded and not free.bounded

    for {e, m} <- Enum.zip(bounded.edges, lengths),
        do: assert(node(bounded, e.target).rank - node(bounded, e.source).rank >= m)

    assert weighted_by_value(free, pivoting, lengths) <=
             weighted_by_value(bounded, pivoting, lengths)

    # Components sit side by side in the order of their first node, each from rank 0.
    parts = layered(graph(~w(a c), ~w(b d), ~w(c d a b)), node_sep: 20)
    assert ranks(parts) == %{"a" => 0, "b" => 1, "c" => 0, "d" => 1}
    right_of_c = max(node(parts, "c").x, node(parts, "d").x) + 20
    left_of_a = min(node(parts, "a").x, node(parts, "b").x) - 20
    assert right_of_c + 20 <= left_of_a + 20 + @eps
  end

  defp weighted_by_value(r, graph, lengths) do
    for {{e, _m}, {_s, _t, w}} <- Enum.zip(Enum.zip(r.edges, lengths), graph.links), reduce: 0 do
      acc -> acc + w * abs(node(r, e.target).rank - node(r, e.source).rank)
    end
  end

  defp weighted(r, lengths) do
    for {e, _m} <- Enum.zip(r.edges, lengths), e.source != e.target, reduce: 0 do
      acc -> acc + abs(node(r, e.target).rank - node(r, e.source).rank)
    end
  end

  # layouts-layered-order-rule
  @tag verifies: ["spec/08-draw-layouts.md#layouts-layered-order-rule"]
  test "layouts-layered-order-rule", do: layouts_layered_order_rule()

  defp layouts_layered_order_rule do
    # A long edge becomes a dummy per rank it crosses.
    long = layered(graph(~w(a b c a), ~w(b c d d)), routing: :polyline)
    a_to_d = List.last(long.edges)
    assert length(a_to_d.points) == 2 + 2

    for {{_x, y}, rank} <- Enum.zip(Enum.slice(a_to_d.points, 1..2), [1, 2]) do
      assert Enum.any?(long.nodes, &(&1.rank == rank and abs(&1.y - y) < @eps))
    end

    # Graphs with a crossing-free drawing get one, whatever the input order: a binary tree
    # given leaves first and a ladder.
    tree =
      graph(
        ~w(c c b b a a d e f g),
        ~w(f g d e b c h i j k),
        ~w(k j i h g f e d c b a)
      )

    ladder = graph(~w(a1 a2 a3 b1 b2 a1 b2), ~w(a2 a3 a4 b2 b3 b2 a3))

    for g <- [tree, ladder] do
      r = layered(g, routing: :polyline)
      assert r.crossings == 0
      assert geometric_crossings(r) == 0
    end

    # The kept order is the best seen, so more sweeps never cost crossings, and the count
    # it reports is the drawing's.
    check all(g <- graphs(), max_runs: 40) do
      counts =
        for passes <- 1..6, do: layered(g, crossing_passes: passes, routing: :polyline).crossings

      assert counts == Enum.sort(counts, :desc)
    end

    dense = graph(~w(a a a b b c c d), ~w(e f g e g f h h))
    r = layered(dense, routing: :polyline)
    assert r.crossings == geometric_crossings(r)

    # The same on every run, and independent of how the ids sort in a map: the graph
    # with integer ids and with string ids draws the same.
    big_sources = for i <- 0..39, do: rem(i * 7, 40)
    big_targets = for i <- 0..39, do: rem(i * 7 + 13, 40)
    ints = layered(graph(big_sources, big_targets))
    strings = layered(graph(Enum.map(big_sources, &"n#{&1}"), Enum.map(big_targets, &"n#{&1}")))
    assert ints == layered(graph(big_sources, big_targets))

    assert Enum.map(ints.nodes, &{&1.x, &1.y}) == Enum.map(strings.nodes, &{&1.x, &1.y})
    assert Enum.map(ints.edges, & &1.points) == Enum.map(strings.edges, & &1.points)
  end

  # Crossings counted from the drawing: each edge's x at every rank it passes (its nodes'
  # centers, its dummies' points), segments between the same two ranks compared pairwise.
  defp geometric_crossings(r) do
    segments =
      for e <- r.edges, e.source != e.target do
        s = node(r, e.source)
        t = node(r, e.target)
        {s, t} = if s.rank > t.rank, do: {t, s}, else: {s, t}
        inner = e.points |> Enum.slice(1..-2//1) |> Enum.map(&elem(&1, 0))
        inner = if e.reversed, do: Enum.reverse(inner), else: inner
        xs = [s.x | inner] ++ [t.x]
        Enum.zip([Enum.to_list(s.rank..(t.rank - 1)//1), xs, tl(xs)])
      end
      |> List.flatten()

    pairs =
      for {r1, a1, b1} = p <- segments,
          {r2, a2, b2} = q <- segments,
          p < q,
          r1 == r2,
          do: {a1, b1, a2, b2}

    Enum.count(pairs, fn {a1, b1, a2, b2} -> (a1 - a2) * (b1 - b2) < -@eps end)
  end

  # layouts-layered-coordinates-rule
  @tag verifies: ["spec/08-draw-layouts.md#layouts-layered-coordinates-rule"]
  test "layouts-layered-coordinates-rule", do: layouts_layered_coordinates_rule()

  defp layouts_layered_coordinates_rule do
    # No two nodes of a rank overlap or come closer than node_sep.
    check all(g <- graphs(), sep <- StreamData.integer(0..30)) do
      r = layered(g, node_sep: sep)

      for {_rank, nodes} <- Enum.group_by(r.nodes, & &1.rank),
          [a, b] <- nodes |> Enum.sort_by(& &1.x) |> Enum.chunk_every(2, 1, :discard) do
        assert b.x - b.width / 2 - (a.x + a.width / 2) >= sep - @eps
      end
    end

    # Balanced takes the average of the two median candidates: a over b and c sits at b
    # under :ul and :dl, at c under :ur and :dr, and midway when balanced.
    fork = graph(~w(a a), ~w(b c))
    balanced = layered(fork)
    assert node(balanced, "a").x == (node(balanced, "b").x + node(balanced, "c").x) / 2

    for {align, under} <- [ul: "b", dl: "b", ur: "c", dr: "c"] do
      r = layered(fork, align: align)
      assert node(r, "a").x == node(r, under).x
    end

    # Ranks are rank_sep apart by their tallest node; a node sits at its band's center,
    # start or end.
    {:ok, l} = Layered.new(rank_sep: 30)
    g = graph(~w(a c), ~w(b b))
    sizes = [{10, 10}, {10, 20}, {10, 30}]

    for {align, ay} <- [center: 10.0, start: 5.0, end: 15.0] do
      {:ok, r} = Layered.generate(%{l | rank_align: align}, g, sizes, [])
      assert node(r, "a").y == ay
      assert node(r, "b").y == 20 + 30 + 15.0
    end

    # The drawing starts at the margin and is its extent plus the margin on each side.
    r = layered(graph(~w(a a b), ~w(b c c)), margin: 7, routing: :polyline)
    assert Enum.min(Enum.map(r.nodes, &(&1.x - &1.width / 2))) == 7
    assert Enum.min(Enum.map(r.nodes, &(&1.y - &1.height / 2))) == 7
    assert Enum.max(Enum.map(r.nodes, &(&1.y + &1.height / 2))) + 7 == r.height

    # :lr is the :tb drawing of the turned boxes, swapped; :bt is :tb flipped.
    g = graph(~w(a a b c), ~w(b c d d))
    sizes = [{40, 20}, {30, 10}, {20, 50}, {10, 10}]
    turned = Enum.map(sizes, fn {w, h} -> {h, w} end)
    {:ok, l} = Layered.new(routing: :polyline)
    {:ok, tb} = Layered.generate(l, g, sizes, [])
    {:ok, tb_turned} = Layered.generate(l, g, turned, [])
    {:ok, lr} = Layered.generate(%{l | direction: :lr}, g, sizes, [])
    {:ok, bt} = Layered.generate(%{l | direction: :bt}, g, sizes, [])

    for {a, b} <- Enum.zip(lr.nodes, tb_turned.nodes), do: assert({a.x, a.y} == {b.y, b.x})

    for {a, b} <- Enum.zip(bt.nodes, tb.nodes),
        do: assert(close?(a.x, b.x) and close?(a.y, tb.height - b.y))

    assert {lr.width, lr.height} == {tb_turned.height, tb_turned.width}
  end

  defp close?(a, b), do: abs(a - b) < @eps

  # layouts-layered-routing-rule
  @tag verifies: [
         "spec/08-draw-layouts.md#layouts-layered-routing-rule",
         "spec/08-draw-layouts.md#layouts-layered-routing"
       ]
  test "layouts-layered-routing-rule", do: layouts_layered_routing_rule()

  defp layouts_layered_routing_rule do
    g = graph(~w(a a a b c d e a), ~w(b c d e e e a e))

    for routing <- Layered.routings(), direction <- Layered.directions() do
      r = layered(g, routing: routing, direction: direction)

      for e <- r.edges, e.source != e.target do
        # Every route starts on its source's box and ends on its target's, a reversed
        # edge included (it is drawn source to target).
        assert on_box?(hd(e.points), node(r, e.source)),
               "#{routing} #{direction} #{inspect(e.points)}"

        assert on_box?(List.last(e.points), node(r, e.target))

        # The path runs from the first point to the last.
        [{:M, x0, y0} | _] = e.path.commands
        assert close?(x0, elem(hd(e.points), 0)) and close?(y0, elem(hd(e.points), 1))
        {xe, ye} = path_end(e.path)
        {lx, ly} = List.last(e.points)
        assert close?(xe, lx) and close?(ye, ly)
      end

      assert Enum.any?(r.edges, & &1.reversed)
    end

    # Orthogonal routes have axis-parallel segments only, distinct ports, and never share
    # a track over an overlapping span.
    r = layered(g, routing: :orthogonal)
    proper = Enum.reject(r.edges, &(&1.source == &1.target))

    for e <- proper, [{ax, ay}, {bx, by}] <- Enum.chunk_every(e.points, 2, 1, :discard) do
      assert close?(ax, bx) or close?(ay, by)
    end

    for {_node, starts} <-
          Enum.group_by(
            proper,
            &if(&1.reversed, do: &1.target, else: &1.source),
            &if(&1.reversed, do: List.last(&1.points), else: hd(&1.points))
          ) do
      assert length(Enum.uniq(starts)) == length(starts)
    end

    horizontal =
      for {e, i} <- Enum.with_index(proper),
          [{ax, ay}, {bx, by}] <- Enum.chunk_every(e.points, 2, 1, :discard),
          close?(ay, by) and not close?(ax, bx),
          do: {i, ay, min(ax, bx), max(ax, bx)}

    for {i, y, a0, a1} <- horizontal, {j, y2, b0, b1} <- horizontal, i < j, close?(y, y2) do
      assert a1 < b0 + @eps or b1 < a0 + @eps
    end

    # Spline routes are clamped B-splines through the polyline's ends.
    spline = layered(g, routing: :spline)
    polyline = layered(g, routing: :polyline)

    for {s, p} <- Enum.zip(spline.edges, polyline.edges), s.source != s.target do
      assert s.points == p.points
      assert s.path == Macaw.Draw.Shape.Curve.path(:basis, p.points, [])
    end

    # Labels sit at their dummy, on the route.
    labeled = layered(graph(~w(a b), ~w(b c)), [routing: :polyline], labels: [{30, 12}, nil])
    [with, without] = labeled.edges
    assert with.label in with.points
    assert without.label == nil

    # Columns carry the arrowhead's place and bearing at the target end.
    cols = Layered.columns(r, :edges)

    for {e, i} <- Enum.with_index(r.edges) do
      {x, y} = List.last(e.points)
      assert Enum.at(cols["end_x"], i) == x and Enum.at(cols["end_y"], i) == y
      [{x1, y1}, {x0, y0} | _] = e.points |> Enum.reverse() |> Enum.dedup()
      assert close?(Enum.at(cols["end_angle"], i), :math.atan2(y1 - y0, x1 - x0))
    end

    assert Map.keys(Layered.columns(r, "nodes")) ==
             ~w(id order rank row x x0 x1 y y0 y1)
  end

  defp path_end(path) do
    case List.last(path.commands) do
      {:L, x, y} -> {x, y}
      {:C, _, _, _, _, x, y} -> {x, y}
    end
  end

  # layouts-layered-faults
  @tag verifies: [
         "spec/08-draw-layouts.md#layouts-layered-faults",
         "spec/08-draw-layouts.md#layouts-layered-input"
       ]
  test "layouts-layered-faults", do: layouts_layered_faults()

  defp layouts_layered_faults do
    {:ok, l} = Layered.new()
    g = graph(~w(a b), ~w(b c))

    assert Layered.generate(l, g, [{1, 1}, {-1, 2}, :box],
             min_lengths: [0, 1],
             labels: [nil, {1}]
           ) ==
             {:error,
              [
                {[:labels, 1], {:type, :size}},
                {[:min_lengths, 0], {:type, :positive_integer}},
                {[:sizes, 1], {:type, :size}},
                {[:sizes, 2], {:type, :size}}
              ]}

    assert Layered.generate(l, g, [{1, 1}], labels: [nil]) ==
             {:error, [{[:labels], {:length, 2}}, {[:sizes], {:length, 3}}]}

    assert Layered.generate(l, g, [{1, 1}, {1, 1}, {1, 1}], wat: 1) ==
             {:error, [{[:wat], :unknown_key}]}

    assert Layered.new(routing: "curvy", ranker: :fastest, direction: "up") ==
             {:error,
              [
                {[:direction], {:unknown, :direction, "up"}},
                {[:ranker], {:unknown, :ranker, :fastest}},
                {[:routing], {:unknown, :routing, "curvy"}}
              ]}

    assert Layered.columns(layered(g), :lanes) ==
             {:error, [{[:output], {:unknown, :output, :lanes}}]}

    # An empty graph answers an empty result of size 2 · margin.
    {:ok, empty} = Graph.new([], [], nil, nil, 1)

    assert {:ok, %Layered.Result{nodes: [], edges: [], width: 12, height: 12}} =
             Layered.generate(%{l | margin: 6}, empty, [], [])
  end

  # -- §12 sequence lanes -------------------------------------------------------------------

  defp lanes(ids, width \\ 20, height \\ 20),
    do: Enum.map(ids, &%{id: &1, width: width, height: height})

  defp sequence(participants, events, opts) do
    {:ok, s} = Sequence.new(opts)
    {:ok, r} = Sequence.generate(s, participants, events)
    r
  end

  defp xs(result), do: Enum.map(result.participants, & &1.x)

  # layouts-sequence-across
  @tag verifies: [
         "spec/08-draw-layouts.md#layouts-sequence-across",
         "spec/08-draw-layouts.md#layouts-sequence-input",
         "spec/08-draw-layouts.md#layouts-sequence-lanes"
       ]
  test "layouts-sequence-across", do: layouts_sequence_across()

  defp layouts_sequence_across do
    ps = lanes(~w(a b c))
    opts = [participant_sep: 10, label_pad: 8]

    # The base gaps: (20 + 20) / 2 + 10 = 30 apart, lane 0 at margin + 10.
    assert xs(sequence(ps, [], opts)) == [10.0, 40.0, 70.0]

    # A long label a → c alone widens the gap nearest c, its last spanned gap.
    wide = {:message, %{from: "a", to: "c", label: {200, 10}}}
    assert xs(sequence(ps, [wide], opts)) == [10.0, 40.0, 226.0]

    # Narrowest first: a → b (116) widens a–b before a → c (216) is measured, whatever
    # their event order, and a → c's deficit then goes to b–c.
    narrow = {:message, %{from: "a", to: "b", label: {100, 10}}}
    assert xs(sequence(ps, [wide, narrow], opts)) == [10.0, 126.0, 226.0]
    assert xs(sequence(ps, [narrow, wide], opts)) == [10.0, 126.0, 226.0]

    # A self-message and a note beside a lane widen the gap after it (before, for
    # left_of); a note over two lanes the gaps between them.
    self = {:message, %{from: "b", to: "b", label: {50, 10}}}
    [_a, b, c] = xs(sequence(ps, [self], opts ++ [self_width: 30]))
    assert c - b >= 30 + 50 + 8

    note = {:note, %{right_of: "a", size: {90, 20}}}
    [a, b, _c] = xs(sequence(ps, [note], opts ++ [note_pad: 10]))
    assert b - a >= 90 + 10

    left = {:note, %{left_of: "c", size: {70, 20}}}
    [_a, b, c] = xs(sequence(ps, [left], opts ++ [note_pad: 10]))
    assert c - b >= 70 + 10

    over = {:note, %{over: ["a", "c"], size: {300, 20}}}
    [a, _b, c] = xs(sequence(ps, [over], opts ++ [note_pad: 10]))
    assert c - a + 2 * 10 >= 300

    # Every message's label fits between its lanes, over random events.
    check all(events <- StreamData.list_of(message(~w(a b c)), max_length: 8)) do
      r = sequence(ps, events, opts)
      x = Map.new(r.participants, &{&1.id, &1.x})

      for {:message, m} <- events, m.from != m.to do
        {lw, _} = m.label
        assert abs(x[m.to] - x[m.from]) >= lw + 16 - @eps
      end

      # A pure function of its input.
      assert r == sequence(ps, events, opts)
    end
  end

  defp message(ids) do
    gen all(
          from <- StreamData.member_of(ids),
          to <- StreamData.member_of(ids),
          w <- StreamData.integer(0..120)
        ) do
      {:message, %{from: from, to: to, label: {w, 10}}}
    end
  end

  # layouts-sequence-down
  @tag verifies: [
         "spec/08-draw-layouts.md#layouts-sequence-down",
         "spec/08-draw-layouts.md#layouts-sequence-events"
       ]
  test "layouts-sequence-down", do: layouts_sequence_down()

  defp layouts_sequence_down do
    opts = [
      message_sep: 16,
      label_pad: 8,
      fragment_pad: 10,
      activation_width: 10,
      activation_offset: 5
    ]

    ps = lanes(~w(a b c))

    events = [
      # 0: the arrow under its 10-high label: cursor 20 + 16 = 36, y = 36 + 10 + 8 = 54.
      {:message, %{from: "a", to: "b", label: {20, 10}, activate: :target}},
      # 1: a fragment opens at 70 with its 12-high label: the cursor moves to 92.
      {:open, %{kind: "loop", label: {30, 12}}},
      # 2: a nested activation on b, the arrow at 92 + 8 = 100.
      {:message, %{from: "a", to: "b", activate: :target}},
      # 3: a note's box from 116 to 136.
      {:note, %{over: ["b"], size: {40, 20}}},
      # 4: a section divider at 152, the cursor to 152 + 0 + 10 = 162.
      {:section, nil},
      # 5: a nested fragment opening at 162, the cursor to 172.
      {:open, %{kind: "opt", label: nil}},
      # 6: a reply from b's inner bar, closing it, at 172 + 8 = 180.
      {:message, %{from: "b", to: "a", kind: "reply", deactivate: :source}},
      # 7, 8: the inner fragment closes at 196 + 10, the outer at 206 + 10.
      {:close, nil},
      {:close, nil},
      # 9: a gap of 4.
      {:gap, 4},
      # 10: c is created here, its header centered on the arrow.
      {:create, %{from: "a", to: "c"}},
      # 11: c is destroyed.
      {:destroy, "c"}
    ]

    r = sequence(ps, events, opts)
    [m0, m2, m6, m10] = r.messages
    assert Enum.map(r.messages, & &1.index) == [0, 2, 6, 10]
    assert {m0.y, m2.y, m6.y} == {54, 100, 180}
    [note] = r.notes
    assert {note.y0, note.y1} == {116, 136}
    [outer, inner] = r.fragments
    assert {outer.y0, outer.sections, outer.y1} == {70, [152], 216}
    assert {inner.y0, inner.y1} == {162, 206}

    # Activations nest with their offset, and arrows end at the innermost bar's edge.
    [b, a2] = Enum.sort_by(Enum.filter(r.activations, &(&1.lane == "b")), & &1.depth)
    {xa, xb} = {Enum.at(xs(r), 0), Enum.at(xs(r), 1)}
    assert {b.depth, a2.depth} == {1, 2}
    assert {b.x0, b.x1} == {xb - 5, xb + 5}
    assert {a2.x0, a2.x1} == {xb, xb + 10}
    assert m0.x1 == xb - 5
    assert m2.x1 == xb
    assert {a2.y0, a2.y1} == {100, 180}
    assert m6.x0 == xb and m6.x1 == xa

    # Fragments enclose their events and nest inside their parents.
    assert outer.x0 < inner.x0 and inner.x1 < outer.x1
    assert inner.x0 <= min(m6.x0, m6.x1) and max(m6.x0, m6.x1) <= inner.x1
    assert outer.x0 <= note.x0 and note.x1 <= outer.x1
    assert outer.depth == 1 and inner.depth == 2

    # The columns name each record's event.
    assert Sequence.columns(r, :messages)["row"] == [0, 2, 6, 10]
    assert Sequence.columns(r, :messages)["kind"] == ~w(sync sync reply sync)
    assert Sequence.columns(r, :fragments)["row"] == [1, 5]
    assert Sequence.columns(r, :destroys)["row"] == [11]
    assert Sequence.columns(r, :participants)["row"] == [0, 1, 2]

    # A create places the header at the event; a destroy ends the lifeline.
    c = Enum.at(r.participants, 2)
    {_, cy0, _, cy1} = c.header
    assert (cy0 + cy1) / 2 == m10.y
    assert m10.x1 == elem(c.header, 0)
    [destroy] = r.destroys
    assert elem(c.lifeline, 1) == destroy.y
    assert elem(c.lifeline, 0) == cy1
    assert elem(Enum.at(r.participants, 0).lifeline, 1) == destroy.y + 16

    # Unbalanced activations and fragments, unknown participants and messages to a
    # destroyed lane are faults at their events.
    {:ok, s} = Sequence.new(opts)

    assert Sequence.generate(s, ps, [
             {:message, %{from: "a", to: "zed"}},
             {:note, %{right_of: "q", size: {1, 1}}},
             {:message, %{from: "a", to: "b", kind: :shout}}
           ]) ==
             {:error,
              [
                {[:events, 0, :to], {:unknown_participant, "zed"}},
                {[:events, 1, :right_of], {:unknown_participant, "q"}},
                {[:events, 2, :kind], {:unknown, :kind, :shout}}
              ]}

    assert Sequence.generate(s, ps, [
             {:close, nil},
             {:message, %{from: "a", to: "b", deactivate: :target}},
             {:section, nil},
             {:open, %{kind: "alt"}},
             {:destroy, "c"},
             {:message, %{from: "c", to: "a"}}
           ]) ==
             {:error,
              [
                {[:events, 0], :no_fragment},
                {[:events, 1, :deactivate], :no_activation},
                {[:events, 2], :no_fragment},
                {[:events, 3], :unclosed},
                {[:events, 5, :from], {:destroyed, "c"}}
              ]}

    # With mirror, the headers repeat below the lifelines.
    mirrored =
      sequence(lanes(~w(a b)), [{:message, %{from: "a", to: "b"}}], opts ++ [mirror: true])

    for p <- mirrored.participants,
        do: assert(elem(p.footer, 1) == elem(p.lifeline, 1))
  end

  # -- §13 swimlanes --------------------------------------------------------------------------

  # layouts-swimlanes-rule
  @tag verifies: [
         "spec/08-draw-layouts.md#layouts-swimlanes-rule",
         "spec/08-draw-layouts.md#layouts-swimlanes-algorithm"
       ]
  test "layouts-swimlanes-rule", do: layouts_swimlanes_rule()

  defp layouts_swimlanes_rule do
    g = graph(~w(a b c a d), ~w(b c d d e))
    sizes = List.duplicate({40, 20}, 5)
    lanes = for id <- ~w(ops dev qa), do: %{id: id, label: {30, 12}}
    lane_of = ~w(ops dev ops qa dev)

    for direction <- Swimlanes.directions(), routing <- Layered.routings() do
      {:ok, s} = Swimlanes.new(direction: direction, routing: routing, lane_pad: 16, lane_min: 60)
      {:ok, r} = Swimlanes.generate(s, g, sizes, lanes, lane_of: lane_of)
      across = if direction == :lr, do: {:y0, :y1, :y}, else: {:x0, :x1, :x}
      {lo, hi, axis} = across

      # Every node lies inside its lane's band with lane_pad around it.
      for {n, lane_id} <- Enum.zip(r.nodes, lane_of) do
        lane = Enum.find(r.lanes, &(&1.id == lane_id))
        half = if direction == :lr, do: n.height / 2, else: n.width / 2
        c = Map.fetch!(n, axis)
        assert c - half >= Map.fetch!(lane, lo) + 16 - @eps
        assert c + half <= Map.fetch!(lane, hi) - 16 + @eps
      end

      # Lanes are at least lane_min and stacked in order.
      assert Enum.map(r.lanes, & &1.id) == ~w(ops dev qa)

      for [a, b] <- Enum.chunk_every(r.lanes, 2, 1, :discard) do
        assert Map.fetch!(a, hi) <= Map.fetch!(b, lo) + @eps
      end

      for lane <- r.lanes, do: assert(Map.fetch!(lane, hi) - Map.fetch!(lane, lo) >= 60)

      # Ranks are the whole graph's.
      assert ranks(r) == ranks(layered(g))
    end

    # A cross-lane edge's dummies change lane once: a → d spans three ranks from ops to qa.
    {:ok, s} = Swimlanes.new(routing: :polyline)
    {:ok, r} = Swimlanes.generate(s, g, sizes, lanes, lane_of: lane_of)
    a_to_d = Enum.at(r.edges, 3)
    inner = Enum.slice(a_to_d.points, 1..-2//1)
    lane_at = fn {_x, y} -> Enum.find_index(r.lanes, &(y >= &1.y0 and y <= &1.y1)) end
    assert inner |> Enum.map(lane_at) |> Enum.dedup() == [0, 2]

    # An unknown lane is a fault, as is a missing lane_of.
    assert Swimlanes.generate(s, g, sizes, lanes, lane_of: ~w(ops dev ops nope dev)) ==
             {:error, [{[:lane_of, 3], {:unknown_lane, "nope"}}]}

    assert Swimlanes.generate(s, g, sizes, lanes, []) == {:error, [{[:lane_of], :required}]}

    assert Swimlanes.generate(s, g, sizes, [%{id: "ops"}, %{id: "ops"}, :x], lane_of: lane_of) ==
             {:error,
              [
                {[:lane_of, 1], {:unknown_lane, "dev"}},
                {[:lane_of, 3], {:unknown_lane, "qa"}},
                {[:lane_of, 4], {:unknown_lane, "dev"}},
                {[:lanes, 1], {:duplicate, "ops"}},
                {[:lanes, 2], {:type, :lane}}
              ]}

    assert Swimlanes.new(direction: :bt) ==
             {:error, [{[:direction], {:unknown, :direction, :bt}}]}

    cols = Swimlanes.columns(r, :lanes)
    assert cols["id"] == ~w(ops dev qa) and cols["row"] == [nil, nil, nil]
  end

  # -- §14 the Gantt time grid ---------------------------------------------------------------

  defp days_scale do
    Time.new() |> Time.domain!([~D[2026-03-01], ~D[2026-03-31]]) |> Time.range!([0, 300])
  end

  # layouts-gantt-rule
  @tag verifies: [
         "spec/08-draw-layouts.md#layouts-gantt-rule",
         "spec/08-draw-layouts.md#layouts-gantt-input"
       ]
  test "layouts-gantt-rule", do: layouts_gantt_rule()

  defp layouts_gantt_rule do
    {:ok, g} = Gantt.new(row_height: 20, row_pad: 2, elbow: 5, milestone_size: 0.5)
    scale = days_scale()

    tasks = [
      %{id: "design", row: 10, start: ~D[2026-03-02], end: {3, :day}},
      # No start, no after: the previous task's end.
      %{id: "build", row: 11, end: {1, :week}, progress: 0.25},
      # After design: its end; a milestone, a diamond at its start.
      %{id: "review", row: 12, after: ["design"], milestone: true},
      # A DateTime start plus hours, in UTC.
      %{id: "ship", row: 13, start: ~U[2026-03-20 06:00:00Z], end: {18, :hour}, after: ["build"]},
      # After build, but starting before build ends: the arrow routes around.
      %{
        id: "fix",
        row: 14,
        section: "later",
        start: ~D[2026-03-06],
        end: ~D[2026-03-08],
        after: ["build"]
      }
    ]

    {:ok, r} = Gantt.generate(g, tasks, scale)
    bars = Map.new(r.bars, &{&1.id, &1})
    day = 10.0

    assert bars["design"].start == ~D[2026-03-02] and bars["design"].end == ~D[2026-03-05]
    assert bars["build"].start == ~D[2026-03-05] and bars["build"].end == ~D[2026-03-12]
    assert bars["ship"].end == ~U[2026-03-21 00:00:00Z]
    assert {bars["design"].x0, bars["design"].x1} == {1 * day, 4 * day}
    assert bars["build"].progress == 4 * day + 0.25 * 7 * day
    assert {bars["design"].y0, bars["design"].y1} == {2, 18}

    # A milestone is a diamond at its start, of half-diagonal size · (height − 2 pad) / 2.
    [review] = r.milestones
    assert {review.x, review.y, review.size} == {4 * day, 50.0, 4.0}

    # Sections in order, the unnamed first; rows stacked within them.
    assert Enum.map(r.sections, & &1.name) == [nil, "later"]
    assert Enum.map(r.rows, & &1.id) == ~w(design build review ship fix)

    # Dependency arrows leave ends and enter starts; a backward start routes around.
    deps = Map.new(r.dependencies, &{{&1.from, &1.to}, &1.points})
    [{x0, y0} | _] = deps[{"design", "review"}]
    assert {x0, y0} == {4 * day, 10.0}
    assert List.last(deps[{"design", "review"}]) == {4 * day - 4.0, 50.0}
    assert length(deps[{"design", "review"}]) == 6

    fix = deps[{"build", "fix"}]
    assert near?(hd(fix), {11 * day, 30.0})
    assert near?(List.last(fix), {5 * day, 90.0})
    assert Enum.any?(fix, &near?(&1, {11 * day + 5, 80}))

    forward = deps[{"build", "ship"}]
    assert length(forward) == 4
    assert List.last(forward) == {Time.apply(scale, ~U[2026-03-20 06:00:00Z]), 70.0}

    for {_k, points} <- deps,
        [{ax, ay}, {bx, by}] <- Enum.chunk_every(points, 2, 1, :discard),
        do: assert(ax == bx or ay == by)

    # The columns carry each task's input row.
    assert Gantt.columns(r, :bars)["row"] == [10, 11, 13, 14]
    assert Gantt.columns(r, "milestones")["row"] == [12]
    assert Gantt.columns(r, :dependencies)["row"] == [12, 13, 14]
    assert Gantt.columns(r, :sections)["band"] == [0, 1]

    # Grid lines are the scale's ticks; now is drawn only when given and in range.
    assert Enum.map(r.grid, & &1.tick) == Macaw.Draw.Scale.ticks(scale, 10)
    assert r.now == nil
    {:ok, with_now} = Gantt.generate(%{g | now: ~D[2026-03-11]}, tasks, scale)
    assert with_now.now.x == 10 * day
    {:ok, outside} = Gantt.generate(%{g | now: ~D[2027-01-01]}, tasks, scale)
    assert outside.now == nil

    # Excluded spans shade, clipped to the range.
    {:ok, shaded} =
      Gantt.generate(%{g | excludes: [{~D[2026-02-20], ~D[2026-03-03]}]}, tasks, scale)

    assert [%{x0: +0.0, x1: 20.0}] = shaded.shades

    # Numbers on a linear scale add their duration's seconds.
    linear = Linear.new() |> Linear.domain!([0, 100]) |> Linear.range!([0, 100])
    {:ok, n} = Gantt.generate(g, [%{id: "a", start: 10, end: {30, :second}}], linear)
    assert [%{x0: 10.0, x1: 40.0}] = n.bars

    # Unknown, cyclic or inverted tasks, and a first task with no start, are faults.
    assert Gantt.generate(g, [%{id: "a", start: 0, after: ["zz"]}], linear) ==
             {:error, [{[:tasks, 0, :after], {:unknown_task, "zz"}}]}

    assert Gantt.generate(
             g,
             [%{id: "a", start: 0}, %{id: "x", after: ["y"]}, %{id: "y", after: ["x"]}],
             linear
           ) ==
             {:error, [{[:tasks, 1, :after], {:cycle, ["x", "y"]}}]}

    assert Gantt.generate(g, [%{id: "a", start: 5, end: 2}], linear) ==
             {:error, [{[:tasks, 0, :end], :before_start}]}

    assert Gantt.generate(g, [%{id: "a", end: 2}], linear) ==
             {:error, [{[:tasks, 0, :start], :required}]}

    assert Gantt.generate(
             g,
             [%{id: "a", start: :soon, end: {1, :fortnight}, progress: 2}, :x],
             linear
           ) ==
             {:error,
              [
                {[:tasks, 0, :end], {:unknown, :unit, :fortnight}},
                {[:tasks, 0, :progress], {:type, :unit_interval}},
                {[:tasks, 0, :start], {:type, :instant}},
                {[:tasks, 1], {:type, :task}}
              ]}
  end

  defp near?({a, b}, {c, d}), do: close?(a, c) and close?(b, d)

  # -- §15 the radial tree ------------------------------------------------------------------

  defp root do
    {:ok, root, []} =
      Hierarchy.stratify(
        ~w(r a b c a1 a2 b1 c1 c2 c3),
        [nil, "r", "r", "r", "a", "a", "b", "c", "c", "c"],
        []
      )

    root
  end

  # layouts-radial-rule
  @tag verifies: [
         "spec/08-draw-layouts.md#layouts-radial-rule",
         "spec/08-draw-layouts.md#layouts-radial-algorithm"
       ]
  test "layouts-radial-rule", do: layouts_radial_rule()

  defp layouts_radial_rule do
    for layout <- Radial.layouts() do
      {:ok, full} = Radial.new(layout: layout, radius: 100)
      laid = Radial.generate(full, root())
      leaf_nodes = Hierarchy.leaves(laid)
      leaves = Enum.map(leaf_nodes, & &1.angle)
      first = hd(leaves)
      last = List.last(leaves)

      # A full circle leaves one separation between the last leaf and the first, across the
      # start, half of it on each side of start_angle.
      across = 2 * :math.pi() - (last - first)
      assert close?(first, across / 2)

      if layout == :cluster do
        # In angle units, every neighbor gap is its separation times one constant, and the
        # gap across the start is the separation of the last and first leaves.
        ks =
          leaf_nodes
          |> Enum.chunk_every(2, 1, :discard)
          |> Enum.map(fn [a, b] -> (b.angle - a.angle) / Radial.separation(b, a) end)

        k = hd(ks)
        assert Enum.all?(ks, &close?(&1, k))
        assert close?(across / k, Radial.separation(hd(leaf_nodes), List.last(leaf_nodes)))
      end

      # The root sits at the center, at inner radius 0.
      assert {laid.x, laid.y, laid.radius} == {0.0, 0.0, 0.0}

      # A partial span reaches both ends.
      {:ok, half} = Radial.new(layout: layout, radius: 100, extent: :math.pi(), start_angle: 1)
      span = half |> Radial.generate(root()) |> Hierarchy.descendants() |> Enum.map(& &1.angle)
      assert close?(Enum.min(span), 1) and close?(Enum.max(span), 1 + :math.pi())

      # Radii run from inner_radius to radius by depth.
      {:ok, ring} = Radial.new(layout: layout, radius: 100, inner_radius: 20, center: {5, 5})
      ringed = Radial.generate(ring, root())
      assert ringed.radius == 20
      assert Enum.all?(Hierarchy.leaves(ringed), &(layout == :tree or &1.radius == 100))

      for n <- Hierarchy.descendants(ringed) do
        {x, y} = Links.polar(n.angle, n.radius, {5, 5})
        assert close?(n.x, x) and close?(n.y, y)
      end
    end

    # The cluster puts every leaf at the radius; the tree a leaf at its depth.
    {:ok, tree} = Radial.new(radius: 90)
    {:ok, shallow, []} = Hierarchy.stratify(~w(r a b b1), [nil, "r", "r", "b"], [])
    laid = Radial.generate(tree, shallow)
    a = Enum.find(Hierarchy.descendants(laid), &(&1.id == "a"))
    assert a.radius == 45.0

    # Radial links match their definitions.
    {:ok, radial} = Radial.new(radius: 100, center: {10, 20})
    laid = Radial.generate(radial, root())
    pairs = Hierarchy.links(laid)

    for shape <- Links.shapes() do
      cols = Radial.columns(laid, :links, shape: shape)

      for {{p, c}, path} <- Enum.zip(pairs, cols["path"]) do
        assert path == Links.radial(shape, {p.angle, p.radius}, {c.angle, c.radius}, {10, 20})
      end
    end

    {_r, child} = Enum.at(pairs, 4)
    {parent, _} = Enum.at(pairs, 4)
    rm = (parent.radius + child.radius) / 2
    {x0, y0} = Links.polar(parent.angle, parent.radius, {0, 0})
    {x1, y1} = Links.polar(parent.angle, rm, {0, 0})
    {x2, y2} = Links.polar(child.angle, rm, {0, 0})
    {x3, y3} = Links.polar(child.angle, child.radius, {0, 0})

    assert Links.radial(
             :curve,
             {parent.angle, parent.radius},
             {child.angle, child.radius},
             {0, 0}
           ).commands ==
             [{:M, x0, y0}, {:C, x1, y1, x2, y2, x3, y3}]

    assert Links.radial(:line, {0, 1}, {:math.pi(), 1}, {0, 0}).commands ==
             [{:M, 0.0, -1.0}, {:L, :math.sin(:math.pi()), 1.0}]

    # An elbow: the arc at the parent's radius the shorter way, then out along the radius.
    [{:M, _, _}, {:A, 10, 10, 0, 0, 1, ax, ay}, {:L, lx, ly}] =
      Links.radial(:elbow, {0.1, 10}, {0.5, 20}, {0, 0}).commands

    assert close?(ax, 10 * :math.sin(0.5)) and close?(ay, -10 * :math.cos(0.5))
    assert close?(lx, 20 * :math.sin(0.5)) and close?(ly, -20 * :math.cos(0.5))
    # From 6.0 to 0.2 radians the shorter way runs clockwise across 12 o'clock, sweep 1;
    # from 0.5 back to 0.1 it runs counterclockwise, sweep 0.
    assert [_, {:A, _, _, _, _, 1, _, _}, _] =
             Links.radial(:elbow, {6.0, 10}, {0.2, 20}, {0, 0}).commands

    assert [_, {:A, _, _, _, _, 0, _, _}, _] =
             Links.radial(:elbow, {0.5, 10}, {0.1, 20}, {0, 0}).commands

    assert [{:M, _, _}, {:L, _, _}] = Links.radial(:elbow, {0.5, 0}, {0.1, 20}, {0, 0}).commands

    # Anchors flip at π.
    cols = Radial.columns(laid, :nodes)

    for {angle, anchor} <- Enum.zip(cols["angle"], cols["anchor"]) do
      t = angle - 2 * :math.pi() * Float.floor(angle / (2 * :math.pi()))
      assert anchor == if(t < :math.pi(), do: "start", else: "end")
    end

    assert "start" in cols["anchor"] and "end" in cols["anchor"]

    assert Radial.new(inner_radius: 5, radius: 5) ==
             {:error, [{[:inner_radius], {:type, :below_radius}}]}

    {:ok, plain} = Macaw.Draw.Layout.Tree.new()

    assert Radial.columns(Macaw.Draw.Layout.Tree.generate(plain, root()), :nodes) ==
             {:error, [{[], :not_radial}]}
  end
end
