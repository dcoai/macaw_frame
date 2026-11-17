defmodule Macaw.Frame.Transforms.Projection do
  @moduledoc """
  The `projection` step (spec/04 §7.2): positions through the frame's projection
  (`needs: [:projection]`), by `Macaw.Draw.Geo.Path`.

  `fields: [longitude, latitude]` adds `x` and `y`; `field`, a GeoJSON geometry (or a
  `{longitude, latitude}` point), adds its projected `path` and its centroid as `x`, `y`.
  A row the projection clips keeps its place with `nil`s (visualize D-130), so a scale
  inferring its domain sees every row whatever the viewpoint. Bad data (a missing or
  non-numeric coordinate, a geometry that is no map) is dropped. Neither option is
  `{"fields", :required}`.
  """
  @behaviour Macaw.Data.Transform

  alias Macaw.Data.Operations.Option
  alias Macaw.Draw.Geo.Path, as: GeoPath
  alias Macaw.Draw.Geo.Projection
  alias Macaw.Frame.Transforms

  @impl true
  def name, do: "projection"

  @impl true
  def options do
    [
      {"fields",
       %Option{type: {:pair, :field}, default: nil, doc: "the longitude and latitude columns"}},
      {"field", %Option{type: :field, default: nil, doc: "the column of GeoJSON geometries"}}
    ]
  end

  @impl true
  def needs, do: [:projection]

  @impl true
  def outputs(node, columns), do: Transforms.merged(columns, added(node))

  defp added(%{"field" => field}) when field != nil,
    do: [{"path", :term}, {"x", :number}, {"y", :number}]

  defp added(_node), do: [{"x", :number}, {"y", :number}]

  @impl true
  def run(node, table, context) do
    with {:ok, projection} <- projection(context) do
      layout =
        case node do
          %{"field" => field} when field != nil ->
            GeoPath.project_geometries(projection, Transforms.values(table, field))

          %{"fields" => [lon, lat]} ->
            GeoPath.project_points(
              projection,
              Transforms.values(table, lon),
              Transforms.values(table, lat)
            )

          _neither ->
            {:error, [{[:fields], :required}]}
        end

      case layout do
        %{"row" => rows} -> Transforms.joined(table, added(node), rows, layout)
        {:error, faults} -> Transforms.fault(faults, %{fields: "fields"})
      end
    end
  end

  defp projection(%{projection: %Projection{} = projection}), do: {:ok, projection}
  defp projection(%{projection: nil}), do: {:ok, nil}
  defp projection(_context), do: {:error, {"op", {:needs, :projection}}}
end
