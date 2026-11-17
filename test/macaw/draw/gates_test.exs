defmodule Macaw.Draw.GatesTest do
  # The rules every gate is held to (spec/12 §1.2) and the list of Macaw.Draw's gates
  # (§5.4, §8), checked over the suite's sources by `Macaw.Frame.Test.Gates`: each gate
  # counts twice, carries its pins' measured counts and dates and covers one scene, and
  # each gate of the drawing library is tagged, listed and pinned beside its ratio. Each
  # check is also run over a source written to break it, so a check that passes is one
  # that can fail.
  use ExUnit.Case, async: true

  alias Macaw.Frame.Test.{Gates, Work}

  # A test file breaking every rule: a pin with no measured count, a pin with no date, a
  # pin over a tenth, a gate counted once and one counting every scene, none tagged.
  @broken ~S"""
  defmodule Macaw.Draw.BrokenTest do
    use ExUnit.Case

    test "a pin with no measured count" do
      {count, _} = Work.gate(fn -> 1 end)
      assert count <= 100, "#{count} over the pin 100"
    end

    test "a pin with no date" do
      {count, _} = Work.gate(fn -> 1 end)
      assert count <= 110, "#{count} over the pin 110 (measured 100)"
    end

    test "a pin over a tenth" do
      {count, _} = Work.gate(fn -> 1 end)
      # Measured 2026-11-17: 100 reductions.
      assert count <= 200, "#{count} over the pin 200 (measured 100)"
    end

    test "a gate counted once" do
      {count, _} = Work.reductions(fn -> 1 end)
      assert count > 0
    end

    test "a gate over every scene", do: every_scene()

    defp every_scene do
      for f <- Fixtures.frame(), do: Work.gate(fn -> f end)
    end
  end
  """

  defp broken(dir) do
    file = Path.join(dir, "broken_test.exs")
    File.write!(file, @broken)
    file
  end

  defp named(tests), do: Enum.map(tests, & &1.name)

  # perf-pinning-rule
  @tag :tmp_dir
  @tag verifies: ["spec/12-performance.md#perf-pinning-rule"]
  test("perf-pinning-rule", %{tmp_dir: dir}, do: perf_pinning_rule(dir))

  defp perf_pinning_rule(dir) do
    # Two counts of a gate: agreeing, the higher is answered; apart by over 0.5 %, the gate
    # fails with both numbers. The function counts a thousand steps on its first two runs,
    # the first count's, and two thousand on the next two, the second's.
    assert {count, 500_500} = Work.gate(fn -> Enum.sum(1..1_000) end)
    assert count > 0
    runs = :counters.new(1, [])

    drifts = fn ->
      :counters.add(runs, 1, 1)
      steps(if :counters.get(runs, 1) <= 2, do: 1_000, else: 2_000)
    end

    error = assert_raise ExUnit.AssertionError, fn -> Work.gate(drifts) end
    assert [_, a, b] = Regex.run(~r/disagree by over 0\.5 %: (\d+) and (\d+)/, error.message)
    assert String.to_integer(b) > String.to_integer(a)

    # Every gate of the suite counts twice, is tagged a gate, and covers one scene; every
    # pin carries its measured count and date and is that count plus at most a tenth.
    gates = Gates.gates()
    assert length(gates) > 50
    assert for(t <- gates, t.counts != [:gate], do: "#{t.module}: #{t.name}") == []
    assert for(t <- gates, :gate not in t.tags, do: "#{t.module}: #{t.name}") == []
    assert for(t <- gates, t.scenes, do: "#{t.module}: #{t.name}") == []
    assert Enum.flat_map(Gates.files(), &Gates.pin_problems/1) == []

    # The broken file fails each rule, by name and line.
    file = broken(dir)
    tests = Gates.gates([file])
    assert named(for t <- tests, t.counts != [:gate], do: t) == ["a gate counted once"]
    assert named(for t <- tests, t.scenes, do: t) == ["a gate over every scene"]
    assert length(for t <- tests, :gate not in t.tags, do: t) == 5

    problems = Gates.pin_problems(file)
    assert Enum.any?(problems, &(&1 =~ ~r/:6: the pin's message carries no measured count/))
    assert Enum.any?(problems, &(&1 =~ ~r/:11: the pin carries no date/))
    assert Enum.any?(problems, &(&1 =~ ~r/:17: the pin 200 is not a tenth over 100/))
  end

  defp steps(0), do: :ok
  defp steps(n), do: steps(n - 1)

  # perf-draw-listed
  @tag :tmp_dir
  @tag verifies: ["spec/12-performance.md#perf-draw-listed"]
  test("perf-draw-listed", %{tmp_dir: dir}, do: perf_draw_listed(dir))

  defp perf_draw_listed(dir) do
    gates = Gates.gates()
    draw = Enum.filter(gates, &String.starts_with?(&1.module, "Macaw.Draw."))
    assert length(draw) > 30
    assert Gates.listing(Gates.draw(), gates) == :ok

    # Every row names modules of the library, and each listed test is a gate of the suite.
    for row <- Gates.draw(), module <- row.modules do
      assert Code.ensure_loaded?(module), "#{inspect(module)} is not a module"
      assert String.starts_with?(inspect(module), "Macaw.Draw.")
    end

    # A Draw gate the list does not name, untagged, fails by name; so does a listed name
    # with no test.
    {:error, lines} = Gates.listing(Gates.draw(), gates ++ Gates.gates([broken(dir)]))

    assert "Macaw.Draw.BrokenTest: a gate counted once: a gate not tagged :gate" in lines

    assert "Macaw.Draw.BrokenTest: a gate counted once: a gate not in spec/12 §5.4's list" in lines

    ghost = %{modules: [Macaw.Draw.Scale.Band], ratio: [], pins: [{"Macaw.Draw.GhostTest", "x"}]}
    {:error, lines} = Gates.listing([ghost | Gates.draw()], gates)
    assert lines == ["Macaw.Draw.GhostTest: x: listed in spec/12 §5.4 and no gate test"]
  end

  # perf-draw-unpinned
  @tag verifies: ["spec/12-performance.md#perf-draw-unpinned"]
  test "perf-draw-unpinned", do: perf_draw_unpinned()

  defp perf_draw_unpinned do
    gates = Gates.gates()

    # Every row whose module states a ratio has a pin beside it.
    assert for(%{ratio: [_ | _], pins: []} = row <- Gates.draw(), do: row.modules) == []

    # A module whose file states a cost ratio and has no absolute pin fails the listing
    # gate by its name.
    [ratio | _] = for row <- Gates.draw(), test <- row.ratio, do: test
    unpinned = %{modules: [Macaw.Draw.Unpinned], ratio: [ratio], pins: []}

    assert Gates.listing(Gates.draw() ++ [unpinned], gates) ==
             {:error,
              [
                "Macaw.Draw.Unpinned states a cost ratio and has no absolute pin in spec/12 §8's tests"
              ]}
  end
end
