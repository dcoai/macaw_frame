defmodule Macaw.Frame.PipelineTest do
  # Running a layer's steps (spec/04 §7.3): once per delivery, shared prefixes, faults at
  # the layer's path, the surface's now.
  use ExUnit.Case, async: true

  alias Macaw.Data.{Operations, Table}
  alias Macaw.Frame.{Layers, Pipeline}
  alias Macaw.Frame.Test.Work

  @context %{frame: %{width: 200, height: 100, center: [100, 50]}}
  @t0 ~U[2026-01-01 00:00:00Z]

  defp pipeline do
    {:ok, registry} = Layers.operations([])
    Pipeline.new(registry)
  end

  defp series do
    Table.from!(
      for i <- 0..39,
          do: %{
            "t" => DateTime.add(@t0, i * 60, :second),
            "a" => i,
            "b" => 40 - i,
            "v" => rem(i, 7)
          }
    )
  end

  defp hierarchy do
    Table.from!([
      %{"id" => "r", "parent" => nil, "v" => nil},
      %{"id" => "a", "parent" => "r", "v" => 2},
      %{"id" => "b", "parent" => "r", "v" => 3}
    ])
  end

  defp cyclic do
    Table.from!([
      %{"id" => "r", "parent" => nil},
      %{"id" => "x", "parent" => "y"},
      %{"id" => "y", "parent" => "x"}
    ])
  end

  defp expected(steps, table, context) do
    {:ok, registry} = Layers.operations([])
    {:ok, out} = Operations.apply(registry, steps, table, context)
    Table.rows!(out)
  end

  defp rows(answers), do: Enum.map(answers, fn {:ok, table} -> Table.rows!(table) end)

  # layers-pipeline-run-rule
  @tag verifies: ["spec/04-layer-kinds.md#layers-pipeline-run-rule"]
  @tag :gate
  test "a layer's steps run once per delivery and on a resize only when one reads the frame, never per render; layers sharing a step prefix run it once; a step's fault stops only its layer, carried at its path; now is the surface's",
    do: layers_pipeline_run_rule()

  defp layers_pipeline_run_rule do
    filter = %{"op" => "filter", "field" => "v", "test" => "gt", "value" => 2}
    stack = %{"op" => "stack", "fields" => ["a", "b"]}
    treemap = %{"op" => "treemap", "field" => "v"}

    layers = [
      %{steps: [filter], table: series()},
      %{steps: [treemap], table: hierarchy()}
    ]

    # The first delivery runs every step; the answers are Operations.apply/4's.
    {answers, held} = Pipeline.run(pipeline(), layers, @context)
    assert Pipeline.last(held) == %{ran: 2, reused: 0}

    assert rows(answers) == [
             expected([filter], series(), @context),
             expected([treemap], hierarchy(), @context)
           ]

    # A render over the same delivery runs no step, at a fraction of the first run's work.
    {again, held} = Pipeline.run(held, layers, @context)
    assert Pipeline.last(held) == %{ran: 0, reused: 2}
    assert again == answers

    {first, _} = Work.gate(fn -> Pipeline.run(pipeline(), layers, @context) end)
    {render, _} = Work.gate(fn -> Pipeline.run(held, layers, @context) end)
    assert render * 4 < first, "a render cost #{render} reductions, the delivery #{first}"

    # A resize re-runs only the step that reads the frame.
    resized = %{frame: %{width: 400, height: 100, center: [200, 50]}}
    {answers, held} = Pipeline.run(held, layers, resized)
    assert Pipeline.last(held) == %{ran: 1, reused: 1}
    assert rows(answers) |> List.last() == expected([treemap], hierarchy(), resized)

    # A new delivery to the slot runs its steps again.
    more = Table.from!(Table.rows!(series()) ++ [%{"t" => @t0, "a" => 1, "b" => 1, "v" => 6}])
    {_answers, held} = Pipeline.run(held, [%{steps: [filter], table: more} | tl(layers)], resized)
    assert Pipeline.last(held) == %{ran: 1, reused: 1}

    # Two layers over stack(fields) of one slot run the stack once.
    shared = [
      %{steps: [stack, filter], table: series()},
      %{steps: [stack, %{filter | "value" => 4}], table: series()}
    ]

    {answers, held} = Pipeline.run(pipeline(), shared, @context)
    assert Pipeline.last(held) == %{ran: 3, reused: 1}
    assert hd(rows(answers)) == expected([stack, filter], series(), @context)

    # A step's fault stops only its layer, at its path; a refused node too.
    broken = [
      %{steps: [%{filter | "field" => "id", "test" => "present"}, treemap], table: cyclic()},
      %{steps: [filter], table: series()},
      %{steps: [%{"op" => "filter"}], table: series()}
    ]

    {[fault, ok, refused], _held} = Pipeline.run(pipeline(), broken, @context)

    assert fault ==
             {:error, [{[:layers, 0, :data, :steps, 1, "by"], {:hierarchy, {:cycle, "x"}}}]}

    assert {:ok, %Table{}} = ok
    assert refused == {:error, [{[:layers, 2, :data, :steps, 0, "field"], :required}]}

    # `now` is the surface's: a relative window reads the same rows on every run of one
    # delivery, and another now is another window.
    window = %{"op" => "window", "field" => "t", "from" => [10, "minute"]}
    now = Map.put(@context, :now, DateTime.add(@t0, 20 * 60, :second))

    {[{:ok, windowed}], held} =
      Pipeline.run(pipeline(), [%{steps: [window], table: series()}], now)

    assert Table.size(windowed) == 11

    {[{:ok, ^windowed}], held} = Pipeline.run(held, [%{steps: [window], table: series()}], now)
    assert Pipeline.last(held) == %{ran: 0, reused: 1}

    later = Map.put(@context, :now, DateTime.add(@t0, 30 * 60, :second))
    {[{:ok, moved}], held} = Pipeline.run(held, [%{steps: [window], table: series()}], later)
    assert Pipeline.last(held).ran == 1
    assert Table.rows!(moved) != Table.rows!(windowed)
  end

  test "two layers over one force graph read one simulation, warm on the next delivery" do
    flows =
      Table.from!([
        %{"s" => "a", "t" => "b"},
        %{"s" => "b", "t" => "c"},
        %{"s" => "c", "t" => "a"}
      ])

    force = %{"op" => "force", "fields" => ["s", "t"]}

    layers = [
      %{steps: [force], table: flows},
      %{steps: [Map.put(force, "output", "links")], table: flows}
    ]

    {[{:ok, nodes}, {:ok, links}], held} = Pipeline.run(pipeline(), layers, @context)
    at = Map.new(Table.rows!(nodes), &{&1["id"], {&1["x"], &1["y"]}})
    assert Enum.all?(Table.rows!(links), &(at[&1["source"]] == {&1["x0"], &1["y0"]}))

    # The next delivery's graph starts where the last one's was.
    grown = Table.from!(Table.rows!(flows) ++ [%{"s" => "a", "t" => "d"}])
    layers = Enum.map(layers, &%{&1 | table: grown})
    {[{:ok, warm}, {:ok, _}], _held} = Pipeline.run(held, layers, @context)
    {[{:ok, cold}, {:ok, _}], _held} = Pipeline.run(pipeline(), layers, @context)

    moved = fn table ->
      for %{"id" => id, "x" => x, "y" => y} <- Table.rows!(table), Map.has_key?(at, id) do
        {x0, y0} = at[id]
        :math.sqrt((x - x0) ** 2 + (y - y0) ** 2)
      end
      |> Enum.sum()
    end

    assert moved.(warm) < moved.(cold)
  end

  test "a pipeline answers every input: a bad registry, layer or context is a fault" do
    assert Pipeline.new(:nope) == {:error, [{[:registry], {:type, :registry}}]}
    assert Pipeline.run(pipeline(), :nope, %{}) == {:error, [{[:layers], {:type, :list}}]}
    assert Pipeline.run(:nope, [], %{}) == {:error, [{[:pipeline], {:type, :pipeline}}]}

    assert {[{:error, [{[:layers, 0], {:type, :layer}}]}], _} =
             Pipeline.run(pipeline(), [:x], %{})
  end

  # The statistics moved to macaw_data (spec/04 §7, spec/05 §5.1): no frame module defines
  # a quantile, median, mean, binning or aggregation of its own.
  test "no module under lib/macaw/frame defines a quantile, median, mean, bin or aggregate computation" do
    defining = ~r/\bdefp?\s+(quantile|median|mean|bin|bins|aggregate|percentile)s?\b/
    averaging = ~r/Enum\.sum\([^)]*\)\s*\/\s*(length|Enum\.count)\(/

    offenders =
      for path <- Path.wildcard("lib/macaw/frame/**/*.ex") ++ ["lib/macaw/frame.ex"],
          File.exists?(path),
          {line, n} <- path |> File.read!() |> String.split("\n") |> Enum.with_index(1),
          line =~ defining or line =~ averaging,
          do: "#{path}:#{n}: #{String.trim(line)}"

    assert offenders == []
  end
end
