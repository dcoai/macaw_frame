defmodule Macaw.Frame.Maps.Hexbin do
  @moduledoc """
  `maps.hexbin` (spec/13 §6.4), a map layer: the slot's points projected, then binned into
  hexagons of a radius in pixels by the `hexbin` step, each cell filled by its count
  through `hexbin.color`, a `sequential` scale over `[0, auto]`, with its titled legend
  inside the map's bottom left. The cells are in pixels, so a view change bins again.
  Copied from the gallery's hexbin chart (`examples/lib/examples/charts/hexbin_chart.ex`).

      iex> Macaw.Frame.Maps.Hexbin.id()
      "maps.hexbin"
  """

  use Macaw.Frame.Catalog.Build,
    id: "maps.hexbin",
    kind: :layers,
    doc: "Hexagonal bins of a map's points, each filled by how many points it holds."

  @doc "Its parameters (spec/13 §6.4)."
  @impl Macaw.Frame.Catalog
  @spec parameters() :: [{String.t(), map()}]
  def parameters do
    [
      param("radius", :number, 20, "a hexagon's radius, pixels"),
      param("opacity", :number, 0.8, "a cell's opacity"),
      param("legend_title", :text, "Count", "the legend's title")
    ]
  end

  @doc "Its slot: `points`, a longitude and a latitude, and an optional weight."
  @impl Macaw.Frame.Catalog
  @spec slots() :: %{String.t() => map()}
  def slots do
    %{
      "points" => %{
        requires: %{
          "longitude" => role(:number),
          "latitude" => role(:number),
          "weight" => role(:number, optional: true)
        },
        doc: "one row per point"
      }
    }
  end

  @doc "The fragment: projection, then hexbin, under one path layer."
  @impl Macaw.Frame.Catalog
  @spec fragment() :: map()
  def fragment do
    %{
      vars: vars(parameters()),
      slots: slot_nodes(slots()),
      styles: %{
        "hexbin.cell" => %{
          fill: %{color: {:field, "count"}},
          stroke: %{color: {:color, "axis"}, opacity: 0.5, width: 1},
          opacity: var("opacity")
        }
      },
      frames: %{
        "main" => %{
          scales: %{"hexbin.color" => %{kind: :sequential, domain: [0, :auto]}},
          legend: %{
            scale: "hexbin.color",
            position: :bottom_left,
            inside: true,
            title: var("legend_title")
          }
        }
      },
      layers: [
        %{
          id: "hexbin.cells",
          kind: "path",
          data: %{
            slot: "points",
            steps: [
              %{"op" => "projection", "fields" => ["longitude", "latitude"]},
              %{"op" => "hexbin", "fields" => ["x", "y"], "radius" => var("radius")}
            ]
          },
          channels: %{"path" => "path"},
          scales: %{"color" => "hexbin.color"},
          style: "hexbin.cell"
        }
      ]
    }
  end

  @doc "Its fixture (spec/14 §1): sightings clustered about the cities."
  @impl Macaw.Frame.Catalog
  @spec fixtures() :: [map()]
  def fixtures do
    [
      fixture("maps.hexbin",
        site: %{
          "ref" => "maps.map",
          "bind" => %{"title" => "Sightings", "fit" => "points"},
          "stack" => [%{"ref" => "maps.hexbin", "bind" => %{"radius" => 14}}]
        },
        slots: %{"points" => sightings()},
        bindings: %{"points" => %{"longitude" => "lon", "latitude" => "lat"}}
      )
    ]
  end

  @doc false
  # About 120 points scattered about the cities, deterministic: `{schema fields, rows}`. A
  # delivery of them again stays under a third of compiling the map (spec/12 §2).
  def sightings do
    {_fields, cities} = Macaw.Frame.Maps.Points.cities()

    rows =
      for {city, c} <- Enum.with_index(cities), i <- 0..11 do
        spread = 0.4 + city["population"] / 10
        a = i * 2.399 + c
        r = spread * :math.sqrt((i + 1) / 12)

        %{
          "lon" => Float.round(city["lon"] + r * :math.cos(a) * 1.5, 4),
          "lat" => Float.round(city["lat"] + r * :math.sin(a), 4),
          "region" => city["country"],
          "id" => "#{city["city"]}-#{i}"
        }
      end

    {%{
       "lon" => %{type: :number},
       "lat" => %{type: :number},
       "region" => %{type: :category},
       "id" => %{type: :text, identity: true}
     }, rows}
  end
end
