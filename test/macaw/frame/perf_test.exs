defmodule Macaw.Frame.PerfTest do
  # The Frame's performance gates (spec/12 §2, §3, §5.2, §5.3, §5.6): compile once, read
  # columns, the viewport window, still renders and hooks computed on interest, over the
  # Frame's own fixtures (§1.3). Every count is a gate's (`Macaw.Frame.Test.Work.gate/2`,
  # two counts within 0.5 %, §1.2); the structural gates count calls
  # (`Macaw.Frame.Test.Trace`), so the module runs alone.
  use ExUnit.Case, async: false

  import Macaw.Frame.Test.Host

  alias Macaw.Data.{Delivery, Schema, Table}
  alias Macaw.Frame.{Fixtures, LayerKit, Value}
  alias Macaw.Frame.Document.{Apply, Compile}
  alias Macaw.Frame.Test.{A11y, Grid, LayerFixtures, Trace, Work}

  @moduletag :gate
  @moduletag timeout: 600_000

  @t0 ~U[2026-01-01 00:00:00Z]

  # The calls a tick never makes (§2): composition (the fragment stack, the use-site
  # flattening and the variables' resolution), validation, kind resolution and scale setup
  # from the frames' declarations.
  @composition [
    {Macaw.Layers.Fragment, :stack, 2},
    {Compile, :flatten, 2},
    {Apply, :variables, 2}
  ]
  @validation [{Macaw.Frame.Document, :validate, 1}, {Compile, :validate, 3}]
  @kinds [{Compile, :layers, 4}, {Macaw.Frame.Layers, :fetch, 2}]
  @scales [{Macaw.Frame.Scales, :nodes, 3}]

  @row_reads [{Table, :get, 2}, {Table, :rows, 1}]

  # The fixtures every gate runs over (spec/12 §1.3, spec/14 §1): the Frame's own set and
  # one per catalog fragment.
  defp fixtures, do: Fixtures.frame() ++ Fixtures.catalog()

  # A fixture's deliveries again: the same rows, a new delivery each.
  defp again(fixture) do
    Map.new(fixture.deliveries, fn {slot, delivery} ->
      {:ok, rows} = Delivery.rows(delivery)
      {slot, Delivery.new!(rows)}
    end)
  end

  defp delivered(value, deliveries),
    do: Enum.reduce(Enum.sort(deliveries), value, fn {s, d}, v -> Value.delivery(v, s, d) end)

  # -- §2 -----------------------------------------------------------------------------------

  # perf-compile-structural
  @tag verifies: ["spec/12-performance.md#perf-compile-structural"]
  test "delivery/3 and a render of every catalog fixture call no composition, validation, kind resolution or scale construction; size/2 calls no composition, validation or kind resolution",
    do: perf_compile_structural()

  defp perf_compile_structural do
    watched = @composition ++ @validation ++ @kinds ++ @scales

    for fixture <- fixtures() do
      # The tracer sees each of them where they belong: in init/2.
      {at_init, value} = Trace.count(fn -> value(fixture) end, watched)

      for mfa <-
            [{Compile, :validate, 3}, {Compile, :flatten, 2}, {Compile, :layers, 4}] ++ @scales,
          do: assert(at_init[mfa] >= 1, "#{fixture.name}: init/2 never calls #{inspect(mfa)}")

      deliveries = shifted(fixture)
      prepared = prepared(fixture)

      {ticked, _markup} =
        Trace.count(
          fn -> value |> delivered(deliveries) |> render(fixture, prepared: prepared) end,
          watched
        )

      assert Enum.all?(ticked, fn {_mfa, n} -> n == 0 end), "#{fixture.name}: #{inspect(ticked)}"

      {sized, _value} =
        Trace.count(
          fn -> Value.size(value, {520, 310}) end,
          @composition ++ @validation ++ @kinds
        )

      assert Enum.all?(sized, fn {_mfa, n} -> n == 0 end), "#{fixture.name}: #{inspect(sized)}"
    end
  end

  # Each slot's rows with every number moved by one and every time by a minute: new
  # content, so the delivery draws again.
  defp shifted(fixture) do
    Map.new(fixture.deliveries, fn {slot, delivery} ->
      {:ok, rows} = Delivery.rows(delivery)

      moved =
        for row <- rows do
          Map.new(row, fn
            {k, %DateTime{} = t} -> {k, DateTime.add(t, 60)}
            {k, n} when is_number(n) -> {k, n + 1}
            other -> other
          end)
        end

      {slot, Delivery.new!(moved)}
    end)
  end

  # {measured, pinned}: one delivery of each fixture's whole data again, counted on
  # 2026-11-17 (macaw_frame#61) at 700 × 450, and the bound a tenth above it (§1.2).
  @delivery_pins %{
    "line" => {2_062, 2_268},
    "line other data" => {2_062, 2_268},
    "two slots" => {3_051, 3_356},
    "area" => {2_062, 2_268},
    "bar" => {1_099, 1_209},
    "scatter" => {1_686, 1_855},
    "brush" => {2_062, 2_268},
    "synced" => {2_062, 2_268},
    "canvas" => {2_062, 2_268},
    "variable" => {2_062, 2_268},
    "polar" => {1_149, 1_264},
    "geographic" => {1_016, 1_118},
    "facet" => {2_127, 2_340},
    # A focus over its context through an adopted x, counted on 2026-12-04 (#146).
    "adopted" => {2_072, 2_279},
    # The catalog fixtures, counted on 2026-11-17 (macaw_frame#81) the same way.
    "charts.area" => {2_435, 2_679},
    "charts.bar" => {1_224, 1_347},
    "charts.bubble" => {2_621, 2_884},
    "charts.chord" => {1_730, 1_904},
    "charts.force_graph" => {1_378, 1_516},
    "charts.gauge" => {1_101, 1_212},
    "charts.grouped_bar" => {2_078, 2_286},
    "charts.heatmap" => {7_081, 7_790},
    "charts.horizontal_bar" => {1_218, 1_340},
    "charts.line" => {4_938, 5_432},
    "charts.pack" => {2_660, 2_927},
    "charts.partition" => {2_660, 2_927},
    "charts.percentile_band" => {8_170, 8_987},
    "charts.pie" => {1_225, 1_348},
    "charts.radar" => {2_128, 2_341},
    "charts.rose" => {1_504, 1_655},
    "charts.sankey" => {1_830, 2_014},
    "charts.scatter" => {4_380, 4_818},
    "charts.sparkline" => {4_252, 4_678},
    "charts.stacked_area" => {3_597, 3_957},
    "charts.stacked_bar" => {1_881, 2_070},
    "charts.status_timeline" => {5_418, 5_960},
    "charts.tree" => {2_660, 2_927},
    "charts.treemap" => {2_660, 2_927},
    "maps.contour" => {13_363, 14_700},
    "maps.density" => {15_415, 16_957},
    "maps.hexbin" => {12_701, 13_972},
    "maps.map" => {2_887, 3_176},
    "maps.points" => {2_887, 3_176},
    "maps.tiles" => {2_887, 3_176},
    "maps.voronoi" => {2_887, 3_176},
    # The second cut's fragments, counted on 2026-11-17 (macaw_frame#89).
    "charts.violin" => {6_655, 7_321},
    "charts.density" => {4_606, 5_067},
    "charts.error_bars" => {1_894, 2_083},
    "charts.funnel" => {1_238, 1_362},
    "charts.bullet" => {2_513, 2_764},
    "charts.calendar_heatmap" => {5_951, 6_546},
    "charts.slope" => {1_626, 1_789},
    "charts.dumbbell" => {1_633, 1_796},
    "charts.parallel" => {3_106, 3_417},
    # The second cut's blocked fragments, counted on 2026-11-17 (macaw_frame#96).
    "charts.boxplot" => {6_559, 7_215},
    "charts.candlestick" => {7_974, 8_772},
    "charts.waterfall" => {1_336, 1_470},
    "charts.ridgeline" => {10_832, 11_916},
    "maps.choropleth" => {6_926, 7_619},
    "maps.route" => {5_119, 5_631},
    "maps.flows" => {5_016, 5_518},
    "maps.clusters" => {12_702, 13_972},
    # The diagrams' fixtures, counted on 2026-11-17 (macaw_frame#90) at 700 × 450.
    "diagrams.flowchart" => {6_210, 6_831},
    "diagrams.sequence" => {4_369, 4_806},
    "diagrams.state" => {6_752, 7_428},
    "diagrams.class" => {6_532, 7_186},
    "diagrams.er" => {6_591, 7_251},
    "diagrams.gantt" => {3_607, 3_968},
    "diagrams.timeline" => {1_700, 1_870},
    # A page's data flow, counted on 2026-11-19 (macaw_frame#115) at 700 × 450.
    "diagrams.page_flow" => {4_198, 4_618}
  }

  # perf-compile-cost
  @tag verifies: ["spec/12-performance.md#perf-compile-cost"]
  test "a delivery of each catalog fixture is within its pinned bound and under a third of init/2 on the same data",
    do: perf_compile_cost()

  # Every fixture has its pin; each fixture's own count is its test below (§1.2).
  defp perf_compile_cost do
    assert Map.keys(@delivery_pins) |> Enum.sort() ==
             fixtures() |> Enum.map(& &1.name) |> Enum.sort()
  end

  for %{name: name} <- Fixtures.frame() ++ Fixtures.catalog() do
    @name name
    # perf-compile-cost
    @tag verifies: ["spec/12-performance.md#perf-compile-cost"]
    test "a delivery of each catalog fixture is within its pinned bound and under a third of init/2 on the same data: #{name}" do
      fixture = fixture(@name)
      context = context(fixture, size: {700, 450})
      {init, value} = Work.gate(fn -> Macaw.Frame.init(settings(fixture), context) end)
      value = delivered(value, fixture.deliveries)
      deliveries = again(fixture)
      {count, again} = Work.gate(fn -> delivered(value, deliveries) end)
      assert Map.has_key?(@delivery_pins, @name), "#{@name}: no pin; measured #{count}"
      {measured, pin} = @delivery_pins[@name]

      assert again.faults == []
      assert count <= pin, "#{@name}: #{count} over the pin #{pin} (measured #{measured})"
      assert count < init / 3, "#{@name}: a delivery #{count}, init/2 #{init}"
    end
  end

  # -- §3 -----------------------------------------------------------------------------------

  # perf-columns-structural
  @tag verifies: ["spec/12-performance.md#perf-columns-structural"]
  test "no catalog fixture and no kit fixture of any registered kind calls Table.get/2 or Table.rows/1 during a delivery or a render",
    do: perf_columns_structural()

  defp perf_columns_structural do
    for fixture <- fixtures() do
      value = Macaw.Frame.init(settings(fixture), context(fixture))
      deliveries = packed(fixture)
      prepared = prepared(fixture)

      {reads, _markup} =
        Trace.count(
          fn -> value |> delivered(deliveries) |> render(fixture, prepared: prepared) end,
          @row_reads
        )

      assert Enum.all?(reads, fn {_mfa, n} -> n == 0 end), "#{fixture.name}: #{inspect(reads)}"
    end

    # The layer kit's own check (spec/04 §3), over every registered kind's fixtures.
    for {name, module} <- Macaw.Frame.__registry__().layers do
      assert LayerKit.check(:columns, module, fixtures: LayerFixtures.of(name)) == [], name
    end

    # And the seam it rests on (spec/05 §4.2): no module of the Frame but the one column
    # accessor decodes a column.
    assert column_readers() == ["lib/macaw/frame/columns.ex"]
  end

  # A fixture's deliveries packed, as a source delivers them (§1.3): packing a row list is
  # the source's edge (`Table.from/2` reads its rows), not a row read of a table.
  defp packed(fixture) do
    Map.new(fixture.deliveries, fn {slot, delivery} ->
      {:ok, table} = Delivery.table(delivery, [])
      {slot, Delivery.new!(table)}
    end)
  end

  # The files under lib/macaw/frame whose code calls `Macaw.Data.Table.column/2`, by any
  # alias, called, piped or captured.
  defp column_readers do
    for file <- Path.wildcard("lib/macaw/frame/**/*.ex"),
        {:ok, ast} = Code.string_to_quoted(File.read!(file)),
        reads_column?(ast),
        do: file
  end

  defp reads_column?(ast) do
    {_ast, found} =
      Macro.prewalk(ast, {%{}, false}, fn
        {:alias, _, [{:__aliases__, _, [:Macaw, :Data, :Table]}]} = node, {aliases, found} ->
          {node, {Map.put(aliases, [:Table], true), found}}

        {:alias, _, [{:__aliases__, _, [:Macaw, :Data, :Table]}, [as: {:__aliases__, _, as}]]} =
            node,
        {aliases, found} ->
          {node, {Map.put(aliases, as, true), found}}

        {:alias, _, [{{:., _, [{:__aliases__, _, [:Macaw, :Data]}, :{}]}, _, names}]} = node,
        {aliases, found} ->
          table? = Enum.any?(names, &match?({:__aliases__, _, [:Table]}, &1))
          {node, {if(table?, do: Map.put(aliases, [:Table], true), else: aliases), found}}

        {{:., _, [{:__aliases__, _, parts}, :column]}, _, _args} = node, {aliases, found} ->
          {node,
           {aliases, found or parts == [:Macaw, :Data, :Table] or Map.has_key?(aliases, parts)}}

        node, acc ->
          {node, acc}
      end)

    elem(found, 1)
  end

  defp line_table(from, n) do
    Table.new!([
      {"x", :number, Enum.to_list(from..(from + n - 1))},
      {"y", :number, for(i <- from..(from + n - 1), do: rem(i * 37, 101) * 1.0)}
    ])
  end

  # perf-columns-linear
  @tag verifies: ["spec/12-performance.md#perf-columns-linear"]
  test "a line layer's delivery over 100,000 rows counts at most 10.5 times its delivery over 10,000",
    do: perf_columns_linear()

  defp perf_columns_linear do
    count = fn n ->
      value = A11y.value(A11y.line_design(), %{"s" => line_table(0, n)})
      next = Delivery.new!(line_table(1, n))
      {count, moved} = Work.gate(fn -> Value.delivery(value, "s", next) end)
      assert moved.faults == []
      count
    end

    small = count.(10_000)
    large = count.(100_000)

    # Measured 2026-11-17: 1,651,557 at 10,000 rows and 15,513,624 at 100,000, 9.39 times.
    assert large <= 10.5 * small, "100,000 rows #{large}, 10,000 rows #{small}"
  end

  # -- §5.2 ---------------------------------------------------------------------------------

  # The scrolling line (§5.2): a viewport over the `:time` x of a 140 × 100 plot with ten
  # x ticks, its span `span` seconds, over a holding of `n` rows one second apart. The
  # viewport is the Frame's window (spec/05 §8.2); a number x has none until the window
  # widens (macaw#340, spec/05 §9).
  defp scrolling(span, n) do
    design = %{
      slots: %{"s" => %{fields: ["t", "v"]}},
      frames: %{
        "main" => %{
          kind: "cartesian",
          margin: %{top: 0, right: 10, bottom: 20, left: 30},
          viewport: %{scale: "x", span: span},
          scales: %{"x" => %{kind: :time}, "y" => %{kind: :linear, domain: [0, 100]}},
          axes: [%{scale: "x", side: :bottom, ticks: 10}]
        }
      },
      layers: [%{kind: "line", data: "s", channels: %{"x" => "t", "y" => "v"}}]
    }

    schema = Schema.new!(%{"t" => %{type: :time, window: true}, "v" => %{type: :number}})

    context =
      context(%{bindings: %{"s" => %{"t" => "t", "v" => "v"}}, schemas: %{"s" => schema}},
        size: {180, 120}
      )

    value = Macaw.Frame.init(%{"design" => design}, context)
    {Value.delivery(value, "s", Delivery.new!(holding(0, n))), Delivery.new!(holding(1, n))}
  end

  defp holding(from, n) do
    Table.new!(
      [
        {"t", :time, for(i <- from..(from + n - 1), do: DateTime.add(@t0, i))},
        {"v", :number, for(i <- from..(from + n - 1), do: rem(i * 37, 101))}
      ],
      origin: %{source: "cpu", resolution: 1, window: "t"}
    )
  end

  # perf-viewport-window
  @tag verifies: ["spec/12-performance.md#perf-viewport-window"]
  test "a delivery over a window sixteen times larger, with sixteen times the rows, adds under 60,000 reductions",
    do: perf_viewport_window()

  defp perf_viewport_window do
    tick = fn span, n ->
      {first, next} = scrolling(span, n)
      {count, moved} = Work.gate(fn -> Value.delivery(first, "s", next) end)
      words = Work.words(fn -> Value.delivery(first, "s", next) end)
      [layer] = moved.drawing.layers
      assert moved.faults == [] and Table.size(layer.table) == span + 1
      {count, words}
    end

    {narrow, narrow_words} = tick.(200, 280)
    {wide, wide_words} = tick.(3_200, 4_480)

    # spec/12 §5.2 holds what the window adds under 60,000 reductions (visualize: 44,000
    # to 47,000 on a tick of about 52,000). On the packed path (macaw_frame#62) the window
    # column is read where it lies, mapped to pixel binaries in one pass, gap-broken,
    # reduced by M4 and summarized over the binaries, and the line's path is written from
    # M4's points. Measured 2026-11-17: 48,084 at 200 seconds over 280 rows and 90,383 at
    # 3,200 over 4,480, so 42,299 more (879,918 before #62, every time decoded to a
    # DateTime a row).
    assert wide - narrow < 60_000,
           "a 16× window adds #{wide - narrow} (#{narrow} → #{wide}; measured 42,299)"

    # What it allocates, pinned a tenth above the measured: 79,586 heap words and 190,845,
    # so 111,259 more, about 37 a row the window adds (282,000, 94 a row, before the binary
    # loops reused their match contexts). The pixel binaries lie off the heap; what is left
    # a row is a float or a microsecond boxed as a loop reads it, so it is pinned as a
    # regression bound rather than held to the output's pixels.
    assert wide_words - narrow_words <= 122_400,
           "a 16× window allocates #{wide_words - narrow_words} more words (measured 111,259)"
  end

  # -- §5.3 ---------------------------------------------------------------------------------

  # The still scenes (§1.3): every fixture of the Frame, the two grids and the scrolling
  # line, each with its cost class.
  defp stills do
    frames = for f <- fixtures(), do: {f.name, Map.get(f, :cost, :light)}
    frames ++ [{"grid 50 x 50", :light}, {"grid 16 x 30", :light}, {"scrolling line", :light}]
  end

  # One still render: init/2, the deliveries and a socketless render at 700 × 450.
  defp still("grid " <> size) do
    [rows, cols] = size |> String.split(" x ") |> Enum.map(&String.to_integer/1)
    {before, _now} = Grid.move(rows, cols)

    fn ->
      rows
      |> Grid.settings(cols)
      |> Macaw.Frame.init(Grid.context(rows, cols, mode: :socketless))
      |> Value.delivery("cells", before)
      |> Grid.render()
    end
  end

  defp still("scrolling line") do
    fn ->
      {value, _next} = scrolling(3_200, 4_480)
      render(value, %{settings: value.settings}, mode: :socketless)
    end
  end

  defp still(name) do
    fixture = fixture(name)

    fn ->
      context = context(fixture, size: {700, 450}, mode: :socketless)

      settings(fixture)
      |> Macaw.Frame.init(context)
      |> delivered(fixture.deliveries)
      |> render(fixture)
    end
  end

  # perf-still-rule
  @tag verifies: ["spec/12-performance.md#perf-still-rule"]
  test "each catalog fixture's still render counts within 4,000,000 reductions, a heavy one within 40,000,000 and over 4,000,000, one test per fixture",
    do: perf_still_rule()

  # Each scene's count is its own test below; here, that every scene has one class.
  defp perf_still_rule do
    assert Enum.all?(stills(), fn {_name, cost} -> cost in [:light, :heavy] end)
    assert length(stills()) == length(fixtures()) + 3
  end

  for {name, cost} <-
        [
          {"line", :light},
          {"line other data", :light},
          {"two slots", :light},
          {"area", :light},
          {"bar", :light},
          {"scatter", :light},
          {"brush", :light},
          {"synced", :light},
          {"canvas", :light},
          {"variable", :light},
          {"polar", :light},
          {"geographic", :light},
          {"facet", :light},
          {"grid 50 x 50", :light},
          {"grid 16 x 30", :light},
          {"scrolling line", :light}
        ] ++ for(f <- Fixtures.catalog(), do: {f.name, f.cost}) do
    @name name
    @cost cost
    # perf-still-rule
    @tag verifies: ["spec/12-performance.md#perf-still-rule"]
    test "each catalog fixture's still render counts within 4,000,000 reductions, a heavy one within 40,000,000 and over 4,000,000, one test per fixture: #{name}" do
      assert {@name, @cost} in stills()
      {count, markup} = Work.gate(still(@name))
      assert markup =~ "<svg"

      case @cost do
        :light ->
          assert count <= 4_000_000, "#{@name}: #{count} reductions, over 4,000,000"

        :heavy ->
          assert count > 4_000_000 and count <= 40_000_000,
                 "#{@name} is heavy: #{count} reductions, not within (4,000,000, 40,000,000]"
      end
    end
  end

  # -- §5.6 ---------------------------------------------------------------------------------

  defp long_line(n), do: A11y.value(A11y.line_design(), %{"s" => line_table(0, n)})

  # The crosshair's array builder in this package (the cartesian model's data arrays,
  # spec/03 §6.5) and the keyboard's reach (spec/11 §5).
  @hooks [
    {Macaw.Frame.Coordinates.Cartesian, :series, 2},
    {Macaw.Frame.Reach, :new, 2}
  ]

  # perf-hooks-unarmed
  @tag verifies: ["spec/12-performance.md#perf-hooks-unarmed"]
  test "a delivery and render of a 50,000-row line with no hook interest calls neither the crosshair array builder nor the keyboard reach",
    do: perf_hooks_unarmed()

  defp perf_hooks_unarmed do
    value = long_line(50_000)
    next = Delivery.new!(line_table(1, 50_000))

    {calls, markup} =
      Trace.count(fn -> value |> Value.delivery("s", next) |> A11y.render() end, @hooks)

    assert markup =~ "<svg"
    assert Enum.all?(calls, fn {_mfa, n} -> n == 0 end), inspect(calls)

    # Armed, the reach is indexed: the tracer sees it.
    {_answer, armed} = Macaw.Frame.request(value, {"arm", nil})
    {calls, _value} = Trace.count(fn -> Value.delivery(armed, "s", next) end, @hooks)
    assert calls[{Macaw.Frame.Reach, :new, 2}] == 1
  end

  # perf-hooks-armed
  @tag verifies: ["spec/12-performance.md#perf-hooks-armed"]
  test "on a 50,000-row line a followed keyboard point costs under 300,000 reductions a frame and one answer under 2,000, and crosshair and keyboard armed together add under 1,000,000 to the unarmed delivery",
    do: perf_hooks_armed()

  defp perf_hooks_armed do
    value = long_line(50_000)
    next = Delivery.new!(line_table(1, 50_000))
    {_answer, armed} = Macaw.Frame.request(value, {"arm", nil})

    {_answer, standing} =
      Macaw.Frame.request(armed, {"key", %{"from" => nil, "moves" => ["last"], "seq" => 1}})

    assert %{at: {0, 49_999}} = standing.keyboard

    # The frame's following: the reach indexed again over the new drawing and the point
    # stood on found in it (spec/11 §5.4).
    moved = Value.delivery(standing, "s", next)

    {followed, _value} =
      Work.gate(fn -> Macaw.Frame.Keyboard.follow(standing, %{moved | keyboard: nil}) end)

    assert followed < 300_000, "#{followed} reductions to follow a point"

    {answer, _answered} =
      Work.gate(fn ->
        Macaw.Frame.request(
          moved,
          {"key", %{"from" => [0, 25_000], "moves" => ["next"], "seq" => 2}}
        )
      end)

    assert answer < 2_000, "#{answer} reductions an answer"

    # Armed against unarmed: what the hooks add to a delivery. The crosshair's arrays are
    # written by `Macaw.Frame.Hooks.Crosshair` with its hook (proposal #12); until then
    # the keyboard is the one hook a Frame arms here, and its addition is the whole.
    {unarmed, _} = Work.gate(fn -> Value.delivery(value, "s", next) end)
    {both, _} = Work.gate(fn -> Value.delivery(standing, "s", next) end)

    # Measured 2026-11-17: 7,811,547 unarmed and 7,965,397 armed, 153,850 added.
    assert both - unarmed < 1_000_000, "armed adds #{both - unarmed} (#{unarmed} → #{both})"
  end
end
