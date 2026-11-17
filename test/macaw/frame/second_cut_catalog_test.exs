defmodule Macaw.Frame.SecondCutCatalogTest do
  # The second cut's chart fragments and map layers (spec/13 §7.1, §7.2), each over its
  # fixture (spec/14 §1). Their goldens, round trips and kit run are the catalog's own
  # (`Macaw.Frame.CatalogTest`, `Macaw.Frame.CatalogConformanceTest`), over every fragment
  # of `Macaw.Frame.Package.catalogs/0`.
  #
  # Not built yet (macaw_frame#89): `charts.boxplot`, `charts.candlestick` and
  # `charts.waterfall`, violin's `show_box` and the calendar's `week_start` and month
  # outlines wait on macaw_data#336 (a statistic's answer as columns of one row);
  # `charts.ridgeline` waits on a per-ridge baseline the frame does not place yet.
  use ExUnit.Case, async: true

  alias Macaw.Data.{Delivery, Operations, Schema}
  alias Macaw.Frame.{Catalog, Fixtures, Package}
  alias Macaw.Frame.Test.Host

  @size {700, 450}

  # Each built chart's contract (spec/13 §7.1): its slots' roles, the kinds it draws with,
  # the operations and spatial steps its layers run, and its own parameters.
  @charts %{
    "charts.violin" => {%{"data" => ~w(category value)}, ~w(violin), ~w(density), ~w(bandwidth)},
    "charts.density" =>
      {%{"data" => ~w(series value)}, ~w(area line), ~w(density), ~w(bandwidth fill_opacity)},
    "charts.error_bars" =>
      {%{"data" => ~w(hi lo series value x)}, ~w(interval symbol), [], ~w(cap orientation)},
    "charts.funnel" => {%{"data" => ~w(stage value)}, ~w(rect), ~w(funnel), ~w(neck show_share)},
    "charts.bullet" =>
      {%{"data" => ~w(ranges target value)}, ~w(rect segment), ~w(fold take),
       ~w(orientation polarity)},
    "charts.calendar_heatmap" =>
      {%{"data" => ~w(day value)}, ~w(rect), ~w(time_parts), ~w(scheme)},
    "charts.slope" =>
      {%{"data" => ~w(after before entity)}, ~w(circle segment text), ~w(fold), ~w(labels)},
    "charts.dumbbell" =>
      {%{"data" => ~w(category from to)}, ~w(circle segment), [], ~w(orientation)},
    "charts.parallel" =>
      {%{"data" => ~w(dimensions id)}, ~w(polyline), ~w(fold parallel), ~w(normalize)}
  }

  # Each map layer's contract (spec/13 §7.2), as the charts'.
  @maps %{
    "maps.choropleth" =>
      {%{"regions" => ~w(geometry id value)}, ~w(path), ~w(projection),
       ~w(polarity scheme thresholds)},
    "maps.route" =>
      {%{"track" => ~w(id latitude longitude t)}, ~w(circle line), ~w(projection sort take),
       ~w(head stroke_width)},
    "maps.flows" =>
      {%{"flows" => ~w(destination origin value)}, ~w(flow), ~w(fold projection),
       ~w(great_circle max_width)},
    "maps.clusters" =>
      {%{"points" => ~w(id latitude longitude)}, ~w(circle), ~w(filter point_cluster projection),
       ~w(radius)}
  }

  defp store do
    {:ok, store} = Catalog.store([])
    store
  end

  defp module(id), do: Enum.find(Package.catalogs(), &(&1.id() == id))

  defp value(fixture, size \\ @size),
    do: Host.value(fixture, context_opts: [size: size, mode: :socketless])

  defp svg(fixture, size \\ @size), do: value(fixture, size).drawing.svg

  defp fixture(name) do
    {:ok, fixture} = Fixtures.get(name)
    fixture
  end

  # The fixture with other parameters, rows or schemas: a chart placed by its id, a map
  # layer by its map's use site with the layer's own binding changed.
  defp refixture(name, changes) do
    fixture = fixture(name)
    bind = Keyword.get(changes, :bind, %{})

    site =
      case fixture.site do
        %{"stack" => stack} = site ->
          stack =
            Enum.map(stack, fn
              %{"ref" => ^name} = use -> Map.update(use, "bind", bind, &Map.merge(&1, bind))
              use -> use
            end)

          %{site | "stack" => stack}

        site ->
          Map.update!(site, "bind", &Map.merge(&1, bind))
      end

    {:ok, design} = Catalog.place(site, store())
    fixture = %{fixture | settings: %{"design" => design}}

    fixture =
      case Keyword.fetch(changes, :rows) do
        {:ok, {slot, rows}} -> put_in(fixture, [:deliveries, slot], Delivery.new!(rows))
        :error -> fixture
      end

    fixture =
      case Keyword.fetch(changes, :schemas) do
        {:ok, schemas} -> %{fixture | schemas: Map.merge(fixture.schemas, schemas)}
        :error -> fixture
      end

    case Keyword.fetch(changes, :bindings) do
      {:ok, bindings} -> %{fixture | bindings: Map.merge(fixture.bindings, bindings)}
      :error -> fixture
    end
  end

  defp count(text, pattern), do: length(Regex.scan(pattern, text))

  # The drawn layer groups of a kind, each its markup up to the next group.
  defp groups(svg, kind) do
    for [group] <-
          Regex.scan(
            ~r/<g class="mw-layer mw-layer-#{kind}".*?(?=<g class="mw-layer |<g aria-hidden|<g class="mw-legend|$)/s,
            svg
          ),
        do: group
  end

  defp group(svg, kind), do: svg |> groups(kind) |> Enum.join()

  defp numbers(text, attribute) do
    for [v] <- Regex.scan(~r/ #{attribute}="(-?[\d.e]+)"/, text, capture: :all_but_first) do
      {n, _} = Float.parse(v)
      n
    end
  end

  # The ops a fragment's layers run, by their spelling.
  defp ops(fragment) do
    for %{data: %{steps: steps}} <- fragment.layers,
        step <- steps,
        uniq: true,
        do: step["op"]
  end

  # A contract (§7.1, §7.2) read off the module: its roles, its kinds, its ops and that
  # each of its own parameters is declared.
  defp assert_contract(id, {slots, kinds, steps, params}) do
    module = module(id)
    assert module, "#{id} is a catalog fragment"

    roles =
      Map.new(module.slots(), fn {slot, %{requires: r}} -> {slot, Enum.sort(Map.keys(r))} end)

    assert roles == slots, id

    fragment = module.fragment()
    drawn = fragment.layers |> Enum.map(& &1.kind) |> Enum.uniq() |> Enum.sort()
    assert drawn == kinds, id
    assert Enum.sort(ops(fragment)) == steps, id

    declared = Enum.map(module.parameters(), &elem(&1, 0))
    for p <- params, do: assert(p in declared, "#{id} declares #{p}")
  end

  # Every op a fragment runs is macaw_data's operation or a frame spatial step that reads
  # its statistic from macaw_data: none is the fragment's own arithmetic.
  defp assert_no_statistic(id) do
    data = MapSet.new(Map.keys(Operations.registry().transforms))
    frame = MapSet.new(Macaw.Frame.Transforms.all(), & &1.name())

    for op <- ops(module(id).fragment()),
        do: assert(op in data or op in frame, "#{id}: #{op}")
  end

  # catalogs-second-charts-rule
  @tag verifies: ["spec/13-catalogs.md#catalogs-second-charts-rule"]
  test "catalogs-second-charts-rule" do
    for {id, contract} <- @charts do
      assert_contract(id, contract)
      assert_no_statistic(id)
    end

    # The order of §7.1 in the package, after the first cut's fragments.
    ids = Enum.map(Package.catalogs(), & &1.id())
    built = ~w(charts.violin charts.density charts.error_bars charts.funnel charts.bullet
               charts.calendar_heatmap charts.slope charts.dumbbell charts.parallel)
    assert Enum.filter(ids, &(&1 in built)) == built

    density_chart()
    violin_chart()
    error_bars_chart()
    funnel_chart()
    bullet_chart()
    calendar_chart()
    slope_chart()
    dumbbell_chart()
    parallel_chart()
  end

  defp density_chart do
    # An area per series, the estimate macaw_data's: the drawn rows are density's answer.
    out = svg(fixture("charts.density"))
    assert count(group(out, "area"), ~r/<path /) == 2
    assert out =~ "mw-legend"

    {fields, rows} = Macaw.Frame.Charts.Density.readings()
    step = %{"op" => "density", "field" => "ms", "by" => "service", "n" => 64}
    {:ok, estimate} = Operations.apply(Operations.registry(), [step], rows)
    assert Macaw.Data.Table.size(estimate) == 128
    assert Map.keys(fields) |> Enum.sort() == ["ms", "service"]

    # The series left unbound: one area, no legend.
    one = %{fixture("charts.density") | bindings: %{"data" => %{"value" => "ms"}}}
    single = svg(one)
    assert count(group(single, "area"), ~r/<path /) == 1
    refute single =~ "mw-legend"

    # A bandwidth reaches the step; nil leaves it to Scott's rule.
    shown = fn fixture -> Enum.flat_map(value(fixture).compiled.layers, & &1.steps) end
    assert Enum.all?(shown.(fixture("charts.density")), &(not Map.has_key?(&1, "bandwidth")))
    wide = refixture("charts.density", bind: %{"bandwidth" => 8})
    assert Enum.all?(shown.(wide), &(&1["bandwidth"] == 8))
    refute svg(wide) == out
  end

  defp violin_chart do
    out = svg(fixture("charts.violin"))
    assert count(group(out, "violin"), ~r/<path /) == 3
  end

  defp error_bars_chart do
    out = svg(fixture("charts.error_bars"))
    assert count(group(out, "interval"), ~r/<g class="interval"/) == 4
    assert count(group(out, "symbol"), ~r/<path /) == 4

    # Horizontal: the bounds along x, the steps a band down y.
    across = value(refixture("charts.error_bars", bind: %{"orientation" => "horizontal"}))
    assert %Macaw.Draw.Scale.Linear{} = across.drawing.models["main"].scales["x"]
    assert %Macaw.Draw.Scale.Band{} = across.drawing.models["main"].scales["y"]
    assert count(group(across.drawing.svg, "interval"), ~r/<g class="interval"/) == 4
  end

  defp funnel_chart do
    # Centered widths by each stage's share of the greatest, at least the neck (0.3).
    out = svg(fixture("charts.funnel"))
    widths = numbers(group(out, "rect"), "width")
    assert widths == [590.0, 236.0, 177.0, 177.0, 177.0]
    xs = numbers(group(out, "rect"), "x")
    for {x, w} <- Enum.zip(xs, widths), do: assert_in_delta(x + w / 2, 295.0, 1.0e-9)
    assert out =~ ">12000 (1.0)<" and out =~ ">4800 (0.4)<"

    plain = svg(refixture("charts.funnel", bind: %{"show_share" => false, "neck" => 0}))
    assert plain =~ ">12000<"
    refute plain =~ "(0.4)"
    assert_in_delta Enum.at(numbers(group(plain, "rect"), "width"), 4), 590 * 420 / 12_000, 1.0e-9
  end

  defp bullet_chart do
    out = svg(fixture("charts.bullet"))
    [ranges, bar] = groups(out, "rect")
    # Three ranges from zero, the newest value (236) on a 0..300 scale over 660 pixels.
    assert numbers(ranges, "x") == [0.0, 0.0, 0.0]
    assert numbers(ranges, "width") == [660.0, 495.0, 330.0]
    assert_in_delta hd(numbers(bar, "width")), 236 / 300 * 660, 1.0e-6
    assert group(out, "segment") =~ ~s(d="M550,)

    # Lower is better: the ranges shade from the far end.
    lower = svg(refixture("charts.bullet", bind: %{"polarity" => "lower_is_better"}))
    [ranges, _bar] = groups(lower, "rect")

    for {x, w} <- Enum.zip(numbers(ranges, "x"), numbers(ranges, "width")),
        do: assert_in_delta(x + w, 660.0, 1.0e-6)

    # Vertical: the measure up y.
    up = value(refixture("charts.bullet", bind: %{"orientation" => "vertical"}))
    assert up.drawing.models["main"].scales["y"].domain == [0, 300]
  end

  defp calendar_chart do
    drawn = value(fixture("charts.calendar_heatmap"))
    assert count(group(drawn.drawing.svg, "rect"), ~r/<rect /) == 91
    assert drawn.drawing.models["main"].scales["y"].domain == [1, 2, 3, 4, 5, 6, 7]
    # 2026-01-01 is a Thursday in ISO week 1: the week column holds Thursday to Sunday.
    [layer] = drawn.compiled.layers
    assert [%{"op" => "time_parts", "parts" => ["iso_week", "weekday", "month"]}] = layer.steps
  end

  defp slope_chart do
    out = svg(fixture("charts.slope"))
    assert count(group(out, "segment"), ~r/<path /) == 5
    assert out =~ ">search 3.5<" and out =~ ">1.9 search<"

    values = svg(refixture("charts.slope", bind: %{"labels" => "values"}))
    assert values =~ ">3.5<"
    refute values =~ ">search 3.5<"

    none = svg(refixture("charts.slope", bind: %{"labels" => "none"}))
    assert groups(none, "text") == []
  end

  defp dumbbell_chart do
    out = svg(fixture("charts.dumbbell"))
    assert count(group(out, "segment"), ~r/<path /) == 5
    assert count(group(out, "circle"), ~r/<circle /) == 10
    assert out =~ ">Before cache<" and out =~ ">After cache<"

    up = value(refixture("charts.dumbbell", bind: %{"orientation" => "vertical"}))
    assert %Macaw.Draw.Scale.Band{} = up.drawing.models["main"].scales["x"]
  end

  defp parallel_chart do
    fixture = fixture("charts.parallel")
    drawn = value(fixture)
    assert count(group(drawn.drawing.svg, "polyline"), ~r/<path /) == 12

    # The data table says each line's identity, dimension and reading.
    rendered = Host.render(drawn, fixture, mode: :socketless)
    assert rendered =~ ~r/<table/
    assert rendered =~ ">host-3<" and rendered =~ ">memory<"

    zeroed = value(refixture("charts.parallel", bind: %{"normalize" => "zero"}))
    refute zeroed.drawing.svg == drawn.drawing.svg
  end

  # catalogs-second-maps-rule
  @tag verifies: ["spec/13-catalogs.md#catalogs-second-maps-rule"]
  test "catalogs-second-maps-rule" do
    for {id, contract} <- @maps do
      assert_contract(id, contract)
      assert_no_statistic(id)
      assert module(id).kind() == :layers
    end

    choropleth_map()
    route_map()
    flows_map()
    clusters_map()
  end

  defp choropleth_map do
    out = svg(fixture("maps.choropleth"))
    regions = group(out, "path")

    fills =
      for [id, fill] <-
            Regex.scan(~r/data-mw-datum-id="([A-Z-]+)"[^>]*fill="([^"]+)"/, regions,
              capture: :all_but_first
            ),
          into: %{},
          do: {id, fill}

    # Four bands at 20, 40 and 60: one color a band.
    assert map_size(fills) == 6
    assert fills["ES"] == fills["FR-S"] or fills["FR-S"] == fills["FR-N"]
    assert fills["UK"] != fills["IT"]
    assert length(Enum.uniq(Map.values(fills))) == 4
    assert out =~ "Adoption (%)"

    # Sequential: a color a value.
    smooth = svg(refixture("maps.choropleth", bind: %{"scheme" => "sequential"}))

    assert length(
             Enum.uniq(Regex.scan(~r/data-mw-datum-id="[A-Z-]+"[^>]*fill="([^"]+)"/, smooth))
           ) == 6
  end

  defp route_map do
    # The track's lost readings break the line in two: placed by its window field t.
    fixture = fixture("maps.route")
    out = svg(fixture)
    [d] = Regex.run(~r/<path d="([^"]*)"/, group(out, "line"), capture: :all_but_first)
    assert count(d, ~r/M/) == 2
    assert count(group(out, "circle"), ~r/<circle /) == 1

    # Its newest reading heads it: the head is the line's last point.
    [cx, cy] =
      Regex.run(~r/<circle cx="([\d.]+)" cy="([\d.]+)"/, group(out, "circle"),
        capture: :all_but_first
      )

    [lx, ly] = Regex.run(~r/L([\d.]+),([\d.]+)$/, d, capture: :all_but_first)
    assert_in_delta String.to_float(cx), elem(Float.parse(lx), 0), 1.0e-3
    assert_in_delta String.to_float(cy), elem(Float.parse(ly), 0), 1.0e-3

    # Without continuity nothing is lost: one run.
    {fields, _rows} = Macaw.Frame.Maps.Route.track()

    plain = %{
      fixture
      | schemas: %{
          "track" =>
            Schema.new!(Map.new(fields, fn {f, spec} -> {f, Map.delete(spec, :continuity)} end))
        }
    }

    [whole] = Regex.run(~r/<path d="([^"]*)"/, group(svg(plain), "line"), capture: :all_but_first)
    assert count(whole, ~r/M/) == 1

    headless = svg(refixture("maps.route", bind: %{"head" => false}))
    assert groups(headless, "circle") == []
  end

  defp flows_map do
    out = svg(fixture("maps.flows"))
    flows = group(out, "flow")
    assert count(flows, ~r/<path /) == 6

    # Width by value through the sqrt size scale: London to Berlin (120) is the widest.
    widths = numbers(flows, "stroke-width")
    assert length(widths) == 6
    assert Enum.max(widths) <= 12.0
    assert Enum.at(widths, 0) == Enum.max(widths)

    # Arcs without the great circle draw another path.
    arcs = svg(refixture("maps.flows", bind: %{"great_circle" => false}))
    refute group(arcs, "flow") == flows
    assert count(group(arcs, "flow"), ~r/<path /) == 6
  end

  defp clusters_map do
    # Every sighting is in one cluster or drawn alone.
    fixture = fixture("maps.clusters")
    out = svg(fixture)
    [clusters, lone] = groups(out, "circle")

    counts =
      for [n] <- Regex.scan(~r/>(\d+)<\/text>/, clusters, capture: :all_but_first),
          do: String.to_integer(n)

    assert Enum.sum(counts) + count(lone, ~r/<circle /) == 120

    # A view change re-runs the step: a smaller view merges more of them.
    small = svg(fixture, {350, 225})
    [small_clusters, _lone] = groups(small, "circle")
    assert count(small_clusters, ~r/<circle /) < count(clusters, ~r/<circle /)
  end
end
