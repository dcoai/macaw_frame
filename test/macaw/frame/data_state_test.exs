defmodule Macaw.Frame.DataStateTest do
  # Reading state, live data and what data and state need from the contract (spec/05
  # §7–§9; spec/01 §9): Macaw.Frame.Selection, preferences, the viewport window, the
  # carried budgets, and every contract addition as macaw_component 0.12 has it
  # (Macaw.Frame.Contract). Counts calls, so it runs alone.
  use ExUnit.Case, async: false

  import Macaw.Frame.Test.Host

  alias Macaw.Component
  alias Macaw.Component.Conformance
  alias Macaw.Data.{Delivery, Schema, Table}
  alias Macaw.Frame.{Contract, Events, Fixtures, Selection, Value}
  alias Macaw.Frame.Test.{Trace, Page, Surface, Work}

  @t0 ~U[2026-01-01 00:00:00Z]
  @margin %{top: 10, right: 20, bottom: 30, left: 50}

  doctest Macaw.Frame.Selection
  doctest Macaw.Frame.Contract

  defp at(s), do: DateTime.add(@t0, s, :second)

  defp states(svg),
    do: Regex.scan(~r/data-mw-state="(\w+)"/, svg, capture: :all_but_first) |> List.flatten()

  defp points(fields, rows, extra \\ %{}) do
    design = %{
      slots: %{"p" => %{fields: Map.keys(fields)}},
      frames: %{
        "main" => %{
          kind: "cartesian",
          margin: @margin,
          scales: %{"x" => %{kind: :linear}, "y" => %{kind: :linear}}
        }
      },
      layers: [%{kind: "symbol", data: "p", channels: %{"x" => "x", "y" => "y"}}]
    }

    schema = Schema.new!(Map.merge(fields, extra))
    bindings = %{"p" => Map.new(Map.keys(fields), &{&1, &1})}

    value =
      Macaw.Frame.init(
        %{"design" => design},
        context(%{bindings: bindings, schemas: %{"p" => schema}}, [])
      )

    Value.delivery(value, "p", Delivery.new!(rows))
  end

  # data-selection-rule
  @tag verifies: ["spec/05-data-and-state.md#data-selection-rule"]
  test "handed a single-field selection, rows whose field holds the value draw selected and the rest muted; a composite selection is held only by rows holding every field; a linked field holds it as the canonical one does; a selection no row holds leaves the drawing byte for byte as before; the state column is computed from the packed columns without Table.get/2",
    do: data_selection_rule()

  defp data_selection_rule do
    fields = %{
      "host" => %{type: :category},
      "zone" => %{type: :category},
      "x" => %{type: :number},
      "y" => %{type: :number}
    }

    rows =
      for {h, z, i} <- [{"h1", "z1", 1}, {"h2", "z1", 2}, {"h2", "z2", 3}, {"h3", "z2", 4}],
          do: %{"host" => h, "zone" => z, "x" => i, "y" => i}

    value = points(fields, rows)

    # A single field: rows holding the value selected, the rest muted.
    single = Value.bound(value, "selection", [%{fields: ["host"], value: "h2"}])
    assert states(single.drawing.svg) == ["muted", "selected", "selected", "muted"]

    # A composite: held only by rows holding every field.
    composite =
      Value.bound(value, "selection", [
        %{fields: ["host"], value: "h2"},
        %{fields: ["zone"], value: "z2"}
      ])

    assert states(composite.drawing.svg) == ["muted", "muted", "selected", "muted"]

    # A linked field holds it as the canonical one does: the slot names "server", which
    # the surface links to "host".
    linked_rows = for r <- rows, do: r |> Map.delete("host") |> Map.put("server", r["host"])
    linked_fields = fields |> Map.delete("host") |> Map.put("server", %{type: :category})

    linked =
      points(linked_fields, linked_rows)
      |> Value.bound("selection", [%{fields: ["host", "server"], value: "h2"}])

    assert states(linked.drawing.svg) == ["muted", "selected", "selected", "muted"]

    # A selection no row holds leaves the drawing byte for byte as before; so does one in
    # the state's own shape, which the core does not yet resolve in fields (spec/01 §9).
    none = Value.bound(value, "selection", [%{fields: ["host"], value: "nobody"}])
    assert none.drawing.svg == value.drawing.svg
    identity = Value.bound(value, "selection", %{"host" => "h2"})
    assert identity.drawing.svg == value.drawing.svg

    # The state column from the packed columns, never a row read.
    table = value.slots["p"].table

    {calls, column} =
      Trace.count(fn -> Selection.column(table, [%{fields: ["host"], value: "h2"}]) end, [
        {Table, :get, 2}
      ])

    assert column == [false, true, true, false]
    assert calls[{Table, :get, 2}] == 0

    {calls, _value} =
      Trace.count(fn -> Value.bound(value, "selection", [%{fields: ["host"], value: "h3"}]) end, [
        {Table, :get, 2}
      ])

    assert calls[{Table, :get, 2}] == 0
  end

  defp timeline(scale_extra, field_extra \\ %{}) do
    design = %{
      slots: %{"s" => %{fields: ["t", "v"]}},
      frames: %{
        "main" => %{
          kind: "cartesian",
          margin: @margin,
          scales: %{"x" => Map.merge(%{kind: :time}, scale_extra), "y" => %{kind: :linear}},
          axes: [%{scale: "x", side: :bottom}, %{scale: "y", side: :left}]
        }
      },
      layers: [%{kind: "line", data: "s", channels: %{"x" => "t", "y" => "v"}}]
    }

    schema =
      Schema.new!(%{"t" => %{type: :time}, "v" => Map.merge(%{type: :number}, field_extra)})

    {design, %{bindings: %{"s" => %{"t" => "t", "v" => "v"}}, schemas: %{"s" => schema}}}
  end

  defp texts(svg),
    do: Regex.scan(~r/<text[^>]*>([^<]*)</, svg, capture: :all_but_first) |> List.flatten()

  # data-preferences-rule
  @tag verifies: ["spec/05-data-and-state.md#data-preferences-rule"]
  test "a time axis with no zone of its own labels in the context's zone, one naming its own keeps it, and the rows stay UTC; a latency in milliseconds is shown in the context's unit system",
    do: data_preferences_rule()

  defp data_preferences_rule do
    rows = for h <- 0..6, do: %{"t" => at(h * 3600), "v" => h * 1000}
    delivery = Delivery.new!(rows)

    drawn = fn {design, fixture}, preferences ->
      context =
        context(fixture,
          size: {600, 240},
          preferences:
            Map.merge(%{zone: "Etc/UTC", units: :as_posted, shortcuts: %{}}, preferences)
        )

      %{"design" => design} |> Macaw.Frame.init(context) |> Value.delivery("s", delivery)
    end

    utc = drawn.(timeline(%{}), %{})
    tokyo = drawn.(timeline(%{}), %{zone: "Asia/Tokyo"})
    own = drawn.(timeline(%{zone: "America/New_York"}), %{zone: "Asia/Tokyo"})
    new_york = drawn.(timeline(%{zone: "America/New_York"}), %{})

    assert utc.drawing.models["main"].scales["x"].zone in [nil, "Etc/UTC"]
    assert tokyo.drawing.models["main"].scales["x"].zone == "Asia/Tokyo"
    assert own.drawing.models["main"].scales["x"].zone == "America/New_York"
    refute texts(tokyo.drawing.svg) == texts(utc.drawing.svg)
    assert texts(own.drawing.svg) == texts(new_york.drawing.svg)

    # The rows stay UTC: the held table is the delivery's, whatever the zone.
    assert Enum.all?(
             Macaw.Frame.Columns.read(tokyo.slots["s"].table, "t"),
             &(&1.time_zone == "Etc/UTC")
           )

    # A latency in milliseconds is shown in the context's unit system: the axis writes
    # the display unit that fits the domain, seconds past 1,500 ms.
    ms = drawn.(timeline(%{}, %{unit: "ms"}), %{units: :metric})
    assert ms.compiled.context.units == :metric
    assert Enum.any?(texts(ms.drawing.svg), &(&1 =~ ~r/\d s$/))
  end

  defp viewport_design do
    %{
      slots: %{"s" => %{fields: ["t", "v"]}},
      frames: %{
        "main" => %{
          kind: "cartesian",
          margin: @margin,
          viewport: %{scale: "x", span: 3600},
          scales: %{"x" => %{kind: :time}, "y" => %{kind: :linear, domain: [0, 100]}}
        }
      },
      layers: [%{kind: "line", data: "s", channels: %{"x" => "t", "y" => "v"}}]
    }
  end

  defp holding(n) do
    Table.new!(
      [
        {"t", :time, for(i <- 0..(n - 1), do: at(i))},
        {"v", :number, for(i <- 0..(n - 1), do: rem(i * 37, 101))}
      ],
      origin: %{source: "cpu", resolution: 1, window: "t"}
    )
  end

  # data-viewport-rule
  @tag verifies: ["spec/05-data-and-state.md#data-viewport-rule"]
  @tag :gate
  test "a viewport line over a holding 16 times its span costs at most 60,000 reductions more per delivery than over a holding of its span alone, reported with milliseconds; reading the newest reading touches the last chunk only",
    do: data_viewport_rule()

  defp data_viewport_rule do
    schema = Schema.new!(%{"t" => %{type: :time, window: true}, "v" => %{type: :number}})

    context =
      context(%{bindings: %{"s" => %{"t" => "t", "v" => "v"}}, schemas: %{"s" => schema}},
        size: {560, 200}
      )

    start = Macaw.Frame.init(%{"design" => viewport_design()}, context)
    span = holding(3600)
    long = holding(16 * 3600)

    {alone, alone_value} =
      Work.gate(fn -> Value.delivery(start, "s", Delivery.new!(span)) end)

    {sixteen, long_value} =
      Work.gate(fn -> Value.delivery(start, "s", Delivery.new!(long)) end)

    # Measured 2026-11-17: 4,793 reductions more at 16× (about 14 ms a delivery of the
    # 16× holding, the milliseconds a :benchmark run reports, spec/12).
    assert sixteen - alone <= 60_000,
           "#{sixteen - alone} reductions more at 16× (measured 4,793, about 14 ms a delivery)"

    # The 16× holding draws its newest span alone.
    [layer] = long_value.drawing.layers
    assert Table.size(layer.table) == 3601

    assert long_value.drawing.models["main"].scales["x"].domain == [
             at(16 * 3600 - 3601),
             at(16 * 3600 - 1)
           ]

    assert alone_value.faults == [] and long_value.faults == []

    # The newest reading touches the last chunk only.
    chunks = Table.chunks(long)
    {last, _first, _count} = List.last(chunks)

    {calls, _value} =
      Trace.count(fn -> Value.delivery(start, "s", Delivery.new!(long)) end, [
        {Macaw.Data.Table.Chunk, :instants, 4}
      ])

    assert length(chunks) > 2

    assert calls[{Macaw.Data.Table.Chunk, :instants, 4}] <= 2,
           inspect({calls, Macaw.Data.Table.Chunk.id(last)})
  end

  defp grid(changed) do
    for c <- 0..49, r <- 0..49 do
      state = if {c, r} == changed, do: "warn", else: "ok"
      %{"c" => "c#{c}", "r" => "r#{r}", "state" => state, "id" => "#{c}-#{r}"}
    end
  end

  defp grid_design do
    %{
      slots: %{"g" => %{fields: ["c", "r", "state", "id"], requires: %{"id" => [:identity]}}},
      interaction: %{pick: true},
      frames: %{
        "main" => %{
          kind: "cartesian",
          margin: @margin,
          scales: %{"x" => %{kind: :band}, "y" => %{kind: :band}}
        }
      },
      layers: [
        %{
          kind: "rect",
          data: "g",
          channels: %{"x0" => "c", "x1" => "c", "y0" => "r", "y1" => "r"},
          style: %{fill: {:field, "state"}}
        }
      ]
    }
  end

  # The bytes of the elements a drawing holds that the one before did not: the changed
  # dynamics a keyed render sends (spec/12 §5.1); LiveView's own diff is macaw_frame#61's.
  defp changed(before, now) do
    elements = fn svg -> Regex.scan(~r/<[^>]+>/, svg) |> List.flatten() end
    (elements.(now) -- elements.(before)) |> Enum.map(&byte_size/1) |> Enum.sum()
  end

  # data-carried-budgets-rule
  @tag verifies: ["spec/05-data-and-state.md#data-carried-budgets-rule"]
  @tag timeout: 300_000
  @tag :gate
  test "over the parity fixtures, a delivery compiles nothing at an unchanged size and schema, and the 2,500-item grid's move stays under 100 ms of server work and 200 KB of changed dynamics, measured as 12 says",
    do: data_carried_budgets_rule()

  # The parity fixtures and the 50 × 50 grid's three targets are macaw_frame#61's
  # (spec/12 §5.1, §7); here the Frame's fixture set and the grid on SVG.
  defp data_carried_budgets_rule do
    compiles = [
      {Macaw.Frame.Document, :compile, 3},
      {Macaw.Frame.Document.Compile, :run, 3},
      {Macaw.Frame.Value, :compile, 3}
    ]

    for fixture <- Fixtures.frame(), {slot, delivery} <- fixture.deliveries do
      value = value(fixture)
      {:ok, rows} = Delivery.rows(delivery)
      again = Delivery.new!(Enum.reverse(rows))
      {calls, _value} = Trace.count(fn -> Value.delivery(value, slot, again) end, compiles)
      assert Enum.all?(calls, fn {_mfa, n} -> n == 0 end), "#{fixture.name}: #{inspect(calls)}"
    end

    schema =
      Schema.new!(%{
        "c" => %{type: :category},
        "r" => %{type: :category},
        "state" => %{type: :category},
        "id" => %{type: :category, identity: true}
      })

    context =
      context(
        %{bindings: %{"g" => Map.new(~w(c r state id), &{&1, &1})}, schemas: %{"g" => schema}},
        size: {700, 450}
      )

    first =
      %{"design" => grid_design()}
      |> Macaw.Frame.init(context)
      |> Value.delivery("g", Delivery.new!(grid(nil)))

    assert first.faults == []
    move = Delivery.new!(grid({10, 20}))

    # spec/12 §5.1 holds the move to visualize's 3,350,000 reductions (≤ 100 ms); its
    # gate over the board of visualize's ChartCostTest is Macaw.Frame.PerfGridTest's.
    # Measured 2026-11-17 (macaw_frame#61): 2,738,483 on SVG, the rows packed in the
    # count, down from 4,173,711 once each item's identity and fields are written by
    # column (`Macaw.Frame.Events.write/3`).
    {work, moved} = Work.gate(fn -> Value.delivery(first, "g", move) end)

    assert work <= 3_350_000,
           "the move spent #{work} reductions, over 3,350,000 (measured 2,738,483)"

    bytes = changed(first.drawing.svg, moved.drawing.svg)
    assert bytes <= 200_000
    assert bytes < byte_size(first.drawing.svg) / 10
  end

  # -- §9 and spec/01 §9 ------------------------------------------------------------------

  # data-contract-fallbacks
  @tag verifies: ["spec/05-data-and-state.md#data-contract-fallbacks"]
  test "with none of the additions present, a fixture of each case fetches, draws and emits as the second column says",
    do: data_contract_fallbacks()

  # macaw_component 0.12 landed the reducer, the ratio and the carry (Macaw.Frame.Contract):
  # those rows are the real behavior; the window's widening and the selection in fields
  # are the core's (macaw#340), so those rows run on their fallbacks.
  defp data_contract_fallbacks do
    assert Contract.present?(:reducer) and Contract.present?(:ratio) and Contract.present?(:carry)
    assert Contract.absent() == [:window_widened, :observation, :selection_fields]

    line = fixture("line")
    rows = for i <- 0..2999, do: %{"t" => at(i), "v" => rem(i, 17)}
    source = Page.source(%{"t" => %{type: :time, window: true}, "v" => %{type: :number}}, rows)

    cell = %{
      module: Macaw.Frame,
      settings: line.settings,
      slots: %{"series" => %{source: "src", fields: %{"t" => "t", "v" => "v"}}}
    }

    # A slot's reducer in its request: the host's request carries the Frame's.
    page =
      Page.new(sources: %{"src" => source}, cells: %{"a" => cell}, size: {400, 240})
      |> Page.start()

    {request, budget} = Page.request(page, "a", "series")
    assert request.reduce == {"m4", 340} and budget == 1360
    assert page.values["a"].slots["series"].delivery.served.reduced_with == {"m4", 340}

    # The device pixel ratio in the context: budgets count device pixels.
    two =
      Page.new(sources: %{"src" => source}, cells: %{"a" => cell}, size: {400, 240}, ratio: 2)
      |> Page.start()

    {_request, 2720} = Page.request(two, "a", "series")

    # The window not widened: a brush over a number x declares no window write, and its
    # event, emitted all the same, writes no window; a cell action maps it.
    number = put_in(line.settings["design"], [:frames, "main", :scales, "x"], %{kind: :linear})
    number = Map.put(number, :interaction, %{brush: :x})
    {:ok, declarations} = Component.declarations(Macaw.Frame, %{"design" => number})
    refute Map.has_key?(declarations.writes, "window")
    numbers = for i <- 0..99, do: %{"t" => i, "v" => i}
    nvalue = points_like(number, numbers)
    {:ok, brush} = Events.gesture(nvalue, "main", %{kind: :brush, from: 10, to: 60})
    assert {:ok, %{"window" => nil}} = Surface.apply(Surface.new(), declarations, brush)

    # The selection not handed in fields: a pick writes selection, and a Frame draws none.
    scatter = Fixtures.fixture("scatter") |> elem(1)

    pts =
      Page.source(
        %{
          "host" => %{type: :category, identity: true},
          "x" => %{type: :number},
          "y" => %{type: :number}
        },
        for(i <- 1..6, do: %{"host" => "h#{i}", "x" => i, "y" => i})
      )

    pcell = %{
      module: Macaw.Frame,
      settings: scatter.settings,
      slots: %{"points" => %{source: "pts", fields: %{"host" => "host", "x" => "x", "y" => "y"}}}
    }

    picks =
      Page.new(sources: %{"pts" => pts}, cells: %{"a" => pcell, "b" => pcell}) |> Page.start()

    [item | _] = Events.items(picks.values["a"].drawing)
    picked = Page.event(picks, "a", Events.click(picks.values["a"], item.item))
    assert picked.state["selection"] == item.identity
    assert picked.values["b"] == picks.values["b"]
    refute picked.values["b"].drawing.svg =~ "data-mw-state"

    # Re-initializing with the value replaced: the drawing is carried until the first
    # delivery; without the replaced value a re-initialization starts cold.
    held = value(line)
    settings = settings(line)
    carried = Macaw.Frame.init(settings, %{held.context | size: {420, 240}}, held)
    assert carried.drawing == held.drawing
    cold = Macaw.Frame.init(settings, %{held.context | size: {420, 240}})
    assert cold.drawing == nil
    assert Value.delivery(cold, "series", line.deliveries["series"]).drawing != nil
  end

  defp points_like(design, rows) do
    schema = Schema.new!(%{"t" => %{type: :number}, "v" => %{type: :number}})

    context =
      context(
        %{bindings: %{"series" => %{"t" => "t", "v" => "v"}}, schemas: %{"series" => schema}},
        []
      )

    %{"design" => design}
    |> Macaw.Frame.init(context)
    |> Value.delivery("series", Delivery.new!(rows))
  end

  # components-contract-fallbacks
  @tag verifies: ["spec/01-components.md#components-contract-fallbacks"]
  test "with none of the contract additions present, every fixture passes the kit; the keyboard reaches every point from the written arrays, a geographic fixture and a brush over a number x declare no window write, budgets are counted at resolution 1, a hook reports no observation, and a re-initialization draws at its first delivery",
    do: components_contract_fallbacks()

  # In macaw_component 0.12's light (Macaw.Frame.Contract): its additions are taken, the
  # core's run on their fallbacks. The request transition has landed, so the keyboard
  # reaches every point through its `key` requests, answered by the value (spec/11 §5.6),
  # in place of arrays written into every drawing; each point's identity is written into
  # the drawing for its click.
  defp components_contract_fallbacks do
    assert Conformance.check(Macaw.Frame, fixtures: Fixtures.frame()) == []

    # Every point a pickable layer draws is written with its identity and fields.
    scatter = fixture("scatter")
    items = Events.items(value(scatter).drawing)
    {:ok, rows} = Delivery.rows(scatter.deliveries["points"])
    assert length(items) == length(rows)
    assert Enum.all?(items, &(&1.identity != nil and &1.value != []))

    # The keyboard reaches every point: armed, a "next" at a time from none, each answer
    # one point, the last at the end, every drawn item's key among them.
    {%{"points" => n}, armed} = Macaw.Frame.request(value(scatter), {"arm", nil})
    assert n == length(rows)

    {reached, _value} =
      Enum.map_reduce(1..n, {nil, armed}, fn seq, {from, value} ->
        payload = %{"from" => from, "moves" => ["next"], "seq" => seq}
        {%{"at" => at, "point" => point}, value} = Macaw.Frame.request(value, {"key", payload})
        {point, {at, value}}
      end)

    assert reached |> Enum.map(&{&1["series"], &1["index"]}) |> Enum.uniq() |> length() == n
    keys = for %{"key" => %{"item" => item}} <- reached, do: item
    assert Enum.sort(keys) == items |> Enum.map(& &1.item) |> Enum.sort()

    # A geographic fixture that pans and a brush over a number x declare no window write.
    geographic = fixture("geographic")
    panning = Map.put(geographic.settings["design"], :interaction, %{pan: true})
    {:ok, geo} = Component.declarations(Macaw.Frame, %{"design" => panning})
    refute Map.has_key?(geo.writes, "window")

    number =
      put_in(fixture("brush").settings["design"], [:frames, "main", :scales, "x"], %{
        kind: :linear
      })

    {:ok, brush} = Component.declarations(Macaw.Frame, %{"design" => number})
    refute Map.has_key?(brush.writes, "window")
    {:ok, timed} = Component.declarations(Macaw.Frame, fixture("brush").settings)
    assert Map.has_key?(timed.writes, "window")

    # Budgets: budget/3 counts CSS pixels, resolution 1; budget/4 reads the ratio, which
    # macaw_component 0.12 carries.
    line = fixture("line")
    css = Macaw.Frame.budget("series", line.settings, {400, 240})
    one = context(line, ratio: 1)
    assert Component.budget(Macaw.Frame, "series", line.settings, one) == {:ok, css}

    assert Component.budget(Macaw.Frame, "series", line.settings, %{one | ratio: 2}) ==
             {:ok, 2 * css}

    # A hook reports no observation: the Frame declares its observations, and its tooltip
    # keeps them but sends nothing until the runtime's observation path exists (macaw#167,
    # spec/10 §7.3).
    {:ok, info} = Component.info(Macaw.Frame)
    assert info.hooks == Macaw.Frame.Hooks.hooks()
    tooltip = File.read!("priv/static/macaw_frame/tooltip.js")
    refute tooltip =~ ~r/pushEvent\(|emit\(this, ["']observ/
    {:ok, declarations} = Component.declarations(Macaw.Frame, scatter.settings)
    assert :view in declarations.observes

    # A re-initialization draws at its first delivery: from nothing it holds no drawing
    # until one; from the value it replaces it shows that one's until then.
    held = value(line)
    cold = Macaw.Frame.init(settings(line), held.context)
    assert cold.drawing == nil

    assert Value.delivery(cold, "series", line.deliveries["series"]).drawing.svg ==
             held.drawing.svg

    assert Macaw.Frame.init(settings(line), held.context, held).drawing == held.drawing
  end
end
