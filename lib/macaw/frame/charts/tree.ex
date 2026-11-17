defmodule Macaw.Frame.Charts.Tree do
  @moduledoc """
  `charts.tree` (spec/13 §5.1): a tree or a cluster (a dendrogram) laid out in either
  orientation, its links curved, elbowed or straight, internal nodes filled, leaves
  labeled outward. Copied from visualize's `Visualize.Chart.Presets.tree_diagram/1` and
  `Visualize.Components.Tree`, and the gallery's `Examples.Charts.ClusterDendrogram`
  (`examples/lib/examples/charts/cluster_dendrogram.ex`): a layout frame whose layers lay
  out the `nodes` slot by the `tree` or `cluster` step.

      iex> Macaw.Frame.Charts.Tree.id()
      "charts.tree"
  """

  use Macaw.Frame.Catalog.Build,
    id: "charts.tree",
    doc: "A tree diagram or a dendrogram: a hierarchy's nodes and the links between them."

  @doc "Its parameters (spec/13 §3, §5.1)."
  @impl Macaw.Frame.Catalog
  @spec parameters() :: [{String.t(), map()}]
  def parameters do
    conventions("Tree diagram", %{top: 20, right: 120, bottom: 20, left: 120}, [
      param(
        "orientation",
        {:enum, ["horizontal", "vertical"]},
        "horizontal",
        "the depth's direction"
      ),
      param("layout", {:enum, ["tree", "cluster"]}, "tree", "tree, or cluster for a dendrogram"),
      param("link", {:enum, ["curve", "elbow", "line"]}, "curve", "the links' shape"),
      param("node_radius", :number, 6, "a node's radius")
    ])
  end

  @doc "A hierarchy's slot (spec/13 §5): `nodes`, `id`, `parent`, `label` and `value`."
  @spec hierarchy() :: %{String.t() => map()}
  def hierarchy do
    %{
      "nodes" => %{
        requires: %{
          "id" => role([:category, :text, :number], identity: true),
          "parent" => role([:category, :text, :number], optional: true),
          "label" => role(:text, optional: true),
          "value" => role(:number, optional: true)
        },
        doc: "one row per node, the root's parent empty"
      }
    }
  end

  @doc "Its slot: a hierarchy's `nodes` (spec/13 §5)."
  @impl Macaw.Frame.Catalog
  @spec slots() :: %{String.t() => map()}
  def slots, do: hierarchy()

  @doc "The fragment: links and nodes laid out by the tree or cluster step."
  @impl Macaw.Frame.Catalog
  @spec fragment() :: map()
  def fragment do
    step = fn output ->
      %{
        "op" => var("layout"),
        "id" => "id",
        "by" => "parent",
        "orientation" => var("orientation"),
        "link" => var("link"),
        "output" => output
      }
    end

    nodes = fn test ->
      %{
        slot: "nodes",
        steps: [
          step.("nodes"),
          %{"op" => "filter", "field" => "height", "test" => test, "value" => 0}
        ]
      }
    end

    channels = %{
      "x" => choose("orientation", %{"horizontal" => "y", :else => "x"}),
      "y" => choose("orientation", %{"horizontal" => "x", :else => "y"})
    }

    label = fn leaf? ->
      %{
        text: "\#{field(label)}",
        anchor:
          choose("orientation", %{
            "horizontal" => if(leaf?, do: :right, else: :left),
            :else => if(leaf?, do: :end, else: :start)
          }),
        dx: choose("orientation", %{"horizontal" => if(leaf?, do: 8, else: -8), :else => 0}),
        dy: choose("orientation", %{"horizontal" => 0, :else => if(leaf?, do: 14, else: -10)}),
        style: "tree.label"
      }
    end

    %{
      meta: meta(),
      vars: vars(parameters()),
      slots: slot_nodes(slots()),
      styles: %{
        "tree.link" => %{fill: :none, stroke: %{color: {:color, "axis"}, width: 1.5}},
        "tree.node" => %{fill: {:color, "background"}, stroke: %{color: {:series, 1}, width: 2}},
        "tree.internal" => %{fill: {:series, 1}, stroke: %{color: {:series, 1}, width: 2}},
        "tree.label" => %{fill: {:color, "text"}}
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
          data: %{slot: "nodes", steps: [step.("links")]},
          channels: %{"path" => "path"},
          style: "tree.link"
        },
        %{
          kind: "circle",
          data: nodes.("gt"),
          channels: channels,
          options: %{radius: var("node_radius")},
          style: "tree.internal",
          label: label.(false)
        },
        %{
          kind: "circle",
          data: nodes.("eq"),
          channels: channels,
          options: %{radius: var("node_radius")},
          style: "tree.node",
          label: label.(true)
        }
      ],
      labels: [title_label()]
    }
  end

  @doc "Its fixtures (spec/14 §1): a small service hierarchy."
  @impl Macaw.Frame.Catalog
  @spec fixtures() :: [map()]
  def fixtures do
    [
      fixture("charts.tree",
        bind: %{"title" => "Services"},
        slots: %{"nodes" => {schema(), rows()}},
        bindings: %{
          "nodes" => %{"id" => "key", "parent" => "up", "label" => "name", "value" => "size"}
        }
      )
    ]
  end

  @doc false
  # The hierarchy every hierarchy fixture draws: a platform's services and their parts.
  def rows do
    tree = [
      {"platform", nil, "Platform", nil},
      {"api", "platform", "API", nil},
      {"web", "platform", "Web", nil},
      {"data", "platform", "Data", nil},
      {"auth", "api", "Auth", 40},
      {"billing", "api", "Billing", 25},
      {"search", "api", "Search", 30},
      {"ui", "web", "UI", 55},
      {"cdn", "web", "CDN", 20},
      {"db", "data", "Database", 60},
      {"queue", "data", "Queue", 18},
      {"cache", "data", "Cache", 12}
    ]

    for {key, up, name, size} <- tree,
        do: %{"key" => key, "up" => up, "name" => name, "size" => size}
  end

  @doc false
  def schema do
    %{
      "key" => %{type: :category, identity: true},
      "up" => %{type: :category},
      "name" => %{type: :text},
      "size" => %{type: :number}
    }
  end
end
