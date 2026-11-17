defmodule Macaw.Frame.Coordinates.LayoutFacetTest do
  # The layout model (spec/03 §9) and the facet model (§10).
  use ExUnit.Case, async: true

  alias Macaw.Data.Table
  alias Macaw.Draw.Layout.Force
  alias Macaw.Frame.Coordinates
  alias Macaw.Frame.Coordinates.{Facet, Layout}
  alias Macaw.Frame.Test.Inputs

  @t0 ~U[2026-01-01 00:00:00Z]

  defp hierarchy,
    do: %{
      "h" =>
        Inputs.slot([
          {"id", :category, ["root", "a", "b", "c"]},
          {"parent", :category, [nil, "root", "root", "a"]},
          {"value", :number, [0, 0, 1, 3]}
        ])
    }

  defp graph,
    do: %{
      "l" =>
        Inputs.slot([
          {"source", :category, ["a", "b", "a"]},
          {"target", :category, ["b", "c", "c"]},
          {"value", :number, [1, 2, 3]}
        ])
    }

  defp layout(node, slots, layers \\ [], opts \\ []) do
    frame = %{kind: "layout", layout: node}

    {:ok, model} =
      Layout.realize(
        frame,
        %{slots: slots, layers: layers},
        Keyword.merge([name: "net", size: {300, 200}], opts)
      )

    model
  end

  # coords-layout-owns-rule
  @tag verifies: ["spec/03-coordinates.md#coords-layout-owns-rule"]
  test "a layout frame declares its layout's slots with the roles of the table; a hierarchy reads id and parent from one slot and a graph source, target and value from links and id from nodes; a layout op the registry lacks is a fault at its path",
    do: coords_layout_owns_rule()

  defp coords_layout_owns_rule do
    assert Layout.slots(%{kind: "treemap", nodes: "h"}) == %{
             "nodes" => {"h", ["id", "parent", "value"]}
           }

    assert Layout.slots(%{kind: "sankey", links: "l", nodes: "n"}) == %{
             "links" => {"l", ["source", "target", "value"]},
             "nodes" => {"n", ["id"]}
           }

    tree = layout(%{kind: "tree", nodes: "h"}, hierarchy())
    assert Table.column(tree.layout.outputs["nodes"], "id") == ["root", "a", "c", "b"]
    assert tree.margin == %{top: 0, right: 0, bottom: 0, left: 0}
    assert tree.reads == ["h"]

    sankey = layout(%{kind: "sankey", links: "l"}, graph())
    assert Enum.sort(Table.column(sankey.layout.outputs["nodes"], "id")) == ["a", "b", "c"]
    assert Table.size(sankey.layout.outputs["links"]) == 3

    path = [:frames, "net"]

    assert Layout.validate(%{layout: %{kind: "spiral"}}, %{path: path}) == [
             {path ++ [:layout, :kind], {:unknown, :layout, "spiral"}}
           ]

    assert Layout.validate(%{layout: %{kind: "pack"}, axes: [%{scale: "x", side: :bottom}]}, %{
             path: path
           }) == [{path ++ [:axes, 0], {:axis, :model, "layout"}}]
  end

  # coords-layout-run-rule
  @tag verifies: ["spec/03-coordinates.md#coords-layout-run-rule"]
  test "the layout runs once per realization and every layer reading its outputs sees one result; links end at their nodes' positions; a render runs nothing; a warm force run continues from the carried positions for at most ticks iterations and a cold one is the same graph twice",
    do: coords_layout_run_rule()

  defp coords_layout_run_rule do
    layers = [
      Inputs.layer("link", %{}, nil, output: "links", slot: nil),
      Inputs.layer("symbol", %{}, nil, output: "nodes", slot: nil, index: 1)
    ]

    model = layout(%{kind: "force", links: "l"}, graph(), layers)

    [links, nodes] =
      Inputs.inputs(layers)
      |> then(fn _ -> [model.layout.outputs["links"], model.layout.outputs["nodes"]] end)

    # Links end at their nodes' positions: one run serves both outputs.
    positions =
      Map.new(
        Enum.zip(
          Table.column(nodes, "id"),
          Enum.zip(Table.column(nodes, "x"), Table.column(nodes, "y"))
        )
      )

    ends =
      Enum.zip([
        Table.column(links, "source"),
        Table.column(links, "x0"),
        Table.column(links, "y0")
      ])

    for {source, x0, y0} <- ends, do: assert(positions[source] == {x0, y0})

    # A render runs nothing; a delivery to a slot it does not read neither.
    assert {:ok, ^model} =
             Coordinates.refresh(model, :render, model.node, %{slots: graph()},
               name: "net",
               size: {300, 200}
             )

    assert {:ok, ^model} =
             Coordinates.refresh(model, {:delivery, "other"}, model.node, %{slots: graph()},
               name: "net",
               size: {300, 200}
             )

    # Cold is a pure function of the graph; warm continues for at most three ticks.
    again = layout(%{kind: "force", links: "l"}, graph(), layers)
    assert again.layout.outputs == model.layout.outputs
    warm = layout(%{kind: "force", links: "l"}, graph(), layers, warm: model.layout.simulation)
    assert warm.layout.simulation.alpha < 0.3 and warm.layout.simulation.alpha > 0.3 * 0.9

    moved =
      Enum.zip(Table.column(warm.layout.outputs["nodes"], "x"), Table.column(nodes, "x"))
      |> Enum.map(fn {a, b} -> abs(a - b) end)

    assert Enum.max(moved) < 5
    assert %Force{} = warm.layout.simulation
  end

  # coords-layout-place-rule
  @tag verifies: ["spec/03-coordinates.md#coords-layout-place-rule"]
  test "a data label at a node id lands on that node; layout positions are pixels in the plot; size defaults to the plot and a chord's center stays the plot's whatever its size",
    do: coords_layout_place_rule()

  defp coords_layout_place_rule do
    pack = layout(%{kind: "pack", nodes: "h"}, hierarchy())
    {x, y} = Layout.place(pack, {"a"})
    nodes = pack.layout.outputs["nodes"]
    i = Enum.find_index(Table.column(nodes, "id"), &(&1 == "a"))
    assert {x, y} == {Enum.at(Table.column(nodes, "x"), i), Enum.at(Table.column(nodes, "y"), i)}
    [label] = Macaw.Frame.Labels.generate(pack, labels: [%{anchor: {:data, ["a"]}, text: "A"}])
    assert {label.attrs.x, label.attrs.y} == {x, y}

    # Positions are plot pixels: every channel reads pixels; the root fills the plot.
    for channel <- ~w(x y x0 y1),
        do: assert(Layout.channel_scale(channel, "rect", %{}) == :pixels)

    treemap = layout(%{kind: "treemap", nodes: "h"}, hierarchy())
    t = treemap.layout.outputs["nodes"]
    assert {Enum.max(Table.column(t, "x1")), Enum.max(Table.column(t, "y1"))} == {300, 200}

    # A chord's center is the plot's whatever its size.
    small = layout(%{kind: "chord", links: "l"}, graph(), [], size: {300, 200})
    big = layout(%{kind: "chord", links: "l"}, graph(), [], size: {600, 200})
    assert Layout.context(small).frame.center == [150.0, 100.0]
    assert Layout.context(big).frame.center == [300.0, 100.0]
    assert Table.size(small.layout.outputs["groups"]) == 3
  end

  # coords-layout-hit-rule
  @tag verifies: ["spec/03-coordinates.md#coords-layout-hit-rule"]
  test "a pick on a node emits its identity and on a link its source and target; the group's item key on a node outlines its links; the summary names the layout's kind with node and link counts and a hierarchy's depth",
    do: coords_layout_hit_rule()

  defp coords_layout_hit_rule do
    model = layout(%{kind: "sankey", links: "l"}, graph(), [], sync: "ops")
    gesture = fn row -> %{kind: :pick, instance: "net-1", time: @t0, row: row} end
    {:ok, node} = Layout.gesture(model, gesture.(%{"id" => "b", "value" => 3}))
    assert node.identity == %{"id" => "b"}

    {:ok, link} =
      Layout.gesture(model, gesture.(%{"source" => "a", "target" => "c", "value" => 3}))

    assert link.identity == %{"source" => "a", "target" => "c"}
    assert Layout.invert(model, {10, 10}) == :none

    assert Layout.local(model) == %{"ops.item" => :identity}
    links = model.layout.outputs["links"]

    for i <- Layout.linked(model, "c"),
        do:
          assert(
            "c" in [
              Enum.at(Table.column(links, "source"), i),
              Enum.at(Table.column(links, "target"), i)
            ]
          )

    assert length(Layout.linked(model, "c")) == 2

    assert Layout.summary(model) == %{kind: "Sankey diagram", nodes: 3, links: 3}

    assert Layout.summary(layout(%{kind: "tree", nodes: "h"}, hierarchy())) == %{
             kind: "tree diagram",
             nodes: 4,
             links: 3,
             depth: 2
           }

    sunburst =
      layout(%{kind: "partition", nodes: "h"}, hierarchy(), [
        Inputs.layer("arc", %{}, nil, output: "nodes")
      ])

    assert Layout.summary(sunburst).kind == "sunburst"
  end

  # -- facet (§10) -------------------------------------------------------------------------

  defp facet(node, layers, opts \\ []) do
    frame =
      Map.merge(
        %{
          kind: "facet",
          facet: node,
          scales: %{"x" => %{kind: :linear}, "y" => %{kind: :linear}},
          axes: [%{scale: "x", side: :bottom}]
        },
        Keyword.get(opts, :frame, %{})
      )

    {:ok, model} =
      Facet.realize(
        frame,
        Inputs.inputs(layers, Keyword.get(opts, :slots, %{})),
        [name: "grid", size: {600, 400}] ++ Keyword.drop(opts, [:frame, :slots])
      )

    model
  end

  defp rows,
    do:
      Inputs.layer("line", %{"x" => "t", "y" => "v"}, [
        {"t", :number, [1, 2, 3, 4]},
        {"v", :number, [1, 9, 3, 4]},
        {"g", :category, ["a", "a", "b", "c"]}
      ])

  # coords-facet-owns-rule
  @tag verifies: ["spec/03-coordinates.md#coords-facet-owns-rule"]
  test "a facet names by, columns and an inner model defaulting to cartesian; any registered model can be the inner one; a facet of a facet is refused at its path",
    do: coords_facet_owns_rule()

  defp coords_facet_owns_rule do
    model = facet(%{by: "g", columns: 2}, [rows()])
    assert {model.inner, model.panel_model.name} == {:cartesian, :cartesian}

    {:ok, registry} = Coordinates.registry([Macaw.Frame.Test.Models])

    grid =
      facet(%{by: "g", model: "grid"}, [rows()],
        registry: registry,
        frame: %{scales: %{"step" => %{kind: :linear}}, axes: []}
      )

    assert grid.panel_model.name == :grid

    polar =
      facet(%{by: "g", model: "polar"}, [rows()],
        frame: %{scales: %{"angle" => %{kind: :linear}}, axes: []}
      )

    assert polar.panel_model.name == :polar

    path = [:frames, "grid"]

    assert Facet.validate(%{facet: %{by: "g", model: "facet"}}, %{path: path}) == [
             {path ++ [:facet, :model], {:invalid_for, :facet}}
           ]

    assert Facet.validate(%{facet: %{by: "g", model: "spiral"}}, %{path: path}) == [
             {path ++ [:facet, :model], {:unknown, :coordinates, "spiral"}}
           ]

    assert {:error, [{[:frames, "grid", :facet, :model], {:invalid_for, :facet}}]} =
             Facet.realize(%{facet: %{by: "g", model: "facet"}}, %{}, name: "grid")
  end

  # coords-facet-panels-rule
  @tag verifies: ["spec/03-coordinates.md#coords-facet-panels-rule"]
  test "panels are the distinct by values in first-appearance order, one with nothing delivered; they tile in columns; every panel shares inferred domains; a geographic facet fits once; each panel holds its inner furniture and layers and its title by declared name; the legend is drawn once; row keys are ordinals before the panel is taken",
    do: coords_facet_panels_rule()

  defp coords_facet_panels_rule do
    model =
      facet(%{by: "g", columns: 2}, [rows()],
        frame: %{
          scales: %{
            "x" => %{kind: :linear},
            "y" => %{kind: :linear},
            "color" => %{kind: :ordinal, domain: ["k"]}
          },
          legend: %{scale: "color"}
        }
      )

    assert model.panels == ["a", "b", "c"]

    assert Enum.map(Facet.panels(model), &{&1.x, &1.y}) == [
             {0.0, 0.0},
             {270.0, 0.0},
             {0.0, 175.0}
           ]

    assert facet(%{by: "g"}, []).panels == [nil]

    # Shared domains: every panel's inner scale infers over all the rows.
    assert model.panel_model.scales["y"].domain == [1, 9]
    assert model.panel_model.plot == %{width: 270.0, height: 175.0}

    # A geographic facet fits all panels' points once.
    points = %{"s" => Inputs.slot([{"lon", :number, [-10, 10]}, {"lat", :number, [0, 5]}])}

    geo =
      facet(%{by: "g", model: "geographic"}, [rows()],
        slots: points,
        frame: %{
          scales: %{},
          axes: [],
          projection: %{type: "mercator"},
          fit: %{slot: "s", fields: ["lon", "lat"]}
        }
      )

    assert geo.panel_model.projection.scale != 150

    # Each panel holds the inner furniture, its layers and its title by declared name.
    layer = Macaw.Draw.IR.Element.group([], attrs: %{class: "layer"})
    {:ok, groups} = Facet.panel_groups(model, %{"a" => [layer]}, names: %{"a" => "Alpha"})
    [first | _] = groups
    assert first.attrs.class == "mw-panel"

    assert Enum.map(first.children, &(&1.attrs[:class] || &1.content)) == [
             "layer",
             "mw-axis mw-axis-bottom",
             "Alpha"
           ]

    # The legend is drawn once, over the whole plot, outside the panels.
    {:ok, drawn} = Facet.furniture(model, [])
    assert Enum.count(drawn, &(&1.attrs[:class] == "mw-legend")) == 1
    assert Enum.count(drawn, &(&1.attrs[:class] == "mw-panel")) == 3

    # Row keys are the layer's realized rows' ordinals: panel b's one row is ordinal 2.
    b_rows = for {g, i} <- Enum.with_index(Table.column(rows().table, "g")), g == "b", do: i
    assert b_rows == [2]
  end

  # coords-facet-hit-rule
  @tag verifies: ["spec/03-coordinates.md#coords-facet-hit-rule"]
  test "a point resolves to its panel then to the inner model; a brush on one panel writes the one window and draws on all; the summary names small multiples, the field and the count",
    do: coords_facet_hit_rule()

  defp coords_facet_hit_rule do
    design = %{frames: %{"grid" => %{}}, interaction: %{brush: :x}}
    model = facet(%{by: "g", columns: 2}, [rows()], design: design)

    model = %{
      model
      | panel_model: %{
          model.panel_model
          | writes_from: %{model.panel_model.writes_from | interaction: %{brush: :x}}
        }
    }

    {:ok, {"b", {x, _y}}} = Facet.invert(model, {270 + 90, 50})
    assert_in_delta x, 2.0, 1.0e-9
    assert Facet.invert(model, {10_000, 0}) == :none

    assert Facet.writes(model) == %{"window" => :window}
    {:ok, brush} = Facet.gesture(model, %{kind: :brush, instance: "g", time: @t0, from: 1, to: 3})
    assert {brush.name, brush.element.frame} == {"brush", "grid"}
    band = Macaw.Frame.Writes.follow(model.panel_model, {:brush, brush.value})
    assert band.attrs.class == "mw-brush"

    assert Facet.summary(model) == %{kind: "small multiples of chart", by: "g", panels: 3}
  end
end
