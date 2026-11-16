defmodule Macaw.Draw.Polygon do
  @moduledoc """
  Polygon measures (spec/07 §21), copied from visualize's `Visualize.Polygon` over lists of
  `{x, y}` tuples; a polygon is implicitly closed. Geographic polygons, contours and
  Voronoi cells (spec/09) measure through this module.

      iex> square = [{0, 0}, {100, 0}, {100, 100}, {0, 100}]
      iex> {Macaw.Draw.Polygon.area(square), Macaw.Draw.Polygon.centroid(square)}
      {10000.0, {50.0, 50.0}}

  `hull/1` is Andrew's monotone chain, `O(n log n)`; every other measure is one pass over
  the points (visualize read them by position, a square of their count). A list holding a
  term that is no pair of numbers is `{[i], {:type, :point}}` at its index.
  """

  alias Macaw.Draw.Scale.Check

  @type point :: {number(), number()}
  @type polygon :: [point()]
  @typedoc "A refusal: faults with their paths."
  @type error :: {:error, [Macaw.Layers.Fault.t()]}

  @doc """
  The signed shoelace area: positive when the vertices wind counter-clockwise in a y-up
  frame (clockwise on screen, where y points down); `0.0` for fewer than three points.
  """
  @spec area(polygon()) :: float() | error
  def area(polygon), do: with_points(polygon, &signed_area/1)

  @doc """
  The area-weighted centroid: `{0.0, 0.0}` for `[]`, the point itself for one, the midpoint
  for two, the vertex mean when `|area| < 1.0e-10`.
  """
  @spec centroid(polygon()) :: point() | error
  def centroid(polygon), do: with_points(polygon, &do_centroid/1)

  @doc "The sum of edge lengths, the closing edge included; `0.0` for fewer than two points."
  @spec perimeter(polygon()) :: float() | error
  def perimeter(polygon) do
    with_points(polygon, fn
      [] -> 0.0
      [_] -> 0.0
      points -> edges(points, 0.0, &(&2 + distance(&1)))
    end)
  end

  @doc """
  Whether `point` is inside, by even-odd ray casting; `false` for fewer than three points.
  A point exactly on an edge may answer either.
  """
  @spec contains?(polygon(), point()) :: boolean() | error
  def contains?(polygon, {px, py}) when is_number(px) and is_number(py) do
    with_points(polygon, fn
      points when length(points) < 3 ->
        false

      points ->
        crossings =
          edges(points, 0, fn {{x0, y0}, {x1, y1}}, n ->
            if y0 > py != y1 > py and px < (x1 - x0) * (py - y0) / (y1 - y0) + x0,
              do: n + 1,
              else: n
          end)

        rem(crossings, 2) == 1
    end)
  end

  def contains?(polygon, _point) when is_list(polygon), do: {:error, [{[1], {:type, :point}}]}
  def contains?(_polygon, _point), do: Check.bad(:list)

  @doc """
  The convex hull by Andrew's monotone chain: counter-clockwise (y-up), collinear points
  and duplicates removed; two or fewer points are returned unchanged.
  """
  @spec hull([point()]) :: polygon() | error
  def hull(points) do
    with_points(points, fn
      points when length(points) <= 2 ->
        points

      points ->
        sorted = points |> Enum.sort() |> Enum.dedup()
        lower = chain(sorted, [])
        upper = chain(Enum.reverse(sorted), [])
        Enum.reverse(tl(lower)) ++ Enum.reverse(tl(upper))
    end)
  end

  @doc "`{min_x, min_y, max_x, max_y}`, or `nil` for `[]`."
  @spec bounds(polygon()) :: {number(), number(), number(), number()} | nil | error
  def bounds(polygon) do
    with_points(polygon, fn
      [] ->
        nil

      [{x, y} | rest] ->
        Enum.reduce(rest, {x, y, x, y}, fn {x, y}, {x0, y0, x1, y1} ->
          {min(x0, x), min(y0, y), max(x1, x), max(y1, y)}
        end)
    end)
  end

  @doc "The length of the open polyline: no closing edge."
  @spec path_length([point()]) :: float() | error
  def path_length(points) do
    with_points(points, fn
      [] ->
        0.0

      [first | rest] ->
        rest
        |> Enum.reduce({first, 0.0}, fn p, {q, sum} -> {p, sum + distance({q, p})} end)
        |> elem(1)
    end)
  end

  defp signed_area(points) when length(points) < 3, do: 0.0

  defp signed_area(points),
    do: edges(points, 0, fn {{x0, y0}, {x1, y1}}, sum -> sum + (x0 * y1 - x1 * y0) end) / 2

  defp do_centroid([]), do: {0.0, 0.0}
  defp do_centroid([point]), do: point
  defp do_centroid([{x0, y0}, {x1, y1}]), do: {(x0 + x1) / 2, (y0 + y1) / 2}

  defp do_centroid(points) do
    a = signed_area(points)

    if abs(a) < 1.0e-10 do
      {n, sx, sy} =
        Enum.reduce(points, {0, 0, 0}, fn {x, y}, {n, sx, sy} -> {n + 1, sx + x, sy + y} end)

      {sx / n, sy / n}
    else
      {cx, cy} =
        edges(points, {0, 0}, fn {{x0, y0}, {x1, y1}}, {cx, cy} ->
          cross = x0 * y1 - x1 * y0
          {cx + (x0 + x1) * cross, cy + (y0 + y1) * cross}
        end)

      k = 1 / (6 * a)
      {cx * k, cy * k}
    end
  end

  # One pass over the closed polygon's edges, the last back to the first point.
  defp edges([first | rest], acc, fun), do: edges(rest, first, first, fun, acc)

  defp edges([], last, first, fun, acc), do: fun.({last, first}, acc)
  defp edges([p | rest], q, first, fun, acc), do: edges(rest, p, first, fun, fun.({q, p}, acc))

  defp distance({{x0, y0}, {x1, y1}}),
    do: :math.sqrt((x1 - x0) * (x1 - x0) + (y1 - y0) * (y1 - y0))

  # One side of Andrew's chain, its points reversed (the last kept first): each point pops
  # the points that would make a turn that is not to the left.
  defp chain([], acc), do: acc

  defp chain([p | rest], [b, a | more] = acc),
    do: if(cross(a, b, p) <= 0, do: chain([p | rest], [a | more]), else: chain(rest, [p | acc]))

  defp chain([p | rest], acc), do: chain(rest, [p | acc])

  defp cross({x1, y1}, {x2, y2}, {x3, y3}), do: (x2 - x1) * (y3 - y1) - (y2 - y1) * (x3 - x1)

  defp with_points(points, fun) when is_list(points) do
    case Enum.find_index(points, &(not point?(&1))) do
      nil -> fun.(points)
      i -> {:error, [{[i], {:type, :point}}]}
    end
  end

  defp with_points(_points, _fun), do: Check.bad(:list)

  defp point?({x, y}), do: is_number(x) and is_number(y)
  defp point?(_term), do: false
end
