defmodule Macaw.Frame.Test.WorkTest do
  # The counted run every gate stands on (spec/12 §1.1; visualize's Visualize.WorkTest):
  # `Macaw.Frame.Test.Work.reductions/2` counts a run's execution in a process of its own,
  # with no collection in the count, again when a code purge crosses it, and on
  # macaw_data's Elixir path when asked. `async: false`: the native test sets
  # macaw_data's loaded flag, read by every process.
  use ExUnit.Case, async: false

  alias Macaw.Frame.Test.Work

  defp build(0, acc), do: acc
  defp build(n, acc), do: build(n - 1, [{n, n * 2} | acc])

  # Allocates about a million words and keeps them, so a process with the default heap
  # collects dozens of times; its collection charge was what moved with load (visualize
  # #703).
  defp allocate, do: build(200_000, []) |> hd()

  defp spin(n), do: spin(n + 1)

  # perf-work-stable
  @tag verifies: ["spec/12-performance.md#perf-work-stable"]
  test "perf-work-stable", do: perf_work_stable()

  defp perf_work_stable do
    idle = for _ <- 1..10, do: elem(Work.reductions(&allocate/0), 0)

    # Four busy loops beside the counted runs, one a scheduler where there are four.
    loops = for _ <- 1..4, do: spawn(fn -> spin(0) end)
    busy = for _ <- 1..10, do: elem(Work.reductions(&allocate/0), 0)
    Enum.each(loops, &Process.exit(&1, :kill))

    counts = idle ++ busy
    {low, high} = Enum.min_max(counts)
    assert high - low <= 0.005 * high, "ten idle #{inspect(idle)}, ten busy #{inspect(busy)}"

    # The first run allocates nothing; the second, sized for that, allocates a million
    # words and must collect: an error that says so, not a count.
    runs = :counters.new(1, [])

    grows = fn ->
      :counters.add(runs, 1, 1)
      if :counters.get(runs, 1) > 1, do: allocate(), else: :ok
    end

    assert_raise RuntimeError, ~r/the counted run collected/, fn -> Work.reductions(grows) end
  end

  defp purge do
    name = Module.concat(__MODULE__, Purged)
    body = quote(do: def(literal, do: %{name: "purged", points: [1, 2, 3]}))
    {:module, ^name, _binary, _} = Module.create(name, body, Macro.Env.location(__ENV__))
    true = :code.delete(name)
    true = :erlang.check_old_code(name)
    _killed = :code.purge(name)
    false = :erlang.check_old_code(name)
  end

  # The allocating run, which on its call numbered `at` first purges a module it has just
  # made old, so the purge's system tasks reach every process, this one included, while
  # it is alive (visualize #1126, D-313); `runs` counts its calls.
  defp purges_on(at, runs) do
    fn ->
      :counters.add(runs, 1, 1)
      if :counters.get(runs, 1) == at, do: purge()
      allocate()
    end
  end

  # perf-work-purge
  @tag verifies: ["spec/12-performance.md#perf-work-purge"]
  test "perf-work-purge", do: perf_work_purge()

  defp perf_work_purge do
    # Uncrossed: the first run sizes the heap, the second is counted, once.
    quiet = :counters.new(1, [])
    {count, _} = Work.reductions(purges_on(0, quiet))
    assert :counters.get(quiet, 1) == 2

    # The second run, the counted one, purges; its tasks' work is in that run's count, so
    # it is run again, and the answer is the uncrossed count.
    crossed = :counters.new(1, [])
    assert {^count, _} = Work.reductions(purges_on(2, crossed))
    assert :counters.get(crossed, 1) > 2

    # A purge with nothing to purge wakes the code purger for a few reductions and sends no
    # process a task, so the run it lands in is not run again (macaw_frame#85): counted as
    # crossings, such wakes re-ran a slow gate's runs under load past its timeout.
    idle = :counters.new(1, [])

    {_count, :ok} =
      Work.reductions(fn ->
        :counters.add(idle, 1, 1)
        if :counters.get(idle, 1) == 2, do: :code.purge(Macaw.Frame.Test.WorkTest.NeverLoaded)
        :ok
      end)

    assert :counters.get(idle, 1) == 2
  end

  # perf-work-native
  @tag verifies: ["spec/12-performance.md#perf-work-native"]
  test "perf-work-native", do: perf_work_native()

  @loaded {Macaw.Data.Native, :loaded?}
  @elixir {Macaw.Data.Native, :elixir}

  defp perf_work_native do
    caller = self()

    seen = fn ->
      {self(), Macaw.Data.Native.active?(), Process.get(@elixir), Enum.sum(1..1_000)}
    end

    # The scope is set in the counted process itself, so the work counted is the Elixir
    # path's: no kernel of macaw_data runs there, and the count is the plain function's.
    {plain, _} = Work.reductions(seen)
    assert {^plain, {runner, false, true, 500_500}} = Work.reductions(seen, native: :elixir)
    assert runner != caller
    assert Process.get(@elixir) == nil

    # Kernels loaded: they would run outside the scope, and inside it they do not.
    loaded = :persistent_term.get(@loaded, false)
    :persistent_term.put(@loaded, true)
    on_exit(fn -> :persistent_term.put(@loaded, loaded) end)

    assert Macaw.Data.Native.active?()
    assert {kernels, {_runner, true, nil, 500_500}} = Work.reductions(seen)
    assert {^kernels, {_runner, false, true, 500_500}} = Work.reductions(seen, native: :elixir)
    :persistent_term.put(@loaded, loaded)

    # An unknown scope is an error naming it, before anything runs.
    assert_raise ArgumentError, ~r/native: :kernels is not a scope/, fn ->
      Work.reductions(fn -> :ok end, native: :kernels)
    end
  end
end
