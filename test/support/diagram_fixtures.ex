defmodule Macaw.Frame.Test.DiagramFixtures do
  @moduledoc """
  The second cut's diagram kinds' fixture sets (spec/04 §3, §5.2): one fixture per
  distinct shape of a kind's declarations and per layout it draws from, each with its SVG
  goldens under `test/support/golden/layers/<kind>/`. A fixture's rows are a diagram
  step's answer (`layered`, `swimlanes`, `sequence`, `gantt`, `radial`) over a small
  diagram, never placed here.
  """

  alias Macaw.Data.{Operations, Table}

  @size {320, 220}
  @layout %{kind: "layout"}

  @doc "The flowchart's nodes: every shape, a multi-line label and a group each."
  @spec nodes() :: [map()]
  def nodes do
    [
      %{"id" => "a", "label" => "Start", "shape" => "stadium", "group" => "ops"},
      %{"id" => "b", "label" => "Ready?", "shape" => "diamond", "group" => "ops"},
      %{"id" => "c", "label" => "Order\n+id: int\n+total()", "shape" => "rect", "group" => "dev"},
      %{"id" => "d", "label" => "Store", "shape" => "cylinder", "group" => "dev"},
      %{"id" => "e", "label" => "Done", "shape" => "circle", "group" => "ops"}
    ]
  end

  @doc "The flowchart's edges: every line, markers at both ends and labels."
  @spec edges() :: [map()]
  def edges do
    [
      %{
        "source" => "a",
        "target" => "b",
        "label" => nil,
        "head" => "arrow",
        "tail" => nil,
        "line" => "solid"
      },
      %{
        "source" => "b",
        "target" => "c",
        "label" => "yes",
        "head" => "open",
        "tail" => "circle",
        "line" => "dashed"
      },
      %{
        "source" => "b",
        "target" => "e",
        "label" => "no",
        "head" => "arrow",
        "tail" => nil,
        "line" => "thick"
      },
      %{
        "source" => "c",
        "target" => "d",
        "label" => nil,
        "head" => "zero_or_many",
        "tail" => "one",
        "line" => "dotted"
      },
      %{
        "source" => "d",
        "target" => "e",
        "label" => nil,
        "head" => "diamond",
        "tail" => "cross",
        "line" => nil
      }
    ]
  end

  @doc "A sequence's events: calls, a reply, an async message, notes and activations."
  @spec events() :: [map()]
  def events do
    [
      %{
        "from" => "client",
        "to" => "api",
        "label" => "GET /orders",
        "kind" => "sync",
        "activate" => "target",
        "deactivate" => nil
      },
      %{
        "from" => "api",
        "to" => "db",
        "label" => "select",
        "kind" => "sync",
        "activate" => nil,
        "deactivate" => nil
      },
      %{
        "from" => "db",
        "to" => "api",
        "label" => "rows",
        "kind" => "reply",
        "activate" => nil,
        "deactivate" => nil
      },
      %{
        "from" => "api",
        "to" => nil,
        "label" => "cache it",
        "kind" => "note_right",
        "activate" => nil,
        "deactivate" => nil
      },
      %{
        "from" => "api",
        "to" => "client",
        "label" => "200",
        "kind" => "reply",
        "activate" => nil,
        "deactivate" => "source"
      },
      %{
        "from" => "client",
        "to" => "db",
        "label" => "audit",
        "kind" => "async",
        "activate" => nil,
        "deactivate" => nil
      },
      %{
        "from" => "client",
        "to" => "db",
        "label" => "the end",
        "kind" => "note",
        "activate" => nil,
        "deactivate" => nil
      }
    ]
  end

  @doc "A Gantt chart's tasks over two sections, with dependencies and a milestone."
  @spec tasks() :: [map()]
  def tasks do
    [
      %{
        "id" => "a1",
        "label" => "Design",
        "section" => "Plan",
        "from" => ~D[2026-01-05],
        "to" => nil,
        "duration" => "4d",
        "after" => nil,
        "state" => "done"
      },
      %{
        "id" => "a2",
        "label" => "Review",
        "section" => "Plan",
        "from" => nil,
        "to" => nil,
        "duration" => "2d",
        "after" => "a1",
        "state" => nil
      },
      %{
        "id" => "b1",
        "label" => "Build the service",
        "section" => "Build",
        "from" => nil,
        "to" => ~D[2026-01-20],
        "duration" => nil,
        "after" => "a2",
        "state" => "active"
      },
      %{
        "id" => "m1",
        "label" => "Ship",
        "section" => "Build",
        "from" => nil,
        "to" => nil,
        "duration" => nil,
        "after" => "b1",
        "state" => "milestone"
      }
    ]
  end

  @doc "A hierarchy for the radial tree."
  @spec tree() :: [map()]
  def tree do
    [
      %{"id" => "root", "parent" => nil, "label" => "Plan"},
      %{"id" => "a", "parent" => "root", "label" => "Goals"},
      %{"id" => "b", "parent" => "root", "label" => "Risks"},
      %{"id" => "c", "parent" => "root", "label" => "People"},
      %{"id" => "a1", "parent" => "a", "label" => "Ship"},
      %{"id" => "a2", "parent" => "a", "label" => "Learn"},
      %{"id" => "b1", "parent" => "b", "label" => "Time"}
    ]
  end

  @doc "A diagram step run over rows, with a slot's table among the context's sources."
  @spec laid([map()], [map()], map()) :: Table.t()
  def laid(steps, rows, sources \\ %{}) do
    {:ok, registry} = Operations.registry([Macaw.Frame.Package])
    {w, h} = @size

    sources =
      Map.new(sources, fn {name, source} -> {name, source |> Table.from() |> elem(1)} end)

    context = %{frame: %{width: w, height: h, center: [w / 2, h / 2]}, sources: sources}
    {:ok, table} = Operations.apply(registry, steps, rows, context)
    table
  end

  defp fixture(name, layer, rows, model \\ @layout),
    do: %{name: name, layer: layer, model: model, rows: rows, schema: nil, size: @size}

  @node ~w(x y width height label)
  @edge %{
    "path" => "path",
    "label" => "label",
    "head" => "head",
    "tail" => "tail",
    "line" => "line"
  }

  defp channels(names), do: Map.new(names, &{&1, &1})

  @doc "A diagram kind's fixture set, by its name."
  @spec of(String.t()) :: [map()]
  def of("node") do
    flow =
      laid([%{"op" => "layered", "edges" => "edges", "direction" => "lr"}], nodes(), %{
        "edges" => edges()
      })

    shapes =
      for {shape, i} <-
            Enum.with_index(
              ~w(rect round stadium circle diamond hexagon parallelogram cylinder actor note)
            ) do
        %{
          "x" => 40 + rem(i, 5) * 60,
          "y" => 50 + div(i, 5) * 100,
          "width" => 52,
          "height" => if(shape == "actor", do: 70, else: 40),
          "label" => if(i == 9, do: "a long note that wraps", else: shape),
          "shape" => shape,
          "s" => if(rem(i, 2) == 0, do: "even", else: "odd")
        }
      end ++
        [
          %{
            "x" => nil,
            "y" => 10,
            "width" => 10,
            "height" => 10,
            "label" => "gone",
            "shape" => "rect",
            "s" => "odd"
          }
        ]

    [
      fixture("flowchart", %{kind: "node", channels: channels(@node ++ ["shape"])}, flow),
      fixture(
        "shapes",
        %{
          kind: "node",
          channels: Map.put(channels(@node ++ ["shape"]), "series", "s"),
          style: %{font: %{size: 10}}
        },
        shapes
      ),
      fixture(
        "gantt bars",
        %{
          kind: "node",
          channels: channels(@node),
          options: %{"shape" => "round", "padding" => 4}
        },
        laid([%{"op" => "gantt"}], tasks())
      ),
      fixture(
        "radial",
        %{kind: "node", channels: channels(@node), options: %{"shape" => "circle"}},
        laid([%{"op" => "radial"}], tree())
      )
    ]
  end

  def of("edge") do
    [
      fixture(
        "flowchart",
        %{kind: "edge", channels: @edge},
        laid(
          [%{"op" => "layered", "nodes" => "nodes", "output" => "edges", "direction" => "lr"}],
          edges(),
          %{
            "nodes" => nodes()
          }
        )
      ),
      fixture(
        "orthogonal series",
        %{kind: "edge", channels: Map.put(Map.take(@edge, ~w(path label)), "series", "line")},
        laid(
          [%{"op" => "swimlanes", "nodes" => "nodes", "output" => "edges"}],
          edges(),
          %{"nodes" => nodes()}
        )
      ),
      fixture(
        "messages",
        %{kind: "edge", channels: Map.take(@edge, ~w(path label head line))},
        laid([%{"op" => "sequence"}], events())
      ),
      fixture(
        "dependencies",
        %{kind: "edge", channels: %{"path" => "path"}},
        laid([%{"op" => "gantt", "output" => "dependencies"}], tasks())
      ),
      fixture(
        "radial links",
        %{kind: "edge", channels: %{"path" => "path"}, style: %{stroke: %{width: 2}}},
        laid([%{"op" => "radial", "output" => "links"}], tree())
      )
    ]
  end

  def of("lane") do
    [
      fixture(
        "swimlanes",
        %{kind: "lane", channels: channels(~w(y0 y1 label)), options: %{"header" => 40}},
        laid([%{"op" => "swimlanes", "nodes" => "nodes", "output" => "lanes"}], edges(), %{
          "nodes" => nodes()
        })
      ),
      fixture(
        "participants",
        %{kind: "lane", channels: channels(~w(y0 y1 x0 x1 label)), options: %{"header" => 32}},
        laid([%{"op" => "sequence", "output" => "participants"}], events())
      ),
      fixture(
        "sections",
        %{kind: "lane", channels: Map.put(channels(~w(y0 y1 label)), "series", "label")},
        laid([%{"op" => "gantt", "output" => "sections"}], tasks())
      )
    ]
  end

  def of("grid") do
    numbers =
      for {id, from, to} <- [{"a", 0, 30}, {"b", 20, 55}, {"c", 50, 90}],
          do: %{"id" => id, "label" => id, "from" => from, "to" => to}

    [
      fixture(
        "days",
        %{kind: "grid", channels: channels(~w(x0 x1 label))},
        laid([%{"op" => "gantt", "output" => "grid"}], tasks())
      ),
      fixture(
        "numbers",
        %{kind: "grid", channels: channels(~w(x0 x1)), style: %{stroke: %{width: 2}}},
        laid([%{"op" => "gantt", "output" => "grid"}], numbers)
      )
    ]
  end

  @doc "Every diagram kind's name."
  @spec kinds() :: [String.t()]
  def kinds, do: ~w(node edge lane grid)

  @doc false
  @spec table(map()) :: Table.t()
  def table(%{rows: %Table{} = table}), do: table
  def table(%{rows: rows}), do: rows |> Table.from() |> elem(1)
end
