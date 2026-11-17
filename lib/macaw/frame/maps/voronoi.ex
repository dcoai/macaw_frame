defmodule Macaw.Frame.Maps.Voronoi do
  @moduledoc """
  `maps.voronoi` (spec/13 §6.7), a map layer: each projected point's Voronoi cell bounded
  by the plot, outlined in `axis` and filled by `category` when `fill_by` asks, with the
  points' dashed hull from `delaunay(output: "hull")` on demand. A pick on a cell writes its
  point's identity, so the cells are the points' nearest-neighbor hit areas. Copied from
  the gallery's scatter plot's Voronoi (`examples/lib/examples/charts/scatter_plot.ex`).

      iex> Macaw.Frame.Maps.Voronoi.id()
      "maps.voronoi"
  """

  use Macaw.Frame.Catalog.Build,
    id: "maps.voronoi",
    kind: :layers,
    doc: "Voronoi cells of a map's points: each point's nearest-neighbor area."

  @doc "Its parameters (spec/13 §6.7)."
  @impl Macaw.Frame.Catalog
  @spec parameters() :: [{String.t(), map()}]
  def parameters do
    [
      param("stroke_width", :number, 1, "a cell's outline width"),
      param(
        "fill_by",
        {:enum, ["none", "category"]},
        "none",
        "fill each cell by its point's category"
      ),
      param("show_hull", :boolean, false, "the points' dashed hull")
    ]
  end

  @doc "Its slot: `points`, a longitude and a latitude, an optional category and identity."
  @impl Macaw.Frame.Catalog
  @spec slots() :: %{String.t() => map()}
  def slots do
    %{
      "points" => %{
        requires: %{
          "longitude" => role(:number),
          "latitude" => role(:number),
          "category" => role([:category, :text], optional: true),
          "id" => role([:category, :text], identity: true, optional: true)
        },
        doc: "one row per point"
      }
    }
  end

  @doc "The fragment: projection, then voronoi, under a path layer, and the hull's."
  @impl Macaw.Frame.Catalog
  @spec fragment() :: map()
  def fragment do
    projected = %{"op" => "projection", "fields" => ["longitude", "latitude"]}

    %{
      vars: vars(parameters()),
      slots: slot_nodes(slots()),
      interaction: %{pick: true},
      styles: %{
        "voronoi.cell" => %{
          fill:
            choose("fill_by", %{
              "category" => %{color: {:field, "category"}, opacity: 0.3},
              :else => :none
            }),
          stroke: %{color: {:color, "axis"}, width: var("stroke_width")}
        },
        "voronoi.hull" => %{
          fill: :none,
          stroke: %{color: {:color, "axis"}, width: 1, dash: "4 3"}
        }
      },
      frames: %{"main" => %{scales: %{"voronoi.color" => %{kind: :ordinal}}}},
      layers: [
        %{
          id: "voronoi.cells",
          kind: "path",
          data: %{
            slot: "points",
            steps: [projected, %{"op" => "voronoi", "fields" => ["x", "y"]}]
          },
          channels: %{"path" => "path"},
          scales: %{"color" => "voronoi.color"},
          style: "voronoi.cell"
        },
        %{
          id: "voronoi.hull",
          kind: "path",
          data: %{
            slot: "points",
            steps: [projected, %{"op" => "delaunay", "fields" => ["x", "y"], "output" => "hull"}]
          },
          channels: %{"path" => "path"},
          style: "voronoi.hull",
          show: var("show_hull")
        }
      ]
    }
  end

  @doc "Its fixture (spec/14 §1): the cities' cells, filled by country, with the hull."
  @impl Macaw.Frame.Catalog
  @spec fixtures() :: [map()]
  def fixtures do
    [
      fixture("maps.voronoi",
        site: %{
          "ref" => "maps.map",
          "bind" => %{"title" => "Nearest city", "fit" => "points", "fit_padding" => 40},
          "stack" => [
            %{"ref" => "maps.voronoi", "bind" => %{"fill_by" => "category", "show_hull" => true}},
            %{"ref" => "maps.points"}
          ]
        },
        slots: %{"points" => Macaw.Frame.Maps.Points.cities()},
        bindings: %{"points" => Macaw.Frame.Maps.Points.city_bindings()}
      )
    ]
  end
end
