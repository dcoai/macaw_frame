defmodule Macaw.Frame.DataBudgetTest do
  # Budgets from pixel extent (spec/05 §2): Macaw.Frame.Budget through the Frame's
  # budget/3 and budget/4, and the host's ceiling and pooling on a test surface
  # (Macaw.Frame.Test.Page, a restated host, since macaw's core is no dependency).
  use ExUnit.Case, async: true

  import Macaw.Frame.Test.Host, only: [fixture: 1, context: 2]

  alias Macaw.Component
  alias Macaw.Frame.Test.{Page, Work}

  @t0 ~U[2026-01-01 00:00:00Z]
  @margin %{top: 10, right: 20, bottom: 10, left: 40}

  doctest Macaw.Frame.Budget

  defp design(layers, opts \\ []) do
    %{
      slots: %{"s" => %{fields: ["t", "v", "c"]}, "o" => %{fields: ["t"]}},
      vars: Keyword.get(opts, :vars, %{}),
      frames: %{
        "main" => %{
          kind: "cartesian",
          margin: Keyword.get(opts, :margin, @margin),
          scales: %{"x" => %{kind: :time}, "y" => %{kind: :linear}}
        }
      },
      layers: layers
    }
    |> then(&if(b = Keyword.get(opts, :budget), do: Map.put(&1, :budget, b), else: &1))
  end

  defp layer(kind, slot \\ "s", channels \\ %{"x" => "t", "y" => "v"}),
    do: %{kind: kind, data: slot, channels: channels}

  defp budget(design, slot \\ "s", size \\ {560, 200}),
    do: Macaw.Frame.budget(slot, %{"design" => design}, size)

  # data-budget
  @tag verifies: ["spec/05-data-and-state.md#data-budget"]
  test "for a line over a frame of 560 by 200 with margins 40 and 20, budget/3 answers 2000; a bar layer over the same plot answers 250; a symbol layer 500; a slot read by a line and a symbol answers the line's; a slot only a tiles layer reads answers nil; a margin a variable gives is read at the variable's value in the settings",
    do: data_budget()

  defp data_budget do
    assert budget(design([layer("line")])) == 2000

    bars = layer("rect", "s", %{"x0" => "t", "x1" => "t", "y0" => 0, "y1" => "v"})
    assert budget(design([bars])) == 250
    assert budget(design([layer("symbol")])) == 500
    assert budget(design([layer("symbol"), layer("line")])) == 2000

    # A slot only a tiles layer reads asks nothing of its rows.
    tiles = %{
      slots: %{"s" => %{fields: ["t"]}},
      frames: %{"main" => %{kind: "geographic", projection: %{type: "mercator"}}},
      layers: [
        %{kind: "tiles", data: "s", url: "https://tile.example/{z}/{x}/{y}.png"}
      ]
    }

    assert budget(tiles) == nil

    # A slot no layer reads, and settings that do not compile, answer nil.
    assert budget(design([layer("line")]), "o") == nil
    assert budget(%{bad: true}) == nil

    # A margin a variable gives is read at its value in the settings.
    varied =
      design([layer("line")],
        vars: %{"left" => %{type: :number, default: 40}},
        margin: %{@margin | left: Macaw.Frame.Document.var("left")}
      )

    assert budget(varied) == 2000

    assert Macaw.Frame.budget("s", %{"design" => varied, "vars.left" => 140}, {560, 200}) ==
             4 * 400
  end

  # data-budget-needs-rule
  @tag verifies: ["spec/05-data-and-state.md#data-budget-needs-rule"]
  test "each first-cut kind's budget hint is this table's; a layer whose data steps include a sum, a bin, a stack or a layout makes its slot whole, budget nil; filter, sort, window, lttb, m4 and projection do not",
    do: data_budget_needs_rule()

  defp data_budget_needs_rule do
    w = 500

    table = %{
      (4 * w) => [
        Macaw.Frame.Layers.Line,
        Macaw.Frame.Layers.Area,
        Macaw.Frame.Layers.PercentileBand
      ],
      div(w + 1, 2) => [Macaw.Frame.Layers.Rect, Macaw.Frame.Layers.Band, Macaw.Frame.Layers.Rose],
      w => [
        Macaw.Frame.Layers.XBand,
        Macaw.Frame.Layers.Rule,
        Macaw.Frame.Layers.Symbol,
        Macaw.Frame.Layers.Circle,
        Macaw.Frame.Layers.Needle,
        Macaw.Frame.Layers.Arc,
        Macaw.Frame.Layers.Path,
        Macaw.Frame.Layers.Text,
        Macaw.Frame.Layers.Choose
      ]
    }

    for {rows, kinds} <- table, kind <- kinds, do: assert(kind.budget(%{}, w) == rows)
    assert Macaw.Frame.Layers.Tiles.budget(%{}, w) == nil

    stepped = fn steps, channels, x ->
      layer = %{kind: "line", data: %{slot: "s", steps: steps}, channels: channels}
      document = put_in(design([layer]), [:frames, "main", :scales, "x", :kind], x)
      # Each document compiles: a nil below is the slot's whole need, not a fault.
      assert {:ok, _} =
               Macaw.Frame.Budget.compiled(
                 %{"design" => document},
                 {560, 200},
                 Macaw.Frame.__registry__()
               )

      budget(document)
    end

    for {whole, channels, x} <- [
          {[%{op: "sum", field: "v", by: "t"}], %{"x" => "t", "y" => "sum"}, :time},
          {[%{op: "bin", field: "v"}], %{"x" => "x0", "y" => "count"}, :linear},
          {[%{op: "stack", fields: ["v"]}], %{"x" => "t", "y" => "y1"}, :time},
          {[%{op: "tree", id: "c", by: "t"}], %{"x" => "x", "y" => "y"}, :linear}
        ] do
      assert stepped.(whole, channels, x) == nil, inspect(whole)
    end

    for passing <- [
          [%{op: "filter", field: "v", test: :gt, value: 0}],
          [%{op: "sort", field: "t"}],
          [%{op: "window", field: "t", from: [1, :hour]}],
          [%{op: "lttb", n: 100, fields: ["t", "v"]}],
          [%{op: "m4", width: 100, fields: ["t", "v"]}]
        ] do
      assert stepped.(passing, %{"x" => "t", "y" => "v"}, :time) == 2000, inspect(passing)
    end

    # A projection passes rows through: a geographic circle keeps its row hint.
    geo = %{
      slots: %{"s" => %{fields: ["lon", "lat"]}},
      frames: %{"main" => %{kind: "geographic", projection: %{type: "mercator"}}},
      layers: [
        %{
          kind: "circle",
          data: %{slot: "s", steps: [%{op: "projection", fields: ["lon", "lat"]}]},
          channels: %{"x" => "x", "y" => "y"}
        }
      ]
    }

    assert budget(geo, "s", {500, 300}) == 500
  end

  # data-budget-document-rule
  @tag verifies: ["spec/05-data-and-state.md#data-budget-document-rule"]
  test "a document budget of 300 makes every slot's budget 300 at any size; per_px 2 makes it twice the widest plot width; the host's ceiling still clamps both",
    do: data_budget_document_rule()

  defp data_budget_document_rule do
    fixed = design([layer("line")], budget: 300)
    assert budget(fixed) == 300
    assert budget(fixed, "s", {1200, 400}) == 300

    per_px = design([layer("line")], budget: {:per_px, 2})
    assert budget(per_px) == 1000
    assert budget(per_px, "s", {1060, 200}) == 2000

    # The ceiling is the host's: a page whose ceiling is under both clamps both.
    for design <- [fixed, per_px] do
      page = start(design, ceiling: 200)
      [fetch] = Page.fetches(page, "src")
      assert fetch.budget == 200
    end
  end

  defp source(n) do
    rows =
      for i <- 0..(n - 1),
          do: %{"t" => DateTime.add(@t0, i, :second), "v" => rem(i * 7, 13), "c" => "a"}

    Page.source(
      %{"t" => %{type: :time, window: true}, "v" => %{type: :number}, "c" => %{type: :category}},
      rows
    )
  end

  defp cell(design, opts \\ []) do
    %{
      module: Keyword.get(opts, :module, Macaw.Frame),
      settings: %{"design" => design},
      slots: %{"s" => %{source: "src", fields: %{"t" => "t", "v" => "v", "c" => "c"}}}
    }
  end

  defp start(design, opts) do
    Page.new(
      sources: %{"src" => source(Keyword.get(opts, :rows, 3000))},
      cells: Keyword.get(opts, :cells, %{"a" => cell(design)}),
      ceiling: Keyword.fetch!(opts, :ceiling),
      size: Keyword.get(opts, :size, {560, 200}),
      mode: Keyword.get(opts, :mode, :live)
    )
    |> Page.start()
  end

  # data-budget-host-rule
  @tag verifies: ["spec/05-data-and-state.md#data-budget-host-rule"]
  test "on a test surface with a ceiling of 1000, a line slot whose budget is 2000 is fetched at 1000 with reduced_by runtime and drawn whole; two Frames over one source are fetched once at the larger budget and each handed its own; in print the budget is the print box's",
    do: data_budget_host_rule()

  defp data_budget_host_rule do
    line = design([layer("line")])
    page = start(line, ceiling: 1000)
    assert [%{budget: 1000, readers: 1}] = Page.fetches(page, "src")

    value = page.values["a"]
    held = value.slots["s"]
    assert held.delivery.served.reduced_by == :runtime
    assert Macaw.Data.Table.size(held.table) <= 1000
    # Drawn whole: every row it was handed is drawn, nothing withheld or capped.
    assert value.faults == []
    assert Macaw.Frame.Value.drawn(value) == :live
    [drawn] = value.drawing.layers
    assert Macaw.Data.Table.size(drawn.table) == Macaw.Data.Table.size(held.table)

    # Two Frames over one source and request: one fetch at the larger budget, each
    # reader handed its own.
    symbol = design([layer("symbol")])
    two = start(line, ceiling: 10_000, cells: %{"a" => cell(line), "b" => cell(symbol)})
    assert [%{budget: 2000, readers: 2}] = Page.fetches(two, "src")
    a = two.values["a"].slots["s"]
    b = two.values["b"].slots["s"]
    # The line's reduced by M4 at its 500 pixel columns, at most four rows a column; the
    # symbols' by the host's default to their 500.
    assert a.delivery.served.reduced_with == {"m4", 500}
    assert Macaw.Data.Table.size(a.table) <= 2000
    assert Macaw.Data.Table.size(b.table) == 500
    assert b.delivery.served.reduced_with == {"lttb", 500}

    # In print the budget is the print box's: the context's size, whatever the mode.
    print = start(line, ceiling: 10_000, mode: :print, size: {760, 200})
    assert [%{budget: 2800}] = Page.fetches(print, "src")
  end

  # data-budget-resolution-rule
  @tag verifies: ["spec/05-data-and-state.md#data-budget-resolution-rule"]
  test "with the context carrying no ratio, budget/3 counts CSS pixels; given a ratio of 2 through the test hook that stands for the contract addition, the same line slot's budget doubles",
    do: data_budget_resolution_rule()

  # macaw_component 0.12 carries the ratio (Macaw.Frame.Contract): the "test hook" is
  # the context itself, through budget/4 and Macaw.Component.budget/4.
  defp data_budget_resolution_rule do
    settings = %{"design" => design([layer("line")])}
    assert Macaw.Frame.budget("s", settings, {560, 200}) == 2000

    one = context(fixture("line"), size: {560, 200})
    two = %{one | ratio: 2}
    assert one.ratio == 1
    assert Macaw.Frame.budget("s", settings, {560, 200}, one) == 2000
    assert Macaw.Frame.budget("s", settings, {560, 200}, two) == 4000
    assert Component.budget(Macaw.Frame, "s", settings, two) == {:ok, 4000}
    assert Component.reducer(Macaw.Frame, "s", settings, two) == {:ok, {"m4", 1000}}
  end

  # The budget is cheap (§2.1, its cost pinned in 12): read from the compiled document's
  # frames and layers, never applying it to data, so no row reaches it.
  # Measured 2026-11-17: 25,587 reductions for a two-layer design; pinned 10 % above.
  @tag :gate
  test "budget/3 costs no more than its pinned reductions" do
    settings = %{"design" => design([layer("line"), layer("symbol")])}
    {work, 2000} = Work.gate(fn -> Macaw.Frame.budget("s", settings, {560, 200}) end)
    assert work <= 28_200, "budget/3 spent #{work} reductions"
  end
end
