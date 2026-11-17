defmodule Macaw.Frame.Transforms.Contour do
  @moduledoc """
  The `contour` step (spec/04 §7.2): iso-lines of a grid of values, by
  `Macaw.Draw.Contour` (`needs: [:frame]`).

  `field` holds the grid's values in row order over `size: [columns, rows]` (required),
  `thresholds` (`10`) a count or a list of values. One row per ring of every threshold:

  - without `bounds`, its `value` and closed `path`, the grid stretched to the plot;
  - with `bounds: [west, south, east, north]` in degrees, its `value` and `geometry`, a
    GeoJSON `"Polygon"` in degrees with the grid spanning the bounds (its first row the
    north edge), wound clockwise on a north-up map as `Macaw.Draw.Geo.Path` reads an
    exterior ring, for a following `projection` step to draw on a map (spec/04 decisions).

  A grid whose values are not `columns · rows` is `{"size", {:length, n}}`; an empty table
  has no rings.
  """
  @behaviour Macaw.Data.Transform

  alias Macaw.Data.Operations.Option
  alias Macaw.Data.Table
  alias Macaw.Draw.Contour
  alias Macaw.Frame.Transforms

  @keys %{size: "size", thresholds: "thresholds", grid: "size"}

  @impl true
  def name, do: "contour"

  @doc "What the frame is called when a data layer's rows are laid out by this step (spec/11 §2.2)."
  @spec phrase() :: String.t()
  def phrase, do: "contour plot"

  @impl true
  def options do
    [
      {"field", %Option{type: :field, required: true, doc: "the column of the grid's values"}},
      {"size",
       %Option{type: {:pair, {:integer, 1}}, required: true, doc: "the grid's [columns, rows]"}},
      {"thresholds",
       %Option{
         type: {:one_of, [{:integer, 1}, {:list, :number}]},
         default: 10,
         doc: "a count or the values contoured"
       }},
      {"bounds",
       %Option{
         type: {:list, :number, 4, 4},
         default: nil,
         doc: "[west, south, east, north] in degrees: rings as geometries"
       }}
    ]
  end

  @impl true
  def needs, do: [:frame]

  @impl true
  def outputs(%{"bounds" => [_, _, _, _]}, _columns),
    do: [{"value", :number}, {"geometry", :term}]

  def outputs(_node, _columns), do: [{"value", :number}, {"path", :term}]

  @impl true
  def run(%{"size" => [columns, rows]} = node, table, context) do
    with {:ok, plot} <- Transforms.size(%{}, context),
         {:ok, contours} <- contours(node, table, {columns, rows}) do
      layout =
        case node["bounds"] do
          [west, south, east, north] ->
            geometries(contours, {west, south, east, north}, {columns, rows})

          nil ->
            Contour.columns(contours, plot, {columns, rows})
        end

      case layout do
        %{} = layout -> Transforms.table(outputs(node, []), layout)
        {:error, faults} -> Transforms.fault(faults, @keys)
      end
    end
  end

  defp contours(node, table, grid) do
    if Table.size(table) == 0, do: {:ok, []}, else: computed(node, table, grid)
  end

  defp computed(node, table, grid) do
    with {:ok, contour} <- checked(Contour.new(size: grid, thresholds: node["thresholds"])) do
      case Contour.compute(contour, Transforms.values(table, node["field"])) do
        contours when is_list(contours) -> {:ok, contours}
        {:error, faults} -> Transforms.fault(faults, @keys)
      end
    end
  end

  defp checked({:ok, contour}), do: {:ok, contour}
  defp checked({:error, faults}), do: Transforms.fault(faults, @keys)

  # Every ring in degrees: column `x` at `west + x · (east − west) / (columns − 1)`, row `y`
  # at `north − y · (north − south) / (rows − 1)`, closed, each its own polygon.
  defp geometries(contours, {west, south, east, north}, {columns, rows}) do
    kx = (east - west) / max(columns - 1, 1)
    ky = (north - south) / max(rows - 1, 1)

    rings =
      for %{value: value, coordinates: polygons} <- contours, [ring] <- polygons do
        {value, ring |> clockwise() |> Enum.map(fn [x, y] -> [west + x * kx, north - y * ky] end)}
      end

    %{
      "value" => Enum.map(rings, &elem(&1, 0)),
      "geometry" =>
        Enum.map(rings, fn {_value, ring} -> %{"type" => "Polygon", "coordinates" => [ring]} end)
    }
  end

  # A ring wound clockwise in the grid's own axes, its rows running down: the shoelace sum
  # is positive for a clockwise ring there. Mapped with north at the top, that is clockwise
  # on a north-up map, an exterior ring as d3-geo reads one.
  defp clockwise(ring) do
    area =
      ring
      |> Enum.zip(tl(ring) ++ [hd(ring)])
      |> Enum.reduce(0, fn {[x0, y0], [x1, y1]}, sum -> sum + (x0 * y1 - x1 * y0) end)

    if area < 0, do: Enum.reverse(ring), else: ring
  end
end
