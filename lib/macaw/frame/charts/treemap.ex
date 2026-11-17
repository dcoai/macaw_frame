defmodule Macaw.Frame.Charts.Treemap do
  @moduledoc """
  `charts.treemap` (spec/13 §5.2): the leaves tiled by value with padding and the tile
  method, each colored by its branch, contrast labels truncated to their cells. Copied
  from visualize's `Visualize.Chart.Presets.treemap_chart/1`.

      iex> Macaw.Frame.Charts.Treemap.id()
      "charts.treemap"
  """

  use Macaw.Frame.Catalog.Build,
    id: "charts.treemap",
    doc: "A treemap: a hierarchy's leaves as rectangles sized by value, colored by branch."

  alias Macaw.Frame.Charts.Tree

  @doc "Its parameters (spec/13 §3, §5.2)."
  @impl Macaw.Frame.Catalog
  @spec parameters() :: [{String.t(), map()}]
  def parameters do
    conventions("Treemap", zero_margin(), [
      param(
        "tile",
        {:enum, ["squarify", "binary", "slice", "dice", "slice_dice"]},
        "squarify",
        "the tiling"
      ),
      param("padding", :number, 2, "the gap between cells")
    ])
  end

  @doc "Its slot: a hierarchy's `nodes` (spec/13 §5)."
  @impl Macaw.Frame.Catalog
  @spec slots() :: %{String.t() => map()}
  def slots, do: Tree.hierarchy()

  @doc "The fragment: a rect per leaf of the treemap step."
  @impl Macaw.Frame.Catalog
  @spec fragment() :: map()
  def fragment do
    %{
      meta: meta(),
      vars: vars(parameters()),
      slots: slot_nodes(slots()),
      styles: %{
        "treemap.cell" => %{
          fill: %{color: {:field, "branch"}},
          stroke: %{color: {:color, "background"}, width: 1}
        },
        "treemap.label" => %{fill: {:contrast, :under}}
      },
      frames: %{
        "main" => %{
          kind: "layout",
          margin: var("margin"),
          scales: %{"color" => %{kind: :ordinal, unknown: {:color, "grid"}}},
          legend: legend("color", :top, %{show: false})
        }
      },
      layers: [
        %{
          kind: "rect",
          data: %{
            slot: "nodes",
            steps: [
              %{
                "op" => "treemap",
                "id" => "id",
                "by" => "parent",
                "field" => "value",
                "padding" => var("padding"),
                "tile" => var("tile")
              },
              %{"op" => "filter", "field" => "height", "test" => "eq", "value" => 0}
            ]
          },
          channels: %{"x0" => "x0", "y0" => "y0", "x1" => "x1", "y1" => "y1"},
          style: "treemap.cell",
          label: %{
            text: "\#{field(label)}",
            anchor: :middle,
            fit: :truncate,
            style: "treemap.label"
          }
        }
      ],
      labels: [title_label()]
    }
  end

  @doc "Its fixtures (spec/14 §1)."
  @impl Macaw.Frame.Catalog
  @spec fixtures() :: [map()]
  def fixtures do
    [
      fixture("charts.treemap",
        bind: %{"title" => "Services by size"},
        slots: %{"nodes" => {Tree.schema(), Tree.rows()}},
        bindings: %{
          "nodes" => %{"id" => "key", "parent" => "up", "label" => "name", "value" => "size"}
        }
      )
    ]
  end
end
