defmodule Macaw.Frame.Charts.Pack do
  @moduledoc """
  `charts.pack` (spec/13 §5.4): translucent group circles and branch-colored leaves,
  labels hidden where they don't fit. Copied from the gallery's
  `Examples.Charts.CirclePacking` (`examples/lib/examples/charts/circle_packing.ex`).

      iex> Macaw.Frame.Charts.Pack.id()
      "charts.pack"
  """

  use Macaw.Frame.Catalog.Build,
    id: "charts.pack",
    doc: "Circle packing: a hierarchy as nested circles, its leaves sized by value."

  alias Macaw.Frame.Charts.Tree

  @doc "Its parameters (spec/13 §3, §5.4)."
  @impl Macaw.Frame.Catalog
  @spec parameters() :: [{String.t(), map()}]
  def parameters do
    conventions("Circle packing", zero_margin(), [
      param("padding", :number, 3, "the gap between circles")
    ])
  end

  @doc "Its slot: a hierarchy's `nodes` (spec/13 §5)."
  @impl Macaw.Frame.Catalog
  @spec slots() :: %{String.t() => map()}
  def slots, do: Tree.hierarchy()

  @doc "The fragment: group circles and leaf circles of the pack step."
  @impl Macaw.Frame.Catalog
  @spec fragment() :: map()
  def fragment do
    data = fn test ->
      %{
        slot: "nodes",
        steps: [
          %{
            "op" => "pack",
            "id" => "id",
            "by" => "parent",
            "field" => "value",
            "padding" => var("padding")
          },
          %{"op" => "filter", "field" => "height", "test" => test, "value" => 0}
        ]
      }
    end

    channels = %{"x" => "x", "y" => "y", "value" => "r"}

    %{
      meta: meta(),
      vars: vars(parameters()),
      slots: slot_nodes(slots()),
      styles: %{
        "pack.group" => %{
          fill: %{color: {:color, "grid"}, opacity: 0.3},
          stroke: %{color: {:color, "axis"}, width: 1}
        },
        "pack.leaf" => %{
          fill: %{color: {:field, "branch"}},
          stroke: %{color: {:color, "background"}, width: 1}
        },
        "pack.label" => %{fill: {:contrast, :under}}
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
        %{kind: "circle", data: data.("gt"), channels: channels, style: "pack.group"},
        %{
          kind: "circle",
          data: data.("eq"),
          channels: channels,
          style: "pack.leaf",
          label: %{text: "\#{field(label)}", anchor: :middle, fit: :hide, style: "pack.label"}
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
      fixture("charts.pack",
        bind: %{"title" => "Services packed"},
        slots: %{"nodes" => {Tree.schema(), Tree.rows()}},
        bindings: %{
          "nodes" => %{"id" => "key", "parent" => "up", "label" => "name", "value" => "size"}
        }
      )
    ]
  end
end
