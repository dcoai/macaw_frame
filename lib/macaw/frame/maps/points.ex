defmodule Macaw.Frame.Maps.Points do
  @moduledoc """
  `maps.points` (spec/13 §6.3), a map layer: each row's longitude and latitude projected
  through the map's projection (a clipped or malformed one keeps its row with no
  position, so nothing draws for it), a circle sized through a `sqrt` `size` scale when
  `size` is bound, colored by `category` through `points.color` with its legend inside the
  map's bottom left, and a pick writing the row's declared identity. Copied from the
  gallery's marathon field and day/night GPS satellites
  (`examples/lib/examples/charts/marathon/field.ex`, `day_night_gps.ex`).

      iex> Macaw.Frame.Maps.Points.id()
      "maps.points"
  """

  use Macaw.Frame.Catalog.Build,
    id: "maps.points",
    kind: :layers,
    doc:
      "Points on a map: a circle per row at its longitude and latitude, sized and colored by data."

  @doc "Its parameters (spec/13 §6.3)."
  @impl Macaw.Frame.Catalog
  @spec parameters() :: [{String.t(), map()}]
  def parameters do
    [
      param("radius", :number, 4, "a point's radius, or the least when size is bound"),
      param("max_radius", :number, 20, "the greatest radius when size is bound"),
      param("opacity", :number, 0.8, "a point's opacity"),
      param("show_labels", :boolean, false, "each point's label to its right")
    ]
  end

  @doc "Its slot: `points`, a longitude and a latitude, and optional category, size, label and identity."
  @impl Macaw.Frame.Catalog
  @spec slots() :: %{String.t() => map()}
  def slots do
    %{
      "points" => %{
        requires: %{
          "longitude" => role(:number),
          "latitude" => role(:number),
          "category" => role([:category, :text], optional: true),
          "size" => role(:number, optional: true),
          "label" => role(:text, optional: true),
          "id" => role([:category, :text], identity: true, optional: true)
        },
        doc: "one row per point"
      }
    }
  end

  @doc "The fragment: a projection step and a circle layer, with their scales and legend."
  @impl Macaw.Frame.Catalog
  @spec fragment() :: map()
  def fragment do
    data = %{
      slot: "points",
      steps: [%{"op" => "projection", "fields" => ["longitude", "latitude"]}]
    }

    %{
      vars: vars(parameters()),
      slots: slot_nodes(slots()),
      interaction: %{pick: true},
      styles: %{
        "points.point" => %{stroke: {:color, "background"}, opacity: var("opacity")},
        "points.label" => %{font: %{size: 10}, fill: {:color, "text"}}
      },
      frames: %{
        "main" => %{
          scales: %{
            "points.color" => %{kind: :ordinal},
            "size" => %{
              kind: :sqrt,
              domain: [0, :auto],
              range: [var("radius"), var("max_radius")]
            }
          },
          legend: %{scale: "points.color", position: :bottom_left, inside: true, min_entries: 2}
        }
      },
      layers: [
        %{
          id: "points.marks",
          kind: "circle",
          data: data,
          channels: %{"x" => "x", "y" => "y", "series" => "category", "value" => "size"},
          scales: %{"color" => "points.color"},
          options: %{radius: var("radius")},
          style: "points.point",
          tooltip: %{fields: []}
        },
        %{
          id: "points.labels",
          kind: "text",
          data: data,
          channels: %{"x" => "x", "y" => "y"},
          label: %{text: "\#{field(label)}", anchor: :right, dx: 6, fit: :none},
          style: "points.label",
          show: var("show_labels")
        }
      ]
    }
  end

  @doc "Its fixture (spec/14 §1): a map fitted to European cities, sized by population."
  @impl Macaw.Frame.Catalog
  @spec fixtures() :: [map()]
  def fixtures do
    [
      fixture("maps.points",
        site: %{
          "ref" => "maps.map",
          "bind" => %{"title" => "European cities", "fit" => "points"},
          "stack" => [%{"ref" => "maps.points", "bind" => %{"show_labels" => true}}]
        },
        slots: %{"points" => cities()},
        bindings: %{"points" => Map.put(city_bindings(), "size", "population")}
      )
    ]
  end

  @cities [
    {"London", "UK", -0.13, 51.51, 8.9},
    {"Paris", "FR", 2.35, 48.86, 2.1},
    {"Lyon", "FR", 4.84, 45.76, 0.5},
    {"Berlin", "DE", 13.4, 52.52, 3.6},
    {"Munich", "DE", 11.58, 48.14, 1.5},
    {"Madrid", "ES", -3.7, 40.42, 3.3},
    {"Barcelona", "ES", 2.17, 41.39, 1.6},
    {"Rome", "IT", 12.5, 41.9, 2.8},
    {"Milan", "IT", 9.19, 45.46, 1.4},
    {"Edinburgh", "UK", -3.19, 55.95, 0.5}
  ]

  @doc false
  # The cities fixture: `{schema fields, rows}` of a `points` slot.
  def cities do
    rows =
      for {name, country, lon, lat, pop} <- @cities,
          do: %{
            "city" => name,
            "country" => country,
            "lon" => lon,
            "lat" => lat,
            "population" => pop
          }

    {%{
       "city" => %{type: :text, identity: true},
       "country" => %{type: :category},
       "lon" => %{type: :number},
       "lat" => %{type: :number},
       "population" => %{type: :number}
     }, rows}
  end

  @doc false
  def city_bindings,
    do: %{
      "longitude" => "lon",
      "latitude" => "lat",
      "category" => "country",
      "label" => "city",
      "id" => "city"
    }
end
