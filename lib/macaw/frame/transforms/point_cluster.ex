defmodule Macaw.Frame.Transforms.PointCluster do
  @moduledoc """
  The `point_cluster` step (spec/04 §5.3, §7.1): a map's marker clustering, points in
  pixels grouped within `radius` (`40`) by a grid-and-merge pass at the view's zoom. It is
  the spec's `cluster` step for points, named apart from the hierarchy's `cluster`
  (`Macaw.Frame.Transforms.Cluster`) so the two share one registry, as `density_2d` is
  named apart from `macaw_data`'s `density`.

  It reads the pixel points `fields: [x, y]` (`["x", "y"]` by default: a `projection`
  step's output), dropping a `nil` or non-numeric one. **Grid:** each point falls in the
  square cell of side `radius` holding it. **Merge:** cells are visited in the order their
  first point appears, and each joins the first cluster, in the order the clusters were
  made, whose center lies within `radius` of the cell's center and whose own first cell
  is the cell's or one of its eight neighbors; else it starts a cluster. A center is the
  mean of its points. The step answers one row per cluster, in the order made: `x`, `y`
  (its center), `count` and `members`, the identities of its points in row order: the
  `id` field's readings, else the rows' indexes.

  It needs the frame and the projection (`needs: [:frame, :projection]`), so it re-runs
  whenever the view changes: a zoom changes the points' pixels and the projection with
  them, and the pipeline keys the step by both (spec/04 §7.3).
  """
  @behaviour Macaw.Data.Transform

  alias Macaw.Data.Operations.Option
  alias Macaw.Frame.Transforms

  @impl true
  def name, do: "point_cluster"

  @impl true
  def options do
    [
      {"fields", %Option{type: {:pair, :field}, default: ["x", "y"], doc: "the pixel points"}},
      {"radius", %Option{type: :positive, default: 40, doc: "the clustering radius in pixels"}},
      {"id", %Option{type: :field, default: nil, doc: "the points' identities"}}
    ]
  end

  @impl true
  def needs, do: [:frame, :projection]

  @impl true
  def outputs(_node, _columns),
    do: [{"x", :number}, {"y", :number}, {"count", :number}, {"members", :term}]

  @impl true
  def run(%{"fields" => [x, y], "radius" => radius} = node, table, _context)
      when is_number(radius) and radius > 0 do
    size = Macaw.Data.Table.size(table)

    ids =
      case Map.get(node, "id") do
        nil -> :lists.seq(0, size - 1)
        field -> Transforms.values(table, field)
      end

    points =
      [Transforms.values(table, x), Transforms.values(table, y), ids, :lists.seq(0, size - 1)]
      |> Enum.zip_with(fn
        [px, py, id, row] when is_number(px) and is_number(py) -> {px, py, {row, id}}
        _dropped -> nil
      end)
      |> Enum.reject(&is_nil/1)

    clusters = points |> cells(radius) |> merged(radius)

    Transforms.table(outputs(node, []), %{
      "x" => Enum.map(clusters, &(&1.sx / &1.n)),
      "y" => Enum.map(clusters, &(&1.sy / &1.n)),
      "count" => Enum.map(clusters, & &1.n),
      "members" => Enum.map(clusters, &in_rows(&1.members))
    })
  end

  def run(_node, _table, _context), do: {:error, {"radius", {:type, :positive}}}

  # A cluster's identities in its points' row order.
  defp in_rows(members), do: members |> Enum.sort() |> Enum.map(&elem(&1, 1))

  # The grid: each point's cell, cells in the order their first point appears.
  defp cells(points, radius) do
    {cells, order} =
      Enum.reduce(points, {%{}, []}, fn {px, py, id}, {cells, order} ->
        key = {floor(px / radius), floor(py / radius)}

        case cells do
          %{^key => cell} ->
            {Map.put(cells, key, add(cell, px, py, [id])), order}

          _new ->
            {Map.put(cells, key, %{key: key, sx: px, sy: py, n: 1, members: [id]}), [key | order]}
        end
      end)

    order |> Enum.reverse() |> Enum.map(&Map.fetch!(cells, &1))
  end

  defp add(cluster, sx, sy, members, n \\ 1),
    do: %{
      cluster
      | sx: cluster.sx + sx,
        sy: cluster.sy + sy,
        n: cluster.n + n,
        members: members ++ cluster.members
    }

  # The merge: each cell joins the first cluster near enough, looked up among the clusters
  # whose first cell neighbors it, else starts one.
  defp merged(cells, radius) do
    {clusters, _by_cell, _count} =
      Enum.reduce(cells, {%{}, %{}, 0}, fn cell, {clusters, by_cell, count} ->
        {cx, cy} = {cell.sx / cell.n, cell.sy / cell.n}
        {gx, gy} = cell.key

        near =
          for dx <- -1..1, dy <- -1..1, index <- Map.get(by_cell, {gx + dx, gy + dy}, []) do
            index
          end
          |> Enum.sort()
          |> Enum.find(fn index ->
            c = Map.fetch!(clusters, index)
            :math.sqrt(:math.pow(c.sx / c.n - cx, 2) + :math.pow(c.sy / c.n - cy, 2)) <= radius
          end)

        case near do
          nil ->
            {Map.put(clusters, count, cell),
             Map.update(by_cell, cell.key, [count], &[count | &1]), count + 1}

          index ->
            joined = add(Map.fetch!(clusters, index), cell.sx, cell.sy, cell.members, cell.n)
            {Map.put(clusters, index, joined), by_cell, count}
        end
      end)

    for i <- 0..(map_size(clusters) - 1)//1, do: Map.fetch!(clusters, i)
  end
end
