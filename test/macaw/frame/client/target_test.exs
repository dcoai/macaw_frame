defmodule Macaw.Frame.Client.TargetTest do
  # The budget picks the renderer (spec/10 §2.7), from visualize's compiled targets
  # (Visualize.Chart.Compiled, spec/14 §12.3), chosen from the slot's budget at compile.
  use ExUnit.Case, async: true

  alias Macaw.Component.Context
  alias Macaw.Data.{Delivery, Schema, Table}
  alias Macaw.Frame.Render.Target
  alias Macaw.Frame.Test.Grid
  alias Macaw.Frame.Value

  @now ~U[2026-01-01 00:00:00Z]

  defp grid(mode, override \\ nil, opts \\ []) do
    design =
      Grid.design(4, 4)
      |> update_in([:layers], fn layers ->
        Enum.map(layers, &if(override, do: Map.put(&1, :render, override), else: &1))
      end)

    {before, _now} = Grid.move(4, 4)

    %{"design" => design}
    |> Macaw.Frame.init(Grid.context(4, 4, Keyword.merge([mode: mode], opts)))
    |> Value.delivery("cells", before)
  end

  # rendering-target-modes
  @tag verifies: ["spec/10-rendering.md#rendering-target-modes"]
  test "rendering-target-modes", do: rendering_target_modes()

  defp rendering_target_modes do
    layer = %{render: :binary, module: Macaw.Frame.Layers.Rect}

    # Outside live every layer is svg whatever its budget or override.
    for mode <- [:socketless, :neutral, :print] do
      assert Target.choose(layer, %{budget: 1_000_000, high_rate: true}, mode) == :svg

      for override <- [nil, :canvas, :binary] do
        value = grid(mode, override)
        assert value.faults == []
        assert Enum.all?(Target.targets(value), &match?({_i, :svg, _b}, &1))
        refute Grid.render(value) =~ "<canvas"
      end
    end

    # In live a layer's own render is taken; a text, tile or facet layer stays svg.
    for override <- [:svg, :canvas, :binary] do
      assert Target.choose(%{layer | render: override}, %{budget: 5}, :live) == override
      [{0, cells, _}, {1, counts, _}] = Target.targets(grid(:live, override))
      assert cells == override
      assert counts == :svg
    end

    assert Target.choose(%{render: :binary, module: Macaw.Frame.Layers.Tiles}, %{}, :live) == :svg
    assert Target.choose(%{render: :binary, module: Macaw.Frame.Layers.Text}, %{}, :live) == :svg
    assert Target.choose(layer, %{facet: true, budget: 1_000_000}, :live) == :svg

    # The Frame's backend setting (#144): "svg" keeps an over-budget, high-rate or
    # scrolling layer svg; "canvas" draws a data layer binary, a scrolling plot keeping its
    # incremental canvas; "auto" leaves the budget to decide; a layer's own render wins.
    auto = %{layer | render: :auto}
    assert Target.choose(auto, %{budget: 1_000_000, backend: "svg"}, :live) == :svg
    assert Target.choose(auto, %{high_rate: true, backend: "svg"}, :live) == :svg
    assert Target.choose(auto, %{scrolls: :incremental, backend: "svg"}, :live) == :svg
    assert Target.choose(auto, %{budget: 5, backend: "canvas"}, :live) == :binary
    assert Target.choose(auto, %{scrolls: :incremental, backend: "canvas"}, :live) == :incremental
    assert Target.choose(auto, %{budget: 1_000_000, backend: "auto"}, :live) == :binary
    assert Target.choose(auto, %{budget: 5, backend: "auto"}, :live) == :svg
    assert Target.choose(%{layer | render: :canvas}, %{backend: "svg"}, :live) == :canvas
    assert Target.choose(auto, %{budget: 5, backend: "canvas"}, :print) == :svg

    # Through the Frame: the setting reaches the targets a live drawing chooses.
    {:ok, fixture} = Macaw.Frame.Fixtures.fixture("canvas")
    canvas = Macaw.Frame.Test.Host.value(fixture)
    assert Enum.any?(Target.targets(canvas), &match?({_i, :binary, _b}, &1))

    svg = put_in(fixture, [:settings, "backend"], "svg")
    drawn = Macaw.Frame.Test.Host.value(svg)
    assert Enum.all?(Target.targets(drawn), &match?({_i, :svg, _b}, &1))
    refute Macaw.Frame.Test.Host.render(drawn, svg) =~ "<canvas"
  end

  # rendering-target-budget
  @tag verifies: ["spec/10-rendering.md#rendering-target-budget"]
  test "rendering-target-budget", do: rendering_target_budget()

  defp rendering_target_budget do
    layer = %{render: :auto, module: Macaw.Frame.Layers.Line}

    # Over the ceiling binary, at it svg.
    assert Target.choose(layer, %{budget: 1001}, :live) == :binary
    assert Target.choose(layer, %{budget: 1000}, :live) == :svg
    assert Target.choose(layer, %{budget: 20, ceiling: 10}, :live) == :binary
    assert Target.choose(layer, %{budget: nil}, :live) == :svg

    # A source of continuity under a second makes it binary.
    assert Target.choose(layer, %{budget: 5, high_rate: true}, :live) == :binary

    fast =
      Schema.new!(%{
        "row" => %{type: :category, identity: true},
        "col" => %{type: :category, identity: true},
        "state" => %{type: :category, values: ["hidden", "open"]},
        "count" => %{type: :number, continuity: 0.5}
      })

    [{0, :binary, _}, {1, :svg, _}] =
      Target.targets(grid(:live, nil, schemas: %{"cells" => fast}))

    # A relative window on a linear or time x with every other scale fixed is incremental;
    # with another moving scale binary.
    assert Target.choose(layer, %{scrolls: :incremental, budget: 5}, :live) == :incremental
    assert Target.choose(layer, %{scrolls: :binary, budget: 5}, :live) == :binary

    assert [{0, :incremental, _}] = Target.targets(scrolling(%{kind: :linear, domain: [0, 100]}))
    assert [{0, :binary, _}] = Target.targets(scrolling(%{kind: :linear}))
  end

  defp scrolling(y) do
    design = %{
      slots: %{"s" => %{fields: ["t", "v"]}},
      frames: %{
        "main" => %{
          kind: "cartesian",
          viewport: %{scale: "x", span: 3600},
          scales: %{"x" => %{kind: :time}, "y" => y}
        }
      },
      layers: [%{kind: "line", data: "s", channels: %{"x" => "t", "y" => "v"}}]
    }

    schema = Schema.new!(%{"t" => %{type: :time, window: true}, "v" => %{type: :number}})

    {:ok, context} =
      Context.new(
        mode: :live,
        instance: "s",
        size: {560, 200},
        now: @now,
        bindings: %{"s" => %{"t" => "t", "v" => "v"}},
        schemas: %{"s" => schema}
      )

    Macaw.Frame.init(%{"design" => design}, context)
  end

  # rendering-target-stable
  @tag verifies: ["spec/10-rendering.md#rendering-target-stable"]
  test "rendering-target-stable", do: rendering_target_stable()

  defp rendering_target_stable do
    value = grid(:live)
    chosen = Target.targets(value)
    assert [{0, :svg, budget}, {1, :svg, budget}] = chosen
    assert is_integer(budget)

    # Deliveries of any size leave the targets as they were until the next compile.
    for n <- [1, 16, 400] do
      rows =
        for i <- 0..(n - 1),
            do: %{
              "row" => "#{rem(i, 4)}",
              "col" => "#{rem(div(i, 4), 4)}",
              "state" => "open",
              "count" => i
            }

      {:ok, table} =
        Table.from(rows, types: %{"row" => :category, "col" => :category, "state" => :category})

      moved = Value.delivery(value, "cells", Delivery.new!(table))
      assert Target.targets(moved) == chosen
    end
  end
end
