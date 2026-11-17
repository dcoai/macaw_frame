defmodule Macaw.Frame.Maps.Density do
  @moduledoc """
  `maps.density` (spec/13 §6.5), a map layer: the slot's points projected, then the
  spatial `density_2d` step's rings (weighted by `weight` when it is bound), each filled by
  its level through `density.color`, a `sequential` scale. Copied from the gallery's
  contour and hexbin designs (`examples/lib/examples/charts/contour_plot.ex`).

      iex> Macaw.Frame.Maps.Density.id()
      "maps.density"
  """

  use Macaw.Frame.Catalog.Build,
    id: "maps.density",
    kind: :layers,
    doc: "Density rings of a map's points, each filled by its level."

  @doc "Its parameters (spec/13 §6.5)."
  @impl Macaw.Frame.Catalog
  @spec parameters() :: [{String.t(), map()}]
  def parameters do
    [
      param("bandwidth", :number, 20, "the kernel's bandwidth, pixels"),
      param("thresholds", :integer, 20, "how many levels"),
      param("opacity", :number, 0.6, "a ring's opacity")
    ]
  end

  @doc "Its slot: `points`, a longitude and a latitude, and an optional weight."
  @impl Macaw.Frame.Catalog
  @spec slots() :: %{String.t() => map()}
  def slots, do: Macaw.Frame.Maps.Hexbin.slots()

  @doc "The fragment: projection, then density, under one path layer."
  @impl Macaw.Frame.Catalog
  @spec fragment() :: map()
  def fragment do
    %{
      vars: vars(parameters()),
      slots: slot_nodes(slots()),
      styles: %{
        "density.ring" => %{
          fill: %{color: {:field, "value"}},
          stroke: :none,
          opacity: var("opacity")
        }
      },
      frames: %{
        "main" => %{scales: %{"density.color" => %{kind: :sequential, domain: [0, :auto]}}}
      },
      layers: [
        %{
          id: "density.rings",
          kind: "path",
          data: %{
            slot: "points",
            steps: [
              %{"op" => "projection", "fields" => ["longitude", "latitude"]},
              # The spatial 2-D density step, density_2d (macaw_frame#66).
              %{
                "op" => "density_2d",
                "fields" => ["x", "y"],
                "field" => "weight",
                "bandwidth" => var("bandwidth"),
                "thresholds" => var("thresholds"),
                # A 6-pixel grid: the rings are smoothed, and a map's still render stays
                # within the light budget (spec/12 §5.3).
                "cell" => 6
              }
            ]
          },
          channels: %{"path" => "path"},
          scales: %{"color" => "density.color"},
          style: "density.ring"
        }
      ]
    }
  end

  @doc "Its fixture (spec/14 §1): the sightings' density, weighted."
  @impl Macaw.Frame.Catalog
  @spec fixtures() :: [map()]
  def fixtures do
    {fields, rows} = Macaw.Frame.Maps.Hexbin.sightings()
    rows = Enum.with_index(rows, fn row, i -> Map.put(row, "w", 1 + rem(i, 3)) end)

    [
      fixture("maps.density",
        site: %{
          "ref" => "maps.map",
          "bind" => %{"title" => "Sightings density", "fit" => "points"},
          "stack" => [
            %{"ref" => "maps.density", "bind" => %{"bandwidth" => 14, "thresholds" => 8}}
          ]
        },
        slots: %{"points" => {Map.put(fields, "w", %{type: :number}), rows}},
        bindings: %{"points" => %{"longitude" => "lon", "latitude" => "lat", "weight" => "w"}}
      )
    ]
  end
end
