defmodule Macaw.Frame.PageFlowTest do
  # `diagrams.page_flow` (spec/13 §7.5, macaw_frame#115): a page's data flow, the shape
  # macaw's `Macaw.Page.Graph.describe/1` answers, drawn as a layered flowchart as SVG
  # with no script: every node and edge drawn, layered by flow, each kind by its shape and
  # its word; its summary walks the flow; the component kit passes over it.
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Macaw.Data.Table
  alias Macaw.Frame.{Catalog, Fixtures, Summary}
  alias Macaw.Frame.Diagrams.PageFlow
  alias Macaw.Frame.Summary.Layers
  alias Macaw.Frame.Test.PageFlow, as: Flow

  # The fragment probed first, so a run without it fails on this assertion.
  defp probe do
    assert Code.ensure_loaded?(PageFlow) and function_exported?(PageFlow, :rows, 1),
           "Macaw.Frame.Diagrams.PageFlow is not defined"
  end

  defp rows(described) do
    probe()
    PageFlow.rows(described)
  end

  # The laid-out tables of the realized flow's node and edge layers.
  defp laid(value) do
    entries = Layers.entries(value)
    [nodes] = for e <- entries, "rank" in Table.names(e.table), do: e.table
    [edges] = for e <- entries, "path" in Table.names(e.table), do: e.table
    {nodes, edges}
  end

  defp column(table, name), do: Table.column(table, name)

  # catalogs-page-flow-drawn
  @tag verifies: ["spec/13-catalogs.md#catalogs-page-flow-drawn"]
  property "every node and edge of a page's data flow is drawn, each kind by its shape and its word, layered by flow" do
    check all(described <- Flow.gen(), max_runs: 25) do
      assert {:ok, _rows} = rows(described)
      value = Flow.value(described)
      assert value.faults == []
      {nodes, edges} = laid(value)

      # Every node, by its id, its kind's shape and its kind; every edge between them.
      ids = Enum.map(described.nodes, & &1.id)
      assert Enum.sort(column(nodes, "id")) == Enum.sort(ids)

      shapes = PageFlow.shapes()

      drawn =
        Enum.zip([column(nodes, "id"), column(nodes, "kind"), column(nodes, "shape")])
        |> Map.new(fn {id, kind, shape} -> {id, {kind, shape}} end)

      for node <- described.nodes do
        kind = Atom.to_string(node.kind)
        assert drawn[node.id] == {kind, Map.fetch!(shapes, kind)}
      end

      pairs = Enum.zip([column(edges, "source"), column(edges, "target"), column(edges, "label")])

      assert Enum.sort(pairs) ==
               Enum.sort(for e <- described.edges, do: {e.source, e.target, e.label})

      # Layered by flow: every edge runs from a lower rank to a higher one, down the page.
      rank = Map.new(Enum.zip(column(nodes, "id"), column(nodes, "rank")))
      y = Map.new(Enum.zip(column(nodes, "id"), column(nodes, "y")))

      for e <- described.edges do
        assert rank[e.source] < rank[e.target], "#{e.source} -> #{e.target}"
        assert y[e.source] < y[e.target], "#{e.source} -> #{e.target}"
      end

      refute Enum.any?(column(edges, "reversed"))

      # In the SVG: one node element and its kind's word per node, one edge per edge.
      svg = value.drawing.svg
      assert length(Regex.scan(~r/class="node node-/, svg)) == length(described.nodes)
      assert length(Regex.scan(~r/class="edge edge-/, svg)) == length(described.edges)

      for node <- described.nodes do
        assert svg =~ ">#{node.label}<"
        assert svg =~ ~s(class="node node-#{shapes[Atom.to_string(node.kind)]}")
      end

      for kind <- Enum.uniq(for n <- described.nodes, do: Atom.to_string(n.kind)),
          do: assert(svg =~ ">#{kind}<", kind)
    end
  end

  # catalogs-page-flow-rows
  @tag verifies: ["spec/13-catalogs.md#catalogs-page-flow-rows"]
  test "a described flow becomes the slots' rows, each kind by its spelling; a malformed one is every fault at its path" do
    probe()
    assert {:ok, rows} = rows(Flow.small())
    assert length(rows["nodes"]) == 8 and length(rows["edges"]) == 8

    assert hd(rows["nodes"]) == %{
             "id" => "source:services",
             "kind" => "source",
             "label" => "services"
           }

    assert %{
             "source" => "state:health.filter",
             "target" => "export:health.service",
             "label" => "export"
           } in rows["edges"]

    # Keys and kinds by spelling read as by atom.
    spelled = %{
      "nodes" => [%{"id" => "cell:s.c", "kind" => "cell", "label" => "s.c"}],
      "edges" => []
    }

    assert {:ok, %{"nodes" => [%{"kind" => "cell"}]}} = rows(spelled)

    assert rows(nil) == {:error, [{[], {:type, :described}}]}
    assert rows(%{nodes: []}) == {:error, [{[], {:type, :described}}]}

    bad = %{
      nodes: [
        %{id: "source:f", kind: :source, label: "f"},
        %{id: "source:f", kind: :source, label: "f"},
        %{id: 3, kind: :widget, label: "x"},
        :nope
      ],
      edges: [%{source: "source:f", target: "cell:nowhere", label: 7}, "edge"]
    }

    assert {:error, faults} = rows(bad)

    for fault <- [
          {[:nodes, 1, :id], {:duplicate, "source:f"}},
          {[:nodes, 2, :id], {:type, :text}},
          {[:nodes, 2, :kind], {:kind, "widget"}},
          {[:nodes, 3], {:type, :map}},
          {[:edges, 0, :label], {:type, :text}},
          {[:edges, 0, :target], {:unknown_node, "cell:nowhere"}},
          {[:edges, 1], {:type, :map}}
        ],
        do: assert(fault in faults, inspect(fault))

    assert length(faults) == 7
  end

  # catalogs-page-flow-summary
  @tag verifies: ["spec/13-catalogs.md#catalogs-page-flow-summary"]
  test "a page's data flow renders socketless with no script, named and described by its kinds' shapes, its summary walking the flow source by source" do
    probe()
    fixture = Flow.fixture(Flow.small(), Flow.design(%{"title" => "Service health data flow"}))
    value = Flow.realize(fixture)
    html = Flow.render(value, fixture)

    refute html =~ "<script"

    # Each kind's word sits 4 px left of its box, level with its middle: the label reads
    # the box the node gives it (its corners were read as a box before #115).
    entries = Layers.entries(value)
    [nodes] = for e <- entries, "rank" in Table.names(e.table), do: e.table
    x0 = Map.new(Enum.zip(column(nodes, "kind"), column(nodes, "x0")))
    y = Map.new(Enum.zip(column(nodes, "kind"), column(nodes, "y")))

    for kind <- ["derived", "export"] do
      [at_x, at_y] =
        Regex.run(
          ~r/<text[^>]*text-anchor="end"[^>]*x="([0-9.]+)"[^>]*y="([0-9.]+)"[^>]*>#{kind}</,
          html,
          capture: :all_but_first
        )

      assert_in_delta String.to_float(at_x), x0[kind] - 4, 0.01
      assert_in_delta String.to_float(at_y), y[kind], 0.01
    end

    assert html =~ ~s(role="img")
    assert html =~ "Service health data flow"
    assert html =~ "Sources are drawn as cylinders, derived sources as hexagons"

    said = Summary.text(Summary.new(value))
    assert said =~ "Data flow diagram, 8 nodes."
    assert said =~ "Entries: services and health.filter."

    assert said =~
             "services leads to busy (input 1), health.load (slot rows) and notes.latency (slot rows)"

    assert said =~ "health.service leads to busy (input 0) and notes.service (mirror)"
    assert said =~ "notes.service leads to notes.latency (request rows.service)"

    # Its text form is the flow written out: placed as text, it draws the same picture.
    assert PageFlow.text_form() == Macaw.Frame.TextForms.PageFlow
    {:ok, text} = PageFlow.text(Flow.small())
    {:ok, store} = Catalog.store([])

    assert {:ok, design} =
             Catalog.place(
               %{"ref" => "diagrams.page_flow", "text" => text, "bind" => %{"title" => "T"}},
               store
             )

    {:ok, sourced} =
      Catalog.place(%{"ref" => "diagrams.page_flow", "bind" => %{"title" => "T"}}, store)

    from_text = Flow.realize(Flow.fixture(Flow.small(), design))
    from_rows = Flow.realize(Flow.fixture(Flow.small(), sourced))
    assert from_text.faults == [] and from_rows.faults == []
    assert Summary.text(Summary.new(from_text)) =~ "Data flow diagram, 8 nodes."
  end

  # catalogs-page-flow-text
  @tag verifies: ["spec/13-catalogs.md#catalogs-page-flow-text"]
  property "the text form walks the flow source by source, naming every node and every edge, and reads back to the same rows" do
    probe()
    form = Macaw.Frame.TextForms.PageFlow

    check all(described <- Flow.gen(), max_runs: 60) do
      assert {:ok, rows} = rows(described)
      assert {:ok, text} = PageFlow.text(described)
      lines = text |> String.split("\n") |> tl()

      # Every node named, by its kind and its name; every edge once, under its source.
      for node <- described.nodes,
          do: assert(text =~ "#{node.kind} #{node.label}", node.id)

      assert length(lines) >= length(described.nodes)

      arrows = Enum.count(lines, &String.contains?(&1, "-> "))
      assert arrows == length(described.edges)

      # The entries come first at the outermost indent: each node nothing feeds.
      fed = MapSet.new(described.edges, & &1.target)

      entries =
        for line <- lines,
            String.starts_with?(line, "  ") and not String.starts_with?(line, "   "),
            do: String.trim(line)

      for node <- described.nodes,
          not MapSet.member?(fed, node.id),
          do: assert("#{node.kind} #{node.label}" in entries, node.id)

      # Read back: the same nodes and edges, and printed again the same text.
      assert {:ok, design, _map} = form.parse(text, [])
      assert Enum.sort(design.slots["nodes"].rows) == Enum.sort(rows["nodes"])
      assert Enum.sort(design.slots["edges"].rows) == Enum.sort(rows["edges"])
      assert form.print(design) == {:ok, text}
    end
  end

  # catalogs-page-flow-kit
  @tag verifies: ["spec/13-catalogs.md#catalogs-page-flow-kit"]
  @tag timeout: 300_000
  test "the component kit and its visual set pass over the page flow's fixture, accessibility among them" do
    probe()
    fixture = Fixtures.catalog_fixture(PageFlow)
    assert fixture.name == "diagrams.page_flow"

    # The `:token` check reads a pair: the fixture again over another page's flow.
    other = %{
      nodes: [
        %{id: "source:orders", kind: :source, label: "orders", surface: nil, rank: 0},
        %{id: "cell:shop.list", kind: :cell, label: "shop.list", surface: "shop", rank: 1}
      ],
      edges: [
        %{source: "source:orders", target: "cell:shop.list", kind: :slot, label: "slot rows"}
      ]
    }

    kit =
      for f <- [
            fixture,
            %{Flow.fixture(other, fixture.settings["design"]) | name: "page_flow other page"}
          ],
          do: Map.take(f, [:name, :settings, :deliveries, :bindings, :schemas, :events])

    assert Macaw.Component.Conformance.check(Macaw.Frame,
             fixtures: kit,
             check_sets: [:visual]
           ) == []
  end

  # catalogs-page-flow-shapes
  @tag verifies: ["spec/13-catalogs.md#catalogs-page-flow-drawn"]
  test "the layered step's shapes are pairs of names, refused otherwise" do
    probe()
    assert {:ok, _rows} = rows(Flow.small())
    design = Flow.design()

    bad =
      update_in(design.layers, fn layers ->
        Enum.map(layers, fn layer ->
          update_in(layer.data.steps, fn [step | rest] ->
            [Map.put(step, "shapes", [["a"]]) | rest]
          end)
        end)
      end)

    value = Flow.realize(Flow.fixture(Flow.small(), bad))
    assert Enum.any?(value.faults, &match?({_path, {:type, :shapes}}, &1)), inspect(value.faults)
  end
end
