defmodule Macaw.Frame.Client.IncrementalTest do
  # The incremental canvas (spec/10 §4.9), from visualize's canvas_incremental tests: the
  # scroll's classes and regions, the 0x60 and 0x61 records, the stale-column scroll, and
  # the Frame's chain of records over a scrolling plot.
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Macaw.Component.Context
  alias Macaw.Data.{Delivery, Schema, Table}
  alias Macaw.Draw.IR.{Element, Path}
  alias Macaw.Draw.Render.Binary.Decoder
  alias Macaw.Draw.Render.Incremental
  alias Macaw.Frame.Render.Strip
  alias Macaw.Frame.Value

  # rendering-incremental-classify
  @tag verifies: ["spec/10-rendering.md#rendering-incremental-classify"]
  test "rendering-incremental-classify", do: rendering_incremental_classify()

  defp rendering_incremental_classify do
    assert Incremental.scroll_mode({0, 0}, {800, 600}) == :none
    assert Incremental.scroll_mode({400, 0}, {800, 600}) == :full_redraw
    assert Incremental.scroll_mode({0, -300}, {800, 600}) == :full_redraw
    assert Incremental.scroll_mode({-20, 0}, {800, 600}) == :scroll_x
    assert Incremental.scroll_mode({0, 20}, {800, 600}) == :scroll_y
    assert Incremental.scroll_mode({5, 5}, {800, 600}) == :scroll_xy
    assert Incremental.exposed_regions({0, 0}, {800, 600}) == []
    assert Incremental.exposed_regions({-20, 0}, {800, 600}) == [{0.0, 0.0, 20.0, 600.0}]
    assert Incremental.exposed_regions({0, -30}, {800, 600}) == [{0.0, 0.0, 800.0, 30.0}]

    assert Incremental.exposed_regions({-20, 30}, {800, 600}) ==
             [{0.0, 0.0, 20.0, 600.0}, {20.0, 570.0, 780.0, 30.0}]

    check all(
            dx <- StreamData.integer(-900..900),
            dy <- StreamData.integer(-700..700),
            w <- StreamData.integer(1..900),
            h <- StreamData.integer(1..700)
          ) do
      mode = Incremental.scroll_mode({dx, dy}, {w, h})

      expected =
        cond do
          dx == 0 and dy == 0 -> :none
          abs(dx) >= 0.5 * w or abs(dy) >= 0.5 * h -> :full_redraw
          dy == 0 -> :scroll_x
          dx == 0 -> :scroll_y
          true -> :scroll_xy
        end

      assert mode == expected
      regions = Incremental.exposed_regions({dx, dy}, {w, h})
      assert length(regions) <= 2
      assert Enum.all?(regions, fn {_x, _y, rw, rh} -> rw > 0 and rh > 0 end)

      # The corner is counted once: the two strips never overlap.
      case regions do
        [{x1, y1, w1, h1}, {x2, y2, w2, h2}] ->
          refute x1 < x2 + w2 and x2 < x1 + w1 and y1 < y2 + h2 and y2 < y1 + h1

        _one_or_none ->
          :ok
      end
    end
  end

  defp strip_scene, do: Element.group([Element.rect(780, 0, 20, 600, %{fill: "#f00"})])

  # rendering-incremental-record
  @tag verifies: ["spec/10-rendering.md#rendering-incremental-record"]
  test "rendering-incremental-record", do: rendering_incremental_record()

  defp rendering_incremental_record do
    {:ok, stream} = Macaw.Draw.Render.Binary.encode(strip_scene(), [])
    region = {780, 0, 20, 600}
    {:ok, record} = Incremental.encode_incremental({20, 0}, {800, 600}, [{region, strip_scene()}])

    <<0x60, 0x01, 20.0::little-float-32, +0.0::little-float-32, +0.0::little-float-32,
      +0.0::little-float-32, 800.0::little-float-32, 600.0::little-float-32, 1,
      780.0::little-float-32, +0.0::little-float-32, 20.0::little-float-32,
      600.0::little-float-32, length::little-32, data::binary>> = record

    assert length == byte_size(stream) and data == stream

    assert {:ok,
            [{:incremental, :scroll_x, 20.0, +0.0, {+0.0, +0.0, 800.0, 600.0}, [{_, records}]}]} =
             Decoder.decode(record)

    assert {:ok, records} == Decoder.decode(stream)

    # A viewport classifies the offset against its own size.
    {:ok, <<0x60, 0x01, _::binary>>} =
      Incremental.encode_incremental({20, 0}, {800, 600}, [], viewport: {40, 20, 700, 500})

    assert Incremental.encode_incremental({0, 0}, {800, 600}, []) == {:error, :zero_offset}

    four = List.duplicate({region, strip_scene()}, 4)
    assert Incremental.encode_incremental({20, 0}, {800, 600}, four) == {:error, {:regions, 4}}

    # The full redraw: the 27-byte header, mode 0, then the whole stream.
    {:ok, full} = Incremental.encode_full_redraw(strip_scene(), {800, 600})
    assert <<0x60, 0x00, _::binary-size(24), 0, ^stream::binary>> = full
    assert {:ok, [{:full_redraw, {+0.0, +0.0, 800.0, 600.0}, ^records}]} = Decoder.decode(full)
  end

  # rendering-incremental-clearing
  @tag verifies: ["spec/10-rendering.md#rendering-incremental-clearing"]
  test "rendering-incremental-clearing", do: rendering_incremental_clearing()

  defp rendering_incremental_clearing do
    region = {700, 0, 100, 600}

    {:ok, record} =
      Incremental.encode_incremental({20, 0}, {800, 600}, [{region, strip_scene()}], clear: true)

    {:ok, plain} = Incremental.encode_incremental({20, 0}, {800, 600}, [{region, strip_scene()}])

    # 0x61 has 0x60's layout.
    <<0x61, rest::binary>> = record
    assert <<0x60, ^rest::binary>> = plain

    assert {:ok, [{:clearing, :scroll_x, 20.0, _, _, [{{700.0, _, 100.0, _}, _}]}]} =
             Decoder.decode(record)

    {:ok, in_place} =
      Incremental.encode_incremental({0, 0}, {800, 600}, [{region, strip_scene()}], clear: true)

    assert <<0x61, 0x00, _::binary>> = in_place
    assert {:ok, [{:clearing, :in_place, _, _, _, _}]} = Decoder.decode(in_place)

    assert Incremental.encode_incremental({500, 0}, {800, 600}, [], clear: true) ==
             {:error, :full_redraw}

    # stale_regions/3 at column 700 of an 800-wide canvas scrolled 20.
    assert Incremental.stale_regions({20, 0}, {800, 600}, 700) ==
             {:clearing, :scroll_x, [{700, 0, 100, 600}]}

    assert Incremental.stale_regions({-20, 0}, {800, 600}, 700) ==
             {:clearing, :scroll_x, [{0.0, 0.0, 20.0, 600.0}, {700, 0, 100, 600}]}

    assert Incremental.stale_regions({0, 0}, {800, 600}, 700) ==
             {:clearing, :in_place, [{700, 0, 100, 600}]}

    assert Incremental.stale_regions({20, 0}, {800, 600}, 0) == :full_redraw

    assert Incremental.stale_regions({20, 0}, {800, 600}, 800) ==
             {:plain, :scroll_x, [{780.0, 0.0, 20.0, 600.0}]}

    assert Incremental.stale_regions({20, 0}, {800, 600}, nil) ==
             {:plain, :scroll_x, [{780.0, 0.0, 20.0, 600.0}]}

    # A version 5 stream (a dash offset) rides in a region whole, and the hook sets
    # lineDashOffset from it.
    dashed =
      Element.line(0, 0, 9, 0, %{stroke: "#000", stroke_dasharray: "2 2", stroke_dashoffset: 1})

    {:ok, five} =
      Incremental.encode_incremental({20, 0}, {800, 600}, [{region, dashed}], clear: true)

    assert {:ok, [{:clearing, _, _, _, _, [{_, [{:version, 5} | _]}]}]} = Decoder.decode(five)
  end

  # -- the Frame's chain --------------------------------------------------------------------

  @now ~U[2026-01-01 00:00:00Z]

  # A line scrolling over a relative window of 90 on a 180-pixel plot: two pixels a row.
  defp scrolling(style \\ %{}) do
    design = %{
      slots: %{"s" => %{fields: ["t", "v"]}},
      frames: %{
        "main" => %{
          kind: "cartesian",
          viewport: %{scale: "x", span: 90},
          scales: %{"x" => %{kind: :linear}, "y" => %{kind: :linear, domain: [0, 100]}}
        }
      },
      layers: [%{kind: "line", data: "s", channels: %{"x" => "t", "y" => "v"}, style: style}]
    }

    schema = Schema.new!(%{"t" => %{type: :number, window: true}, "v" => %{type: :number}})

    {:ok, context} =
      Context.new(
        mode: :live,
        instance: "s",
        size: {240, 140},
        now: @now,
        bindings: %{"s" => %{"t" => "t", "v" => "v"}},
        schemas: %{"s" => schema}
      )

    Macaw.Frame.init(%{"design" => design}, context)
  end

  defp rows(n),
    do:
      Table.new!([
        {"t", :number, Enum.to_list(0..n)},
        {"v", :number, for(i <- 0..n, do: rem(i * 37, 100))}
      ])

  defp tick(value, n), do: Value.delivery(value, "s", Delivery.new!(rows(n)))

  defp canvas(value) do
    [%{target: :incremental} = canvas] = value.drawing.canvases
    canvas
  end

  defp render(value) do
    {:ok, declarations} = Macaw.Component.declarations(Macaw.Frame, value.settings)
    Macaw.Frame.Test.Grid.render(value, declarations)
  end

  # rendering-incremental-chain
  @tag verifies: ["spec/10-rendering.md#rendering-incremental-chain"]
  test "rendering-incremental-chain", do: rendering_incremental_chain()

  defp rendering_incremental_chain do
    first = tick(scrolling(), 100)
    assert [{"0", full}] = canvas(first).stream
    assert {:ok, [{:full_redraw, _, _}]} = Decoder.decode(full)

    # A tick appends one record, and its diff carries that record alone.
    second = tick(first, 101)
    assert [{"0", ^full}, {"1", scroll}] = canvas(second).stream
    assert {:ok, [{kind, :scroll_x, 2.0, _, _, _}]} = Decoder.decode(scroll)
    assert kind in [:incremental, :clearing]

    # The diff carries the record's key and token alone, and its frame the record raw
    # (macaw_frame#63): the full record keeps its token and is not sent again.
    alias Macaw.Frame.Test.Stream
    held = Stream.first(Macaw.Frame.segments(first))
    {entries, frames} = Stream.carry(held, Macaw.Frame.segments(second))
    assert [{"c0/1", token, ^scroll}] = frames
    assert token == second.token
    assert [{"c0/0", _, full64}, {"c0/1", ^token, nil}] = entries
    assert Base.decode64!(full64) == full

    sent =
      Macaw.Frame.Test.Grid.wire(
        render(first) <> Stream.element("i", first.token, held),
        render(second) <> Stream.element("i", second.token, entries)
      )

    refute sent =~ full64

    # After the chain length the list restarts with a full record.
    last = Enum.reduce(102..115, second, &tick(&2, &1))
    assert length(canvas(last).stream) == 16
    restarted = tick(last, 116)
    assert [{seq, record}] = canvas(restarted).stream
    assert seq == "16"
    assert {:ok, [{:full_redraw, _, _}]} = Decoder.decode(record)

    # A hook mounted mid-chain draws from the full record: it replays from the first entry
    # when it has not drawn it.
    js = File.read!("priv/static/macaw_frame/incremental.js")
    assert js =~ "data-seq" or js =~ "dataset.seq"
    assert js =~ "0x60" and js =~ "0x61"
  end

  # rendering-segments-raw
  @tag verifies: ["spec/10-rendering.md#rendering-segments-raw"]
  test "rendering-segments-raw: the incremental canvas's records", do: incremental_raw()

  # The chain's records are raw segments keyed by their sequence under the canvas's
  # prefix, the same bytes whichever the carrier (macaw_frame#63).
  defp incremental_raw do
    alias Macaw.Frame.Test.Stream
    value = Enum.reduce(100..102, scrolling(), &tick(&2, &1))
    {_t, records} = drawing = Macaw.Frame.segments(value)
    assert [{"c0/0", t0, _}, {"c0/1", t1, _}, {"c0/2", t2, _}] = records
    assert t2 == value.token and t0 != t2 and t1 != t2
    assert Enum.map(records, &elem(&1, 2)) == Enum.map(canvas(value).stream, &elem(&1, 1))
    assert Stream.from_frames(drawing) == Stream.from_markup(Stream.first(drawing))
    for {_key, _t, bytes} <- records, do: assert({:ok, [_record]} = Decoder.decode(bytes))
    assert render(value) =~ ~s(data-mw-segments="c0/")
  end

  # rendering-incremental-exact
  @tag verifies: ["spec/10-rendering.md#rendering-incremental-exact"]
  test "rendering-incremental-exact", do: rendering_incremental_exact()

  # The copy of the last frame shifted plus the strips is the full render of the new
  # window: every vertex of the old line, shifted by the offset, that the copy keeps is a
  # vertex of the new line, and every vertex of the new line the copy does not hold is in
  # a strip. A frame that breaks the contract (a fractional move) is never drawn
  # incremental.
  defp rendering_incremental_exact do
    before = tick(scrolling(), 100)
    after_ = tick(before, 101)
    old = vertices(canvas(before).scene)
    new = vertices(canvas(after_).scene)
    {_, record} = List.last(canvas(after_).stream)
    {:ok, [{_kind, _mode, dx, +0.0, _viewport, regions}]} = Decoder.decode(record)

    # The copy: the old line shifted left by the offset, what stays in the plot.
    shifted = for {x, y} <- old, x - dx >= 0, do: {Float.round(x - dx, 2), y}
    assert shifted != [] and Enum.all?(shifted, &(&1 in new))

    # The strips: every vertex the copy does not hold.
    stripped =
      MapSet.new(
        for {_region, records} <- regions,
            {:path, commands} <- records,
            {_, x, y} <- commands,
            do: {Float.round(x, 2), Float.round(y, 2)}
      )

    missing = for {x, _y} = vertex <- new, x >= 0, vertex not in shifted, do: vertex
    assert missing != []
    assert Enum.all?(missing, &MapSet.member?(stripped, &1)), inspect({missing, stripped})

    # A resize, which breaks the contract, restarts the chain with a full record.
    resized = Macaw.Frame.size(after_, {260, 140})
    assert [{_, full}] = canvas(resized).stream
    assert {:ok, [{:full_redraw, _, _}]} = Decoder.decode(full)
  end

  # The line's vertices in the plot's own pixels.
  defp vertices(scene) do
    for %Element{type: :path, path: %Path{commands: commands}} <- flatten(scene),
        {_, x, y} <- commands,
        do: {Float.round(x * 1.0, 2), Float.round(y * 1.0, 2)}
  end

  defp flatten(%Element{children: children} = node),
    do: [node | Enum.flat_map(children, &flatten/1)]

  # rendering-incremental-joins-dashes
  @tag verifies: ["spec/10-rendering.md#rendering-incremental-joins-dashes"]
  test "rendering-incremental-joins-dashes", do: rendering_incremental_joins_dashes()

  # A stroked line's strip is a clearing region from the column its join reaches, so the
  # join at the old edge is drawn again over cleared pixels; a dashed line's strip path
  # carries the length it dropped as its dash offset, so its phase is the full redraw's.
  defp rendering_incremental_joins_dashes do
    for style <- [%{stroke: %{width: 2}}, %{stroke: %{width: 2, dash: [4, 2]}}], step <- [1, 3] do
      before = tick(scrolling(style), 100)
      after_ = tick(before, 100 + step)
      {_, record} = List.last(canvas(after_).stream)

      {:ok, [{kind, :scroll_x, dx, _, {vx, _, vw, _}, regions}]} =
        Decoder.decode(record)

      assert dx == 2.0 * step
      assert kind == :clearing

      # The clearing region begins left of the old edge by the join's reach.
      edge = vx + vw - dx
      assert Enum.any?(regions, fn {{x, _, w, _}, _} -> x < edge and x + w >= edge end)

      if Map.has_key?(style.stroke, :dash) do
        for {_region, records} <- regions do
          assert Enum.any?(
                   records,
                   &match?({:paint_state, %{dash_offset: o}} when is_number(o), &1)
                 )
        end
      end
    end
  end

  # perf-viewport-strip
  @tag verifies: ["spec/12-performance.md#perf-viewport-strip"]
  test "perf-viewport-strip", do: perf_viewport_strip()

  # A thousand-row window over 100 pixels, scrolled 20: the strip keeps its rows and their
  # neighbors, about 200 and a few, never the window's 1,001.
  defp perf_viewport_strip do
    window =
      Table.new!([
        {"px", :number, for(i <- 0..1000, do: i / 10)},
        {"py", :number, for(i <- 0..1000, do: rem(i, 50))}
      ])

    [region] = Incremental.exposed_regions({20, 0}, {100, 60})
    strip = Strip.filter_to_regions(window, [region], {"px", "py"}, neighbors: 1)
    kept = Table.size(strip)
    assert kept in 200..210, "the strip kept #{kept} rows"
    assert Table.size(window) == 1001
  end
end
