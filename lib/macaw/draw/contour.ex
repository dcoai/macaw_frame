defmodule Macaw.Draw.Contour do
  @moduledoc """
  Iso-lines through a scalar grid by marching squares (spec/09 §11), copied from
  visualize's `Visualize.Contour` and the `contour` step of its
  `Visualize.Chart.Transform.Geo` (visualize D-72, D-112).

      iex> {:ok, c} = Macaw.Draw.Contour.new(size: {4, 4}, thresholds: [7.5])
      iex> [%{value: 7.5, type: "MultiPolygon", coordinates: [[ring]]}] =
      ...>   Macaw.Draw.Contour.compute(c, [[0, 0, 0, 0], [0, 5, 5, 0], [0, 5, 10, 5], [0, 0, 5, 0]])
      iex> ring
      [[1.5, 2], [2, 1.5], [2.5, 2], [2, 2.5], [1.5, 2]]

  One map per threshold, `%{value, type: "MultiPolygon", coordinates}`, each polygon a list
  holding a single ring of `[x, y]` in grid units (`x` the column, `y` the row, clamped to
  the grid). A corner is inside at or above the threshold; the grid is padded with a border
  of its minimum less 1000, so a region touching the edge closes along it; saddles emit two
  segments; a crossing never sits on a corner (D-112); a ring closes on its exact start
  point; and a threshold costs time linear in the cells, the grid indexed once (D-72).
  Holes are not told from outer rings: each ring is its own polygon.
  """

  alias Macaw.Draw.Geo.Options
  alias Macaw.Draw.IR

  defstruct width: 1, height: 1, thresholds: [], smooth: true

  @type contour_result :: %{value: number(), type: String.t(), coordinates: [[[[number()]]]]}
  @type t :: %__MODULE__{
          width: pos_integer(),
          height: pos_integer(),
          thresholds: [number()] | pos_integer(),
          smooth: boolean()
        }
  @typedoc "A refusal: faults with their paths."
  @type error :: {:error, [Macaw.Layers.Fault.t()]}

  @doc """
  A contour generator, its options checked at once (spec/09 §11.1): `size`
  (`{columns, rows}` of positive integers, `{1, 1}`), `thresholds` (a list of numbers, or a
  positive integer count, `[]`) and `smooth` (`true`: crossings interpolated linearly;
  `false`: at edge midpoints).
  """
  @spec new(keyword() | map()) :: {:ok, t()} | error
  def new(opts \\ []) do
    with {:ok, v} <-
           Options.read(opts, [
             {:size, {1, 1}, &size/1},
             {:thresholds, [], &thresholds/1},
             {:smooth, true, &Options.boolean/1}
           ]) do
      {w, h} = v.size
      {:ok, %__MODULE__{width: w, height: h, thresholds: v.thresholds, smooth: v.smooth}}
    end
  end

  @doc false
  # A grid size: two positive integers.
  @spec size(term()) :: {:ok, {pos_integer(), pos_integer()}} | {:error, term()}
  def size(v) do
    case Options.pair(v) do
      {:ok, {w, h}} when is_integer(w) and is_integer(h) and w > 0 and h > 0 -> {:ok, {w, h}}
      _other -> {:error, {:type, :size}}
    end
  end

  @doc false
  # Thresholds: a list of numbers or a positive integer count.
  @spec thresholds(term()) :: {:ok, [number()] | pos_integer()} | {:error, term()}
  def thresholds(n) when is_integer(n) and n > 0, do: {:ok, n}

  def thresholds(list) when is_list(list) do
    if Enum.all?(list, &is_number/1), do: {:ok, list}, else: {:error, {:type, :thresholds}}
  end

  def thresholds(_v), do: {:error, {:type, :thresholds}}

  @doc """
  The contours of `grid` at every threshold (spec/09 §11.1–§11.2). The grid is a list of
  rows (their count the height, the first row's length the width, overriding `size`) or a
  flat list indexed `y · width + x` of `size`'s dimensions; a flat list of another length,
  or rows of unequal length, is `{:error, [{[:grid], {:length, expected}}]}`. A `nil` cell
  (or any that is no number) reads as the grid's minimum less 1; a grid with no number, or
  no threshold, gives no contours. A count `n` of thresholds is `n` values strictly inside
  the data range.
  """
  @spec compute(t(), [[number() | nil]] | [number() | nil]) :: [contour_result()] | error
  def compute(%__MODULE__{} = contour, grid) when is_list(grid) do
    with {:ok, values, width, height} <- read_grid(grid, contour) do
      case values do
        nil ->
          []

        values ->
          padded = pad_grid(values, width, height)

          for threshold <- resolve_thresholds(contour.thresholds, values) do
            %{
              value: threshold,
              type: "MultiPolygon",
              coordinates: march_squares(padded, width, height, threshold, contour.smooth)
            }
          end
      end
    end
  end

  def compute(%__MODULE__{}, _grid), do: {:error, [{[1], {:type, :list}}]}
  def compute(_contour, _grid), do: bad()

  @doc """
  The work one `compute/2` does, as counts (spec/09 §11.2, visualize #271): `reads`, the
  padded cells the marching visits, once per threshold; `segments`, the segments it
  builds; `hops`, the points the ring-following steps through.

      iex> {:ok, c} = Macaw.Draw.Contour.new(size: {4, 4}, thresholds: [3])
      iex> cost = Macaw.Draw.Contour.cost(c, for(y <- 0..3, x <- 0..3, do: x + y))
      iex> {cost.reads, cost.hops <= cost.segments}
      {25, true}
  """
  @spec cost(t(), [[number()]] | [number()]) ::
          %{reads: non_neg_integer(), segments: non_neg_integer(), hops: non_neg_integer()}
          | error
  def cost(%__MODULE__{} = contour, grid) when is_list(grid) do
    with {:ok, values, width, height} <- read_grid(grid, contour) do
      case values do
        nil ->
          %{reads: 0, segments: 0, hops: 0}

        values ->
          {padded_values, padded_width, padded_height} = pad_grid(values, width, height)
          reads = (padded_width - 1) * (padded_height - 1)

          Enum.reduce(
            resolve_thresholds(contour.thresholds, values),
            %{reads: 0, segments: 0, hops: 0},
            fn threshold, acc ->
              segments =
                build_segments(
                  padded_values,
                  padded_width,
                  padded_height,
                  threshold,
                  contour.smooth
                )

              hops = segments |> connect_segments() |> Enum.map(&(length(&1) - 1)) |> Enum.sum()

              %{
                reads: acc.reads + reads,
                segments: acc.segments + length(segments),
                hops: acc.hops + hops
              }
            end
          )
      end
    end
  end

  def cost(%__MODULE__{}, _grid), do: {:error, [{[1], {:type, :list}}]}
  def cost(_contour, _grid), do: bad()

  @doc """
  One IR path per threshold, `%{value, path}`: `M … L …` per ring, and `Z` only when the
  ring's last point is its first (spec/09 §11.2).
  """
  @spec paths([contour_result()]) :: [%{value: number(), path: IR.Path.t()}] | error
  def paths(contours) when is_list(contours) do
    if Enum.all?(contours, &result?/1),
      do: Enum.map(contours, &%{value: &1.value, path: rings_path(&1.coordinates, false)}),
      else: {:error, [{[], {:type, :contours}}]}
  end

  def paths(_contours), do: {:error, [{[], {:type, :contours}}]}

  @doc """
  The grid layer's columns (spec/09 §11.2): one row per ring of every threshold, `"value"`
  and `"path"` (closed), each `[x, y]` stretched over a `{w, h}` plot from a grid of
  `{columns, rows}` as `{x · w / max(columns − 1, 1), y · h / max(rows − 1, 1)}`. No
  contours give no rows (visualize #1111, D-303).
  """
  @spec columns([contour_result()], {number(), number()}, {pos_integer(), pos_integer()}) ::
          %{String.t() => [term()]} | error
  def columns(contours, {w, h}, {cols, rows})
      when is_list(contours) and is_number(w) and is_number(h) and is_integer(cols) and
             is_integer(rows) do
    if Enum.all?(contours, &result?/1) do
      {sx, sy} = {w / max(cols - 1, 1), h / max(rows - 1, 1)}

      ring_rows =
        for %{value: value, coordinates: polygons} <- contours, [ring] <- polygons do
          {value, rings_path([[Enum.map(ring, fn [x, y] -> [x * sx, y * sy] end)]], true)}
        end

      %{"value" => Enum.map(ring_rows, &elem(&1, 0)), "path" => Enum.map(ring_rows, &elem(&1, 1))}
    else
      {:error, [{[], {:type, :contours}}]}
    end
  end

  def columns(contours, size, grid) do
    {:error,
     if(is_list(contours), do: [], else: [{[], {:type, :contours}}]) ++
       if(match?({w, h} when is_number(w) and is_number(h), size),
         do: [],
         else: [{[1], {:type, :size}}]
       ) ++
       if(match?({c, r} when is_integer(c) and is_integer(r), grid),
         do: [],
         else: [{[2], {:type, :size}}]
       )}
  end

  defp result?(%{value: v, coordinates: c}) when is_number(v) and is_list(c), do: true
  defp result?(_other), do: false

  @doc false
  # Rings as one IR path: `M … L …` each, closed with `Z` always when `close?`, else when
  # its last point is its first.
  @spec rings_path([[[[number()]]]], boolean()) :: IR.Path.t()
  def rings_path(polygons, close?) do
    commands =
      Enum.flat_map(polygons, fn
        [[[x0, y0] | rest]] when rest != [] or close? ->
          closed? = close? or List.last(rest) == [x0, y0]

          [{:M, x0, y0} | Enum.map(rest, fn [x, y] -> {:L, x, y} end)] ++
            if(closed?, do: [:Z], else: [])

        _ring ->
          []
      end)

    %IR.Path{commands: commands}
  end

  defp bad, do: {:error, [{[], {:type, :contour}}]}

  # ============================================
  # Marching Squares Implementation
  # ============================================

  # The 16 cases for marching squares
  # Each case defines which edges have crossings
  # Edges: 0=top, 1=right, 2=bottom, 3=left
  @cases %{
    0 => [],
    1 => [{3, 2}],
    2 => [{2, 1}],
    3 => [{3, 1}],
    4 => [{1, 0}],
    # Saddle point
    5 => [{3, 0}, {1, 2}],
    6 => [{2, 0}],
    7 => [{3, 0}],
    8 => [{0, 3}],
    9 => [{0, 2}],
    # Saddle point
    10 => [{0, 1}, {2, 3}],
    11 => [{0, 1}],
    12 => [{1, 3}],
    13 => [{1, 2}],
    14 => [{2, 3}],
    15 => []
  }

  defp march_squares(
         {padded_values, padded_width, padded_height},
         width,
         height,
         threshold,
         smooth?
       ) do
    # Build contour segments on the padded grid
    segments = build_segments(padded_values, padded_width, padded_height, threshold, smooth?)

    # Connect segments into rings
    rings = connect_segments(segments)

    # Convert rings to polygon coordinates, adjusting for padding offset
    # Each ring becomes one polygon (outer or hole)
    Enum.map(rings, fn ring ->
      [
        Enum.map(ring, fn {x, y} ->
          # Offset by -1 to account for padding, and clamp to original bounds
          [max(0, min(width - 1, x - 1)), max(0, min(height - 1, y - 1))]
        end)
      ]
    end)
  end

  # Pad the grid with a border of very low values to close boundary contours. The result is
  # a tuple indexed `y * padded_width + x`, built once per compute (D-72).
  defp pad_grid(values, width, height) do
    min_val = Enum.min(values) - 1000
    cells = List.to_tuple(values)
    cell_count = tuple_size(cells)

    # Create padded grid (width+2 x height+2)
    padded_width = width + 2
    padded_height = height + 2

    padded =
      for y <- 0..(padded_height - 1)//1, x <- 0..(padded_width - 1)//1 do
        # Border cells get the minimum value; interior cells the original (offset by 1).
        index = (y - 1) * width + (x - 1)

        if x == 0 or y == 0 or x == padded_width - 1 or y == padded_height - 1 or
             index >= cell_count do
          min_val
        else
          elem(cells, index)
        end
      end

    {List.to_tuple(padded), padded_width, padded_height}
  end

  defp build_segments(values, width, height, threshold, smooth?) do
    # Iterate over each cell (excluding boundary)
    for y <- 0..(height - 2)//1,
        x <- 0..(width - 2)//1,
        reduce: [] do
      acc ->
        # Get corner values
        v0 = get_value(values, width, x, y)
        v1 = get_value(values, width, x + 1, y)
        v2 = get_value(values, width, x + 1, y + 1)
        v3 = get_value(values, width, x, y + 1)

        # Determine case (0-15) based on which corners are above threshold
        case_index =
          if(v0 >= threshold, do: 8, else: 0) +
            if(v1 >= threshold, do: 4, else: 0) +
            if(v2 >= threshold, do: 2, else: 0) +
            if v3 >= threshold, do: 1, else: 0

        # Get edge crossings for this case
        edges = Map.get(@cases, case_index, [])

        # Convert edge crossings to segments, prepended and reversed at the end so the
        # list is in cell order.
        Enum.reduce(edges, acc, fn {from_edge, to_edge}, acc ->
          from_point = edge_point(x, y, from_edge, v0, v1, v2, v3, threshold, smooth?)
          to_point = edge_point(x, y, to_edge, v0, v1, v2, v3, threshold, smooth?)
          [{from_point, to_point} | acc]
        end)
    end
    |> Enum.reverse()
  end

  defp edge_point(x, y, edge, v0, v1, v2, v3, threshold, smooth?) do
    case edge do
      0 ->
        # Top edge (between v0 and v1)
        t = if smooth?, do: interpolate_t(v0, v1, threshold), else: 0.5
        {x + t, y}

      1 ->
        # Right edge (between v1 and v2)
        t = if smooth?, do: interpolate_t(v1, v2, threshold), else: 0.5
        {x + 1, y + t}

      2 ->
        # Bottom edge (between v3 and v2)
        t = if smooth?, do: interpolate_t(v3, v2, threshold), else: 0.5
        {x + t, y + 1}

      3 ->
        # Left edge (between v0 and v3)
        t = if smooth?, do: interpolate_t(v0, v3, threshold), else: 0.5
        {x, y + t}
    end
  end

  # A crossing never sits on a corner (spec/07 §6.3, D-112): `t` stays in the edge's
  # interior, so a corner on the threshold puts the crossing a hair along each of its edges
  # and two cells share a crossing only through the edge they share.
  @edge_eps 1.0e-6

  defp interpolate_t(v0, v1, threshold) do
    if v1 == v0 do
      0.5
    else
      min(1 - @edge_eps, max(@edge_eps, (threshold - v0) / (v1 - v0)))
    end
  end

  defp get_value(values, width, x, y), do: elem(values, y * width + x)

  # Rings are traced through a map from each segment's start point to its ends; a point's
  # entry is taken out of the map as it is followed, so every segment is visited at most
  # once and the tracing is linear in the segment count (spec/07 §6.3, D-72).
  defp connect_segments([]), do: []

  defp connect_segments(segments) do
    start_map =
      Enum.reduce(segments, %{}, fn {from, to}, start_map ->
        Map.update(start_map, from, [to], &[to | &1])
      end)

    connect_rings(segments, start_map, MapSet.new(), [])
  end

  # A point that a ring continued from has no segment left to start a ring; a ring's other
  # points (its start, and the point it closed on) may still head a segment of the cell
  # order, which then begins a ring of its own, as it always did.
  defp connect_rings([], _start_map, _used, rings), do: rings

  defp connect_rings([{start_point, next_point} | rest], start_map, used, rings) do
    if MapSet.member?(used, start_point) do
      connect_rings(rest, start_map, used, rings)
    else
      {ring, start_map, used} =
        follow_ring(start_point, next_point, start_map, used, [start_point], 1)

      # The ring's points are used up, whichever segments they still carried
      start_map = Enum.reduce(ring, start_map, &Map.delete(&2, &1))
      connect_rings(rest, start_map, used, [ring | rings])
    end
  end

  defp follow_ring(start_point, current_point, start_map, used, ring, count) do
    ring = [current_point | ring]
    count = count + 1

    # A ring closes on its exact start point, never on a near neighbor (D-112).
    if count > 2 and current_point == start_point do
      # Ring is closed
      {Enum.reverse(ring), start_map, used}
    else
      case Map.pop(start_map, current_point) do
        {nil, start_map} ->
          # No continuation, return what we have
          {Enum.reverse(ring), start_map, used}

        {[next | _], start_map} ->
          used = MapSet.put(used, current_point)
          follow_ring(start_point, next, start_map, used, ring, count)
      end
    end
  end

  # The grid as a flat list of numbers with its width and height, every non-number cell
  # read as the minimum less 1, or `nil` values for a grid with no number.
  defp read_grid([], _contour), do: {:ok, nil, 0, 0}

  defp read_grid([first | _] = rows, _contour) when is_list(first) do
    width = length(first)

    if Enum.all?(rows, &(is_list(&1) and length(&1) == width)),
      do: filled(List.flatten(rows), width, length(rows)),
      else: {:error, [{[:grid], {:length, width}}]}
  end

  defp read_grid(values, %__MODULE__{width: w, height: h}) do
    if length(values) == w * h,
      do: filled(values, w, h),
      else: {:error, [{[:grid], {:length, w * h}}]}
  end

  defp filled(values, width, height) do
    case Enum.filter(values, &is_number/1) do
      [] ->
        {:ok, nil, width, height}

      numbers ->
        low = Enum.min(numbers) - 1
        {:ok, Enum.map(values, &if(is_number(&1), do: &1, else: low)), width, height}
    end
  end

  defp resolve_thresholds(thresholds, _values) when is_list(thresholds), do: thresholds

  defp resolve_thresholds(count, values) when is_integer(count) and count > 0 do
    {min_val, max_val} = Enum.min_max(values)
    step = (max_val - min_val) / (count + 1)
    for i <- 1..count//1, do: min_val + i * step
  end
end
