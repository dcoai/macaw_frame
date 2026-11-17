defmodule Macaw.Frame.Client.SegmentsTest do
  # Keyed segments (spec/10 §6), from visualize's segments tests: a drawing cut into
  # keyed segments whose texts are the target's output, keys that survive an insertion,
  # a cache that is an economy only, and a move that sends only what it changed.
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Macaw.Draw.IR.Element
  alias Macaw.Draw.Render
  alias Macaw.Draw.Render.Segments
  alias Macaw.Frame.Test.{Generators, Grid}

  # rendering-segments-output
  @tag verifies: ["spec/10-rendering.md#rendering-segments-output"]
  test "rendering-segments-output", do: rendering_segments_output()

  defp rendering_segments_output do
    check all(scene <- Generators.scene(), max_runs: 200) do
      tree = Element.group([scene])

      {svg, _} = Segments.svg(tree, %{})
      {:ok, written} = Render.to_string(tree, :svg, [])
      assert Segments.text(svg, :svg) == written

      {json, _} = Segments.json(tree, %{})
      {:ok, commands} = Render.to_string(tree, :canvas, format: :json)
      assert Segments.text(json, :json) == commands

      {binary, _} = Segments.binary(tree, %{})
      {:ok, stream} = Render.render(tree, :binary, [])
      assert Segments.text(binary, :binary) == stream
      # Markup carries the same pieces in Base64, keys and order kept.
      assert for({k, b} <- binary, do: {k, Base.encode64(b)}) == Segments.base64(binary)

      # The head comes first, and no segment is empty.
      assert Enum.all?(svg ++ json ++ binary, fn {_key, text} -> text != "" end)
      if stream != "" and :binary.first(stream) == 0x00, do: assert([{"head", _} | _] = binary)
    end
  end

  # rendering-segments-keys
  @tag verifies: ["spec/10-rendering.md#rendering-segments-keys"]
  test "rendering-segments-keys", do: rendering_segments_keys()

  defp rendering_segments_keys do
    a = Element.rect(0, 0, 1, 1, %{fill: "#f00"})
    b = Element.rect(2, 0, 1, 1, %{fill: "#0f0"})
    named = Element.put_attr(Element.circle(5, 5, 1), "data-mw-id", "row-7")
    inner = Element.group([b], style: %{stroke: "#000"})
    tree = Element.group([a, named, inner])

    {segments, _} = Segments.svg(tree, %{})
    keys = Enum.map(segments, &elem(&1, 0))

    # An identity keys its node; a group by its path; any other node by its group's path
    # and a hash.
    assert "id:row-7" in keys
    assert "r<" in keys and "r>" in keys and "r/2<" in keys and "r/2>" in keys
    assert Enum.any?(keys, &String.starts_with?(&1, "r~"))
    assert Enum.any?(keys, &String.starts_with?(&1, "r/2~"))

    # Inserting a node before the others keeps their keys.
    {inserted, _} = Segments.svg(Element.group([Element.line(0, 0, 1, 1), a, named, inner]), %{})
    by_text = Map.new(segments, fn {k, t} -> {t, k} end)

    for {key, text} <- inserted,
        Map.has_key?(by_text, text),
        not String.starts_with?(key, "r/") do
      assert by_text[text] == key or String.ends_with?(key, ">") or String.ends_with?(key, "<")
    end

    assert Enum.find(inserted, &(elem(&1, 0) == "id:row-7"))
    hashed = for {"r~" <> _ = key, _} <- segments, do: key
    assert Enum.all?(hashed, fn key -> List.keymember?(inserted, key, 0) end)

    # A repeated key is numbered.
    {twice, _} = Segments.svg(Element.group([a, a, a]), %{})
    leaves = for {"r~" <> _ = key, _} <- twice, do: key
    [first | _] = leaves
    assert leaves == [first, first <> "#2", first <> "#3"]
  end

  # rendering-segments-cache
  @tag verifies: ["spec/10-rendering.md#rendering-segments-cache"]
  test "rendering-segments-cache", do: rendering_segments_cache()

  defp rendering_segments_cache do
    check all(one <- Generators.scene(), two <- Generators.scene(), max_runs: 100) do
      for cut <- [&Segments.svg/2, &Segments.json/2, &Segments.binary/2] do
        {_, cache} = cut.(Element.group([one]), %{})
        {with_cache, _} = cut.(Element.group([two]), cache)
        {without, _} = cut.(Element.group([two]), %{})
        assert with_cache == without
      end
    end

    # A node equal to the last drawing's reuses its text; an unequal one under the same
    # key (an identity) is written again.
    named = fn fill ->
      Element.put_attr(Element.rect(0, 0, 1, 1, %{fill: fill}), "data-mw-id", "x")
    end

    {_, cache} = Segments.svg(Element.group([named.("#f00")]), %{})
    %{entries: %{"id:x" => {_node, _inherited, text}}} = cache
    planted = put_in(cache, [:entries, "id:x"], {named.("#f00"), %{}, "reused"})
    {reused, _} = Segments.svg(Element.group([named.("#f00")]), planted)
    assert {"id:x", "reused"} in reused
    {fresh, _} = Segments.svg(Element.group([named.("#00f")]), planted)
    refute {"id:x", "reused"} in fresh
    refute {"id:x", text} in fresh

    # A cache of another target is not read.
    {json, _} = Segments.json(Element.group([named.("#f00")]), planted)
    refute Enum.any?(json, &(elem(&1, 1) == "reused"))
  end

  # rendering-segments-diff
  @tag verifies: ["spec/10-rendering.md#rendering-segments-diff"]
  test "rendering-segments-diff", do: rendering_segments_diff()

  defp rendering_segments_diff do
    for target <- [:svg, :canvas, :binary] do
      {value, now} = Grid.before(50, 50, render: target)
      declarations = Grid.declarations(value)
      first = Grid.render(value, declarations)
      {moved, markup} = Grid.moved(value, now, declarations)
      # The binary canvas's segments travel in the cell's stream: its element in the diff
      # and the changed segments' frames (macaw_frame#63).
      {sent, frames} = Grid.live({value, first}, {moved, markup})
      bytes = byte_size(sent) + Enum.sum_by(frames, &byte_size/1)

      assert bytes <= 200_000, "#{target}: #{bytes} bytes"
      # Only the changed segments and parts: a handful, not the 2,500 cells.
      parts = map_size(JSON.decode!(sent)) + length(frames)
      assert parts < 40, "#{target}: #{parts} parts"
    end
  end

  # rendering-segments-raw
  @tag verifies: ["spec/10-rendering.md#rendering-segments-raw"]
  test "rendering-segments-raw", do: rendering_segments_raw()

  defp rendering_segments_raw do
    alias Macaw.Draw.Render.Binary.Decoder
    alias Macaw.Frame.Test.{CanvasReplay, Stream}

    # Every binary canvas's pieces, raw, under its canvas's prefix: concatenated they are
    # the canvas's stream, and the canvas element names the prefix.
    {value, now} = Grid.before(16, 30, render: :binary)
    [canvas] = value.drawing.canvases
    {token, segments} = Macaw.Frame.segments(value)
    assert token == value.token and segments != []
    assert Enum.all?(segments, fn {"c0/" <> _, ^token, bytes} -> is_binary(bytes) end)
    {:ok, stream} = Render.render(canvas.scene, :binary, [])
    assert Stream.from_frames({token, segments}) == %{"c0/" => stream}
    assert Grid.render(value) =~ ~s(data-mw-segments="c0/")

    # An unchanged segment keeps its token; a changed one takes the drawing's.
    moved = Macaw.Frame.Value.delivery(value, "cells", now)
    {moved_token, after_move} = Macaw.Frame.segments(moved)
    assert moved_token != token
    held = Map.new(segments, fn {key, t, bytes} -> {key, {t, bytes}} end)

    {kept, changed} =
      Enum.split_with(after_move, fn {key, _t, bytes} -> match?({_, ^bytes}, held[key]) end)

    assert Enum.all?(kept, fn {key, t, _} -> t == elem(held[key], 0) end)
    assert changed != [] and Enum.all?(changed, fn {_, t, _} -> t == moved_token end)
    assert length(kept) > 10 * length(changed)

    # Raw and Base64 carriers draw byte-identical canvases: the bytes a live frame hands
    # the hook and those decoded from the first render's markup are the same, and the
    # reference decoder's replay of either draws the same.
    for drawing <- [{token, segments}, {moved_token, after_move}] do
      raw = Stream.from_frames(drawing)
      marked = Stream.from_markup(Stream.first(drawing))
      assert raw == marked
      {:ok, records} = Decoder.decode(raw["c0/"])
      {:ok, again} = Decoder.decode(marked["c0/"])
      assert CanvasReplay.records(records) == CanvasReplay.records(again)
      assert CanvasReplay.records(records) != []
    end

    # A value with no drawing answers a drawing of nothing.
    assert Macaw.Frame.segments(%Macaw.Frame.Value{}) == {"none", []}
    assert Macaw.Frame.segments(:no_value) == {"none", []}
  end
end
