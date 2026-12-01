defmodule Macaw.Frame.Client.CanvasTest do
  # The canvas targets' rows of the grid gate (spec/12 §5.1): a move on the canvas commands
  # and the binary canvas, its work, its wire and its stream. The canvas commands themselves
  # and their agreement with the binary stream are macaw_draw's (its spec/10 §4.1).
  use ExUnit.Case, async: true

  # The grid gate's canvas rows (spec/12 §5.1): visualize's bounds per target and grid.
  @grid_bounds %{
    {:canvas, {50, 50}} => 3_400_000,
    {:canvas, {16, 30}} => 670_000,
    {:binary, {50, 50}} => 3_500_000,
    {:binary, {16, 30}} => 690_000
  }

  # Measured 2026-11-17 (macaw_frame#70), the delivery and the render with the host's
  # declarations held, the hit index and the hooks' elements written: canvas 1,756,260 and
  # 402,549; binary 2,014,027 and 452,312.
  @grid_measured %{
    {:canvas, {50, 50}} => 1_756_260,
    {:canvas, {16, 30}} => 402_549,
    {:binary, {50, 50}} => 2_014_027,
    {:binary, {16, 30}} => 452_312
  }

  # perf-grid-work
  @tag :gate
  @tag timeout: 600_000
  @tag verifies: ["spec/12-performance.md#perf-grid-work"]
  test "perf-grid-work", do: perf_grid_work()

  defp perf_grid_work do
    alias Macaw.Frame.Test.{Grid, Work}

    for {{target, {rows, cols}} = row, bound} <- @grid_bounds do
      {value, now} = Grid.before(rows, cols, render: target)
      declarations = Grid.declarations(value)
      {count, {moved, markup}} = Work.gate(fn -> Grid.moved(value, now, declarations) end)

      assert moved.faults == [] and markup =~ "<canvas"
      assert [%{target: ^target}] = moved.drawing.canvases

      assert count <= bound,
             "#{rows} × #{cols} on #{target}: #{count} reductions, over #{bound} " <>
               "(measured #{@grid_measured[row]})"
    end
  end

  # perf-grid-wire
  @tag :gate
  @tag timeout: 600_000
  @tag verifies: ["spec/12-performance.md#perf-grid-wire"]
  test "perf-grid-wire", do: perf_grid_wire()

  # The binary canvas's wire counts its stream (macaw_frame#63): the diff of the render
  # and the cell's stream element, plus the frames carrying the changed segments' bytes.
  # Measured 2026-11-17: canvas 3,049 bytes of 3,075,084; binary 2,624 bytes (its diff
  # and one frame) of 2,031,442.
  defp perf_grid_wire do
    alias Macaw.Frame.Test.Grid

    for target <- [:canvas, :binary] do
      {value, now} = Grid.before(50, 50, render: target)
      declarations = Grid.declarations(value)
      first = Grid.render(value, declarations)
      {moved, markup} = Grid.moved(value, now, declarations)
      {diff, frames} = Grid.live({value, first}, {moved, markup})
      sent = byte_size(diff) + Enum.sum_by(frames, &byte_size/1)
      whole = byte_size(Grid.wire("", Grid.first(value, first)))

      assert sent <= 200_000, "#{target}: a move sent #{sent} bytes"
      assert sent < whole / 10, "#{target}: a move sent #{sent} bytes; the first render #{whole}"
    end
  end

  # perf-grid-stream
  @tag :gate
  @tag timeout: 600_000
  @tag verifies: ["spec/12-performance.md#perf-grid-stream"]
  test "perf-grid-stream", do: perf_grid_stream()

  # A connected move on the binary canvas (macaw_frame#63): its frames carry the changed
  # segments raw, at most three quarters of their Base64; the move (delivery, render and
  # `segments/1`, which the cell reads after the batch) calls no `Base.encode64`, counted
  # by a trace, and its reductions, counted by the gate, stay within the grid's bound.
  # Measured 2026-11-17 at 50 × 50: 1,889,628 reductions (the move alone with Base64
  # segments, before macaw_frame#63: 2,014,027); 233 raw bytes against 312 in Base64.
  defp perf_grid_stream do
    alias Macaw.Frame.Test.{Grid, Stream, Trace, Work}

    {value, now} = Grid.before(50, 50, render: :binary)
    declarations = Grid.declarations(value)
    first = Grid.render(value, declarations)

    move = fn ->
      {moved, markup} = Grid.moved(value, now, declarations)
      {moved, markup, Macaw.Frame.segments(moved)}
    end

    {count, {moved, markup, drawing}} = Work.gate(move)
    assert count <= @grid_bounds[{:binary, {50, 50}}], "a connected move spent #{count}"

    {calls, _} = Trace.count(move, [{Base, :encode64, 1}, {Base, :encode64, 2}])
    assert calls == %{{Base, :encode64, 1} => 0, {Base, :encode64, 2} => 0}

    {_entries, frames} = Stream.carry(Stream.first(Macaw.Frame.segments(value)), drawing)
    assert frames != []
    raw = Enum.sum_by(frames, fn {_key, _token, bytes} -> byte_size(bytes) end)
    base64 = Enum.sum_by(frames, fn {_key, _token, bytes} -> byte_size(Base.encode64(bytes)) end)
    assert raw * 4 <= base64 * 3, "#{raw} raw bytes against #{base64} in Base64"

    # The wire counts the frames, and the markup carries none of their bytes.
    {diff, sent} = Grid.live({value, first}, {moved, markup})
    assert length(sent) == length(frames)
    refute Enum.any?(frames, fn {_k, _t, bytes} -> diff =~ Base.encode64(bytes) end)
  end

  # perf-grid-ms
  @tag :benchmark
  @tag verifies: ["spec/12-performance.md#perf-grid-ms"]
  test "perf-grid-ms", do: perf_grid_ms()

  defp perf_grid_ms do
    alias Macaw.Frame.Test.Grid

    for target <- [:canvas, :binary],
        {{rows, cols}, budget} <- [{{50, 50}, 100}, {{16, 30}, 25}] do
      {before, now} = Grid.move(rows, cols)
      {value, _now} = Grid.before(rows, cols, render: target)
      declarations = Grid.declarations(value)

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
      assert median <= budget * 1000, "#{rows} × #{cols} on #{target}: #{div(median, 1000)} ms"
    end
  end
end
