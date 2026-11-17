defmodule Macaw.Draw.Render.BinarySVGTest do
  # The binary encoder of the SVG builder's elements (spec/10 §4.7), from visualize's
  # canvas_binary_svg_group, _transform, _refs and _paint tests, adapted to Macaw's decoder
  # and to the scene encoder it shares its helpers with. visualize's hook and resvg
  # comparisons (`:js`, `:js_resvg`) are not carried over: this package runs no browser
  # stub and no rasterizer; a replay of the decoded records compares what two streams draw
  # instead.
  use ExUnit.Case, async: true

  alias Macaw.Draw.IR
  alias Macaw.Draw.IR.Paint, as: IRPaint
  alias Macaw.Draw.IR.{Path, Transform}
  alias Macaw.Draw.Render.Binary
  alias Macaw.Draw.Render.Binary.Decoder
  alias Macaw.Draw.SVG.Element

  doctest Macaw.Draw.Render.Binary.SVG

  defp bytes(tree) do
    {:ok, binary} = Binary.encode(tree, [])
    binary
  end

  defp records(tree) do
    {:ok, records} = Decoder.decode(bytes(tree))
    records
  end

  # Each record's kind alone.
  defp kinds(tree), do: Enum.map(records(tree), &kind/1)
  defp kind(record) when is_atom(record), do: record
  defp kind(record) when is_tuple(record), do: elem(record, 0)

  defp styles(tree), do: for({:style, style} <- records(tree), do: style)

  defp group(attrs, children), do: %{Element.g(attrs) | children: children}
  defp defs(children), do: %{Element.defs() | children: children}

  defp svg(children, {w, h} \\ {240, 110}),
    do: %{Element.svg(%{width: w, height: h, viewBox: "0 0 #{w} #{h}"}) | children: children}

  defp square(attrs \\ %{}),
    do: Element.rect(Map.merge(%{x: 10, y: 10, width: 40, height: 20, fill: "#336699"}, attrs))

  defp clip_path(id, children), do: %{Element.clipPath(%{id: id}) | children: children}

  defp mask(id, children, attrs \\ %{mask_units: "userSpaceOnUse"}),
    do: %{Element.new(:mask, Map.put(attrs, :id, id)) | children: children}

  defp filter(id, children), do: %{Element.new(:filter, %{id: id}) | children: children}

  defp assert_matrix(got, want) do
    for {g, w} <- Enum.zip(Tuple.to_list(got), Tuple.to_list(want)),
        do: assert_in_delta(g, w, 1.0e-9)
  end

  # -- groups --------------------------------------------------------------------------------

  describe "a group's presentation attributes" do
    test "a group that sets none is the stream its children were; a transform alone is scoped" do
      child = Element.rect(%{x: 1, y: 2, width: 3, height: 4, fill: "#336699"})
      assert bytes(group(%{}, [child])) == bytes(child)

      tree = group(%{transform: "translate(5, 5)"}, [child])
      assert [:save, {:transform, {:translate, 5.0, 5.0}} | _] = records(tree)
      assert kinds(tree) == [:save, :transform, :save, :style, :rects, :fill, :restore, :restore]
    end

    test "a group's fill, stroke and width are the state a child that sets none draws in" do
      tree =
        group(%{fill: "#ff0000", stroke: "#0000ff", "stroke-width": 3}, [
          Element.rect(%{x: 0, y: 0, width: 10, height: 10})
        ])

      assert [
               :save,
               {:style, %{fill: {255, 0, 0, 255}, stroke: {0, 0, 255, 255}, stroke_width: 3.0}},
               {:rects, _},
               :fill,
               :stroke,
               :restore
             ] = records(tree)
    end

    test "a child's own attribute wins, combines with what it inherits, and ends with it" do
      tree =
        group(%{fill: "#ff0000", "fill-opacity": 0.5, stroke: "#0000ff"}, [
          Element.rect(%{x: 0, y: 0, width: 10, height: 10, fill: "#00ff00"}),
          Element.rect(%{x: 20, y: 0, width: 10, height: 10, fill: "none"}),
          Element.rect(%{x: 40, y: 0, width: 10, height: 10, "stroke-opacity": 0.5})
        ])

      assert [
               :save,
               {:style, %{fill: {255, 0, 0, 128}, stroke: {0, 0, 255, 255}}},
               :save,
               {:style, %{fill: {0, 255, 0, 128}, stroke: nil}},
               {:rects, _},
               :fill,
               :stroke,
               :restore,
               {:rects, _},
               :stroke,
               :save,
               {:style, %{fill: nil, stroke: {0, 0, 255, 128}}},
               {:rects, _},
               :fill,
               :stroke,
               :restore,
               :restore
             ] = records(tree)
    end

    test "a translucent child's colors carry its opacity; a later sibling draws in the group's" do
      tree =
        group(%{fill: "#ff0000", stroke: "#0000ff"}, [
          Element.rect(%{x: 0, y: 0, width: 10, height: 10, opacity: 0.5}),
          Element.rect(%{x: 20, y: 0, width: 10, height: 10})
        ])

      assert [
               :save,
               {:style, %{fill: {255, 0, 0, 255}, stroke: {0, 0, 255, 255}}},
               :save,
               {:style, %{fill: {255, 0, 0, 128}, stroke: {0, 0, 255, 128}}},
               {:rects, _},
               :fill,
               :stroke,
               :restore,
               {:rects, _},
               :fill,
               :stroke,
               :restore
             ] = records(tree)
    end

    test "a group's opacity is its children's global alpha, a nested group's multiplied" do
      tree =
        group(%{opacity: 0.5}, [
          group(%{opacity: "0.5"}, [
            Element.rect(%{x: 0, y: 0, width: 10, height: 10, fill: "#000000"})
          ])
        ])

      assert [%{opacity: 0.5}, %{opacity: 0.25}, %{fill: {0, 0, 0, 255}, opacity: nil}] =
               styles(tree)

      # An opacity that does not read is absent.
      assert bytes(group(%{opacity: "half"}, [square()])) == bytes(square())
    end

    test "a group's dash, cap and join are its children's, and a version 3 stream" do
      tree =
        group(%{stroke: "#000000", "stroke-dasharray": "4 2", "stroke-linecap": "round"}, [
          Element.line(%{x1: 0, y1: 0, x2: 10, y2: 0})
        ])

      assert [
               {:version, 3},
               :save,
               {:style, _},
               {:paint_state, %{dash: [4.0, 2.0], cap: :round}},
               {:path, [{:M, +0.0, +0.0}, {:L, 10.0, +0.0}]},
               :stroke,
               :restore
             ] = records(tree)
    end

    test "a dash offset, a number or a string of one, is a version 5 stream; another is absent" do
      for offset <- [3, "3", " 3.0 "] do
        assert [{:version, 5}, :save, {:style, _}, {:paint_state, %{dash_offset: 3.0}} | _] =
                 records(Element.line(%{x2: 10, stroke: "#000", stroke_dashoffset: offset}))
      end

      assert [:save, {:style, _}, {:path, _}, :stroke, :restore] =
               records(Element.line(%{x2: 10, stroke: "#000", stroke_dashoffset: "far"}))
    end

    test "the root's presentation attributes are inherited as a group's" do
      tree = Element.attrs(svg([Element.rect(%{x: 0, y: 0, width: 10, height: 10})]), fill: "red")

      assert [:save, {:style, %{fill: {255, 0, 0, 255}}}, {:rects, _}, :fill, :restore] =
               records(tree)
    end
  end

  # -- transforms ----------------------------------------------------------------------------

  # The matrix of the one transform record a leaf with `transform` writes.
  defp matrix_of(transform) do
    case records(Element.rect(%{width: 4, height: 4, transform: transform})) do
      [:save, {:transform, {:translate, e, f}}, {:rects, _}, :restore] ->
        {1.0, 0.0, 0.0, 1.0, e, f}

      [:save, {:transform, {:translate_scale, e, f, a, d}}, {:rects, _}, :restore] ->
        {a, 0.0, 0.0, d, e, f}

      [:save, {:transform, {:matrix, a, b, c, d, e, f}}, {:rects, _}, :restore] ->
        {a, b, c, d, e, f}
    end
  end

  describe "the transform attribute" do
    test "a leaf's own transform is its first record, inside its save and restore" do
      rect = Element.rect(%{width: 4, height: 4, fill: "#ff0000", transform: "translate(50,50)"})

      assert [
               :save,
               {:transform, {:translate, 50.0, 50.0}},
               {:style, %{fill: {255, 0, 0, 255}}},
               {:rects, [{+0.0, +0.0, 4.0, 4.0}]},
               :fill,
               :restore
             ] = records(rect)

      tree =
        svg([
          Element.circle(%{cx: 1, cy: 1, r: 1, transform: "rotate(30)"}),
          Element.line(%{x1: 0, y1: 0, x2: 1, y2: 0, stroke: "#000000"}),
          Element.path(%{d: "M0 0 L1 1", transform: "scale(2)"})
        ])
        |> Element.attrs(fill: "#000000")

      assert kinds(tree) ==
               [:save, :style, :save, :transform, :circles, :fill, :restore] ++
                 [:save, :style, :path, :stroke, :restore] ++
                 [:save, :transform, :path, :fill, :restore, :restore]

      assert [{:rects, _}] = records(Element.rect(%{width: 1, height: 1}))
    end

    test "every operation, and a list, is the matrix Transform folds it to" do
      cases = [
        {"translate(5)", Transform.translate(5, 0)},
        {"translate(1e1 -.5)", Transform.translate(10, -0.5)},
        {"scale(2)", Transform.scale(2)},
        {"scale(2, 3)", Transform.scale(2, 3)},
        {"rotate(30)", Transform.rotate(30)},
        {"rotate(30 5,5)", Transform.new() |> Transform.rotate(30, 5, 5)},
        {"skewX(10)", Transform.new() |> Transform.skew_x(10)},
        {"skewY(-5)", Transform.new() |> Transform.skew_y(-5)},
        {"matrix(1 2 3 4 5 6)", Transform.new() |> Transform.matrix(1, 2, 3, 4, 5, 6)},
        {"translate(50,40) rotate(30)", Transform.translate(50, 40) |> Transform.rotate(30)},
        {" translate(1,2),scale(3) ", Transform.translate(1, 2) |> Transform.scale(3, 3)}
      ]

      for {string, transform} <- cases,
          do: assert_matrix(matrix_of(string), Transform.to_matrix(transform))

      written =
        Transform.translate(12.5, -3)
        |> Transform.rotate(-45, 2, 2)
        |> Transform.skew_x(7)
        |> Transform.scale(0.5, 2)

      assert_matrix(matrix_of(Transform.to_string(written)), Transform.to_matrix(written))
      assert_matrix(matrix_of(written), Transform.to_matrix(written))
    end

    test "a list in error writes no transform, as SVG ignores it" do
      for string <- ["", "  ", "rotate(30) bogus", "translate(1,2,3)", "rotate(1,2)", "turn(1)"] do
        assert [{:rects, _}] = records(Element.rect(%{width: 4, height: 4, transform: string})),
               inspect(string)
      end
    end

    test "a group's compound transform is drawn whole" do
      tree = group(%{transform: "translate(50,40) rotate(30)"}, [Element.rect(%{width: 4})])

      assert [:save, {:transform, {:matrix, a, b, c, d, e, f}}, {:rects, _}, :restore] =
               records(tree)

      assert_matrix(
        {a, b, c, d, e, f},
        Transform.to_matrix(Transform.translate(50, 40) |> Transform.rotate(30))
      )
    end
  end

  # -- shapes and path data ------------------------------------------------------------------

  describe "the shapes" do
    test "an ellipse is the scene encoder's quarter-arcs; a polygon closes, a polyline does not" do
      ellipse = Element.ellipse(%{cx: 30, cy: 20, rx: 10, ry: 5, fill: "#336699"})
      assert records(ellipse) == records(IR.Element.ellipse(30, 20, 10, 5, %{fill: "#336699"}))

      assert [:save, _, {:path, [{:M, +0.0, +0.0}, {:L, 10.0, +0.0}, {:L, 5.0, 8.0}, :Z]}, _, _] =
               records(Element.polygon(%{points: "0,0 10,0 5,8", fill: "red"}))

      assert [:save, _, {:path, [{:M, +0.0, +0.0}, {:L, 10.0, +0.0}, {:L, 5.0, 8.0}]}, :stroke, _] =
               records(Element.polyline(%{points: "0 0, 10 0 5 8 7", stroke: "red"}))

      assert records(Element.polygon(%{points: [{0, 0}, {10, 0}, {5, 8}], fill: "red"})) ==
               records(Element.polygon(%{points: "0,0 10,0 5,8", fill: "red"}))
    end

    test "a shape SVG renders nothing of draws nothing; text and other tags write nothing" do
      for shape <- [
            Element.ellipse(%{cx: 1, cy: 1, rx: 0, ry: 5, fill: "red"}),
            Element.polygon(%{points: "4", fill: "red"}),
            Element.polyline(%{fill: "red"}),
            Element.path(%{fill: "red"}),
            Element.path(%{d: "L 1 1", fill: "red"}),
            Element.content(Element.text(%{x: 1, y: 1, fill: "red"}), "A"),
            Element.new(:image, %{href: "a.png", width: 4, height: 4})
          ] do
        assert bytes(shape) == <<>>, inspect(shape)
      end
    end

    test "a number that does not read is absent: a geometry's 0, a width none" do
      assert [{:rects, [{+0.0, 2.0, +0.0, 4.0}]}] =
               records(Element.rect(%{x: "left", y: "2", width: nil, height: 4}))

      assert [%{stroke_width: nil}] =
               styles(Element.rect(%{width: 4, height: 4, stroke: "#000", stroke_width: "wide"}))
    end

    test "path data: every command, signs, points and exponents, implicit repetition" do
      d =
        "M10-20l5,.5e1H3h-1V2v+1C1 2 3 4 5 6c1,1,1,1,1,1Q1 1 2 2q1 1 1 1" <>
          "A5 5 0 0 1 9 9a1 1 0 1 0 2 2z"

      assert [:save, _, {:path, commands}, :fill, :restore] =
               records(Element.path(%{d: d, fill: "#000"}))

      assert [
               {:M, 10.0, -20.0},
               {:l, 5.0, 5.0},
               {:H, 3.0},
               {:h, -1.0},
               {:V, 2.0},
               {:v, 1.0},
               {:C, 1.0, 2.0, 3.0, 4.0, 5.0, 6.0},
               {:c, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0},
               {:Q, 1.0, 1.0, 2.0, 2.0},
               {:q, 1.0, 1.0, 1.0, 1.0},
               {:A, 5.0, 5.0, +0.0, 0, 1, 9.0, 9.0},
               {:a, 1.0, 1.0, +0.0, 1, 0, 2.0, 2.0},
               :Z
             ] = commands

      # A move's further pairs are lines.
      assert [_, _, {:path, [{:M, +0.0, +0.0}, {:L, 1.0, 1.0}, {:L, 2.0, +0.0}]}, _, _] =
               records(Element.path(%{d: "M0 0 1 1 L2 0", fill: "#000"}))

      assert [_, _, {:path, [{:m, 1.0, 1.0}, {:l, 2.0, 2.0}]}, _, _] =
               records(Element.path(%{d: "m1 1 2 2", fill: "#000"}))

      # S, T and a number that does not read end the parse: the path up to them is drawn.
      for d <- ["M0 0 L1 1 S 2 2 3 3", "M0 0 L1 1 T 4 4", "M0 0 L1 1 L 2"] do
        assert [_, _, {:path, [{:M, +0.0, +0.0}, {:L, 1.0, 1.0}]}, _, _] =
                 records(Element.path(%{d: d, fill: "#000"})),
               d
      end
    end
  end

  # -- references ----------------------------------------------------------------------------

  describe "a clip-path and a mask are clip records" do
    test "a clipPath of one shape keeps inside it, in the element's user space; version 4" do
      tree =
        group(%{}, [
          group(%{}, [clip_path("c", [Element.circle(%{cx: 30, cy: 20, r: 9})])]),
          square(%{clip_path: "url(#c)", transform: "translate(5,5)"})
        ])

      assert [
               {:version, 4},
               :save,
               {:transform, {:translate, 5.0, 5.0}},
               {:circles, [{30.0, 20.0, 9.0}]},
               {:clip, :inside},
               :save,
               {:style, _},
               {:rects, [{10.0, 10.0, 40.0, 20.0}]},
               :fill,
               :restore,
               :restore
             ] = records(tree)

      # A hyphenated name and a quoted reference read alike.
      circle = Element.circle(%{cx: 30, cy: 20, r: 9})

      assert bytes(group(%{}, [clip_path("c", [circle]), square(%{"clip-path": "url('#c')"})])) ==
               bytes(group(%{}, [clip_path("c", [circle]), square(%{clip_path: "url(#c)"})]))
    end

    test "the library's outside mask is one outside clip; a white rectangle and a black shape two" do
      shape = Element.circle(%{cx: 30, cy: 20, r: 9, fill: "black"})

      everything =
        Element.rect(%{x: -100_000, y: -100_000, width: 200_000, height: 200_000, fill: "white"})

      small = Element.rect(%{x: 0, y: 0, width: 60, height: 40, fill: "#ffffff"})

      assert [{:version, 4}, :save, {:circles, _}, {:clip, :outside}, :save | _] =
               records(group(%{}, [mask("m", [everything, shape]), square(%{mask: "url(#m)"})]))

      assert [
               {:version, 4},
               :save,
               {:rects, [{+0.0, +0.0, 60.0, 40.0}]},
               {:clip, :inside},
               {:circles, _},
               {:clip, :outside} | _
             ] = records(group(%{}, [mask("m", [small, shape]), square(%{mask: "url(#m)"})]))

      white = %{shape | attrs: %{shape.attrs | fill: "white"}}

      assert [{:version, 4}, :save, {:circles, _}, {:clip, :inside} | _] =
               records(group(%{}, [mask("m", [white]), square(%{mask: "url(#m)"})]))
    end

    test "a clip-path and a mask on one element are both clips, the clip-path's first" do
      tree =
        group(%{}, [
          clip_path("c", [Element.circle(%{cx: 30, cy: 20, r: 9})]),
          mask("m", [Element.rect(%{x: 0, y: 0, width: 5, height: 5, fill: "white"})]),
          square(%{clip_path: "url(#c)", mask: "url(#m)"})
        ])

      assert [
               {:version, 4},
               :save,
               {:circles, _},
               {:clip, :inside},
               {:rects, _},
               {:clip, :inside} | _
             ] =
               records(tree)
    end

    test "a definition the records cannot hold is drawn as if absent, and the stream as it was" do
      plain = bytes(square())
      circle = Element.circle(%{cx: 30, cy: 20, r: 9})

      for definition <- [
            clip_path("x", [circle, circle]),
            clip_path("x", [%{circle | attrs: Map.put(circle.attrs, :transform, "scale(2)")}]),
            %{clip_path("x", [circle]) | attrs: %{id: "x", clip_path_units: "objectBoundingBox"}},
            mask("x", [%{circle | attrs: Map.put(circle.attrs, :fill, "#808080")}]),
            mask("x", [%{circle | attrs: Map.put(circle.attrs, :fill, "white")}], %{}),
            mask("x", [%{circle | attrs: Map.put(circle.attrs, :fill, "not a color")}]),
            Element.rect(%{id: "x", x: 0, y: 0, width: 1, height: 1})
          ],
          ref <- [:clip_path, :mask] do
        tree = group(%{}, [defs([definition]), square(%{ref => "url(#x)"})])
        assert bytes(tree) == plain, "#{inspect(definition.tag)} as a #{ref}"
      end

      assert bytes(square(%{clip_path: "url(#nothing)"})) == plain
    end
  end

  describe "a blend is the blend record" do
    test "from the attribute, else the inline style, else the class the SVG renderer writes" do
      assert [{:version, 4}, :save, {:style, _}, {:blend, "multiply"}, {:rects, _}, :fill, _] =
               records(square(%{mix_blend_mode: "multiply"}))

      assert records(square(%{style: "opacity: 1; mix-blend-mode: color-dodge !important"})) ==
               records(square(%{"mix-blend-mode": "color-dodge"}))

      assert records(square(%{class: "mark mw-blend-color-dodge"})) ==
               records(square(%{"mix-blend-mode": "color-dodge"}))

      # The attribute wins over the class.
      assert [_, _, _, {:blend, "screen"} | _] =
               records(square(%{class: "mw-blend-multiply", mix_blend_mode: "screen"}))

      assert [{:version, 4}, :save, {:blend, "screen"}, :save | _] =
               records(group(%{style: "mix-blend-mode:screen"}, [square()]))

      for word <- ["normal", "plus-lighter"] do
        assert bytes(square(%{mix_blend_mode: word})) == bytes(square())
        assert bytes(square(%{class: "mw-blend-#{word}"})) == bytes(square())
      end

      assert records(square(%{mix_blend_mode: " MULTIPLY "})) ==
               records(square(%{mix_blend_mode: "multiply"}))
    end
  end

  describe "a filter the library writes is the effect record" do
    test "a drop shadow and a blur, as the scene encoder writes the effect they were declared from" do
      shadow =
        IR.Element.rect(10, 10, 40, 20, %{fill: "#336699", effect: :shadow, effect_radius: 4})

      blur = %{shadow | style: %{fill: "#336699", effect: :blur, effect_radius: 2}}

      colored = %{
        shadow
        | style: Map.merge(shadow.style, %{effect_offset: [1, 2], effect_color: "#ff000080"})
      }

      for scene <- [shadow, blur, colored] do
        tree = IR.Element.group([IR.Element.defs([filter_for(scene.style)]), scene])
        from_svg = records(Element.from_ir(tree))
        assert [{:version, 2} | _] = from_svg
        assert [_] = effects(records(tree))
        assert effects(from_svg) == effects(records(tree))
      end
    end

    test "a filter the record cannot hold is drawn as if absent" do
      plain = bytes(square())
      shadow = Element.new(:feDropShadow, %{dx: 1, dy: 1, std_deviation: 2})

      for definition <- [
            filter("f", [shadow, shadow]),
            filter("f", [Element.new(:feOffset, %{dx: 1})]),
            filter("f", [Element.new(:feGaussianBlur, %{std_deviation: "2 4"})]),
            filter("f", [Element.new(:feGaussianBlur, %{std_deviation: 2, in: "SourceAlpha"})]),
            filter("f", [Element.new(:feDropShadow, %{dx: "east", std_deviation: 2})]),
            %{filter("f", [shadow]) | attrs: %{id: "f", x: "-50%"}}
          ] do
        assert bytes(group(%{}, [definition, square(%{filter: "url(#f)"})])) == plain
      end
    end
  end

  defp effects(records), do: Enum.filter(records, &(is_tuple(&1) and elem(&1, 0) == :effect))

  describe "a stroke that does not scale" do
    test "writes its effective width with bit 4 after its own transform; a group's is not read" do
      leaf =
        Element.rect(%{
          width: 4,
          height: 4,
          stroke: "red",
          vector_effect: "non-scaling-stroke",
          transform: "scale(3)"
        })

      assert [
               :save,
               {:transform, _},
               {:style, %{stroke_width: 1.0, non_scaling: true}},
               {:rects, _},
               :stroke,
               :restore
             ] = records(leaf)

      assert [%{stroke_width: 2.0}, %{stroke_width: 2.0, non_scaling: true}] =
               styles(group(%{"stroke-width": 2}, [leaf]))

      plain = Element.rect(%{width: 4, height: 4})

      assert bytes(group(%{stroke: "red", vector_effect: "non-scaling-stroke"}, [plain])) ==
               bytes(group(%{stroke: "red"}, [plain]))

      assert bytes(square(%{vector_effect: "non-scaling-stroke"})) == bytes(square())
    end

    test "is the scene encoder's record for the same element" do
      scene =
        IR.Element.rect(0, 0, 4, 4, %{
          stroke: "#ff0000",
          stroke_width: 2,
          vector_effect: :non_scaling_stroke
        })

      assert records(scene) == records(Element.from_ir(scene))
    end
  end

  # -- paints --------------------------------------------------------------------------------

  @stops [{0.0, "#d62728", 1}, {0.5, "#ffbf00", 1}, {1.0, "#1f77b4", 1}]

  defp stops(stops \\ @stops) do
    for {at, color, opacity} <- stops,
        do: Element.stop(%{offset: at, "stop-color": color, "stop-opacity": opacity})
  end

  defp linear(id, attrs, stops \\ stops()),
    do: %{Element.linearGradient(Map.put(attrs, :id, id)) | children: stops}

  defp radial(id, attrs, stops \\ stops()),
    do: %{Element.radialGradient(Map.put(attrs, :id, id)) | children: stops}

  defp bar(attrs), do: Element.rect(Map.merge(%{x: 20, y: 30, width: 200, height: 50}, attrs))

  defp paints(records), do: for({:paint, _, _} = paint <- records, do: paint)

  defp drawn(records),
    do: Enum.reject(records, &(match?({:paint, _, _}, &1) or match?({:version, _}, &1)))

  defp geometry(tree) do
    [{:paint, 0, %{geometry: geometry}}] = paints(records(tree))
    geometry
  end

  defp assert_geometry(got, want) do
    assert length(got) == length(want)
    for {g, w} <- Enum.zip(got, want), do: assert_in_delta(g, w, 1.0e-5)
  end

  # The library's own markup for a scene paint: its definition and a bar.
  defp library(paint, style \\ nil) do
    rect = IR.Element.rect(20, 30, 200, 50, style || %{fill: paint})
    IR.Element.root(240, 110, children: [IR.Element.defs([IRPaint.definition(paint)]), rect])
  end

  defp scene_paint(type, geometry),
    do: %IRPaint{id: "#{type}", type: type, geometry: geometry, stops: @stops}

  defp hatch(pattern, background \\ nil) do
    %IRPaint{
      id: "h-#{pattern}",
      type: :hatch,
      geometry: %{pattern: pattern, angle: 30, spacing: 8, width: 3},
      color: "#1f77b4",
      background: background
    }
  end

  describe "the library's paints are the scene encoder's records" do
    test "a linear, a radial and each hatch, defined first and referred to by index" do
      for paint <- [
            scene_paint(:linear, %{x1: 0.2, y1: 0.9, x2: 0.8, y2: 0.1}),
            scene_paint(:radial, %{cx: 0.3, cy: 0.4, r: 0.6}),
            hatch(:lines),
            hatch(:crosshatch, "#ffffff"),
            hatch(:dots, "#ffeeaa")
          ] do
        scene = library(paint)
        stream = records(Element.from_ir(scene))
        assert [{:version, 2}, {:paint, 0, _} | _] = stream
        assert stream == records(scene)

        assert [
                 :save,
                 {:style, %{fill: nil, fill_paint: 0}},
                 {:rects, _},
                 {:box, {20.0, 30.0, 200.0, 50.0}},
                 :fill,
                 :restore
               ] = drawn(stream)
      end
    end

    test "a fill and a stroke of one paint carry it once; a stroke paint is bit 6" do
      paint = scene_paint(:linear, %{x1: 0, y1: 0, x2: 1, y2: 0})
      scene = library(paint, %{fill: paint, stroke: paint, stroke_width: 2})
      stream = records(Element.from_ir(scene))

      assert [{:paint, 0, _}] = paints(stream)
      assert [:save, {:style, %{fill_paint: 0, stroke_paint: 0}} | _] = drawn(stream)
      assert stream == records(scene)
    end

    test "a stream that paints is version 2, at least; one that does not is as it was" do
      assert [:save, {:style, _} | _] = records(svg([bar(%{fill: "#336699"})]))

      dashed = svg([defs([linear("g", %{})]), bar(%{fill: "url(#g)", stroke_dasharray: "4 2"})])
      assert [{:version, 3}, {:paint, 0, _} | _] = records(dashed)
    end
  end

  describe "a gradient is mapped into box units where the records can say it" do
    test "user units: the line and the circle in the box's units" do
      tree = fn gradient, box_attrs ->
        svg([defs([gradient]), bar(Map.put(box_attrs, :fill, "url(#g)"))])
      end

      user = %{gradient_units: "userSpaceOnUse", x1: 20, y1: 0, x2: 220, y2: 0}
      assert_geometry(geometry(tree.(linear("g", user), %{})), [0.0, -0.6, 1.0, -0.6])

      square = %{x: 20, y: 30, width: 100, height: 100}
      user_radial = %{gradientUnits: "userSpaceOnUse", cx: 70, cy: 80, r: 25}
      assert_geometry(geometry(tree.(radial("g", user_radial), square)), [0.5, 0.5, 0.25])

      # On a bar that is not square the circle is an ellipse in its units: the fallback.
      assert [] == paints(records(tree.(radial("g", user_radial), %{})))
    end

    test "a gradientTransform: any for a linear gradient, a similarity for a radial one" do
      tree = fn gradient -> svg([defs([gradient]), bar(%{fill: "url(#g)"})]) end

      assert_geometry(
        geometry(tree.(linear("g", %{gradient_transform: "rotate(90)"}))),
        [0.0, 0.0, 0.0, 1.0]
      )

      assert_geometry(
        geometry(tree.(linear("g", %{gradient_transform: "skewX(45)"}))),
        [0.0, 0.0, 0.5, -0.5]
      )

      moved = radial("g", %{gradientTransform: "translate(0.1, 0) scale(0.8)"})
      assert_geometry(geometry(tree.(moved)), [0.5, 0.4, 0.4])

      for t <- ["scale(1, 2)", "skewX(20)"],
          do: assert(paints(records(tree.(radial("g", %{gradient_transform: t})))) == [])
    end

    test "stops: offsets as numbers or percentages, clamped and ordered; colors inline" do
      stops = [
        Element.stop(%{offset: "-10%", style: "stop-color: #ff0000; stop-opacity: 0.5"}),
        Element.stop(%{offset: "60%", stop_color: "#00ff00"}),
        Element.stop(%{offset: 0.4, "stop-color": "blue"}),
        Element.stop(%{offset: "2"})
      ]

      tree = svg([defs([linear("g", %{}, stops)]), bar(%{fill: "url(#g)"})])
      assert [{:paint, 0, %{stops: got}}] = paints(records(tree))

      assert [
               {+0.0, {255, 0, 0, 128}},
               {0.6, {0, 255, 0, 255}},
               {0.6, {0, 0, 255, 255}},
               {1.0, {0, 0, 0, 255}}
             ] = Enum.map(got, fn {at, c} -> {Float.round(at, 5), c} end)
    end
  end

  describe "a paint's opacities and a group's paint" do
    test "fill-opacity and the element's opacity are folded into the stops and the hatch" do
      tree =
        svg([defs([linear("g", %{})]), bar(%{fill: "url(#g)", fill_opacity: 0.5, opacity: 0.5})])

      [{:paint, 0, %{stops: stops}}] = paints(records(tree))
      assert Enum.map(stops, fn {_, {_, _, _, a}} -> a end) == [64, 64, 64]

      hatched = Element.from_ir(library(hatch(:lines, "#ffffff")))
      [definitions, rect] = hatched.children
      faded = %{hatched | children: [definitions, Element.attrs(rect, opacity: 0.5)]}

      assert [{:paint, 0, %{color: {31, 119, 180, 128}, background: {255, 255, 255, 128}}}] =
               paints(records(faded))
    end

    test "a group's paint is each child's, over its own box; the group writes no field" do
      children = [bar(%{}), Element.rect(%{x: 0, y: 0, width: 10, height: 10})]

      for {gradient, count} <- [
            {linear("g", %{}), 1},
            {linear("g", %{gradient_units: "userSpaceOnUse", x1: 0, y1: 0, x2: 100, y2: 0}), 2}
          ] do
        stream = records(svg([defs([gradient]), group(%{fill: "url(#g)"}, children)]))
        assert length(paints(stream)) == count

        assert [
                 :save,
                 {:style, %{fill_paint: 0}},
                 {:rects, _},
                 {:box, {20.0, 30.0, 200.0, 50.0}},
                 :fill,
                 :restore,
                 :save,
                 {:style, %{fill_paint: last}},
                 {:rects, _},
                 {:box, {+0.0, +0.0, 10.0, 10.0}},
                 :fill,
                 :restore
               ] = drawn(stream)

        assert last == count - 1
      end
    end

    test "a line's fill paint is not drawn, so it is no paint of the stream" do
      line = Element.line(%{x1: 0, y1: 0, x2: 10, y2: 10, fill: "url(#g)", stroke: "#000"})

      assert [:save, {:style, %{fill: nil} = style}, _path, :stroke, :restore] =
               records(svg([defs([linear("g", %{})]), line]))

      refute Map.has_key?(style, :fill_paint)
    end
  end

  describe "what the records cannot say is painted as SVG paints an unresolvable reference" do
    test "the fallback color, or nothing, never black" do
      assert [:save, {:style, %{fill: {255, 0, 0, 255}}}, {:rects, _}, :fill, :restore] =
               records(svg([bar(%{fill: "url(#missing) #ff0000"})]))

      for fill <- ["url(#missing)", "url(#missing) none"],
          do: assert([{:rects, _}] = records(svg([bar(%{fill: fill})])))

      inherited = svg([group(%{fill: "#00ff00"}, [bar(%{fill: "url(#missing)"})])])

      assert [:save, {:style, %{fill: {0, 255, 0, 255}}}, {:rects, _}, :restore] =
               records(inherited)
    end

    test "each definition the records cannot hold paints the fallback" do
      cannot = [
        linear("g", %{spread_method: "reflect"}),
        linear("g", %{spread_method: "repeat"}),
        linear("g", %{href: "#other"}),
        linear("g", %{gradient_units: "userSpaceOnUse", x1: "10%"}),
        radial("g", %{fx: 0.2}),
        radial("g", %{fr: 0.1}),
        %{Element.new(:pattern, %{id: "g", width: 8, height: 8}) | children: []},
        %{
          Element.new(:pattern, %{id: "g", pattern_units: "userSpaceOnUse", width: 8, height: 6})
          | children: [Element.circle(%{cx: 4, cy: 4, r: 2, fill: "#000"})]
        },
        Element.rect(%{id: "g"})
      ]

      for definition <- cannot do
        tree = svg([defs([definition]), bar(%{fill: "url(#g) #0000ff"})])

        assert [:save, {:style, %{fill: {0, 0, 255, 255}}}, {:rects, _}, :fill, :restore] =
                 records(tree),
               inspect(definition)
      end
    end

    test "no stop paints nothing; one stop, a line without length or a zero radius one color" do
      tree = fn gradient -> svg([defs([gradient]), bar(%{fill: "url(#g)"})]) end
      assert [{:rects, _}] = records(tree.(linear("g", %{}, [])))

      one = linear("g", %{}, stops([{0.3, "#ff0000", 0.5}]))
      assert [:save, {:style, %{fill: {255, 0, 0, 128}}} | _] = records(tree.(one))

      for gradient <- [linear("g", %{x2: 0}), radial("g", %{r: 0})] do
        assert [:save, {:style, %{fill: {31, 119, 180, 255}}}, {:rects, _}, :fill, :restore] =
                 records(tree.(gradient))
      end
    end
  end

  # -- the SVG-element stream draws as the scene stream draws ---------------------------------

  # rendering-binary-svg-elements
  @tag verifies: ["spec/10-rendering.md#rendering-binary-svg-elements"]
  test "the SVG-element stream of every node type, state key, clip, effect and paint draws as the scene stream draws, alphas compared as products, and a reflected gradient paints its fallback" do
    for scene <- scenes() do
      tree = with_defs(scene)
      want = replay(records(tree))
      got = replay(records(Element.from_ir(tree)))

      assert want != [] or text?(scene), inspect(scene)
      assert close?(got, want), "#{inspect(scene)}\n#{inspect(got)}\n#{inspect(want)}"
    end

    # An inexpressible reference paints its fallback, never black.
    reflected = linear("g", %{spread_method: "reflect"})
    fallback = svg([defs([reflected]), bar(%{fill: "url(#g) #0000ff"})])
    assert close?(replay(records(fallback)), replay(records(svg([bar(%{fill: "#0000ff"})]))))
    assert [%{paint: {+0.0, +0.0, 1.0, 1.0}}] = replay(records(fallback))
  end

  # Every node type the binary stream draws, with each state key on it, on a group above
  # it, and under two translucent layers; a transform, a clip of each keep, an effect of
  # each kind, and a paint of each kind on the leaf and on the group.
  defp scenes do
    linear = %IRPaint{
      id: "lin",
      type: :linear,
      geometry: %{x1: 0, y1: 0, x2: 1, y2: 0.5},
      stops: @stops
    }

    radial = %IRPaint{
      id: "rad",
      type: :radial,
      geometry: %{cx: 0.5, cy: 0.5, r: 0.5},
      stops: @stops
    }

    variants = [
      %{},
      %{fill: "#ff0000"},
      %{stroke: "#00ff00", stroke_width: 3},
      %{stroke_linecap: :round, stroke_linejoin: :bevel},
      %{stroke_dasharray: [4, 2], stroke_dashoffset: 1.5},
      %{opacity: 0.5},
      %{fill_opacity: 0.25, stroke_opacity: 0.75},
      %{vector_effect: :non_scaling_stroke, stroke_width: 2},
      %{blend: :multiply},
      %{blend: :color_dodge, opacity: 0.4},
      %{effect: :shadow, effect_radius: 4},
      %{effect: :shadow, effect_radius: 2, effect_offset: [1, 2], effect_color: "#ff000080"},
      %{effect: :blur, effect_radius: 2},
      %{fill: linear, stroke: radial},
      %{fill: hatch(:lines), stroke_width: 2},
      %{fill: hatch(:crosshatch, "#ffffff"), opacity: 0.5},
      %{fill: hatch(:dots, "#ffeeaa"), fill_opacity: 0.5}
    ]

    base = %{fill: "#336699", stroke: "#cc0000"}

    layered =
      for leaf <- leaves(), variant <- variants, form <- [:leaf, :group, :translucent] do
        case form do
          :leaf ->
            %{leaf | style: Map.merge(base, variant)}

          :group ->
            IR.Element.group([leaf], style: Map.merge(base, variant))

          :translucent ->
            inner = %{leaf | style: Map.merge(variant, %{opacity: 0.5})}
            IR.Element.group([inner], style: Map.merge(base, %{opacity: 0.5}))
        end
      end

    layered ++ moved_and_clipped(base)
  end

  defp text?(%IR.Element{type: :text}), do: true
  defp text?(%IR.Element{children: [child]}), do: text?(child)
  defp text?(_node), do: false

  defp leaves do
    path =
      Path.from_commands([
        {:M, 1, 2},
        {:L, 30, 4.5},
        {:C, 30, 10, 20, 20, 10, 20},
        {:Q, 5, 20, 1, 10},
        {:A, 4, 4, 0, 0, 1, 1, 2},
        :Z
      ])

    [
      IR.Element.rect(10, 10, 40, 20),
      IR.Element.circle(30, 20, 9),
      IR.Element.ellipse(30, 20, 12, 6),
      IR.Element.line(0, 0, 40, 30),
      IR.Element.polyline([{0, 0}, {10, 5}, {20, 0}]),
      IR.Element.polygon([{0, 0}, {10, 5}, {20, 0}]),
      IR.Element.path(path),
      IR.Element.text("A", 1, 1)
    ]
  end

  defp moved_and_clipped(base) do
    moved = Transform.translate(5, 5) |> Transform.rotate(30) |> Transform.scale(2)
    rect = IR.Element.rect(10, 10, 40, 20, base)
    circle = IR.Element.circle(30, 20, 9)
    turned = Path.from_commands([{:M, 0, 0}, {:L, 40, 0}, {:L, 20, 30}, :Z])

    [
      %{rect | transform: moved},
      %{rect | transform: Transform.translate(3, 4)},
      %{rect | transform: Transform.translate(3, 4) |> Transform.scale(2, 3)},
      IR.Element.group([rect], transform: moved, style: %{opacity: 0.5}),
      IR.Element.clip(rect, circle, :inside),
      IR.Element.clip(rect, circle, :outside),
      IR.Element.clip(%{rect | transform: moved}, IR.Element.path(turned), :inside),
      IR.Element.clip(IR.Element.group([rect], style: %{stroke_width: 4}), circle, :outside),
      IR.Element.group([IR.Element.clip(rect, IR.Element.rect(0, 0, 20, 20), :inside), rect])
    ]
  end

  # A scene with the definitions its paints and effects refer to, as a frame declares them.
  defp with_defs(scene) do
    styles = styles_of(scene)

    paints =
      styles
      |> Enum.flat_map(&[&1[:fill], &1[:stroke]])
      |> Enum.filter(&is_struct(&1, IRPaint))
      |> Enum.uniq_by(& &1.id)
      |> Enum.map(&IRPaint.definition/1)

    filters = for style <- styles, style[:effect] in [:shadow, :blur], do: filter_for(style)
    IR.Element.root(240, 110, children: [IR.Element.defs(paints ++ Enum.uniq(filters)), scene])
  end

  defp styles_of(%IR.Element{style: style, children: children, clip: clip}) do
    clipped = if clip, do: styles_of(clip.shape), else: []
    [style | clipped] ++ Enum.flat_map(children, &styles_of/1)
  end

  defp filter_for(%{effect: :shadow} = style) do
    r = style[:effect_radius] || 3
    [dx, dy] = style[:effect_offset] || [r / 2, r / 2]
    id = Macaw.Draw.Render.SVG.effect_id(:shadow, r, style[:effect_offset], style[:effect_color])
    IR.Element.filter(id, [IR.Element.drop_shadow(dx, dy, r, style[:effect_color])])
  end

  defp filter_for(%{effect: :blur} = style) do
    r = style[:effect_radius] || 3
    id = Macaw.Draw.Render.SVG.effect_id(:blur, r, nil, nil)
    IR.Element.filter(id, [IR.Element.gaussian_blur(r)])
  end

  # -- the replay ----------------------------------------------------------------------------

  @identity {1.0, 0.0, 0.0, 1.0, 0.0, 0.0}

  @initial %{
    fill: {0, 0, 0, 255},
    stroke: {0, 0, 0, 255},
    width: 1.0,
    non_scaling: false,
    alpha: 1.0,
    fill_alpha: 1.0,
    stroke_alpha: 1.0,
    cap: :butt,
    join: :miter,
    dash: [],
    dash_offset: 0.0,
    effect: nil,
    blend: nil,
    matrix: @identity,
    clips: []
  }

  # What a stream draws, one map per `fill` and `stroke`: its geometry under its matrix and
  # clips, its paint with every alpha that composites it multiplied in (the color's, the
  # paint state's and the global alpha), a stroke's line, its effect and its blend. Two
  # streams that replay alike draw alike, whatever records they spell it with.
  defp replay(records) do
    paints = for {:paint, index, paint} <- records, into: %{}, do: {index, paint}

    {_canvas, draws} =
      Enum.reduce(records, {%{state: @initial, stack: [], path: nil, box: nil}, []}, fn
        record, {canvas, draws} -> step(record, canvas, draws, paints)
      end)

    Enum.reverse(draws)
  end

  defp step(:save, c, draws, _paints), do: {%{c | stack: [c.state | c.stack]}, draws}

  defp step(:restore, %{stack: [state | stack]} = c, draws, _paints),
    do: {%{c | state: state, stack: stack}, draws}

  defp step(op, c, draws, paints) when op in [:fill, :stroke],
    do: {c, [drawing(op, c, paints) | draws]}

  defp step({:box, box}, c, draws, _paints), do: {%{c | box: box}, draws}

  defp step({kind, _} = shape, c, draws, _paints) when kind in [:path, :circles, :rects],
    do: {%{c | path: shape, box: nil}, draws}

  defp step(record, %{state: s} = c, draws, _paints),
    do: {%{c | state: state(record, s, c)}, draws}

  defp state({:style, style}, s, _c) do
    s
    |> put(:fill, style.fill)
    |> put(:stroke, style.stroke)
    |> put(:width, style.stroke_width)
    |> put(:alpha, style.opacity)
    |> put(:fill, style[:fill_paint] && {:paint, style.fill_paint})
    |> put(:stroke, style[:stroke_paint] && {:paint, style.stroke_paint})
    |> put(:non_scaling, style[:non_scaling])
  end

  defp state({:paint_state, ps}, s, _c) do
    s
    |> put(:fill_alpha, ps.fill_alpha)
    |> put(:stroke_alpha, ps.stroke_alpha)
    |> put(:cap, ps.cap)
    |> put(:join, ps.join)
    |> put(:dash, ps.dash)
    |> put(:dash_offset, ps.dash_offset)
  end

  defp state({:transform, op}, s, _c),
    do: %{s | matrix: Transform.multiply(s.matrix, matrix(op))}

  defp state({:effect, _, _} = effect, s, _c), do: %{s | effect: effect}
  defp state({:effect, _, _, _, _} = effect, s, _c), do: %{s | effect: effect}
  defp state({:blend, word}, s, _c), do: %{s | blend: word}
  defp state({:clip, keep}, s, c), do: %{s | clips: s.clips ++ [{keep, c.path, s.matrix}]}
  defp state(_version_or_paint, s, _c), do: s

  defp put(s, _key, nil), do: s
  defp put(s, key, value), do: Map.put(s, key, value)

  defp matrix({:translate, e, f}), do: {1.0, 0.0, 0.0, 1.0, e, f}
  defp matrix({:translate_scale, e, f, a, d}), do: {a, 0.0, 0.0, d, e, f}
  defp matrix({:matrix, a, b, c, d, e, f}), do: {a, b, c, d, e, f}

  defp drawing(op, %{state: s} = c, paints) do
    {color, alpha} = if op == :fill, do: {s.fill, s.fill_alpha}, else: {s.stroke, s.stroke_alpha}

    line =
      if op == :stroke, do: Map.take(s, [:width, :non_scaling, :cap, :join, :dash, :dash_offset])

    %{
      op: op,
      geometry: c.path,
      paint: paint(color, alpha * s.alpha, paints),
      box: if(match?({:paint, _}, color), do: c.box),
      line: line,
      matrix: s.matrix,
      clips: s.clips,
      effect: s.effect,
      blend: s.blend
    }
  end

  defp paint({:paint, index}, alpha, paints) do
    case Map.fetch!(paints, index) do
      %{type: :hatch} = hatch ->
        %{hatch | color: color(hatch.color, alpha), background: color(hatch.background, alpha)}

      gradient ->
        %{gradient | stops: for({at, rgba} <- gradient.stops, do: {at, color(rgba, alpha)})}
    end
  end

  defp paint(rgba, alpha, _paints), do: color(rgba, alpha)

  defp color({r, g, b, a}, alpha), do: {r / 255, g / 255, b / 255, a / 255 * alpha}

  # Equal within what the two spellings round: a color byte, a percentage offset, a
  # coordinate written to four places.
  defp close?(a, b) when is_number(a) and is_number(b), do: abs(a - b) <= 0.006 + 1.0e-5 * abs(b)

  defp close?(a, b) when is_list(a) and is_list(b),
    do: length(a) == length(b) and Enum.all?(Enum.zip(a, b), fn {x, y} -> close?(x, y) end)

  defp close?(a, b) when is_tuple(a) and is_tuple(b),
    do: close?(Tuple.to_list(a), Tuple.to_list(b))

  defp close?(%{} = a, %{} = b),
    do: Map.keys(a) == Map.keys(b) and Enum.all?(a, fn {k, v} -> close?(v, Map.fetch!(b, k)) end)

  defp close?(a, b), do: a == b
end
