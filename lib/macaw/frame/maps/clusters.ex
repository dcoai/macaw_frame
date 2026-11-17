defmodule Macaw.Frame.Maps.Clusters do
  @moduledoc """
  `maps.clusters` (spec/13 §7.2), a second-cut map layer: points projected and grouped
  within `radius` pixels by the `point_cluster` spatial step (spec/04 §5.3's `cluster`,
  `Macaw.Frame.Transforms.PointCluster`) at the view's zoom, so the clusters re-run on
  every view change. A cluster of more than one point is a `circle` sized by its `count`
  through a `sqrt` scale with a `text` of the count over it; a lone point is drawn as
  `maps.points` draws one, a small circle. The two are macaw_data `filter`s of the step's
  rows by `count`. New in the second cut.

      iex> Macaw.Frame.Maps.Clusters.id()
      "maps.clusters"
  """

  use Macaw.Frame.Catalog.Build,
    id: "maps.clusters",
    kind: :layers,
    doc: "Clustered points: nearby points merged into a circle sized and labeled by its count."

  @doc "Its parameters (spec/13 §7.2)."
  @impl Macaw.Frame.Catalog
  @spec parameters() :: [{String.t(), map()}]
  def parameters do
    [
      param("radius", :number, 40, "how near points cluster, pixels"),
      param("point_radius", :number, 4, "a lone point's radius"),
      param("max_radius", :number, 22, "the greatest cluster's radius")
    ]
  end

  @doc "Its slot: `points`, a longitude, a latitude and the declared identity."
  @impl Macaw.Frame.Catalog
  @spec slots() :: %{String.t() => map()}
  def slots do
    %{
      "points" => %{
        requires: %{
          "longitude" => role(:number),
          "latitude" => role(:number),
          "id" => role([:category, :text], identity: true)
        },
        doc: "one row per point"
      }
    }
  end

  @doc "The fragment: projection and point_cluster under circles for clusters and lone points."
  @impl Macaw.Frame.Catalog
  @spec fragment() :: map()
  def fragment do
    clustered = fn test ->
      %{
        slot: "points",
        steps: [
          %{"op" => "projection", "fields" => ["longitude", "latitude"]},
          %{"op" => "point_cluster", "fields" => ["x", "y"], "radius" => var("radius")},
          %{"op" => "filter", "field" => "count", "test" => test, "value" => 1}
        ]
      }
    end

    %{
      vars: vars(parameters()),
      slots: slot_nodes(slots()),
      styles: %{
        "clusters.cluster" => %{
          fill: %{color: {:series, 1}, opacity: 0.85},
          stroke: %{color: {:color, "background"}, width: 2}
        },
        "clusters.count" => %{font: %{size: 11, weight: :bold}, fill: {:contrast, :under}},
        "clusters.point" => %{fill: {:series, 1}, stroke: {:color, "background"}}
      },
      frames: %{
        "main" => %{
          scales: %{
            "size" => %{
              kind: :sqrt,
              domain: [1, :auto],
              range: [var("point_radius"), var("max_radius")]
            }
          }
        }
      },
      layers: [
        %{
          id: "clusters.clusters",
          kind: "circle",
          data: clustered.("gt"),
          channels: %{"x" => "x", "y" => "y", "value" => "count"},
          options: %{radius: var("point_radius")},
          style: "clusters.cluster",
          label: %{text: "\#{field(count)}", anchor: :middle, fit: :hide, style: "clusters.count"}
        },
        %{
          id: "clusters.points",
          kind: "circle",
          data: clustered.("eq"),
          channels: %{"x" => "x", "y" => "y"},
          options: %{radius: var("point_radius")},
          style: "clusters.point"
        }
      ]
    }
  end

  @doc "Its fixture (spec/14 §1): sightings gathered about the cities, clustered."
  @impl Macaw.Frame.Catalog
  @spec fixtures() :: [map()]
  def fixtures do
    {fields, rows} = Macaw.Frame.Maps.Hexbin.sightings()

    [
      fixture("maps.clusters",
        site: %{
          "ref" => "maps.map",
          "bind" => %{"title" => "Sightings", "fit" => "points"},
          "stack" => [%{"ref" => "maps.clusters", "bind" => %{"radius" => 18}}]
        },
        slots: %{"points" => {Map.put(fields, "id", %{type: :text, identity: true}), rows}},
        bindings: %{"points" => %{"longitude" => "lon", "latitude" => "lat", "id" => "id"}}
      )
    ]
  end
end
