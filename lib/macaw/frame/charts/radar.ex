defmodule Macaw.Frame.Charts.Radar do
  @moduledoc """
  `charts.radar` (spec/13 §4.11): each series as a closed polygon of chords over the
  spokes with its translucent volume beneath, rings and spokes as its grid. Copied from
  the gallery's `Examples.Charts.RadarChart` (`examples/lib/examples/charts/radar_chart.ex`).

      iex> Macaw.Frame.Charts.Radar.id()
      "charts.radar"
  """

  use Macaw.Frame.Catalog.Build,
    id: "charts.radar",
    doc: "A radar chart: each series' values around the spokes as a closed polygon."

  @doc "Its parameters (spec/13 §3, §4.11)."
  @impl Macaw.Frame.Catalog
  @spec parameters() :: [{String.t(), map()}]
  def parameters do
    conventions("Radar chart", %{top: 40, right: 20, bottom: 20, left: 20}, [
      param("max", :number, nil, "the r domain's top; the data's when nil"),
      param("fill_opacity", :number, 0.3, "a series' volume's opacity"),
      param("stroke_width", :number, 2, "a series' edge's width")
    ])
  end

  @doc "Its slot: `data`, an `axis` (the spoke), a `value` and an optional `series`."
  @impl Macaw.Frame.Catalog
  @spec slots() :: %{String.t() => map()}
  def slots do
    %{
      "data" => %{
        requires: %{
          "axis" => role([:category, :text]),
          "value" => role(:number),
          "series" => role([:category, :text], optional: true)
        },
        doc: "one row per spoke and series"
      }
    }
  end

  @doc "The fragment: a polar frame of an area and a line over a band angle."
  @impl Macaw.Frame.Catalog
  @spec fragment() :: map()
  def fragment do
    channels = %{"x" => "axis", "y" => "value", "series" => "series"}

    %{
      meta: meta(),
      vars: vars(parameters()),
      slots: slot_nodes(slots()),
      styles: %{
        "radar.volume" => %{
          fill: %{color: {:series, 1}, opacity: var("fill_opacity")},
          stroke: :none
        },
        "radar.edge" => %{stroke: %{color: {:series, 1}, width: var("stroke_width")}},
        "radar.spoke" => ["axis", %{font: %{size: 11}}]
      },
      frames: %{
        "main" => %{
          kind: "polar",
          margin: var("margin"),
          scales: %{
            "angle" => %{kind: :band},
            "r" => %{
              kind: :linear,
              domain: choose("max", %{nil => [0, :auto], :else => [0, var("max")]})
            },
            "color" => %{kind: :ordinal}
          },
          axes: [
            %{scale: "angle", side: :bottom, grid: true, style: "radar.spoke"},
            %{scale: "r", side: :top, ticks: 5, grid: true}
          ],
          legend: legend("color", :top, %{min_entries: 2})
        }
      },
      layers: [
        %{kind: "area", data: "data", channels: channels, style: "radar.volume"},
        %{kind: "line", data: "data", channels: channels, style: "radar.edge"}
      ],
      labels: [title_label()]
    }
  end

  @doc "Its fixtures (spec/14 §1): the gallery's two units scored on six attributes."
  @impl Macaw.Frame.Catalog
  @spec fixtures() :: [map()]
  def fixtures do
    attributes = ~w(Speed Power Range Armor Agility Stealth)
    series = [{"Scout", [9, 4, 7, 3, 8, 9]}, {"Tank", [3, 9, 5, 10, 2, 2]}]

    rows =
      for {unit, scores} <- series,
          {a, s} <- Enum.zip(attributes, scores),
          do: %{"attribute" => a, "score" => s, "unit" => unit}

    [
      fixture("charts.radar",
        bind: %{"title" => "Units", "max" => 10},
        slots: %{
          "data" =>
            {%{
               "attribute" => %{type: :category},
               "score" => %{type: :number},
               "unit" => %{type: :category}
             }, rows}
        },
        bindings: %{"data" => %{"axis" => "attribute", "value" => "score", "series" => "unit"}}
      )
    ]
  end
end
