defmodule Macaw.Frame.CatalogChartsTest do
  # The first cut's bars, radial and point charts (spec/13 §4.4–§4.11), each over its
  # fixture (spec/14 §1).
  use ExUnit.Case, async: true

  alias Macaw.Data.{Delivery, Schema}
  alias Macaw.Frame.{Catalog, Fixtures}
  alias Macaw.Frame.Test.{Contrast, Host}

  @size {700, 450}
  @plot {640, 400}

  defp store do
    {:ok, store} = Catalog.store([])
    store
  end

  defp place(id, bind), do: Catalog.place(%{"ref" => id, "bind" => bind}, store())

  defp value(fixture),
    do: Host.value(fixture, context_opts: [size: @size, mode: :socketless])

  defp fixture(name) do
    {:ok, fixture} = Fixtures.get(name)
    fixture
  end

  # The fixture placed with other parameters, rows, schemas or bindings.
  defp refixture(name, changes) do
    fixture = fixture(name)
    bind = Map.merge(fixture.site["bind"], Keyword.get(changes, :bind, %{}))
    {:ok, design} = place(fixture.catalog, bind)
    fixture = %{fixture | settings: %{"design" => design}}

    fixture =
      case Keyword.fetch(changes, :rows) do
        {:ok, {slot, rows}} -> put_in(fixture, [:deliveries, slot], Delivery.new!(rows))
        :error -> fixture
      end

    fixture =
      case Keyword.fetch(changes, :schemas) do
        {:ok, schemas} -> %{fixture | schemas: schemas}
        :error -> fixture
      end

    case Keyword.fetch(changes, :bindings) do
      {:ok, bindings} -> %{fixture | bindings: bindings}
      :error -> fixture
    end
  end

  defp svg(value), do: value.drawing.svg

  defp count(text, pattern), do: length(Regex.scan(pattern, text))

  defp layer_group(svg, i) do
    case Regex.run(
           ~r/<g class="mw-layer[^"]*"[^>]*data-layer="#{i}".*?(?=<g class="mw-layer |<g aria-hidden|<g class="mw-legend|$)/s,
           svg
         ) do
      [group] -> group
      nil -> ""
    end
  end

  defp rects(group) do
    for [attrs] <- Regex.scan(~r/<rect ([^>]*)\/>/, group, capture: :all_but_first) do
      Map.new(~w(x y width height), fn k ->
        [v] = Regex.run(~r/\b#{k}="([-\d.e]+)"/, attrs, capture: :all_but_first)
        {k, String.to_float(if String.contains?(v, "."), do: v, else: v <> ".0")}
      end)
    end
  end

  defp num(text) do
    {n, ""} = Float.parse(text)
    n
  end

  defp close!(a, b), do: assert_in_delta(a, b, 1.0e-6)

  # A d3 band of `n` with inner and outer padding `p` over `[0, length]`: each band's
  # start and its width.
  defp band(n, p, length) do
    step = length / (n + p)
    start = (length - step * (n - p)) * 0.5
    {for(i <- 0..(n - 1), do: start + step * i), step * (1 - p)}
  end

  defp desc(fixture, value), do: Host.render(value, fixture)

  # -- §4.4 Bars ------------------------------------------------------------------------------

  # catalogs-bars-rule
  @tag verifies: ["spec/13-catalogs.md#catalogs-bars-rule"]
  test "the four bar fragments draw their rects from the stated channels, scales and steps; horizontal categories read top to bottom; stacked bars stack the many role with macaw_data's stack; grouped bars place each series inside its category by the offset band; value labels sit past each bar's end; with visualize's fixtures, bar, horizontal and stacked bars match the presets' rect geometry",
    do: catalogs_bars_rule()

  defp catalogs_bars_rule do
    {w, h} = @plot

    # visualize's bar_chart fixture: five categories, a maximum that is already nice.
    values = [10, 30, 50, 20, 40]
    rows = for {v, i} <- Enum.with_index(values), do: %{"name" => "c#{i}", "n" => v}
    schema = %{"data" => Schema.new!(%{"name" => %{type: :category}, "n" => %{type: :number}})}
    binding = %{"data" => %{"category" => "name", "value" => "n"}}

    bar = refixture("charts.bar", rows: {"data", rows}, schemas: schema, bindings: binding)
    out = svg(value(bar))
    {starts, width} = band(5, 0.1, w)

    for {r, {x, v}} <- Enum.zip(rects(layer_group(out, 0)), Enum.zip(starts, values)) do
      close!(r["x"], x)
      close!(r["width"], width)
      close!(r["height"], v / 50 * h)
      close!(r["y"], h - v / 50 * h)
    end

    # Value labels past each bar's end: above its top.
    # The tallest bar ends at the plot's top, where its label would leave the plot.
    labels =
      Regex.scan(~r/<text class="mw-layer-label"[^>]*y="([\d.]+)">(\d+)</, out,
        capture: :all_but_first
      )

    assert Enum.map(labels, &List.last/1) == ~w(10 30 20 40)

    tops =
      Map.new(Enum.zip(values, rects(layer_group(out, 0))), fn {v, r} ->
        {Integer.to_string(v), r["y"]}
      end)

    for [y, v] <- labels, do: assert(String.to_float(y) < tops[v], v)

    # Off by default: no label at all.
    plain =
      refixture("charts.bar",
        bind: %{"label_values" => false},
        rows: {"data", rows},
        schemas: schema,
        bindings: binding
      )

    assert Contrast.labels_drawn(svg(value(plain))) == 0

    # A negative value draws down from zero.
    signed = for {v, i} <- Enum.with_index([20, -10, 30]), do: %{"name" => "s#{i}", "n" => v}

    down =
      value(refixture("charts.bar", rows: {"data", signed}, schemas: schema, bindings: binding))

    [lo, _hi] = down.drawing.models["main"].scales["y"].domain
    assert lo < 0
    [_, negative, _] = rects(layer_group(svg(down), 0))
    zero = Macaw.Draw.Scale.apply(down.drawing.models["main"].scales["y"], 0)
    close!(negative["y"], zero)

    # Horizontal: the preset's left margin of 100, categories read top to bottom.
    hrows = for {v, i} <- Enum.with_index(values), do: %{"language" => "l#{i}", "share" => v}

    hschema = %{
      "data" => Schema.new!(%{"language" => %{type: :category}, "share" => %{type: :number}})
    }

    horizontal = refixture("charts.horizontal_bar", rows: {"data", hrows}, schemas: hschema)
    hout = svg(value(horizontal))
    hw = 700 - 100 - 20
    {tops, height} = band(5, 0.1, h)

    for {r, {y, v}} <- Enum.zip(rects(layer_group(hout, 0)), Enum.zip(tops, values)) do
      close!(r["y"], y)
      close!(r["height"], height)
      close!(r["x"], 0)
      close!(r["width"], v / 50 * hw)
    end

    # Stacked: macaw_data's stack of the many role, segments as the preset's.
    srows = [%{"q" => "a", "x" => 10, "y" => 20}, %{"q" => "b", "x" => 30, "y" => 10}]

    sschema = %{
      "data" =>
        Schema.new!(%{
          "q" => %{type: :category},
          "x" => %{type: :number},
          "y" => %{type: :number}
        })
    }

    stacked =
      refixture("charts.stacked_bar",
        rows: {"data", srows},
        schemas: sschema,
        bindings: %{"data" => %{"category" => "q", "values" => ["x", "y"]}}
      )

    sv = value(stacked)
    [layer] = sv.compiled.layers
    assert [%{"op" => "stack", "fields" => ["x", "y"]}] = layer.steps
    {starts, width} = band(2, 0.1, w)
    segments = rects(layer_group(svg(sv), 0))
    # The y domain is [0, 40]: 30 and 40 stacked, nice.
    expected = [{0, 0, 10}, {1, 0, 30}, {0, 10, 30}, {1, 30, 40}]

    for {r, {i, y0, y1}} <- Enum.zip(segments, expected) do
      close!(r["x"], Enum.at(starts, i))
      close!(r["width"], width)
      close!(r["y"], h - y1 / 40 * h)
      close!(r["height"], (y1 - y0) / 40 * h)
    end

    # Grouped: each series' bar inside its category's band, by the offset band.
    gv = value(fixture("charts.grouped_bar"))
    grects = rects(layer_group(svg(gv), 0))
    assert length(grects) == 12
    {outer, outer_w} = band(4, 0.2, w)
    {inner, inner_w} = band(3, 0.05, outer_w)

    for {r, k} <- Enum.with_index(grects) do
      {year, quarter} = {div(k, 4), rem(k, 4)}
      close!(r["x"], Enum.at(outer, quarter) + Enum.at(inner, year))
      close!(r["width"], inner_w)
    end

    assert desc(fixture("charts.grouped_bar"), gv) =~ "Grouped bar chart"
  end

  # -- §4.5 Pie -------------------------------------------------------------------------------

  # catalogs-pie-rule
  @tag verifies: ["spec/13-catalogs.md#catalogs-pie-rule"]
  test "charts.pie lays a pie over its values with the pad angle, a ring from inner to the outer radius, contrast labels hidden when they don't fit, a center text in a donut, and names a pie or a donut by inner; a slice of zero value draws nothing and labels nothing",
    do: catalogs_pie_rule()

  defp catalogs_pie_rule do
    donut = fixture("charts.pie")
    dv = value(donut)
    out = svg(dv)
    assert count(layer_group(out, 0), ~r/<path /) == 5
    assert desc(donut, dv) =~ "Donut chart"
    assert out =~ ">100%</tspan>" or out =~ "100%"
    assert out =~ "share"

    # The ring: inner at 0.6 of the outer radius, the outer `r`'s range, its whole plot.
    [0, outer] =
      dv.drawing.models["main"].scales["r"].range
      |> Enum.map(&round/1)
      |> then(fn [a, _] -> [a, Enum.at(dv.drawing.models["main"].scales["r"].range, 1)] end)

    radii =
      for [x, y] <-
            Regex.scan(~r/[ML](-?[\d.]+),(-?[\d.]+)/, layer_group(out, 0),
              capture: :all_but_first
            ),
          do: :math.sqrt(:math.pow(num(x), 2) + :math.pow(num(y), 2))

    assert_in_delta Enum.max(radii), outer, 0.5
    assert_in_delta Enum.min(radii), 0.6 * outer, 0.5

    # Labels read at 4.5:1 on their slices; one too long for its slice is hidden.
    assert Contrast.failures(out, Macaw.Layers.Theme.default()) == []
    assert Contrast.labels_drawn(out) in 3..5

    # A pie: no hole, no center text, named a pie; zero draws nothing and labels nothing.
    rows = [
      %{"browser" => "A", "share" => 5},
      %{"browser" => "Zero", "share" => 0},
      %{"browser" => "B", "share" => 3}
    ]

    pie =
      refixture("charts.pie", bind: %{"inner" => 0, "center_text" => nil}, rows: {"data", rows})

    pv = value(pie)
    assert desc(pie, pv) =~ "Pie chart"
    refute svg(pv) =~ ">Zero<"
    paths = Regex.scan(~r/<path d="([^"]*)"/, layer_group(svg(pv), 0), capture: :all_but_first)
    assert Enum.count(paths, fn [d] -> d != "" end) == 2
    refute svg(pv) =~ "mw-legend"

    # The pad angle reaches the arc.
    {:ok, design} = place("charts.pie", %{"pad_angle" => 0.1})
    assert hd(design.layers).options["pad_angle"] == 0.1
  end

  # -- §4.6 Rose ------------------------------------------------------------------------------

  # catalogs-rose-rule
  @tag verifies: ["spec/13-catalogs.md#catalogs-rose-rule"]
  test "charts.rose draws one petal per category around a full turn out to its value, colored by value or category, with radial outward labels that stay inside the plot by the ring rule",
    do: catalogs_rose_rule()

  defp catalogs_rose_rule do
    rose = fixture("charts.rose")
    rv = value(rose)
    out = svg(rv)
    assert count(layer_group(out, 0), ~r/<path /) == 12
    assert desc(rose, rv) =~ "Rose chart"

    # Colored by value: a sequential scale; by category, an ordinal one with a legend.
    assert %Macaw.Draw.Scale.Color{type: :sequential} = rv.drawing.models["main"].scales["color"]

    refute out =~ "mw-legend"
    by_category = value(refixture("charts.rose", bind: %{"color_by" => "category"}))
    assert %Macaw.Draw.Scale.Ordinal{} = by_category.drawing.models["main"].scales["color"]
    assert svg(by_category) =~ "mw-legend"

    # The labels are outward and radial, and lie inside the plot by the estimated width.
    labels =
      for [attrs, text] <-
            Regex.scan(~r/<text class="mw-layer-label"([^>]*)>(\w+)</, out,
              capture: :all_but_first
            ) do
        [x] = Regex.run(~r/ x="(-?[\d.e-]+)"/, attrs, capture: :all_but_first)
        [y] = Regex.run(~r/ y="(-?[\d.e-]+)"/, attrs, capture: :all_but_first)
        [x, y, text]
      end

    assert length(labels) == 12

    for [x, y, text] <- labels do
      reach = :math.sqrt(:math.pow(num(x), 2) + :math.pow(num(y), 2))
      assert reach + Macaw.Draw.Text.width(text, 11) <= 225 + 1, text
    end

    # A full turn: the r range starts at the hole, 0.2 of the ring.
    [r0, r1] = rv.drawing.models["main"].scales["r"].range
    assert_in_delta r0, 0.2 * r1, 1.0e-9
  end

  # -- §4.7–§4.8 Scatter and bubble ---------------------------------------------------------

  # catalogs-scatter-rule
  @tag verifies: ["spec/13-catalogs.md#catalogs-scatter-rule"]
  test "charts.scatter draws a circle per row colored by series; charts.bubble sizes each circle through a sqrt size scale, draws the largest first and labels points that fit; their summaries name a scatter plot and a bubble chart",
    do: catalogs_scatter_rule()

  defp catalogs_scatter_rule do
    scatter = fixture("charts.scatter")
    sv = value(scatter)

    circles =
      Regex.scan(~r/<circle [^>]*data-series="(\w+)"[^>]*fill="([^"]*)"/, svg(sv),
        capture: :all_but_first
      )

    assert length(circles) == 30

    fills =
      circles |> Enum.group_by(&hd/1, &List.last/1) |> Map.new(fn {k, v} -> {k, Enum.uniq(v)} end)

    assert [_] = fills["east"]
    assert [_] = fills["west"]
    assert fills["east"] != fills["west"]
    assert desc(scatter, sv) =~ "Scatter plot"

    bubble = fixture("charts.bubble")
    bv = value(bubble)

    radii =
      for [r] <- Regex.scan(~r/<circle [^>]*r="([\d.]+)"/, svg(bv), capture: :all_but_first),
          do: String.to_float(r)

    # Largest first, the largest at the maximum radius, through a sqrt of the size.
    assert radii == Enum.sort(radii, :desc)
    assert_in_delta hd(radii), 30, 1.0e-6
    assert %Macaw.Draw.Scale.Power{} = bv.drawing.models["main"].scales["size"]
    assert_in_delta Enum.at(radii, 1), 30 * :math.sqrt(60 / 95), 1.0e-6
    # Labels where they fit, read on their bubbles.
    assert Contrast.labels_drawn(svg(bv)) in 1..7
    assert Contrast.failures(svg(bv), Macaw.Layers.Theme.default()) == []
    assert desc(bubble, bv) =~ "Bubble chart"
  end

  # -- §4.9 Heatmap ---------------------------------------------------------------------------

  # catalogs-heatmap-rule
  @tag verifies: ["spec/13-catalogs.md#catalogs-heatmap-rule"]
  test "charts.heatmap draws a cell per row colored through the sequential or diverging scale, over band or continuous x, with its legend titled on top",
    do: catalogs_heatmap_rule()

  defp catalogs_heatmap_rule do
    heat = fixture("charts.heatmap")
    hv = value(heat)
    out = svg(hv)
    assert length(rects(layer_group(out, 0))) == 84

    fills =
      for [f] <-
            Regex.scan(~r/<rect [^>]*fill="([^"]*)"/, layer_group(out, 0),
              capture: :all_but_first
            ),
          do: f

    assert length(Enum.uniq(fills)) > 20
    assert out =~ ">Requests</text>"

    [legend] =
      Regex.run(~r/<g class="mw-legend"[^>]*transform="translate\(([-\d.]+),(-?[\d.]+)\)"/, out,
        capture: :all_but_first
      )
      |> then(&[&1])

    assert String.to_float(List.last(legend) <> if(List.last(legend) =~ ".", do: "", else: ".0")) <
             0

    diverging = value(refixture("charts.heatmap", bind: %{"scheme" => "diverging"}))

    assert hv.drawing.models["main"].scales["color"].__struct__ !=
             diverging.drawing.models["main"].scales["color"].__struct__ or
             hv.drawing.models["main"].scales["color"] !=
               diverging.drawing.models["main"].scales["color"]

    # Continuous x: a linear scale from x to x_end.
    rows =
      for i <- 0..5,
          d <- ["a", "b"],
          do: %{"from" => i * 10, "to" => i * 10 + 10, "day" => d, "v" => i}

    schema = %{
      "data" =>
        Schema.new!(%{
          "from" => %{type: :number},
          "to" => %{type: :number},
          "day" => %{type: :category},
          "v" => %{type: :number}
        })
    }

    continuous =
      value(
        refixture("charts.heatmap",
          bind: %{"x_scale" => "linear"},
          rows: {"data", rows},
          schemas: schema,
          bindings: %{"data" => %{"x" => "from", "x_end" => "to", "y" => "day", "value" => "v"}}
        )
      )

    assert %Macaw.Draw.Scale.Linear{} = continuous.drawing.models["main"].scales["x"]
    cells = rects(layer_group(svg(continuous), 0))
    assert length(cells) == 12
    for c <- cells, do: assert_in_delta(c["width"], 640 / 6, 1.0e-6)
  end

  # -- §4.10 Gauge ----------------------------------------------------------------------------

  # catalogs-gauge-rule
  @tag verifies: ["spec/13-catalogs.md#catalogs-gauge-rule"]
  test "charts.gauge draws three status zones with their glyphs, a fill to the reading and a needle at the newest row over the sweep, labels the reading with its unit, reverses the zone colors with polarity, and its summary names a gauge with the reading and its zone",
    do: catalogs_gauge_rule()

  defp catalogs_gauge_rule do
    gauge = fixture("charts.gauge")
    gv = value(gauge)
    out = svg(gv)

    zone = fn out, i ->
      [role] =
        Regex.run(~r/class="mw-layer-elements" fill="var\(--mw-(\w+)/, layer_group(out, i),
          capture: :all_but_first
        )

      role
    end

    assert Enum.map(0..2, &zone.(out, &1)) == ["good", "warning", "bad"]
    assert Enum.map(0..2, &(layer_group(out, &1) =~ ~r/>(●|▲|✕)</)) == [true, true, true]
    assert layer_group(out, 0) =~ ">●<" and layer_group(out, 2) =~ ">✕<"

    # The fill and the needle at the newest reading, 72, labeled with its unit.
    assert layer_group(out, 3) =~ "<path"
    assert layer_group(out, 4) =~ "mw-layer-needle"
    assert out =~ ">72%<"

    reversed = svg(value(refixture("charts.gauge", bind: %{"polarity" => "higher_is_better"})))
    assert Enum.map(0..2, &zone.(reversed, &1)) == ["bad", "warning", "good"]
    assert layer_group(reversed, 0) =~ ">✕<"

    text = desc(gauge, gv)
    assert text =~ "Gauge"
    assert text =~ "72%"
    # Its zone: the threshold scale reads 72 as a warning.
    color = gv.drawing.models["main"].scales["color"]
    assert Macaw.Draw.Scale.apply(color, 72) == Macaw.Draw.Scale.apply(color, 70)
    refute Macaw.Draw.Scale.apply(color, 72) == Macaw.Draw.Scale.apply(color, 10)
  end

  # -- §4.11 Radar ----------------------------------------------------------------------------

  # catalogs-radar-rule
  @tag verifies: ["spec/13-catalogs.md#catalogs-radar-rule"]
  test "charts.radar draws each series as a closed polygon of chords over the spokes with its translucent volume beneath, rings and spokes as its grid, and its summary names a radar chart",
    do: catalogs_radar_rule()

  defp catalogs_radar_rule do
    radar = fixture("charts.radar")
    rv = value(radar)
    out = svg(rv)

    volume = layer_group(out, 0)
    edge = layer_group(out, 1)
    assert volume =~ ~s(fill-opacity="0.3")

    edges =
      Regex.scan(~r/<path d="([^"]*)"[^>]*data-series="(\w+)"/, edge, capture: :all_but_first)

    assert Enum.map(edges, &List.last/1) |> Enum.sort() == ["Scout", "Tank"]

    for [d, _series] <- edges do
      # Chords: straight segments only, six spokes, closed.
      refute d =~ ~r/[CA]/
      assert count(d, ~r/L/) >= 5
      assert d =~ ~r/Z$/ or count(d, ~r/L/) == 6
    end

    # Rings and spokes: the r axis's grid arcs and the angle axis's spokes.
    assert out =~ "mw-axis-r"
    assert out =~ "mw-axis-angle"
    assert desc(radar, rv) =~ "Radar chart"
  end
end
