defmodule Macaw.Frame.Charts.Sankey do
  @moduledoc """
  `charts.sankey` (spec/13 §5.5): ribbons colored by their source under the node rects,
  each node labeled outside its rect toward the nearer edge. Copied from the gallery's
  `Examples.Charts.SankeyDiagram` (`examples/lib/examples/charts/sankey_diagram.ex`).
  Nodes are the flows' distinct ids, labeled by id (spec/13 §5: the `nodes` slot is
  optional and this fragment reads `links` alone).

      iex> Macaw.Frame.Charts.Sankey.id()
      "charts.sankey"
  """

  use Macaw.Frame.Catalog.Build,
    id: "charts.sankey",
    doc: "A Sankey diagram: flows between nodes as ribbons as wide as their values."

  @doc "Its parameters (spec/13 §3, §5.5)."
  @impl Macaw.Frame.Catalog
  @spec parameters() :: [{String.t(), map()}]
  def parameters do
    conventions("Sankey diagram", %{top: 25, right: 90, bottom: 25, left: 60}, [
      param("node_padding", :number, 8, "the gap between nodes in a column"),
      param("ribbon_opacity", :number, 0.4, "a ribbon's opacity")
    ])
  end

  @doc "A network's links slot (spec/13 §5): `source`, `target` and `value`."
  @spec links(boolean()) :: %{String.t() => map()}
  def links(value_optional?) do
    %{
      "links" => %{
        requires: %{
          "source" => role([:category, :text]),
          "target" => role([:category, :text]),
          "value" => role(:number, optional: value_optional?)
        },
        doc: "one row per flow"
      }
    }
  end

  @doc "Its slot: `links` (spec/13 §5)."
  @impl Macaw.Frame.Catalog
  @spec slots() :: %{String.t() => map()}
  def slots, do: links(false)

  @doc "The fragment: the sankey step's links as ribbons and nodes as rects."
  @impl Macaw.Frame.Catalog
  @spec fragment() :: map()
  def fragment do
    step = fn output ->
      %{
        "op" => "sankey",
        "fields" => ["source", "target"],
        "field" => "value",
        "padding" => var("node_padding"),
        "output" => output
      }
    end

    nodes = fn test ->
      %{
        slot: "links",
        steps: [
          step.("nodes"),
          %{"op" => "filter", "field" => "height", "test" => test, "value" => 0}
        ]
      }
    end

    rect = %{"x0" => "x0", "y0" => "y0", "x1" => "x1", "y1" => "y1"}

    label = fn anchor ->
      %{
        text: "\#{field(id)}",
        anchor: anchor,
        dx: if(anchor == :x1, do: 6, else: -6),
        style: "sankey.label"
      }
    end

    %{
      meta: meta(),
      vars: vars(parameters()),
      slots: slot_nodes(slots()),
      styles: %{
        "sankey.ribbon" => %{
          fill: %{color: {:field, "source"}, opacity: var("ribbon_opacity")},
          stroke: :none
        },
        "sankey.node" => %{
          fill: %{color: {:field, "id"}},
          stroke: %{color: {:color, "text"}, width: 0.5}
        },
        "sankey.label" => %{fill: {:color, "text"}}
      },
      frames: %{
        "main" => %{
          kind: "layout",
          margin: var("margin"),
          scales: %{"color" => %{kind: :ordinal}},
          legend: legend("color", :top, %{show: false})
        }
      },
      layers: [
        %{
          kind: "path",
          data: %{slot: "links", steps: [step.("links")]},
          channels: %{"path" => "path"},
          style: "sankey.ribbon"
        },
        # A node with flows out is in the diagram's first columns: its label right of it;
        # a sink in the last: its label left of it.
        %{
          kind: "rect",
          data: nodes.("gt"),
          channels: rect,
          style: "sankey.node",
          label: label.(:x1)
        },
        %{
          kind: "rect",
          data: nodes.("eq"),
          channels: rect,
          style: "sankey.node",
          label: label.(:x0)
        }
      ],
      labels: [title_label()]
    }
  end

  @doc "Its fixtures (spec/14 §1): an energy budget's flows."
  @impl Macaw.Frame.Catalog
  @spec fixtures() :: [map()]
  def fixtures do
    flows = [
      {"Solar", "Grid", 30},
      {"Wind", "Grid", 45},
      {"Gas", "Grid", 60},
      {"Gas", "Industry", 25},
      {"Grid", "Homes", 55},
      {"Grid", "Industry", 50},
      {"Grid", "Losses", 30}
    ]

    rows = for {from, to, v} <- flows, do: %{"from" => from, "to" => to, "twh" => v}

    [
      fixture("charts.sankey",
        bind: %{"title" => "Energy flows"},
        slots: %{
          "links" =>
            {%{
               "from" => %{type: :category},
               "to" => %{type: :category},
               "twh" => %{type: :number}
             }, rows}
        },
        bindings: %{"links" => %{"source" => "from", "target" => "to", "value" => "twh"}}
      )
    ]
  end
end
