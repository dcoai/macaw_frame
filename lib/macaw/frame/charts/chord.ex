defmodule Macaw.Frame.Charts.Chord do
  @moduledoc """
  `charts.chord` (spec/13 §5.6): the groups' arcs on a ring and the ribbons ending on its
  inner edge at the groups' angles about one center, groups labeled outward, named a
  chord diagram. Copied from the gallery's `Examples.Charts.ChordDiagram`
  (`examples/lib/examples/charts/chord_diagram.ex`). Its arcs are the chord step's own
  sector paths, so groups and ribbons share the step's one center and radius.

      iex> Macaw.Frame.Charts.Chord.id()
      "charts.chord"
  """

  use Macaw.Frame.Catalog.Build,
    id: "charts.chord",
    doc: "A chord diagram: flows between groups as ribbons inside a ring of arcs."

  alias Macaw.Frame.Charts.Sankey

  @doc "Its parameters (spec/13 §3, §5.6)."
  @impl Macaw.Frame.Catalog
  @spec parameters() :: [{String.t(), map()}]
  def parameters do
    conventions("Chord diagram", %{top: 40, right: 40, bottom: 40, left: 40}, [
      param("pad_angle", :number, 0.05, "the gap between groups, in radians"),
      param("ribbon_opacity", :number, 0.7, "a ribbon's opacity"),
      param("label_dr", :number, 8, "a group label's distance out from the ring")
    ])
  end

  @doc "Its slot: `links` (spec/13 §5)."
  @impl Macaw.Frame.Catalog
  @spec slots() :: %{String.t() => map()}
  def slots, do: Sankey.links(false)

  @doc "The fragment: the chord step's groups and chords as paths."
  @impl Macaw.Frame.Catalog
  @spec fragment() :: map()
  def fragment do
    step = fn output ->
      %{
        "op" => "chord",
        "fields" => ["source", "target"],
        "field" => "value",
        "padding" => var("pad_angle"),
        "output" => output
      }
    end

    %{
      meta: meta(),
      vars: vars(parameters()),
      slots: slot_nodes(slots()),
      styles: %{
        "chord.group" => %{
          fill: %{color: {:field, "id"}},
          stroke: %{color: {:color, "background"}, width: 1}
        },
        "chord.ribbon" => %{
          fill: %{color: {:field, "source"}, opacity: var("ribbon_opacity")},
          stroke: %{color: {:color, "background"}, width: 0.5}
        },
        "chord.label" => %{fill: {:color, "text"}}
      },
      frames: %{
        "main" => %{
          kind: "polar",
          margin: var("margin"),
          scales: %{"r" => %{kind: :linear, domain: [0, 1]}, "color" => %{kind: :ordinal}},
          legend: legend("color", :top, %{show: false})
        }
      },
      layers: [
        %{
          kind: "path",
          data: %{slot: "links", steps: [step.("chords")]},
          channels: %{"path" => "path"},
          style: "chord.ribbon"
        },
        %{
          kind: "arc",
          data: %{slot: "links", steps: [step.("groups")]},
          channels: %{
            "start" => "start_angle",
            "end" => "end_angle",
            "inner" => 0.9,
            "outer" => 1
          },
          style: "chord.group",
          label: %{
            text: "\#{field(id)}",
            anchor: :outward,
            dr: var("label_dr"),
            rotate: :radial,
            style: "chord.label"
          }
        }
      ],
      labels: [title_label()]
    }
  end

  @doc "Its fixtures (spec/14 §1): calls between four services."
  @impl Macaw.Frame.Catalog
  @spec fixtures() :: [map()]
  def fixtures do
    calls = [
      {"api", "auth", 40},
      {"api", "db", 55},
      {"auth", "db", 20},
      {"web", "api", 70},
      {"web", "auth", 15},
      {"db", "api", 10}
    ]

    rows = for {from, to, n} <- calls, do: %{"caller" => from, "callee" => to, "calls" => n}

    [
      fixture("charts.chord",
        bind: %{"title" => "Service calls"},
        slots: %{
          "links" =>
            {%{
               "caller" => %{type: :category},
               "callee" => %{type: :category},
               "calls" => %{type: :number}
             }, rows}
        },
        bindings: %{"links" => %{"source" => "caller", "target" => "callee", "value" => "calls"}}
      )
    ]
  end
end
