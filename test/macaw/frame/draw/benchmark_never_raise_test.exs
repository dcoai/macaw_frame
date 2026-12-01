defmodule Macaw.Frame.Draw.BenchmarkNeverRaiseTest do
  # The benchmark harness's half of conformance-never-raise-render (spec/14 §9): generated
  # option lists answer a result or faults, never a raise. The renderers', the decoder's
  # and the raster's halves are macaw_draw's (its spec/14 §9).
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Macaw.Frame.Test.{Generators, Total}

  # conformance-never-raise-render (the benchmark's options)
  @tag timeout: 300_000
  test "generated option lists answer a result or faults from the benchmark, never a raise" do
    check all(
            opts <-
              StreamData.list_of(
                StreamData.tuple(
                  {StreamData.member_of([:rows, :iterations, :size, :targets, :clock, :fixture]),
                   Generators.any()}
                ),
                max_length: 3
              ),
            max_runs: 200
          ) do
      answer = Total.assert_total(&Macaw.Frame.Benchmark.run/1, [benchmark_options(opts)])
      assert match?({:ok, %{config: _}}, answer) or match?({:error, [_ | _]}, answer)
    end
  end

  # The benchmark's options for a generated list: one iteration over two rows, then the
  # generated options. The benchmark takes the last of a repeated key and honors any
  # positive count, so a generated count would replace the small one, and two drawn
  # together (rows: 943_134, iterations: 162_093 at seed 787994) ask for about 10^11 row
  # renders, hours of work the harness does as asked (spec/12 §6 bounds neither). A
  # generated positive count is folded to 1..4, so the property keeps the valid path and
  # the work stays small; every other value is the generated one, faults and all (#97).
  defp benchmark_options(opts) do
    [iterations: 1, rows: 2] ++
      for {key, value} <- opts do
        case value do
          n when key in [:rows, :iterations] and is_integer(n) and n > 0 -> {key, rem(n, 4) + 1}
          _ -> {key, value}
        end
      end
  end

  # The case seed 787994 drew (#97): on the options as the property passed them before,
  # the benchmark ran for hours past the property's timeout.
  @tag timeout: 60_000
  test "the benchmark options seed 787994 drew, rows 943134 and iterations 162093, answer a result well within the property's budget" do
    opts = benchmark_options(rows: 943_134, iterations: 162_093)

    assert {:ok, %{config: %{rows: rows, iterations: iterations}}} =
             Macaw.Frame.Benchmark.run(opts)

    assert rows * iterations <= 16
  end
end
