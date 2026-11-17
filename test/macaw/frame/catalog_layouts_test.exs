defmodule Macaw.Frame.CatalogLayoutsTest do
  # The first cut's hierarchies and graphs (spec/13 §5): layout frames whose layers lay
  # out their slot by the frame's spatial steps, each over its fixture (spec/14 §1).
  use ExUnit.Case, async: true

  alias Macaw.Data.{Delivery, Schema}
  alias Macaw.Draw.Layout.{Hierarchy, Tree}
  alias Macaw.Frame.{Catalog, Fixtures}
  alias Macaw.Frame.Test.{Contrast, Host}

  @size {700, 450}

  # visualize's preset test hierarchy (`@tree_hierarchy`), one row per node.
  @hierarchy [
    {"root", nil, nil},
    {"a", "root", nil},
    {"a1", "a", 10},
    {"a2", "a", 20},
    {"b", "root", 30},
    {"c", "root", nil},
    {"c1", "c", 5},
    {"c2", "c", 0}
  ]

  defp store do
    {:ok, store} = Catalog.store([])
    store
  end

  defp fixture(name) do
    {:ok, fixture} = Fixtures.get(name)
    fixture
  end

  defp refixture(name, changes) do
    fixture = fixture(name)
    bind = Map.merge(fixture.site["bind"], Keyword.get(changes, :bind, %{}))
    {:ok, design} = Catalog.place(%{"ref" => fixture.catalog, "bind" => bind}, store())
    fixture = %{fixture | settings: %{"design" => design}}

    case Keyword.fetch(changes, :rows) do
      {:ok, {slot, rows, schema, binding}} ->
        %{
          fixture
          | deliveries: %{slot => Delivery.new!(rows)},
            schemas: %{slot => Schema.new!(schema)},
            bindings: %{slot => binding}
        }

      :error ->
        fixture
    end
  end

  # visualize's hierarchy as the nodes slot: its names as ids and labels, its values.
  defp visualize_nodes do
    rows =
      for {id, parent, value} <- @hierarchy,
          do: %{"id" => id, "parent" => parent, "label" => id, "value" => value}

    schema = %{
      "id" => %{type: :category, identity: true},
      "parent" => %{type: :category},
      "label" => %{type: :text},
      "value" => %{type: :number}
    }

    {"nodes", rows, schema,
     %{"id" => "id", "parent" => "parent", "label" => "label", "value" => "value"}}
  end

  defp value(fixture, size \\ @size),
    do: Host.value(fixture, context_opts: [size: size, mode: :socketless])

  defp svg(value), do: value.drawing.svg
  defp count(text, pattern), do: length(Regex.scan(pattern, text))

  defp layer_group(svg, i) do
    case Regex.run(
           ~r/<g class="mw-layer[^"]*"[^>]*data-layer="#{i}".*?(?=<g class="mw-layer |<g aria-hidden|$)/s,
           svg
         ) do
      [group] -> group
      nil -> ""
    end
  end

  defp attr_numbers(group, tag, names) do
    for attrs <- Regex.scan(~r/<#{tag} ([^>]*)>/, group, capture: :all_but_first),
        do:
          Enum.map(names, fn n ->
            number(Regex.run(~r/\b#{n}="([^"]*)"/, hd(attrs), capture: :all_but_first))
          end)
  end

  defp number([text]) do
    {n, _} = Float.parse(text)
    n
  end

  # A path's points: each command's end point and control points, an arc's end point
  # alone (its radii and flags are no point).
  defp points(d) do
    ~r/([MLCQAZmlcqaz])([^MLCQAZmlcqaz]*)/
    |> Regex.scan(d, capture: :all_but_first)
    |> Enum.flat_map(fn [command, args] ->
      ns = numbers(args)

      case String.upcase(command) do
        "A" -> ns |> Enum.chunk_every(7, 7, :discard) |> Enum.map(&Enum.take(&1, -2))
        "Z" -> []
        _other -> Enum.chunk_every(ns, 2, 2, :discard)
      end
    end)
  end

  defp numbers(d),
    do:
      ~r/-?[\d.]+(?:e-?\d+)?/ |> Regex.scan(d) |> Enum.map(fn [n] -> elem(Float.parse(n), 0) end)

  defp close?(a, b),
    do: length(a) == length(b) and Enum.all?(Enum.zip(a, b), fn {x, y} -> abs(x - y) < 0.01 end)

  defp summary(fixture, value), do: Host.render(value, fixture)

  defp paths(group),
    do: Enum.map(Regex.scan(~r/<path [^>]*\bd="([^"]*)"/, group, capture: :all_but_first), &hd/1)

  # catalogs-tree-rule
  @tag verifies: ["spec/13-catalogs.md#catalogs-tree-rule"]
  test "charts.tree lays out a tree or a cluster in either orientation with curved, elbow or straight links, fills internal nodes, labels leaves outward, and with visualize's fixture matches the tree_diagram preset's paths and circles",
    do: catalogs_tree_rule()

  defp catalogs_tree_rule do
    out = svg(value(fixture("charts.tree")))
    # Eleven links, four internal nodes filled, eight leaves labeled to their right.
    assert count(layer_group(out, 0), ~r/<path /) == 11
    internal = layer_group(out, 1)
    leaves = layer_group(out, 2)
    assert count(internal, ~r/<circle /) == 4 and internal =~ ~s(fill="var(--mw-series-1)
    assert count(leaves, ~r/<circle /) == 8 and leaves =~ ~s(fill="var(--mw-background)
    assert count(leaves, ~r/text-anchor="start"/) == 8
    assert count(internal, ~r/text-anchor="end"/) == 4

    assert summary(fixture("charts.tree"), value(fixture("charts.tree"))) =~
             "12 nodes, 11 links, depth 2."

    # Each link shape, both layouts and the vertical orientation draw.
    for link <- ~w(curve elbow line),
        layout <- ~w(tree cluster),
        orientation <- ~w(horizontal vertical) do
      drawn =
        value(
          refixture("charts.tree",
            bind: %{"link" => link, "layout" => layout, "orientation" => orientation}
          )
        )

      assert drawn.faults == []
      assert count(layer_group(svg(drawn), 0), ~r/<path /) == 11
      if link == "line", do: refute(layer_group(svg(drawn), 0) =~ "C")
    end

    cluster = refixture("charts.tree", bind: %{"layout" => "cluster"})
    assert summary(cluster, value(cluster)) =~ "Dendrogram"

    # visualize's tree_diagram preset on its fixture at its 800 x 600 and its margins:
    # the same tidy tree over the 560 x 560 plot, laid across for horizontal.
    preset = refixture("charts.tree", rows: visualize_nodes())
    drawn = svg(value(preset, {800, 600}))
    ids = Enum.map(@hierarchy, &elem(&1, 0))
    parents = Enum.map(@hierarchy, &elem(&1, 1))
    {:ok, root, []} = Hierarchy.stratify(ids, parents, [])
    {:ok, tree} = Tree.new(size: {560, 560})
    laid = Tree.generate(tree, Hierarchy.count(root))
    nodes = Tree.columns(laid, :nodes, [])

    expected =
      Enum.zip(nodes["y"], nodes["x"]) |> Enum.map(fn {x, y} -> [x, y] end) |> Enum.sort()

    circles =
      (attr_numbers(layer_group(drawn, 1), "circle", ~w(cx cy)) ++
         attr_numbers(layer_group(drawn, 2), "circle", ~w(cx cy)))
      |> Enum.sort()

    assert close?(List.flatten(circles), List.flatten(expected))

    links = Tree.columns(laid, :links, shape: :curve, orientation: :horizontal)
    want = links["path"] |> Enum.map(&numbers(Macaw.Draw.IR.Path.to_string(&1))) |> Enum.sort()
    got = layer_group(drawn, 0) |> paths() |> Enum.map(&numbers/1) |> Enum.sort()
    assert close?(List.flatten(got), List.flatten(want))
  end

  # catalogs-treemap-rule
  @tag verifies: ["spec/13-catalogs.md#catalogs-treemap-rule"]
  test "charts.treemap tiles the leaves by value with padding and the tile method, colors each by its branch, truncates contrast labels to their cells and draws none on a cell shorter than the font",
    do: catalogs_treemap_rule()

  defp catalogs_treemap_rule do
    out = svg(value(fixture("charts.treemap")))
    cells = attr_numbers(layer_group(out, 0), "rect", ~w(x y width height))
    assert length(cells) == 8

    # Areas follow the leaves' values: the database's is five times the cache's.
    area = fn [_x, _y, w, h] -> w * h end
    by_area = cells |> Enum.map(area) |> Enum.sort()
    assert_in_delta List.last(by_area) / hd(by_area), 60 / 12, 1.0

    # Three branches, three fills; labels contrast-inked.
    fills =
      Regex.scan(~r/<rect [^>]*fill="(var\(--mw-series-\d)/, layer_group(out, 0),
        capture: :all_but_first
      )

    assert fills |> Enum.uniq() |> length() == 3
    assert Contrast.failures(out, Macaw.Layers.Theme.default()) == []

    # Padding and the tile method reach the step: no gap without padding, slices in a row.
    tight = svg(value(refixture("charts.treemap", bind: %{"padding" => 0, "tile" => "slice"})))
    rows = attr_numbers(layer_group(tight, 0), "rect", ~w(x y width height))
    assert rows |> Enum.map(fn [x, _y, w, _h] -> {x, w} end) |> Enum.uniq() |> length() == 1

    # A small plot truncates labels; a cell shorter than the font draws none.
    small = svg(value(fixture("charts.treemap"), {140, 60}))

    labels =
      Regex.scan(~r/class="mw-layer-label"[^>]*>([^<]*)</, small, capture: :all_but_first)
      |> Enum.map(&hd/1)

    assert Enum.any?(labels, &String.ends_with?(&1, "…")) or length(labels) < 8
    flat = svg(value(fixture("charts.treemap"), {700, 16}))
    assert Contrast.labels_drawn(flat) < Contrast.labels_drawn(out)
  end

  # catalogs-partition-rule
  @tag verifies: ["spec/13-catalogs.md#catalogs-partition-rule"]
  test "charts.partition draws a sunburst of arcs on the partition's own angles and radii or an icicle of rects, below the root and only positive values, with truncated contrast labels; the sunburst matches the sunburst_chart preset's arcs on visualize's fixture",
    do: catalogs_partition_rule()

  defp catalogs_partition_rule do
    sunburst = value(fixture("charts.partition"))
    out = svg(sunburst)
    # Eleven nodes below the root, as arcs in a polar frame; the icicle draws none.
    assert count(layer_group(out, 0), ~r/<path /) == 11
    refute out =~ ~s(data-layer="1")
    assert sunburst.drawing.models["main"].name == :polar
    assert Contrast.failures(out, Macaw.Layers.Theme.default()) == []

    icicle_fixture = refixture("charts.partition", bind: %{"shape" => "icicle"})
    icicle = value(icicle_fixture)
    assert icicle.drawing.models["main"].name == :cartesian
    assert count(layer_group(svg(icicle), 1), ~r/<rect /) == 11
    refute svg(icicle) =~ ~s(data-layer="0")
    assert summary(icicle_fixture, icicle) =~ "Icicle"
    assert summary(fixture("charts.partition"), sunburst) =~ "Sunburst"

    # visualize's sunburst_chart preset at 600 x 600: the partition of size [2π, 300],
    # c2's zero value and the root left out, each arc over its own angles and radii.
    preset = refixture("charts.partition", rows: visualize_nodes())
    drawn = svg(value(preset, {600, 600}))
    ids = Enum.map(@hierarchy, &elem(&1, 0))
    parents = Enum.map(@hierarchy, &elem(&1, 1))
    values = Enum.map(@hierarchy, &(elem(&1, 2) || 0))
    {:ok, root, []} = Hierarchy.stratify(ids, parents, [])
    root = Hierarchy.sum(root, &Enum.at(values, &1.data))
    {:ok, partition} = Macaw.Draw.Layout.Partition.new(size: {2 * :math.pi(), 300})

    nodes =
      Macaw.Draw.Layout.Partition.columns(
        Macaw.Draw.Layout.Partition.generate(partition, root),
        :nodes,
        []
      )

    arc =
      Macaw.Draw.Shape.Arc.new()
      |> Macaw.Draw.Shape.Arc.inner_radius(& &1.inner_radius)
      |> Macaw.Draw.Shape.Arc.outer_radius(& &1.outer_radius)
      |> Macaw.Draw.Shape.Arc.start_angle(& &1.start_angle)
      |> Macaw.Draw.Shape.Arc.end_angle(& &1.end_angle)

    want =
      for i <- 0..(length(nodes["x0"]) - 1),
          nodes["depth"] |> Enum.at(i) > 0,
          nodes["value"] |> Enum.at(i) > 0 do
        datum = %{
          start_angle: Enum.at(nodes["x0"], i),
          end_angle: Enum.at(nodes["x1"], i),
          inner_radius: Enum.at(nodes["y0"], i),
          outer_radius: Enum.at(nodes["y1"], i)
        }

        numbers(Macaw.Draw.Shape.Arc.generate(arc, datum))
      end

    got = layer_group(drawn, 0) |> paths() |> Enum.map(&numbers/1)
    assert length(got) == 6
    assert close?(got |> Enum.sort() |> List.flatten(), want |> Enum.sort() |> List.flatten())
  end

  # catalogs-pack-rule
  @tag verifies: ["spec/13-catalogs.md#catalogs-pack-rule"]
  test "charts.pack draws translucent group circles and branch-colored leaves with labels hidden where they don't fit",
    do: catalogs_pack_rule()

  defp catalogs_pack_rule do
    out = svg(value(fixture("charts.pack")))
    groups = layer_group(out, 0)
    leaves = layer_group(out, 1)
    assert count(groups, ~r/<circle /) == 4
    assert groups =~ ~s(fill-opacity="0.3") and groups =~ "--mw-grid"
    assert count(leaves, ~r/<circle /) == 8

    assert Regex.scan(~r/<circle [^>]*fill="(var\(--mw-series-\d)/, leaves,
             capture: :all_but_first
           )
           |> Enum.uniq()
           |> length() == 3

    assert Contrast.labels_drawn(out) == 8
    assert Contrast.failures(out, Macaw.Layers.Theme.default()) == []

    small = svg(value(fixture("charts.pack"), {160, 120}))
    assert Contrast.labels_drawn(small) < 8
  end

  # catalogs-sankey-rule
  @tag verifies: ["spec/13-catalogs.md#catalogs-sankey-rule"]
  test "charts.sankey draws ribbons colored by their source under node rects, labels each node outside its rect toward the nearer edge, and names a Sankey diagram with its counts and total",
    do: catalogs_sankey_rule()

  defp catalogs_sankey_rule do
    fixture = fixture("charts.sankey")
    drawn = value(fixture)
    out = svg(drawn)
    ribbons = layer_group(out, 0)
    assert count(ribbons, ~r/<path /) == 7
    # Ribbons are drawn first, under the rects, each in its source node's color.
    [first_ribbon | _] = Regex.split(~r/data-layer="1"/, out)
    assert first_ribbon =~ "mw-layer-path"

    gas =
      Regex.scan(~r/<rect [^>]*fill="([^"]*)"/, layer_group(out, 1), capture: :all_but_first)
      |> Enum.map(&hd/1)

    assert gas |> Enum.uniq() |> length() == 4

    for color <-
          Regex.scan(~r/<path [^>]*fill="(var\(--mw-series-\d)/, ribbons, capture: :all_but_first)
          |> Enum.map(&hd/1),
        do: assert(Enum.any?(gas, &String.starts_with?(&1, color)))

    # A node with flows out is labeled right of its rect, a sink left of its.
    sources = layer_group(out, 1)
    sinks = layer_group(out, 2)
    assert count(sources, ~r/class="mw-layer-label"/) == 4
    assert count(sinks, ~r/class="mw-layer-label"/) == 3

    for {group, anchor} <- [{sources, "start"}, {sinks, "end"}] do
      for [x, label_x] <- label_beside(group),
          do: assert(if(anchor == "start", do: label_x > x, else: label_x < x))

      assert group =~ ~s(text-anchor="#{anchor}")
    end

    assert summary(fixture, drawn) =~ "Sankey diagram"
    assert summary(fixture, drawn) =~ "7 nodes, 7 flows, total 295."
  end

  # Each rect's edge the label is beside and the label's x: the right edge for a label
  # anchored start, the left for one anchored end.
  defp label_beside(group) do
    rects = attr_numbers(group, "rect", ~w(x width))
    labels = attr_numbers(group, "text", ~w(x))

    for {[x, w], [lx]} <- Enum.zip(rects, labels) do
      if group =~ ~s(text-anchor="start"), do: [x + w, lx], else: [x, lx]
    end
  end

  # catalogs-chord-rule
  @tag verifies: ["spec/13-catalogs.md#catalogs-chord-rule"]
  test "charts.chord draws group arcs on the ring and ribbons ending on its inner edge at the groups' angles about one center, labels groups outward inside the plot by the ring rule, and names a chord diagram",
    do: catalogs_chord_rule()

  defp catalogs_chord_rule do
    fixture = fixture("charts.chord")
    drawn = value(fixture)
    out = svg(drawn)
    # Four groups and five chords (api and db call each other: one chord), drawn about
    # the plot's center.
    groups = layer_group(out, 1)
    assert count(groups, ~r/<path /) == 4
    assert count(layer_group(out, 0), ~r/<path /) == 5

    # The polar frame draws about its origin, the plot's center.
    plot = drawn.drawing.models["main"].plot
    {cx, cy} = {0, 0}
    radius = min(plot.width, plot.height) / 2

    # Every ribbon point lies inside the ring, every group point on or inside its radius.
    for d <- paths(layer_group(out, 0)) ++ paths(groups),
        [x, y] <- points(d),
        do: assert(:math.sqrt(:math.pow(x - cx, 2) + :math.pow(y - cy, 2)) <= radius + 1.0)

    # Labels sit outward, inside the plot.
    for [x, y] <- attr_numbers(groups, "text", ~w(x y)) do
      assert abs(x) <= plot.width / 2 + 40 and abs(y) <= plot.height / 2 + 40
      assert :math.sqrt(:math.pow(x - cx, 2) + :math.pow(y - cy, 2)) > radius
    end

    assert count(groups, ~r/class="mw-layer-label"/) == 4
    assert summary(fixture, drawn) =~ "Chord diagram"
  end

  # catalogs-force-graph-rule
  @tag verifies: ["spec/13-catalogs.md#catalogs-force-graph-rule"]
  test "charts.force_graph runs one force layout per realization shared by links and nodes, warm across deliveries and cold in a printout, with links ending at their nodes and contrast labels hidden where they don't fit",
    do: catalogs_force_graph_rule()

  defp catalogs_force_graph_rule do
    fixture = fixture("charts.force_graph")
    first = value(fixture)
    out = svg(first)
    nodes = attr_numbers(layer_group(out, 1), "circle", ~w(cx cy))
    assert length(nodes) == 7

    # Each link ends at two of the nodes: one layout read by both layers.
    for d <- paths(layer_group(out, 0)) do
      [x0, y0 | rest] = numbers(d)
      [y1, x1 | _] = Enum.reverse(rest)

      for {x, y} <- [{x0, y0}, {x1, y1}],
          do:
            assert(Enum.any?(nodes, fn [nx, ny] -> abs(nx - x) < 0.01 and abs(ny - y) < 0.01 end))
    end

    # Warm: a second delivery of the graph starts where the first left it; a printout
    # (a fresh value) is cold and equal to the first.
    sims = fn value ->
      for {_group, %{} = graphs} <- value.layouts || %{},
          not is_struct(graphs),
          {_key, %{simulation: %Macaw.Draw.Layout.Force{} = sim}} <- graphs,
          do: sim
    end

    # One simulation for the links and the nodes.
    assert [cold] = sims.(first)

    other =
      Delivery.new!(
        Enum.drop(
          Delivery.table(fixture.deliveries["links"])
          |> elem(1)
          |> Macaw.Data.Table.rows()
          |> elem(1),
          -1
        )
      )

    again = Macaw.Frame.Value.delivery(first, "links", other)
    assert [warm] = sims.(again)
    # Warm: the next delivery's nodes start where the last left them, so a node kept moves
    # little; a printout (a fresh value) is cold and equal to the first.
    [_ | _] = moved = attr_numbers(layer_group(svg(again), 1), "circle", ~w(cx cy))

    assert Enum.zip(Enum.sort(moved), Enum.sort(nodes))
           |> Enum.all?(fn {[a, b], [c, d]} -> abs(a - c) + abs(b - d) < 80 end)

    assert warm != cold
    assert svg(value(fixture)) == out

    # Labels hidden where they don't fit; none drawn without show_labels.
    assert Contrast.failures(out, Macaw.Layers.Theme.default()) == []
    tiny = svg(value(refixture("charts.force_graph", bind: %{"node_radius" => 3})))
    assert Contrast.labels_drawn(tiny) < Contrast.labels_drawn(out)
    bare = svg(value(refixture("charts.force_graph", bind: %{"show_labels" => false})))
    assert Contrast.labels_drawn(bare) == 0
    assert count(bare, ~r/<circle /) == 7
  end
end
