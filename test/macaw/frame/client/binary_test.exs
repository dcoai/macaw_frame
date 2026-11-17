defmodule Macaw.Frame.Client.BinaryTest do
  # The binary canvas (spec/10 §4.2–§4.8), from visualize's canvas_binary_test.exs,
  # canvas_scope_test.exs, dash_offset_test.exs, clip_blend_test.exs and
  # style_key_conformance_test.exs: the stream, its records, versions, path forms, what it
  # does not carry and the reference decoder, replayed on Macaw.Frame.Test.CanvasReplay.
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Macaw.Draw.IR.{Element, Path, Transform}
  alias Macaw.Draw.IR.Paint, as: IRPaint
  alias Macaw.Draw.Render.Binary
  alias Macaw.Draw.Render.Binary.Decoder
  alias Macaw.Frame.Test.{CanvasReplay, Generators}

  @decoder_js "priv/static/macaw_frame/decoder.js"

  defp bytes(node, opts \\ []) do
    {:ok, bytes} = Binary.encode(node, opts)
    bytes
  end

  defp records(node, opts \\ []) do
    {:ok, records} = Decoder.decode(bytes(node, opts))
    records
  end

  @linear %IRPaint{
    id: "l",
    type: :linear,
    geometry: %{x1: 0, y1: 0, x2: 1, y2: 0},
    stops: [{0, "#000", 1}, {1, "#fff", 1}]
  }

  # rendering-binary-opcodes
  @tag verifies: ["spec/10-rendering.md#rendering-binary-opcodes"]
  test "rendering-binary-opcodes", do: rendering_binary_opcodes()

  defp rendering_binary_opcodes do
    table = Binary.opcodes()
    bytes = Enum.map(table, & &1.byte)
    assert length(bytes) == 24 and Enum.uniq(bytes) == bytes
    assert Enum.uniq(Enum.map(table, & &1.name)) == Enum.map(table, & &1.name)

    # The reference decoder has a case for every byte: none is an unknown opcode.
    for byte <- bytes do
      refute match?({:error, {:opcode, ^byte, 0}}, Decoder.decode(<<byte>>)), "#{byte}"
    end

    # Every other byte is refused as an unknown opcode.
    for byte <- 0..255,
        byte not in bytes,
        do: assert(Decoder.decode(<<byte>>) == {:error, {:opcode, byte, 0}})

    # The hook's decoder has a case for every byte of the stream; 0x60 and 0x61 are the
    # incremental hook's, which reads their headers.
    js = File.read!(@decoder_js)
    incremental = File.read!("priv/static/macaw_frame/incremental.js")

    for %{byte: byte} <- table do
      hex = "0x" <> String.pad_leading(Integer.to_string(byte, 16), 2, "0")

      assert js =~ "case #{hex}:" or (byte in [0x60, 0x61] and incremental =~ hex),
             "decoder.js has no case for #{hex}"
    end
  end

  # rendering-binary-versions
  @tag verifies: ["spec/10-rendering.md#rendering-binary-versions"]
  test "rendering-binary-versions", do: rendering_binary_versions()

  defp rendering_binary_versions do
    plain = Element.group([Element.rect(0, 0, 4, 4, %{fill: "#f00", stroke_width: 2})])
    stream = bytes(plain)
    assert :binary.first(stream) != 0x00
    refute Enum.any?(records(plain), &match?({:version, _}, &1))

    # Byte-equal to its version 1 form, written by hand from §4.3.
    assert stream ==
             <<0x30, 0x30, 0x10, 0x05, 255, 0, 0, 255, 2.0::little-float-32, 0x04, 1::little-32,
               0.0::little-float-64, 0.0::little-float-64, 4.0::little-float-64,
               4.0::little-float-64, 0x40, 0x31, 0x31>>

    cases = [
      {%{fill: @linear}, 2},
      {%{effect: :blur}, 2},
      {%{fill: "#f00", fill_opacity: 0.5}, 3},
      {%{blend: :multiply}, 4},
      {%{stroke: "#000", stroke_dasharray: "2 2"}, 3},
      {%{stroke: "#000", stroke_dasharray: "2 2", stroke_dashoffset: 1}, 5}
    ]

    for {style, version} <- cases do
      assert <<0x00, ^version, _::binary>> = bytes(Element.rect(0, 0, 4, 4, style))
    end

    clipped = Element.clip(Element.rect(0, 0, 4, 4), Element.circle(0, 0, 1), :inside)
    assert <<0x00, 4, _::binary>> = bytes(clipped)

    # The lowest version that holds them all.
    all = Element.group(for {style, _} <- cases, do: Element.rect(0, 0, 4, 4, style))
    assert <<0x00, 5, _::binary>> = bytes(all)

    # A decoder refuses a version above its own; a version 4 decoder throws at a version
    # 5 stream's version record.
    assert {:error, {:version, 6, 1}} = Decoder.decode(<<0x00, 6>>)
    assert {:error, {:version, 5, 1}} = Decoder.decode(bytes(all), version: 4)

    assert {:ok, _} =
             Decoder.decode(bytes(Element.rect(0, 0, 1, 1, %{blend: :screen})), version: 4)

    # The hook's decoder refuses a version above 5 too.
    assert File.read!(@decoder_js) =~ ~r/const VERSION = 5/
  end

  # rendering-binary-layouts
  @tag verifies: ["spec/10-rendering.md#rendering-binary-layouts"]
  test "rendering-binary-layouts", do: rendering_binary_layouts()

  defp rendering_binary_layouts do
    # Each record's layout and byte count, read off its bytes.
    assert byte_size(bytes(Element.rect(0, 0, 1, 1))) == 1 + 4 + 32
    assert byte_size(bytes(Element.circle(0, 0, 1))) == 1 + 4 + 24

    line = Path.from_commands([{:M, 0, 0}, {:L, 1, 1}, {:L, 2, 0}])
    assert byte_size(bytes(Element.path(line, %{}))) == 5 + 8 * 3
    assert byte_size(bytes(Element.path(line, %{}), precision: :f64)) == 5 + 16 * 3

    run = Path.from_commands([{:M, 0, 0}, {:C, 1, 1, 2, 2, 3, 3}, {:C, 4, 4, 5, 5, 6, 6}])
    assert byte_size(bytes(Element.path(run, %{}))) == 13 + 24 * 2

    mixed =
      Path.from_commands([{:M, 0, 0}, {:Q, 1, 1, 2, 2}, {:H, 3}, :Z, {:A, 1, 1, 0, 0, 1, 4, 4}])

    assert byte_size(bytes(Element.path(mixed, %{}))) == 5 + 9 + 17 + 5 + 1 + 29
    assert byte_size(bytes(Element.path(mixed, %{}), precision: :f64)) == 5 + 17 + 33 + 9 + 1 + 49

    # style: flags then the fields its bits select.
    <<0x30, 0x10, flags, rest::binary>> =
      bytes(
        Element.rect(0, 0, 1, 1, %{
          fill: "#010203",
          stroke: "#040506",
          stroke_width: 2,
          opacity: 0.5
        })
      )

    assert flags == 0x0F

    assert <<1, 2, 3, 255, 4, 5, 6, 255, 2.0::little-float-32, 0.5::little-float-32, 0x04,
             _::binary>> = rest

    # transform kinds.
    t = fn ops -> %{Element.rect(0, 0, 1, 1) | transform: %Transform{operations: ops}} end

    assert <<0x30, 0x20, 0x01, 1.0::little-float-64, 2.0::little-float-64, _::binary>> =
             bytes(t.([{:translate, 1, 2}]))

    assert <<0x30, 0x20, 0x03, _::binary-size(32), 0x04, _::binary>> =
             bytes(t.([{:translate, 1, 2}, {:scale, 2, 2}]))

    assert <<0x30, 0x20, 0xFF, _::binary-size(48), 0x04, _::binary>> = bytes(t.([{:rotate, 30}]))

    # paint, box, effect, paint state, clip, blend, motion.
    assert [
             {:version, 2},
             {:paint, 0, %{type: :linear, geometry: [+0.0, +0.0, 1.0, +0.0]}},
             :save,
             {:style, %{fill_paint: 0}},
             {:rects, _},
             {:box, {+0.0, +0.0, 4.0, 2.0}},
             :fill,
             :restore
           ] =
             records(Element.rect(0, 0, 4, 2, %{fill: @linear}))

    shadow = records(Element.rect(0, 0, 1, 1, %{effect: :shadow, effect_radius: 4}))
    assert {:effect, :shadow, 4.0, {2.0, 2.0}, {0, 0, 0, 89}} in shadow

    spanned = Element.put_attr(Element.rect(0, 0, 1, 1), "data-mw-id", "a")
    assert [{:version, 2}, {:motion, json}, {:rects, _}, :motion_end] = records(spanned)
    assert JSON.decode!(json) == ["a", [0, 0, 1, 1], []]

    # Generated scenes: every record the reference decoder reads back, nothing left over.
    check all(scene <- Generators.scene(), max_runs: 200) do
      for precision <- [:f32, :f64] do
        assert {:ok, _records} = Decoder.decode(bytes(scene, precision: precision))
      end
    end
  end

  # rendering-binary-refusals
  @tag verifies: ["spec/10-rendering.md#rendering-binary-refusals"]
  test "rendering-binary-refusals", do: rendering_binary_refusals()

  defp rendering_binary_refusals do
    assert Decoder.decode(<<0x30, 0x99>>) == {:error, {:opcode, 0x99, 1}}
    assert Decoder.decode(<<0x02, 1::little-32, 0x10>>) == {:error, {:sub_opcode, 0x10, 5}}
    assert Decoder.decode(<<0x20, 0x02>>) == {:error, {:kind, 0x02, 1}}
    assert Decoder.decode(<<0x56, 0x03>>) == {:error, {:value, 0x03, 1}}
    assert Decoder.decode(<<0x57, 0x10>>) == {:error, {:value, 0x10, 1}}
    assert Decoder.decode(<<0x00, 9>>) == {:error, {:version, 9, 1}}

    assert Decoder.decode(<<0x04, 1::little-32, 0.0::little-float-64>>) ==
             {:error, {:truncated, 13}}

    assert Decoder.decode(<<0x53, 10::little-16, "ab">>) == {:error, {:truncated, 5}}
    assert Decoder.decode(<<0x60, 0x01>>) == {:error, {:truncated, 2}}

    # The hook's decoder throws naming the byte and its offset.
    js = File.read!(@decoder_js)
    assert js =~ "throw new Error"
    assert js =~ ~r/offset/
  end

  # rendering-binary-precision-rule
  @tag verifies: ["spec/10-rendering.md#rendering-binary-precision-rule"]
  test "rendering-binary-precision-rule", do: rendering_binary_precision_rule()

  defp rendering_binary_precision_rule do
    f32 = fn v ->
      <<r::little-float-32>> = <<v * 1.0::little-float-32>>
      r
    end

    check all(path <- Generators.path(10), max_runs: 300) do
      %Path{commands: expanded} = Path.expand_smooth(path)

      for precision <- [:f32, :f64] do
        {:ok, stream} = Binary.encode_path(path, precision: precision)
        {:ok, decoded} = Decoder.decode_path(stream)
        round = if precision == :f32, do: f32, else: & &1

        expected =
          for command <- expanded do
            case command do
              {arc, rx, ry, rot, large, sweep, x, y} when arc in [:A, :a] ->
                {arc, round.(rx), round.(ry), round.(rot), large, sweep, round.(x), round.(y)}

              {name, _} = c when name in [:H, :V, :h, :v] ->
                put_elem(c, 1, round.(elem(c, 1)))

              :Z ->
                :Z

              :z ->
                :Z

              c ->
                c
                |> Tuple.to_list()
                |> then(fn [n | args] -> List.to_tuple([n | Enum.map(args, round)]) end)
            end
          end

        assert decoded.commands == expected

        # The form follows the three rules.
        <<opcode, _::binary>> = stream

        form =
          case expanded do
            [{:M, _, _} | rest] ->
              cond do
                Enum.all?(rest, &match?({:L, _, _}, &1)) -> :polyline
                rest != [] and Enum.all?(rest, &match?({:C, _, _, _, _, _, _}, &1)) -> :run
                true -> :stream
              end

            _other ->
              :stream
          end

        assert opcode ==
                 %{
                   {:polyline, :f32} => 0x05,
                   {:polyline, :f64} => 0x01,
                   {:run, :f32} => 0x07,
                   {:run, :f64} => 0x02,
                   {:stream, :f32} => 0x06,
                   {:stream, :f64} => 0x02
                 }[{form, precision}]
      end
    end

    # A value under 16,384 rounds within 0.0005.
    check all(v <- StreamData.float(min: -16_383.0, max: 16_383.0)) do
      assert abs(f32.(v) - v) <= 0.0005
    end
  end

  # rendering-binary-no-text
  @tag verifies: ["spec/10-rendering.md#rendering-binary-no-text"]
  test "rendering-binary-no-text", do: rendering_binary_no_text()

  defp rendering_binary_no_text do
    scene =
      Element.group([
        Element.text("a label", 0, 10, %{fill: "#000"}),
        Element.image("/macaw/proxy/t.png", 0, 0, 4, 4),
        Element.title("t"),
        Element.desc("d"),
        Element.defs([])
      ])

    assert bytes(scene) == <<0x30, 0x31>>

    # The Frame draws those texts in the text layer over the canvas: a line's inline
    # label on a binary canvas.
    layer = %{
      kind: "line",
      data: "s",
      channels: %{"x" => "x", "y" => "y"},
      render: :binary,
      label: %{text: "load", anchor: :right}
    }

    design = Macaw.Frame.Test.A11y.line_design(%{layers: [layer]})
    value = Macaw.Frame.Test.A11y.value(design, %{"s" => Macaw.Frame.Test.A11y.line_rows()})
    assert value.faults == []
    [canvas] = value.drawing.canvases
    assert canvas.target == :binary
    assert Enum.any?(flatten(canvas.scene), &match?(%Element{type: :text}, &1))
    html = Macaw.Frame.Test.A11y.render(value, mode: :live)
    [_, text_layer] = String.split(html, ~s(mw-frame-text"), parts: 2)
    assert text_layer =~ "<text" and text_layer =~ "load"

    # The stream is the drawing's segments, handed to the runtime raw (spec/10 §6).
    {_token, segments} = Macaw.Frame.segments(value)
    stream = for {"c0/" <> _, _token, bytes} <- segments, into: <<>>, do: bytes

    {:ok, records} = Decoder.decode(stream)
    assert Enum.any?(records, &match?({:path, _}, &1))
  end

  # rendering-segments-socketless
  @tag verifies: ["spec/10-rendering.md#rendering-segments-socketless"]
  test "a socketless render carries segments/1's drawing in one hidden stream element for its instance, under its token, a segment's key, token and Base64 bytes per entry in drawing order; a live, neutral or print render carries none" do
    layer = %{kind: "line", data: "s", channels: %{"x" => "x", "y" => "y"}, render: :binary}
    design = Macaw.Frame.Test.A11y.line_design(%{layers: [layer]})
    value = Macaw.Frame.Test.A11y.value(design, %{"s" => Macaw.Frame.Test.A11y.line_rows()})
    {token, segments} = Macaw.Frame.segments(value)
    assert [_ | _] = segments
    instance = value.context.instance

    html = Macaw.Frame.Test.A11y.render(value, mode: :socketless)
    tree = LazyHTML.from_fragment(html)
    [stream] = tree |> LazyHTML.query(~s(div[data-mw-stream="#{instance}"])) |> Enum.to_list()
    assert LazyHTML.attribute(stream, "data-mw-token") == [token]
    assert LazyHTML.attribute(stream, "hidden") == [""]

    carried =
      for entry <- stream |> LazyHTML.query("i") |> Enum.to_list() do
        [k] = LazyHTML.attribute(entry, "data-k")
        [t] = LazyHTML.attribute(entry, "data-t")
        [c] = LazyHTML.attribute(entry, "data-c")
        {k, t, Base.decode64!(c)}
      end

    assert carried == Enum.map(segments, fn {k, t, b} -> {k, t, IO.iodata_to_binary(b)} end)

    for mode <- [:live, :neutral, :print] do
      refute Macaw.Frame.Test.A11y.render(value, mode: mode) =~ ~s(data-mw-stream="#{instance}")
    end
  end

  defp flatten(%Element{children: children} = node),
    do: [node | Enum.flat_map(children, &flatten/1)]

  # rendering-binary-roundtrip
  @tag verifies: ["spec/10-rendering.md#rendering-binary-roundtrip"]
  test "rendering-binary-roundtrip", do: rendering_binary_roundtrip()

  defp rendering_binary_roundtrip do
    check all(scene <- Generators.scene(), max_runs: 200) do
      stream = bytes(scene)
      {:ok, records} = Decoder.decode(stream)

      # Each drawn leaf writes its draws; the replay reads them as the canvas commands do.
      assert CanvasReplay.records(records) |> length() ==
               CanvasReplay.draws(:canvas, scene) |> CanvasReplay.geometric() |> length()

      # Cut at any byte: a prefix of the records, or truncated at that offset.
      for n <- 0..(byte_size(stream) - 1)//1 do
        case Decoder.decode(binary_part(stream, 0, n)) do
          {:ok, prefix} -> assert List.starts_with?(records, prefix)
          {:error, refusal} -> assert refusal == {:truncated, n}
        end
      end
    end

    # Every paint, clip, blend and span round-trips.
    scene =
      Element.group([
        Element.rect(0, 0, 4, 4, %{fill: @linear, blend: :screen}),
        Element.clip(
          Element.circle(1, 1, 1, %{stroke: "#000"}),
          Element.rect(0, 0, 2, 2),
          :outside
        ),
        Element.put_attr(Element.rect(0, 0, 1, 1), "data-mw-id", "x")
      ])

    records = records(scene)
    assert {:blend, "screen"} in records and {:clip, :outside} in records
    assert Enum.any?(records, &match?({:paint, 0, %{type: :linear}}, &1))
    assert Enum.any?(records, &match?({:motion, _}, &1)) and :motion_end in records
  end

  # The state keys a sibling can set: every key the binary stream draws.
  @state_keys [
    fill: "#f00",
    stroke: "#00f",
    stroke_width: 3,
    opacity: 0.5,
    fill_opacity: 0.5,
    stroke_opacity: 0.5,
    stroke_linecap: :round,
    stroke_linejoin: :bevel,
    stroke_dasharray: "3 1",
    stroke_dashoffset: 2,
    blend: :multiply,
    effect: :blur
  ]

  # rendering-binary-siblings
  @tag verifies: ["spec/10-rendering.md#rendering-binary-siblings"]
  test "rendering-binary-siblings", do: rendering_binary_siblings()

  defp rendering_binary_siblings do
    second = Element.rect(5, 5, 2, 2, %{stroke: "#000"})

    parents = [
      root: & &1,
      bare: &Element.group(&1),
      styled: &Element.group(&1, style: %{fill: "#0f0", stroke_width: 4, opacity: 0.8})
    ]

    for {key, value} <- @state_keys, {name, parent} <- parents, target <- [:canvas, :binary] do
      first = Element.rect(0, 0, 2, 2, %{key => value, stroke: "#000"})
      together = CanvasReplay.draws(target, wrap(parent.([first, second])))
      alone = CanvasReplay.draws(target, wrap(parent.([second])))

      assert Enum.take(together, -length(alone)) == alone,
             "#{key} at #{name} on #{target}: #{inspect(together)} vs #{inspect(alone)}"
    end
  end

  defp wrap(nodes) when is_list(nodes), do: Element.group(nodes)
  defp wrap(node), do: node

  # Every part of the frame document's style grammar (Macaw.Frame.Style.Parts, and a
  # style's opacity, blend and class) and how it reaches the binary stream (§4.4's table).
  @rows %{
    fill: :drawn,
    stroke: :drawn,
    effect: :drawn,
    marker: :geometry,
    curve: :geometry,
    transition: :span,
    animation: :span,
    enter: :span,
    exit: :span,
    font: :not_drawn,
    text: :not_drawn,
    opacity: :drawn,
    blend: :drawn,
    class: :not_drawn
  }

  # rendering-binary-style-keys
  @tag verifies: ["spec/10-rendering.md#rendering-binary-style-keys"]
  test "rendering-binary-style-keys", do: rendering_binary_style_keys()

  defp rendering_binary_style_keys do
    grammar = Macaw.Frame.Style.Parts.parts() ++ [:opacity, :blend, :class]
    assert Enum.sort(Map.keys(@rows)) == Enum.sort(Enum.uniq(grammar))

    base = Element.rect(0, 0, 4, 4, %{fill: "#888", stroke: "#000"})
    plain = bytes(base)

    # A key drawn changes the stream and draws as the canvas commands draw it.
    for {key, value} <- @state_keys do
      node = Element.rect(0, 0, 4, 4, Map.put(%{fill: "#888", stroke: "#000"}, key, value))
      refute bytes(node) == plain, "#{key}"

      assert CanvasReplay.draws(:binary, node) ==
               CanvasReplay.geometric(CanvasReplay.draws(:canvas, node)),
             "#{key}"
    end

    # A width that does not scale is bit 4 with the width.
    wide = %{base | style: Map.put(base.style, :stroke_width, 2)}
    lean = %{wide | style: Map.put(wide.style, :vector_effect, :non_scaling_stroke)}
    assert [{:style, %{non_scaling: true}} | _] = Enum.drop(records(lean), 1)
    refute Enum.any?(records(wide), &match?({:style, %{non_scaling: true}}, &1))

    # A key marked not drawn leaves the stream unchanged.
    for {key, value} <- [
          font_size: 20,
          font_family: "serif",
          font_weight: 700,
          class: "mark",
          text_anchor: :middle
        ] do
      assert bytes(%{base | style: Map.put(base.style, key, value)}) == plain, "#{key}"
    end
  end

  # rendering-binary-svg-elements
  @tag verifies: ["spec/10-rendering.md#rendering-binary-svg-elements"]
  test "rendering-binary-svg-elements", do: rendering_binary_svg_elements()

  # The SVG-element stream (Macaw.Draw.Render.Binary.SVG) of the markup a scene renders
  # as draws as the scene stream draws, a draw's alpha read as the product of the
  # context's and its color's, since the SVG-element encoder folds an element's opacity
  # into its colors; Macaw.Draw.Render.BinarySVGTest walks every reference kind.
  defp rendering_binary_svg_elements do
    # An effect is a filter definition the markup refers to; BinarySVGTest draws it with
    # the definitions a page writes.
    for {key, value} <- @state_keys,
        key != :effect,
        node <- [
          Element.rect(0, 0, 4, 4, %{fill: "#888", stroke: "#000"}),
          Element.circle(2, 2, 2, %{fill: "#888", stroke: "#000"}),
          Element.path(Path.from_commands([{:M, 0, 0}, {:L, 4, 4}]), %{
            fill: :none,
            stroke: "#000"
          })
        ],
        form <- [:leaf, :group] do
      styled = %{node | style: Map.put(node.style, key, value)}

      scene =
        if form == :leaf,
          do: Element.group([styled]),
          else: Element.group([node], style: %{key => value})

      want = scene |> bytes() |> CanvasReplay.stream() |> Enum.map(&product/1)

      got =
        scene
        |> Macaw.Draw.SVG.Element.from_ir()
        |> bytes()
        |> CanvasReplay.stream()
        |> Enum.map(&product/1)

      assert close?(got, want), "#{key} #{form}: #{inspect(got)} vs #{inspect(want)}"
    end

    # An inexpressible reference paints its fallback, never black.
    fallback =
      Macaw.Draw.SVG.Element.from_ir(Element.rect(0, 0, 4, 4, %{fill: "url(#nowhere) #0000ff"}))

    assert [%{paint: {0, 0, 255}}] =
             fallback |> bytes() |> CanvasReplay.stream() |> Enum.map(&product/1)
  end

  defp product(%{paint: {r, g, b, a}, alpha: alpha} = draw),
    do: %{draw | paint: {r, g, b}, alpha: Float.round(alpha * a / 255, 2)}

  defp product(%{alpha: alpha} = draw), do: %{draw | alpha: Float.round(alpha, 2)}

  defp close?(got, want) do
    length(got) == length(want) and
      Enum.all?(Enum.zip(got, want), fn {g, w} ->
        Map.drop(g, [:box, :transform, :clips]) == Map.drop(w, [:box, :transform, :clips])
      end)
  end
end
