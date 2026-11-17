defmodule Macaw.Frame.A11yEdgesTest do
  # Keyboard movement along a diagram's edges (spec/11 §5.7): the walk the Frame writes on
  # its keyboard element (`Macaw.Frame.Keyboard.Graph`, `data-mw-graph`), the hook's move
  # over it (`priv/static/macaw_frame/keyboard.js`, checked as text) and that move's model
  # (`Macaw.Frame.Test.EdgeWalk`) run over the written JSON, with goldens of what it
  # announces for the flowchart, sequence and Gantt fixtures.
  use ExUnit.Case, async: true

  alias Macaw.Data.Table
  alias Macaw.Frame.{Fixtures, Keyboard}
  alias Macaw.Frame.Diagrams.{Flowchart, Gantt, Sequence}
  alias Macaw.Frame.Keyboard.Graph
  alias Macaw.Frame.Test.{A11y, EdgeWalk, Golden, Host, Trace}

  @size {700, 450}

  defp value(module),
    do: Host.value(Fixtures.catalog_fixture(module), context_opts: [size: @size, mode: :live])

  defp html(module), do: module |> value() |> A11y.render(mode: :live)

  defp walk(module), do: module |> html() |> EdgeWalk.graph()

  defp js, do: File.read!("priv/static/macaw_frame/keyboard.js")

  # The stop named `name` as the in-order keys reach it: PageDown from no stop, as often
  # as its place.
  defp at(graph, name) do
    i = Enum.find_index(graph["stops"], &(Enum.at(&1, 3) == name))
    {%{stop: i, via: nil}, i}
  end

  defp said(graph, state, keys) do
    {said, _state} =
      Enum.map_reduce(keys, state, fn key, state ->
        {state, said} = EdgeWalk.press(graph, state, key)
        {said, state}
      end)

    said
  end

  # a11y-edges-rule
  @tag verifies: ["spec/11-accessibility.md#a11y-edges-rule"]
  test "from the flowchart fixture's decision node Ready?, ArrowUp announces \"yes, to Ship\" and ArrowDown \"no, to Backlog\"; Shift+ArrowLeft from Ship announces \"yes, from Ready?\"; every edge of the fixture is followed by some key from its source",
    do: a11y_edges_rule()

  defp a11y_edges_rule do
    graph = walk(Flowchart)
    {ready, _i} = at(graph, "Ready?")
    {ship, _i} = at(graph, "Ship")

    assert said(graph, ready, ["ArrowUp"]) == ["yes, to Ship"]
    assert said(graph, ready, ["ArrowDown"]) == ["no, to Backlog"]
    assert said(graph, ship, [{"ArrowLeft", :shift}]) == ["yes, from Ready?"]

    # Every outgoing edge is taken by an arrow, alone or after coming back along another.
    for [_item, _x, _y, _name, _text, out, _in] <- graph["stops"], out != [] do
      agains = [nil | Enum.map(out, &Enum.at(&1, 3))]

      taken =
        for angle <- [0, 90, 180, -90], again <- agains, into: MapSet.new() do
          out |> EdgeWalk.choose(angle, again) |> Enum.at(3)
        end

      assert taken == MapSet.new(out, &Enum.at(&1, 3))
    end
  end

  # a11y-edges-choice
  @tag verifies: ["spec/11-accessibility.md#a11y-edges-choice"]
  test "an arrow takes the edge nearest its direction within 90°, ties in edge order; with none within 90° or no positions it takes the first in edge order; after Shift+arrow back along an edge the same arrow takes the next edge of its choice",
    do: a11y_edges_choice()

  defp a11y_edges_choice do
    up = [5, -80.0, "up", 0]
    right = [6, 10.0, "right", 1]
    also_right = [7, -10.0, "also", 2]
    unplaced = [8, nil, "unplaced", 3]

    assert EdgeWalk.choose([up, right, also_right], 0, nil) == right
    assert EdgeWalk.choose([up, right, also_right], -90, nil) == up
    # A tie is broken by edge order.
    assert EdgeWalk.choose([also_right, right], 0, nil) == also_right
    # None within 90°: the first in edge order, unplaced edges included.
    assert EdgeWalk.choose([unplaced, up], 180, nil) == unplaced
    assert EdgeWalk.choose([unplaced], 0, nil) == unplaced
    # Back along `right`, the arrow takes the next of its choice, cycling.
    assert EdgeWalk.choose([up, right, also_right], 0, 1) == also_right
    # ArrowRight's choice is right, also and up (80° off), nearest first; it cycles.
    assert EdgeWalk.choose([up, right, also_right], 0, 2) == up
    assert EdgeWalk.choose([up, right, also_right], 0, 0) == right

    # Over the fixture: Ready? → Ship, back, and ArrowRight again tries Backlog.
    graph = walk(Flowchart)
    {ready, _i} = at(graph, "Ready?")

    assert said(graph, ready, ["ArrowRight", {"ArrowLeft", :shift}, "ArrowRight"]) ==
             ["yes, to Ship", "yes, from Ready?", "no, to Backlog"]

    # The hook's text holds the same rule.
    source = js()
    assert source =~ ".filter((c) => c.d !== null && c.d < 90)"
    assert source =~ ".sort((a, b) => (a.d - b.d) || (a.i - b.i))"
    assert source =~ "if (candidates.length === 0) candidates = edges.map((e, i) => ({ e, i }));"
    assert source =~ "candidates[k < 0 ? 0 : (k + 1) % candidates.length]"
    assert source =~ "state.via && state.via.way === 'in' ? state.via.edge : null"
    assert source =~ "ArrowRight: 0, ArrowDown: 90, ArrowLeft: 180, ArrowUp: -90"
  end

  # a11y-edges-dead-end
  @tag verifies: ["spec/11-accessibility.md#a11y-edges-dead-end"]
  test "at Done, which has no outgoing edges, ArrowRight announces \"Done: no outgoing edges\" and the keyboard stays on Done; Shift+ArrowLeft at Start announces \"Start: no incoming edges\"",
    do: a11y_edges_dead_end()

  defp a11y_edges_dead_end do
    graph = walk(Flowchart)
    {done, _i} = at(graph, "Done")
    {start, _i} = at(graph, "Start")

    assert EdgeWalk.press(graph, done, "ArrowRight") == {done, "Done: no outgoing edges"}

    assert EdgeWalk.press(graph, start, {"ArrowLeft", :shift}) ==
             {start, "Start: no incoming edges"}

    assert js() =~
             "if (edges.length === 0) return { state, said: `${stops[at][4]}: ${graph[way]}` };"
  end

  # a11y-edges-cycle
  @tag verifies: ["spec/11-accessibility.md#a11y-edges-cycle"]
  test "following Ready? → Backlog → Ready? around the fixture's cycle keeps returning, and from any stop of the cycle the next branch, PageDown, Home and Escape each leave it; the hook handles no Tab",
    do: a11y_edges_cycle()

  defp a11y_edges_cycle do
    graph = walk(Flowchart)
    {ready, _i} = at(graph, "Ready?")
    {backlog, _i} = at(graph, "Backlog")

    assert said(graph, ready, List.duplicate(["ArrowDown", "ArrowRight"], 3) |> List.flatten()) ==
             List.duplicate(["no, to Backlog", "to Ready?"], 3) |> List.flatten()

    cycle = MapSet.new([ready.stop, backlog.stop])
    leaves? = fn {state, _said} -> not MapSet.member?(cycle, state.stop) end

    for state <- [ready, backlog] do
      assert leaves?.(EdgeWalk.press(graph, state, "Home"))
      assert {%{stop: s}, _said} = EdgeWalk.press(graph, state, "PageDown")
      assert s != state.stop
    end

    # The next branch: back from Backlog along "no", and ArrowRight takes "yes" out of it.
    {state, _said} = EdgeWalk.press(graph, backlog, {"ArrowLeft", :shift})
    assert {%{stop: ship}, "yes, to Ship"} = EdgeWalk.press(graph, state, "ArrowRight")
    refute MapSet.member?(cycle, ship)

    source = js()
    assert source =~ "this.walk = { stop: null, via: null };"
    refute source =~ "'Tab'"
  end

  # a11y-edges-order
  @tag verifies: ["spec/11-accessibility.md#a11y-edges-order"]
  test "PageDown and PageUp move through the stops in order announcing \"Ready?, 2 of 5\", Home and End to the ends, and the first key from no stop lands on the first stop; a diagram Frame is named \"<name>, diagram: arrow keys follow edges\" and a chart keeps its name",
    do: a11y_edges_order()

  defp a11y_edges_order do
    graph = walk(Flowchart)

    assert EdgeWalk.run(graph, ["PageDown", "PageDown", "PageUp", "End", "PageDown", "Home"]) ==
             [
               "Start, 1 of 5",
               "Ready?, 2 of 5",
               "Start, 1 of 5",
               "Done, 5 of 5",
               "Done, 5 of 5",
               "Start, 1 of 5"
             ]

    for key <- ["ArrowLeft", "ArrowUp", {"ArrowRight", :shift}, "PageUp", "End"] do
      expected = if key == "End", do: "Done, 5 of 5", else: "Start, 1 of 5"
      assert EdgeWalk.run(graph, [key]) == [expected]
    end

    html = html(Flowchart)
    assert html =~ ~s(aria-label="Release flow, diagram: arrow keys follow edges")

    chart = A11y.value(A11y.line_design(), %{"s" => A11y.line_rows()})
    attrs = Keyboard.attrs(chart, "Line")
    assert {"aria-label", "Line, chart: arrow keys move between points"} in attrs

    source = js()
    assert source =~ "PageDown: 'next', PageUp: 'previous', Home: 'first', End: 'last'"
  end

  # a11y-edges-messages
  @tag verifies: ["spec/11-accessibility.md#a11y-edges-messages"]
  test "in the sequence fixture the arrows walk the messages in time order, \"select orders, to Database\" after \"GET /orders\", and the last message announces \"no later message\"",
    do: a11y_edges_messages()

  defp a11y_edges_messages do
    graph = walk(Sequence)
    assert graph["walk"] == "messages"

    assert EdgeWalk.run(graph, List.duplicate("ArrowDown", 5)) == [
             "GET /orders, Client to API, 1 of 4",
             "select orders, to Database",
             "12 rows, to API",
             "200, to Client",
             "200, API to Client: no later message"
           ]
  end

  # a11y-edges-dependencies
  @tag verifies: ["spec/11-accessibility.md#a11y-edges-dependencies"]
  test "in the Gantt fixture an arrow from Design follows its dependency \"to Review\" and on to Ship, the milestone, and Shift+arrow walks back \"from Test\"",
    do: a11y_edges_dependencies()

  defp a11y_edges_dependencies do
    graph = walk(Gantt)
    assert graph["walk"] == "dependencies"

    assert EdgeWalk.run(graph, List.duplicate("ArrowRight", 6) ++ [{"ArrowLeft", :shift}]) == [
             "Design, 2026-01-05 to 2026-01-09, 1 of 5",
             "to Review",
             "to Build",
             "to Test",
             "to Ship",
             "Ship, 2026-01-23: no dependent task",
             "from Test"
           ]
  end

  # a11y-edges-written
  @tag verifies: ["spec/11-accessibility.md#a11y-edges-written"]
  test "the keyboard element of a diagram Frame in live mode carries data-mw-graph with each stop's item, center, name, readout and edges, read by column with no row read as a map; a chart writes none; the hook reads it and answers diagram keys without a key request",
    do: a11y_edges_written()

  defp a11y_edges_written do
    value = value(Flowchart)
    graph = value |> A11y.render(mode: :live) |> EdgeWalk.graph()

    assert %{"walk" => "graph", "intro" => "Release flow: 5 nodes, 5 edges."} = graph

    assert [item, x, y, "Ready?", "Ready?", out, inn] = Enum.at(graph["stops"], 1)
    assert item =~ ~r/^main\.\d+\.1$/
    assert is_number(x) and is_number(y)
    assert [[_ship, up, "yes", _e1], [_backlog, down, "no", _e2]] = out
    assert up < 0 and down > 0
    assert length(inn) == 2

    # The walk is read by column: no row is read through the table.
    rows = [{Table, :get, 2}, {Table, :row, 2}, {Table, :rows, 1}]
    {counts, walk} = Trace.count(fn -> Graph.new(value) end, rows)
    assert %Graph{} = walk
    assert Enum.all?(counts, fn {_mfa, n} -> n == 0 end), inspect(counts)

    # Written only for a diagram, and nothing for a term that is no Frame.
    chart = A11y.value(A11y.line_design(), %{"s" => A11y.line_rows()})
    assert Graph.new(chart) == nil
    assert Graph.attrs(nil, "Line") == []
    assert Graph.new(:nothing) == nil and Graph.payload(:nothing, "x") == nil
    refute chart |> A11y.render(mode: :live) |> String.contains?("data-mw-graph")

    # The hook reads it, answers a diagram's keys itself and finds its stop again.
    source = js()
    assert source =~ "this.el.getAttribute('data-mw-graph')"
    assert source =~ "if (this.graph && (ARROWS[e.key] !== undefined || ORDER[e.key]))"

    assert source =~
             "const found = graph && item !== null ? graph.stops.findIndex((s) => s[0] === item) : -1;"

    diagram_key =
      source
      |> String.split("diagramKey(key, shift) {")
      |> Enum.at(1)
      |> String.split("\n  },")
      |> hd()

    refute diagram_key =~ "requestDeclared"
  end

  # a11y-edges-golden
  @tag verifies: ["spec/11-accessibility.md#a11y-edges-golden"]
  test "a scripted walk of the keys over the flowchart, sequence and Gantt fixtures announces the golden texts",
    do: a11y_edges_golden()

  defp a11y_edges_golden do
    shift = fn key -> {key, :shift} end

    scripts = [
      {"flowchart", Flowchart,
       [:focus, "ArrowRight", "ArrowRight", "ArrowUp", shift.("ArrowLeft"), "ArrowRight"] ++
         ["ArrowRight", "ArrowRight", "ArrowRight", shift.("ArrowLeft"), "PageUp", "End"] ++
         ["ArrowRight", "Home", shift.("ArrowLeft")]},
      {"sequence", Sequence,
       [:focus] ++
         List.duplicate("ArrowDown", 5) ++
         [shift.("ArrowUp"), shift.("ArrowUp"), "Home", shift.("ArrowUp"), "End"]},
      {"gantt", Gantt,
       [:focus] ++
         List.duplicate("ArrowRight", 6) ++
         [shift.("ArrowLeft"), shift.("ArrowLeft"), "PageDown", "Home", shift.("ArrowLeft")]}
    ]

    for {name, module, keys} <- scripts do
      graph = walk(module)

      text =
        keys
        |> Enum.zip(EdgeWalk.run(graph, keys))
        |> Enum.map_join("", fn {key, said} -> "#{key_name(key)}\t#{said}\n" end)

      Golden.assert("keyboard/#{name}.txt", text)
    end
  end

  defp key_name(:focus), do: "focus"
  defp key_name({key, :shift}), do: "Shift+" <> key
  defp key_name(key), do: key
end
