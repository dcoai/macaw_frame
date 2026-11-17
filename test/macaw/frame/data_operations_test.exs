defmodule Macaw.Frame.DataOperationsTest do
  # Operations and spatial work (spec/05 §5): data steps run through macaw_data's
  # operations, spatial steps as the frame's transforms, the per-chunk cache the value
  # carries, and shared work as a derived source. Counts calls, so it runs alone.
  use ExUnit.Case, async: false

  import Macaw.Frame.Test.Host

  alias Macaw.Data.{Delivery, Derived, Operations, Schema, Stack, Table}
  alias Macaw.Data.Derived.{Engine, Sandbox}
  alias Macaw.Data.Operations.Cache
  alias Macaw.Data.Table.Chunk
  alias Macaw.Frame.{Columns, Layers, Pipeline, Value}
  alias Macaw.Frame.Test.{Trace, Page}

  @t0 ~U[2026-01-01 00:00:00Z]
  @context %{frame: %{width: 200, height: 100, center: [100, 50]}, now: ~U[2026-01-01 12:00:00Z]}

  defp registry do
    {:ok, registry} = Layers.operations([])
    registry
  end

  defp at(s), do: DateTime.add(@t0, s, :second)

  defp table do
    rows =
      for i <- 0..39,
          do: %{
            "t" => at(i * 1200),
            "n" => i,
            "v" => rem(i * 7, 11),
            "w" => rem(i * 3, 5),
            "k" => Enum.at(["a", "b", "c"], rem(i, 3))
          }

    {:ok, table} = Table.from(rows)
    table
  end

  # data-operations-line-rule
  @tag verifies: ["spec/05-data-and-state.md#data-operations-line-rule"]
  test "every data step of the table, written in a layer's pipeline, runs through Macaw.Data.Operations and answers the table the operation answers on the same node; every spatial step is a registered transform declaring its need, and a derived source's function naming one is refused at its line",
    do: data_operations_line_rule()

  defp data_operations_line_rule do
    registry = registry()
    table = table()

    data = [
      %{"op" => "filter", "field" => "v", "test" => :gt, "value" => 3},
      %{"op" => "sort", "field" => "v", "order" => :descending},
      %{"op" => "take", "n" => 5},
      %{"op" => "window", "field" => "t", "from" => [4, :hour]},
      %{"op" => "lttb", "n" => 10, "fields" => ["n", "v"]},
      %{"op" => "m4", "width" => 5, "fields" => ["n", "v"]},
      %{"op" => "fold", "fields" => ["v", "w"]},
      %{"op" => "bin", "field" => "v"},
      %{"op" => "sum", "field" => "v", "by" => "k"},
      %{"op" => "aggregate", "field" => "v", "fn" => "mean", "by" => "k"},
      %{"op" => "spectrum", "field" => "v", "time" => "t", "samples" => 32},
      %{"op" => "stack", "fields" => ["v", "w"]}
    ]

    for node <- data do
      {:ok, module} = Operations.transform(registry, node["op"])
      assert module.needs() == [], node["op"]
      direct = Operations.apply(registry, [node], table, @context)

      {[through], _pipeline} =
        Pipeline.run(Pipeline.new(registry), [%{steps: [node], table: table}], @context)

      case direct do
        {:ok, answer} ->
          assert {:ok, laid} = through, node["op"]
          assert Table.equal?(laid, answer), node["op"]

        {:error, _faults} ->
          assert {:error, _} = through, node["op"]
      end
    end

    # The frame computes no statistic of its own.
    for file <- Path.wildcard("lib/macaw/frame/**/*.ex") do
      refute File.read!(file) =~ ~r/def (quantile|median|mean|percentile)\(/, file
    end

    # Every spatial step is a registered transform declaring its need; from a derived
    # source's function, which has no frame, naming one is refused at its line.
    for op <-
          ~w(tree cluster pack partition treemap chord sankey force contour density_2d hexbin delaunay voronoi projection) do
      {:ok, module} = Operations.transform(registry, op)
      assert module in Macaw.Frame.Package.__members__()
      assert [need] = module.needs()

      source = """
      fn %{hosts: rows} ->
        Macaw.Data.Ops.transform!(rows, "#{op}", %{})
      end
      """

      assert {:error, [{2, {:needs, ^op, ^need}}]} = Sandbox.check(source, operations: registry)
    end
  end

  defp series_design(steps, channels \\ %{"x" => "t", "y" => "v"}) do
    %{
      slots: %{"s" => %{fields: ["t", "v", "n"]}},
      frames: %{
        "main" => %{
          kind: "cartesian",
          margin: %{top: 10, right: 20, bottom: 10, left: 40},
          scales: %{"x" => %{kind: :time}, "y" => %{kind: :linear}}
        }
      },
      layers: [%{kind: "line", data: %{slot: "s", steps: steps}, channels: channels}]
    }
  end

  defp schemas(window_type \\ :time) do
    %{
      "s" =>
        Schema.new!(%{
          "t" => %{type: window_type, window: true},
          "v" => %{type: :number},
          "n" => %{type: :number}
        })
    }
  end

  defp start(design, size \\ {560, 200}, schemas \\ schemas()) do
    context =
      context(%{bindings: %{"s" => %{"t" => "t", "v" => "v", "n" => "n"}}, schemas: schemas},
        size: size
      )

    Macaw.Frame.init(%{"design" => design}, context)
  end

  # data-steps-rule
  @tag verifies: ["spec/05-data-and-state.md#data-steps-rule"]
  test "a pipeline's nodes are checked once at init and a delivery runs none of the checks; a step refusing its input (a window over a column of no time) is a fault at the layer's step path with the drawing kept; m4 with width plot resolves to the layer's plot width",
    do: data_steps_rule()

  defp data_steps_rule do
    rows = for i <- 0..2999, do: %{"t" => at(i), "v" => rem(i * 37, 101), "n" => i}
    design = series_design([%{op: "m4", width: "plot", fields: ["t", "v"]}])

    {init_calls, value} =
      Trace.count(fn -> start(design) end, [{Operations, :validate, 3}])

    assert init_calls[{Operations, :validate, 3}] >= 1

    {calls, delivered} =
      Trace.count(fn -> Value.delivery(value, "s", Delivery.new!(rows)) end, [
        {Operations, :validate, 3}
      ])

    assert calls[{Operations, :validate, 3}] == 0
    assert delivered.faults == []

    # m4 with width "plot" is the layer's plot width: 560 less the margins, 500.
    [drawn] = delivered.drawing.layers

    {:ok, by_width} =
      Operations.apply(
        registry(),
        [%{"op" => "m4", "width" => 500, "fields" => ["t", "v"]}],
        delivered.slots["s"].table,
        %{}
      )

    assert Table.equal?(drawn.table, by_width)

    # A window over a column of no time refuses its input: a fault at the layer's step
    # path, the drawing kept.
    windowed = series_design([%{op: "window", field: "n", from: [1, :day]}])
    timed = for i <- 0..9, do: %{"t" => at(i), "v" => i, "n" => DateTime.add(@t0, -i - 1)}

    held =
      start(
        windowed,
        {560, 200},
        schemas(:time)
        |> Map.put(
          "s",
          Schema.new!(%{
            "t" => %{type: :time, window: true},
            "v" => %{type: :number},
            "n" => %{type: :time}
          })
        )
      )
      |> Value.delivery("s", Delivery.new!(timed))

    assert [%{table: kept}] = held.drawing.layers
    assert Table.size(kept) == 10
    assert held.faults == []
    texts = for i <- 0..9, do: %{"t" => at(i), "v" => i, "n" => "row #{i}"}
    good = Value.delivery(held, "s", Delivery.new!(texts))
    assert [{["design", :layers, 0, :data, :steps, 0 | _], _reason} | _] = good.faults
    assert good.drawing == held.drawing
  end

  # data-spatial-rule
  @tag verifies: ["spec/05-data-and-state.md#data-spatial-rule"]
  test "each spatial member declares its need, is refused without it, and lays out its fixture as the Macaw.Draw layout it calls; a stacked area's baselines equal Macaw.Data.Stack.generate/2's over the same series under every order and offset; two layers over one force graph read one simulation",
    do: data_spatial_rule()

  defp data_spatial_rule do
    registry = registry()

    hierarchy = [
      %{"id" => "r", "parent" => nil, "v" => nil},
      %{"id" => "a", "parent" => "r", "v" => 2},
      %{"id" => "b", "parent" => "r", "v" => 3}
    ]

    # Refused without its need, laid out with it as the Macaw.Draw layout it calls.
    for op <- ~w(tree cluster pack partition treemap) do
      node = %{"op" => op, "field" => "v"}
      assert {:error, faults} = Operations.validate(registry, [node], %{})
      assert {[0, "op"], {:needs, :frame}} in faults
      assert {:ok, laid} = Operations.apply(registry, [node], hierarchy, @context)
      assert Table.size(laid) == 3
    end

    {:ok, root, []} =
      Macaw.Draw.Layout.Hierarchy.stratify(
        Enum.map(hierarchy, & &1["id"]),
        Enum.map(hierarchy, & &1["parent"]),
        []
      )

    root =
      Macaw.Draw.Layout.Hierarchy.sum(root, fn node -> Enum.at(hierarchy, node.data)["v"] || 0 end)

    {:ok, treemap} = Macaw.Draw.Layout.Treemap.new(size: [200, 100])
    laid_out = Macaw.Draw.Layout.Treemap.generate(treemap, root)

    {:ok, stepped} =
      Operations.apply(registry, [%{"op" => "treemap", "field" => "v"}], hierarchy, @context)

    by_id = Map.new(Enum.zip(Columns.read(stepped, "id"), Columns.read(stepped, "x0")))

    for node <- Macaw.Draw.Layout.Hierarchy.descendants(laid_out) do
      assert_in_delta by_id[node.id], node.x0, 1.0e-9
    end

    # A stacked area's baselines are Macaw.Data.Stack.generate/2's under every order and
    # offset: the step and the routine are one.
    series =
      for i <- 0..5, do: %{"a" => rem(i * 3, 5) + 1, "b" => rem(i * 7, 4) + 1, "c" => i + 1}

    # The step's orders by the routine's names (`:appearance` is the step's own reading
    # of a key order, handed to the routine as one).
    orders = [
      none: :none,
      ascending: :ascending,
      descending: :descending,
      inside_out: :insideout,
      reverse: :reverse
    ]

    for {order, routine} <- orders,
        offset <- [:none, :expand, :silhouette, :wiggle, :diverging] do
      node = %{"op" => "stack", "fields" => ["a", "b", "c"], "order" => order, "offset" => offset}

      stack =
        Stack.new() |> Stack.keys(["a", "b", "c"]) |> Stack.order(routine) |> Stack.offset(offset)

      {:ok, stacked} = Operations.apply(registry, [node], series, %{})
      {:ok, generated} = Stack.generate(stack, series)

      baselines =
        for %{key: key, points: points} <- generated,
            %{y0: y0, y1: y1} <- points,
            do: {key, y0, y1}

      laid =
        Enum.zip([
          Columns.read(stacked, "key"),
          Columns.read(stacked, "y0"),
          Columns.read(stacked, "y1")
        ])

      assert Enum.sort(laid) == Enum.sort(baselines), inspect({order, offset})
    end

    # Two layers over one force graph read one simulation.
    force = %{op: "force", fields: ["s", "t"]}

    design = %{
      slots: %{"links" => %{fields: ["s", "t"]}},
      frames: %{
        "main" => %{
          kind: "cartesian",
          scales: %{"x" => %{kind: :linear}, "y" => %{kind: :linear}}
        }
      },
      layers: [
        %{
          kind: "circle",
          data: %{slot: "links", steps: [force]},
          channels: %{"x" => "x", "y" => "y"}
        },
        %{
          kind: "text",
          data: %{slot: "links", steps: [force]},
          channels: %{"x" => "x", "y" => "y", "value" => "id"}
        }
      ]
    }

    links = Delivery.new!([%{"s" => "a", "t" => "b"}, %{"s" => "b", "t" => "c"}])

    value =
      Macaw.Frame.init(
        %{"design" => design},
        context(fixture("line"), bindings: %{}, schemas: %{})
      )

    value = Value.delivery(value, "links", links)
    assert value.faults == []
    assert map_size(value.layouts) == 1
    [circles, labels] = value.drawing.layers
    assert Columns.read(circles.table, "x") == Columns.read(labels.table, "x")
  end

  defp chunk(k) do
    first = k * Table.chunk_rows()
    last = first + Table.chunk_rows() - 1

    {:ok, table} =
      Table.new([
        {"t", :time, for(i <- first..last, do: at(i))},
        {"v", :number, for(i <- first..last, do: rem(i * 37, 101))},
        {"n", :number, for(i <- first..last, do: i)}
      ])

    table
  end

  defp appended(table, k) do
    {:ok, table} = Table.append(table, chunk(k))
    Table.trim(table, Table.chunk_rows())
  end

  # data-cache-rule
  @tag verifies: ["spec/05-data-and-state.md#data-cache-rule"]
  test "over a 50,000-row holding with one chunk appended per delivery, each delivery reuses every unchanged chunk's part and computes only the new chunk's, its layers' rows equal a run without a cache, and the cache holds no part of a chunk that left the table; a resize keeps the parts",
    do: data_cache_rule()

  # Six chunks of 8,192 rows, 49,152 rows: the holding's whole chunks, each delivery
  # appending one and trimming the oldest.
  defp data_cache_rule do
    design = series_design([%{op: "m4", width: 400, fields: ["t", "v"]}])
    holding = Enum.reduce(1..5, chunk(0), fn k, t -> elem(Table.append(t, chunk(k)), 1) end)
    assert Table.size(holding) == 49_152

    first = Value.delivery(start(design), "s", Delivery.new!(holding))
    assert first.cache.cache.last == %{computed: 6, updated: 0, reused: 0}

    {last, _table} =
      Enum.reduce(6..8, {first, holding}, fn k, {value, table} ->
        table = appended(table, k)
        value = Value.delivery(value, "s", Delivery.new!(table))
        assert value.cache.cache.last == %{computed: 1, updated: 0, reused: 5}

        # The layer's rows equal a run with no cache.
        cold = Value.delivery(start(design), "s", Delivery.new!(table))
        [warm_layer] = value.drawing.layers
        [cold_layer] = cold.drawing.layers
        assert Table.equal?(warm_layer.table, cold_layer.table)

        # No part of a chunk that left the table.
        ids = MapSet.new(Table.chunks(table), fn {chunk, _f, _n} -> Chunk.id(chunk) end)

        assert Enum.all?(Map.keys(value.cache.cache.parts), fn {id, _v, _k} ->
                 MapSet.member?(ids, id)
               end)

        assert Cache.size(value.cache.cache) == 6
        {value, table}
      end)

    # A resize keeps the parts.
    resized = Value.size(last, {700, 300})
    assert resized.cache.cache.parts == last.cache.cache.parts
  end

  # data-derived-rule
  @tag verifies: ["spec/05-data-and-state.md#data-derived-rule"]
  test "a slot bound to a derived source draws its output; two Frames over one derived source cost one evaluation per pulse; a joined field is styled by name; a derived source whose function reads a variable is refused by its checker",
    do: data_derived_rule()

  defp data_derived_rule do
    hosts =
      Schema.new!(%{
        "t" => %{type: :time, window: true},
        "host" => %{type: :category},
        "cpu" => %{type: :number}
      })

    trend =
      Derived.new!(
        id: :trend,
        from: [hosts: nil],
        schema: %{
          t: %{type: :time, window: true},
          v: %{type: :number},
          health: %{type: :category}
        },
        elixir: """
        fn %{hosts: rows} ->
          Enum.map(rows, fn r -> %{t: r.t, v: r.cpu * 2, health: if(r.cpu > 5, do: "warn", else: "ok")} end)
        end
        """
      )

    {:ok, engine} = Engine.new(%{["trend"] => trend}, sources: [:hosts], debounce: 0)
    rows = for i <- 0..9, do: %{"t" => at(i * 60), "host" => "a", "cpu" => i}

    engine =
      Engine.push(engine, %{hosts: Delivery.new!(rows)}, %{hosts: hosts}, 0) |> Engine.run(0)

    assert Engine.runs(engine) |> Map.values() |> Enum.sum() == 1
    output = Engine.outputs(engine)[["trend"]]
    [schema] = Map.values(Engine.schemas(engine))

    # A joined field styled by name: a style entry reading the derived source's field.
    design =
      series_design([])
      |> put_in([:slots, "s", :fields], ["t", "v", "health"])
      |> put_in([:layers, Access.at(0)], %{
        kind: "symbol",
        data: "s",
        channels: %{"x" => "t", "y" => "v"},
        style: %{fill: {:field, "health"}}
      })

    cell = %{
      module: Macaw.Frame,
      settings: %{"design" => design},
      slots: %{"s" => %{source: "trend", fields: %{"t" => "t", "v" => "v", "health" => "health"}}}
    }

    {:ok, table} = Delivery.table(output)

    page =
      Page.new(
        sources: %{"trend" => %{schema: schema, table: table}},
        cells: %{"a" => cell, "b" => cell}
      )
      |> Page.start()

    # Two Frames over one derived source: one evaluation this pulse, one fetch of it.
    assert [%{readers: 2}] = Page.fetches(page, "trend")
    assert page.values["a"].faults == []
    assert Columns.read(page.values["a"].slots["s"].table, "v") == Enum.map(0..9, &(&1 * 2))
    # The derived source's field is read by its name where the style binds it.
    assert page.values["a"].drawing.svg =~ ~s(data-mw-cue="health")
    assert page.values["a"].drawing.svg =~ ~s(fill="warn")

    # A derived source whose function reads a variable is refused by its checker.
    assert {:error, [{1, {:undefined_variable, "threshold"}}]} =
             Sandbox.check(~s|fn %{hosts: rows} -> Enum.filter(rows, & &1.cpu > threshold) end|)
  end
end
