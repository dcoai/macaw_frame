defmodule Macaw.Frame.GapsTest do
  # Gap breaking over packed columns (spec/04 §6).
  use ExUnit.Case, async: true

  import Macaw.Frame.Test.LayerDraw

  alias Macaw.Data.{Operations, Schema, Table}
  alias Macaw.Frame.Gaps
  alias Macaw.Frame.Test.Work

  @frame %{
    kind: "cartesian",
    margin: %{top: 0, right: 0, bottom: 0, left: 0},
    scales: %{"x" => %{kind: :linear, domain: [0, 100]}, "y" => %{kind: :linear, domain: [0, 10]}}
  }

  defp layer(channels, schema, served \\ %{}),
    do: %{"channels" => channels, "context" => %{schema: schema, served: served}}

  defp schema(fields) do
    {:ok, schema} = Schema.new(fields)
    schema
  end

  defp gaps(gaps),
    do:
      gaps.gap
      |> Tuple.to_list()
      |> Enum.with_index()
      |> Enum.filter(&elem(&1, 0))
      |> Enum.map(&elem(&1, 1))

  # layers-gaps-rule
  @tag verifies: ["spec/04-layer-kinds.md#layers-gaps-rule"]
  test "a line over a window field breaks where consecutive readings of a series differ by more than the larger of the field's continuity and the served resolution, a named resolution read in seconds; a field with no continuity never breaks; a numeric window field measures in its own units; series are the series channel, else the declared identity, else all rows",
    do: layers_gaps_rule()

  defp layers_gaps_rule do
    t0 = ~U[2026-01-01 00:00:00Z]
    at = fn s -> DateTime.add(t0, s, :second) end
    rows = for s <- [0, 60, 120, 400, 460], do: %{"t" => at.(s), "v" => s}
    table = table(rows)
    time = schema(%{"t" => %{type: :time, window: true}, "v" => %{type: :number, continuity: 90}})
    channels = %{"x" => {:field, "t"}, "y" => {:field, "v"}}

    # 280 s between 120 and 400 is over the 90 s continuity.
    assert gaps(Gaps.of(layer(channels, time), table, ["y"])) == [3]
    # A served resolution of "hour" raises the threshold to 3,600 s: no break.
    assert gaps(Gaps.of(layer(channels, time, %{resolution: "hour"}), table, ["y"])) == []
    assert gaps(Gaps.of(layer(channels, time, %{resolution: 300}), table, ["y"])) == []
    # No continuity, no break: the resolution alone does not say data is missing.
    none = schema(%{"t" => %{type: :time, window: true}, "v" => %{type: :number}})
    assert Gaps.of(layer(channels, none, %{resolution: "second"}), table, ["y"]).gap == nil

    # A numeric window field measures in its own units.
    numeric =
      schema(%{"t" => %{type: :number, window: true}, "v" => %{type: :number, continuity: 2}})

    plain = table(for t <- [0, 1, 2, 7, 8], do: %{"t" => t, "v" => t})
    assert gaps(Gaps.of(layer(channels, numeric), plain, ["y"])) == [3]

    # Series: the series channel, else the declared identity, else all rows.
    mixed =
      table([
        %{"t" => 0, "v" => 1, "h" => "a"},
        %{"t" => 1, "v" => 1, "h" => "b"},
        %{"t" => 2, "v" => 1, "h" => "a"},
        %{"t" => 5, "v" => 1, "h" => "b"}
      ])

    by_series = Map.put(channels, "series", {:field, "h"})
    assert gaps(Gaps.of(layer(by_series, numeric), mixed, ["y"])) == [3]

    identity =
      schema(%{
        "t" => %{type: :number, window: true},
        "v" => %{type: :number, continuity: 2},
        "h" => %{type: :category, identity: true}
      })

    assert gaps(Gaps.of(layer(channels, identity), mixed, ["y"])) == [3]
    assert gaps(Gaps.of(layer(channels, numeric), mixed, ["y"])) == [3]
    whole = table([%{"t" => 0, "v" => 1}, %{"t" => 1, "v" => 1}, %{"t" => 4, "v" => 1}])
    assert gaps(Gaps.of(layer(channels, numeric), whole, ["y"])) == [2]

    # A layer whose x is not the window field is not broken.
    assert Gaps.of(layer(%{"x" => {:field, "v"}, "y" => {:field, "v"}}, numeric), plain, ["y"]) ==
             %Gaps{}
  end

  # layers-gaps-order
  @tag verifies: ["spec/04-layer-kinds.md#layers-gaps-order"]
  test "an out-of-order delivery is drawn in window order through a stable permutation without rewriting the delivery; an ordered one is used as it is; ties keep their order",
    do: layers_gaps_order()

  defp layers_gaps_order do
    numeric =
      schema(%{"t" => %{type: :number, window: true}, "v" => %{type: :number, continuity: 50}})

    rows = [
      %{"t" => 5, "v" => 1},
      %{"t" => 1, "v" => 2},
      %{"t" => 5, "v" => 3},
      %{"t" => 0, "v" => 4}
    ]

    table = table(rows)
    channels = %{"x" => {:field, "t"}, "y" => {:field, "v"}}
    assert Gaps.of(layer(channels, numeric), table, ["y"]).order == [3, 1, 0, 2]
    assert Table.rows!(table) == rows

    ordered = table(Enum.sort_by(rows, & &1["t"]))
    assert Gaps.of(layer(channels, numeric), ordered, ["y"]).order == [0, 1, 2, 3]

    {group, _, _, _} =
      draw(%{kind: "line", channels: %{"x" => "t", "y" => "v"}}, rows, @frame,
        schema: numeric,
        size: {100, 100}
      )

    [path] = of_type(group, :path)
    assert d(path) == "M0,60L1,80L5,90L5,70"
  end

  # layers-gaps-columns
  @tag verifies: ["spec/04-layer-kinds.md#layers-gaps-columns"]
  @tag :gate
  test "breaks are a mask over packed columns with no row inserted, computed once per delivery in one linear pass, and an area or a percentile band breaks all its paths where any of its fields breaks; a gap survives an m4 or lttb reduction",
    do: layers_gaps_columns()

  defp layers_gaps_columns do
    numeric =
      schema(%{
        "t" => %{type: :number, window: true},
        "v" => %{type: :number},
        "lo" => %{type: :number, continuity: 2}
      })

    rows = for t <- [0, 1, 2, 9, 10], do: %{"t" => t, "v" => 5, "lo" => 1}
    table = table(rows)
    channels = %{"x" => {:field, "t"}, "y" => {:field, "v"}, "y0" => {:field, "lo"}}
    gaps = Gaps.of(layer(channels, numeric), table, ["y", "y0", "y1"])
    assert tuple_size(gaps.gap) == Table.size(table)
    assert gaps(gaps) == [3]

    # An area breaks where its baseline's field does.
    {group, _, _, _} =
      draw(%{kind: "area", channels: %{"x" => "t", "y" => "v", "y0" => "lo"}}, rows, @frame,
        schema: numeric,
        size: {100, 100}
      )

    [area] = of_type(group, :path)
    assert length(Enum.filter(area.path.commands, &match?({:M, _, _}, &1))) == 2

    # Linear in the rows.
    big = fn n -> table(for t <- 0..(n - 1), do: %{"t" => t, "v" => 1, "lo" => 1}) end
    {small, _} = Work.gate(fn -> Gaps.of(layer(channels, numeric), big.(2_000), ["y0"]) end)
    {large, _} = Work.gate(fn -> Gaps.of(layer(channels, numeric), big.(8_000), ["y0"]) end)
    assert large < 5 * small

    # A gap survives a reduction: each run keeps its first row, and the delivery reports the
    # spacing it served as its resolution (here a bound on it), which no run exceeds.
    dense =
      table(
        for t <- Enum.to_list(0..199) ++ Enum.to_list(400..599),
            do: %{"t" => t, "v" => rem(t, 7), "lo" => 1}
      )

    registry = Operations.registry()

    for {op, spacing} <- [
          {%{"op" => "m4", "fields" => ["t", "v"], "width" => 10}, 120},
          {%{"op" => "lttb", "fields" => ["t", "v"], "n" => 40}, 30}
        ] do
      {:ok, reduced} = Operations.apply(registry, [op], dense)
      assert Table.size(reduced) < Table.size(dense)
      served = %{resolution: spacing, reduced_with: op["op"]}
      [gap] = gaps(Gaps.of(layer(channels, numeric, served), reduced, ["y0"]))
      ts = Table.column(reduced, "t")
      assert Enum.at(ts, gap) >= 400 and Enum.at(ts, gap - 1) <= 199
    end
  end
end
