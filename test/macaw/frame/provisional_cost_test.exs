defmodule Macaw.Frame.ProvisionalCostTest do
  # A claim adds a bounded cost (spec/12 §5.7, visualize #1128, D-274): a layer drawing a
  # delivery with `served.complete_until` (spec/04 §1.12), counted against the same layer
  # with no claim, one test per kind, over 50,000 rows with the claim at 45,000. Each count
  # is a gate's (`Macaw.Frame.Test.Work.gate/2`, two counts within 0.5 %, §1.2) of the
  # kind's `draw/3` alone, its layer checked and its model realized beforehand, as a
  # delivery holds them.
  use ExUnit.Case, async: true

  import Macaw.Frame.Test.LayerDraw, only: [kind: 1, model: 4]

  alias Macaw.Data.{Schema, Table}
  alias Macaw.Frame.Layer
  alias Macaw.Frame.Test.Work

  @moduletag :gate
  @moduletag timeout: 300_000

  @frame %{
    kind: "cartesian",
    margin: %{top: 0, right: 0, bottom: 0, left: 0},
    scales: %{"x" => %{kind: :linear}, "y" => %{kind: :linear, domain: [0, 100]}}
  }

  # The five kinds §5.7 holds, and the factor over its plain count each may cost with a
  # claim: a line's dashed tail draws whole where the whole line reduced (visualize ×1.62),
  # every other kind's is its mask and its elements' state (visualize ×1.24 to ×1.34).
  @kinds [
    {"line", %{"x" => "t", "y" => "v"}, 2},
    {"area", %{"x" => "t", "y" => "v", "y0" => "lo"}, 1.5},
    {"circle", %{"x" => "t", "y" => "v"}, 1.5},
    {"symbol", %{"x" => "t", "y" => "v"}, 1.5},
    {"rect", %{"x0" => "t", "x1" => "t", "y0" => "lo", "y1" => "v"}, 1.5}
  ]

  defp schema do
    {:ok, schema} =
      Schema.new(%{
        "t" => %{type: :number, window: true},
        "v" => %{type: :number},
        "lo" => %{type: :number}
      })

    schema
  end

  defp table(n) do
    Table.new!([
      {"t", :number, Enum.map(0..(n - 1), &(&1 * 1.0))},
      {"v", :number, for(i <- 0..(n - 1), do: rem(i * 7919, 101) * 1.0)},
      {"lo", :number, for(i <- 0..(n - 1), do: rem(i * 31, 41) * 1.0)}
    ])
  end

  # One draw of a kind over `n` rows, with a claim at `claim` or none: its reductions.
  defp drawn(name, channels, n, claim) do
    node = %{kind: name, channels: channels}
    kind = kind(name)
    table = table(n)
    served = if claim, do: %{complete_until: claim * 1.0}, else: %{}
    opts = [schema: schema(), served: served, size: {800, 300}]
    model = model(@frame, node, table, opts)
    {:ok, layer} = Layer.checked(node, kind: kind, schema: schema(), served: served)
    layer = Map.put(layer, "frame", "main")

    {count, {:ok, _group}} = Work.gate(fn -> kind.draw(layer, table, model) end)
    count
  end

  # perf-provisional-rule
  @tag verifies: ["spec/12-performance.md#perf-provisional-rule"]
  test "perf-provisional-rule", do: perf_provisional_rule()

  # Each kind's claim is its own test below (§1.2); here, that the five are §5.7's, and
  # the claim no row reaches: an area costs its mask alone, under 15 reductions a row
  # more than its plain count (visualize about 12; measured 2026-11-17 at 10.2).
  defp perf_provisional_rule do
    assert Enum.map(@kinds, &elem(&1, 0)) == ~w(line area circle symbol rect)

    {"area", channels, _factor} = List.keyfind(@kinds, "area", 0)
    plain = drawn("area", channels, 50_000, nil)
    past = drawn("area", channels, 50_000, 100_000)
    assert past < plain + 15 * 50_000, "a claim past every row: #{past} against #{plain}"
  end

  for {name, channels, factor} <- @kinds do
    @name name
    @channels channels
    @factor factor
    # perf-provisional-rule
    @tag verifies: ["spec/12-performance.md#perf-provisional-rule"]
    test "perf-provisional-rule: #{name}" do
      plain = drawn(@name, @channels, 50_000, nil)
      claimed = drawn(@name, @channels, 50_000, 45_000)
      fifth = drawn(@name, @channels, 10_000, 9_000)

      # Measured 2026-11-17: ×1.05 to ×1.38 over the plain counts, ×4.84 to ×4.98 at five
      # times the rows (linear is ×5, n log n about ×5.9).
      assert claimed < plain * @factor,
             "#{@name}: #{claimed} with a claim, #{plain} plain, over ×#{@factor}"

      assert claimed < fifth * 5.5,
             "#{@name}: #{claimed} at 50,000 rows, #{fifth} at 10,000, over ×5.5"
    end
  end
end
