defmodule Macaw.Frame.Client.BinaryTest do
  # The Frame's side of the binary canvas (spec/10 §4, §6): the hook's decoder matches
  # macaw_draw's reference decoder, the style grammar reaches the stream through macaw_draw's
  # table, a binary layer's text is the text layer's, and a socketless render carries the
  # drawing's segments. The stream, its records and the reference decoder themselves are
  # macaw_draw's (its spec/10 §4).
  use ExUnit.Case, async: true

  alias Macaw.Draw.IR.Element
  alias Macaw.Draw.Render.Binary
  alias Macaw.Draw.Render.Binary.Decoder

  @decoder_js "priv/static/macaw_frame/decoder.js"

  # rendering-hooks-decoder-parity
  @tag verifies: ["spec/10-rendering.md#rendering-hooks-decoder-parity"]
  test "decoder.js has a case for every byte of opcodes/0, the incremental hook for 0x60 and 0x61; its version is the reference decoder's; it throws naming the offset; a path opening with no move opens at the origin" do
    js = File.read!(@decoder_js)
    incremental = File.read!("priv/static/macaw_frame/incremental.js")

    # A case for every byte of the stream; 0x60 and 0x61 are the incremental hook's, which
    # reads their headers.
    for %{byte: byte} <- Binary.opcodes() do
      hex = "0x" <> String.pad_leading(Integer.to_string(byte, 16), 2, "0")

      assert js =~ "case #{hex}:" or (byte in [0x60, 0x61] and incremental =~ hex),
             "decoder.js has no case for #{hex}"
    end

    # The same highest version: the reference decoder refuses the next one.
    assert js =~ ~r/const VERSION = 5/
    assert {:error, {:version, 6, 1}} = Decoder.decode(<<0x00, 6>>)

    # A throw naming the byte and its offset, where the reference answers a refusal.
    assert js =~ "throw new Error"
    assert js =~ ~r/offset/

    # A path that opens with no move opens at the origin, as the canvas commands' does.
    assert js =~ "ctx.moveTo(0, 0);"
  end

  # Every part of the frame document's style grammar (Macaw.Frame.Style.Parts, and a
  # style's opacity, blend and class) and how it reaches the binary stream (macaw_draw
  # spec/10 §4.4's table).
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

  # rendering-binary-style-grammar
  @tag verifies: ["spec/10-rendering.md#rendering-binary-style-grammar"]
  test "every part of the frame document's style grammar, and a style's opacity, blend and class, has a row in the stream's table; a binary line's inline label is drawn in the text layer and its stream holds the path" do
    grammar = Macaw.Frame.Style.Parts.parts() ++ [:opacity, :blend, :class]
    assert Enum.sort(Map.keys(@rows)) == Enum.sort(Enum.uniq(grammar))

    # The Frame draws a binary layer's texts in the text layer over the canvas: a line's
    # inline label on a binary canvas.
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
end
