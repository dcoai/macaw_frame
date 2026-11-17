defmodule Macaw.Frame.SecondCutKindsTest do
  # The second cut's chart and map kinds and their spatial steps (spec/04 §5.1, §5.3): each
  # kind's contract, the layer kit over its fixtures, the statistics it reads from
  # macaw_data's operations, the flow's arcs and geodesics, and the parallel, funnel and
  # point-cluster steps.
  # Synchronous: the layer kit traces calls, which contends with the async tests that trace.
  use ExUnit.Case, async: false

  alias Macaw.Data.{Operations, Table}
  alias Macaw.Draw.Geo.Projection
  alias Macaw.Draw.IR.Path
  alias Macaw.Frame.{Layers, LayerKit, Pipeline}
  alias Macaw.Frame.Layers.{Box, Candle, Flow, Interval, Polyline, Segment, Violin}
  alias Macaw.Frame.Test.{LayerDraw, SecondCutFixtures}
  alias Macaw.Frame.Transforms.{Funnel, MonthOutline, Parallel, PointCluster, Ridge}

  @context %{frame: %{width: 200, height: 100, center: [100, 50]}}

  # Each chart kind's contract (spec/04 §5.1): its channels with the required ones, the
  # models it draws in, and its budget at a width.
  @charts [
    {Box, ~w(x q1 median q3 lo hi series), ~w(x q1 median q3), &__MODULE__.half/1},
    {Violin, ~w(x y density series), ~w(x y density), &__MODULE__.four/1},
    {Candle, ~w(x open high low close), ~w(x open high low close), &__MODULE__.third/1},
    {Interval, ~w(x lo hi y series), ~w(lo hi), &__MODULE__.whole/1},
    {Segment, ~w(x0 y0 x1 y1 series), ~w(x0 y0 x1 y1), &__MODULE__.whole/1},
    {Polyline, ~w(dimension value id), ~w(dimension value id), &__MODULE__.whole/1}
  ]

  @doc false
  def half(w), do: ceil(w / 2)
  @doc false
  def third(w), do: ceil(w / 3)
  @doc false
  def four(w), do: 4 * w
  @doc false
  def whole(w), do: w

  defp registry do
    {:ok, registry} = Layers.operations([])
    registry
  end

  defp kit(kind) do
    name = Atom.to_string(kind.name())
    LayerKit.check(kind, fixtures: SecondCutFixtures.of(name))
  end

  # layers-second-charts-rule
  @tag verifies: ["spec/04-layer-kinds.md#layers-second-charts-rule"]
  test "layers-second-charts-rule" do
    for {kind, channels, required, budget} <- @charts do
      declared = kind.channels()
      assert Enum.map(declared, & &1.name) == channels, inspect(kind)
      assert for(c <- declared, c.required == true, do: c.name) == required, inspect(kind)

      for w <- [1, 320, 640, 641, 1280],
          do: assert(kind.budget(%{}, w) == budget.(w), "#{inspect(kind)} at #{w}")

      assert kind.models() != :any or kind == Segment

      assert {:ok, ^kind} =
               Layers.fetch(elem(Layers.registry([]), 1), Atom.to_string(kind.name()))

      assert kit(kind) == [], Enum.map_join(kit(kind), "\n", &LayerKit.format/1)
    end

    # An interval's x or y: one is required, and the other is the bar's across.
    assert Enum.find(Interval.channels(), &(&1.name == "x")).required == {:one_of, ["x", "y"]}

    # The statistics are macaw_data's operations, read as columns: the box aggregate's
    # quartiles and whiskers draw where its summary puts them.
    readings =
      for {c, vs} <- [{"a", [1, 2, 4, 5, 6, 9, 30]}, {"b", [3, 4, 4, 6]}], v <- vs, do: {c, v}

    summaries =
      for c <- ["a", "b"] do
        values = for {^c, v} <- readings, do: v
        {:ok, box} = Operations.aggregate(registry(), "box", values, %{})
        Map.merge(%{"c" => c}, Map.new(box, fn {k, v} -> {Atom.to_string(k), v} end))
      end

    frame = %{
      kind: "cartesian",
      scales: %{
        "x" => %{kind: :band, domain: ["a", "b"]},
        "y" => %{kind: :linear, domain: [0, 40]}
      }
    }

    node = %{
      kind: "box",
      channels: %{
        "x" => "c",
        "q1" => "q1",
        "median" => "median",
        "q3" => "q3",
        "lo" => "low",
        "hi" => "high"
      }
    }

    {group, _svg, _layer, model} =
      LayerDraw.draw(node, Enum.map(summaries, &Map.delete(&1, "outliers")), frame)

    y = model.scales["y"]

    for {summary, box} <- Enum.zip(summaries, LayerDraw.keyed(group)) do
      [rect] = LayerDraw.of_type(box, :rect)
      assert_in_delta rect.attrs.y, Macaw.Draw.Scale.apply(y, summary["q3"]), 1.0e-9

      assert_in_delta rect.attrs.y + rect.attrs.height,
                      Macaw.Draw.Scale.apply(y, summary["q1"]),
                      1.0e-9

      ends = for line <- LayerDraw.of_type(box, :line), do: line.attrs.y1
      assert Macaw.Draw.Scale.apply(y, summary["low"]) in ends
      assert Macaw.Draw.Scale.apply(y, summary["high"]) in ends
    end

    # The outlier 30 is the summary's, beyond the fences; the box draws none of its own.
    assert hd(summaries)["outliers"] == [30]

    # The violin reads the density operation's points: one path per category with two
    # points per estimate row, mirrored about the band's center.
    [density] = SecondCutFixtures.of("violin") |> Enum.take(1)
    {group, _svg, _layer, _model} = LayerDraw.draw(density.layer, density.rows, density.model)
    paths = LayerDraw.of_type(group, :path)
    assert length(paths) == 2
    assert Enum.all?(paths, &(Path.command_count(&1.path) == 2 * 12 + 1))

    # The candle reads a bucket's first, max, min and last, macaw_data's aggregates.
    ticks = for i <- 0..11, do: %{"t" => div(i, 4), "p" => 10 + rem(i * 7, 5)}

    buckets =
      for {as, fun} <- [{"o", "first"}, {"h", "max"}, {"l", "min"}, {"c", "last"}] do
        step = %{"op" => "aggregate", "by" => "t", "field" => "p", "fn" => fun, "as" => as}
        {:ok, table} = Operations.apply(registry(), [step], ticks)
        Table.rows!(table)
      end
      |> Enum.zip_with(fn parts -> Enum.reduce(parts, &Map.merge/2) end)

    assert length(buckets) == 3
    assert hd(buckets) == %{"t" => 0, "o" => 10, "h" => 14, "l" => 10, "c" => 11}

    {group, _svg, _layer, _model} =
      LayerDraw.draw(
        %{
          kind: "candle",
          channels: %{"x" => "t", "open" => "o", "high" => "h", "low" => "l", "close" => "c"}
        },
        buckets,
        %{
          kind: "cartesian",
          scales: %{
            "x" => %{kind: :linear, domain: [-1, 3]},
            "y" => %{kind: :linear, domain: [0, 20]}
          }
        }
      )

    assert length(LayerDraw.keyed(group)) == 3

    # No kind computes a statistic: none of their modules reaches an aggregate or the
    # operations, so a kind given readings that are not a statistic draws them as given.
    for kind <- [Box, Violin, Candle, Interval, Segment, Polyline, Flow] do
      source = kind.module_info(:compile)[:source] |> to_string() |> File.read!()
      refute source =~ ~r/Aggregates|Operations\.(aggregate|apply)|Statistics/, inspect(kind)
    end
  end

  # layers-second-charts-rule
  @tag verifies: ["spec/04-layer-kinds.md#layers-second-charts-rule"]
  test "the parallel step places each dimension through its own scale from its extent, and the funnel step centers each stage's width by its share of the greatest" do
    rows =
      for {id, a, b} <- [{"p", 1, 100}, {"q", 3, 300}, {"r", 2, nil}],
          do: %{"id" => id, "a" => a, "b" => b}

    steps = [%{"op" => "fold", "fields" => ["a", "b"]}, %{"op" => "parallel"}]
    {:ok, placed} = Operations.apply(registry(), steps, rows, @context)
    pixels = for row <- Table.rows!(placed), do: {row["id"], row["key"], row["y"]}

    # Each dimension spans the plot's height, its low at the bottom: 1..3 and 100..300
    # land alike though their units differ.
    assert {"p", "a", 100.0} in pixels and {"q", "a", 0.0} in pixels
    assert {"p", "b", 100.0} in pixels and {"q", "b", 0.0} in pixels
    assert {"r", "a", 50.0} in pixels

    zero = [%{"op" => "fold", "fields" => ["a"]}, %{"op" => "parallel", "normalize" => "zero"}]
    {:ok, zeroed} = Operations.apply(registry(), zero, rows, @context)

    for {row, y} <- Enum.zip(Table.rows!(zeroed), [100 - 100 / 3, 0.0, 100 - 200 / 3]),
        do: assert_in_delta(row["y"], y, 1.0e-9)

    assert Parallel.needs() == [:frame] and Funnel.needs() == [:frame]

    assert {:error, [{[0, "op"], {:needs, :frame}}]} =
             Operations.validate(registry(), [%{"op" => "parallel"}], %{})

    stages =
      for {s, v} <- [{"visit", 200}, {"cart", 100}, {"buy", 20}, {"none", nil}],
          do: %{"s" => s, "v" => v}

    {:ok, funnel} =
      Operations.apply(
        registry(),
        [%{"op" => "funnel", "field" => "v", "neck" => 0.2}],
        stages,
        @context
      )

    assert for(row <- Table.rows!(funnel), do: {row["x0"], row["x1"], row["share"]}) == [
             {0.0, 200.0, 1.0},
             {50.0, 150.0, 0.5},
             {80.0, 120.0, 0.1},
             {nil, nil, nil}
           ]

    for {module, node} <- [
          {Parallel, %{"op" => "parallel"}},
          {Funnel, %{"op" => "funnel", "field" => "v"}}
        ] do
      {:ok, [checked]} = Operations.validate(registry(), [node], @context)
      input = if module == Parallel, do: placed, else: funnel
      {:ok, out} = Operations.apply(registry(), [node], input, @context)
      assert Operations.columns(out) == module.outputs(checked, Operations.columns(input))
    end
  end

  # layers-second-charts-rule
  @tag verifies: ["spec/04-layer-kinds.md#layers-second-charts-rule"]
  test "the ridge step places each series' baseline at the bottom of its band down the plot and its top by the greatest density, and the month outline step closes a stepped path around each month's cells" do
    # Two series of a density, the greatest density 4: a 100-pixel plot of two bands with
    # one band's overlap is three steps of 100 / 3, the first band starting one step down.
    rows =
      for {s, d} <- [{"a", 1}, {"a", 4}, {"b", 2}, {"b", nil}],
          do: %{"series" => s, "density" => d}

    ridge = %{"op" => "ridge", "field" => "density", "by" => "series"}
    {:ok, ridged} = Operations.apply(registry(), [ridge], rows, @context)
    step = 100 / 3

    expected = [
      {2 * step, 2 * step - 1 / 4 * 2 * step},
      {2 * step, 0.0},
      {100.0, 100.0 - 2 / 4 * 2 * step},
      {100.0, nil}
    ]

    for {row, {base, top}} <- Enum.zip(Table.rows!(ridged), expected) do
      assert_in_delta row["baseline"], base, 1.0e-9
      if top, do: assert_in_delta(row["top"], top, 1.0e-9), else: assert(row["top"] == nil)
    end

    # No overlap: each ridge rises one band, the first band at the plot's top.
    {:ok, flat} = Operations.apply(registry(), [Map.put(ridge, "overlap", 0)], rows, @context)
    assert Enum.map(Table.rows!(flat), & &1["baseline"]) == [50.0, 50.0, 100.0, 100.0]
    assert Enum.at(Table.rows!(flat), 1)["top"] == 0.0

    # Days of two months over three weeks: the first month from its week's third day.
    days =
      for {w, d, m} <- [
            {1, 3, 1},
            {1, 4, 1},
            {1, 7, 1},
            {2, 1, 1},
            {2, 2, 2},
            {2, 7, 2},
            {3, 1, 2}
          ],
          do: %{"week" => w, "weekday" => d, "month" => m}

    outline = %{"op" => "month_outline"}
    {:ok, outlined} = Operations.apply(registry(), [outline], days, @context)
    [jan, feb] = Table.rows!(outlined)
    assert jan["month"] == 1 and feb["month"] == 2
    {cw, rh} = {200 / 3, 100 / 7}

    # January: from week 1's third day to week 2's first, eight corners; February from
    # week 2's second day to week 3's first.
    corners = [
      {cw, 0.0},
      {2 * cw, 0.0},
      {2 * cw, rh},
      {cw, rh},
      {cw, 100.0},
      {0.0, 100.0},
      {0.0, 2 * rh},
      {cw, 2 * rh}
    ]

    assert length(points(jan["path"])) == length(corners)

    for {{x, y}, {ex, ey}} <- Enum.zip(points(jan["path"]), corners) do
      assert_in_delta x, ex, 1.0e-9
      assert_in_delta y, ey, 1.0e-9
    end

    assert hd(points(feb["path"])) == {2 * cw, 0.0}
    assert List.last(jan["path"].commands) == :Z

    assert Ridge.needs() == [:frame] and MonthOutline.needs() == [:frame]

    for {module, node, input} <- [{Ridge, ridge, rows}, {MonthOutline, outline, days}] do
      {:ok, [checked]} = Operations.validate(registry(), [node], @context)
      {:ok, out} = Operations.apply(registry(), [node], input, @context)
      {:ok, table} = Operations.apply(registry(), [], input)
      assert Operations.columns(out) == module.outputs(checked, Operations.columns(table))
    end
  end

  defp points(%Path{commands: commands}) do
    for {letter, x, y} <- commands, letter in [:M, :L], do: {x * 1.0, y * 1.0}
  end

  # layers-second-maps-rule
  @tag verifies: ["spec/04-layer-kinds.md#layers-second-maps-rule"]
  test "layers-second-maps-rule" do
    assert kit(Flow) == [], Enum.map_join(kit(Flow), "\n", &LayerKit.format/1)
    assert Flow.models() == [:geographic, :cartesian]

    # One arc per placed row, from its projected origin to its destination, its width the
    # value.
    [flows | _] = SecondCutFixtures.of("flow")
    {group, _svg, _layer, _model} = LayerDraw.draw(flows.layer, flows.rows, flows.model)
    arcs = LayerDraw.of_type(group, :path)
    placed = Enum.reject(flows.rows, &is_nil(&1["x0"]))
    assert length(arcs) == length(placed)

    for {arc, row} <- Enum.zip(arcs, placed) do
      assert [{:M, x0, y0}, {:Q, _cx, _cy, x1, y1}] = arc.path.commands
      assert {x0, y0, x1, y1} == {row["x0"], row["y0"], row["x1"], row["y1"]}
      assert arc.style.stroke_width == (row["v"] || 2)
    end

    # With great_circle, the geodesic is sampled before projecting: two points on one
    # parallel bow poleward, the arc's middle north of the parallel, and two points on the
    # equator stay on it.
    frame = %{kind: "geographic", projection: %{type: "mercator"}}

    node = %{
      kind: "flow",
      channels: %{"x0" => "x0", "y0" => "y0", "x1" => "x1", "y1" => "y1"},
      options: %{"great_circle" => true}
    }

    probe =
      LayerDraw.model(
        frame,
        node,
        LayerDraw.table([%{"x0" => 0, "y0" => 0, "x1" => 0, "y1" => 0}])
      )

    at = fn lon, lat -> Projection.project(probe.projection, lon, lat) end

    rows =
      for {{lon0, lat0}, {lon1, lat1}} <- [{{-60, 50}, {60, 50}}, {{-40, 0}, {40, 0}}] do
        {x0, y0} = at.(lon0, lat0)
        {x1, y1} = at.(lon1, lat1)
        %{"x0" => x0, "y0" => y0, "x1" => x1, "y1" => y1}
      end

    {group, _svg, _layer, model} = LayerDraw.draw(node, rows, frame)
    [north, equator] = LayerDraw.of_type(group, :path)
    assert length(north.path.commands) == 33
    {:L, mx, my} = Enum.at(north.path.commands, 16)
    {_lon, lat} = Projection.invert(model.projection, mx, my)
    # The geodesic's vertex between two points of one parallel: tan φ = tan 50° / cos 60°.
    vertex = :math.atan(:math.tan(50 * :math.pi() / 180) / 0.5) * 180 / :math.pi()
    assert_in_delta lat, vertex, 1.0e-6

    {_x, y} = at.(0, 0)
    assert Enum.all?(equator.path.commands, fn {_c, _x, py} -> abs(py - y) < 1.0e-6 end)

    # The cluster step groups pixel points within its radius by a grid-and-merge pass: two
    # near points are one cluster, a far one its own; a cluster's members are its points'
    # identities in row order.
    points = [
      %{"id" => "a", "x" => 10, "y" => 10},
      %{"id" => "b", "x" => 30, "y" => 12},
      %{"id" => "c", "x" => 150, "y" => 80},
      %{"id" => "d", "x" => nil, "y" => 80},
      %{"id" => "e", "x" => 41, "y" => 9}
    ]

    context = Map.put(@context, :projection, nil)
    step = %{"op" => "point_cluster", "id" => "id", "radius" => 40}
    {:ok, clusters} = Operations.apply(registry(), [step], points, context)

    assert Table.rows!(clusters) == [
             %{"x" => 27.0, "y" => 31 / 3, "count" => 3, "members" => ["a", "b", "e"]},
             %{"x" => 150.0, "y" => 80.0, "count" => 1, "members" => ["c"]}
           ]

    {:ok, tight} = Operations.apply(registry(), [%{step | "radius" => 15}], points, context)
    assert Table.size(tight) == 3
    assert PointCluster.needs() == [:frame, :projection]

    # At the view's zoom: the points projected at a closer zoom spread apart, so a radius
    # that held them as one cluster holds them apart; and a view change re-runs the step.
    cities =
      for {id, lon, lat} <- [{"x", 2.35, 48.85}, {"y", 2.5, 48.9}, {"z", 13.4, 52.5}],
          do: %{"id" => id, "lon" => lon, "lat" => lat}

    track = [
      %{"op" => "projection", "fields" => ["lon", "lat"]},
      %{"op" => "point_cluster", "id" => "id", "radius" => 40}
    ]

    {:ok, far} = Projection.new(:mercator, scale: 100, translate: {100, 50})
    {:ok, near} = Projection.new(:mercator, scale: 20_000, translate: {100, 50})
    pipeline = Pipeline.new(registry())
    table = Table.from!(cities)

    run = fn pipeline, projection ->
      Pipeline.run(
        pipeline,
        [%{steps: track, table: table}],
        %{@context | frame: @context.frame} |> Map.put(:projection, projection)
      )
    end

    {[{:ok, wide}], pipeline} = run.(pipeline, far)
    {[{:ok, _wide}], again} = run.(pipeline, far)
    assert Pipeline.last(again) == %{ran: 0, reused: 2}
    {[{:ok, zoomed}], moved} = run.(again, near)
    assert Pipeline.last(moved).ran == 2
    assert Table.size(wide) == 1 and Table.size(zoomed) == 3
  end

  # -- diagram kinds (spec/04 §5.2) --------------------------------------------------------

  alias Macaw.Draw.IR.Element
  alias Macaw.Frame.Layer
  alias Macaw.Frame.Layers.{Edge, Grid, Lane, Node}
  alias Macaw.Frame.Test.{DiagramFixtures, DiagramHost}

  # Each diagram kind's contract (spec/04 §5.2): its channels with the required ones.
  @diagrams [
    {Node, ~w(x y width height label shape series), ~w(x y width height label)},
    {Edge, ~w(path label head tail line series), ~w(path)},
    {Lane, ~w(y0 y1 x0 x1 label series), ~w(y0 y1 label)},
    {Grid, ~w(x0 x1 label series), ~w(x0 x1)}
  ]

  defp diagram_kit(kind),
    do: LayerKit.check(kind, fixtures: DiagramFixtures.of(Atom.to_string(kind.name())))

  # The group a kind draws over rows in a layout frame of 200 x 120.
  defp drawn(kind, layer, rows) do
    table = if is_struct(rows, Table), do: rows, else: Table.from!(rows)
    model = LayerDraw.model(%{kind: "layout"}, layer, table)
    {:ok, checked} = Layer.checked(layer, kind: kind)
    {:ok, group} = kind.draw(Map.put(checked, "frame", "main"), table, model)
    group
  end

  defp elements(%Element{children: children} = element),
    do: [element | Enum.flat_map(children || [], &elements/1)]

  defp texts(group), do: for(%Element{type: :text, content: c} <- elements(group), do: c)

  # layers-second-diagrams-rule
  @tag verifies: ["spec/04-layer-kinds.md#layers-second-diagrams-rule"]
  test "layers-second-diagrams-rule" do
    for {kind, channels, required} <- @diagrams do
      declared = kind.channels()
      assert Enum.map(declared, & &1.name) == channels, inspect(kind)
      assert for(c <- declared, c.required == true, do: c.name) == required, inspect(kind)
      for w <- [1, 320, 1280], do: assert(kind.budget(%{}, w) == w)
      refute kind.bend?()

      assert {:ok, ^kind} =
               Layers.fetch(elem(Layers.registry([]), 1), Atom.to_string(kind.name()))

      assert diagram_kit(kind) == [], Enum.map_join(diagram_kit(kind), "\n", &LayerKit.format/1)
    end

    # A node draws its shape at the layout's box: every shape of the vocabulary, a spelling
    # it lacks the option's shape; its label inside, wrapped and cut to the box.
    shapes =
      ~w(rect round stadium circle diamond hexagon parallelogram cylinder actor note nowhere)

    rows =
      for {shape, i} <- Enum.with_index(shapes),
          do: %{
            "x" => 40 + i * 20,
            "y" => 60,
            "width" => 40,
            "height" => 40,
            "label" => "a label far too long for its box to hold",
            "shape" => shape
          }

    layer = %{
      kind: "node",
      channels: Map.new(~w(x y width height label shape), &{&1, &1}),
      options: %{"shape" => "hexagon"}
    }

    group = drawn(Node, layer, rows)
    classes = for %Element{style: %{class: "node " <> c}} <- elements(group), do: c
    assert classes == Enum.map(shapes, &"node-#{&1}") |> List.replace_at(-1, "node-hexagon")
    assert Enum.any?(texts(group), &String.ends_with?(&1, "…"))
    refute "a label far too long for its box to hold" in texts(group)

    # A node of several lines is compartmented: a rule under its title, its body set from
    # the box's left edge.
    class = %{
      "x" => 100,
      "y" => 100,
      "width" => 120,
      "height" => 80,
      "label" => "Order\n+id\n+total()"
    }

    group = drawn(Node, %{layer | options: %{}}, [Map.put(class, "shape", "rect")])
    assert [%Element{}] = for(%Element{type: :line} = e <- elements(group), do: e)
    assert texts(group) == ["Order", "+id", "+total()"]

    # An edge strokes its route with its line's dash, its head at the route's end and its
    # tail at its start, each pointing along the route, and its label at the midpoint on a
    # background box.
    path = Path.new() |> Path.move_to(10, 50) |> Path.line_to(110, 50)
    edge_layer = %{kind: "edge", channels: Map.new(~w(path label head tail line), &{&1, &1})}

    edge =
      drawn(Edge, edge_layer, [
        %{
          "path" => path,
          "label" => "go",
          "head" => "arrow",
          "tail" => "diamond",
          "line" => "dashed"
        }
      ])

    [route, tail, head, box, _text] =
      for %Element{type: t} = e <- elements(edge), t in [:path, :rect, :text], do: e

    assert route.style.stroke_dasharray == "6 4"
    assert {:M, 110, 50} = hd(head.path.commands)
    assert {:M, 10, 50} = hd(tail.path.commands)
    assert box.attrs.x < 60 and box.attrs.x + box.attrs.width > 60
    assert texts(edge) == ["go"]

    # Every marker of the vocabulary draws; an unknown spelling is the default arrow.
    count = fn marker ->
      row = %{"path" => path, "label" => nil, "head" => marker, "tail" => nil, "line" => nil}
      length(elements(drawn(Edge, edge_layer, [row])))
    end

    bare = count.("none")

    for marker <-
          ~w(arrow open diamond open_diamond circle cross one zero_or_one one_or_many zero_or_many),
        do: assert(count.(marker) > bare, marker)

    assert count.("nowhere") == count.("arrow")

    # A lane is a horizontal band with its header, or with x0 and x1 a vertical header and
    # its lifeline; a grid column is a rule at x0 and its header over the column.
    lane =
      drawn(Lane, %{kind: "lane", channels: Map.new(~w(y0 y1 label), &{&1, &1})}, [
        %{"y0" => 20, "y1" => 80, "label" => "ops"}
      ])

    assert for(%Element{type: :rect, attrs: a} <- elements(lane), do: a.width) == [200.0, 120.0]

    life =
      drawn(
        Lane,
        %{
          kind: "lane",
          channels: Map.new(~w(y0 y1 x0 x1 label), &{&1, &1}),
          options: %{"header" => 30}
        },
        [
          %{"y0" => 10, "y1" => 200, "x0" => 50, "x1" => 110, "label" => "api"}
        ]
      )

    assert for(%Element{type: :line, attrs: a} <- elements(life), do: {a.x1, a.y1, a.y2}) == [
             {80.0, 40.0, 200.0}
           ]

    grid =
      drawn(Grid, %{kind: "grid", channels: Map.new(~w(x0 x1 label), &{&1, &1})}, [
        %{"x0" => 40, "x1" => 120, "label" => "Jan"}
      ])

    assert for(%Element{type: :line, attrs: a} <- elements(grid), do: {a.x1, a.x2, a.y1, a.y2}) ==
             [{40.0, 40.0, 0.0, 120.0}]

    assert texts(grid) == ["Jan"]

    # The kinds draw at the layout's pixels: a layered step's nodes, and its edges end on
    # the nodes' boxes.
    nodes =
      DiagramFixtures.laid([%{"op" => "layered", "edges" => "edges"}], DiagramFixtures.nodes(), %{
        "edges" => DiagramFixtures.edges()
      })

    edges =
      DiagramFixtures.laid(
        [%{"op" => "layered", "nodes" => "nodes", "output" => "edges"}],
        DiagramFixtures.edges(),
        %{"nodes" => DiagramFixtures.nodes()}
      )

    boxes = Map.new(Table.rows!(nodes), &{&1["id"], &1})

    for edge <- Table.rows!(edges) do
      target = boxes[edge["target"]]
      assert edge["end_x"] >= target["x0"] - 1 and edge["end_x"] <= target["x1"] + 1
      assert edge["end_y"] >= target["y0"] - 1 and edge["end_y"] <= target["y1"] + 1
    end

    # A pick on a node writes its id: the flowchart read from its text, hosted as a Frame.
    {:ok, design, _map} =
      Macaw.Frame.TextForms.Flowchart.parse(
        "flowchart LR\n  A([Start]) --> B{Ready?}\n  B --> C",
        []
      )

    value = DiagramHost.value(design)
    picks = for item <- Macaw.Frame.Events.items(value.drawing), item.layer == 1, do: item

    for {item, id} <- Enum.zip(picks, ~w(A B C)) do
      assert {:ok, %Macaw.Data.Event{name: "pick", identity: %{"id" => ^id}}} =
               Macaw.Frame.Events.click(value, item.item)
    end
  end

  test "the diagram steps answer their outputs' columns, read another slot by naming it, and refuse an unknown node, a cycle of tasks and a second root at their options" do
    steps = [
      {[%{"op" => "layered", "edges" => "edges"}], DiagramFixtures.nodes(),
       %{"edges" => DiagramFixtures.edges()}},
      {[%{"op" => "layered", "nodes" => "nodes", "output" => "edges"}], DiagramFixtures.edges(),
       %{"nodes" => DiagramFixtures.nodes()}},
      {[%{"op" => "swimlanes", "nodes" => "nodes", "output" => "lanes"}], DiagramFixtures.edges(),
       %{"nodes" => DiagramFixtures.nodes()}},
      {[%{"op" => "sequence", "output" => "participants"}], DiagramFixtures.events(), %{}},
      {[%{"op" => "sequence", "output" => "notes"}], DiagramFixtures.events(), %{}},
      {[%{"op" => "sequence", "output" => "activations"}], DiagramFixtures.events(), %{}},
      {[%{"op" => "gantt", "output" => "milestones"}], DiagramFixtures.tasks(), %{}},
      {[%{"op" => "gantt", "output" => "sections"}], DiagramFixtures.tasks(), %{}},
      {[%{"op" => "radial", "output" => "links"}], DiagramFixtures.tree(), %{}}
    ]

    for {[step], rows, sources} <- steps do
      table = DiagramFixtures.laid([step], rows, sources)
      input = Operations.columns(Table.from!(rows))
      {:ok, registry} = Operations.registry([Macaw.Frame.Package])
      {:ok, module} = Operations.transform(registry, step["op"])
      {:ok, [checked]} = Operations.validate(registry, [step], @context)
      assert Operations.columns(table) == module.outputs(checked, input), inspect(step)
      assert Table.size(table) > 0
    end

    {:ok, registry} = Operations.registry([Macaw.Frame.Package])
    context = Map.put(@context, :sources, %{"nodes" => Table.from!([%{"id" => "a"}])})
    edges = [%{"source" => "a", "target" => "z"}]

    assert {:error, [{[0, "fields"], {:unknown_node, "z"}}]} =
             Operations.apply(
               registry,
               [%{"op" => "layered", "nodes" => "nodes"}],
               edges,
               context
             )

    assert {:error, [{[0, "edges"], {:unknown, :source, "nowhere"}}]} =
             Operations.apply(
               registry,
               [%{"op" => "layered", "edges" => "nowhere"}],
               edges,
               context
             )

    cycle = [
      %{"id" => "a", "after" => "b", "duration" => "1d"},
      %{"id" => "b", "after" => "a", "duration" => "1d"}
    ]

    assert {:error, [{[0, "after"], {:cycle, _ids}}]} =
             Operations.apply(registry, [%{"op" => "gantt"}], cycle, @context)

    two = [%{"id" => "a", "parent" => nil}, %{"id" => "b", "parent" => nil}]

    assert {:error, [{[0, "by"], {:hierarchy, _}}]} =
             Operations.apply(registry, [%{"op" => "radial"}], two, @context)
  end
end
