defmodule Macaw.Frame.BenchmarkTest do
  # The benchmark harness core (spec/12 §6), from visualize's benchmark_test.exs: every
  # time comes from the clock's readings alone (visualize D-39), on a fake clock here.
  use ExUnit.Case, async: true

  alias Macaw.Frame.Benchmark

  # A clock that advances `step` microseconds on every reading, from 0.
  defp fake_clock(step) do
    readings = :counters.new(1, [])

    fn ->
      :counters.add(readings, 1, 1)
      (:counters.get(readings, 1) - 1) * step
    end
  end

  # perf-benchmark-run
  @tag verifies: ["spec/12-performance.md#perf-benchmark-run"]
  test "run/1 on a fake clock answers every key for every target, ratios from the clock's readings alone, and a bad option as a fault",
    do: perf_benchmark_run()

  defp perf_benchmark_run do
    {:ok, result} =
      Benchmark.run(rows: 20, iterations: 4, size: {200, 100}, clock: fake_clock(1_000))

    targets = result.config.targets

    assert targets ==
             Enum.filter(
               [:svg, :canvas, :binary, :incremental],
               &Map.has_key?(Macaw.Draw.Render.targets(), &1)
             )

    for target <- targets do
      m = result[target]

      assert Map.keys(m) |> Enum.sort() == [
               :avg_bytes,
               :avg_us,
               :reductions,
               :renders_per_second,
               :total_ms
             ]

      # Two readings per target, one before and one after the timed renders: 1,000 µs.
      assert m.avg_us == 250.0
      assert m.total_ms == 1.0
      assert m.renders_per_second == 4000.0
      assert m.avg_bytes > 0 and m.reductions > 0
    end

    # Every target read the same fake clock, so each ratio is 1 and the first is the fastest.
    assert result.comparison.ratios == Map.new(targets, &{&1, 1.0})
    assert result.comparison.fastest == :svg
    assert result.comparison.smallest in targets

    assert {:ok, %{svg: _}} =
             Benchmark.run(fixture: :scatter, rows: 5, iterations: 1, clock: fake_clock(1))

    custom = fn rows, {w, h}, _frame ->
      Macaw.Draw.IR.Element.root(w, h,
        children: List.duplicate(Macaw.Draw.IR.Element.circle(1, 1, 1), rows)
      )
    end

    assert {:ok, %{config: %{fixture: "custom"}}} =
             Benchmark.run(fixture: custom, rows: 3, iterations: 1, clock: fake_clock(1))

    assert Benchmark.run(rows: 0, targets: [:holo], clock: :wall, tint: 1) ==
             {:error,
              [
                {[:tint], {:unknown, :option, ":tint"}},
                {[:rows], {:type, :positive_integer}},
                {[:targets, 0], {:unknown, :target, ":holo"}},
                {[:clock], {:type, :function}}
              ]}

    assert {:error, [{[:fixture], {:unknown, :fixture, ~s("bars")}}]} =
             Benchmark.run(fixture: "bars")

    # The Frame's fixtures by name, and a frame document with its deliveries, drawn by
    # the Frame over the generator's rows (spec/12 §1.3, §6).
    for name <- Enum.map(Macaw.Frame.Fixtures.frame(), & &1.name) do
      assert {:ok, %{config: %{fixture: ^name, rows: 40}, svg: %{avg_bytes: bytes}}} =
               Benchmark.run(fixture: name, rows: 40, iterations: 1, clock: fake_clock(1))

      assert bytes > 0, name
    end

    {:ok, bar} = Macaw.Frame.Fixtures.fixture("bar")
    document = Map.take(bar, [:settings, :deliveries, :bindings, :schemas])

    assert {:ok, %{config: %{fixture: "document"}, svg: %{avg_bytes: bytes}}} =
             Benchmark.run(fixture: document, rows: 9, iterations: 1, clock: fake_clock(1))

    assert bytes > 0

    assert Benchmark.format(result) =~ "fastest             svg"
  end

  # perf-benchmark-stream
  @tag verifies: ["spec/12-performance.md#perf-benchmark-stream"]
  test "stream/1 on a fake clock renders while the reading is under the duration and computes fps from readings alone",
    do: perf_benchmark_stream()

  defp perf_benchmark_stream do
    {:ok, result} = Benchmark.stream(duration_ms: 100, rows: 8, clock: fake_clock(10_000))

    for target <- result.config.targets do
      r = result[target]
      # Readings at 0 (the start), then 10, 20, … 100 ms: nine frames render before the
      # reading reaches the duration.
      assert r.frames == 9
      assert r.actual_ms == 100.0
      assert_in_delta r.fps, 90.0, 1.0e-9
      assert_in_delta r.rows_per_second, 720.0, 1.0e-9
      assert r.total_bytes > 0
    end

    assert is_binary(Benchmark.format(result))

    assert {:error, [{[:duration_ms], {:type, :positive_integer}}]} =
             Benchmark.stream(duration_ms: -1)

    assert Benchmark.stream(:fast) == {:error, [{[], {:type, :list}}]}
  end
end
