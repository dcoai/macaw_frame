defmodule Macaw.Frame.Maps.Choropleth do
  @moduledoc """
  `maps.choropleth` (spec/13 §7.2), a second-cut map layer: each region's GeoJSON
  `geometry` projected (`projection(field: geometry)`) into a `path` filled by its `value`
  through `choropleth.color`, a `sequential` scale, or a `threshold` scale over
  `thresholds`, along the theme's sequential ramp turned by `polarity`, with its legend.

  **One slot, joined before the frame** (decision, macaw_frame#89): the contract's
  regions are joined to their values by identity "by a derived source or the `join` the
  page binds", so the frame reads one `regions` slot whose rows hold the region's `id`,
  its `geometry` and its joined `value`; a frame joins no two slots (a join is macaw_data's
  derived source, spec/13 §7.2). New in the second cut.

      iex> Macaw.Frame.Maps.Choropleth.id()
      "maps.choropleth"
  """

  use Macaw.Frame.Catalog.Build,
    id: "maps.choropleth",
    kind: :layers,
    doc: "A choropleth: each region filled by its value through a sequential or threshold scale."

  @doc "Its parameters (spec/13 §7.2)."
  @impl Macaw.Frame.Catalog
  @spec parameters() :: [{String.t(), map()}]
  def parameters do
    [
      param(
        "scheme",
        {:enum, ["sequential", "threshold"]},
        "sequential",
        "a continuous ramp, or one color per band between thresholds"
      ),
      param("thresholds", {:list, :number}, [], "the threshold scale's bounds"),
      param(
        "polarity",
        {:enum, ["lower_is_better", "higher_is_better", "neutral"]},
        "lower_is_better",
        "which way the ramp runs: its darkest at the greatest, the least, or both ends"
      ),
      param("opacity", :number, 0.85, "a region's opacity"),
      param("legend_title", :text, "", "the legend's title")
    ]
  end

  @doc "Its slot: `regions`, an identity, a GeoJSON geometry and the region's joined value."
  @impl Macaw.Frame.Catalog
  @spec slots() :: %{String.t() => map()}
  def slots do
    %{
      "regions" => %{
        requires: %{
          "id" => role([:category, :text], identity: true),
          # A GeoJSON geometry has no macaw_data type: the role is read by the projection
          # step alone, so it holds any type a column may (spec/05 §1.2).
          "geometry" => role([:time, :number, :category, :text, :color, :point]),
          "value" => role(:number)
        },
        doc: "one row per region, its value joined to it by identity"
      }
    }
  end

  @doc "The fragment: projection of each geometry under one path layer and its color scale."
  @impl Macaw.Frame.Catalog
  @spec fragment() :: map()
  def fragment do
    %{
      vars: vars(parameters()),
      slots: slot_nodes(slots()),
      interaction: %{pick: true},
      styles: %{
        "choropleth.region" => %{
          fill: %{color: {:field, "value"}},
          stroke: %{color: {:color, "background"}, width: 0.8},
          opacity: var("opacity")
        }
      },
      frames: %{
        "main" => %{
          scales: %{
            "choropleth.color" =>
              choose("scheme", %{
                "threshold" => %{
                  kind: :threshold,
                  domain: var("thresholds"),
                  range: {:ramp, "sequential"},
                  polarity: var("polarity")
                },
                :else => %{
                  kind: :sequential,
                  domain: [0, :auto],
                  range: {:ramp, "sequential"},
                  polarity: var("polarity")
                }
              })
          },
          legend: %{
            scale: "choropleth.color",
            position: :bottom_left,
            inside: true,
            title: var("legend_title")
          }
        }
      },
      layers: [
        %{
          id: "choropleth.regions",
          kind: "path",
          data: %{slot: "regions", steps: [%{"op" => "projection", "field" => "geometry"}]},
          channels: %{"path" => "path"},
          scales: %{"color" => "choropleth.color"},
          style: "choropleth.region",
          tooltip: %{fields: []}
        }
      ]
    }
  end

  @doc "Its fixture (spec/14 §1): six boxes of western Europe by a value, over the cities."
  @impl Macaw.Frame.Catalog
  @spec fixtures() :: [map()]
  def fixtures do
    [
      fixture("maps.choropleth",
        site: %{
          "ref" => "maps.map",
          "bind" => %{"title" => "Adoption by region", "fit" => "points"},
          # The points first: a frame has one legend, and the choropleth's is the one drawn.
          "stack" => [
            %{"ref" => "maps.points", "bind" => %{"radius" => 3}},
            %{
              "ref" => "maps.choropleth",
              "bind" => %{
                "scheme" => "threshold",
                "thresholds" => [20, 40, 60],
                "legend_title" => "Adoption (%)"
              }
            }
          ]
        },
        slots: %{"regions" => regions(), "points" => Macaw.Frame.Maps.Points.cities()},
        bindings: %{
          "regions" => %{"id" => "code", "geometry" => "shape", "value" => "adoption"},
          "points" => Macaw.Frame.Maps.Points.city_bindings()
        }
      )
    ]
  end

  @regions [
    {"UK", {-6, 50}, {2, 56}, 64},
    {"FR-N", {-2, 46}, {6, 50}, 48},
    {"FR-S", {-1, 42.5}, {7, 46}, 35},
    {"ES", {-8, 37}, {3, 42.5}, 22},
    {"DE", {6, 47}, {15, 54}, 57},
    {"IT", {7, 38}, {16, 47}, 14}
  ]

  @doc false
  # The regions fixture: `{schema fields, rows}`, each region a GeoJSON polygon box.
  def regions do
    rows =
      for {code, {w, s}, {e, n}, value} <- @regions do
        %{
          "code" => code,
          "shape" => %{
            "type" => "Polygon",
            "coordinates" => [[[w, s], [w, n], [e, n], [e, s], [w, s]]]
          },
          "adoption" => value
        }
      end

    {%{
       "code" => %{type: :category, identity: true},
       "adoption" => %{type: :number}
     }, rows}
  end
end
