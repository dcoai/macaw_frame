defmodule Macaw.Frame.Reach do
  @moduledoc """
  A Frame's keyboard points held on the server, answered one at a time (spec/11 §5.4),
  copied from visualize's `Visualize.Chart.Reach` (#1070, #1071, D-278).

  `new/2` reads each series' value, series and key columns once from the delivery's
  packed columns and keeps them indexed (`Macaw.Frame.Summary.Points`), **none built**. The
  series, their order and every readout are the summary's, and nothing is sampled: a
  50,000-row series has 50,000 points. A point is built only when asked for (`point/2`),
  its position read by index from the placements (`Macaw.Frame.Placements`) and its
  readout written for it alone, so an answer costs one point wherever it is.

  | Function | Contract |
  |---|---|
  | `new/2` | the Frame's points indexed, none built; `placements` the same realization's, or `nil` |
  | `series/1`, `count/1` | each series' name, count and whether it is a grid; how many points in all |
  | `point/2` | `%{series, index, text, x, y, row, layer, key, cell}`, or `nil` where there is none |
  | `move/3` | the moves folded from a point, or from none, as pressing the keys one after another would |
  | `identity/2`, `find/2` | what names a point's row, and the same row in a later realization's reach |
  | `nearest/2` | the point a click at a position picks |
  | `keyed/2` | the point whose key names that layer and row |

  **A Frame indexes its reach only while its keyboard is armed** (§5.6,
  `Macaw.Frame.Keyboard`): an unarmed Frame holds none.
  """

  alias Macaw.Frame.Placements
  alias Macaw.Frame.Summary.Points

  defstruct points: %Points{}

  @typedoc "A Frame's keyboard points, indexed."
  @type t :: %__MODULE__{points: Points.t()}

  @typedoc "A point by its series and its index in it, both from zero."
  @type at :: {non_neg_integer(), non_neg_integer()}

  @typedoc """
  A move: within the series, across series at the same index, to the series' ends; a
  pointer's `{:at, {x, y}}`, the point a click there picks; `{:keyed, key}`, the point a
  drawn item's key names.
  """
  @type move ::
          :next
          | :previous
          | :next_series
          | :previous_series
          | :first
          | :last
          | {:at, {number(), number()}}
          | {:keyed, term()}

  @moves [:next, :previous, :next_series, :previous_series, :first, :last]

  @doc false
  # The moves this module knows by name, the only ones a request's string maps to.
  @spec moves() :: [atom(), ...]
  def moves, do: @moves

  @doc """
  The Frame's keyboard points of a realized value, indexed and none built; `placements`
  the same realization's (`Macaw.Frame.Placements.new/1`), whose pixels each point's
  position is read from, or `nil` to place what it reads.
  """
  @spec new(term(), Placements.t() | nil) :: t()
  def new(realized, placements \\ nil),
    do: %__MODULE__{points: Points.index(realized, placements)}

  @doc "Each series as `%{name, count, grid}`, in the summary's order."
  @spec series(term()) :: [%{name: String.t(), count: non_neg_integer(), grid: boolean()}]
  def series(%__MODULE__{points: %Points{series: series}}) do
    for %{name: name, count: count, grid?: grid?} <- Tuple.to_list(series),
        do: %{name: name, count: count, grid: grid?}
  end

  def series(_reach), do: []

  @doc "How many points the series hold."
  @spec count(term()) :: non_neg_integer()
  def count(%__MODULE__{points: %Points{series: series}}),
    do: series |> Tuple.to_list() |> Enum.reduce(0, &(&1.count + &2))

  def count(_reach), do: 0

  @doc "The point at `{series, index}`, built alone; `nil` where there is none."
  @spec point(term(), term()) :: map() | nil
  def point(%__MODULE__{points: points}, {s, i}) when is_integer(s) and is_integer(i),
    do: Points.build(points, {s, i})

  def point(_reach, _at), do: nil

  @doc """
  Where `moves` land from `from` (`nil` for no point yet), folded as pressing their keys
  one after another would: next and previous within the series, the next and previous
  series at the same index clamped to its points, the ends, each stopping at the ends;
  the first move from none lands on the first point of the first series; in a grid, next
  and previous by column and the series moves by row, each to the nearest cell holding a
  point; `{:at, xy}` the point a click there picks, `{:keyed, key}` the point a key
  names, each keeping the point where none is. `nil` for a Frame with no points, or a
  `from` or move it cannot read.
  """
  @spec move(term(), term(), term()) :: at() | nil
  def move(%__MODULE__{points: %Points{series: series}} = reach, from, moves)
      when is_list(moves) do
    cond do
      count(reach) == 0 or tuple_size(series) == 0 -> nil
      not (from == nil or match?({s, i} when is_integer(s) and is_integer(i), from)) -> nil
      true -> Enum.reduce(moves, clamp(reach, from), &step(reach, &2, &1))
    end
  end

  def move(_reach, _from, _moves), do: nil

  defp step(reach, at, {:at, {x, y}}) when is_number(x) and is_number(y),
    do: nearest(reach, {x, y}) || at

  defp step(reach, at, {:keyed, key}), do: keyed(reach, key) || at
  defp step(reach, nil, move) when move in [:first, :last], do: ends(reach, 0, move)
  defp step(reach, nil, move) when move in @moves, do: clamp(reach, {0, 0})
  defp step(reach, {s, _i}, move) when move in [:first, :last], do: ends(reach, s, move)

  defp step(%__MODULE__{points: %Points{series: series}} = reach, {s, _i} = at, move)
       when move in @moves do
    case elem(series, s) do
      %{grid: %{} = grid} -> grid_step(grid, at, move)
      _series -> list_step(reach, at, move)
    end
  end

  defp step(_reach, at, _unknown), do: at

  defp list_step(reach, {s, i}, :next), do: clamp(reach, {s, i + 1})
  defp list_step(reach, {s, i}, :previous), do: clamp(reach, {s, i - 1})
  defp list_step(reach, {s, i}, :next_series), do: clamp(reach, {s + 1, i})
  defp list_step(reach, {s, i}, :previous_series), do: clamp(reach, {s - 1, i})

  # In a grid, the nearest point from `at` by one column or one row, skipping empty
  # cells; the point itself at the grid's edge.
  defp grid_step(grid, {s, i} = at, move) do
    {dc, dr} =
      case move do
        :next -> {1, 0}
        :previous -> {-1, 0}
        :next_series -> {0, 1}
        :previous_series -> {0, -1}
      end

    case elem(grid.cells, i) do
      nil -> at
      {c, r} -> walk(grid, s, {c + dc, r + dr}, {dc, dr}) || at
    end
  end

  defp walk(%{columns: columns, rows: rows} = grid, s, {c, r}, {dc, dr})
       when c >= 0 and r >= 0 and c < columns and r < rows do
    case grid.at do
      %{{^c, ^r} => i} -> {s, i}
      _empty -> walk(grid, s, {c + dc, r + dr}, {dc, dr})
    end
  end

  defp walk(_grid, _s, _cell, _by), do: nil

  defp ends(reach, s, :first), do: clamp(reach, {s, 0})
  defp ends(reach, s, :last), do: clamp(reach, {s, :last})

  # A point clamped into the series there are: the series first, then the index into its
  # points; `nil` when the series clamped to has none.
  defp clamp(_reach, nil), do: nil

  defp clamp(%__MODULE__{points: %Points{series: series}}, {s, i}) do
    s = s |> max(0) |> min(tuple_size(series) - 1)

    case elem(series, s) do
      %{count: 0} -> nil
      %{count: n} when i == :last -> {s, n - 1}
      %{count: n} -> {s, i |> max(0) |> min(n - 1)}
    end
  end

  @doc """
  What names the row behind the point at `at`, for `find/2` in a later realization's
  reach: the series' name, the index, and the point's position reading (the `x` of a
  line, a bar's category), or its declared identity for a point read by identity. `nil`
  where there is no point.
  """
  @spec identity(term(), term()) :: term()
  def identity(%__MODULE__{points: %Points{series: series} = points}, {s, i} = at)
      when is_integer(s) and is_integer(i) do
    case Points.ref(points, at) do
      nil -> nil
      _ref -> {elem(series, s).name, i, Points.reading(points, at)}
    end
  end

  def identity(_reach, _at), do: nil

  @doc """
  The point of `identity`'s row in this reach: the series of the same name, else the
  first; in it, the row with the same position reading, found by halving when the series
  is ordered by it, else its nearest neighbor in that order; a point read by identity by
  its identity; else the same index, clamped. `nil` for a Frame with no points.
  """
  @spec find(term(), term()) :: at() | nil
  def find(%__MODULE__{points: %Points{series: series}} = reach, {name, i, wanted})
      when is_integer(i) do
    if count(reach) == 0 do
      nil
    else
      case Enum.find_index(Tuple.to_list(series), &(&1.name == name)) do
        nil -> clamp(reach, {0, i})
        s -> found(reach, s, i, wanted)
      end
    end
  end

  def find(_reach, _identity), do: nil

  defp found(reach, s, i, {:row, identity}) when identity != nil do
    n = series_count(reach, s)

    found =
      Enum.find(0..(n - 1)//1, fn j ->
        Points.reading(reach.points, {s, j}) == {:row, identity}
      end)

    clamp(reach, {s, found || i})
  end

  defp found(reach, s, i, {:reading, wanted}) when wanted != nil do
    n = series_count(reach, s)
    read = &reading_at(reach, {s, &1})

    case order(read.(0), read.(n - 1)) do
      :unordered ->
        clamp(reach, {s, i})

      direction ->
        j = halve(read, wanted, direction, 0, n)
        clamp(reach, {s, nearest_of(read, wanted, j, n)})
    end
  end

  defp found(reach, s, i, _none), do: clamp(reach, {s, i})

  defp reading_at(reach, at) do
    case Points.reading(reach.points, at) do
      {:reading, value} -> value
      _other -> nil
    end
  end

  # The first index whose reading is not before `wanted` in the series' order.
  defp halve(_read, _wanted, _direction, lo, hi) when lo >= hi, do: lo

  defp halve(read, wanted, direction, lo, hi) do
    mid = div(lo + hi, 2)

    if before?(read.(mid), wanted, direction),
      do: halve(read, wanted, direction, mid + 1, hi),
      else: halve(read, wanted, direction, lo, mid)
  end

  # Of the rows either side of where `wanted` falls, the one whose reading is it, else the
  # nearer by number, else the later.
  defp nearest_of(read, wanted, j, n) do
    candidates = Enum.filter([j - 1, j], &(&1 >= 0 and &1 < n))

    Enum.find(candidates, &(compare(read.(&1), wanted) == :eq)) ||
      Enum.min_by(candidates, &distance(read.(&1), wanted), fn -> 0 end)
  end

  defp distance(a, b) when is_number(a) and is_number(b), do: abs(a - b)

  defp distance(%DateTime{} = a, %DateTime{} = b),
    do: abs(DateTime.diff(a, b, :microsecond))

  defp distance(_a, _b), do: 0

  defp order(first, last) do
    case compare(first, last) do
      :gt -> :descending
      :unordered -> :unordered
      _lt_or_eq -> :ascending
    end
  end

  defp before?(value, wanted, :ascending), do: compare(value, wanted) == :lt
  defp before?(value, wanted, :descending), do: compare(value, wanted) == :gt

  defp compare(a, b) when is_number(a) and is_number(b),
    do: if(a < b, do: :lt, else: if(a > b, do: :gt, else: :eq))

  defp compare(%struct{} = a, %struct{} = b) when struct in [DateTime, NaiveDateTime, Date],
    do: struct.compare(a, b)

  defp compare(a, b) when is_binary(a) and is_binary(b),
    do: if(a < b, do: :lt, else: if(a > b, do: :gt, else: :eq))

  defp compare(_a, _b), do: :unordered

  defp series_count(%__MODULE__{points: %Points{series: series}}, s), do: elem(series, s).count

  @doc """
  The point a click at `{x, y}`, in the Frame's pixels, picks: the least horizontal
  distance, then of points within half a unit of it the least vertical, as the crosshair
  snaps; `nil` where no point is placed.
  """
  @spec nearest(term(), term()) :: at() | nil
  def nearest(%__MODULE__{points: %Points{series: series} = points}, {x, y})
      when is_number(x) and is_number(y) do
    best =
      for s <- 0..(tuple_size(series) - 1)//1,
          {position, i} <- Enum.with_index(Points.positions(points, s)),
          position != nil,
          reduce: nil do
        best ->
          {px, py} = position
          dx = abs(px - x)
          dy = abs(py - y)

          if best == nil or dx < elem(best, 2) - 0.5 or
               (abs(dx - elem(best, 2)) <= 0.5 and dy < elem(best, 3)),
             do: {s, i, dx, dy},
             else: best
      end

    case best do
      nil -> nil
      {s, i, _dx, _dy} -> {s, i}
    end
  end

  def nearest(_reach, _xy), do: nil

  @doc """
  The point whose key names a drawn item: its key's `item`, `<frame>.<layer>.<row>` as
  the drawing writes it (`data-mw-item`), given as the string or as a key map; `nil`
  where no point carries it.
  """
  @spec keyed(term(), term()) :: at() | nil
  def keyed(%__MODULE__{points: points}, item) when is_binary(item),
    do: Points.keyed(points, item)

  def keyed(%__MODULE__{} = reach, %{item: item}), do: keyed(reach, item)
  def keyed(%__MODULE__{} = reach, %{"item" => item}), do: keyed(reach, item)
  def keyed(_reach, _key), do: nil
end
