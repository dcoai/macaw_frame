defmodule Macaw.Frame.Client.SegmentsTest do
  # How the Frame's render carries keyed segments (spec/10 §6): a move that sends only what
  # it changed, and the segments it hands the runtime raw. Cutting a drawing into keyed
  # segments, their keys and their cache are macaw_draw's (its spec/10 §6).
  use ExUnit.Case, async: true

  alias Macaw.Draw.Render
  alias Macaw.Frame.Test.Grid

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
