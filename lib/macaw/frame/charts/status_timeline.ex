defmodule Macaw.Frame.Charts.StatusTimeline do
  @moduledoc """
  `charts.status_timeline` (spec/13 §4.13): a stretch per row at its entity, colored by
  its state's declared role, a legend listing every declared state by name, and a brush
  on `x` writing the window. Its `state` field must declare its `values` and `status`, so
  its legend and colors come from the source's meaning: one that does not is `{:requires,
  "state", :values}` at the binding. Copied from the gallery's board demo status design
  (`Examples.BoardDemo`, `examples/lib/examples/board_demo/status.ex`).

      iex> Macaw.Frame.Charts.StatusTimeline.id()
      "charts.status_timeline"
  """

  use Macaw.Frame.Catalog.Build,
    id: "charts.status_timeline",
    doc: "A status timeline: each entity's states over time, colored by what each state means."

  alias Macaw.Frame.Fact

  @doc "Its parameters (spec/13 §3, §4.13)."
  @impl Macaw.Frame.Catalog
  @spec parameters() :: [{String.t(), map()}]
  def parameters do
    conventions("Timeline", %{top: 8, right: 16, bottom: 26, left: 40}, [
      param("band_height", :number, 14, "a stretch's height"),
      param("brush", :boolean, true, "brush x into the window"),
      param("legend_title", :text, "State", "the legend's title")
    ])
  end

  @doc "Its slot: `data`, an `entity`, a stretch `from` and `to`, and its `state`."
  @impl Macaw.Frame.Catalog
  @spec slots() :: %{String.t() => map()}
  def slots do
    %{
      "data" => %{
        requires: %{
          "entity" => role([:category, :text]),
          "from" => role(:time),
          "to" => role(:time, window: true),
          "state" => role(:category)
        },
        doc: "one row per stretch an entity spent in one state"
      }
    }
  end

  @doc "The fragment: a band layer per stretch, colored by the state's declared role."
  @impl Macaw.Frame.Catalog
  @spec fragment() :: map()
  def fragment do
    nodes =
      Map.update!(slot_nodes(slots()), "data", fn node ->
        Map.update(
          node,
          :requires,
          %{"state" => [:values, :status]},
          &Map.put(&1, "state", [:values, :status])
        )
      end)

    %{
      meta: meta(),
      vars: vars(parameters()),
      slots: nodes,
      styles: %{"status.stretch" => %{fill: %{color: {:field, "state"}}, stroke: :none}},
      interaction: %{brush: choose("brush", %{true => :x, :else => nil})},
      frames: %{
        "main" => %{
          kind: "cartesian",
          margin: var("margin"),
          scales: %{
            "x" => %{kind: :time},
            "y" => %{kind: :band, padding: 0.25},
            "color" => %{
              kind: :ordinal,
              domain: %Fact{slot: "data", field: "state", key: :values},
              range: %Fact{slot: "data", field: "state", key: :status}
            }
          },
          axes: [%{scale: "x", side: :bottom}, %{scale: "y", side: :left}],
          legend:
            legend("color", :top, %{
              title: var("legend_title"),
              values: %Fact{slot: "data", field: "state", key: :values}
            })
        }
      },
      layers: [
        %{
          kind: "band",
          data: "data",
          channels: %{"x0" => "from", "x1" => "to", "y" => "entity"},
          options: %{height: var("band_height")},
          style: "status.stretch",
          tooltip: %{fields: ["entity", "state"]}
        }
      ],
      labels: [title_label()]
    }
  end

  @doc "Its fixtures (spec/14 §1): three services' states over an hour."
  @impl Macaw.Frame.Catalog
  @spec fixtures() :: [map()]
  def fixtures do
    rows =
      for {service, s} <- Enum.with_index(["api", "db", "queue"]),
          i <- 0..11 do
        state =
          cond do
            rem(i + 3 * s, 7) == 3 -> "degraded"
            rem(i + 5 * s, 11) == 6 -> "down"
            true -> "ok"
          end

        %{
          "service" => service,
          "since" => DateTime.add(t0(), i * 300),
          "until" => DateTime.add(t0(), (i + 1) * 300),
          "state" => state
        }
      end

    schema = %{
      "service" => %{type: :category, label: "Service", identity: true},
      "since" => %{type: :time},
      "until" => %{type: :time, window: true},
      "state" => %{
        type: :category,
        label: "State",
        values: [
          %{value: "ok", name: "OK"},
          %{value: "degraded", name: "Degraded"},
          %{value: "down", name: "Down"}
        ],
        status: %{"ok" => :good, "degraded" => :warning, "down" => :bad}
      }
    }

    [
      fixture("charts.status_timeline",
        bind: %{"title" => "Service status"},
        slots: %{"data" => {schema, rows}},
        bindings: %{
          "data" => %{
            "entity" => "service",
            "from" => "since",
            "to" => "until",
            "state" => "state"
          }
        }
      )
    ]
  end
end
