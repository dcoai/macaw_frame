defmodule Macaw.Frame.TransformsTest do
  # The frame's spatial steps (spec/04 §7.1, §7.2): Macaw.Data.Transform members of
  # Macaw.Frame.Package, run through Macaw.Data.Operations with the frame's context.
  use ExUnit.Case, async: true

  alias Macaw.Data.{Operations, Table}
  alias Macaw.Draw.Geo.Path, as: GeoPath
  alias Macaw.Draw.Geo.Projection
  alias Macaw.Draw.IR
  alias Macaw.Draw.Layout.{Hierarchy, Treemap}
  alias Macaw.Frame.{Layers, Transforms}

  @context %{frame: %{width: 200, height: 100, center: [100, 50]}}

  defp registry do
    {:ok, registry} = Layers.operations([])
    registry
  end

  defp apply_steps(steps, rows, context \\ @context),
    do: Operations.apply(registry(), steps, rows, context)

  defp rows(steps, rows, context \\ @context) do
    {:ok, table} = apply_steps(steps, rows, context)
    Table.rows!(table)
  end

  defp hierarchy do
    [
      %{"id" => "r", "parent" => nil, "v" => nil},
      %{"id" => "a", "parent" => "r", "v" => nil},
      %{"id" => "b", "parent" => "r", "v" => 3},
      %{"id" => "a1", "parent" => "a", "v" => 1},
      %{"id" => "a2", "parent" => "a", "v" => 2}
    ]
  end

  defp flows do
    [
      %{"s" => "a", "t" => "b", "v" => 3},
      %{"s" => "a", "t" => "c", "v" => 1},
      %{"s" => "b", "t" => "c", "v" => 2}
    ]
  end

  defp points do
    for(i <- 0..11, do: %{"x" => rem(i * 37, 200), "y" => rem(i * 23, 100), "w" => i + 1}) ++
      [%{"x" => nil, "y" => 3, "w" => 1}, %{"x" => "far", "y" => 4, "w" => 1}]
  end

  defp grid do
    for y <- 0..6, x <- 0..6, do: %{"v" => 10 - abs(x - 3) - abs(y - 3)}
  end

  defp orthographic do
    {:ok, projection} = Projection.new(:orthographic, scale: 50, translate: {100, 50})
    projection
  end

  defp places do
    [
      %{"name" => "front", "lon" => 0, "lat" => 0},
      %{"name" => "back", "lon" => 180, "lat" => 0},
      %{"name" => "bad", "lon" => "east", "lat" => 1},
      %{"name" => "none", "lon" => nil, "lat" => 1}
    ]
  end

  defp square do
    %{"type" => "Polygon", "coordinates" => [[[-5, -5], [-5, 5], [5, 5], [5, -5], [-5, -5]]]}
  end

  defp regions do
    [
      %{"name" => "near", "shape" => square()},
      %{"name" => "point", "shape" => {10, 10}},
      %{"name" => "junk", "shape" => 42}
    ]
  end

  # Every spatial step over a fixture, with every output: what the spatial rule is held to.
  defp fixtures do
    geo = Map.put(@context, :projection, orthographic())

    hierarchies =
      for op <- ~w(tree cluster pack partition treemap),
          output <- if(op in ~w(tree cluster pack), do: ~w(nodes links), else: ~w(nodes)),
          do: {%{"op" => op, "field" => "v", "output" => output}, hierarchy(), @context}

    graphs =
      for {op, outputs} <- [
            {"chord", ~w(groups chords)},
            {"sankey", ~w(nodes links)},
            {"force", ~w(nodes links)}
          ],
          output <- outputs,
          do:
            {%{"op" => op, "fields" => ["s", "t"], "field" => "v", "output" => output}, flows(),
             @context}

    pixels =
      for {op, outputs} <- [
            {"delaunay", ~w(triangles hull)},
            {"voronoi", ~w(cells edges)},
            {"hexbin", ~w(cells points)}
          ],
          output <- outputs,
          do: {%{"op" => op, "fields" => ["x", "y"], "output" => output}, points(), @context}

    hierarchies ++
      graphs ++
      pixels ++
      [
        {%{"op" => "density_2d", "fields" => ["x", "y"], "field" => "w", "thresholds" => 3},
         points(), @context},
        {%{"op" => "contour", "field" => "v", "size" => [7, 7], "thresholds" => [6, 8]}, grid(),
         @context},
        {%{"op" => "contour", "field" => "v", "size" => [7, 7], "bounds" => [-10, -5, 10, 5]},
         grid(), @context},
        {%{"op" => "projection", "fields" => ["lon", "lat"]}, places(), geo},
        {%{"op" => "projection", "field" => "shape"}, regions(), geo},
        {%{"op" => "tree", "field" => "v"}, [], @context},
        {%{"op" => "sankey", "fields" => ["s", "t"], "field" => "v"}, [], @context}
      ]
  end

  # layers-pipeline-map-rule
  @tag verifies: ["spec/04-layer-kinds.md#layers-pipeline-map-rule"]
  test "every visualize op resolves in the registry to the macaw_data operation or the frame transform of the table; data steps declare no needs and spatial steps declare theirs; a spatial step in a derived source is refused with its need",
    do: layers_pipeline_map_rule()

  defp layers_pipeline_map_rule do
    registry = registry()
    data = Macaw.Data.Operations.__members__()

    data_ops = ~w(filter take window sort fold bin spectrum sum aggregate stack lttb m4)

    for op <- data_ops do
      assert {:ok, module} = Operations.transform(registry, op)
      assert module in data and module.name() == op
      assert module.needs() == []
    end

    spatial = %{
      "tree" => {Transforms.Tree, [:frame]},
      "cluster" => {Transforms.Cluster, [:frame]},
      "pack" => {Transforms.Pack, [:frame]},
      "partition" => {Transforms.Partition, [:frame]},
      "treemap" => {Transforms.Treemap, [:frame]},
      "chord" => {Transforms.Chord, [:frame]},
      "sankey" => {Transforms.Sankey, [:frame]},
      "force" => {Transforms.Force, [:frame]},
      "contour" => {Transforms.Contour, [:frame]},
      # visualize's `density`, named `density_2d` (#56).
      "density_2d" => {Transforms.Density, [:frame]},
      "hexbin" => {Transforms.Hexbin, [:frame]},
      "delaunay" => {Transforms.Delaunay, [:frame]},
      "voronoi" => {Transforms.Voronoi, [:frame]},
      "projection" => {Transforms.Projection, [:projection]}
    }

    for {op, {module, needs}} <- spatial do
      assert Operations.transform(registry, op) == {:ok, module}
      assert module in Macaw.Frame.Package.__members__()
      assert module.needs() == needs
    end

    assert function_exported?(Transforms.Force, :prepare, 3)

    # `lttb`'s `n` and `m4`'s `width` are frame-bound: "plot" is the frame's width.
    assert {:ok, [%{"n" => 200}, %{"width" => 200}]} =
             Operations.validate(
               registry,
               [
                 %{op: "lttb", fields: ["t", "v"], n: "plot"},
                 %{op: "m4", fields: ["t", "v"], width: "plot"}
               ],
               @context
             )

    # A derived source has no frame: a spatial step there is refused with its need, and a
    # data step is not.
    for {op, {module, [need]}} <- spatial do
      node = minimal(op)
      assert {:error, faults} = Operations.validate(registry, [node], %{})
      assert {[0, "op"], {:needs, need}} in faults, "#{op}: #{inspect(faults)}"
      assert {:ok, [_]} = Operations.validate(registry, [node], Map.put(@context, need, nil))
      assert module.name() == op
    end

    assert {:ok, _} = Operations.validate(registry, [%{"op" => "filter", "field" => "v"}], %{})
  end

  defp minimal(op) when op in ~w(chord sankey force),
    do: %{"op" => op, "fields" => ["s", "t"], "field" => "v"}

  defp minimal(op) when op in ~w(delaunay voronoi hexbin density_2d),
    do: %{"op" => op, "fields" => ["x", "y"]}

  defp minimal("contour"), do: %{"op" => "contour", "field" => "v", "size" => [3, 3]}
  defp minimal("projection"), do: %{"op" => "projection", "fields" => ["lon", "lat"]}
  defp minimal(op), do: %{"op" => op}

  # layers-pipeline-spatial-rule
  @tag verifies: ["spec/04-layer-kinds.md#layers-pipeline-spatial-rule"]
  test "each spatial step answers visualize's rows with string column names and Macaw.Draw.IR.Path paths, refuses a malformed hierarchy or an unknown node as a fault at its option, keeps clipped rows with nils, drops bad coordinates, and its outputs agree with its run on every fixture",
    do: layers_pipeline_spatial_rule()

  defp layers_pipeline_spatial_rule do
    registry = registry()

    for {node, rows, context} <- fixtures() do
      {:ok, input} = Table.from(rows)
      assert {:ok, output} = Operations.apply(registry, [node], input, context), inspect(node)

      # Its outputs agree with its run: names, order and types.
      assert Operations.outputs(registry, [node], Operations.columns(input), context) ==
               {:ok, Operations.columns(output)},
             inspect(node)

      # Every column a string, a path column :term holding IR paths.
      assert Enum.all?(Table.names(output), &is_binary/1)

      if "path" in Table.names(output) do
        assert Table.column_type(output, "path") == :term
        assert Enum.all?(Table.column(output, "path"), &(is_nil(&1) or is_struct(&1, IR.Path)))
      end

      rows != [] && assert(Table.size(output) > 0, inspect(node))
    end

    # visualize's rows: a hierarchy's nodes in pre-order with depth, height, value, the
    # branch they descend from and their positions; a treemap's as the layout lays them.
    nodes = rows([%{"op" => "treemap", "field" => "v"}], hierarchy())
    assert Enum.map(nodes, & &1["id"]) == ~w(r a a1 a2 b)
    assert Enum.map(nodes, & &1["branch"]) == [nil, 0, 0, 0, 1]
    assert Enum.map(nodes, & &1["value"]) == [6, 3, 1, 2, 3]
    assert Enum.map(nodes, & &1["depth"]) == [0, 1, 2, 2, 1]

    {:ok, root, []} =
      Hierarchy.stratify(
        Enum.map(hierarchy(), & &1["id"]),
        Enum.map(hierarchy(), & &1["parent"]),
        []
      )

    {:ok, treemap} = Treemap.new(size: {200, 100})
    values = List.to_tuple(Enum.map(hierarchy(), & &1["v"]))
    laid = Treemap.generate(treemap, Hierarchy.sum(root, &(elem(values, &1.data) || 0)))
    drawn = Treemap.columns(laid, :nodes, [])
    assert Enum.map(nodes, & &1["x1"]) == drawn["x1"]

    # A malformed hierarchy is a fault at `by`; an id given twice at `id`.
    for {broken, reason} <- [
          {[%{"id" => "r", "parent" => nil}, %{"id" => "x", "parent" => "nobody"}],
           {:no_node, "nobody"}},
          {[%{"id" => "r", "parent" => nil}, %{"id" => "s", "parent" => ""}], {:two_roots, "s"}},
          {[
             %{"id" => "r", "parent" => nil},
             %{"id" => "x", "parent" => "y"},
             %{"id" => "y", "parent" => "x"}
           ], {:cycle, "x"}},
          {[%{"id" => "x", "parent" => "y"}, %{"id" => "y", "parent" => "x"}], :no_root}
        ] do
      assert apply_steps([%{"op" => "tree"}], broken) ==
               {:error, [{[0, "by"], {:hierarchy, reason}}]}
    end

    assert apply_steps([%{"op" => "pack"}], [
             %{"id" => "r", "parent" => nil},
             %{"id" => "r", "parent" => "r"}
           ]) ==
             {:error, [{[0, "id"], {:hierarchy, {:duplicate, "r"}}}]}

    # A flow naming a node the nodes table lacks is a fault at `fields`.
    nodes_table = %{sources: %{"people" => [%{"id" => "a"}, %{"id" => "b"}]}}

    for op <- ~w(chord sankey force) do
      node = %{"op" => op, "fields" => ["s", "t"], "field" => "v", "nodes" => "people"}

      assert apply_steps([node], flows(), Map.merge(@context, nodes_table)) ==
               {:error, [{[0, "fields"], {:unknown_node, "c"}}]}
    end

    # A clipped row keeps its place with nils; bad coordinates are dropped.
    geo = Map.put(@context, :projection, orthographic())
    placed = rows([%{"op" => "projection", "fields" => ["lon", "lat"]}], places(), geo)
    assert Enum.map(placed, & &1["name"]) == ~w(front back)
    assert [%{"x" => 100.0, "y" => 50.0}, %{"x" => nil, "y" => nil}] = placed

    shapes = rows([%{"op" => "projection", "field" => "shape"}], regions(), geo)
    assert Enum.map(shapes, & &1["name"]) == ~w(near point)
    assert [%{"path" => %IR.Path{}}, %{"path" => nil, "x" => x}] = shapes
    assert is_number(x)

    # The pixel steps drop a nil or non-numeric point.
    cells = rows([%{"op" => "voronoi", "fields" => ["x", "y"]}], points())
    assert length(cells) == 12
    binned = rows([%{"op" => "hexbin", "fields" => ["x", "y"], "output" => "points"}], points())
    assert length(binned) == 12
  end

  # -- each step ---------------------------------------------------------------------------

  test "a tree's links are parent–child pairs with both ends and a path of its orientation and shape" do
    links = rows([%{"op" => "tree", "output" => "links", "link" => "line"}], hierarchy())

    assert Enum.map(links, &{&1["source"], &1["target"]}) == [
             {"r", "a"},
             {"r", "b"},
             {"a", "a1"},
             {"a", "a2"}
           ]

    for link <- links do
      assert link["path"].commands == [{:M, link["x0"], link["y0"]}, {:L, link["x1"], link["y1"]}]
    end

    [first | _] =
      rows(
        [%{"op" => "cluster", "output" => "links", "orientation" => "horizontal"}],
        hierarchy()
      )

    assert [{:M, y0, x0}, {:C, _, _, _, _, _, _}] = first["path"].commands
    assert {x0, y0} == {first["x0"], first["y0"]}
  end

  test "a hierarchy counts its leaves without a field, sizes to the node's size and pads a pack" do
    counted = rows([%{"op" => "partition"}], hierarchy())
    assert hd(counted)["value"] == 3

    [root | _] = rows([%{"op" => "pack", "size" => [40, 40], "padding" => 2}], hierarchy())
    assert {root["x"], root["y"], root["r"]} == {20.0, 20.0, 20.0}

    assert {:error, [{[0, "output"], _}]} =
             apply_steps([%{"op" => "treemap", "output" => "links"}], hierarchy())

    assert apply_steps([%{"op" => "tree", "field" => "parent"}], hierarchy()) ==
             {:error, [{[0, "field"], {:reads, :number}}]}
  end

  test "a chord's groups and ribbons are about the frame's center, its radius from size" do
    groups = rows([%{"op" => "chord", "fields" => ["s", "t"], "field" => "v"}], flows())
    assert Enum.map(groups, & &1["id"]) == ~w(a b c)
    assert Enum.map(groups, & &1["value"]) == [4, 2, 0]

    small = %{"op" => "chord", "fields" => ["s", "t"], "field" => "v", "size" => [20, 20]}
    [%{"path" => %IR.Path{commands: [{:M, x, _} | _]}} | _] = rows([small], flows())
    # The group starts at 12 o'clock on the ring of radius 10 about the frame's center.
    assert_in_delta x, 100, 1.0e-9
  end

  test "a sankey's nodes and links come from Macaw.Draw.Layout.Sankey, a nodes table ordering the nodes" do
    nodes =
      rows([%{"op" => "sankey", "fields" => ["s", "t"], "field" => "v", "padding" => 0}], flows())

    assert Enum.map(nodes, &{&1["id"], &1["layer"]}) == [{"a", 0}, {"b", 1}, {"c", 2}]

    context =
      Map.put(@context, :sources, %{"n" => [%{"id" => "c"}, %{"id" => "b"}, %{"id" => "a"}]})

    node = %{"op" => "sankey", "fields" => ["s", "t"], "field" => "v", "nodes" => "n"}
    assert Enum.map(rows([node], flows(), context), & &1["id"]) == ~w(c b a)

    assert apply_steps([%{node | "nodes" => "absent"}], flows(), context) ==
             {:error, [{[0, "nodes"], {:unknown, :source, "absent"}}]}

    links =
      rows(
        [%{"op" => "sankey", "fields" => ["s", "t"], "field" => "v", "output" => "links"}],
        flows()
      )

    assert Enum.map(links, & &1["value"]) == [3, 1, 2]
  end

  test "a force layout is one simulation per graph, prepared once, its seeds where a node row places them" do
    node = %{"op" => "force", "fields" => ["s", "t"]}
    {:ok, table} = Table.from(flows())
    {:ok, [checked]} = Operations.validate(registry(), [node], @context)
    {:ok, [links]} = Operations.validate(registry(), [Map.put(node, "output", "links")], @context)

    prepared = Transforms.Force.prepare([checked, links], table, @context)
    assert map_size(prepared) == 1
    context = Map.put(@context, :prepared, prepared)

    nodes = Table.rows!(Transforms.Force.run(checked, table, context))
    ends = Table.rows!(Transforms.Force.run(links, table, context))
    at = Map.new(nodes, &{&1["id"], {&1["x"], &1["y"]}})
    assert Enum.all?(ends, &(at[&1["source"]] == {&1["x0"], &1["y0"]}))

    # A cold run is a pure function of the graph: the prepared layout is the one it lays.
    assert Table.rows!(Transforms.Force.run(checked, table, @context)) == nodes

    # Warm: from the last layout, a few ticks, not 300.
    warm = Transforms.Force.prepare([checked], table, Map.put(@context, :warm, prepared))
    [%{simulation: before}] = Map.values(prepared)
    [%{simulation: after_}] = Map.values(warm)
    assert after_.alpha > before.alpha

    # A node row with numeric x and y starts there.
    seeded =
      Map.put(@context, :sources, %{
        "n" => [%{"id" => "a", "x" => 0, "y" => 0}, %{"id" => "b"}, %{"id" => "c"}]
      })

    {:ok, [with_nodes]} = Operations.validate(registry(), [Map.put(node, "nodes", "n")], seeded)
    [%{simulation: sim}] = Map.values(Transforms.Force.prepare([with_nodes], table, seeded))
    assert length(sim.nodes) == 3
  end

  test "delaunay triangulates the kept points, its vertices input rows; the hull is one closed path" do
    triangles = rows([%{"op" => "delaunay", "fields" => ["x", "y"]}], points())

    assert Enum.all?(
             triangles,
             &(length(&1["vertices"]) == 3 and Enum.all?(&1["vertices"], fn v -> v < 12 end))
           )

    [hull] = rows([%{"op" => "delaunay", "fields" => ["x", "y"], "output" => "hull"}], points())
    assert List.last(hull["path"].commands) == :Z

    assert rows(
             [%{"op" => "delaunay", "fields" => ["x", "y"], "output" => "hull"}],
             Enum.take(points(), 2)
           ) == []
  end

  test "voronoi cells keep their rows and are bounded by the plot; edges are segments" do
    cells = rows([%{"op" => "voronoi", "fields" => ["x", "y"]}], points())
    assert Enum.map(cells, & &1["index"]) == Enum.to_list(0..11)

    for cell <- cells, {:L, x, y} <- cell["path"].commands do
      assert x >= -1.0e-9 and x <= 200 + 1.0e-9 and y >= -1.0e-9 and y <= 100 + 1.0e-9
    end

    edges = rows([%{"op" => "voronoi", "fields" => ["x", "y"], "output" => "edges"}], points())
    assert edges != []
  end

  test "hexbin counts every kept point once, its cells hexagons of its radius" do
    cells = rows([%{"op" => "hexbin", "fields" => ["x", "y"], "radius" => 30}], points())
    assert Enum.sum(Enum.map(cells, & &1["count"])) == 12
    assert Enum.all?(cells, &(length(&1["path"].commands) == 7))
  end

  test "a contour's rings stretch to the plot, or with bounds are geographic polygons a projection draws" do
    stretched =
      rows([%{"op" => "contour", "field" => "v", "size" => [7, 7], "thresholds" => [6]}], grid())

    assert [%{"value" => 6, "path" => %IR.Path{commands: commands}}] = stretched

    for {:L, x, y} <- commands, do: assert(x >= 0 and x <= 200 and y >= 0 and y <= 100)

    bounded = %{
      "op" => "contour",
      "field" => "v",
      "size" => [7, 7],
      "thresholds" => [6],
      "bounds" => [-30, -30, 30, 30]
    }

    [%{"geometry" => geometry}] = rows([bounded], grid())
    assert geometry["type"] == "Polygon"

    # Wound as an exterior ring: projected, it encloses its own small area, not the sphere.
    {:ok, path} = GeoPath.new(projection: elem(Projection.new(:equirectangular, scale: 100), 1))
    # Its bounds are the 60° by 60° it spans, about 105 px a side; wound the other way it
    # would be the rest of the sphere, the whole map's 628 by 314.
    [x0, y0, x1, y1] = GeoPath.bounds(path, geometry)
    assert x1 - x0 < 110 and y1 - y0 < 110

    # A following projection step draws the rings on a map.
    geo = Map.put(@context, :projection, orthographic())

    assert [%{"path" => %IR.Path{}}] =
             rows([bounded, %{"op" => "projection", "field" => "geometry"}], grid(), geo)

    assert apply_steps([%{"op" => "contour", "field" => "v", "size" => [5, 5]}], grid()) ==
             {:error, [{[0, "size"], {:length, 25}}]}
  end

  test "density contours the weighted points over the plot" do
    light =
      rows([%{"op" => "density_2d", "fields" => ["x", "y"], "thresholds" => [1.0e-5]}], points())

    heavy =
      rows(
        [
          %{
            "op" => "density_2d",
            "fields" => ["x", "y"],
            "field" => "w",
            "thresholds" => [1.0e-5]
          }
        ],
        points()
      )

    assert light != [] and heavy != []
    assert Enum.all?(light, &(&1["value"] == 1.0e-5))
  end

  # data-spatial-names
  @tag verifies: ["spec/05-data-and-state.md#data-spatial-names"]
  test "no spatial step of the frame's package is named as an operation or an aggregate of macaw_data's own registry; the two-dimensional density is density_2d and draws the same rings" do
    data = Operations.registry()
    taken = MapSet.new(Operations.transforms(data) ++ Operations.aggregates(data))

    for module <- Transforms.all() do
      refute MapSet.member?(taken, module.name()),
             "#{inspect(module)}'s step #{inspect(module.name())} is a macaw_data operation's name"
    end

    assert Operations.transform(registry(), "density_2d") == {:ok, Transforms.Density}

    # The rings are the estimator's own over the plot, unchanged by the name.
    rings =
      rows([%{"op" => "density_2d", "fields" => ["x", "y"], "thresholds" => [1.0e-5]}], points())

    {:ok, estimate} = Macaw.Draw.Contour.Density.new(size: {200, 100}, thresholds: [1.0e-5])
    kept = for %{"x" => x, "y" => y} <- points(), is_integer(x), do: {x, y}
    xs = Enum.map(kept, &elem(&1, 0))
    ys = Enum.map(kept, &elem(&1, 1))

    expected =
      Macaw.Draw.Contour.Density.columns(
        Macaw.Draw.Contour.Density.compute(estimate, xs, ys, nil)
      )

    assert Enum.map(rings, & &1["path"]) == expected["path"]
    assert Enum.map(rings, & &1["value"]) == expected["value"]
  end

  test "a projection step without a projection in its context answers its need, never raises" do
    assert Transforms.Projection.run(
             %{"fields" => ["lon", "lat"], "field" => nil},
             Table.from!(places()),
             %{}
           ) ==
             {:error, {"op", {:needs, :projection}}}

    assert Transforms.Tree.run(
             hd(elem(Operations.validate(registry(), [%{"op" => "tree"}], @context), 1)),
             Table.from!(hierarchy()),
             %{}
           ) ==
             {:error, {"op", {:needs, :frame}}}
  end
end
