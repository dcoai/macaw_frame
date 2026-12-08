defmodule Macaw.Frame.KindsTest do
  # The point, radial and generic kinds and their placement in every model (spec/04
  # §4.7–§4.17), drawn as the Frame draws them.
  use ExUnit.Case, async: true

  import Macaw.Frame.Test.LayerDraw

  alias Macaw.Data.Schema
  alias Macaw.Draw.IR.Path
  alias Macaw.Draw.Shape.{Arc, Symbol}
  alias Macaw.Frame.{Document, Layer}
  alias Macaw.Frame.Layers.{Choose, Text, Tiles}
  alias Macaw.Frame.Test.Kinds

  @frame %{
    kind: "cartesian",
    margin: %{top: 0, right: 0, bottom: 0, left: 0},
    scales: %{"x" => %{kind: :linear, domain: [0, 10]}, "y" => %{kind: :linear, domain: [0, 10]}}
  }

  @polar %{
    kind: "polar",
    margin: %{top: 0, right: 0, bottom: 0, left: 0},
    scales: %{
      "angle" => %{kind: :linear, domain: [0, 10]},
      "r" => %{kind: :linear, domain: [0, 10]}
    }
  }

  @geo %{kind: "geographic", projection: %{type: "mercator"}}

  defp summary(node, rows, frame) do
    kind = kind(to_string(node.kind))
    {:ok, layer} = Layer.checked(node, kind: kind)
    table = table(rows)
    kind.summary(layer, table, model(frame, node, table))
  end

  defp faults(design) do
    case Document.check(design, registry: Kinds.registry()) do
      {:ok, _} -> []
      {:error, faults} -> faults
    end
  end

  # layers-symbol-rule
  @tag verifies: ["spec/04-layer-kinds.md#layers-symbol-rule"]
  test "a symbol draws its marker shape at each row's position, sized by value as an area else by the style's size, turned by a numeric rotate reading and not by a missing one, keeps its glyph upright when bent, and names a scatter plot or with value a bubble chart",
    do: layers_symbol_rule()

  defp layers_symbol_rule do
    rows = [%{"t" => 2, "v" => 5, "z" => 100}]

    node = %{
      kind: "symbol",
      channels: %{"x" => "t", "y" => "v"},
      style: %{marker: %{shape: :diamond, size: 36}}
    }

    {group, _, _, _} = draw(node, rows, @frame, size: {100, 100})
    [path] = of_type(group, :path)
    assert path.transform.operations == [{:translate, 20.0, 50.0}]
    {:ok, diamond} = Symbol.type(Symbol.new(), :diamond)

    assert d(path) ==
             Macaw.Draw.Render.path_data(
               Symbol.generate_path(Symbol.size(diamond, 36), nil),
               :svg
             )

    {sized, _, _, _} =
      draw(put_in(node, [:channels, "value"], "z"), rows, @frame, size: {100, 100})

    assert d(hd(of_type(sized, :path))) ==
             Macaw.Draw.Render.path_data(
               Symbol.generate_path(Symbol.size(diamond, 100), nil),
               :svg
             )

    # A numeric rotate reading turns the glyph about its position; a missing one doesn't.
    turning = [%{"t" => 2, "v" => 5, "d" => 90}, %{"t" => 2, "v" => 5, "d" => nil}]

    {turned, _, _, _} =
      draw(put_in(node, [:channels, "rotate"], "d"), turning, @frame, size: {100, 100})

    assert Enum.map(of_type(turned, :path), & &1.transform.operations) == [
             [{:translate, 20.0, 50.0}, {:rotate, 90}],
             [{:translate, 20.0, 50.0}]
           ]

    # The arrow symbol, turned by its row's reading: a wind direction drawn as a glyph.
    {arrowed, _, _, _} =
      draw(
        node |> put_in([:style, :marker, :shape], :arrow) |> put_in([:channels, "rotate"], "d"),
        [hd(turning)],
        @frame,
        size: {100, 100}
      )

    [arrow] = of_type(arrowed, :path)
    {:ok, shape} = Symbol.type(Symbol.new(), :arrow)

    assert d(arrow) ==
             Macaw.Draw.Render.path_data(Symbol.generate_path(Symbol.size(shape, 36), nil), :svg)

    assert arrow.transform.operations == [{:translate, 20.0, 50.0}, {:rotate, 90}]

    {bent, _, _, _} = draw(node, rows, @polar, size: {100, 100})
    [glyph] = of_type(bent, :path)
    assert d(glyph) == d(path)
    assert [{:translate, _x, _y}] = glyph.transform.operations

    assert summary(node, rows, @frame).kind == "scatter plot"
    assert summary(put_in(node, [:channels, "value"], "z"), rows, @frame).kind == "bubble chart"
  end

  # layers-circle-rule
  @tag verifies: ["spec/04-layer-kinds.md#layers-circle-rule"]
  test "a circle draws one disc per row with its value as radius else the radius option, fits labels to its diameter and names a scatter or bubble chart outside a layout",
    do: layers_circle_rule()

  defp layers_circle_rule do
    rows = [
      %{"t" => 2, "v" => 5, "r" => 12, "w" => "a long label"},
      %{"t" => 6, "v" => 5, "r" => nil, "w" => "ok"}
    ]

    node = %{
      kind: "circle",
      channels: %{"x" => "t", "y" => "v", "value" => "r"},
      label: %{text: "\#{field(w)}", anchor: :middle, fit: :hide}
    }

    {group, _, _, _} = draw(node, rows, @frame, size: {100, 100})
    [big, small] = of_type(group, :circle)
    assert {big.attrs.r, small.attrs.r} == {12.0, 3.0}
    # The 24-wide disc fits "ok"-sized texts only; the long label is hidden.
    assert Enum.map(labels(group), & &1.content) == []

    {fits, _, _, _} =
      draw(%{node | label: %{text: "ab", anchor: :middle, fit: :hide}}, rows, @frame,
        size: {100, 100}
      )

    assert Enum.map(labels(fits), & &1.content) == ["ab"]

    assert summary(%{node | label: nil}, rows, @frame).kind == "bubble chart"

    assert summary(%{kind: "circle", channels: %{"x" => "t", "y" => "v"}}, rows, @frame).kind ==
             "scatter plot"
  end

  # layers-needle-rule
  @tag verifies: ["spec/04-layer-kinds.md#layers-needle-rule"]
  test "a needle draws a tapered pointer and its hub per row at the angle and length, is refused outside polar at its kind, anchors its label at the tip outward, and makes its frame a gauge",
    do: layers_needle_rule()

  defp layers_needle_rule do
    gauge = %{
      @polar
      | scales: %{
          "angle" => %{kind: :linear, domain: [0, 100], range: [0, :math.pi()]},
          "r" => %{kind: :linear, domain: [0, 10]}
        }
    }

    node = %{kind: "needle", channels: %{"x" => "v", "y" => "r"}, label: %{text: "\#{field(v)}"}}
    {group, _, _, _} = draw(node, [%{"v" => 50, "r" => 10}], gauge, size: {100, 100})
    [needle] = Enum.filter(all(group), &(Map.get(&1.style, :class) == "needle"))
    assert [_pointer, _hub] = needle.children
    [label] = labels(group)
    # The tip at angle π/2 and radius 50 (r(10)), outward 4 beyond it, anchored start.
    assert_in_delta label.attrs.x, 54.0, 1.0e-6
    assert label.style.text_anchor == :start

    cartesian = %{
      frames: %{"main" => %{kind: "cartesian"}},
      slots: %{"s" => %{fields: ["v"]}},
      layers: [%{kind: "needle", data: "s", channels: %{"x" => "v"}}]
    }

    assert {[:layers, 0, :kind], {:invalid_for, "needle"}} in faults(cartesian)

    assert Macaw.Frame.Layer.Summary.word(
             [summary(node, [%{"v" => 50, "r" => 10}], gauge)],
             :polar,
             ["needle"]
           ) == "gauge"
  end

  # layers-arc-rule
  @tag verifies: ["spec/04-layer-kinds.md#layers-arc-rule"]
  test "an arc lays a pie over its values or draws each row on its own angles and radii, reads angles raw without an angle scale, requires start and end together, centers outside polar, and names a pie, a donut or a sunburst",
    do: layers_arc_rule()

  defp layers_arc_rule do
    rows = [
      %{"v" => 1, "a0" => 0, "a1" => 1, "o" => 30},
      %{"v" => 3, "a0" => 1, "a1" => 3, "o" => 40}
    ]

    {pie, _, _, _} =
      draw(%{kind: "arc", channels: %{"value" => "v"}}, rows, @frame, size: {100, 100})

    assert pie.transform.operations == [{:translate, 50.0, 50.0}]
    [a, b] = of_type(pie, :path)

    expected =
      Arc.new()
      |> Arc.inner_radius(0)
      |> Arc.outer_radius(50.0)
      |> Arc.start_angle(0.0)
      |> Arc.end_angle(:math.pi() / 2)

    assert d(a) == Macaw.Draw.Render.path_data(Arc.generate_path(expected, %{}), :svg)
    assert b.attrs["data-row"] == "1"

    # Own angles, raw radians without an angle scale; its own outer radius per row.
    {angled, _, _, _} =
      draw(
        %{kind: "arc", channels: %{"start" => "a0", "end" => "a1", "outer" => "o"}},
        rows,
        @frame,
        size: {100, 100}
      )

    [first | _] = of_type(angled, :path)

    raw =
      Arc.new()
      |> Arc.inner_radius(0)
      |> Arc.outer_radius(30.0)
      |> Arc.start_angle(0.0)
      |> Arc.end_angle(1.0)

    assert d(first) == Macaw.Draw.Render.path_data(Arc.generate_path(raw, %{}), :svg)

    # start and end together.
    design = %{
      frames: %{"main" => %{kind: "cartesian"}},
      slots: %{"s" => %{fields: ["a0"]}},
      layers: [%{kind: "arc", data: "s", channels: %{"start" => "a0"}}]
    }

    assert {[:layers, 0, :channels, "end"], :required} in faults(design)

    # In polar, already about the center: no translation.
    {polar, _, _, _} =
      draw(%{kind: "arc", channels: %{"value" => "v"}}, rows, @polar, size: {100, 100})

    assert polar.transform == nil

    assert summary(%{kind: "arc", channels: %{"value" => "v"}}, rows, @frame).kind == "pie chart"

    assert summary(
             %{kind: "arc", channels: %{"value" => "v"}, options: %{"inner_radius" => 10}},
             rows,
             @frame
           ).kind == "donut chart"

    {:ok, layer} =
      Layer.checked(
        %{
          kind: "arc",
          channels: %{"value" => "v"},
          data: %{slot: "s", steps: [%{"op" => "partition"}]}
        },
        kind: kind("arc")
      )

    assert kind("arc").summary(
             layer,
             table(rows),
             model(@frame, %{kind: "arc", channels: %{}}, table(rows))
           ).kind == "sunburst"
  end

  # layers-rose-rule
  @tag verifies: ["spec/04-layer-kinds.md#layers-rose-rule"]
  test "a rose draws one sector per row from its angle over width out to its value's radius, about the center, and names a rose chart",
    do: layers_rose_rule()

  defp layers_rose_rule do
    rows = [%{"k" => "a", "v" => 5}, %{"k" => "b", "v" => 10}]

    frame = %{
      @polar
      | scales: %{
          "angle" => %{kind: :band, domain: ["a", "b"]},
          "r" => %{kind: :linear, domain: [0, 10]}
        }
    }

    {group, _, _, model} =
      draw(%{kind: "rose", channels: %{"angle" => "k", "value" => "v"}}, rows, frame,
        size: {100, 100}
      )

    [a, b] = of_type(group, :path)

    expected =
      Macaw.Draw.Shape.Rose.new()
      |> Macaw.Draw.Shape.Rose.scale(model.scales["angle"])
      |> Macaw.Draw.Shape.Rose.angle(&elem(&1, 0))
      |> Macaw.Draw.Shape.Rose.outer_radius(&elem(&1, 1))

    [pa, pb] =
      Macaw.Draw.Shape.Rose.generate_path(expected, [
        {"a", model.scales["r"] |> Macaw.Draw.Scale.apply(5)},
        {"b", Macaw.Draw.Scale.apply(model.scales["r"], 10)}
      ])

    assert {d(a), d(b)} ==
             {Macaw.Draw.Render.path_data(pa, :svg), Macaw.Draw.Render.path_data(pb, :svg)}

    assert summary(%{kind: "rose", channels: %{"angle" => "k", "value" => "v"}}, rows, frame).kind ==
             "rose chart"
  end

  # layers-rect-rule
  @tag verifies: ["spec/04-layer-kinds.md#layers-rect-rule"]
  test "a rect draws its normalized bounds with rounded corners when asked, colors by value, groups by an offset band, bends to a sector in polar, and names bar, grouped, stacked, heatmap or radial bar by its channels, steps and model",
    do: layers_rect_rule()

  defp layers_rect_rule do
    rows = [%{"a" => 6, "b" => 2, "c" => 1, "e" => 4, "k" => "x", "g" => "p"}]

    node = %{
      kind: "rect",
      channels: %{"x0" => "a", "x1" => "b", "y0" => "c", "y1" => "e"},
      options: %{"corner_radius" => 3}
    }

    {group, _, _, _} = draw(node, rows, @frame, size: {100, 100})
    [rect] = of_type(group, :rect)

    assert Map.take(rect.attrs, [:x, :y, :width, :height, :rx, :ry]) == %{
             x: 20.0,
             y: 60.0,
             width: 40.0,
             height: 30.0,
             rx: 3,
             ry: 3
           }

    colored =
      put_in(@frame, [:scales, "color"], %{
        kind: :ordinal,
        domain: ["x"],
        range: [{:color, "bad"}]
      })

    {heat, _, _, _} =
      draw(put_in(node, [:channels, "value"], "k"), rows, colored, size: {100, 100})

    [cell] = of_type(heat, :rect)
    assert is_binary(cell.style.fill) and cell.attrs["data-mw-cue"] == "k"

    grouped = %{
      @frame
      | scales: %{
          "x" => %{kind: :band, domain: ["x"]},
          "x_offset" => %{kind: :band, domain: ["p", "q"]},
          "y" => %{kind: :linear, domain: [0, 10]}
        }
    }

    bar = %{
      kind: "rect",
      channels: %{"x0" => "k", "x1" => "k", "y0" => 0, "y1" => "e"},
      offset: %{x: "g"}
    }

    {bars, _, _, _} = draw(bar, rows, grouped, size: {100, 100})
    [inner] = of_type(bars, :rect)
    assert inner.attrs.width == 50.0

    {sector, _, _, _} = draw(node, rows, @polar, size: {100, 100})
    assert [_sector] = of_type(sector, :path)

    plain_bar = %{kind: "rect", channels: %{"x0" => "k", "x1" => "k", "y0" => 0, "y1" => "e"}}
    band = %{@frame | scales: %{"x" => %{kind: :band, domain: ["x"]}, "y" => %{kind: :linear}}}
    assert summary(plain_bar, rows, band).kind == "bar chart"
    assert summary(bar, rows, grouped).kind == "grouped bar chart"

    {:ok, stacked} =
      Layer.checked(
        Map.put(plain_bar, :data, %{slot: "s", steps: [%{"op" => "stack", "fields" => ["e"]}]}),
        kind: kind("rect")
      )

    assert kind("rect").summary(stacked, table(rows), model(band, plain_bar, table(rows))).kind ==
             "stacked bar chart"

    assert summary(put_in(node, [:channels, "value"], "k"), rows, colored).kind == "heatmap"
    assert summary(node, rows, @polar).kind == "radial bar chart"
  end

  # layers-path-rule
  @tag verifies: ["spec/04-layer-kinds.md#layers-path-rule"]
  test "a path draws each row's geometry in pixels as given, nothing for a nil path, is filled unless styled none, and names nothing of its own",
    do: layers_path_rule()

  defp layers_path_rule do
    ring = Path.from_commands([{:M, 1, 2}, {:L, 30, 2}, {:L, 30, 40}, :Z])
    rows = [%{"p" => ring}, %{"p" => nil}, %{"p" => "not a path"}]
    {group, _, _, _} = draw(%{kind: "path", channels: %{"path" => "p"}}, rows, @frame)
    assert [path] = of_type(group, :path)
    assert d(path) == "M1,2L30,2L30,40Z"
    assert group.style.fill =~ "var(--mw-series-1"

    {open, _, _, _} =
      draw(%{kind: "path", channels: %{"path" => "p"}, style: %{fill: :none}}, rows, @frame)

    assert open.style.fill == :none
    assert summary(%{kind: "path", channels: %{"path" => "p"}}, rows, @frame).kind == nil
  end

  # layers-text-rule
  @tag verifies: ["spec/04-layer-kinds.md#layers-text-rule"]
  test "a text draws its label or value at each row's position in its own style on SVG only, turned about it by a numeric rotate reading; a constant position is reported as feeding the domain; it is auxiliary",
    do: layers_text_rule()

  defp layers_text_rule do
    rows = [%{"t" => 2, "v" => 5, "w" => "hello"}]

    node = %{
      kind: "text",
      channels: %{"x" => "t", "y" => "v", "value" => "w"},
      style: %{fill: {:color, "bad"}}
    }

    {group, _, _, _} = draw(node, rows, @frame, size: {100, 100})
    [text] = of_type(group, :text)
    assert {text.content, text.attrs.x, text.attrs.y} == {"hello", 20.0, 50.0}
    assert text.style.fill =~ "var(--mw-bad"

    {labeled, _, _, _} =
      draw(Map.put(node, :label, %{text: "<\#{field(w)}>", anchor: :start}), rows, @frame,
        size: {100, 100}
      )

    assert hd(of_type(labeled, :text)).content == "<hello>"

    # A numeric rotate reading turns the text about its own position.
    {turned, _, _, _} =
      draw(put_in(node, [:channels, "rotate"], "d"), [Map.put(hd(rows), "d", 45)], @frame,
        size: {100, 100}
      )

    assert hd(of_type(turned, :text)).transform.operations == [{:rotate, 45, 20.0, 50.0}]
    assert kind("text").targets() == [:svg]

    assert Text.warnings(%{channels: %{"x" => 3, "y" => "v"}}, [:layers, 0]) == [
             {[:layers, 0, :channels, "x"], {:feeds_domain, "x", 3}}
           ]

    assert summary(node, rows, @frame).auxiliary
  end

  # layers-choose-rule
  @tag verifies: ["spec/04-layer-kinds.md#layers-choose-rule"]
  test "a choose layer draws each row by the case its on value spells, else by else, else nothing; cases draw in name order then else in one group; children inherit and override its channels; a declared value with no case and no else is reported at cases",
    do: layers_choose_rule()

  defp layers_choose_rule do
    rows = [
      %{"t" => 1, "v" => 1, "w" => "up"},
      %{"t" => 2, "v" => 2, "w" => "down"},
      %{"t" => 3, "v" => 3, "w" => "odd"}
    ]

    cases = %{"up" => %{kind: "symbol"}, "down" => %{kind: "circle", channels: %{"y" => 9}}}
    node = %{kind: "choose", channels: %{"x" => "t", "y" => "v"}, on: "w", cases: cases}
    {group, _, _, _} = draw(node, rows, @frame, size: {100, 100})
    assert group.style.class == "mw-layer mw-layer-choose"

    assert Enum.map(group.children, & &1.style.class) == [
             "mw-layer mw-layer-circle",
             "mw-layer mw-layer-symbol"
           ]

    [circle] = of_type(group, :circle)
    # The child's own channel over the parent's; the row keyed by its place in the parent.
    assert {circle.attrs.cy, circle.attrs["data-row"]} == {10.0, "1"}
    assert length(keyed(group)) == 2

    {with_else, _, _, _} =
      draw(Map.put(node, :else, %{kind: "text", channels: %{"value" => "w"}}), rows, @frame,
        size: {100, 100}
      )

    assert List.last(with_else.children).style.class == "mw-layer mw-layer-text"
    assert length(keyed(with_else)) == 3

    {:ok, schema} = Schema.new(%{"w" => %{type: :category, values: ["up", "down", "sideways"]}})

    assert Choose.coverage(node, schema, [:layers, 0]) == [
             {[:layers, 0, :cases], {:uncovered, ["sideways"]}}
           ]

    assert Choose.coverage(Map.put(node, :else, %{kind: "text"}), schema, [:layers, 0]) == []
  end

  # layers-tiles-rule
  @tag verifies: ["spec/04-layer-kinds.md#layers-tiles-rule"]
  test "a tiles layer declares its proxy route and writes same-origin proxy paths, never the provider's URL; it draws the covering tiles row then column clipped to the plot, under every other layer whatever the document order, with the attribution in the bottom-right corner; it reads no rows and is refused under a non-aligned projection",
    do: layers_tiles_rule()

  defp layers_tiles_rule do
    {:ok, url} = Macaw.Layers.Url.new("https://tile.example/{z}/{x}/{y}.png")
    node = %{kind: "tiles", tiles: %{url: url, attribution: "© Example"}}
    {:ok, layer} = Layer.checked(node, kind: Tiles)

    assert Tiles.assets(layer) == %{
             proxy_routes: [
               %{
                 name: "tiles",
                 url: "https://tile.example/{z}/{x}/{y}.png",
                 types: ["image/png", "image/jpeg", "image/webp"]
               }
             ],
             hooks: []
           }

    {group, svg, _, _} = draw(node, [], @geo, size: {300, 200})
    refute svg =~ "tile.example"
    images = of_type(group, :image)

    assert images != [] and
             Enum.all?(images, &String.starts_with?(&1.attrs.href, "/macaw/proxy/tiles?"))

    tops = Enum.map(images, & &1.attrs.y)
    assert tops == Enum.sort(tops)
    assert group.clip.keep == :inside
    [attribution] = of_type(group, :text)

    assert {attribution.attrs.x, attribution.attrs.y, attribution.style.text_anchor} ==
             {296, 196, :end}

    assert Tiles.order() == :beneath and Tiles.budget(layer, 640) == nil

    tilted = %{kind: "geographic", projection: %{type: "orthographic"}}
    design = %{frames: %{"map" => tilted}, layers: [node]}
    {:ok, real} = Macaw.Frame.Layers.document([])
    {:error, faults} = Document.check(design, registry: real)
    assert Enum.any?(faults, &match?({[:layers, 0, :kind], _}, &1))
  end

  # layers-model-placement-rule
  @tag verifies: ["spec/04-layer-kinds.md#layers-model-placement-rule"]
  test "in a geographic frame line, symbol and circle place at projected pixels and drop or break at clipped rows; in a layout frame they place at the layout's pixels",
    do: layers_model_placement_rule()

  defp layers_model_placement_rule do
    rows = [
      %{"x" => 10, "y" => 20},
      %{"x" => 30, "y" => 40},
      %{"x" => nil, "y" => nil},
      %{"x" => 50, "y" => 60},
      %{"x" => 70, "y" => 60}
    ]

    {line, _, _, _} = draw(%{kind: "line", channels: %{"x" => "x", "y" => "y"}}, rows, @geo)
    assert d(hd(of_type(line, :path))) == "M10,20L30,40M50,60L70,60"
    {symbols, _, _, _} = draw(%{kind: "symbol", channels: %{"x" => "x", "y" => "y"}}, rows, @geo)
    assert length(of_type(symbols, :path)) == 4
    {circles, _, _, _} = draw(%{kind: "circle", channels: %{"x" => "x", "y" => "y"}}, rows, @geo)
    assert Enum.map(of_type(circles, :circle), & &1.attrs.cx) == [10.0, 30.0, 50.0, 70.0]

    layout = %{kind: "layout", layout: %{kind: "tree"}}
    assert Macaw.Frame.Coordinates.Layout.channel_scale("x", "circle", layout) == :pixels
  end
end
