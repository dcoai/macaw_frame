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
  alias Macaw.Frame.Transforms.{Funnel, Parallel, PointCluster}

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
end
