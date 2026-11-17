defmodule Macaw.Frame.Charts.ForceGraph do
  @moduledoc """
  `charts.force_graph` (spec/13 §5.7): one force layout per realization shared by the
  links and the nodes (the step's `prepare/3`), warm across deliveries and cold in a
  printout, links ending at their nodes, contrast labels hidden where they don't fit.
  Copied from the gallery's `Examples.Charts.ForceGraph`
  (`examples/lib/examples/charts/force_graph.ex`). Its nodes are the flows' distinct ids,
  drawn in the first series color: the optional `nodes` slot and its `group`, which would
  color them by group, are not read.

      iex> Macaw.Frame.Charts.ForceGraph.id()
      "charts.force_graph"
  """

  use Macaw.Frame.Catalog.Build,
    id: "charts.force_graph",
    doc: "A network graph: nodes placed by a force simulation, linked by their flows."

  alias Macaw.Frame.Charts.Sankey

  @doc "Its parameters (spec/13 §3, §5.7)."
  @impl Macaw.Frame.Catalog
  @spec parameters() :: [{String.t(), map()}]
  def parameters do
    conventions("Network graph", zero_margin(), [
      param("strength", :number, -400, "the many-body force"),
      param("distance", :number, 60, "a link's length"),
      param("node_radius", :number, 10, "a node's radius"),
      param("alpha", :number, 0.3, "a warm run's reheat"),
      param("ticks", :integer, 3, "a warm run's ticks"),
      param("show_labels", :boolean, true, "label each node")
    ])
  end

  @doc "Its slot: `links`, its value optional (spec/13 §5)."
  @impl Macaw.Frame.Catalog
  @spec slots() :: %{String.t() => map()}
  def slots, do: Sankey.links(true)

  @doc "The fragment: the force step's links and nodes."
  @impl Macaw.Frame.Catalog
  @spec fragment() :: map()
  def fragment do
    step = fn output ->
      %{
        "op" => "force",
        "fields" => ["source", "target"],
        "strength" => var("strength"),
        "distance" => var("distance"),
        "alpha" => var("alpha"),
        "ticks" => var("ticks"),
        "output" => output
      }
    end

    node = %{
      kind: "circle",
      data: %{slot: "links", steps: [step.("nodes")]},
      channels: %{"x" => "x", "y" => "y"},
      options: %{radius: var("node_radius")},
      style: "force.node"
    }

    %{
      meta: meta(),
      vars: vars(parameters()),
      slots: slot_nodes(slots()),
      styles: %{
        "force.link" => %{
          fill: :none,
          stroke: %{color: {:color, "axis"}, opacity: 0.6, width: 1.5}
        },
        "force.node" => %{fill: {:series, 1}, stroke: %{color: {:color, "background"}, width: 2}},
        "force.label" => %{fill: {:contrast, :under}, font: %{size: 10, weight: :bold}}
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
          style: "force.link"
        },
        Map.merge(node, %{
          label: %{text: "\#{field(id)}", anchor: :middle, fit: :hide, style: "force.label"},
          show: var("show_labels")
        }),
        Map.put(node, :show, choose("show_labels", %{true => false, :else => true}))
      ],
      labels: [title_label()]
    }
  end

  @doc "Its fixtures (spec/14 §1): a team's collaborations."
  @impl Macaw.Frame.Catalog
  @spec fixtures() :: [map()]
  def fixtures do
    pairs = [
      {"Ada", "Bo"},
      {"Ada", "Cy"},
      {"Bo", "Cy"},
      {"Cy", "Di"},
      {"Di", "Ed"},
      {"Ed", "Fay"},
      {"Fay", "Di"},
      {"Gus", "Ada"},
      {"Gus", "Fay"}
    ]

    rows = for {a, b} <- pairs, do: %{"from" => a, "to" => b}

    [
      fixture("charts.force_graph",
        bind: %{"title" => "Collaborations"},
        slots: %{"links" => {%{"from" => %{type: :category}, "to" => %{type: :category}}, rows}},
        bindings: %{"links" => %{"source" => "from", "target" => "to"}}
      )
    ]
  end
end
