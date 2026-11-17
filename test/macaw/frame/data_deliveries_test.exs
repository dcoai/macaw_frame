defmodule Macaw.Frame.DataDeliveriesTest do
  # Deliveries (spec/05 §4): one slot at a time, held as packed columns, read through
  # Macaw.Frame.Read, the served facts that change the picture, and gap breaking.
  # Counts calls, so it runs alone (Macaw.Frame.Test.Trace).
  use ExUnit.Case, async: false
  use ExUnitProperties

  import Macaw.Frame.Test.Host

  alias Macaw.Data.{Delivery, Schema, Table}
  alias Macaw.Frame.Value
  alias Macaw.Frame.Test.{Trace, Work}

  @t0 ~U[2026-01-01 00:00:00Z]
  @margin %{top: 10, right: 20, bottom: 10, left: 40}

  doctest Macaw.Frame.Read

  defp time_frame(x \\ %{kind: :time}),
    do: %{kind: "cartesian", margin: @margin, scales: %{"x" => x, "y" => %{kind: :linear}}}

  defp start(design, schemas, size \\ {560, 200}) do
    bindings =
      Map.new(design.slots, fn {slot, %{fields: fields}} -> {slot, Map.new(fields, &{&1, &1})} end)

    Macaw.Frame.init(
      %{"design" => design},
      context(%{bindings: bindings, schemas: schemas}, size: size)
    )
  end

  defp at(s), do: DateTime.add(@t0, s, :second)

  # -- §4.1 ---------------------------------------------------------------------------------

  defp three do
    %{
      slots: %{
        "series" => %{fields: ["t", "v"]},
        "events" => %{fields: ["t"]},
        "points" => %{fields: ["t", "p"]}
      },
      frames: %{"main" => time_frame()},
      layers: [
        %{kind: "line", data: "series", channels: %{"x" => "t", "y" => "v"}},
        %{kind: "rule", data: "events", channels: %{"x" => "t"}},
        %{kind: "symbol", data: "points", channels: %{"x" => "t", "y" => "p"}}
      ]
    }
  end

  defp three_schemas do
    time = %{type: :time}

    %{
      "series" => Schema.new!(%{"t" => time, "v" => %{type: :number}}),
      "events" => Schema.new!(%{"t" => time}),
      "points" => Schema.new!(%{"t" => time, "p" => %{type: :number}})
    }
  end

  defp readings, do: StreamData.list_of(StreamData.integer(0..100), min_length: 1, max_length: 12)

  # data-delivery-order
  @tag verifies: ["spec/05-data-and-state.md#data-delivery-order"]
  property "for a three-slot fixture and generated deliveries, handing a pulse's slots in any order answers the same final drawing and token" do
    check all(
            vs <- readings(),
            es <- StreamData.list_of(StreamData.integer(0..3000), min_length: 1, max_length: 4),
            ps <- readings(),
            max_runs: 15
          ) do
      deliveries = %{
        "series" =>
          Delivery.new!(for({v, i} <- Enum.with_index(vs), do: %{"t" => at(i * 60), "v" => v})),
        "events" => Delivery.new!(for(e <- Enum.sort(es), do: %{"t" => at(e)})),
        "points" =>
          Delivery.new!(for({p, i} <- Enum.with_index(ps), do: %{"t" => at(i * 90), "p" => p}))
      }

      start = start(three(), three_schemas())

      finals =
        for order <- permutations(Map.keys(deliveries)) do
          value = Enum.reduce(order, start, &Value.delivery(&2, &1, deliveries[&1]))
          {Macaw.Frame.Render.svg(value.drawing), value.token}
        end

      assert length(Enum.uniq(finals)) == 1
    end
  end

  defp permutations([]), do: [[]]
  defp permutations(list), do: for(x <- list, rest <- permutations(list -- [x]), do: [x | rest])

  # -- §4.2 ---------------------------------------------------------------------------------

  @rows 100_000

  defp big do
    columns = [
      {"t", :time, for(i <- 0..(@rows - 1), do: at(i))},
      {"v", :number, for(i <- 0..(@rows - 1), do: rem(i * 37, 101))}
    ]

    {:ok, table} = Table.new(columns)
    table
  end

  defp kinds do
    %{
      slots: %{"s" => %{fields: ["t", "v"]}},
      frames: %{"main" => time_frame()},
      layers: [
        %{kind: "line", data: "s", channels: %{"x" => "t", "y" => "v"}},
        %{kind: "area", data: "s", channels: %{"x" => "t", "y" => "v"}},
        %{kind: "symbol", data: "s", channels: %{"x" => "t", "y" => "v"}}
      ]
    }
  end

  # data-delivery-columns-rule
  @tag verifies: ["spec/05-data-and-state.md#data-delivery-columns-rule"]
  @tag timeout: 300_000
  @tag :gate
  test "a delivery holding a table is held as that very table; a tick of a line, an area and a symbol over a 100,000-row table calls no Table.get/2, Table.rows/1 or Delivery.named_rows/1 (traced) and costs no more reductions than a pinned bound per row; rows that do not pack are a fault at the slot with the drawing kept",
    do: data_delivery_columns_rule()

  defp data_delivery_columns_rule do
    table = big()
    schemas = %{"s" => Schema.new!(%{"t" => %{type: :time}, "v" => %{type: :number}})}
    value = start(kinds(), schemas)
    delivery = Delivery.new!(table)

    {calls, delivered} =
      Trace.count(fn -> Value.delivery(value, "s", delivery) end, [
        {Table, :get, 2},
        {Table, :rows, 1},
        {Delivery, :named_rows, 1}
      ])

    assert delivered.faults == []
    assert delivered.slots["s"].table === table
    assert Enum.all?(calls, fn {_mfa, n} -> n == 0 end), inspect(calls)

    # Measured 2026-11-17: 1,554 reductions a row for the three layers' tick over
    # 100,000 rows, the text summary each realization derives from the layers'
    # contributions included (spec/11 §2.1, 189 a row; 1,368 before it); pinned 10 % above.
    # Re-measured 2026-11-17 (macaw_frame#70): 1,720 a row, the layers drawn on the binary
    # canvas their budget picks (spec/10 §2.7) and its stream escaped once when the value
    # draws rather than at every render (spec/10 §6); pinned 10 % above.
    {work, _value} = Work.gate(fn -> Value.delivery(value, "s", delivery) end)
    assert work / @rows <= 1_890, "#{work / @rows} reductions a row"

    # Rows that do not pack: a fault at the slot, the drawing kept.
    bad = %Delivery{rows: [1, 2, 3], served: delivery.served}
    held = Value.delivery(delivered, "s", bad)
    assert [{["sources", "s"], {:rows, _}}] = held.faults
    assert held.drawing == delivered.drawing
  end

  # -- §4.3 ---------------------------------------------------------------------------------

  defp line(x \\ %{kind: :time}) do
    %{
      slots: %{"s" => %{fields: ["t", "v"]}},
      frames: %{"main" => time_frame(x)},
      layers: [%{kind: "line", data: "s", channels: %{"x" => "t", "y" => "v"}}]
    }
  end

  defp line_schema(fields \\ %{}),
    do: %{
      "s" =>
        Schema.new!(
          Map.merge(%{"t" => %{type: :time, window: true}, "v" => %{type: :number}}, fields)
        )
    }

  defp points(svg), do: svg |> String.split(~r/[LMH]/) |> length()

  # data-served
  @tag verifies: ["spec/05-data-and-state.md#data-served"]
  test "a time scale following the window reads served.window; rows past complete_until are drawn provisional; rows already reduced by m4 at the layer's width are drawn without another reduction; stale and capped change no pixel of the drawing",
    do: data_served()

  defp data_served do
    rows = for i <- 0..19, do: %{"t" => at(i * 60), "v" => rem(i * 7, 11)}

    # A scale following the window reads the served window.
    window = [at(0), at(3600)]

    following =
      start(put_in(line(), [:frames, "main", :scales, "x", :domain], :window), line_schema())

    drawn = Value.delivery(following, "s", Delivery.new!(rows, served: [window: window]))
    assert drawn.drawing.models["main"].scales["x"].domain == window

    # Rows past complete_until are drawn provisional.
    plain = Value.delivery(start(line(), line_schema()), "s", Delivery.new!(rows))

    claimed =
      Value.delivery(
        start(line(), line_schema()),
        "s",
        Delivery.new!(rows, served: [complete_until: at(600)])
      )

    refute Macaw.Frame.Render.svg(plain.drawing) =~ "stroke-dasharray"
    assert Macaw.Frame.Render.svg(claimed.drawing) =~ "stroke-dasharray"

    # Rows already reduced by M4 at the layer's width (500 columns) are drawn as handed.
    dense = for i <- 0..2999, do: %{"t" => at(i), "v" => rem(i * 37, 101)}
    reduced = Value.delivery(start(line(), line_schema()), "s", Delivery.new!(dense))

    handed =
      Value.delivery(
        start(line(), line_schema()),
        "s",
        Delivery.new!(dense, served: [reduced_with: {"m4", 500}])
      )

    assert points(Macaw.Frame.Render.svg(reduced.drawing)) < 2100
    assert points(Macaw.Frame.Render.svg(handed.drawing)) >= 3000

    # stale and capped change no pixel.
    for served <- [[stale: true], [capped: true], [reduced_by: :source]] do
      again = Value.delivery(plain, "s", Delivery.new!(rows, served: served))
      assert Macaw.Frame.Render.svg(again.drawing) == Macaw.Frame.Render.svg(plain.drawing)
    end
  end

  # -- §4.4 ---------------------------------------------------------------------------------

  # The breaks a line draws: its path's moves past the first.
  defp breaks(value),
    do: (Macaw.Frame.Render.svg(value.drawing) |> String.split("M") |> length()) - 2

  # data-gaps-rule
  @tag verifies: ["spec/05-data-and-state.md#data-gaps-rule"]
  test "a line over readings a minute apart with continuity 90 seconds breaks exactly where two readings are further apart; served resolution of 300 seconds raises the threshold to 300; series break independently; a number window field breaks in its own units; no row is added to the table",
    do: data_gaps_rule()

  # The continuity is declared on the value field, as spec/04 §6 and macaw_data read it
  # (a field's continuity, measured along the window field).
  defp data_gaps_rule do
    seconds = [0, 60, 120, 300, 360, 420, 900, 960]
    rows = for s <- seconds, do: %{"t" => at(s), "v" => rem(s, 7)}
    schema = line_schema(%{"v" => %{type: :number, continuity: 90}})

    broken = Value.delivery(start(line(), schema), "s", Delivery.new!(rows))
    assert breaks(broken) == 2
    assert Table.size(broken.slots["s"].table) == length(rows)
    [drawn] = broken.drawing.layers
    assert Table.size(drawn.table) == length(rows)

    coarse =
      Value.delivery(start(line(), schema), "s", Delivery.new!(rows, served: [resolution: 300]))

    assert breaks(coarse) == 1

    # Series break independently.
    series = put_in(line(), [:layers, Access.at(0), :channels, "series"], "h")
    series = put_in(series, [:slots, "s", :fields], ["t", "v", "h"])

    mixed =
      for {s, h} <- [
            {0, "a"},
            {30, "b"},
            {60, "a"},
            {90, "b"},
            {400, "b"},
            {460, "b"},
            {120, "a"}
          ],
          do: %{"t" => at(s), "v" => 1, "h" => h}

    mixed = Enum.sort_by(mixed, &DateTime.to_unix(&1["t"]))

    by_series =
      Value.delivery(
        start(
          series,
          line_schema(%{"v" => %{type: :number, continuity: 90}, "h" => %{type: :category}})
        ),
        "s",
        Delivery.new!(mixed)
      )

    assert breaks(by_series) == 2

    # A number window field breaks in its own units.
    numbers = for t <- [0, 1, 2, 7, 8], do: %{"t" => t, "v" => t}

    number_schema = %{
      "s" =>
        Schema.new!(%{
          "t" => %{type: :number, window: true},
          "v" => %{type: :number, continuity: 2}
        })
    }

    numeric =
      Value.delivery(start(line(%{kind: :linear}), number_schema), "s", Delivery.new!(numbers))

    assert breaks(numeric) == 1
  end
end
