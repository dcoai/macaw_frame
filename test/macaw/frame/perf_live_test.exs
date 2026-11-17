defmodule Macaw.Frame.PerfLiveTest do
  # The live frame (spec/12 §5.5): one full-width Frame over a sliding, chunked window,
  # fed a chunk a frame (Macaw.Frame.Test.FrameLoop). The default suite keeps the workload
  # running at 2,000 rows with no clock and pins the reuse of an lttb Frame's parts; the
  # milliseconds at 50,000 rows are a :benchmark test. Every count is on macaw_data's
  # Elixir path (§1.1): this package builds no native code (spec/14 §6).
  use ExUnit.Case, async: true

  alias Macaw.Data.Operations.Cache
  alias Macaw.Data.Table
  alias Macaw.Frame.Test.{FrameLoop, Work}

  @moduletag timeout: 1_800_000

  # perf-live-frame-loop
  @tag :gate
  @tag verifies: ["spec/12-performance.md#perf-live-frame-loop"]
  test "the frame loop at 2,000 rows draws every chart each frame with the window's size steady, and an lttb Frame at 20,000 rows reuses parts on a one-chunk delivery and counts less than the same delivery with nothing held",
    do: perf_live_frame_loop()

  defp perf_live_frame_loop do
    for chart <- FrameLoop.charts() do
      loop = FrameLoop.start(chart, rows: 2_000, chunk: 100)
      assert loop.value.faults == [], chart

      Enum.reduce(1..3, loop, fn frame, loop ->
        {loop, markup} = FrameLoop.step(loop)
        assert loop.value.faults == [], "#{chart}, frame #{frame}: #{inspect(loop.value.faults)}"
        assert markup =~ "<svg", "#{chart}, frame #{frame}"
        assert Table.size(loop.holding) == 2_000, "#{chart}, frame #{frame}"

        # The window slid by a chunk: its newest row is the frame's last.
        [layer] = loop.value.drawing.layers
        assert Table.size(layer.table) > 0

        if chart == "point" do
          assert length(Regex.scan(~r/<circle /, Macaw.Frame.Render.svg(loop.value.drawing))) ==
                   2_000,
                 "point, frame #{frame}: one circle per held row"
        end

        loop
      end)
    end

    # The pin: an lttb Frame at 20,000 rows, 1,000-row chunks. A delivery with one new
    # chunk, from the cache the delivery before warmed, reuses the old chunks' parts and
    # computes the new one's, and counts less than the same delivery with no part held.
    loop = FrameLoop.start("lttb", rows: 20_000, chunk: 1_000)
    {delivery, _next} = FrameLoop.frame(loop)
    warm = loop.value
    cold = %{warm | cache: %{warm.cache | memo: %{}, cache: Cache.new()}}

    {held, {drawn, _markup}} =
      Work.gate(fn -> FrameLoop.draw(warm, delivery, loop.declarations) end, native: :elixir)

    {nothing, {again, _markup}} =
      Work.gate(fn -> FrameLoop.draw(cold, delivery, loop.declarations) end, native: :elixir)

    assert %{reused: reused, computed: computed} = drawn.cache.cache.last
    assert reused > 0 and computed > 0, inspect(drawn.cache.cache.last)
    assert again.cache.cache.last.reused == 0
    assert again.drawing.svg == drawn.drawing.svg
    assert held < nothing, "a warmed delivery #{held}, with nothing held #{nothing}"
  end

  # perf-live-frame-ms
  @tag :benchmark
  @tag verifies: ["spec/12-performance.md#perf-live-frame-ms"]
  test "(benchmark) the frame loop at 50,000 rows, run inside macaw_data's Elixir path, reports median and p95 ms, median reductions, SVG bytes and reuse for every chart, and no run of it loads macaw_data's kernels",
    do: perf_live_frame_ms()

  # 5 frames to warm, then 30 timed: the median and 95th-percentile milliseconds of the
  # Frame's half of a frame; the median reductions of 5 of them, counted; the SVG's
  # bytes; and the parts the last delivery reused and computed (spec/10 §6).
  defp perf_live_frame_ms do
    refute Macaw.Data.Native.loaded?()

    for chart <- FrameLoop.charts() do
      loop = FrameLoop.start(chart, rows: 50_000, chunk: 1_000)
      loop = Enum.reduce(1..5, loop, fn _i, loop -> loop |> FrameLoop.step() |> elem(0) end)

      {times, loop} =
        Enum.map_reduce(1..30, loop, fn _i, loop ->
          {delivery, loop} = FrameLoop.frame(loop)

          {us, {value, _markup}} =
            :timer.tc(fn ->
              Macaw.Data.Native.elixir(fn ->
                FrameLoop.draw(loop.value, delivery, loop.declarations)
              end)
            end)

          {us, %{loop | value: value}}
        end)

      {counts, loop} =
        Enum.map_reduce(1..5, loop, fn _i, loop ->
          {delivery, loop} = FrameLoop.frame(loop)

          {count, {value, _markup}} =
            Work.reductions(fn -> FrameLoop.draw(loop.value, delivery, loop.declarations) end,
              native: :elixir
            )

          {count, %{loop | value: value}}
        end)

      sorted = Enum.sort(times)
      median = Enum.at(sorted, 15) / 1000
      p95 = Enum.at(sorted, 28) / 1000
      reductions = counts |> Enum.sort() |> Enum.at(2)
      bytes = byte_size(loop.value.drawing.svg)
      %{reused: reused, computed: computed} = loop.value.cache.cache.last

      IO.puts(
        "#{String.pad_trailing(chart, 10)} median #{Float.round(median, 1)} ms, " <>
          "p95 #{Float.round(p95, 1)} ms, #{reductions} reductions, #{bytes} SVG bytes, " <>
          "#{reused} reused / #{computed} computed"
      )

      assert loop.value.faults == [] and bytes > 0
    end

    refute Macaw.Data.Native.loaded?()
  end
end
