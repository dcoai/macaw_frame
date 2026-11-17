defmodule Macaw.Frame.Charts.Partition do
  @moduledoc """
  `charts.partition` (spec/13 §5.3): a sunburst of arcs on the partition's own angles and
  radii, or an icicle of rects, below the root and only positive values, with truncated
  contrast labels. `shape` chooses the frame's model (polar for the sunburst, cartesian
  over the unit square for the icicle) and which of the two layers draws (spec/02 §7.5). Copied from visualize's
  `Visualize.Chart.Presets.sunburst_chart/1`.

      iex> Macaw.Frame.Charts.Partition.id()
      "charts.partition"
  """

  use Macaw.Frame.Catalog.Build,
    id: "charts.partition",
    doc: "A sunburst or an icicle: a hierarchy's nodes as rings or rows sized by value."

  alias Macaw.Frame.Charts.Tree

  @doc "Its parameters (spec/13 §3, §5.3)."
  @impl Macaw.Frame.Catalog
  @spec parameters() :: [{String.t(), map()}]
  def parameters do
    conventions("Sunburst", zero_margin(), [
      param("shape", {:enum, ["sunburst", "icicle"]}, "sunburst", "rings about a center, or rows")
    ])
  end

  @doc "Its slot: a hierarchy's `nodes` (spec/13 §5)."
  @impl Macaw.Frame.Catalog
  @spec slots() :: %{String.t() => map()}
  def slots, do: Tree.hierarchy()

  @doc "The fragment: the partition step's nodes as arcs (sunburst) or rects (icicle)."
  @impl Macaw.Frame.Catalog
  @spec fragment() :: map()
  def fragment do
    # The partition is laid out over [2π, 1] for a sunburst (angles, and depths read
    # through the `r` scale) and over the unit square for an icicle (read through the `x`
    # and `y` scales over the plot, the root at the top), so the step's own size is a value
    # either shape gives.
    data = %{
      slot: "nodes",
      steps: [
        %{
          "op" => "partition",
          "id" => "id",
          "by" => "parent",
          "field" => "value",
          "size" => choose("shape", %{"sunburst" => [2 * :math.pi(), 1], :else => [1, 1]})
        },
        %{"op" => "filter", "field" => "depth", "test" => "gt", "value" => 0},
        %{"op" => "filter", "field" => "value", "test" => "gt", "value" => 0}
      ]
    }

    label = %{text: "\#{field(label)}", anchor: :middle, fit: :truncate, style: "partition.label"}

    %{
      meta: meta(),
      vars: vars(parameters()),
      slots: slot_nodes(slots()),
      styles: %{
        "partition.arc" => %{
          fill: %{color: {:field, "branch"}},
          stroke: %{color: {:color, "background"}, width: 1}
        },
        "partition.label" => %{fill: {:contrast, :under}}
      },
      frames: %{
        "main" => %{
          kind: choose("shape", %{"sunburst" => "polar", :else => "cartesian"}),
          margin: var("margin"),
          scales: %{
            "r" => %{kind: :linear, domain: [0, 1]},
            "x" => %{kind: :linear, domain: [0, 1]},
            "y" => %{kind: :linear, domain: [1, 0]},
            "color" => %{kind: :ordinal, unknown: {:color, "grid"}}
          },
          legend: legend("color", :top, %{show: false})
        }
      },
      layers: [
        %{
          kind: "arc",
          data: data,
          channels: %{"start" => "x0", "end" => "x1", "inner" => "y0", "outer" => "y1"},
          style: "partition.arc",
          label: label,
          show: choose("shape", %{"sunburst" => true, :else => false})
        },
        %{
          kind: "rect",
          data: data,
          channels: %{"x0" => "x0", "y0" => "y0", "x1" => "x1", "y1" => "y1"},
          style: "partition.arc",
          label: label,
          show: choose("shape", %{"icicle" => true, :else => false})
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
      fixture("charts.partition",
        bind: %{"title" => "Services sunburst"},
        slots: %{"nodes" => {Tree.schema(), Tree.rows()}},
        bindings: %{
          "nodes" => %{"id" => "key", "parent" => "up", "label" => "name", "value" => "size"}
        }
      )
    ]
  end
end
