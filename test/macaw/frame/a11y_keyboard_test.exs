defmodule Macaw.Frame.A11yKeyboardTest do
  # Keyboard reach (spec/11 §5): the points, a layer read by identity, a band grid, the
  # reach held on the server and its cost, and items placed once. Not async: it counts
  # calls and reductions.
  use ExUnit.Case, async: false

  alias Macaw.Data.{Delivery, Schema, Table}
  alias Macaw.Frame.{Events, Keyboard, Placements, Reach}
  alias Macaw.Frame.Layer.Read
  alias Macaw.Frame.Summary.Points
  alias Macaw.Frame.Test.{A11y, Calls, Work}

  defp long_line(n) do
    {:ok, table} =
      Table.new([
        {"x", :number, Enum.to_list(0..(n - 1))},
        {"y", :number, for(i <- 0..(n - 1), do: rem(i * 37, 101) * 1.0)}
      ])

    A11y.value(A11y.line_design(), %{"s" => table})
  end

  # A 9 × 9 band grid of states, each cell's identity declared (`col`, `row`), less the
  # cells `missing` (`{col, row}`).
  defp grid(missing \\ [], tooltip \\ %{template: "{state}"}) do
    names = for i <- 0..8, do: Integer.to_string(i)

    design = %{
      slots: %{"cells" => %{fields: ["col", "row", "state"]}},
      frames: %{
        "main" =>
          A11y.frame(%{
            "x" => %{kind: :band, domain: names},
            "y" => %{kind: :band, domain: names}
          })
      },
      layers: [
        %{
          kind: "rect",
          id: "cells",
          data: "cells",
          channels: %{"x0" => "col", "x1" => "col", "y0" => "row", "y1" => "row"},
          tooltip: tooltip
        }
      ]
    }

    rows =
      for r <- 0..8, c <- 0..8, {c, r} not in missing do
        state = if rem(c + r, 2) == 0, do: "hidden", else: "shown"
        %{"col" => Integer.to_string(c), "row" => Integer.to_string(r), "state" => state}
      end

    schema =
      Schema.new!(%{
        "col" => %{type: :category, identity: true},
        "row" => %{type: :category, identity: true},
        "state" => %{type: :category}
      })

    A11y.value(design, %{"cells" => rows}, schemas: %{"cells" => schema})
  end

  # -- §5.1 -------------------------------------------------------------------------------

  # a11y-points-rule
  @tag verifies: ["spec/11-accessibility.md#a11y-points-rule"]
  test "a 50,000-row line has 50,000 points and the 3rd reads \"y, 3 of 50000: x …, y …\"; a point in a polar Frame has no position and is still read",
    do: a11y_points_rule()

  defp a11y_points_rule do
    value = long_line(50_000)
    reach = Reach.new(value, Placements.new(value))
    assert Reach.series(reach) == [%{name: "y", count: 50_000, grid: false}]
    assert Reach.count(reach) == 50_000
    point = Reach.point(reach, {0, 2})
    assert point.text == "y, 3 of 50000: x 2, y 74"
    assert is_number(point.x) and is_number(point.y)
    # Nothing is sampled: the last row is a point too.
    # Written to four significant digits as its axis writes it (§2.4).
    assert Reach.point(reach, {0, 49_999}).text =~ "y, 50000 of 50000: x 50,000, y "

    polar = %{
      slots: %{"s" => %{fields: ["k", "n"]}},
      frames: %{
        "main" => %{
          kind: "polar",
          scales: %{"angle" => %{kind: :band}, "r" => %{kind: :linear, domain: [0, :auto]}}
        }
      },
      layers: [%{kind: "rose", data: "s", channels: %{"angle" => "k", "value" => "n"}}]
    }

    rows = for {k, n} <- [{"n", 4}, {"e", 2}, {"s", 6}], do: %{"k" => k, "n" => n}
    reach = Reach.new(A11y.value(polar, %{"s" => rows}))
    point = Reach.point(reach, {0, 2})
    assert {point.x, point.y} == {nil, nil}
    assert point.text == "n, 3 of 3: k s, n 6"
  end

  # -- §5.2 -------------------------------------------------------------------------------

  # a11y-identity-rule
  @tag verifies: ["spec/11-accessibility.md#a11y-identity-rule"]
  test "a band × band grid of states with a declared identity is one series named by the layer's id, each readout naming its cell's identity and its tooltip text",
    do: a11y_identity_rule()

  defp a11y_identity_rule do
    value = grid()
    reach = Reach.new(value, Placements.new(value))
    assert Reach.series(reach) == [%{name: "cells", count: 81, grid: true}]
    point = Reach.point(reach, {0, 40})
    assert point.text == "cells, 41 of 81: col 4, row 4, hidden"
    assert is_number(point.x) and is_number(point.y)
    assert Reach.point(reach, {0, 41}).text == "cells, 42 of 81: col 5, row 4, shown"
  end

  # -- §5.3 -------------------------------------------------------------------------------

  # a11y-grid-rule
  @tag verifies: ["spec/11-accessibility.md#a11y-grid-rule"]
  test "in a 9×9 band grid ArrowRight moves to the next cell of the row skipping empty cells and stays at the edge; Enter on a point of a layer with event \"cell_click\" emits the event a click on that cell emits",
    do: a11y_grid_rule()

  defp a11y_grid_rule do
    value = grid([{2, 4}, {3, 4}], %{template: "{state}", event: "cell_click"})
    reach = Reach.new(value, Placements.new(value))
    cell = fn at -> Reach.point(reach, at).cell end
    # Row 4 holds col 0, 1, 4, 5, …: index 36 is (0, 4), 37 (1, 4), 38 (4, 4).
    assert cell.({0, 37}) == {1, 4}
    assert Reach.move(reach, {0, 37}, [:next]) == {0, 38}
    assert cell.({0, 38}) == {4, 4}
    # At the row's end it stays; down moves by row to the same column.
    last = Reach.move(reach, {0, 38}, [:next, :next, :next, :next, :next, :next])
    assert cell.(last) == {8, 4}
    assert Reach.move(reach, last, [:next]) == last
    assert cell.(Reach.move(reach, {0, 37}, [:next_series])) == {1, 5}

    # Enter on a keyed point is the click on its cell: the layer's event with the row's
    # declared identity and fields, never an ordinal.
    point = Reach.point(reach, {0, 38})
    assert %{event: "cell_click", item: item} = point.key
    [drawn] = for i <- Events.items(value.drawing), i.item == item, do: i
    assert drawn.identity == %{"col" => "4", "row" => "4"}
    assert {:ok, event} = Events.click(value, item)
    assert event.name == "cell_click"
    assert event.identity == %{"col" => "4", "row" => "4"}
    assert ["state", "hidden"] in event.value
    refute Enum.any?(event.value, &match?([_, 38], &1))
    assert Reach.keyed(reach, item) == {0, 38}
  end

  # -- §5.4 -------------------------------------------------------------------------------

  # a11y-reach-rule
  @tag verifies: ["spec/11-accessibility.md#a11y-reach-rule"]
  test "over a 50,000-row line, new/2 builds no point, point/2 builds one, move/3 of [:next, :next, :last] lands where three key presses would, find/2 follows a row into a reach with ten more rows, and nearest/2 snaps as the crosshair does; an unarmed Frame holds no reach",
    do: a11y_reach_rule()

  defp a11y_reach_rule do
    value = long_line(50_000)
    placements = Placements.new(value)

    {calls, reach} = Calls.count(fn -> Reach.new(value, placements) end, [{Points, :build, 2}])
    assert calls[{Points, :build, 2}] == 0
    {calls, _point} = Calls.count(fn -> Reach.point(reach, {0, 7}) end, [{Points, :build, 2}])
    assert calls[{Points, :build, 2}] == 1

    one_by_one =
      Enum.reduce([:next, :next, :last], nil, fn move, at -> Reach.move(reach, at, [move]) end)

    assert Reach.move(reach, nil, [:next, :next, :last]) == one_by_one
    assert one_by_one == {0, 49_999}
    assert Reach.move(reach, {0, 5}, [:previous, :previous]) == {0, 3}
    assert Reach.move(reach, {0, 0}, [:previous]) == {0, 0}

    # A row followed into a reach with ten more rows before it.
    {:ok, more} =
      Table.new([
        {"x", :number, Enum.to_list(-10..49_999)},
        {"y", :number, for(i <- -10..49_999, do: rem(abs(i) * 37, 101) * 1.0)}
      ])

    later = Macaw.Frame.delivery(value, "s", Delivery.new!(more))
    again = Reach.new(later, Placements.new(later))
    assert Reach.find(again, Reach.identity(reach, {0, 1234})) == {0, 1244}

    # nearest/2 snaps as the crosshair does: the least horizontal distance, then of the
    # points within half a unit of it the least vertical.
    small = long_line(20)
    small_reach = Reach.new(small, Placements.new(small))
    %{x: x, y: y} = Reach.point(small_reach, {0, 7})
    assert Reach.nearest(small_reach, {x + 3, y + 150}) == {0, 7}
    %{x: x, y: y} = Reach.point(reach, {0, 300})
    %{x: nx, y: ny} = Reach.point(reach, Reach.nearest(reach, {x, y}))
    assert abs(nx - x) <= 0.5 and ny == y

    # Unarmed, the Frame holds no reach; arming indexes it, disarming drops it.
    assert value.keyboard == nil
    {answer, armed} = Macaw.Frame.request(value, {"arm", nil})
    assert answer["points"] == 50_000
    assert %Reach{} = armed.keyboard.reach
    {_answer, disarmed} = Macaw.Frame.request(armed, {"disarm", nil})
    assert disarmed.keyboard == nil

    # A key request answers one point, and a following answer is written once armed.
    payload = %{"from" => nil, "moves" => ["next", "next"], "seq" => 3}
    {answer, stood} = Macaw.Frame.request(armed, {"key", payload})

    assert %{"seq" => 3, "at" => [0, 1], "points" => 50_000, "point" => %{"text" => text}} =
             answer

    assert text =~ "y, 2 of 50000"
    followed = Macaw.Frame.delivery(stood, "s", Delivery.new!(more))
    assert followed.keyboard.at == {0, 11}
    assert A11y.render(followed) =~ ~s(data-mw-point=)
  end

  # a11y-reach-cost
  @tag verifies: ["spec/11-accessibility.md#a11y-reach-cost"]
  test "indexing a 50,000-row series stays within the reductions bound 12-performance pins, and an answer's reductions do not grow with the series' length",
    do: a11y_reach_cost()

  defp a11y_reach_cost do
    value = long_line(50_000)
    placements = Placements.new(value)

    # spec/12 §5.6: a followed point costs a 50,000-row line under 300,000 reductions a
    # frame; the index is its largest part.
    {indexing, reach} = Work.reductions(fn -> Reach.new(value, placements) end)
    assert indexing < 300_000, "#{indexing} reductions to index"

    {followed, _value} =
      Work.reductions(fn ->
        Keyboard.follow(%{value | keyboard: %{reach: reach, at: {0, 25_000}, seq: 1}}, value)
      end)

    assert followed < 300_000, "#{followed} reductions to follow"

    # One answer: under 2,000 (spec/12 §5.6), wherever the point is, at 5,000 rows as at
    # 50,000.
    small = long_line(5_000)
    small_reach = Reach.new(small, Placements.new(small))

    answer = fn reach, at ->
      elem(
        Work.reductions(fn -> Keyboard.answer(reach, 1, Reach.move(reach, at, [:next])) end),
        0
      )
    end

    big = answer.(reach, {0, 40_000})
    little = answer.(small_reach, {0, 4_000})
    assert big < 2_000, "#{big} reductions an answer"
    assert big <= little * 1.25 + 50, "#{big} at 50,000 rows against #{little} at 5,000"
  end

  # -- §5.5 -------------------------------------------------------------------------------

  # a11y-placements-rule
  @tag verifies: ["spec/11-accessibility.md#a11y-placements-rule"]
  test "a realization that draws a 2,500-cell grid and answers a keyboard move places each cell once; the points read through the placements equal the points placed again",
    do: a11y_placements_rule()

  defp a11y_placements_rule do
    names = for i <- 0..49, do: Integer.to_string(i)

    design = %{
      slots: %{"cells" => %{fields: ["col", "row", "v"]}},
      frames: %{
        "main" =>
          A11y.frame(%{
            "x" => %{kind: :band, domain: names},
            "y" => %{kind: :band, domain: names}
          })
      },
      layers: [
        %{
          kind: "rect",
          data: "cells",
          channels: %{"x0" => "col", "x1" => "col", "y0" => "row", "y1" => "row"}
        }
      ]
    }

    rows = for r <- names, c <- names, do: %{"col" => c, "row" => r, "v" => 1}

    schema =
      Schema.new!(%{
        "col" => %{type: :category, identity: true},
        "row" => %{type: :category, identity: true},
        "v" => %{type: :number}
      })

    {calls, {value, answer}} =
      Calls.count(
        fn ->
          value = A11y.value(design, %{"cells" => rows}, schemas: %{"cells" => schema})
          {_armed, armed} = Macaw.Frame.request(value, {"arm", nil})

          {answer, _} =
            Macaw.Frame.request(
              armed,
              {"key", %{"from" => [0, 0], "moves" => ["next"], "seq" => 1}}
            )

          {value, answer}
        end,
        [{Read, :place_layer, 3}]
      )

    # One layer drawn once and answered once: placed once.
    assert calls[{Read, :place_layer, 3}] == 1
    assert answer["at"] == [0, 1]

    # The points read through the placements equal the points placed again.
    placed = Reach.new(value, Placements.new(value))
    again = Reach.new(unplaced(value), nil)
    assert Reach.count(placed) == 2_500

    for i <- [0, 1, 49, 50, 1_234, 2_499],
        do: assert(Reach.point(placed, {0, i}) == Reach.point(again, {0, i}))
  end

  # The value with its placements forgotten, so a reader places every layer itself.
  defp unplaced(value) do
    layers =
      for layer <- value.drawing.layers,
          do: %{layer | layer: Map.update!(layer.layer, "context", &Map.delete(&1, :placed))}

    %{value | drawing: %{value.drawing | layers: layers} |> Map.delete(:entries)}
  end
end
