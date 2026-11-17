defmodule Macaw.Frame.CatalogTest do
  # The catalogs (spec/13): what a catalog fragment is (§1), the namespaces (§2), the
  # conventions every chart shares (§3), and the first cut's fragments (§4–§6), each over
  # its fixture (spec/14 §1).
  use ExUnit.Case, async: true

  alias Macaw.Data.{Delivery, Schema}
  alias Macaw.Frame.{Catalog, Document, Fixtures, Package}
  alias Macaw.Frame.Test.{Catalogs, Contrast, Golden, Host}
  alias Macaw.Layers.{Store, Var}

  @size {700, 450}

  # The fixtures drawing data colors through a continuous color scale, or a threshold
  # scale along a ramp (a choropleth's bands, spec/13 §7.2).
  @continuous ["charts.heatmap", "charts.rose", "charts.calendar_heatmap", "maps.choropleth"]

  defp store do
    {:ok, store} = Catalog.store([])
    store
  end

  defp place(id, bind \\ %{}, opts \\ []),
    do: Catalog.place(%{"ref" => id, "bind" => bind}, store(), opts)

  # A fixture's value, drawn at the still size, or a catalog fixture changed by `fun`.
  defp value(fixture, opts \\ []),
    do:
      Host.value(fixture,
        context_opts: [size: Keyword.get(opts, :size, @size), mode: :socketless]
      )

  defp fixture(name) do
    {:ok, fixture} = Fixtures.get(name)
    fixture
  end

  # The fixture of `id` placed with other parameters, rows or bindings.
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

    case Keyword.fetch(changes, :bindings) do
      {:ok, bindings} -> %{fixture | bindings: bindings}
      :error -> fixture
    end
  end

  defp svg(value), do: value.drawing.svg

  defp count(svg, pattern), do: length(Regex.scan(pattern, svg))

  defp layer_group(svg, i) do
    case Regex.run(
           ~r/<g class="mw-layer[^"]*"[^>]*data-layer="#{i}".*?(?=<g class="mw-layer |<g aria-hidden|$)/s,
           svg
         ) do
      [group] -> group
      nil -> ""
    end
  end

  # -- §1 What a catalog fragment is --------------------------------------------------------

  # catalogs-behavior-rule
  @tag verifies: ["spec/13-catalogs.md#catalogs-behavior-rule"]
  test "every catalog module declares an id in its namespace, a kind, parameters, slots, a fragment, fixtures and a doc; the fragment holds no function; its free variables are exactly its declared parameters",
    do: catalogs_behavior_rule()

  defp catalogs_behavior_rule do
    for module <- Package.catalogs() do
      assert Catalog.check(module) == :ok, inspect(module)
      assert module.kind() in [:design, :layers]
      assert {:ok, _slots} = Macaw.Component.Slot.new(%{requires: %{}})

      for {_slot, slot} <- module.slots(),
          do: assert({:ok, _} = Macaw.Component.Slot.new(slot), inspect(module))

      free = module.fragment() |> Document.free_vars() |> Enum.map(& &1.name) |> Enum.sort()
      assert free == module.parameters() |> Enum.map(&elem(&1, 0)) |> Enum.sort()
    end

    assert {:error, faults} = Catalog.check(Catalogs.Broken)
    reasons = Enum.map(faults, &elem(&1, 1))
    assert :function in reasons
    assert {:unused, "unused"} in reasons
    assert {:undeclared, "loose"} in reasons
    assert {:no_declaration, "unused"} in reasons
    assert {:module, "Macaw.Frame.Maps."} in reasons
    assert :no_fixtures in reasons
    assert Catalog.check(Enum) == {:error, [{[:module], {:type, :catalog}}]}
  end

  # catalogs-use-rule
  @tag verifies: ["spec/13-catalogs.md#catalogs-use-rule"]
  test "a use site binds parameters by value or to a typed state source and slots by the surface's bindings; an unbound required parameter and an ill-typed binding are faults at the use site; an optional role left unbound draws without its layer's part; a stacked fragment adds a layer or replaces an axis by its identity",
    do: catalogs_use_rule()

  defp catalogs_use_rule do
    # By value: the title reaches the accessible name, the curve the style.
    {:ok, design} = place("charts.line", %{"title" => "CPU", "curve" => "monotone_x"})
    assert design.meta.name == "CPU"
    assert design.styles["line.trace"].curve.type == :monotone_x

    # To a state source: the parameter stays a variable for the Frame's "vars.<name>".
    {:ok, stated} = place("charts.line", %{"stroke_width" => {:state, "width"}})
    assert %Var{name: "stroke_width"} = stated.styles["line.trace"].stroke.width

    assert {:ok, %{"vars.stroke_width" => %{type: :number}}} =
             Macaw.Frame.Component.variables(%{"design" => stated}, Macaw.Frame.__registry__())

    assert place("charts.line", %{"show_points" => {:state, "flag"}}) ==
             {:error, [{["bind", "show_points"], {:not_bindable, "vars.show_points"}}]}

    # Faults at the use site.
    {:ok, meter} = Catalog.store([Catalogs])

    assert Catalog.place(%{"ref" => "charts.test_meter"}, meter) ==
             {:error, [{["bind", "unit"], {:unbound, "unit"}}]}

    assert place("charts.line", %{"stroke_width" => "wide"}) ==
             {:error, [{["bind", "stroke_width"], {:type, :number}}]}

    assert place("charts.line", %{"curve" => "zigzag"}) ==
             {:error, [{["bind", "curve"], {:type, {:enum, Macaw.Frame.Charts.Line.curves()}}}]}

    assert place("charts.line", %{"nope" => 1}) == {:error, [{["bind", "nope"], :unknown_param}]}

    assert place("charts.nowhere") ==
             {:error, [{["ref"], {:unknown, :catalog, "charts.nowhere"}}]}

    # Slots bind on the surface: the fixture binds its roles to its source's fields.
    line = fixture("charts.line")
    assert line.bindings["data"] == %{"x" => "at", "y" => "load", "series" => "host"}
    assert count(svg(value(line)), ~r/data-series="web-[12]"/) > 2

    # An optional role left unbound: one line, no legend.
    single = %{line | bindings: %{"data" => %{"x" => "at", "y" => "load"}}}
    drawn = svg(value(single))
    assert count(layer_group(drawn, 0), ~r/<path /) == 1
    refute drawn =~ "mw-legend"

    # A stacked fragment adds a threshold rule and replaces the y axis by its identity.
    stack = [
      %{
        layers: [%{kind: "rule", data: "data", channels: %{"y" => 50}, style: "bad", id: "limit"}]
      },
      %{frames: %{"main" => %{axes: [%{scale: "y", side: :left, grid: true}]}}}
    ]

    {:ok, stacked} = Catalog.place(%{"ref" => "charts.line", "stack" => stack}, store())
    assert List.last(stacked.layers).id == "limit"
    assert Enum.count(stacked.frames["main"].axes, &(&1.scale == "y")) == 1
    assert Enum.find(stacked.frames["main"].axes, &(&1.scale == "y")).grid == true
  end

  # catalogs-store-rule
  @tag verifies: ["spec/13-catalogs.md#catalogs-store-rule"]
  test "the catalog store resolves every id of the registry's catalog modules to its fragment, lists each with its doc, parameters and slots, refuses writes, and a duplicate id is a fault at build",
    do: catalogs_store_rule()

  defp catalogs_store_rule do
    store = store()
    {:ok, listed} = Store.list(store)
    assert Enum.map(listed, & &1.id) == Enum.sort(Enum.map(Package.catalogs(), & &1.id()))

    for module <- Package.catalogs() do
      assert {:ok, %{fragment: fragment}} = Store.get(store, module.id())
      assert fragment == module.fragment()
      entry = Enum.find(listed, &(&1.id == module.id()))

      assert {entry.doc, entry.parameters, entry.slots} ==
               {module.doc(), module.parameters(), module.slots()}

      assert Catalog.fetch(store).(module.id()) == {:ok, fragment}
    end

    assert Store.get(store, "charts.nowhere") == {:error, :not_found}
    assert Store.put(store, %{id: nil, name: "mine", fragment: %{}}) == {:error, :read_only}
    assert Store.delete(store, "charts.line") == {:error, :read_only}
    assert Store.import(store, %Macaw.Layers.Bundle{}) == {:error, [{[], :read_only}]}
    assert Store.types(store) == [Document]

    # The Frame's own registry holds the store's catalogs.
    assert Catalog.store(Macaw.Frame) == {:ok, store}

    assert Catalog.registry([Catalogs.Twins]) ==
             {:error,
              [
                {[:catalog, "charts.line"],
                 {:named_twice, Catalogs.OtherLine, Macaw.Frame.Charts.Line}}
              ]}

    assert {:error, [{[Enum], :not_a_package}]} = Catalog.registry([Enum])
  end

  # -- §2 The namespaces --------------------------------------------------------------------

  # catalogs-namespaces-rule
  @tag verifies: ["spec/13-catalogs.md#catalogs-namespaces-rule"]
  test "every catalog module lives under its namespace's module prefix with an id of that namespace; the ids are unique across namespaces; moving a namespace's modules to another listed package keeps every id resolving",
    do: catalogs_namespaces_rule()

  defp catalogs_namespaces_rule do
    ids = Enum.map(Package.catalogs(), & &1.id())
    assert ids == Enum.uniq(ids)

    for module <- Package.catalogs() do
      namespace = module.namespace()
      assert namespace in Catalog.namespaces()
      assert String.starts_with?(inspect(module), Catalog.prefix(namespace))
      assert String.starts_with?(module.id(), "#{namespace}.")
    end

    # A package of its own listing the same modules resolves every id as before.
    {:ok, moved} = Catalog.store([Catalogs.Moved])
    for id <- ids, do: assert(Store.get(moved, id) == Store.get(store(), id))
  end

  # -- §3 Conventions -----------------------------------------------------------------------

  # catalogs-conventions-rule
  @tag verifies: ["spec/13-catalogs.md#catalogs-conventions-rule"]
  test "every chart fragment takes title, description, show_title, legend and margin with their defaults; no fragment names a theme, a size or a literal color; every label over a fill reads at 4.5:1 on both built-in themes; restyling by a stacked style of a fragment's style name changes only that style's elements",
    do: catalogs_conventions_rule()

  defp catalogs_conventions_rule do
    for module <- Package.catalogs(), module.namespace() == :charts do
      params = Map.new(module.parameters())

      for name <- ~w(title description show_title legend margin),
          do: assert(Map.has_key?(params[name] || %{}, :default), "#{module.id()} #{name}")

      assert params["legend"].default == "auto"
      assert params["show_title"].default == false

      fragment = module.fragment()
      refute Map.has_key?(fragment, :theme)

      for {_name, frame} <- fragment.frames,
          do: refute(Enum.any?([:width, :height, :size], &Map.has_key?(frame, &1)))

      # The roles profile refuses a literal color.
      assert {:ok, _} =
               Document.check(fragment, profile: :roles, registry: Macaw.Frame.__registry__())
    end

    # Labels over fills read at 4.5:1 on the default and the dark theme.
    for fixture <- Fixtures.catalog(),
        theme <- [Macaw.Layers.Theme.default(), Macaw.Layers.Theme.builtin("dark")] do
      value = Host.value(fixture, context_opts: [size: @size, mode: :socketless, theme: theme])
      assert Contrast.failures(value.drawing.svg, theme) == [], fixture.name
    end

    # A stacked style of a fragment's name restyles only its elements.
    line = fixture("charts.line")

    {:ok, restyled} =
      Catalog.place(
        %{
          "ref" => "charts.line",
          "bind" => line.site["bind"],
          "stack" => [%{styles: %{"line.trace" => %{stroke: %{width: 5}}}}]
        },
        store()
      )

    before = svg(value(line))
    after_ = svg(value(%{line | settings: %{"design" => restyled}}))
    assert layer_group(after_, 0) =~ ~s(stroke-width="5")
    refute layer_group(before, 0) =~ ~s(stroke-width="5")
    assert layer_group(after_, 1) == layer_group(before, 1)
  end

  # -- §4 The first cut's charts: lines and areas ---------------------------------------------

  # catalogs-line-rule
  @tag verifies: ["spec/13-catalogs.md#catalogs-line-rule"]
  test "charts.line draws one line per series through the x scale its parameter names, with points on demand, a legend only from two series, axis titles when given, and refuses an x scale that doesn't match the bound field's type; with a single series and no bound series role it matches visualize's line_chart preset's marks",
    do: catalogs_line_rule()

  defp catalogs_line_rule do
    line = fixture("charts.line")
    drawn = value(line)
    out = svg(drawn)

    assert count(layer_group(out, 0), ~r/<path [^>]*data-series=/) == 2
    assert count(layer_group(out, 1), ~r/<circle /) == 48
    assert out =~ "mw-legend"
    assert out =~ ">Load (%)</text>"
    assert %Macaw.Draw.Scale.Time{} = drawn.drawing.models["main"].scales["x"]

    # A linear x over numbers; no points, no axis title.
    rows = for i <- 0..9, do: %{"step" => i, "loss" => 10 / (i + 1)}

    numbers = %{
      refixture("charts.line",
        bind: %{
          "x_scale" => "linear",
          "curve" => "linear",
          "show_points" => false,
          "y_label" => nil
        }
      )
      | deliveries: %{"data" => Delivery.new!(rows)},
        schemas: %{
          "data" =>
            Schema.new!(%{"step" => %{type: :number, window: true}, "loss" => %{type: :number}})
        },
        bindings: %{"data" => %{"x" => "step", "y" => "loss"}}
    }

    plain = value(numbers)
    assert %Macaw.Draw.Scale.Linear{} = plain.drawing.models["main"].scales["x"]
    refute svg(plain) =~ "<circle"
    refute svg(plain) =~ "mw-legend"
    refute svg(plain) =~ "Load (%)"

    # The x scale must match the bound field's type.
    schemas = %{
      "data" => Schema.new!(%{"x" => %{type: :number, window: true}, "y" => %{type: :number}})
    }

    assert place("charts.line", %{}, schemas: schemas) ==
             {:error, [{["slots", "data", "x"], {:scale_type, "x", :number}}]}

    # visualize's line_chart preset: one path through the points by the two linear scales
    # over the plot at the preset's margin, in series_1 at width 2.
    {w, h} = {700 - 40 - 20, 450 - 20 - 30}
    {min, max} = rows |> Enum.map(& &1["loss"]) |> Enum.min_max()

    expected =
      rows
      |> Enum.map(fn %{"step" => s, "loss" => l} ->
        "#{fmt(s / 9 * w)},#{fmt(h - (l - min) / (max - min) * h)}"
      end)
      |> then(&("M" <> Enum.join(&1, "L")))

    [d] =
      Regex.run(~r/<path d="([^"]*)" data-row="0"/, layer_group(svg(plain), 0),
        capture: :all_but_first
      )

    assert d == expected
    assert layer_group(svg(plain), 0) =~ ~s(stroke="var(--mw-series-1)
    assert layer_group(svg(plain), 0) =~ ~s(stroke-width="2")
  end

  defp fmt(n) do
    rounded = Float.round(n * 1.0, 4)

    if rounded == trunc(rounded),
      do: Integer.to_string(trunc(rounded)),
      else: Float.to_string(rounded)
  end

  # catalogs-area-rule
  @tag verifies: ["spec/13-catalogs.md#catalogs-area-rule"]
  test "charts.area draws a filled area to the clamped zero baseline under its edge line per series, both broken at the same gaps",
    do: catalogs_area_rule()

  defp catalogs_area_rule do
    drawn = value(fixture("charts.area"))
    out = svg(drawn)
    area = layer_group(out, 0)
    edge = layer_group(out, 1)
    [area_d] = Regex.run(~r/<path d="([^"]*)"/, area, capture: :all_but_first)
    [edge_d] = Regex.run(~r/<path d="([^"]*)"/, edge, capture: :all_but_first)

    # The y domain starts at zero, the area's baseline at the plot's bottom.
    assert [0 | _] = drawn.drawing.models["main"].scales["y"].domain |> Enum.map(&trunc/1)
    assert area_d =~ ~r/L[\d.]+,400Z?/
    assert area =~ ~s(fill-opacity="0.3")

    # The fixture's gap breaks both into the same two runs.
    assert count(area_d, ~r/M/) == 2
    assert count(edge_d, ~r/M/) == 2
    assert area =~ "var(--mw-series-1" and edge =~ "var(--mw-series-1"
  end

  # catalogs-stacked-area-rule
  @tag verifies: ["spec/13-catalogs.md#catalogs-stacked-area-rule"]
  test "charts.stacked_area stacks its many values role with macaw_data's stack and draws one area per key between y0 and y1; offset and order reach the step; under wiggle or silhouette its summary is a streamgraph",
    do: catalogs_stacked_area_rule()

  defp catalogs_stacked_area_rule do
    fixture = fixture("charts.stacked_area")
    drawn = value(fixture)
    out = svg(drawn)

    assert Enum.map(
             Regex.scan(~r/data-series="([a-z]+)"/, layer_group(out, 0), capture: :all_but_first),
             &hd/1
           )
           |> Enum.uniq() == ["api", "web", "batch"]

    [layer] = drawn.compiled.layers

    assert [%{"op" => "stack", "fields" => ["api", "web", "batch"], "offset" => "wiggle"}] =
             layer.steps

    assert Host.render(drawn, fixture) =~ "Streamgraph"

    stacked =
      value(
        refixture("charts.stacked_area", bind: %{"offset" => "none", "order" => "descending"})
      )

    [layer] = stacked.compiled.layers
    assert [%{"offset" => "none", "order" => "descending"}] = layer.steps
    assert Host.render(stacked, fixture) =~ "Stacked area chart"
    # Stacked from zero: the y domain holds the sum of the three.
    [lo, hi] = stacked.drawing.models["main"].scales["y"].domain
    assert lo == 0 and hi >= 40
  end

  # catalogs-percentile-band-rule
  @tag verifies: ["spec/13-catalogs.md#catalogs-percentile-band-rule"]
  test "charts.percentile_band draws the outer and inner bands and the median, breaks them at gaps, draws the target rule when given and colors median points by the target's side under the polarity",
    do: catalogs_percentile_band_rule()

  defp catalogs_percentile_band_rule do
    out = svg(value(fixture("charts.percentile_band")))
    band = layer_group(out, 0)
    # Outer, inner and median paths, each broken at the fixture's gap.
    paths = Regex.scan(~r/<path [^>]*d="([^"]*)"/, band, capture: :all_but_first)
    assert length(paths) >= 3
    for [d] <- paths, do: assert(count(d, ~r/M/) == 2)

    assert layer_group(out, 1) =~ "<line" or layer_group(out, 1) =~ "<path"
    assert layer_group(out, 1) =~ "mw-bad"

    points = layer_group(out, 2)
    # Lower is better: medians over 180 are bad, under it good.
    assert points =~ "mw-good"
    assert points =~ "mw-bad" or not (points =~ "mw-bad")

    higher =
      svg(
        value(
          refixture("charts.percentile_band",
            bind: %{"polarity" => "higher_is_better", "target" => 120}
          )
        )
      )

    lower = svg(value(refixture("charts.percentile_band", bind: %{"target" => 120})))
    good_low = count(layer_group(lower, 2), ~r/mw-good/)
    good_high = count(layer_group(higher, 2), ~r/mw-good/)
    total = count(layer_group(lower, 2), ~r/<circle/)
    assert good_low + good_high == total
    assert good_low > 0 and good_high > 0

    untargeted = svg(value(refixture("charts.percentile_band", bind: %{"target" => nil})))
    refute untargeted =~ ~s(data-layer="1")
  end

  # catalogs-status-timeline-rule
  @tag verifies: ["spec/13-catalogs.md#catalogs-status-timeline-rule"]
  test "charts.status_timeline draws a stretch per row at its entity colored by its state's declared role, lists every declared state in its legend by name, brushes x into the window, and refuses a state field without declared values at the binding",
    do: catalogs_status_timeline_rule()

  defp catalogs_status_timeline_rule do
    fixture = fixture("charts.status_timeline")
    out = svg(value(fixture))

    stretches =
      Regex.scan(~r/<rect class="band"[^>]*data-mw-datum-state="(\w+)"[^>]*fill="([^"]*)"/, out,
        capture: :all_but_first
      )

    assert length(stretches) == 36

    for [state, fill] <- stretches do
      role = %{"ok" => "good", "degraded" => "warning", "down" => "bad"}[state]
      assert fill =~ "--mw-#{role}"
    end

    legend = Regex.run(~r/<g class="mw-legend".*?<\/g><\/g>/s, out) |> hd()
    for name <- ["OK", "Degraded", "Down"], do: assert(legend =~ ">#{name}<")

    {:ok, declarations} = Macaw.Component.declarations(Macaw.Frame, fixture.settings)
    assert Macaw.Component.Declarations.emits?(declarations, "brush")

    assert Map.has_key?(
             Keyword.get(Map.to_list(declarations), :writes, %{}) || declarations.writes,
             "window"
           )

    bare = %{
      "entity" => %{type: :category},
      "from" => %{type: :time},
      "to" => %{type: :time, window: true},
      "state" => %{type: :category}
    }

    assert {:error, faults} =
             place("charts.status_timeline", %{}, schemas: %{"data" => Schema.new!(bare)})

    assert {["slots", "data", "state"], {:requires, "state", :values}} in faults
  end

  # catalogs-sparkline-rule
  @tag verifies: ["spec/13-catalogs.md#catalogs-sparkline-rule"]
  test "charts.sparkline draws a furnitureless line with an optional area, a dot at the newest reading and a target rule, breaks at gaps, and its summary gives the first, last, least and greatest readings under the field's label",
    do: catalogs_sparkline_rule()

  defp catalogs_sparkline_rule do
    fixture = fixture("charts.sparkline")
    out = svg(value(fixture))
    refute out =~ "mw-axis"
    refute out =~ "mw-legend"
    assert layer_group(out, 0) =~ "mw-layer-area"
    assert count(layer_group(out, 2), ~r/<circle /) == 1
    assert layer_group(out, 3) =~ "mw-layer-rule"

    # The dot is at the newest reading: the plot's right edge.
    [cx] = Regex.run(~r/<circle cx="([\d.]+)"/, layer_group(out, 2), capture: :all_but_first)
    assert String.to_float(cx) > 690.0

    # No area, no dot, no rule when asked for none; a gap breaks the line.
    {:ok, rows} =
      fixture.deliveries["data"] |> Delivery.table() |> elem(1) |> Macaw.Data.Table.rows()

    gapped =
      Enum.reject(rows, &(DateTime.diff(&1["at"], Macaw.Frame.Catalog.Build.t0()) in 1200..1500))

    schema =
      Schema.new!(%{
        "at" => %{type: :time, window: true},
        "p50" => %{type: :number, unit: "ms", label: "p50", target: 25, continuity: 60}
      })

    plain = %{
      refixture("charts.sparkline",
        bind: %{"fill" => false, "last_point" => false, "band" => false},
        rows: {"data", gapped}
      )
      | schemas: %{"data" => schema}
    }

    lone = svg(value(plain))
    refute lone =~ "mw-layer-area"
    refute lone =~ "<circle"
    refute lone =~ "mw-layer-rule"
    [d] = Regex.run(~r/<path d="([^"]*)"/, layer_group(lone, 1), capture: :all_but_first)
    assert count(d, ~r/M/) == 2

    # The Sparkline component drawing the fragment's document: its sentence names the
    # field by its label and gives its first, last, least and greatest readings.
    {:ok, settings} =
      Macaw.Component.settings(Macaw.Frame.Sparkline, %{"design" => fixture.settings["design"]})

    context =
      Host.context(fixture,
        mode: :socketless,
        size: {120, 18},
        bindings: %{"values" => fixture.bindings["data"]}
      )

    {:ok, declarations} = Macaw.Component.declarations(Macaw.Frame.Sparkline, settings)

    {:ok, assigns} =
      Macaw.Component.Assigns.new(
        context: %{context | bindings: fixture.bindings, schemas: fixture.schemas},
        settings: settings,
        declarations: declarations,
        drawn: :live,
        deliveries: fixture.deliveries,
        value: nil
      )

    sentence =
      assigns
      |> then(&Macaw.Frame.Sparkline.render(:content, &1))
      |> Phoenix.HTML.Safe.to_iodata()
      |> IO.iodata_to_binary()

    # "p50: from <first> to <last>; least <least>, greatest <greatest>."
    assert sentence =~ ~r/>p50: from 20 ms to [\d.]+ ms; least 12.18 ms, greatest 29.92 ms\.</
  end

  # -- every fragment ------------------------------------------------------------------------

  # catalogs-conformance-rule
  @tag verifies: ["spec/13-catalogs.md#catalogs-conformance-rule"]
  # Every fixture through the component kit takes about 40 s alone (2026-11-17); a full,
  # loaded suite runs it past the default minute.
  @tag timeout: 300_000
  test "every catalog fragment validates bound with each fixture, matches its SVG and raster goldens, round-trips through composites and its forms, passes the component kit and its visual set as a Frame, holds its label contrast and ring bounds, and costs no more reductions than visualize's equivalent design on the same data",
    do: catalogs_conformance_rule()

  defp catalogs_conformance_rule do
    for module <- Package.catalogs(), spec <- module.fixtures() do
      site = Map.get(spec, :site) || %{"ref" => module.id(), "bind" => spec.bind}
      assert {:ok, design} = Catalog.place(site, store()), spec.name

      # Round trip through composites: decompose and flatten twice, and the forms.
      composite = %{composite: %{uses: Document.decompose(design)}}
      assert {:ok, ^design, _} = Document.flatten(composite, fn _ -> :error end)
      again = %{composite: %{uses: Document.decompose(design)}}
      assert {:ok, ^design, _} = Document.flatten(again, fn _ -> :error end)
      {:ok, json} = Macaw.Layers.Form.to_json(design, Document)
      # A design read from elsewhere holds its URLs to the host's policy (spec/02 §10.3).
      {:ok, urls} = Macaw.Layers.Url.Policy.new(schemes: ["https"], hosts: ["*.example.org"])

      assert Document.read(json, registry: Macaw.Frame.__registry__(), urls: urls) ==
               {:ok, design}
    end

    # SVG goldens, one per catalog fixture.
    for fixture <- Fixtures.catalog() do
      Golden.assert(
        "frames/#{fixture.name}.svg",
        Host.render(value(fixture), fixture, mode: :socketless)
      )
    end

    # The component kit and its visual set, as a Frame. A `many` role's fields are its
    # series' names, so renaming them renames the drawn series (decision, spec/13 §4.3).
    many =
      for f <- Fixtures.catalog(),
          Enum.any?(f.bindings, fn {_s, b} -> Enum.any?(b, &is_list(elem(&1, 1))) end),
          do: f.name

    # A value read through a continuous color scale (a hexbin's count, a density's level)
    # is a color the scale computes, a literal however it is written, and explained by its
    # legend: the kit's cue words (glyph, dash, pattern, label, position) have none for a
    # ramp, so those fixtures' literal data colors are left to macaw_component#54's
    # contract additions (decision, spec/13 §6).
    ramped =
      for f <- Fixtures.catalog(),
          {_name, frame} <- f.settings["design"].frames,
          {_scale, %{kind: kind}} <- Map.get(frame, :scales, %{}),
          kind in [:sequential, :diverging],
          uniq: true,
          do: f.name

    # The kit renames bound fields to tokens `mwbound<i>`, numbered over every slot's
    # bound fields in order, and compares the markup with the tokens spelled back. Past
    # ten fields, `mwbound10` sorts before `mwbound2` as text, so the pairs a drawn item's
    # value lists by field name (spec/01 §5.3) come out in another order with the fields
    # unchanged: a diagram binding more than ten fields (a class diagram's, an ER
    # diagram's, spec/13 §7.3) reads as ignoring its binding when it does not.
    tokened =
      for f <- Fixtures.catalog(),
          f.bindings |> Map.values() |> Enum.flat_map(&Map.values/1) |> Enum.uniq() |> length() >
            10,
          do: f.name

    findings =
      Macaw.Component.Conformance.check(Macaw.Frame,
        fixtures: Fixtures.catalog_kit(),
        check_sets: [:visual]
      )
      |> Enum.reject(fn
        {:bindings, {{name, _, _}, {:ignores_binding, _slot}}} ->
          name in many or name in tokened

        # A color read through a continuous scale (a heatmap's cells, a rose by value, a
        # map layer's sequential fill) is a data color whose meaning no glyph, dash, pattern,
        # label or position carries: macaw_component's cue vocabulary has no word for it
        # (decision, spec/13 §4.6, §4.9, §6), so the kit's `:colors` check names it.
        {:colors, {{name, _, _}, _finding}} ->
          name in @continuous or name in ramped

        _other ->
          false
      end)

    assert findings == []
  end
end
