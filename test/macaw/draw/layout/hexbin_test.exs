defmodule Macaw.Draw.Layout.HexbinTest do
  # Hexagonal binning of pixel points (spec/08 §10), adapted from visualize's
  # test/visualize/layout/hexbin_test.exs.
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Macaw.Draw.Layout.Hexbin

  doctest Hexbin

  # layouts-hexbin-rule
  @tag verifies: ["spec/08-draw-layouts.md#layouts-hexbin-rule"]
  test "points bin to the nearest lattice center in row-then-column order, the hexagon has the stated vertices, a non-positive radius is a fault, nil points are skipped, and two equal points in different rows stay two rows of the points output",
    do: layouts_hexbin_rule()

  defp layouts_hexbin_rule do
    r = 10
    dx = 2 * r * :math.sin(:math.pi() / 3)
    dy = 1.5 * r

    # A point at the origin bins to the origin's cell; an odd row is offset by half a
    # column; cells come row then column.
    points = [
      {dx * 2.1, 0},
      {0.4, -0.3},
      {dx * 0.5, dy},
      {nil, 4},
      {dx * 1.9, 0.2},
      {-dx * 0.9, -dy * 1.1}
    ]

    {:ok, cells} = Hexbin.bin(points, r)

    assert Enum.map(cells, &{&1.x, &1.y, &1.count, &1.points}) == [
             {-0.5 * dx, -dy, 1, [5]},
             {0.0, 0.0, 1, [1]},
             {2 * dx, 0.0, 2, [0, 4]},
             {0.5 * dx, dy, 1, [2]}
           ]

    # Every point's cell center is the nearest of the lattice's centers around it, the
    # band where two rows meet included.
    check all(
            x <- StreamData.float(min: -200.0, max: 200.0),
            y <- StreamData.float(min: -200.0, max: 200.0)
          ) do
      {:ok, [cell]} = Hexbin.bin([{x, y}], r)

      for drow <- -1..1, dcol <- -1..1 do
        row = round(cell.y / dy) + drow
        offset = if rem(row, 2) == 0, do: 0, else: 0.5
        col = round(cell.x / dx - offset) + dcol
        {ox, oy} = {(col + offset) * dx, row * dy}
        assert (x - cell.x) ** 2 + (y - cell.y) ** 2 <= (x - ox) ** 2 + (y - oy) ** 2 + 1.0e-9
      end
    end

    # The hexagon: six vertices at the circumradius, the first at −30° (upper right).
    %{commands: commands} = Hexbin.hexagon(5, 7, r)
    assert length(commands) == 7
    assert List.last(commands) == :Z

    for {{_tag, x, y}, i} <- Enum.with_index(Enum.drop(commands, -1)) do
      angle = :math.pi() / 3 * i - :math.pi() / 6
      assert_in_delta x, 5 + r * :math.cos(angle), 1.0e-12
      assert_in_delta y, 7 + r * :math.sin(angle), 1.0e-12
    end

    assert {:M, x0, y0} = hd(commands)
    assert x0 > 5 and y0 < 7

    for bad <- [0, -1, :big] do
      assert Hexbin.bin([{1, 1}], bad) == {:error, [{[:radius], {:type, :positive_number}}]}
    end

    # Two equal points in different rows stay two rows of the points output, in input order.
    {:ok, twins} = Hexbin.bin([{3, 3}, {nil, nil}, {3, 3}, {100, 0}], r)
    rows = Hexbin.columns(twins, :points, r)
    assert rows["row"] == [0, 2, 3]
    assert rows["count"] == [2, 2, 1]
    assert Enum.at(rows["cx"], 0) == Enum.at(rows["cx"], 1)

    cells = Hexbin.columns(twins, "cells", r)
    assert cells["count"] == [2, 1]
    assert cells["path"] == Enum.map(twins, &Hexbin.hexagon(&1.x, &1.y, r))
    assert Hexbin.columns(twins, :bins, r) == {:error, [{[:output], {:unknown, :output, :bins}}]}
  end
end
