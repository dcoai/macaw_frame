defmodule Macaw.Frame.DataInteractionTest do
  # Interactions write state (spec/05 §6): a brush, a pick, a zoom and a pan become
  # events the host applies, and linking is the page's. On a test surface
  # (Macaw.Frame.Test.Page, a restated host: macaw's core is no dependency).
  use ExUnit.Case, async: true

  alias Macaw.Frame.{Columns, Events, Fixtures}
  alias Macaw.Frame.Test.Page

  @t0 ~U[2026-01-01 00:00:00Z]
  @margin %{top: 10, right: 20, bottom: 10, left: 40}

  defp at(s), do: DateTime.add(@t0, s, :second)

  defp cartesian(x \\ %{kind: :time}),
    do: %{kind: "cartesian", margin: @margin, scales: %{"x" => x, "y" => %{kind: :linear}}}

  defp series(interaction) do
    %{
      slots: %{"s" => %{fields: ["t", "v"]}},
      interaction: interaction,
      frames: %{"main" => cartesian()},
      layers: [%{kind: "line", data: "s", channels: %{"x" => "t", "y" => "v"}}]
    }
  end

  defp timed(n, step, k \\ 1) do
    rows = for i <- 0..(n - 1), do: %{"t" => at(i * step), "v" => i * k}
    Page.source(%{"t" => %{type: :time, window: true}, "v" => %{type: :number}}, rows)
  end

  defp frame_cell(design, source, slot \\ "s", fields \\ %{"t" => "t", "v" => "v"}),
    do: %{
      module: Macaw.Frame,
      settings: %{"design" => design},
      slots: %{slot => %{source: source, fields: fields}}
    }

  defp bars do
    %{
      slots: %{"c" => %{fields: ["k", "n"]}},
      frames: %{"main" => cartesian(%{kind: :band})},
      layers: [
        %{kind: "rect", data: "c", channels: %{"x0" => "k", "x1" => "k", "y0" => 0, "y1" => "n"}}
      ]
    }
  end

  defp categories,
    do:
      Page.source(%{"k" => %{type: :category}, "n" => %{type: :number}}, [
        %{"k" => "a", "n" => 1},
        %{"k" => "b", "n" => 3}
      ])

  # data-brush-rule
  @tag verifies: ["spec/05-data-and-state.md#data-brush-rule"]
  test "on a test surface of two Frames over time sources, a brush event on one writes window and both Frames' time slots are re-fetched for the band and drawn from it; a band under five pixels emits nothing; a Frame over a category-only source is neither fetched nor redrawn",
    do: data_brush_rule()

  defp data_brush_rule do
    page =
      Page.new(
        sources: %{"cpu" => timed(120, 60), "mem" => timed(120, 60, 3), "cats" => categories()},
        cells: %{
          "a" => frame_cell(series(%{brush: :x}), "cpu"),
          "b" => frame_cell(series(%{}), "mem"),
          "c" => frame_cell(bars(), "cats", "c", %{"k" => "k", "n" => "n"})
        },
        size: {560, 200}
      )
      |> Page.start()

    before = length(page.fetches)
    a = page.values["a"]
    from = at(1800)
    to = at(3600)
    assert {:ok, brush} = Events.gesture(a, "main", %{kind: :brush, from: from, to: to})
    assert brush.name == "brush"

    brushed = Page.event(page, "a", brush)
    assert brushed.state["window"] == %{from: from, to: to}
    refetched = brushed.fetches |> Enum.drop(before) |> Enum.map(& &1.source) |> Enum.sort()
    assert refetched == ["cpu", "mem"]

    for cell <- ["a", "b"] do
      held = brushed.values[cell].slots["s"]
      assert held.delivery.served.window == [from, to]
      ts = Columns.read(held.table, "t")

      assert Enum.all?(
               ts,
               &(DateTime.compare(&1, from) != :lt and DateTime.compare(&1, to) != :gt)
             )

      refute brushed.values[cell].drawing == page.values[cell].drawing
    end

    # The category-only Frame is neither fetched nor redrawn.
    assert brushed.values["c"] == page.values["c"]

    # A band under five pixels emits nothing: a click on the plot keeps the window. At
    # 500 pixels over 7,140 s, 4 pixels is about 57 s.
    assert Events.gesture(a, "main", %{kind: :brush, from: at(1800), to: at(1857)}) == :none
  end

  defp points_design do
    Fixtures.fixture("scatter") |> elem(1) |> Map.fetch!(:settings) |> Map.fetch!("design")
  end

  defp points_source do
    rows = for i <- 1..6, do: %{"host" => "h#{i}", "x" => i, "y" => rem(i * 5, 7)}

    Page.source(
      %{
        "host" => %{type: :category, identity: true},
        "x" => %{type: :number},
        "y" => %{type: :number}
      },
      rows
    )
  end

  # data-pick-rule
  @tag verifies: ["spec/05-data-and-state.md#data-pick-rule"]
  test "on a test surface of a Frame and the built-in table over one source with a declared identity, a pick on a datum writes selection with that identity, and the table renders the row selected; a pick of nothing mapped by a cell action clears it",
    do: data_pick_rule()

  defp data_pick_rule do
    source = points_source()

    cell =
      frame_cell(points_design(), "pts", "points", %{"host" => "host", "x" => "x", "y" => "y"})

    cell = Map.put(cell, :actions, %{"pick" => {:set, "selection"}})
    page = Page.new(sources: %{"pts" => source}, cells: %{"chart" => cell}) |> Page.start()
    value = page.values["chart"]

    [_first, second | _] = Events.items(value.drawing)
    picked = Page.event(page, "chart", Events.click(value, second.item))
    assert picked.state["selection"] == second.identity
    assert %{"host" => host} = second.identity

    rows = Macaw.Data.Table.rows!(source.table)
    table = Page.table(picked, rows)
    assert table =~ ~s(<tr aria-selected="true"><td>#{host}</td>)
    assert length(Regex.scan(~r/aria-selected="true"/, table)) == 1

    # A pick of nothing writes nothing by itself; the cell's action maps it to clearing.
    cleared = Page.event(picked, "chart", Events.nothing(value.context, "main"))
    assert cleared.state["selection"] == nil
    refute Page.table(cleared, rows) =~ ~s(aria-selected="true")
  end

  # data-zoom-rule
  @tag verifies: ["spec/05-data-and-state.md#data-zoom-rule"]
  test "a zoom to 60% of the served span emits nothing and redraws on the client; a zoom to 40% emits zoom with the domain, writes window, and the slot is re-fetched at its budget over the narrower window",
    do: data_zoom_rule()

  defp data_zoom_rule do
    page =
      Page.new(
        sources: %{"cpu" => timed(1000, 10)},
        cells: %{"a" => frame_cell(series(%{zoom: :x}), "cpu")},
        size: {560, 200}
      )
      |> Page.start()

    # A served window: the page's window over the first 10,000 s.
    page = Page.set_state(page, "window", %{from: at(0), to: at(10_000)})
    value = page.values["a"]
    assert value.slots["s"].delivery.served.window == [at(0), at(10_000)]
    before = length(page.fetches)

    # 60 % of the served span, inside it: the client scales what it drew.
    assert Events.gesture(value, "main", %{kind: :zoom, from: at(2000), to: at(8000)}) == :none

    # 40 %: zoom, with the domain, which writes window and re-fetches at the budget.
    assert {:ok, zoom} =
             Events.gesture(value, "main", %{kind: :zoom, from: at(3000), to: at(7000)})

    assert zoom.name == "zoom" and zoom.value == %{from: at(3000), to: at(7000)}

    zoomed = Page.event(page, "a", zoom)
    assert zoomed.state["window"] == %{from: at(3000), to: at(7000)}
    assert [%{source: "cpu", budget: 2000, request: request}] = Enum.drop(zoomed.fetches, before)
    assert request.window == [at(3000), at(7000)]
    assert zoomed.values["a"].slots["s"].delivery.served.window == [at(3000), at(7000)]
  end

  # data-pan-rule
  @tag verifies: ["spec/05-data-and-state.md#data-pan-rule"]
  test "a view event carries the viewport's box, across the antimeridian too; mapped by a cell action to a state bound into the request, the point slot is fetched for the box and the tiles follow without a fetch of data",
    do: data_pan_rule()

  defp data_pan_rule do
    {:ok, url} = Macaw.Layers.Url.new("https://tile.example/{z}/{x}/{y}.png")

    design = %{
      slots: %{"sites" => %{fields: ["lon", "lat"]}},
      interaction: %{pan: true},
      frames: %{"main" => %{kind: "geographic", projection: %{type: "mercator"}}},
      layers: [
        %{kind: "tiles", tiles: %{url: url, attribution: "© Example"}},
        %{
          kind: "circle",
          data: %{slot: "sites", steps: [%{op: "projection", fields: ["lon", "lat"]}]},
          channels: %{"x" => "x", "y" => "y"}
        }
      ]
    }

    rows =
      for {lon, lat} <- [{-175, 0}, {0, 40}, {175, 0}],
          do: %{"lon" => lon, "lat" => lat, "at" => {lon, lat}}

    source =
      Page.source(
        %{
          "lon" => %{type: :number},
          "lat" => %{type: :number},
          "at" => %{type: :point, window: true}
        },
        rows
      )

    cell =
      frame_cell(design, "places", "sites", %{"lon" => "lon", "lat" => "lat"})
      |> Map.merge(%{
        params: %{"sites" => %{box: {:state, "box"}}},
        actions: %{"view" => {:set, "box"}}
      })

    page =
      Page.new(
        sources: %{"places" => source},
        state: %{"box" => nil},
        cells: %{"map" => cell},
        size: {600, 300}
      )
      |> Page.start()

    value = page.values["map"]

    # The Frame declares no window write for a geographic view (spec/01 §9): the view is
    # mapped by the cell's action.
    {:ok, declarations} = Macaw.Component.declarations(Macaw.Frame, cell.settings)
    refute Map.has_key?(declarations.writes, "window")

    {:ok, view} = Events.gesture(value, "main", %{kind: :pan, scale: 600, translate: [300, 600]})
    assert %{box: %{west: _, south: _, east: _, north: _}} = view.value

    # Across the antimeridian: west east of east.
    {:ok, crossing} = Events.gesture(value, "main", %{kind: :pan, rotate: [-180, 0], scale: 100})
    assert %{box: %{west: w, east: e}} = crossing.value
    assert w > e

    viewed = Page.event(page, "map", view)
    [_start, fetch] = Page.fetches(viewed, "places")
    assert fetch.request.box == view.value.box
    assert Columns.read(viewed.values["map"].slots["sites"].table, "lon") == [0]

    # The tiles follow through their proxy route: no source is fetched for them.
    assert Enum.map(viewed.fetches, & &1.source) |> Enum.uniq() == ["places"]
    assert viewed.values["map"].drawing.svg =~ "/macaw/proxy/macaw.frame/tiles/"
  end

  # data-linking-rule
  @tag verifies: ["spec/05-data-and-state.md#data-linking-rule"]
  test "a Frame's value holds no reference to another instance, and two Frames on one surface share a selection only through Macaw.State; a threshold bound to a state source moves a rule layer when a control's event sets the state",
    do: data_linking_rule()

  defp data_linking_rule do
    cell =
      frame_cell(points_design(), "pts", "points", %{"host" => "host", "x" => "x", "y" => "y"})

    page =
      Page.new(
        sources: %{"pts" => points_source()},
        cells: %{"one" => cell, "two" => cell},
        stand_ins: [:selection_fields]
      )
      |> Page.start()

    # A value holds no other instance: no process, no reference, no other cell's value.
    for {_cell, value} <- page.values do
      refute contains?(value, &(is_pid(&1) or is_reference(&1) or is_port(&1)))

      assert Enum.all?(Map.from_struct(value), fn {_k, v} ->
               not is_struct(v, Macaw.Frame.Value)
             end)
    end

    # The selection reaches the other Frame only through the page's state.
    one = page.values["one"]
    [item | _] = Events.items(one.drawing)
    picked = Page.event(page, "one", Events.click(one, item.item))
    assert picked.state["selection"] == item.identity
    assert picked.values["two"].selection == Page.fields(item.identity, [])
    assert picked.values["two"].drawing.svg =~ ~s(data-mw-state="selected")

    # A threshold bound to a state source moves a rule layer when a control sets it.
    threshold = %{
      slots: %{"s" => %{fields: ["t", "v"]}},
      vars: %{"threshold" => %{type: :number, default: 5}},
      frames: %{"main" => cartesian()},
      layers: [
        %{kind: "line", data: "s", channels: %{"x" => "t", "y" => "v"}},
        %{kind: "rule", data: "s", channels: %{"y" => Macaw.Frame.Document.var("threshold")}}
      ]
    }

    rule = frame_cell(threshold, "cpu") |> Map.put(:vars, %{"threshold" => {:state, "limit"}})

    page =
      Page.new(sources: %{"cpu" => timed(20, 60)}, state: %{"limit" => 5}, cells: %{"r" => rule})
      |> Page.start()

    before = page.values["r"]
    moved = Page.set_state(page, "limit", 12)
    after_ = moved.values["r"]
    assert after_.faults == []
    refute Macaw.Frame.Render.svg(after_.drawing) == Macaw.Frame.Render.svg(before.drawing)
    assert after_.compiled.values["threshold"] == 12
    assert moved.fetches == page.fetches
  end

  defp contains?(term, fun) do
    cond do
      fun.(term) -> true
      is_struct(term) -> term |> Map.from_struct() |> contains?(fun)
      is_map(term) -> Enum.any?(term, fn {k, v} -> contains?(k, fun) or contains?(v, fun) end)
      is_list(term) -> Enum.any?(term, &contains?(&1, fun))
      is_tuple(term) -> term |> Tuple.to_list() |> contains?(fun)
      true -> false
    end
  end
end
