defmodule Macaw.Frame.ComponentTest do
  # The Frame: its parameters, declarations and registry, its contained value and its
  # transitions (spec/01 §1–§3, §10), and the document hints the component fulfils
  # (spec/02, spec/04).
  # Not async: call counting traces Compile, and two of these tests compile modules.
  use ExUnit.Case, async: false

  import Macaw.Frame.Test.Host

  alias Macaw.Component
  alias Macaw.Component.{Conformance, Declarations}
  alias Macaw.Data.{Delivery, Schema, Table}
  alias Macaw.Frame.{Document, Fixtures, Legend, Pipeline, Sparkline, Value}
  alias Macaw.Frame.Document.{Apply, Compile}
  alias Macaw.Frame.Test.{Trace, Work}

  defmodule TestFrame do
    @moduledoc false
    use Macaw.Frame.Component,
      name: "test.frame",
      packages: [Macaw.Frame.Test.Kinds.MyCharts]
  end

  @t0 ~U[2026-01-01 00:00:00Z]

  defp declarations!(fixture, module \\ Macaw.Frame) do
    {:ok, declarations} = Component.declarations(module, fixture.settings)
    declarations
  end

  defp design_with(changes) do
    fixture("line").settings["design"] |> Map.merge(changes)
  end

  defp threshold_design do
    %{
      slots: %{"series" => %{fields: ["t", "v"]}},
      vars: %{
        "threshold" => %{type: :number, default: 5},
        "unit" => %{type: :text, default: "ms"}
      },
      frames: %{
        "main" => %{
          kind: "cartesian",
          scales: %{"x" => %{kind: :time}, "y" => %{kind: :linear, domain: [0, 30]}}
        }
      },
      layers: [
        %{kind: "line", data: "series", channels: %{"x" => "t", "y" => "v"}},
        %{kind: "rule", data: "series", channels: %{"y" => Document.var("threshold")}}
      ],
      labels: [%{anchor: {:axis, "y"}, text: "\#{var(unit)}"}]
    }
  end

  defp threshold_fixture do
    line = fixture("line")
    %{line | settings: %{"design" => threshold_design()}}
  end

  # -- §1 ----------------------------------------------------------------------------------

  # components-use
  @tag verifies: ["spec/01-components.md#components-use"]
  test "each of the three modules is a component: component?/1 holds, info/1 answers its name, [:content] and its hooks and assets; the Frame's isolation is :contained and the Sparkline's and Legend's :pure; the Frame exports init/2, delivery/3, size/2, bound/3, tick_interval/1 and tick/2",
    do: components_use()

  defp components_use do
    css = "priv/static/macaw_frame/frame.css"
    assert Component.component?(Macaw.Frame)

    # The Frame's hooks are proposal #12's (spec/10 §7): it declares none until their
    # files land; its static stylesheet is its one asset.
    assert {:ok, %{name: "macaw.frame", kinds: [:content], hooks: %{}, assets: [^css]}} =
             Component.info(Macaw.Frame)

    assert declarations!(fixture("line")).isolation == :contained
    assert Component.contained?(Macaw.Frame)

    for {fun, arity} <- [init: 2, delivery: 3, size: 2, bound: 3, tick_interval: 1, tick: 2],
        do: assert(function_exported?(Macaw.Frame, fun, arity), "#{fun}/#{arity}")

    # The Sparkline: pure, no hooks, the Frame's stylesheet.
    assert Component.component?(Sparkline)

    assert {:ok, %{name: "macaw.sparkline", kinds: [:content], hooks: %{}, assets: [^css]}} =
             Component.info(Sparkline)

    [spark | _] = Fixtures.sparkline()
    assert {:ok, %{isolation: :pure}} = Component.declarations(Sparkline, spark.settings)
    refute Component.contained?(Sparkline)

    # The shared Legend: pure, no hooks, the Frame's stylesheet.
    assert Component.component?(Legend)

    assert {:ok, %{name: "macaw.legend", kinds: [:content], hooks: %{}, assets: [^css]}} =
             Component.info(Legend)

    [legend | _] = Fixtures.legend()
    assert {:ok, %{isolation: :pure}} = Component.declarations(Legend, legend.settings)
    refute Component.contained?(Legend)
  end

  # -- §2 ----------------------------------------------------------------------------------

  # components-frame-parameters-rule
  @tag verifies: ["spec/01-components.md#components-frame-parameters-rule"]
  test "parameters/1 of the Frame answers the six parameters, each passing Parameter.check/1; settings without design are :required; a backend outside the three is {:enum, values}; binding title to a :text state validates and binding design, backend or sync is {:not_bindable, name}",
    do: components_frame_parameters_rule()

  defp components_frame_parameters_rule do
    assert {:ok, parameters} = Component.parameters(Macaw.Frame)
    assert Enum.sort(Map.keys(parameters)) == ~w(backend description design sync title view)

    for {_name, parameter} <- parameters,
        do: assert(Macaw.Data.Parameter.check(parameter) == :ok)

    assert {:error, faults} = Component.settings(Macaw.Frame, %{})
    assert {["design"], :required} in faults

    design = fixture("line").settings["design"]

    assert {:error, faults} =
             Component.settings(Macaw.Frame, %{"design" => design, "backend" => "webgl"})

    assert Enum.any?(faults, &match?({["backend"], {:enum, ["auto", "svg", "canvas"]}}, &1))

    states = %{"name" => %{type: :text}}
    written = %{"design" => design, "title" => {:state, "name"}}
    assert {:ok, %{"title" => "name"}} = Component.bind(Macaw.Frame, written, states)

    for name <- ~w(backend sync) do
      assert {:error, faults} =
               Component.bind(
                 Macaw.Frame,
                 %{"design" => design, name => {:state, "name"}},
                 states
               )

      assert Enum.any?(faults, &match?({[^name], {:not_bindable, ^name}}, &1))
    end

    # design is never bindable: declarations read it (§2.1).
    refute Map.get(parameters["design"], :bindable, false)
  end

  # components-frame-declarations-rule
  @tag verifies: ["spec/01-components.md#components-frame-declarations-rule"]
  test "for every fixture of §10, declarations/2 answers the slots, writes, local keys, events, announcements, observations, reading load, stylesheets and proxy routes this table derives from its document; equal settings answer equal declarations; a document that does not validate answers its faults under [\"design\"]; a layer declaring a reserved event name is a fault at its path",
    do: components_frame_declarations_rule()

  defp components_frame_declarations_rule do
    for fixture <- Fixtures.frame() do
      declarations = declarations!(fixture)
      assert Component.declarations(Macaw.Frame, fixture.settings) == {:ok, declarations}

      design = fixture.settings["design"]
      assert Enum.sort(Map.keys(declarations.slots)) == Enum.sort(Map.keys(design.slots))

      for {slot, %{fields: fields}} <- design.slots,
          do: assert(Enum.sort(Map.keys(declarations.slots[slot].requires)) == Enum.sort(fields))

      assert declarations.announces == [
               "point" | if(declarations.writes["selection"], do: ["selection"], else: [])
             ]

      assert :view in declarations.observes and :dwell in declarations.observes
      assert :focus_item in declarations.observes
      assert declarations.isolation == :contained
      assert declarations.actions == [] and declarations.shortcuts == []
      assert declarations.proxy_routes == []
    end

    scatter = declarations!(fixture("scatter"))
    assert scatter.writes == %{"selection" => :identity}
    assert "pick" in scatter.events
    assert :select in scatter.observes
    assert scatter.announces == ["point", "selection"]

    brush = declarations!(fixture("brush"))
    assert brush.writes["window"] == :window
    assert brush.events == ["brush", "reset"]
    assert :brush in brush.observes

    synced = declarations!(fixture("synced"))
    assert synced.local["ops"] == :time
    assert synced.local["ops.item"] == :identity
    assert declarations!(fixture("line")).local == %{}

    assert declarations!(fixture("line")).reading == :glance
    assert declarations!(fixture("two slots")).reading == :scan
    assert declarations!(fixture("facet")).reading == :scan

    bad = design_with(%{layers: [%{kind: "line", data: "nowhere", channels: %{"x" => "t"}}]})
    assert {:error, faults} = Component.declarations(Macaw.Frame, %{"design" => bad})
    assert Enum.all?(faults, &match?({["design" | _], _}, &1))

    reserved =
      design_with(%{
        layers: [
          %{
            kind: "line",
            data: "series",
            channels: %{"x" => "t", "y" => "v"},
            tooltip: %{event: "brush"}
          }
        ]
      })

    assert {:error, faults} = Component.declarations(Macaw.Frame, %{"design" => reserved})

    assert Enum.any?(
             faults,
             &match?({["design", :layers, 0 | _], {:reserved, :event, "brush"}}, &1)
           )
  end

  # components-frame-declarations-static
  @tag verifies: ["spec/01-components.md#components-frame-declarations-static"]
  test "for generated values of every bindable parameter and every variable of the fixtures' documents, declarations/2 answers the same declarations as at the defaults",
    do: components_frame_declarations_static()

  defp components_frame_declarations_static do
    for fixture <- [threshold_fixture() | Fixtures.frame()] do
      expected = declarations!(fixture)
      {:ok, variables} = Component.variables(Macaw.Frame, fixture.settings)

      for title <- ["A", "Disk use", nil], threshold <- [0, 12.5, -3] do
        settings =
          fixture.settings
          |> Map.put("title", title)
          |> Map.put("description", title)
          |> then(
            &if Map.has_key?(variables, "vars.threshold"),
              do: Map.put(&1, "vars.threshold", threshold),
              else: &1
          )

        assert Component.declarations(Macaw.Frame, settings) == {:ok, expected}
      end
    end
  end

  # components-frame-registry-rule
  @tag verifies: ["spec/01-components.md#components-frame-registry-rule"]
  test "Macaw.Frame resolves every first-cut kind and model; a Frame built with a test package resolves that package's kind as well; a document naming a kind outside the registry is {:unknown, :layer, name} at its path; a package whose kind collides with another's is refused at compile time naming both",
    do: components_frame_registry_rule()

  defp components_frame_registry_rule do
    registry = Macaw.Frame.__registry__()
    {:ok, layers} = Macaw.Frame.Layers.registry([])
    assert Map.keys(registry.layers) |> Enum.sort() == Macaw.Frame.Layers.kinds(layers)
    assert Enum.sort(Map.keys(registry.models)) == ~w(cartesian facet geographic layout polar)

    assert Map.has_key?(TestFrame.__registry__().layers, "my_charts.candlestick")

    assert Map.keys(TestFrame.__registry__().layers) -- Map.keys(registry.layers) == [
             "my_charts.candlestick"
           ]

    candle =
      design_with(%{
        slots: %{"series" => %{fields: ["t", "o", "c", "l", "h"]}},
        layers: [
          %{
            kind: "my_charts.candlestick",
            data: "series",
            channels: %{"x" => "t", "open" => "o", "close" => "c", "low" => "l", "high" => "h"}
          }
        ]
      })

    assert {:ok, _} = Component.declarations(TestFrame, %{"design" => candle})
    assert {:error, faults} = Component.declarations(Macaw.Frame, %{"design" => candle})
    assert {["design", :layers, 0, :kind], {:unknown, :layer, "my_charts.candlestick"}} in faults

    error =
      assert_raise ArgumentError, fn ->
        Code.compile_string("""
        defmodule Macaw.Frame.ComponentTest.Colliding do
          use Macaw.Frame.Component,
            name: "test.colliding",
            packages: [Macaw.Frame.Test.LayerKinds, Macaw.Frame.Test.LayerKinds.Twins]
        end
        """)
      end

    assert error.message =~ "Dot"
    assert error.message =~ "Twin"
  end

  # layers-registry-closed
  @tag verifies: ["spec/04-layer-kinds.md#layers-registry-closed"]
  test "a Frame module built with use Macaw.Frame.Component, packages: [...] holds exactly those packages' kinds; a document naming a kind outside them is refused at validation naming the kind, never at render; a bad package list fails the module's compilation",
    do: layers_registry_closed()

  defp layers_registry_closed do
    {:ok, own} = Macaw.Frame.Layers.registry([])
    {:ok, with_charts} = Macaw.Frame.Layers.registry([Macaw.Frame.Test.Kinds.MyCharts])

    assert Enum.sort(Map.keys(TestFrame.__registry__().layers)) ==
             Macaw.Frame.Layers.kinds(with_charts)

    assert Enum.sort(Map.keys(Macaw.Frame.__registry__().layers)) == Macaw.Frame.Layers.kinds(own)

    outside = design_with(%{layers: [%{kind: "sparkle", data: "series", channels: %{}}]})
    assert {:error, faults} = Component.declarations(TestFrame, %{"design" => outside})
    assert {["design", :layers, 0, :kind], {:unknown, :layer, "sparkle"}} in faults

    value = TestFrame.init(%{"design" => outside}, context(fixture("line")))
    assert value.compiled == nil
    assert {["design", :layers, 0, :kind], {:unknown, :layer, "sparkle"}} in value.faults

    assert_raise ArgumentError, fn ->
      Code.compile_string("""
      defmodule Macaw.Frame.ComponentTest.NoPackage do
        use Macaw.Frame.Component, name: "test.no_package", packages: [Enum]
      end
      """)
    end
  end

  # -- §3 ----------------------------------------------------------------------------------

  @clocks [
    {DateTime, :utc_now, 0},
    {DateTime, :utc_now, 1},
    {System, :system_time, 0},
    {System, :system_time, 1},
    {System, :monotonic_time, 0},
    {System, :monotonic_time, 1},
    {System, :os_time, 0},
    {:erlang, :spawn, 1},
    {:erlang, :spawn_link, 1},
    {:erlang, :send, 2}
  ]

  # components-value-pure
  @tag verifies: ["spec/01-components.md#components-value-pure"]
  test "for every fixture, the same sequence of init, delivery, size and bound transitions from equal inputs answers equal values, and running them reads no clock, starts no process and sends no message",
    do: components_value_pure()

  defp components_value_pure do
    run = fn fixture ->
      value(fixture)
      |> Value.size({500, 300})
      |> Value.bound("title", "Renamed")
      |> Value.bound("selection", nil)
    end

    for fixture <- Fixtures.frame() do
      assert run.(fixture) == run.(fixture)

      # The one send is the counting harness's own, handing the run's result back.
      {counts, _value} = Trace.count(fn -> run.(fixture) end, @clocks)
      {sends, counts} = Map.pop(counts, {:erlang, :send, 2})
      assert sends == 1
      assert Enum.all?(counts, fn {_mfa, n} -> n == 0 end), "#{fixture.name}: #{inspect(counts)}"
    end
  end

  # components-init-rule
  @tag verifies: ["spec/01-components.md#components-init-rule"]
  test "init/2 of each fixture compiles once: the compiled frames, their static furniture and render targets are held, faults are [] for a valid document and the document's faults otherwise; no delivery is held and render draws the assigned loading state",
    do: components_init_rule()

  defp components_init_rule do
    for fixture <- Fixtures.frame() do
      value = Macaw.Frame.init(settings(fixture), context(fixture))
      assert %Macaw.Frame.Compiled{} = value.compiled
      assert value.faults == []
      assert value.slots == %{} and value.drawing == nil
      assert Map.keys(value.compiled.models) == Map.keys(fixture.settings["design"].frames)
      assert value.compiled.regions != []
      assert render(value, fixture, drawn: :loading) =~ ~s(data-mw-drawn="loading")
    end

    {counts, _value} =
      Trace.count(
        fn -> Macaw.Frame.init(settings(fixture("line")), context(fixture("line"))) end,
        [{Compile, :run, 3}]
      )

    assert counts[{Compile, :run, 3}] == 1

    bad = Macaw.Frame.init(%{"design" => %{layers: []}}, context(fixture("line")))
    assert bad.compiled == nil
    assert {["design", :frames], :required} in bad.faults
  end

  # components-delivery-one-slot
  @tag verifies: ["spec/01-components.md#components-delivery-one-slot"]
  test "for a two-slot fixture, a delivery to one slot recomputes only the layers reading it and the furniture of the scales it moves: the other layers' segments are unchanged, nothing compiles, and the cache's parts for the other slot are reused",
    do: components_delivery_one_slot()

  defp components_delivery_one_slot do
    fixture = fixture("two slots")
    value = value(fixture)
    [series, events] = value.drawing.layers

    moved =
      delivery([%{"at" => DateTime.add(@t0, 6_000), "sha" => "def"}])

    {counts, again} =
      Trace.count(fn -> Value.delivery(value, "events", moved) end, [{Compile, :run, 3}])

    assert counts[{Compile, :run, 3}] == 0
    [series2, events2] = again.drawing.layers
    assert series2.group == series.group
    refute events2.group == events.group
    assert again.compiled == value.compiled
    assert Pipeline.last(again.cache).ran == 0
  end

  # components-delivery-same
  @tag verifies: ["spec/01-components.md#components-delivery-same"]
  @tag :gate
  test "a delivery Table.equal? to the one held answers the value unchanged, its token and drawing included, at no more than a pinned count of reductions",
    do: components_delivery_same()

  defp components_delivery_same do
    fixture = fixture("line")
    value = value(fixture)
    {:ok, rows} = Delivery.rows(fixture.deliveries["series"])
    same = delivery(rows)
    assert Value.delivery(value, "series", same) == value

    {reductions, again} = Work.gate(fn -> Value.delivery(value, "series", same) end)
    assert again == value
    # Measured 2026-11-17: 1,958 reductions for 21 rows.
    assert reductions <= 2_200
  end

  # components-delivery-faults
  @tag verifies: ["spec/01-components.md#components-delivery-faults"]
  test "a delivery its slot cannot read, and one naming another schema version, leave the drawing and token held and set the fault at [\"sources\", slot]; render draws invalid over the held drawing; the next readable delivery of the compiled version clears the fault",
    do: components_delivery_faults()

  defp components_delivery_faults do
    fixture = fixture("line")
    value = value(fixture)
    version = Schema.version(fixture.schemas["series"])

    unreadable = %Delivery{rows: [1, 2, 3], served: fixture.deliveries["series"].served}
    held = Value.delivery(value, "series", unreadable)
    assert {held.drawing, held.token} == {value.drawing, value.token}
    assert [{["sources", "series"], {:rows, _}}] = held.faults
    html = render(held, fixture)
    assert html =~ ~s(data-mw-drawn="invalid")
    assert html =~ "<svg"

    {:ok, rows} = Delivery.rows(fixture.deliveries["series"])
    other = delivery(rows, schema: "0123456789abcdef")
    held = Value.delivery(value, "series", other)

    assert held.faults == [
             {["sources", "series"], {:schema_version, "series", version, "0123456789abcdef"}}
           ]

    assert held.drawing == value.drawing

    cleared = Value.delivery(held, "series", delivery(rows, schema: version))
    assert cleared.faults == []
    refute render(cleared, fixture) =~ ~s(data-mw-drawn="invalid")
  end

  # components-size-rule
  @tag verifies: ["spec/01-components.md#components-size-rule"]
  test "size/2 at a new size compiles once and draws the held deliveries at that size, keeping the warm layouts and the cache's parts; the same size answers the value unchanged",
    do: components_size_rule()

  defp components_size_rule do
    fixture = fixture("line")
    value = value(fixture)

    {counts, sized} =
      Trace.count(fn -> Value.size(value, {800, 300}) end, [
        {Compile, :run, 3},
        {Compile, :size, 2}
      ])

    assert counts[{Compile, :run, 3}] == 0
    assert counts[{Compile, :size, 2}] == 1
    assert sized.drawing.size == {800, 300}
    assert sized.compiled.models["main"].plot.width > value.compiled.models["main"].plot.width

    assert sized.cache.cache.parts |> map_size() > 0 or
             sized.cache.registry == value.cache.registry

    assert Value.size(sized, {800, 300}) == sized
  end

  # components-bound-rule
  @tag verifies: ["spec/01-components.md#components-bound-rule"]
  test "bound/3 of title re-renders the name only; of a variable read by static furniture compiles once, carrying warm state; of a variable read only by a mark draws without compiling; of selection draws held rows selected and muted without compiling; an unknown name answers the value unchanged",
    do: components_bound_rule()

  defp components_bound_rule do
    fixture = threshold_fixture()
    value = value(fixture)

    titled = Value.bound(value, "title", "Latency")
    assert {titled.drawing, titled.token} == {value.drawing, value.token}
    assert render(titled, fixture) =~ ~s(aria-label="Latency")

    {counts, unit} =
      Trace.count(fn -> Value.bound(value, "vars.unit", "s") end, [
        {Compile, :derive, 1},
        {Compile, :run, 3}
      ])

    assert counts == %{{Compile, :derive, 1} => 1, {Compile, :run, 3} => 0}
    assert unit.drawing.svg =~ ">s</text>"
    assert unit.cache.registry == value.cache.registry

    {counts, moved} =
      Trace.count(fn -> Value.bound(value, "vars.threshold", 20) end, [
        {Compile, :derive, 1},
        {Compile, :run, 3}
      ])

    assert counts == %{{Compile, :derive, 1} => 0, {Compile, :run, 3} => 0}
    refute Macaw.Frame.Render.svg(moved.drawing) == Macaw.Frame.Render.svg(value.drawing)

    {counts, selected} =
      Trace.count(fn -> Value.bound(value, "selection", %{"t" => @t0}) end, [
        {Compile, :derive, 1},
        {Compile, :run, 3}
      ])

    assert counts == %{{Compile, :derive, 1} => 0, {Compile, :run, 3} => 0}
    assert selected.selection == %{"t" => @t0}
    refute selected.token == value.token

    assert Value.bound(value, "nonsense", 1) == value
    assert Value.bound(value, "vars.nowhere", 1) == value
  end

  defp graph_design do
    %{
      slots: %{"links" => %{fields: ["s", "t"]}, "series" => %{fields: ["a", "b"]}},
      frames: %{
        "main" => %{
          kind: "cartesian",
          scales: %{"x" => %{kind: :linear}, "y" => %{kind: :linear}}
        }
      },
      layers: [
        %{
          kind: "circle",
          data: %{slot: "links", steps: [%{op: "force", fields: ["s", "t"]}]},
          channels: %{"x" => "x", "y" => "y"}
        },
        %{kind: "line", data: "series", channels: %{"x" => "a", "y" => "b"}}
      ]
    }
  end

  defp graph_value(links) do
    fixture = fixture("line")
    context = context(fixture, bindings: %{}, schemas: %{})
    value = Macaw.Frame.init(%{"design" => graph_design()}, context)
    Value.delivery(value, "links", delivery(links))
  end

  defp positions(value) do
    [nodes | _] = value.drawing.layers

    Enum.zip(
      Table.column(nodes.table, "id"),
      Enum.zip(Table.column(nodes.table, "x"), Table.column(nodes.table, "y"))
    )
    |> Map.new()
  end

  # components-warm-layout
  @tag verifies: ["spec/01-components.md#components-warm-layout"]
  test "a force layer's positions after one delivery are the start of the next: two deliveries of the same graph move nodes from where the first left them, a node new to the graph starts cold, a node gone is dropped, and a delivery of another graph starts cold",
    do: components_warm_layout()

  defp components_warm_layout do
    links = [%{"s" => "a", "t" => "b"}, %{"s" => "b", "t" => "c"}]
    first = graph_value(links)
    cold = positions(first)

    grown = Value.delivery(first, "links", delivery(links ++ [%{"s" => "c", "t" => "d"}]))
    warm = positions(grown)
    assert Map.has_key?(warm, "d")

    for id <- ~w(a b c) do
      {x0, y0} = cold[id]
      {x1, y1} = warm[id]
      assert abs(x1 - x0) + abs(y1 - y0) < 50, "#{id} moved from where it was"
    end

    shrunk = Value.delivery(first, "links", delivery([%{"s" => "a", "t" => "b"}]))
    refute Map.has_key?(positions(shrunk), "c")

    other = Value.delivery(first, "links", delivery([%{"s" => "p", "t" => "q"}]))
    assert Map.keys(positions(other)) |> Enum.sort() == ["p", "q"]
    assert positions(other) == positions(graph_value([%{"s" => "p", "t" => "q"}]))
  end

  # components-tick
  @tag verifies: ["spec/01-components.md#components-tick"]
  test "a force fixture answers tick_interval 16 while its simulation runs and nil once settled; tick/2 at equal ms from equal values answers equal values and steps once; a fixture with no force layer answers nil",
    do: components_tick()

  defp components_tick do
    links = [%{"s" => "a", "t" => "b"}, %{"s" => "b", "t" => "c"}]
    settled = graph_value(links)
    assert Value.tick_interval(settled) == nil
    assert Value.tick(settled, 16) == settled

    running = Value.size(settled, {500, 300})
    assert Value.tick_interval(running) == 16
    stepped = Value.tick(running, 32)
    assert stepped == Value.tick(running, 32)
    refute positions(stepped) == positions(running)
    assert Pipeline.last(stepped.cache).ran == 1

    settle =
      Stream.iterate(stepped, &Value.tick(&1, 48)) |> Enum.find(&(Value.tick_interval(&1) == nil))

    assert Value.tick_interval(settle) == nil

    assert Value.tick_interval(value(fixture("line"))) == nil
  end

  # -- §10 ---------------------------------------------------------------------------------

  # components-kit
  @tag verifies: ["spec/01-components.md#components-kit"]
  test "Macaw.Component.Conformance over the Frame, the Sparkline and the Legend with the visual check set finds nothing for any fixture; a fixture built to break each of the kit's checks is found",
    do: components_kit()

  defp components_kit do
    assert Conformance.check(Macaw.Frame, fixtures: Fixtures.frame(), check_sets: [:visual]) ==
             []

    # The Sparkline runs every core check and the visual set's image, token and SVG
    # checks; a table and a tab stop are not phrasing content's (Macaw.Frame.Sparkline's
    # moduledoc), so those two find exactly that, and nothing else.
    sparks = Fixtures.sparkline()
    assert Conformance.check(Sparkline, fixtures: sparks) == []

    for check <- [:image, :token, :svg],
        do: assert(Conformance.check(check, Sparkline, fixtures: sparks) == [], "#{check}")

    assert Enum.all?(
             Conformance.check(Sparkline, fixtures: sparks, check_sets: [:visual]),
             &match?(
               {check, {_, what}}
               when {check, what} in [table: :no_table, tab_stop: {:tab_stops, 0}],
               &1
             )
           )

    # The shared Legend runs every core check and the visual set's token and SVG checks;
    # it draws no data, so an image, a table and one tab stop are not its (Macaw.Frame.Legend's
    # moduledoc): those three find exactly that, and nothing else.
    legends = Fixtures.legend()
    assert Conformance.check(Legend, fixtures: legends) == []

    for check <- [:token, :svg],
        do: assert(Conformance.check(check, Legend, fixtures: legends) == [], "#{check}")

    assert Enum.all?(
             Conformance.check(Legend, fixtures: legends, check_sets: [:visual]),
             &match?(
               {check, {_, what}}
               when check in [:image, :table, :tab_stop] and
                      (what in [:no_image, :no_table] or elem(what, 0) == :tab_stops),
               &1
             )
           )

    [line | _] = Fixtures.frame()
    broken = %{line | events: ["undeclared"]}

    assert Enum.any?(
             Conformance.check(:declarations, Macaw.Frame, fixtures: [broken]),
             &match?({:declarations, {_, {:undeclared_event, "undeclared"}}}, &1)
           )
  end

  # -- the document hints the Frame fulfils -------------------------------------------------

  # document-compile-once
  @tag verifies: ["spec/02-document.md#document-compile-once"]
  @tag :gate
  test "compiling a design then delivering 1,000 deliveries, 20 resizes and 1,000 ticks runs flatten, variable resolution, validation, kind resolution and style resolution once each; a tick's reductions do not grow with the design's number of styles or palette names",
    do: document_compile_once()

  defp document_compile_once do
    fixture = fixture("line")

    steps = [
      {Compile, :flatten, 2},
      {Apply, :variables, 2},
      {Compile, :validate, 3},
      {Compile, :layers, 4},
      {Compile, :sites, 4}
    ]

    run = fn ->
      value = Macaw.Frame.init(settings(fixture), context(fixture))

      value =
        Enum.reduce(1..1_000, value, fn i, value ->
          Value.delivery(value, "series", delivery([%{"t" => DateTime.add(@t0, i), "v" => i}]))
        end)

      value = Enum.reduce(1..20, value, &Value.size(&2, {300 + &1, 200}))
      Enum.reduce(1..1_000, value, &Value.tick(&2, &1 * 16))
    end

    {counts, _value} = Trace.count(run, steps)
    assert Enum.all?(steps, &(counts[&1] == 1)), inspect(counts)

    styled = fn n ->
      styles = Map.new(1..n, &{"s#{&1}", %{stroke: %{width: &1}}})
      design = Map.put(fixture.settings["design"], :styles, styles)
      value(%{fixture | settings: %{"design" => design}})
    end

    {few_value, many_value} = {styled.(2), styled.(200)}
    {few, _} = Work.gate(fn -> Value.tick(few_value, 16) end)
    {many, _} = Work.gate(fn -> Value.tick(many_value, 16) end)
    # A tick with nothing running is the same few reductions whatever the design holds.
    assert many <= few + 100
  end

  # document-budget-rule
  @tag verifies: ["spec/02-document.md#document-budget-rule"]
  test "budget 500 asks every slot for 500 rows, {:per_px, 0.5} asks ceil(0.5 × plot width), nil derives, and a negative or zero budget is {:type, :budget}",
    do: document_budget_rule()

  defp document_budget_rule do
    fixture = fixture("two slots")
    design = fixture.settings["design"]
    ctx = context(fixture, size: {560, 200})
    budget = &Component.budget(Macaw.Frame, &1, %{"design" => &2}, ctx)

    fixed = Map.put(design, :budget, 500)
    assert budget.("series", fixed) == {:ok, 500}
    assert budget.("events", fixed) == {:ok, 500}

    # The plot is 560 less the margins of 40 and 20: 500 pixels.
    assert budget.("series", Map.put(design, :budget, {:per_px, 0.5})) == {:ok, 250}
    assert budget.("series", Map.put(design, :budget, nil)) == {:ok, 2000}
    assert budget.("events", design) == {:ok, 500}

    for bad <- [0, -5] do
      assert {:error, faults} = Document.check(Map.put(design, :budget, bad))
      assert {[:budget], {:type, :budget}} in faults
    end
  end

  # document-vars-binding
  @tag verifies: ["spec/02-document.md#document-vars-binding"]
  test "a placement giving vars %{\"unit\" => \"ms\"} draws the design with \"ms\" where var(\"unit\") stood; \"vars.unit\" bound to a state source of its type validates and one of another type is {:state_type, …}; a :term var bound to state is {:not_bindable, \"vars.<name>\"}; a change of the state reaches the Frame through bound/3 with no re-fetch",
    do: document_vars_binding()

  defp document_vars_binding do
    fixture = threshold_fixture()
    given = %{fixture | settings: Map.put(fixture.settings, "vars.unit", "ms")}
    assert value(given).drawing.svg =~ ">ms</text>"

    design = threshold_design()
    written = %{"design" => design, "vars.unit" => {:state, "unit"}}

    assert {:ok, %{"vars.unit" => "unit"}} =
             Component.bind(Macaw.Frame, written, %{"unit" => %{type: :text}})

    assert {:error, faults} = Component.bind(Macaw.Frame, written, %{"unit" => %{type: :number}})
    assert Enum.any?(faults, &match?({["vars.unit"], {:state_type, "unit", :number, :text}}, &1))

    term = put_in(design, [:vars, "blob"], %{type: :term, default: 1})
    written = %{"design" => term, "vars.blob" => {:state, "blob"}}
    assert {:error, faults} = Component.bind(Macaw.Frame, written, %{"blob" => %{type: :number}})
    assert Enum.any?(faults, &match?({["vars.blob"], {:not_bindable, "vars.blob"}}, &1))

    value = value(fixture)
    changed = Value.bound(value, "vars.unit", "s")
    assert changed.drawing.svg =~ ">s</text>"
    assert changed.slots == value.slots
  end

  # document-layer-tooltip
  @tag verifies: ["spec/02-document.md#document-layer-tooltip"]
  test "a layer with event \"point_click\" declares it among the Frame's events; event \"brush\" is {:reserved, :event, \"brush\"}; event and context_event alike is {:same_name, :event}; a field with a declared name carries the name beside the value",
    do: document_layer_tooltip()

  defp document_layer_tooltip do
    tooltip = fn tooltip ->
      design_with(%{
        layers: [
          %{
            kind: "line",
            data: "series",
            channels: %{"x" => "t", "y" => "v"},
            tooltip: tooltip
          }
        ]
      })
    end

    assert {:ok, declarations} =
             Component.declarations(Macaw.Frame, %{"design" => tooltip.(%{event: "point_click"})})

    assert Declarations.emits?(declarations, "point_click")

    assert {:error, faults} =
             Component.declarations(Macaw.Frame, %{"design" => tooltip.(%{event: "brush"})})

    assert Enum.any?(faults, &match?({_, {:reserved, :event, "brush"}}, &1))

    same = tooltip.(%{event: "point_click", context_event: "point_click"})
    assert {:error, faults} = Component.declarations(Macaw.Frame, %{"design" => same})
    assert Enum.any?(faults, &match?({_, {:same_name, :event}}, &1))

    fixture = fixture("line")
    schema = Schema.new!(%{"t" => %{type: :time}, "v" => %{type: :number, label: "Load"}})

    named = %{
      fixture
      | settings: %{"design" => tooltip.(%{fields: ["v"]})},
        schemas: %{"series" => schema}
    }

    assert value(named).drawing.svg =~ "Load"
  end
end
