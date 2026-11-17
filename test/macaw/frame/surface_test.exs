defmodule Macaw.Frame.SurfaceTest do
  # The Frame on a surface: the state it writes, its `:local` keys, its events and what it
  # replaces (spec/01 §5), and what a Scene draws through Macaw.Draw (spec/01 §8).
  use ExUnit.Case, async: true

  import Macaw.Frame.Test.Host

  alias Macaw.Component
  alias Macaw.Data.Event
  alias Macaw.Draw.IR.{Element, Transform}
  alias Macaw.Frame.{Events, Local}
  alias Macaw.Frame.Test.Surface

  @t0 ~U[2026-01-01 00:00:00Z]

  doctest Macaw.Frame.Local
  doctest Macaw.Frame.Events

  defp declarations!(settings) do
    {:ok, declarations} = Component.declarations(Macaw.Frame, settings)
    declarations
  end

  defp design(name), do: fixture(name).settings["design"]

  # A fixture with its design changed by `fun`.
  defp changed(name, fun) do
    fixture = fixture(name)
    %{fixture | settings: Map.update!(fixture.settings, "design", fun)}
  end

  defp applied(state, declarations, {:ok, %Event{} = event}),
    do: Surface.apply(state, declarations, event)

  # -- §5.1 ---------------------------------------------------------------------------------

  # components-writes-rule
  @tag verifies: ["spec/01-components.md#components-writes-rule"]
  test "a fixture that picks declares writes of selection and one that brushes a time x writes of window; on a test surface a pick event changes selection and a brush event changes window through Macaw.State.apply/2, and the Frame's other events change neither",
    do: components_writes_rule()

  defp components_writes_rule do
    scatter = fixture("scatter")
    picks = declarations!(scatter.settings)
    assert picks.writes == %{"selection" => :identity}

    brush = fixture("brush")
    brushes = declarations!(brush.settings)
    assert brushes.writes == %{"window" => :window}

    # A pick writes the item's declared identity into selection.
    value = value(scatter)
    {:ok, state} = applied(Surface.new(), picks, Events.click(value, "main.0.1"))
    assert state["selection"] == %{"host" => "h2"}
    assert state["window"] == nil

    # A finished brush writes its band into window.
    context = value(brush).context
    band = Events.brush(context, "main", @t0, DateTime.add(@t0, 3_600))
    {:ok, state} = applied(Surface.new(), brushes, band)
    assert state["window"] == %{from: @t0, to: DateTime.add(@t0, 3_600)}
    assert state["selection"] == nil

    # The Frame's other events change neither: a pick of nothing, and a layer's event
    # on a row with no declared identity, both carrying a list. A reset clears window,
    # which is what it means (§5.1).
    {:ok, brushed} = applied(Surface.new(), brushes, band)

    evented =
      changed("brush", fn design ->
        update_in(
          design,
          [:layers, Access.at(0)],
          &Map.put(&1, :tooltip, %{event: "point_click"})
        )
      end)

    evented_value = value(evented)
    evented_declarations = declarations!(evented.settings)
    [%{item: item} | _] = Events.items(evented_value.drawing)

    assert {:ok, %Event{name: "point_click", identity: nil}} =
             click = Events.click(evented_value, item)

    for event <- [Events.nothing(context, "main"), click] do
      assert applied(brushed, evented_declarations, event) == {:ok, brushed}
      assert applied(brushed, brushes, event) == {:ok, brushed}
    end

    assert {:ok, %{"window" => nil}} = applied(brushed, brushes, Events.reset(context, "main"))
  end

  # -- §5.2 ---------------------------------------------------------------------------------

  # components-local-rule
  @tag verifies: ["spec/01-components.md#components-local-rule"]
  test "a fixture in group \"ops\" over a time x declares ops as :time, ops.brush as :window and ops.item as :identity; one over a band x declares only ops.item; a panned map declares ops.item and ops.view as :box; one with no group declares no keys; the adapter writes a time as epoch milliseconds, a window as a pair and an identity's time field in UTC ISO 8601",
    do: components_local_rule()

  defp components_local_rule do
    timed = Map.put(design("synced"), :interaction, %{brush: :x})

    assert declarations!(%{"design" => timed, "sync" => "ops"}).local == %{
             "ops" => :time,
             "ops.brush" => :window,
             "ops.item" => :identity
           }

    assert declarations!(%{"design" => design("bar"), "sync" => "ops"}).local == %{
             "ops.item" => :identity
           }

    panned = Map.put(design("geographic"), :interaction, %{pan: true})

    assert declarations!(%{"design" => panned, "sync" => "ops"}).local == %{
             "ops.item" => :identity,
             "ops.view" => :box
           }

    for name <- ["line", "bar", "geographic", "brush"],
        do: assert(declarations!(%{"design" => design(name)}).local == %{})

    # The adapter's spelling.
    assert Local.value(:time, ~U[2026-01-01 00:00:00Z]) == {:ok, 1_767_225_600_000}
    assert Local.value(:number, 2.5) == {:ok, 2.5}

    assert Local.value(:window, %{from: ~U[1970-01-01 00:00:01Z], to: ~U[1970-01-01 00:00:02Z]}) ==
             {:ok, [1000, 2000]}

    assert Local.value(:window, %{from: 2, to: 5}) == {:ok, [2, 5]}

    assert Local.value(:box, %{west: -10, south: 40, east: 5, north: 55}) ==
             {:ok, [-10, 40, 5, 55]}

    {:ok, paris} = DateTime.new(~D[2026-01-01], ~T[01:00:00], "Etc/UTC")

    assert Local.value(:identity, %{"host" => "a", "at" => paris}) ==
             {:ok, %{"host" => "a", "at" => "2026-01-01T01:00:00Z"}}

    assert Local.value(:time, nil) == {:ok, nil}
    assert {:error, [{[1], {:type, :window}}]} = Local.value(:window, "soon")
    assert {:error, [{[0], {:enum, _}}]} = Local.value(:color, "red")
  end

  # -- §5.3 ---------------------------------------------------------------------------------

  # components-events-rule
  @tag verifies: ["spec/01-components.md#components-events-rule"]
  test "each event of the table is built through Event.new/1 with the context's instance, the holder's now and its element, identity and value as the table says; a pick on a row with no declared identity carries identity nil and a list value, and applying it changes neither selection nor window; a click on an item of a layer declaring an event emits that event",
    do: components_events_rule()

  defp components_events_rule do
    scatter = value(fixture("scatter"))
    context = scatter.context
    frame = %{frame: "main", item: nil, path: []}
    from = @t0
    to = DateTime.add(@t0, 60)
    box = %{west: -10, south: 40, east: 5, north: 55}

    events = [
      {Events.click(scatter, "main.0.2"), "pick",
       %{frame: "main", item: "symbol", path: ["symbol"]}, %{"host" => "h3"},
       [["host", "h3"], ["x", 3], ["y", 1]]},
      {Events.nothing(context, "main"), "pick", frame, nil, []},
      {Events.brush(context, "main", from, to), "brush", frame, nil, %{from: from, to: to}},
      {Events.zoom(context, "main", from, to), "zoom", frame, nil, %{from: from, to: to}},
      {Events.reset(context, "main"), "reset", frame, nil, nil},
      {Events.view(context, "main", box), "view", frame, nil, %{box: box}}
    ]

    for {{:ok, event}, name, element, identity, value} <- events do
      assert %Event{instance: "f1", time: @t0, initiator: :visitor} = event

      assert {event.name, event.element, event.identity, event.value} ==
               {name, element, identity, value}

      # Built through Event.new/1: the same fields build the same event.
      assert Event.new(Map.from_struct(event)) == {:ok, event}

      if name not in Events.window_writers(), do: assert(is_list(event.value))
    end

    # A pick on a row whose slot declares no identity: identity nil, a list value; it
    # writes neither selection nor window.
    picking =
      changed("brush", &Map.put(&1, :interaction, %{brush: :x, pick: true}))

    value = value(picking)
    declarations = declarations!(picking.settings)
    assert Map.has_key?(declarations.writes, "window")
    [%{item: item} | _] = Events.items(value.drawing)
    {:ok, pick} = Events.click(value, item)

    assert pick.name == "pick" and pick.identity == nil and is_list(pick.value) and
             pick.value != []

    assert Surface.apply(Surface.new(), declarations, pick) == {:ok, Surface.new()}

    # A click on an item of a layer declaring an event emits that event.
    clicking =
      changed("scatter", fn design ->
        update_in(
          design,
          [:layers, Access.at(0)],
          &Map.put(&1, :tooltip, %{event: "point_click"})
        )
      end)

    clicked = value(clicking)
    assert "point_click" in declarations!(clicking.settings).events

    assert {:ok, %Event{name: "point_click", identity: %{"host" => "h1"}}} =
             Events.click(clicked, "main.0.0")

    # The identity and fields the server wrote into the drawing, never an ordinal.
    assert clicked.drawing.svg =~ ~s(data-mw-identity="{&quot;host&quot;:&quot;h1&quot;}")
    assert Events.click(clicked, "main.0.99") == :error
    assert Events.items(value(fixture("line")).drawing) == []
  end

  # -- §5.4 ---------------------------------------------------------------------------------

  # components-variables-rule
  @tag verifies: ["spec/01-components.md#components-variables-rule"]
  test "variables/1 answers each declared variable of a fixture as a bindable parameter with its type and default; a cell binding vars.threshold to a :number state validates and binding it to a :text state is {:state_type, …}; a variable with no default bound to state is :bindable_without_default; a :term variable bound to state is {:not_bindable, \"vars.<name>\"}; a change of the state reaches the value through bound/3",
    do: components_variables_rule()

  defp components_variables_rule do
    fixture = fixture("variable")

    design =
      put_in(fixture.settings["design"], [:vars, "threshold"], %{type: :number, default: 5})

    assert {:ok, %{"vars.unit" => %{type: :text, default: "ms"}}} =
             Macaw.Frame.variables(fixture.settings)

    assert {:ok, parameters} = Macaw.Frame.variables(%{"design" => design})
    assert parameters["vars.threshold"] == %{type: :number, default: 5}
    assert map_size(parameters) == 2

    bind = fn design, name, type ->
      settings = %{"design" => design, "vars.#{name}" => {:state, "s"}}
      Component.bind(Macaw.Frame, settings, %{"s" => %{type: type}})
    end

    assert {:ok, %{"vars.threshold" => "s"}} = bind.(design, "threshold", :number)
    assert {:error, faults} = bind.(design, "threshold", :text)
    assert Enum.any?(faults, &match?({["vars.threshold"], {:state_type, "s", _, _}}, &1))

    no_default = put_in(design, [:vars, "limit"], %{type: :number})

    assert {:error, [{["vars.limit"], :bindable_without_default}]} =
             bind.(no_default, "limit", :number)

    term = put_in(design, [:vars, "blob"], %{type: :term, default: 1})
    assert {:error, faults} = bind.(term, "blob", :number)
    assert Enum.any?(faults, &match?({["vars.blob"], {:not_bindable, "vars.blob"}}, &1))

    value = value(fixture)
    changed = Macaw.Frame.Value.bound(value, "vars.unit", "s")
    assert changed.drawing.svg =~ ">s</text>"
    refute changed.drawing.svg == value.drawing.svg
    assert changed.slots == value.slots
  end

  # -- §5.5 ---------------------------------------------------------------------------------

  # The modules that measure or check other code in a process of their own, by design:
  # the benchmark harness and the layer kit, never on the Frame's own paths.
  @harnesses ["lib/macaw/frame/benchmark.ex", "lib/macaw/frame/layer_kit.ex"]

  # components-no-board
  @tag verifies: ["spec/01-components.md#components-no-board"]
  test "no Macaw.Frame module holds a variable cascade, a selection holder, a drill node, a sync-group bus or a process; the Frame's only inputs are its settings, its context, its deliveries and bound/3",
    do: components_no_board()

  defp components_no_board do
    files = Path.wildcard("lib/macaw/frame/**/*.ex") ++ ["lib/macaw/frame.ex"]

    process =
      ~r/\b(spawn|spawn_link|spawn_monitor|GenServer|Agent\.|Task\.|Registry\.(start_link|register|lookup)|send\(|receive do|:ets\.|:persistent_term|Process\.(put|get))/

    # A board's mechanisms by their names: the variable cascade, the interaction holder,
    # the drill node, the sync bus and the board's messages.
    board =
      ~r/own_vars|Board\.vars|defmodule [\w.]*(Board|Interaction|Holder)\b|\bdrill\b|VisualizeSync|vis:sync|visualize_event|visualize_observation/

    for file <- files -- @harnesses do
      source = File.read!(file)
      refute source =~ process, "#{file} holds a process"
      refute source =~ board, "#{file} holds a board's mechanism"
    end

    # The Frame's inputs: its settings and context (init), its deliveries, its size, a
    # bound input and the page's ticks; everything else it exports is a declaration or
    # what a slot asks of its request (spec/05 §2, §3).
    {:ok, info} = Component.info(Macaw.Frame)
    assert info.kinds == [:content]

    exported =
      Macaw.Frame.__info__(:functions) -- [__component__: 0, __registry__: 0]

    assert Enum.sort(exported) ==
             Enum.sort(
               parameters: 0,
               declarations: 1,
               variables: 1,
               budget: 3,
               budget: 4,
               order: 2,
               reducer: 3,
               reducer: 4,
               init: 2,
               init: 3,
               delivery: 3,
               size: 2,
               bound: 3,
               tick_interval: 1,
               tick: 2,
               request: 2,
               # The drawing's binary segments handed to the runtime, an output (spec/10 §6).
               segments: 1,
               render: 2
             )
  end

  # -- §8 -----------------------------------------------------------------------------------

  # components-scene-draw
  @tag verifies: ["spec/01-components.md#components-scene-draw"]
  test "a scene camera's transform from Macaw.Draw maps a pane's scene rectangle to the CSS box the container would size it at, and the scene's furniture renders as SVG with nothing inline",
    do: components_scene_draw()

  defp components_scene_draw do
    # The camera: scene units to the container's CSS pixels, panned then zoomed.
    camera = Transform.translate(40, 25) |> Transform.scale(1.5)
    matrix = Transform.to_matrix(camera)

    box = fn {x, y, w, h} ->
      corners =
        for point <- [{x, y}, {x + w, y}, {x, y + h}, {x + w, y + h}],
            do: Transform.apply_matrix(matrix, point)

      {xs, ys} = Enum.unzip(corners)
      {Enum.min(xs), Enum.min(ys), Enum.max(xs) - Enum.min(xs), Enum.max(ys) - Enum.min(ys)}
    end

    # A pane at (100, 60) of 200 × 120 scene units is shown at 1.5 times its size, moved
    # by the pan: the CSS box its cell lays out at.
    assert box.({100, 60, 200, 120}) == {190.0, 115.0, 300.0, 180.0}
    assert box.({0, 0, 10, 10}) == {40.0, 25.0, 15.0, 15.0}

    # The scene's furniture: a background, a grid line, a connector between two panes
    # and a label, drawn as scene IR under the camera and written by the SVG renderer.
    furniture =
      Element.group(
        [
          Element.rect(0, 0, 800, 600, %{fill: "var(--mw-background, #ffffff)"}),
          Element.line(0, 300, 800, 300, %{stroke: "var(--mw-grid, #e5e5e5)"}),
          Element.line(300, 120, 420, 180, %{stroke: "var(--mw-axis, #666666)"}),
          Element.text("ingest → store", 360, 140, %{fill: "var(--mw-text, #333333)"})
        ],
        attrs: %{class: "mw-scene-furniture"},
        transform: camera
      )

    {:ok, svg} = Macaw.Draw.Render.to_string(furniture, :svg, [])
    svg = IO.iodata_to_binary(svg)
    assert svg =~ ~s|transform="translate(40,25) scale(1.5)"|
    assert svg =~ "<rect" and svg =~ "<line" and svg =~ "<text"

    for inline <- [~r/\sstyle=/, ~r/<style/, ~r/<script/, ~r/\son[a-z]+=/],
        do: refute(svg =~ inline)
  end
end
