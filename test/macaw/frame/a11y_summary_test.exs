defmodule Macaw.Frame.A11ySummaryTest do
  # Accessibility on the server (spec/11 §1–§4): the accessible root, the text summary and
  # the data table. Not async: one test counts calls.
  use ExUnit.Case, async: false

  alias Macaw.Data.{Schema, Table}
  alias Macaw.Frame.{LayerKit, Summary}
  alias Macaw.Frame.Test.{A11y, Trace, LayerFixtures}

  defp tree(html), do: LazyHTML.from_fragment(html)
  defp all(html, selector), do: html |> tree() |> LazyHTML.query(selector) |> Enum.to_list()

  defp attr(node, name) do
    case LazyHTML.attribute(node, name) do
      [value | _] -> value
      [] -> nil
    end
  end

  defp line, do: A11y.value(A11y.line_design(), %{"s" => A11y.line_rows()})

  # -- §1 ---------------------------------------------------------------------------------

  # a11y-socketless-rule
  @tag verifies: ["spec/11-accessibility.md#a11y-socketless-rule"]
  test "a Frame rendered :socketless holds its accessible root with the summary in its description and the hidden data table, and declares no keyboard hook; the same Frame live adds the keyboard hook",
    do: a11y_socketless_rule()

  defp a11y_socketless_rule do
    value = line()
    sentences = Summary.text(value)

    for mode <- [:socketless, :neutral, :print, :live] do
      html = A11y.render(value, mode: mode)
      # Live, the line is on a canvas and its layer container is the image (spec/10 §2.6).
      [image] = all(html, "[role=img]")
      [desc] = all(html, "#" <> attr(image, "aria-describedby"))
      assert LazyHTML.text(desc) =~ sentences, "#{mode}"
      assert [_table] = all(html, "table.mw-frame-hidden")
      # The table is beside the root, never inside it.
      assert all(html, "svg table") == []
    end

    socketless = A11y.render(value, mode: :socketless)

    refute socketless =~ "tabindex" or socketless =~ ~s(role="group") or
             socketless =~ "data-mw-focused"

    live = A11y.render(value, mode: :live)
    [keyboard] = all(live, ".mw-frame-drawing[tabindex='0'][role=group]")
    assert attr(keyboard, "aria-label") == "Line chart, chart: arrow keys move between points"
    assert attr(keyboard, "data-mw-focused") =~ ~s("stroke-dasharray":"4 2")
    [root] = all(live, ".mw-frame")
    assert JSON.decode!(attr(root, "data-mw-requests")) == ["arm", "disarm", "key"]

    # A raster carries no text of its own: its alternative text is the summary's.
    assert Summary.text(value) == Summary.text(Summary.new(value))
  end

  # -- §2 ---------------------------------------------------------------------------------

  defmodule DotFrame do
    @moduledoc false
    use Macaw.Frame.Component, name: "test.dot_frame", packages: [Macaw.Frame.Test.LayerKinds]
  end

  # a11y-summary-what-rule
  @tag verifies: ["spec/11-accessibility.md#a11y-summary-what-rule"]
  test "a Frame with no meta.name is named by its kind; a delivery that moves the maximum changes the summary's extremes on the next render; the summary of a design with a registered test kind uses that kind's contribution",
    do: a11y_summary_what_rule()

  defp a11y_summary_what_rule do
    value = line()
    assert Summary.new(value).name == "Line chart"
    named = A11y.value(A11y.line_design(%{meta: %{name: "Load"}}), %{"s" => A11y.line_rows()})
    assert Summary.new(named).name == "Load"

    # A delivery that moves the maximum: the next render's summary says it.
    before = A11y.render(value)
    assert before =~ "Highest y 101 at x 41"
    rows = List.update_at(A11y.line_rows(), 7, &Map.put(&1, "y", 250))
    moved = Macaw.Frame.delivery(value, "s", Macaw.Data.Delivery.new!(A11y.table(rows)))
    after_ = A11y.render(moved)
    assert after_ =~ "Highest y 250 at x 7"
    refute after_ =~ "Highest y 101"

    # A registered kind summarizes itself: the test package's dot contributes "dot plot".
    design = %{
      slots: %{"s" => %{fields: ["x", "y"]}},
      frames: %{"main" => A11y.frame()},
      layers: [%{kind: "dot", data: "s", channels: %{"x" => "x", "y" => "y"}}]
    }

    dots = A11y.value(design, %{"s" => A11y.line_rows()}, module: DotFrame)
    assert dots.faults == []
    assert [%{kind: "dot plot"}] = Summary.new(dots).frames
    assert Summary.new(dots).name == "Dot plot"
  end

  # a11y-contribution-rule
  @tag verifies: ["spec/11-accessibility.md#a11y-contribution-rule"]
  test "an area layer over a stack step is a stacked area chart; a treemap step names a treemap; a polar line is a radar chart; a frame whose only layers are auxiliary is a chart; every first-cut kind answers its contribution",
    do: a11y_contribution_rule()

  defp a11y_contribution_rule do
    kind = fn value ->
      assert value.faults == []
      value |> Summary.new() |> Map.fetch!(:frames) |> hd() |> Map.fetch!(:kind)
    end

    stacked = %{
      slots: %{"s" => %{fields: ["x", "a", "b"]}},
      frames: %{"main" => A11y.frame()},
      layers: [
        %{
          kind: "area",
          data: %{slot: "s", steps: [%{"op" => "stack", "fields" => ["a", "b"]}]},
          channels: %{"x" => "x", "y" => "y1", "y0" => "y0", "series" => "key"}
        }
      ]
    }

    rows = for i <- 0..4, do: %{"x" => i, "a" => i, "b" => 2 * i}
    assert kind.(A11y.value(stacked, %{"s" => rows})) == "stacked area chart"

    treemap = %{
      slots: %{"tree" => %{fields: ["id", "parent", "size"]}},
      frames: %{"main" => A11y.frame()},
      layers: [
        %{
          kind: "rect",
          data: %{slot: "tree", steps: [%{op: "treemap", id: "id", by: "parent", field: "size"}]},
          channels: %{"x0" => "x0", "x1" => "x1", "y0" => "y0", "y1" => "y1"}
        }
      ]
    }

    tree = [
      %{"id" => "root", "parent" => nil, "size" => nil},
      %{"id" => "a", "parent" => "root", "size" => 3},
      %{"id" => "b", "parent" => "root", "size" => 5}
    ]

    tree_schema =
      Schema.new!(%{
        "id" => %{type: :category, identity: true},
        "parent" => %{type: :category},
        "size" => %{type: :number}
      })

    assert kind.(A11y.value(treemap, %{"tree" => tree}, schemas: %{"tree" => tree_schema})) ==
             "treemap"

    polar = %{
      slots: %{"s" => %{fields: ["k", "n"]}},
      frames: %{
        "main" => %{
          kind: "polar",
          scales: %{"angle" => %{kind: :band}, "r" => %{kind: :linear, domain: [0, :auto]}}
        }
      },
      layers: [%{kind: "line", data: "s", channels: %{"x" => "k", "y" => "n"}}]
    }

    spokes = for {k, n} <- [{"n", 4}, {"e", 2}, {"s", 6}], do: %{"k" => k, "n" => n}
    assert kind.(A11y.value(polar, %{"s" => spokes})) == "radar chart"

    auxiliary = %{
      slots: %{"s" => %{fields: ["x", "y"]}},
      frames: %{"main" => A11y.frame()},
      layers: [%{kind: "rule", data: "s", channels: %{"y" => "y"}}]
    }

    assert kind.(A11y.value(auxiliary, %{"s" => A11y.line_rows()})) == "chart"

    # Every first-cut kind answers its contribution over its own fixtures.
    for {name, module} <- Macaw.Frame.__registry__().layers,
        name in first_cut(),
        do: assert(LayerKit.check(:summary, module, fixtures: LayerFixtures.of(name)) == [], name)
  end

  defp first_cut,
    do:
      ~w(line area percentile_band rect band rose x_band rule symbol circle needle arc path text choose tiles)

  # a11y-summary-parts-rule
  @tag verifies: ["spec/11-accessibility.md#a11y-summary-parts-rule"]
  test "a two-series line names both series in order, its bottom axis from its least to greatest time, its left axis's title from the bound field's schema label, and one highest and one lowest y with their x; a 26-category band axis says 26 categories with the first and last",
    do: a11y_summary_parts_rule()

  defp a11y_summary_parts_rule do
    t0 = ~U[2026-01-01 00:00:00Z]

    design = %{
      slots: %{"s" => %{fields: ["t", "load", "host"]}},
      frames: %{"main" => A11y.frame(%{"x" => %{kind: :time}})},
      layers: [
        %{kind: "line", data: "s", channels: %{"x" => "t", "y" => "load", "series" => "host"}}
      ]
    }

    rows =
      for i <- 0..9, host <- ["web", "db"] do
        load = if(host == "web", do: 10 + i, else: 50 - i)
        %{"t" => DateTime.add(t0, i * 60, :second), "load" => load, "host" => host}
      end

    schema =
      Schema.new!(%{
        "t" => %{type: :time},
        "load" => %{type: :number, label: "CPU load"},
        "host" => %{type: :category}
      })

    value = A11y.value(design, %{"s" => rows}, schemas: %{"s" => schema})
    [frame] = Summary.new(value).frames
    assert frame.series == ["web", "db"]
    [bottom, left] = frame.axes
    assert bottom.side == :bottom and bottom.range != nil
    {lo, hi} = bottom.range
    assert lo =~ "00:00" and hi =~ "00:09"
    assert left.title == "CPU load"
    [extreme] = frame.extremes
    assert elem(extreme.high, 0) == "50"
    assert elem(extreme.low, 0) == "10"
    assert elem(extreme.high, 1) =~ "in db" and elem(extreme.low, 1) =~ "in web"

    # A 26-category band axis: how many, with the first and the last.
    letters = for c <- ?a..?z, do: <<c>>

    bars = %{
      slots: %{"s" => %{fields: ["c", "n"]}},
      frames: %{"main" => A11y.frame(%{"x" => %{kind: :band}})},
      layers: [
        %{kind: "rect", data: "s", channels: %{"x0" => "c", "x1" => "c", "y0" => 0, "y1" => "n"}}
      ]
    }

    value = A11y.value(bars, %{"s" => Enum.map(letters, &%{"c" => &1, "n" => 1})})
    assert Summary.text(value) =~ "Bottom axis c, 26 categories from a to z."
  end

  # a11y-values-rule
  @tag verifies: ["spec/11-accessibility.md#a11y-values-rule"]
  test "an extreme of 1,234.5678 on an axis in ms under :metric reads 1.235 s; a time extreme reads in the context's zone; a category value with a declared name reads by its name in the summary, the table and the readout",
    do: a11y_values_rule()

  defp a11y_values_rule do
    schema =
      Schema.new!(%{
        "x" => %{type: :number},
        "y" => %{type: :number, unit: "ms", quantity: :duration}
      })

    rows = [%{"x" => 1, "y" => 1234.5678}, %{"x" => 2, "y" => 400}]

    value =
      A11y.value(A11y.line_design(), %{"s" => rows}, schemas: %{"s" => schema}, units: :metric)

    assert Summary.text(value) =~ "Highest y 1.235 s at x 1"

    # A time extreme in the context's zone.
    t0 = ~U[2026-01-01 12:00:00Z]

    timed = %{
      slots: %{"s" => %{fields: ["t", "v"]}},
      frames: %{"main" => A11y.frame(%{"x" => %{kind: :time}})},
      layers: [%{kind: "line", data: "s", channels: %{"x" => "t", "y" => "v"}}]
    }

    rows = for i <- 0..3, do: %{"t" => DateTime.add(t0, i * 3600, :second), "v" => i}
    utc = Summary.text(A11y.value(timed, %{"s" => rows}))
    tokyo = Summary.text(A11y.value(timed, %{"s" => rows}, zone: "Asia/Tokyo"))
    assert utc =~ "Highest v 3 at t 15"
    assert tokyo =~ "Highest v 3 at t 00"

    # A declared name, in the summary, the table and the readout alike.
    named =
      Schema.new!(%{
        "state" => %{
          type: :category,
          values: [%{value: "degraded", name: "Degraded"}, %{value: "ok", name: "OK"}]
        },
        "n" => %{type: :number}
      })

    bars = %{
      slots: %{"s" => %{fields: ["state", "n"]}},
      frames: %{"main" => A11y.frame(%{"x" => %{kind: :band}})},
      layers: [
        %{
          kind: "rect",
          data: "s",
          channels: %{"x0" => "state", "x1" => "state", "y0" => 0, "y1" => "n"}
        }
      ]
    }

    value =
      A11y.value(
        bars,
        %{"s" => [%{"state" => "ok", "n" => 1}, %{"state" => "degraded", "n" => 5}]},
        schemas: %{"s" => named}
      )

    assert Summary.text(value) =~ "Highest n 5 at state Degraded"
    {:ok, table} = Summary.table(value)
    assert IO.iodata_to_binary(table) =~ "<td>Degraded</td>"
    reach = Macaw.Frame.Reach.new(value)
    assert Macaw.Frame.Reach.point(reach, {0, 1}).text == "n, 2 of 2: state Degraded, n 5"
  end

  # a11y-sentences-rule
  @tag verifies: ["spec/11-accessibility.md#a11y-sentences-rule"]
  test "text/1 of a fixture line chart is exactly \"Line chart, 1 series (y) of 51 points. Bottom axis x, from 0 to 50. Left axis y, from 15.96 to 101. Highest y 101 at x 41; lowest y 15.96 at x 50.\"",
    do: a11y_sentences_rule()

  defp a11y_sentences_rule do
    assert Summary.text(line()) ==
             "Line chart, 1 series (y) of 51 points. Bottom axis x, from 0 to 50. Left axis y, from 15.96 to 101. Highest y 101 at x 41; lowest y 15.96 at x 50."

    # A design of several frames says each frame's name first.
    two = %{
      slots: %{"s" => %{fields: ["x", "y"]}},
      frames: %{
        "history" => Map.put(A11y.frame(), :box, [0, 0, 1, 0.5]),
        "now" => Map.merge(A11y.frame(), %{box: [0, 0.5, 1, 0.5], z: 1})
      },
      layers: [
        %{kind: "area", data: "s", frame: "history", channels: %{"x" => "x", "y" => "y"}},
        %{kind: "line", data: "s", frame: "now", channels: %{"x" => "x", "y" => "y"}}
      ]
    }

    text = Summary.text(A11y.value(two, %{"s" => A11y.line_rows()}))
    assert text =~ ~r/^History: Area chart, .* Now: Line chart, /
  end

  # -- §3 ---------------------------------------------------------------------------------

  # a11y-root-rule
  @tag verifies: ["spec/11-accessibility.md#a11y-root-rule"]
  test "an SVG Frame's root is role img with aria-label the name and aria-describedby its desc holding the description and summary, and has no title child; a canvas Frame's container is the one role img element and its layers are aria-hidden; two instances of one design have different description ids",
    do: a11y_root_rule()

  defp a11y_root_rule do
    # An SVG Frame: its line drawn on SVG in live mode too (spec/10 §2.7).
    design =
      A11y.line_design(%{meta: %{name: "Load", description: "Requests a minute"}})
      |> update_in([:layers], fn layers -> Enum.map(layers, &Map.put(&1, :render, :svg)) end)

    value = A11y.value(design, %{"s" => A11y.line_rows()})
    html = A11y.render(value)

    [image] = all(html, "svg[role=img]")
    assert attr(image, "aria-label") == "Load"
    desc_id = attr(image, "aria-describedby")
    assert desc_id == "f1-desc"
    [desc] = all(html, "svg > desc#f1-desc")
    assert LazyHTML.text(desc) == "Requests a minute. " <> Summary.text(value)
    assert all(html, "svg > title") == []
    refute html =~ ~r/\sstyle=/

    # The render's options: a host's own title and text, or the design's description alone.
    own = A11y.render(value, render: [title: "Charge", summary: "Eine Linie."])
    assert own =~ ~s(aria-label="Charge") and own =~ "Requests a minute. Eine Linie."
    bare = A11y.render(value, render: [summary: false])
    [desc] = all(bare, "svg > desc")
    assert LazyHTML.text(desc) == "Requests a minute"

    # The element that holds a canvas's or a layer stack's layers stands for the Frame:
    # the one role="img", named and described by a visually hidden paragraph; its layers
    # are aria-hidden (the canvas layers themselves are proposal #12's).
    summary = Summary.new(value)
    attrs = Summary.attrs(summary, "f1-desc")
    assert attrs == [role: "img", "aria-label": "Load", "aria-describedby": "f1-desc"]
    description = Summary.description(summary, "f1-desc")
    assert description =~ ~s(<p class="mw-frame-hidden" id="f1-desc">)
    refute description =~ "style="

    container =
      [
        "<div",
        Enum.map(attrs, fn {k, v} -> ~s( #{k}="#{v}") end),
        ">",
        ~s(<canvas aria-hidden="true"></canvas><svg aria-hidden="true"></svg>),
        description,
        "</div>"
      ]
      |> IO.iodata_to_binary()

    assert [_one] = all(container, "[role=img]")
    assert Enum.all?(all(container, "canvas, svg"), &(attr(&1, "aria-hidden") == "true"))

    # Two instances of one design: different description ids.
    other = A11y.value(design, %{"s" => A11y.line_rows()}, instance: "f2")
    [b] = all(A11y.render(other), "svg[role=img]")
    assert attr(b, "aria-describedby") == "f2-desc"
    assert attr(b, "aria-describedby") != desc_id
  end

  # -- §4 ---------------------------------------------------------------------------------

  # a11y-table-rule
  @tag verifies: ["spec/11-accessibility.md#a11y-table-rule"]
  test "a two-layer Frame's table is two tables beside the root, each captioned with its slot, headed by schema labels, its values written as the summary writes them; a 5,000-row layer's table holds 1,000 rows and says so in its caption; table/2 reads no row through Table.get/2",
    do: a11y_table_rule()

  defp a11y_table_rule do
    design = %{
      meta: %{name: "Ops"},
      slots: %{"cpu" => %{fields: ["x", "y"]}, "mem" => %{fields: ["x", "y"]}},
      frames: %{"main" => A11y.frame()},
      layers: [
        %{kind: "line", data: "cpu", channels: %{"x" => "x", "y" => "y"}},
        %{kind: "line", data: "mem", channels: %{"x" => "x", "y" => "y"}}
      ]
    }

    schema = fn label ->
      Schema.new!(%{
        "x" => %{type: :number, label: "minute"},
        "y" => %{type: :number, label: label}
      })
    end

    cpu = for i <- 0..3, do: %{"x" => i, "y" => i * 1.23456}
    mem = for i <- 0..3, do: %{"x" => i, "y" => 100 - i}

    value =
      A11y.value(design, %{"cpu" => cpu, "mem" => mem},
        schemas: %{"cpu" => schema.("CPU"), "mem" => schema.("memory")}
      )

    html = A11y.render(value)
    tables = all(html, ".mw-frame > table")
    assert length(tables) == 2
    assert all(html, "svg table") == []
    captions = for t <- tables, do: t |> LazyHTML.query("caption") |> LazyHTML.text()
    assert captions == ["Ops: cpu", "Ops: mem"]
    headers = html |> all("table th") |> Enum.map(&LazyHTML.text/1)
    assert headers == ["minute", "CPU", "minute", "memory"]
    assert Enum.all?(all(html, "table th"), &(attr(&1, "scope") == "col"))
    # Values written as the summary writes them: four significant digits.
    assert html =~ "<td>3.704</td>"

    # 5,000 rows: the first 1,000, said in the caption; no row read through Table.get/2.
    many = for i <- 0..4999, do: %{"x" => i, "y" => rem(i, 7)}
    big = A11y.value(A11y.line_design(), %{"s" => many})

    {calls, {:ok, table}} =
      Trace.count(fn -> Summary.table(big) end, [
        {Table, :get, 2},
        {Table, :row, 2},
        {Table, :rows, 1}
      ])

    assert Enum.all?(calls, fn {_mfa, n} -> n == 0 end), inspect(calls)
    table = IO.iodata_to_binary(table)
    assert table =~ "<caption>Line chart (the first 1000 of 5000 rows)</caption>"
    assert length(String.split(table, "<tr>")) - 1 == 1001
  end
end
