defmodule Macaw.Frame.LegendTest do
  # The shared Legend (spec/01 §7, spec/13 §7.4).
  use ExUnit.Case, async: true

  import Macaw.Frame.Test.Host, only: [context: 2]

  alias Macaw.Frame.Test.Host

  alias Macaw.Component
  alias Macaw.Component.Assigns
  alias Macaw.Frame.{Fixtures, Legend}
  alias Macaw.Frame.Furniture.Legend, as: Furniture
  alias Macaw.Frame.Test.A11y

  @modes [:live, :socketless, :neutral, :print]

  defp legend(name), do: Enum.find(Fixtures.legend(), &(&1.name == name))

  defp render(fixture, mode \\ :live, drawn \\ :live) do
    {:ok, settings} = Component.settings(Legend, fixture.settings)
    {:ok, declarations} = Component.declarations(Legend, fixture.settings)

    {:ok, assigns} =
      Assigns.new(
        context: context(fixture, mode: mode, size: {320, 40}),
        settings: settings,
        declarations: declarations,
        drawn: drawn,
        deliveries: fixture.deliveries,
        value: nil
      )

    Legend.render(:content, assigns) |> Phoenix.HTML.safe_to_string()
  end

  defp tree(html), do: LazyHTML.from_fragment(html)
  defp all(html, selector), do: html |> tree() |> LazyHTML.query(selector) |> Enum.to_list()
  defp text(node), do: node |> LazyHTML.text() |> String.trim()

  defp attr(node, name) do
    case LazyHTML.attribute(node, name) do
      [value | _] -> value
      [] -> nil
    end
  end

  # Each entry's label, pressed state, swatch fill, swatch cue and event payload.
  defp entries(html) do
    for button <- all(html, "ul.mw-legend > li > button") do
      [rect] = button |> LazyHTML.query("svg rect") |> Enum.to_list()
      wire = attr(button, "phx-value-mw")

      %{
        label: button |> LazyHTML.query(".mw-legend-label") |> text(),
        pressed: attr(button, "aria-pressed"),
        fill: attr(rect, "fill"),
        cue: attr(rect, "data-mw-cue"),
        event: wire && JSON.decode!(wire)
      }
    end
  end

  # The fills a Frame draws for a rect layer colored by the declared field, by its rows'
  # values, and its own legend's swatch fills by value.
  defp frame_fills(fixture) do
    rows = rows(fixture)

    design = %{
      slots: %{"entries" => %{fields: ["n", "s"]}},
      frames: %{
        "main" =>
          A11y.frame(%{"color" => %{kind: :ordinal}})
          |> Map.put(:legend, %{scale: "color", values: ["ok", "warn", "down", "idle"]})
      },
      layers: [
        %{
          kind: "rect",
          data: "entries",
          channels: %{"x0" => "n", "x1" => 4, "y0" => 0, "y1" => "n"},
          style: %{fill: {:field, "s"}}
        }
      ]
    }

    value =
      A11y.value(design, %{"entries" => rows},
        schemas: fixture.schemas,
        colors: Map.get(fixture, :colors, %{})
      )

    assert value.faults == []
    html = A11y.render(value)

    layer =
      html
      |> all(".mw-layer rect")
      |> Enum.zip(rows)
      |> Map.new(fn {rect, row} -> {row["s"], attr(rect, "fill")} end)

    own =
      html
      |> all(".mw-legend-item")
      |> Map.new(fn item ->
        [rect] = item |> LazyHTML.query("rect") |> Enum.to_list()
        {attr(item, "data-series"), attr(rect, "fill")}
      end)

    {layer, own}
  end

  defp rows(fixture) do
    {:ok, table} = Macaw.Data.Delivery.table(fixture.deliveries["entries"])
    Macaw.Data.Table.rows!(table)
  end

  # The page's color for `web-1`: a schema holds no color, the context carries it (#127).
  @line_colors %{"host" => %{"web-1" => {:color, "info"}}}

  defp line_schema do
    host = [%{value: "web-1", name: "Web 1"}, "web-2"]

    Macaw.Data.Schema.new!(%{
      "at" => %{type: :time, window: true},
      "load" => %{type: :number},
      "host" => %{type: :category, values: host}
    })
  end

  # charts.line placed with `legend: "none"` over hosts whose schema declares their values,
  # rendered as SVG, and each series' stroke.
  defp catalog_line do
    fixture = Fixtures.catalog_fixture(Macaw.Frame.Charts.Line)
    {:ok, store} = Macaw.Frame.Catalog.store([])
    site = %{"ref" => "charts.line", "bind" => Map.put(fixture.site["bind"], "legend", "none")}
    {:ok, design} = Macaw.Frame.Catalog.place(site, store)

    fixture =
      %{fixture | settings: %{"design" => design}, schemas: %{"data" => line_schema()}}
      |> Map.put(:colors, @line_colors)

    value = Host.value(fixture)
    assert value.faults == []
    html = Host.render(value, fixture, mode: :socketless)

    strokes =
      html
      |> all(".mw-layer-line path[data-series]")
      |> Map.new(&{attr(&1, "data-series"), attr(&1, "stroke")})

    assert map_size(strokes) == 2
    {html, strokes}
  end

  # charts.status_timeline placed with `legend: "none"` over `schema` for its `data` slot,
  # rendered as SVG: each state's stretch fill, which must be one per state.
  defp catalog_timeline(schema, colors) do
    fixture = Fixtures.catalog_fixture(Macaw.Frame.Charts.StatusTimeline)
    {:ok, store} = Macaw.Frame.Catalog.store([])
    bind = Map.put(fixture.site["bind"], "legend", "none")

    {:ok, design} =
      Macaw.Frame.Catalog.place(%{"ref" => "charts.status_timeline", "bind" => bind}, store)

    fixture =
      %{fixture | settings: %{"design" => design}, schemas: %{"data" => schema}}
      |> Map.put(:colors, colors)

    value = Host.value(fixture)
    assert value.faults == []
    html = Host.render(value, fixture, mode: :socketless)
    refute html =~ "mw-legend"

    stretches = all(html, ".mw-layer-band rect.band")
    fills = Enum.group_by(stretches, &attr(&1, "data-mw-datum-state"), &attr(&1, "fill"))
    assert Enum.all?(fills, fn {_state, painted} -> length(Enum.uniq(painted)) == 1 end)
    Map.new(fills, fn {state, [fill | _]} -> {state, fill} end)
  end

  # The status timeline fixture's state field: names and status roles. A schema holds no
  # color; the page's colors are the context's (#127).
  defp state_schema do
    Macaw.Data.Schema.new!(%{
      "service" => %{type: :category, label: "Service", identity: true},
      "since" => %{type: :time},
      "until" => %{type: :time, window: true},
      "state" => %{
        type: :category,
        label: "State",
        values: [
          %{value: "ok", name: "OK"},
          %{value: "degraded", name: "Degraded"},
          %{value: "down", name: "Down"}
        ],
        status: %{"ok" => :good, "degraded" => :warning, "down" => :bad}
      }
    })
  end

  # The shared Legend's entries over `schema`'s `state` field, under the page's `colors`:
  # each label, and each value's swatch fill as its rendered list draws it.
  defp shared_over(schema, colors) do
    shared = %{
      legend("legend declared")
      | schemas: %{"entries" => schema},
        bindings: %{"entries" => %{"value" => "state"}},
        colors: colors
    }

    html = render(shared, :socketless)
    shown = entries(html)
    values = Enum.map(Legend.entries(context(shared, []), %{}), & &1.value)
    {Enum.map(shown, & &1.label), Map.new(Enum.zip(values, Enum.map(shown, & &1.fill)))}
  end

  # components-legend-status
  @tag verifies: ["spec/01-components.md#components-legend-status"]
  test "a shared Legend beside a status timeline shows each state's declared name and the color the timeline draws it in, read from the field's status roles; the page's color outranks its status role in both" do
    # The fixture's own declaration: names and status roles, no page colors.
    schema = state_schema()
    drawn = catalog_timeline(schema, %{})
    {labels, fills} = shared_over(schema, %{})
    assert labels == ["OK", "Degraded", "Down"]
    assert fills == drawn

    assert Enum.map(~w(ok degraded down), &hd(String.split(drawn[&1], ","))) ==
             ["var(--mw-good", "var(--mw-warning", "var(--mw-bad"]

    # The page's color is the more specific declaration: both draw `down` in it.
    colors = %{"state" => %{"down" => {:color, "info"}}}
    drawn = catalog_timeline(schema, colors)
    {labels, fills} = shared_over(schema, colors)
    assert labels == ["OK", "Degraded", "Down"]
    assert fills == drawn
    assert drawn["down"] =~ "var(--mw-info"
    assert drawn["ok"] =~ "var(--mw-good"
  end

  # components-legend-rule
  @tag verifies: [
         "spec/01-components.md#components-legend-rule",
         "spec/13-catalogs.md#catalogs-shared-legend"
       ]
  test "components-legend-rule", do: components_legend_rule()

  defp components_legend_rule do
    declared = legend("legend declared")

    # One named, pressed-state button per declared value, in declared order, each with its
    # swatch carrying its cue and its label: the declared name, else the value.
    html = render(declared)
    assert [_list] = all(html, "ul.mw-legend[aria-label=\"State\"]")
    shown = entries(html)
    assert Enum.map(shown, & &1.label) == ["Healthy", "Degraded", "down", "idle"]
    assert Enum.all?(shown, &(&1.pressed == "true" and &1.cue == "label"))

    assert Enum.map(shown, & &1.fill) |> Enum.map(&hd(String.split(&1, ","))) ==
             ["var(--mw-good", "var(--mw-warning", "var(--mw-bad", "var(--mw-series-4"]

    # The hidden value's entry is not pressed; every other is.
    pressed = render(legend("legend hidden")) |> entries() |> Enum.map(&{&1.label, &1.pressed})

    assert pressed == [
             {"Healthy", "true"},
             {"Degraded", "false"},
             {"down", "true"},
             {"idle", "true"}
           ]

    # A derived source: its rows' labels and data colors, a missing color the series role
    # at its position and a color under 3:1 the neutral role.
    derived = render(legend("legend rows")) |> entries()
    assert Enum.map(derived, & &1.label) == ["CPU", "Memory", "disk"]
    assert [cpu, mem, disk] = Enum.map(derived, & &1.fill)
    assert cpu == "#1f5fa8"
    assert mem =~ "var(--mw-series-2"
    assert disk =~ "var(--mw-neutral"

    # A Frame over the same field colors each value as the Legend shows it: its layer's
    # items and its own legend's swatches, drawn by the same swatch.
    {layer, own} = frame_fills(declared)
    by_value = Map.new(Enum.zip(~w(ok warn down idle), Enum.map(shown, & &1.fill)))
    assert layer == by_value
    assert own == by_value

    # A toggle carries the entry's value and no identity, on the one event wire, in the
    # modes that carry events; the Legend declares it and no other.
    assert {:ok, %{events: ["toggle"], isolation: :pure}} =
             Component.declarations(Legend, declared.settings)

    for entry <- shown,
        do: assert(Map.keys(entry.event) |> Enum.sort() == ~w(instance name value))

    assert Enum.map(shown, &{&1.event["name"], &1.event["value"]}) ==
             Enum.map(~w(ok warn down idle), &{"toggle", &1})

    for mode <- @modes do
      buttons = all(render(declared, mode), "button[aria-pressed]")
      assert length(buttons) == 4, "#{mode}"
      wired? = Enum.all?(buttons, &(attr(&1, "phx-click") == "mw-event"))
      assert wired? == mode in [:live, :socketless], "#{mode}"
    end

    # A drawn state other than live is the contract's notice, before the list.
    assert render(declared, :live, :stale) =~ ~r/data-mw-drawn="stale".*<ul class="mw-legend"/s

    # A catalog chart placed with `legend: "none"` draws no legend of its own, and the
    # shared Legend over the same field shows each series in the color the chart draws it:
    # the fragment needs nothing to take part (spec/13 §7.4).
    {chart, strokes} = catalog_line()
    refute chart =~ "mw-legend"

    shared = %{
      legend("legend declared")
      | schemas: %{"entries" => line_schema()},
        colors: @line_colors
    }

    ctx = context(%{shared | bindings: %{"entries" => %{"value" => "host"}}}, [])
    painted = Legend.entries(ctx, %{}, :literal)
    assert Enum.map(painted, & &1.label) == ["Web 1", "web-2"]
    assert Map.new(painted, &{&1.value, Macaw.Layers.Color.to_css(&1.paint)}) == strokes

    # Errors are values: a wrong-typed argument is a type fault at it.
    assert {:error, [{[], {:type, :context}}]} = Legend.entries(:nope, %{})

    assert {:error, [{[2], {:type, :mode}}]} =
             Legend.entries(context(hd(Fixtures.legend()), []), %{}, :x)

    assert {:error, [{[1], {:type, :pos_integer}}]} =
             Furniture.paint(nil, 0, Macaw.Layers.Theme.default(), :css)

    assert {:error, [{[1], {:type, :number}}]} = Furniture.swatch("#000", :x)
  end
end
