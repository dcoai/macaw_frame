defmodule Macaw.Frame.PerfGridTest do
  # The interactive grid's carried budget (spec/12 §5.1), from visualize's
  # Visualize.Components.ChartCostTest: a move of the 2,500-item and the 480-item board
  # (Macaw.Frame.Test.Grid), its delivery and render counted against visualize's bounds
  # for `drawn/4` with its caches, and its bytes against 200 KB and a tenth of the first
  # render. The Frame's target here is SVG; the canvas commands and the binary canvas
  # rows of the table are proposal #12's, with those targets. Each count is a gate's
  # (`Macaw.Frame.Test.Work.gate/2`, §1.2), one test per grid and target.
  use ExUnit.Case, async: true

  alias Macaw.Frame.Test.{Grid, Work}

  @moduletag :gate
  @moduletag timeout: 600_000

  # spec/12 §5.1's table, the SVG column: carried from visualize as it is, no margin.
  @bounds %{{50, 50} => 3_350_000, {16, 30} => 660_000}

  # Measured 2026-11-17 on SVG (macaw_frame#61), the delivery and the render, the
  # host's declarations held: 2,558,616 at 50 × 50 and 543,237 at 16 × 30 (about 104
  # and 14 ms on the measuring host, at a load of 10 on 16 schedulers).
  @measured %{{50, 50} => 2_558_616, {16, 30} => 543_237}

  @wire 200_000

  defp move(rows, cols) do
    {value, now} = Grid.before(rows, cols, render: :svg)
    {value, now, Grid.declarations(value)}
  end

  # perf-grid-work
  @tag verifies: ["spec/12-performance.md#perf-grid-work"]
  test "one move's delivery and render on the 50 x 50 and 16 x 30 grids counts within the table's bound on each target, one test per grid and target",
    do: perf_grid_work()

  # The table's grids, each its own test below on the Frame's one target here.
  defp perf_grid_work do
    assert Map.keys(@bounds) |> Enum.sort() == Enum.sort(Grid.sizes())
    assert Map.has_key?(Macaw.Draw.Render.targets(), :svg)
  end

  for {rows, cols} <- [{50, 50}, {16, 30}] do
    @size {rows, cols}
    # perf-grid-work
    @tag verifies: ["spec/12-performance.md#perf-grid-work"]
    test "one move's delivery and render on the 50 x 50 and 16 x 30 grids counts within the table's bound on each target, one test per grid and target: #{rows} x #{cols} on svg" do
      {rows, cols} = @size
      {value, now, declarations} = move(rows, cols)
      {count, {moved, markup}} = Work.gate(fn -> Grid.moved(value, now, declarations) end)
      bound = @bounds[@size]

      assert moved.faults == [] and markup =~ "<svg"
      assert length(Regex.scan(~r/<rect /, moved.drawing.svg)) >= rows * cols

      assert count <= bound,
             "#{rows} × #{cols} on svg: a move spent #{count} reductions, over #{bound} " <>
               "(measured #{@measured[@size]})"
    end
  end

  # perf-grid-wire
  @tag verifies: ["spec/12-performance.md#perf-grid-wire"]
  test "one move's LiveView diff on the 50 x 50 grid is at most 200 KB and under a tenth of the first render's, on each target",
    do: perf_grid_wire()

  # The bytes a keyed render sends for the move (`Grid.wire/2`, spec/10 §6); LiveView's
  # own diff of both libraries' renders is the parity project's (spec/12 §7). Measured
  # 2026-11-17 on SVG: 1,082 bytes for the move against 1,305,157 for the first render
  # (visualize: 1.2 to 2.5 KB, D-203, D-204).
  defp perf_grid_wire do
    {value, now, declarations} = move(50, 50)
    first = Grid.render(value, declarations)
    {_moved, markup} = Grid.moved(value, now, declarations)
    sent = byte_size(Grid.wire(first, markup))
    whole = byte_size(Grid.wire("", first))

    assert sent <= @wire, "a move sent #{sent} bytes, over #{@wire}"
    assert sent < whole / 10, "a move sent #{sent} bytes; the first render #{whole}"

    # A drawing re-sent whole fails by name: every part of it is new.
    assert byte_size(Grid.wire("", markup)) > 10 * sent
  end

  # perf-grid-ms
  @tag :benchmark
  @tag verifies: ["spec/12-performance.md#perf-grid-ms"]
  test "(benchmark) the median of five moves is at most 100 ms on the 50 x 50 grid and 25 ms on the 16 x 30, on each target",
    do: perf_grid_ms()

  # Timed in a process of its own that holds what the host holds, moving back and forth
  # until the heap has settled, then the median of five moves (visualize's benchmark).
  defp perf_grid_ms do
    for {{rows, cols}, budget} <- [{{50, 50}, 100}, {{16, 30}, 25}] do
      {before, now} = Grid.move(rows, cols)
      {value, _now, declarations} = move(rows, cols)

      task =
        Task.async(fn ->
          {times, _value} =
            Enum.map_reduce(1..9, value, fn i, value ->
              delivery = if rem(i, 2) == 1, do: now, else: before

              {us, {moved, _markup}} =
                :timer.tc(fn -> Grid.moved(value, delivery, declarations) end)

              {us, moved}
            end)

          times |> Enum.take(-5) |> Enum.sort() |> Enum.at(2)
        end)

      median = Task.await(task, :infinity)
      IO.puts("#{rows} × #{cols} on svg: the median move #{Float.round(median / 1000, 1)} ms")

      assert median <= budget * 1000,
             "#{rows} × #{cols} on svg: #{div(median, 1000)} ms, over #{budget}"
    end
  end
end
