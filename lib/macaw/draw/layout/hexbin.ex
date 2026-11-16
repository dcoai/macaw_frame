defmodule Macaw.Draw.Layout.Hexbin do
  @moduledoc """
  Hexagonal binning of points of the plane, d3-hexbin's lattice (spec/08 §10).

      iex> {:ok, [cell]} = Macaw.Draw.Layout.Hexbin.bin([{1, 1}, {-1, 2}], 20)
      iex> {cell.x, cell.y, cell.count, cell.points}
      {0.0, 0.0, 2, [0, 1]}

  It is pixel binning: the Frame bins positions after projection or scaling, never data
  values. For a circumradius `r`, columns are `dx = 2r · sin(π/3)` apart and rows
  `dy = 1.5r`, every odd row offset by half a column; a point belongs to the cell whose
  center is nearest: `row = round(y / dy)`, `col = round(x / dx − offset)`, and a point
  in the band where two rows' hexagons meet goes to the other row's cell when its center
  is nearer, d3-hexbin's correction measured in the plane's units. The hexagons
  are pointy-topped, as d3-hexbin draws them. A cell keeps the input positions of its
  points, so two equal points in different rows stay two rows. This is visualize's
  `Visualize.Layout.Hexbin` with `Visualize.Chart.Transform.Geo` `hexbin/2`.
  """

  alias Macaw.Draw.IR.Path
  alias Macaw.Draw.Layout

  @typedoc "A non-empty cell: its center, its count and its points' input positions, ascending."
  @type cell :: %{x: float(), y: float(), count: pos_integer(), points: [non_neg_integer()]}

  @doc """
  The non-empty cells of the lattice over `points`, `{x, y}` each, in lattice order, row
  then column (§10). A point with a coordinate that is not a number (a `nil`) is skipped,
  its position in no cell's `points`. A radius that is not a positive number is
  `{[:radius], {:type, :positive_number}}`.
  """
  @spec bin([{number() | nil, number() | nil}], number()) :: {:ok, [cell()]} | Layout.error()
  def bin(points, radius) when is_list(points) and is_number(radius) and radius > 0 do
    dx = radius * 2 * :math.sin(:math.pi() / 3)
    dy = radius * 1.5

    cells =
      points
      |> Enum.with_index()
      |> Enum.flat_map(fn
        {{x, y}, i} when is_number(x) and is_number(y) ->
          [{cell(x / dx, y / dy, dx, dy), i}]

        _skipped ->
          []
      end)
      |> Enum.group_by(&elem(&1, 0), &elem(&1, 1))
      |> Enum.sort()
      |> Enum.map(fn {{row, col}, members} ->
        %{x: (col + offset(row)) * dx, y: row * dy, count: length(members), points: members}
      end)

    {:ok, cells}
  end

  def bin(points, _radius) when is_list(points),
    do: {:error, [{[:radius], {:type, :positive_number}}]}

  def bin(points, radius), do: Layout.types([{points, :list}, {radius, :positive_number}])

  defp offset(row), do: if(rem(row, 2) == 0, do: 0.0, else: 0.5)

  # The lattice cell `{row, col}` of a point in lattice units: rounded to the nearest row
  # and the column within it, then, for a point in the band where two rows' hexagons
  # meet, moved to the other row's diagonal cell when its center is nearer, as d3-hexbin
  # does. d3 compares the two in lattice units, whose x and y are scaled unequally; here
  # they are compared in the plane's own units, so the cell is the nearest exactly.
  defp cell(px, py, dx, dy) do
    row = round(py)
    px = px - offset(row)
    col = round(px)
    py1 = py - row

    if abs(py1) * 3 > 1 do
      px1 = px - col
      col2 = col + if(px < col, do: -1, else: 1) / 2
      row2 = row + if(py < row, do: -1, else: 1)
      px2 = px - col2
      py2 = py - row2

      if (px1 * dx) ** 2 + (py1 * dy) ** 2 > (px2 * dx) ** 2 + (py2 * dy) ** 2,
        do: {row2, round(col2 + if(rem(row, 2) == 0, do: -1, else: 1) / 2)},
        else: {row, col}
    else
      {row, col}
    end
  end

  @doc """
  The closed hexagon of `radius` at the center (§10): vertices at the angles
  `π/3 · i − π/6` for `i` in `0..5`, measured clockwise on screen from +x, the first at
  −30° (the upper right), pointy-topped as d3-hexbin's.
  """
  @spec hexagon(number(), number(), number()) :: Path.t() | Layout.error()
  def hexagon(cx, cy, radius) when is_number(cx) and is_number(cy) and is_number(radius) do
    [{x0, y0} | rest] =
      for i <- 0..5 do
        angle = :math.pi() / 3 * i - :math.pi() / 6
        {cx + radius * :math.cos(angle), cy + radius * :math.sin(angle)}
      end

    Layout.path([{:M, x0, y0} | Enum.map(rest, fn {x, y} -> {:L, x, y} end)] ++ [:Z])
  end

  def hexagon(cx, cy, radius),
    do: Layout.types([{cx, :number}, {cy, :number}, {radius, :number}])

  @doc """
  The columns of the cells (§10). `:cells`: one row per cell, `"row"` (`nil`: a cell is no
  input row), `"x"`, `"y"`, `"count"`, `"path"` (its hexagon at `radius`). `:points`: one
  row per binned input point in input order, `"row"`, `"cx"`, `"cy"`, `"count"`.
  """
  @spec columns([cell()], atom() | String.t(), number()) ::
          %{String.t() => [term()]} | Layout.error()
  def columns(cells, output, radius)
      when is_list(cells) and (is_atom(output) or is_binary(output)) and is_number(radius) do
    case {Layout.spell(output, [:cells, :points]), Enum.all?(cells, &cell?/1)} do
      {_output, false} ->
        {:error, [{[], {:type, :cells}}]}

      {{:ok, :cells}, true} ->
        %{
          "row" => Enum.map(cells, fn _ -> nil end),
          "x" => Enum.map(cells, & &1.x),
          "y" => Enum.map(cells, & &1.y),
          "count" => Enum.map(cells, & &1.count),
          "path" => Enum.map(cells, &hexagon(&1.x, &1.y, radius))
        }

      {{:ok, :points}, true} ->
        rows =
          cells
          |> Enum.flat_map(fn cell -> Enum.map(cell.points, &{&1, cell}) end)
          |> Enum.sort_by(&elem(&1, 0))

        %{
          "row" => Enum.map(rows, &elem(&1, 0)),
          "cx" => Enum.map(rows, &elem(&1, 1).x),
          "cy" => Enum.map(rows, &elem(&1, 1).y),
          "count" => Enum.map(rows, &elem(&1, 1).count)
        }

      {:error, true} ->
        {:error, [{[:output], {:unknown, :output, output}}]}
    end
  end

  def columns(cells, output, radius),
    do: Layout.types([{cells, :list}, {output, :spelling}, {radius, :number}])

  defp cell?(%{x: x, y: y, count: c, points: p}),
    do: is_number(x) and is_number(y) and is_integer(c) and is_list(p)

  defp cell?(_cell), do: false
end
