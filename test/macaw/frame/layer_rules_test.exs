defmodule Macaw.Frame.LayerRulesTest do
  # The rules every first-cut kind keeps (spec/04 §1, §3): its callbacks, budget, summary,
  # series, paint, group, strokes, identity, labels and device pixels, over macaw_frame's
  # sixteen kinds and their fixtures.
  use ExUnit.Case, async: true
  use ExUnitProperties

  import Macaw.Frame.Test.LayerDraw

  alias Macaw.Data.{Schema, Table}
  alias Macaw.Draw.IR.Element
  alias Macaw.Frame.{Layer, LayerKit, Layers}
  alias Macaw.Frame.Layer.{Budget, Summary}
  alias Macaw.Frame.Test.{Trace, LayerFixtures, LayerKinds, Total}
  alias Macaw.Layers.{Color, Theme}

  @frame %{
    kind: "cartesian",
    margin: %{top: 0, right: 0, bottom: 0, left: 0},
    scales: %{"x" => %{kind: :linear, domain: [0, 10]}, "y" => %{kind: :linear, domain: [0, 10]}}
  }

  @names ~w(line area band x_band rule percentile_band symbol circle needle arc rose rect path text choose tiles)

  defp kinds, do: Enum.map(@names, &{&1, kind(&1)})

  # Each fixture of each kind, checked and drawn.
  defp drawn_fixtures do
    for {name, kind} <- kinds(), fixture <- LayerFixtures.of(name) do
      {group, svg, layer, model} =
        draw(fixture.layer, fixture.rows, fixture.model,
          size: fixture.size,
          schema: fixture.schema
        )

      %{
        name: name,
        kind: kind,
        fixture: fixture,
        group: group,
        svg: svg,
        layer: layer,
        model: model,
        table: table(fixture.rows)
      }
    end
  end

  # layers-callbacks-rule
  @tag verifies: ["spec/04-layer-kinds.md#layers-callbacks-rule"]
  test "every first-cut kind implements every required callback; each callback is pure and answers equal results for equal arguments; over generated layer nodes, tables and models no callback raises and every refusal is a fault with a path",
    do: layers_callbacks_rule()

  defp layers_callbacks_rule do
    {:ok, registry} = Layers.registry([])

    assert Layers.kinds(registry) |> Enum.filter(&(&1 in @names)) |> Enum.sort() ==
             Enum.sort(@names)

    for {_name, kind} <- kinds() do
      assert Layer.kind?(kind)
      assert kind.channels() == kind.channels() and kind.options() == kind.options()
    end

    for d <- drawn_fixtures() do
      assert d.kind.draw(d.layer, d.table, d.model) == d.kind.draw(d.layer, d.table, d.model)

      assert d.kind.summary(d.layer, d.table, d.model) ==
               d.kind.summary(d.layer, d.table, d.model)
    end

    check all(
            {name, kind} <- member_of(kinds()),
            channels <-
              map_of(
                member_of(["x", "y", "value", "path", "x0", "y1", "zz"]),
                one_of([constant("t"), integer(), constant({:scale, :max}), constant(nil)]),
                max_length: 4
              ),
            rows <-
              list_of(
                fixed_map(%{
                  "t" => one_of([integer(), constant(nil)]),
                  "v" => one_of([float(), constant(nil)])
                }),
                max_length: 5
              ),
            size <- member_of([{1, 1}, {50, 40}, {300, 200}]),
            max_runs: 60
          ) do
      node = %{kind: name, channels: channels}
      fixture = hd(LayerFixtures.of(name))

      {:ok, layer} = Layer.checked(node, kind: kind)
      table = table(rows)

      faults = Total.assert_total(&kind.validate/2, [node, %{path: [:layers, 0]}])
      assert Enum.all?(faults, &match?({path, _reason} when is_list(path), &1))

      model = Total.assert_total(fn -> model(fixture.model, node, table, size: size) end, [])

      for {fun, args} <- [
            budget: [layer, 0],
            legend: [layer, "color"],
            scales: [layer, model],
            summary: [layer, table, model],
            draw: [layer, table, model]
          ] do
        case Total.assert_total(&apply(kind, fun, &1), [args]) do
          {:error, faults} -> assert Enum.all?(faults, &match?({path, _} when is_list(path), &1))
          _value -> :ok
        end
      end
    end
  end

  # layers-budget-rule
  @tag verifies: ["spec/04-layer-kinds.md#layers-budget-rule"]
  test "each kind's hint is the table's at widths 320, 640 and 1280, monotone and at least one; a layer through a delaunay or voronoi step asks at most 2,000 rows and draws capped over more; a slot's budget is the largest of its readers' or the document's own; tiles read no rows; a slot read through a whole-needing step is unreduced, one read by a continuous kind reduces by m4, any other by lttb",
    do: layers_budget_rule()

  defp layers_budget_rule do
    classes = %{
      "line" => :continuous,
      "area" => :continuous,
      "percentile_band" => :continuous,
      "rect" => :bars,
      "band" => :bars,
      "rose" => :bars,
      "tiles" => :none
    }

    for {name, kind} <- kinds() do
      {:ok, layer} = Layer.checked(%{kind: name}, kind: kind)
      hints = for w <- [320, 640, 1280], do: kind.budget(layer, w)

      assert hints == for(w <- [320, 640, 1280], do: Budget.hint(Map.get(classes, name, :row), w)),
             name

      if name != "tiles" do
        assert hints == Enum.sort(hints) and Enum.all?(hints, &(&1 >= 1))
        assert kind.budget(layer, 1) >= 1
      end
    end

    assert {Budget.hint(:continuous, 320), Budget.hint(:bars, 320), Budget.hint(:row, 320)} ==
             {1280, 160, 320}

    {:ok, line} = Layer.checked(%{kind: "line"}, kind: kind("line"))
    {:ok, dots} = Layer.checked(%{kind: "circle"}, kind: kind("circle"))

    {:ok, tri} =
      Layer.checked(%{kind: "path", data: %{slot: "s", steps: [%{"op" => "delaunay"}]}},
        kind: kind("path")
      )

    {:ok, binned} =
      Layer.checked(
        %{kind: "rect", data: %{slot: "s", steps: [%{"op" => "bin", "field" => "v"}]}},
        kind: kind("rect")
      )

    assert Budget.slot([tri], 4000) == %{budget: 2000, reducer: :whole}
    assert Budget.slot([line, dots], 320) == %{budget: 1280, reducer: "m4"}
    assert Budget.slot([dots], 320) == %{budget: 320, reducer: "lttb"}
    assert Budget.slot([dots], 320, budget: 50) == %{budget: 50, reducer: "lttb"}
    assert Budget.slot([binned, line], 320).reducer == :whole

    many = table(for i <- 1..2500, do: %{"x" => i, "y" => i})
    {capped, true} = Budget.capped(tri, many)
    assert Table.size(capped) == 2000
    assert {_same, false} = Budget.capped(line, many)
  end

  # layers-summary-rule
  @tag verifies: ["spec/04-layer-kinds.md#layers-summary-rule"]
  test "each kind contributes its word, auxiliary flag, series by declared name, placed count, extremes and reach; a needle makes the frame a gauge; auxiliary layers are not counted; extremes are computed from columns",
    do: layers_summary_rule()

  defp layers_summary_rule do
    {:ok, schema} =
      Schema.new(%{
        "t" => %{type: :number},
        "v" => %{type: :number, label: "Load"},
        "s" => %{
          type: :category,
          values: [%{value: "a", name: "Alpha"}, %{value: "b", name: "Beta"}]
        }
      })

    rows = [
      %{"t" => 1, "v" => 3, "s" => "a"},
      %{"t" => 2, "v" => 9, "s" => "a"},
      %{"t" => 3, "v" => nil, "s" => "b"},
      %{"t" => 4, "v" => 1, "s" => "b"}
    ]

    node = %{kind: "line", channels: %{"x" => "t", "y" => "v", "series" => "s"}}
    {:ok, layer} = Layer.checked(node, kind: kind("line"), schema: schema)
    table = table(rows)
    model = model(@frame, node, table)

    {counts, summary} =
      Trace.count(fn -> kind("line").summary(layer, table, model) end, [
        {Table, :get, 2},
        {Table, :row, 2},
        {Table, :rows, 1}
      ])

    assert Enum.all?(counts, fn {_mfa, n} -> n == 0 end)

    assert %Summary{kind: "line chart", auxiliary: false, series: ["Alpha", "Beta"], count: 3} =
             summary

    assert summary.extremes == [
             %{series: "a", label: "Load", least: 0, greatest: 1},
             %{series: "b", label: "Load", least: 3, greatest: 3}
           ]

    assert summary.reach == [0, 1, 3]

    rule = Macaw.Frame.Test.LayerDraw.kind("rule")
    {:ok, rl} = Layer.checked(%{kind: "rule", channels: %{"y" => "v"}}, kind: rule)
    aux = rule.summary(rl, table, model)
    assert aux.auxiliary and aux.kind == nil and aux.reach == []

    {:ok, needle} =
      Layer.checked(%{kind: "needle", channels: %{"x" => "v"}}, kind: kind("needle"))

    assert Summary.word([aux, summary, kind("needle").summary(needle, table, model)], :polar, [
             "rule",
             "line",
             "needle"
           ]) == "gauge"

    assert Summary.word([aux, summary], :cartesian, ["rule", "line"]) == "line chart"

    for d <- drawn_fixtures(), d.name not in ["tiles"] do
      s = d.kind.summary(d.layer, d.table, d.model)
      assert %Summary{} = s
      assert is_boolean(s.auxiliary) and is_integer(s.count)
    end
  end

  # layers-series-rule
  @tag verifies: ["spec/04-layer-kinds.md#layers-series-rule"]
  test "series splits a path-per-series kind in first-appearance order and names every other kind's elements; every element and label of a series carries data-series and the series' color unless something more specific paints it; a nil series names none; percentile_band and tiles take no series",
    do: layers_series_rule()

  defp layers_series_rule do
    rows = [
      %{"t" => 1, "v" => 1, "s" => "b"},
      %{"t" => 2, "v" => 2, "s" => "a"},
      %{"t" => 3, "v" => 3, "s" => "b"},
      %{"t" => 4, "v" => 4, "s" => nil}
    ]

    {line, _, _, _} =
      draw(%{kind: "line", channels: %{"x" => "t", "y" => "v", "series" => "s"}}, rows, @frame)

    assert Enum.map(of_type(line, :path), & &1.attrs["data-series"]) == ["b", "a", nil]

    colors =
      put_in(@frame, [:scales, "color"], %{
        kind: :ordinal,
        domain: ["a", "b"],
        range: [{:color, "good"}, {:color, "bad"}]
      })

    node = %{
      kind: "circle",
      channels: %{"x" => "t", "y" => "v", "series" => "s"},
      label: %{text: "x"}
    }

    {group, _, _, _} = draw(node, rows, colors)
    [b, a, b2, none] = of_type(group, :circle)

    assert {b.attrs["data-series"], a.attrs["data-series"], b2.attrs["data-series"]} ==
             {"b", "a", "b"}

    refute Map.has_key?(none.attrs, "data-series")
    assert b.style.fill =~ "var(--mw-bad" and a.style.fill =~ "var(--mw-good"
    assert Enum.map(labels(group), & &1.attrs["data-series"]) == ["b", "a", "b", nil]

    # Something more specific wins: the style's own fill.
    {styled, _, _, _} = draw(Map.put(node, :style, %{fill: {:color, "info"}}), rows, colors)
    assert Enum.all?(of_type(styled, :circle), &(not Map.has_key?(&1.style, :fill)))

    refute Enum.any?(kind("percentile_band").channels(), &(&1.name == "series"))
    assert kind("tiles").channels() == []
  end

  # layers-paint-rule
  @tag verifies: ["spec/04-layer-kinds.md#layers-paint-rule"]
  test "an unstyled layer's paint is its position's series role on its paint key and a stroked kind takes no fill; a kind draws only its declared parts and ignores the rest; a text stroke is a halo under the glyphs; no layer writes a literal color without a cue or a style attribute; a nil field color is no paint",
    do: layers_paint_rule()

  defp layers_paint_rule do
    rows = [%{"t" => 1, "v" => 1, "c" => nil}, %{"t" => 2, "v" => 2, "c" => "#123456"}]

    {line, _, _, _} =
      draw(%{kind: "line", channels: %{"x" => "t", "y" => "v"}}, rows, @frame, path: [:layers, 1])

    assert line.style.stroke =~ "var(--mw-series-2" and line.style.fill == :none

    {rule, _, _, _} =
      draw(
        %{
          kind: "rule",
          channels: %{"x" => "t"},
          style: %{fill: {:color, "bad"}, marker: %{shape: :square}}
        },
        rows,
        @frame
      )

    refute Map.has_key?(rule.style, :marker)
    refute inspect(rule) =~ "mw-bad"

    {text, svg, _, _} =
      draw(
        %{
          kind: "text",
          channels: %{"x" => "t", "y" => "v", "value" => "t"},
          style: %{stroke: %{color: {:color, "background"}, width: 3}}
        },
        rows,
        @frame
      )

    assert svg =~ ~s(paint-order="stroke")
    assert %Element{} = text

    {cued, svg, _, _} =
      draw(
        %{kind: "circle", channels: %{"x" => "t", "y" => "v"}, style: %{fill: {:field, "c"}}},
        rows,
        @frame
      )

    [no_paint, painted] = of_type(cued, :circle)
    assert no_paint.style.fill == :none
    assert painted.attrs["data-mw-cue"] == "c"
    refute svg =~ ~s( style=")

    for d <- drawn_fixtures() do
      assert LayerKit.check(:theme_roles, d.kind, fixtures: [d.fixture]) == []
    end
  end

  # layers-draw-group-rule
  @tag verifies: ["spec/04-layer-kinds.md#layers-draw-group-rule"]
  test "a layer draws one untranslated group with its class and keys; a labeled layer is the wrapper with an elements group and a labels group and the labels carry none of the layer's style; a layer's elements equal the generator's direct call with the same numbers",
    do: layers_draw_group_rule()

  defp layers_draw_group_rule do
    rows = [%{"a" => 1, "b" => 3, "c" => 2, "e" => 5}]

    node = %{
      kind: "rect",
      channels: %{"x0" => "a", "x1" => "b", "y0" => "c", "y1" => "e"},
      style: %{class: "bars", stroke: %{width: 3}}
    }

    {group, _, _, _} = draw(node, rows, @frame, size: {100, 100})

    assert {group.style.class, group.transform, group.attrs["data-frame"],
            group.attrs["data-layer"]} == {"mw-layer mw-layer-rect bars", nil, "main", "0"}

    [rect] = group.children

    assert Map.take(rect.attrs, [:x, :y, :width, :height]) ==
             Map.take(Element.rect(10.0, 50.0, 20.0, 30.0).attrs, [:x, :y, :width, :height])

    {wrapped, _, _, _} = draw(Map.put(node, :label, %{text: "r"}), rows, @frame, size: {100, 100})
    [elements, labels] = wrapped.children
    assert elements.style.class == "mw-layer-elements" and elements.style.stroke_width == 3
    assert [%{style: style}] = labels.children
    refute Map.has_key?(style, :stroke_width)

    {empty, _, _, _} = draw(Map.put(node, :label, %{text: "r"}), [], @frame)
    assert [%{children: []}, %{children: []}] = empty.children
  end

  # layers-strokes-rule
  @tag verifies: ["spec/04-layer-kinds.md#layers-strokes-rule"]
  test "inside clips a doubled stroke to the shape, outside draws fill then a doubled outline clipped outside, double overlays a third-width outline in the fill color; open kinds draw inside and outside as center without a fault",
    do: layers_strokes_rule()

  defp layers_strokes_rule do
    rows = [
      %{"a" => 1, "b" => 3, "c" => 2, "e" => 5, "t" => 1, "v" => 1},
      %{"a" => 4, "b" => 6, "c" => 2, "e" => 5, "t" => 2, "v" => 3}
    ]

    rect = fn placement ->
      %{
        kind: "rect",
        channels: %{"x0" => "a", "x1" => "b", "y0" => "c", "y1" => "e"},
        style: %{
          fill: {:color, "info"},
          stroke: %{color: {:color, "text"}, width: 2, placement: placement}
        }
      }
    end

    {inside, _, _, _} = draw(rect.(:inside), rows, @frame)
    assert Enum.all?(inside.children, &(&1.clip.keep == :inside and &1.style.stroke_width == 4))

    {outside, _, _, _} = draw(rect.(:outside), rows, @frame)
    [fill, outline | _] = outside.children

    assert fill.style.stroke == :none and outline.style.fill == :none and
             outline.clip.keep == :outside

    {double, _, _, _} = draw(rect.(:double), rows, @frame)
    [_rect, overlay | _] = double.children
    assert overlay.style.stroke_width == 2 / 3 and overlay.style.stroke =~ "var(--mw-info"

    line = %{
      kind: "line",
      channels: %{"x" => "t", "y" => "v"},
      style: %{stroke: %{width: 2, placement: :inside}}
    }

    {open, _, _, _} = draw(line, rows, @frame)
    assert [%{clip: nil}] = of_type(open, :path)
  end

  # layers-identity
  @tag verifies: ["spec/04-layer-kinds.md#layers-identity"]
  test "every row element carries its row key; a moving layer's elements carry data-mw-id by declared identity in name order, else by ordinal",
    do: layers_identity()

  defp layers_identity do
    {:ok, schema} =
      Schema.new(%{
        "t" => %{type: :number},
        "v" => %{type: :number},
        "host" => %{type: :category, identity: true},
        "dc" => %{type: :category, identity: true}
      })

    rows = [
      %{"t" => 1, "v" => 1, "host" => "h1", "dc" => "east"},
      %{"t" => 2, "v" => 2, "host" => "h2", "dc" => "west"}
    ]

    node = %{kind: "symbol", channels: %{"x" => "t", "y" => "v"}, transition: %{duration: 300}}
    {group, _, _, _} = draw(node, rows, @frame, schema: schema)

    assert Enum.map(of_type(group, :path), & &1.attrs["data-mw-id"]) == [
             "main.0.dc=east&host=h1",
             "main.0.dc=west&host=h2"
           ]

    assert Enum.map(keyed(group), & &1.attrs["data-row"]) == ["0", "1"]

    {plain, _, _, _} = draw(node, rows, @frame)
    assert Enum.map(of_type(plain, :path), & &1.attrs["data-mw-id"]) == ["main.0.#0", "main.0.#1"]
    {still, _, _, _} = draw(Map.delete(node, :transition), rows, @frame)
    refute Enum.any?(of_type(still, :path), &Map.has_key?(&1.attrs, "data-mw-id"))

    for d <- drawn_fixtures(),
        d.name != "tiles",
        do: assert(LayerKit.check(:summary, d.kind, fixtures: [d.fixture]) == [])
  end

  # layers-label-anchors-rule
  @tag verifies: ["spec/04-layer-kinds.md#layers-label-anchors-rule"]
  test "each anchor places the text as the table says on each kind; edge anchors fall back to sides on non-rectangular kinds; outward and inward run along the ray beyond or inside the rim; radial and tangent rotations stay upright; rule and x_band labels are the generator's text lifted into the labels group",
    do: layers_label_anchors_rule()

  defp layers_label_anchors_rule do
    point = [%{"t" => 5, "v" => 5}]

    at = fn anchor ->
      hd(
        labels(
          elem(
            draw(
              %{
                kind: "circle",
                channels: %{"x" => "t", "y" => "v"},
                label: %{text: "x", anchor: anchor}
              },
              point,
              @frame,
              size: {100, 100}
            ),
            0
          )
        )
      )
    end

    table = [
      {:top, {50.0, 46.0, nil, :middle}},
      {:bottom, {50.0, 54.0, "0.71em", :middle}},
      {:left, {46.0, 50.0, "0.32em", :end}},
      {:right, {54.0, 50.0, "0.32em", :start}},
      {:start, {50.0, 50.0, "0.32em", :start}},
      {:middle, {50.0, 50.0, "0.32em", :middle}},
      {:end, {50.0, 50.0, "0.32em", :end}},
      # Edge anchors fall back to sides on a circle.
      {:x0, {46.0, 50.0, "0.32em", :end}},
      {:x1, {54.0, 50.0, "0.32em", :start}},
      {:y1, {50.0, 46.0, nil, :middle}},
      {:y0, {50.0, 54.0, "0.71em", :middle}}
    ]

    for {anchor, {x, y, dy, text_anchor}} <- table do
      label = at.(anchor)

      assert {label.attrs.x, label.attrs.y, Map.get(label.attrs, :dy), label.style.text_anchor} ==
               {x, y, dy, text_anchor},
             inspect(anchor)
    end

    # Edge anchors on a rect read its bounds.
    rect = %{
      kind: "rect",
      channels: %{"x0" => 2, "x1" => 6, "y0" => 2, "y1" => 6},
      label: %{text: "x", anchor: :x1}
    }

    [edge] = labels(elem(draw(rect, point, @frame, size: {100, 100}), 0))
    assert {edge.attrs.x, edge.attrs.y} == {64.0, 60.0}

    # Outward on an arc: along the ray beyond the rim; radial text stays upright.
    arc = %{
      kind: "arc",
      channels: %{"value" => 1},
      label: %{text: "x", anchor: :outward, rotate: :radial}
    }

    [out] = labels(elem(draw(arc, point, @frame, size: {100, 100}), 0))
    assert out.transform != nil or out.attrs.y < 0
    assert {_deg, upright} = Macaw.Frame.Labels.rotation(:radial, {-10, 0}, {0, 0}, :start)
    assert upright == :end

    # A rule's label is its generator's text, lifted into the labels group.
    {rule, _, _, _} =
      draw(%{kind: "rule", channels: %{"x" => "t"}, label: %{text: "deploy"}}, point, @frame,
        size: {100, 100}
      )

    [_elements, lifted] = rule.children
    assert [%{content: "deploy", attrs: %{dx: 3, dy: 10}}] = lifted.children

    {xband, _, _, _} =
      draw(
        %{kind: "x_band", channels: %{"x0" => 1, "x1" => 3}, label: %{text: "window"}},
        point,
        @frame,
        size: {100, 100}
      )

    assert [%{content: "window"}] = List.last(xband.children).children
  end

  # layers-label-fit-rule
  @tag verifies: ["spec/04-layer-kinds.md#layers-label-fit-rule"]
  test "truncate cuts to what fits with an ellipsis and none when nothing fits, hide draws all or nothing; each kind's extent is its width, diameter or arc length; a rect too short for the font draws no fitted label; widths use the one text estimate",
    do: layers_label_fit_rule()

  defp layers_label_fit_rule do
    fit = fn node, rows ->
      labels(elem(draw(node, rows, @frame, size: {100, 100}), 0)) |> Enum.map(& &1.content)
    end

    # A 40-wide, 50-tall rect at the 12 px label size: 7.2 px a character, 5 characters fit.
    rect = fn text, fit ->
      %{
        kind: "rect",
        channels: %{"x0" => 0, "x1" => 4, "y0" => 0, "y1" => 5},
        label: %{text: text, anchor: :middle, fit: fit}
      }
    end

    assert fit.(rect.("abcdefghij", :truncate), [%{"a" => 1}]) == ["abcd…"]
    assert fit.(rect.("abcdefghij", :hide), [%{"a" => 1}]) == []
    assert fit.(rect.("abc", :hide), [%{"a" => 1}]) == ["abc"]
    assert fit.(rect.("abcdefghij", :none), [%{"a" => 1}]) == ["abcdefghij"]

    narrow = %{
      kind: "rect",
      channels: %{"x0" => 0, "x1" => 0.1, "y0" => 0, "y1" => 5},
      label: %{text: "abc", anchor: :middle, fit: :truncate}
    }

    assert fit.(narrow, [%{"a" => 1}]) == []

    short = %{
      kind: "rect",
      channels: %{"x0" => 0, "x1" => 4, "y0" => 0, "y1" => 0.5},
      label: %{text: "abc", anchor: :middle, fit: :truncate}
    }

    assert fit.(short, [%{"a" => 1}]) == []

    # A circle's extent is its diameter; a symbol's none.
    circle = %{
      kind: "circle",
      channels: %{"x" => 5, "y" => 5, "value" => 10},
      label: %{text: "abcdefghij", anchor: :middle, fit: :hide}
    }

    assert fit.(circle, [%{"a" => 1}]) == []

    assert fit.(%{circle | channels: %{"x" => 5, "y" => 5, "value" => 40}}, [%{"a" => 1}]) == [
             "abcdefghij"
           ]

    symbol = %{
      kind: "symbol",
      channels: %{"x" => 5, "y" => 5},
      label: %{text: "abcdefghij", anchor: :middle, fit: :hide}
    }

    assert fit.(symbol, [%{"a" => 1}]) == ["abcdefghij"]
    assert Macaw.Draw.Text.width("abcde", 12) == 36.0
  end

  # layers-label-ink-rule
  @tag verifies: ["spec/04-layer-kinds.md#layers-label-ink-rule"]
  test "a contrast label's ink is the theme's ink of the composited color under it, of the background where nothing is under it; every contrast label of the catalog's pie, sunburst and treemap reads at 4.5:1 on its element under both built-in themes",
    do: layers_label_ink_rule()

  defp layers_label_ink_rule do
    for theme <- [Theme.default(), Theme.dark()] do
      rows = [%{"v" => 1, "k" => "a"}, %{"v" => 2, "k" => "b"}, %{"v" => 3, "k" => "c"}]

      for node <- [
            %{
              kind: "arc",
              channels: %{"value" => "v", "series" => "k"},
              label: %{text: "\#{field(k)}", anchor: :middle, style: %{fill: {:contrast, :under}}}
            },
            %{
              kind: "rect",
              channels: %{"x0" => 0, "x1" => 5, "y0" => "v", "y1" => 0, "series" => "k"},
              label: %{text: "\#{field(k)}", anchor: :middle, style: %{fill: {:contrast, :under}}}
            }
          ] do
        {group, _, layer, _} = draw(node, rows, @frame, theme: theme, size: {200, 200})
        ctx = %{theme: theme}

        for element <- keyed(group),
            label <- labels(group),
            label.attrs["data-series"] == element.attrs["data-series"] do
          under = literal(element.style.fill, theme)
          ink = literal(label.style.fill, theme)
          assert Color.contrast(ink, under) >= 4.5, "#{inspect(theme.name)} #{node.kind}"
          assert label.style.fill =~ "var(--mw-" or label.attrs["data-mw-cue"] == "label"
          _ = {layer, ctx}
        end
      end

      # A stroked element has nothing under it: the background's ink.
      {line, _, _, _} =
        draw(
          %{
            kind: "line",
            channels: %{"x" => "t", "y" => "v"},
            label: %{text: "x", style: %{fill: {:contrast, :under}}}
          },
          [%{"t" => 1, "v" => 1}, %{"t" => 2, "v" => 2}],
          @frame,
          theme: theme
        )

      [label] = labels(line)
      {:ok, ink} = Theme.ink(theme, nil)
      assert Color.to_hex(literal(label.style.fill, theme)) == Color.to_hex(ink)

      # The catalog's pie, sunburst and treemap (spec/13 §4.5, §5.2, §5.3): every contrast
      # label over its element.
      for name <- ["charts.pie", "charts.partition", "charts.treemap"] do
        {:ok, fixture} = Macaw.Frame.Fixtures.get(name)

        value =
          Macaw.Frame.Test.Host.value(fixture,
            context_opts: [size: {700, 450}, mode: :socketless, theme: theme]
          )

        assert Macaw.Frame.Test.Contrast.labels_drawn(value.drawing.svg) > 0, name
        assert Macaw.Frame.Test.Contrast.failures(value.drawing.svg, theme) == [], name
      end
    end
  end

  defp literal("var(" <> rest, _theme) do
    [_name, fallback] = String.split(rest, ",", parts: 2)
    fallback |> String.trim() |> String.trim_trailing(")") |> Color.parse()
  end

  defp literal(text, _theme) when is_binary(text), do: Color.parse(text)

  # layers-device-columns
  @tag verifies: ["spec/04-layer-kinds.md#layers-device-columns"]
  test "a kind reads a row by index only for an edge that names it, in one gather; the elements equal the per-row drawing",
    do: layers_device_columns()

  # A test per first-cut kind, each its own run (#158), as the kit checks above.
  for name <- @names do
    # layers-device-columns
    @tag verifies: ["spec/04-layer-kinds.md#layers-device-columns"]
    test "the first-cut kind #{name} draws from pixel columns in one pass with no map per row" do
      name = unquote(name)
      assert LayerKit.check(:columns, kind(name), fixtures: LayerFixtures.of(name)) == [], name
    end
  end

  defp layers_device_columns do
    # A tooltip naming every column reads its rows by index, in one gather.
    rows = for i <- 0..9, do: %{"t" => i, "v" => i}
    node = %{kind: "circle", channels: %{"x" => "t", "y" => "v"}, tooltip: %{fields: []}}

    {counts, _} =
      Trace.count(fn -> draw(node, rows, @frame) end, [
        {Table, :rows_at, 2},
        {Table, :get, 2},
        {Table, :row, 2}
      ])

    assert counts[{Table, :rows_at, 2}] == 1
    assert counts[{Table, :get, 2}] == 0 and counts[{Table, :row, 2}] == 0

    # The elements equal the per-row drawing.
    {group, _, _, _} = draw(%{node | tooltip: nil}, rows, @frame, size: {100, 100})
    per_row = for r <- rows, do: {r["t"] * 10.0, 100 - r["v"] * 10.0}
    assert Enum.map(of_type(group, :circle), &{&1.attrs.cx, &1.attrs.cy}) == per_row
  end

  # layers-device-covered
  @tag verifies: ["spec/04-layer-kinds.md#layers-device-covered"]
  test "an opaque circle or symbol layer past 4w points leaves out a point covered in its device pixel by a later identical one of the same series and keeps the last; a translucent, blended, labeled, moving or transitioning layer keeps every point; the keyboard still reaches a left-out row",
    do: layers_device_covered()

  defp layers_device_covered do
    # 10 px wide: the limit is 40 points; 100 points in 5 device pixels.
    rows = for i <- 0..99, do: %{"t" => rem(i, 5) / 1, "v" => 5}

    count = fn node ->
      node |> draw(rows, @frame, size: {10, 10}) |> elem(0) |> keyed() |> length()
    end

    for kind <- ["circle", "symbol"] do
      node = %{kind: kind, channels: %{"x" => "t", "y" => "v"}}
      assert count.(node) == 5
      {group, _, layer, model} = draw(node, rows, @frame, size: {10, 10})
      assert Enum.map(keyed(group), & &1.attrs["data-row"]) == ~w(95 96 97 98 99)

      for variant <- [
            Map.put(node, :style, %{opacity: 0.5}),
            Map.put(node, :style, %{blend: :multiply}),
            Map.put(node, :label, %{text: "x"}),
            Map.put(node, :transition, %{duration: 100})
          ] do
        assert count.(variant) == 100
      end

      assert length(kind(kind).summary(layer, table(rows), model).reach) == 100
    end
  end

  # layers-device-provisional
  @tag verifies: ["spec/04-layer-kinds.md#layers-device-provisional"]
  test "values at or after complete_until are provisional: a line, an area and a percentile band are cut at the claim's x with no curve changing shape into a settled and a provisional element sharing the series' keys; points and bars take the state per row; a step that does not keep x makes a layer wholly settled; the boundary channel draws one element at the claim and nothing without one; with no claim the drawing is unchanged",
    do: layers_device_provisional()

  defp layers_device_provisional do
    {:ok, schema} =
      Schema.new(%{
        "t" => %{type: :number, window: true},
        "v" => %{type: :number},
        "lo" => %{type: :number},
        "hi" => %{type: :number}
      })

    rows = for t <- 0..10, do: %{"t" => t, "v" => rem(t, 3) + 2, "lo" => 1, "hi" => 8}
    served = %{complete_until: 6}
    opts = [schema: schema, served: served, size: {100, 100}]

    for node <- [
          %{kind: "line", channels: %{"x" => "t", "y" => "v"}},
          %{kind: "area", channels: %{"x" => "t", "y" => "v"}},
          %{
            kind: "percentile_band",
            channels: %{"x" => "t", "median" => "v", "inner_lo" => "lo", "inner_hi" => "hi"}
          }
        ] do
      {group, _, _, _} = draw(node, rows, @frame, opts)
      {whole, _, _, _} = draw(node, rows, @frame, Keyword.delete(opts, :served))
      paths = of_type(group, :path)
      assert length(paths) == 2 * length(of_type(whole, :path)), node.kind
      [settled, tail | _] = paths
      assert settled.attrs["data-row"] == tail.attrs["data-row"]
      xs = for {_c, x, _y} <- settled.path.commands, do: x
      assert Enum.max(xs) <= 60.0 + 1.0e-9
    end

    # Points and bars take the state per row.
    {dots, _, _, _} =
      draw(%{kind: "circle", channels: %{"x" => "t", "y" => "v"}}, rows, @frame, opts)

    provisional =
      for c <- of_type(dots, :circle),
          Map.get(c.style, :fill_opacity) == 0.5,
          do: c.attrs["data-row"]

    assert provisional == ~w(6 7 8 9 10)

    {bars, _, _, _} =
      draw(
        %{kind: "rect", channels: %{"x0" => "t", "x1" => "t", "y0" => 0, "y1" => "v"}},
        rows,
        @frame,
        opts
      )

    assert length(for r <- of_type(bars, :rect), Map.get(r.style, :fill_opacity) == 0.5, do: r) ==
             5

    # A step that does not keep x: wholly settled.
    {binned, _, _, _} =
      draw(
        %{
          kind: "line",
          channels: %{"x" => "t", "y" => "v"},
          data: %{slot: "s", steps: [%{"op" => "bin", "field" => "t"}]}
        },
        rows,
        @frame,
        opts
      )

    assert length(of_type(binned, :path)) == 1

    # The boundary channel: one element at the claim, nothing without one.
    boundary = %{kind: "rule", channels: %{"x" => {:scale, :boundary}}}
    {at_claim, _, _, _} = draw(boundary, rows, @frame, opts)
    assert [%{attrs: %{x1: 60.0}}] = of_type(at_claim, :line)
    {no_claim, _, _, _} = draw(boundary, rows, @frame, Keyword.delete(opts, :served))
    assert of_type(no_claim, :line) == []

    # No claim: byte for byte as before.
    plain = %{kind: "line", channels: %{"x" => "t", "y" => "v"}}

    assert elem(draw(plain, rows, @frame, Keyword.delete(opts, :served)), 1) ==
             elem(draw(plain, rows, @frame, size: {100, 100}), 1)
  end

  # layers-kit-checks
  @tag verifies: ["spec/04-layer-kinds.md#layers-kit-checks"]
  test "every check is failed by a kind built to break it with the finding that names the rule",
    do: layers_kit_checks()

  # A test per first-cut kind, so each kind's run is its own: one kind's cost (the
  # percentile band's budget draws) doesn't spend every kind's, and a kind that fails is
  # named by its test (#158: one test running every kind timed out under the stress
  # job's load).
  for name <- @names do
    # layers-kit-checks
    @tag verifies: ["spec/04-layer-kinds.md#layers-kit-checks"]
    test "the first-cut kind #{name} passes every check over its fixtures, on both themes and every renderer it targets" do
      name = unquote(name)
      assert LayerKit.check(kind(name), fixtures: LayerFixtures.of(name)) == [], name
    end
  end

  defp layers_kit_checks do
    breakers = [
      declarations: LayerKinds.BadDeclarations,
      validation: LayerKinds.BadValidation,
      socketless: LayerKinds.Socketed,
      budget: LayerKinds.Overbudget,
      summary: LayerKinds.Miscounted,
      theme_roles: LayerKinds.Literal,
      no_inline_style: LayerKinds.Inline,
      columns: LayerKinds.Rowwise,
      no_decode: LayerKinds.Decoding,
      series: LayerKinds.Seriesless,
      never_raises: LayerKinds.Raising,
      golden: LayerKinds.Wobbly
    ]

    assert Keyword.keys(breakers) == LayerKit.checks()

    for {check, kind} <- breakers do
      findings = LayerKit.check(check, kind, [])

      assert findings != [] and Enum.all?(findings, &match?({^check, _}, &1)),
             "#{check}: #{inspect(findings)}"
    end
  end
end
