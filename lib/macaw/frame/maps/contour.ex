defmodule Macaw.Frame.Maps.Contour do
  @moduledoc """
  `maps.contour` (spec/13 §6.6), a map layer: the `contour` step's rings over a grid of
  values spanning `bounds` (`[west, south, east, north]`), answered as geometries in
  degrees and projected through the map's projection (`projection(field: "geometry")`),
  each filled by its threshold through `contour.color`, a `sequential` scale, with its
  titled legend outside the map's right. Copied from the gallery's contour plot
  (`examples/lib/examples/charts/contour_plot.ex`).

      iex> Macaw.Frame.Maps.Contour.id()
      "maps.contour"
  """

  use Macaw.Frame.Catalog.Build,
    id: "maps.contour",
    kind: :layers,
    doc: "Contour bands of a grid of values laid over a map's bounds."

  @doc "Its parameters (spec/13 §6.6)."
  @impl Macaw.Frame.Catalog
  @spec parameters() :: [{String.t(), map()}]
  def parameters do
    [
      param("columns", :integer, :required, "the grid's columns"),
      param("rows", :integer, :required, "the grid's rows"),
      param(
        "bounds",
        {:list, :number},
        :required,
        "[west, south, east, north] the grid spans, degrees"
      ),
      param("thresholds", :integer, 10, "how many levels"),
      param("opacity", :number, 0.7, "a band's opacity"),
      param("legend_title", :text, "", "the legend's title")
    ]
  end

  @doc "Its slot: `grid`, a `value` per cell in row-major order."
  @impl Macaw.Frame.Catalog
  @spec slots() :: %{String.t() => map()}
  def slots do
    %{"grid" => %{requires: %{"value" => role(:number)}, doc: "the grid's values, row-major"}}
  end

  @doc "The fragment: contour, then projection, under one path layer."
  @impl Macaw.Frame.Catalog
  @spec fragment() :: map()
  def fragment do
    %{
      vars: vars(parameters()),
      slots: slot_nodes(slots()),
      styles: %{
        "contour.band" => %{
          fill: %{color: {:field, "value"}},
          stroke: %{color: {:color, "background"}, width: 0.3},
          opacity: var("opacity")
        }
      },
      frames: %{
        "main" => %{
          scales: %{"contour.color" => %{kind: :sequential, domain: [0, :auto]}},
          legend: %{
            scale: "contour.color",
            position: :right,
            inside: false,
            title: var("legend_title")
          }
        }
      },
      layers: [
        %{
          id: "contour.bands",
          kind: "path",
          data: %{
            slot: "grid",
            steps: [
              %{
                "op" => "contour",
                "field" => "value",
                "size" => [var("columns"), var("rows")],
                "thresholds" => var("thresholds"),
                "bounds" => var("bounds")
              },
              %{"op" => "projection", "field" => "geometry"}
            ]
          },
          channels: %{"path" => "path"},
          scales: %{"color" => "contour.color"},
          style: "contour.band"
        }
      ]
    }
  end

  @doc "Its fixture (spec/14 §1): two hills of a 24 × 16 grid over central Europe, the cities over it."
  @impl Macaw.Frame.Catalog
  @spec fixtures() :: [map()]
  def fixtures do
    {columns, rows} = {24, 16}

    values =
      for j <- 0..(rows - 1), i <- 0..(columns - 1) do
        a = :math.exp(-((i - 7) ** 2 + (j - 6) ** 2) / 30)
        b = 0.7 * :math.exp(-((i - 17) ** 2 + (j - 10) ** 2) / 20)
        %{"z" => Float.round(a + b, 4)}
      end

    [
      fixture("maps.contour",
        site: %{
          "ref" => "maps.map",
          "bind" => %{
            "title" => "Heights",
            "projection" => "equirectangular",
            "fit" => "points",
            "margin" => %{top: 0, right: 90, bottom: 0, left: 0}
          },
          # The points first: a frame has one legend, and the contour's is the one drawn.
          "stack" => [
            %{"ref" => "maps.points", "bind" => %{"show_labels" => true}},
            %{
              "ref" => "maps.contour",
              "bind" => %{
                "columns" => columns,
                "rows" => rows,
                "bounds" => [0, 42, 24, 54],
                "thresholds" => 8,
                "legend_title" => "Height",
                "opacity" => 0.55
              }
            }
          ]
        },
        slots: %{
          "grid" => {%{"z" => %{type: :number}}, values},
          "points" => Macaw.Frame.Maps.Points.cities()
        },
        bindings: %{
          "grid" => %{"value" => "z"},
          "points" => Macaw.Frame.Maps.Points.city_bindings()
        }
      )
    ]
  end
end
