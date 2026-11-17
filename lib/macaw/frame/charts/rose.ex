defmodule Macaw.Frame.Charts.Rose do
  @moduledoc """
  `charts.rose` (spec/13 §4.6): one petal per category around a full turn out to its value,
  colored by value or by category, with radial outward labels kept inside the plot by the
  polar ring rule. Copied from the gallery's `Examples.Charts.RadialBarChart`
  (`examples/lib/examples/charts/radial_bar_chart.ex`).

      iex> Macaw.Frame.Charts.Rose.id()
      "charts.rose"
  """

  use Macaw.Frame.Catalog.Build,
    id: "charts.rose",
    doc: "A rose chart: one petal per category, its length the category's value."

  @doc "Its parameters (spec/13 §3, §4.6)."
  @impl Macaw.Frame.Catalog
  @spec parameters() :: [{String.t(), map()}]
  def parameters do
    conventions("Rose chart", zero_margin(), [
      param("inner", :number, 0.2, "the hole's radius as a share of the outer"),
      param("pad_angle", :number, 0.1, "the gap between petals, in radians"),
      param("label_dr", :number, 12, "a label's distance out from its petal"),
      param(
        "color_by",
        {:enum, ["value", "category"]},
        "value",
        "a sequential color by value, or a color per category"
      ),
      param("center_text", :text, nil, "a center label")
    ])
  end

  @doc "Its slot: `data`, a `category` and its `value`."
  @impl Macaw.Frame.Catalog
  @spec slots() :: %{String.t() => map()}
  def slots do
    %{
      "data" => %{
        requires: %{"category" => role([:category, :text]), "value" => role(:number)},
        doc: "one row per petal"
      }
    }
  end

  @doc "The fragment: a polar frame over a band angle and a ring `r`, one rose layer."
  @impl Macaw.Frame.Catalog
  @spec fragment() :: map()
  def fragment do
    by_category = choose("color_by", %{"category" => true, :else => false})

    %{
      meta: meta(),
      vars: vars(parameters()),
      slots: slot_nodes(slots()),
      styles: %{
        "rose.petal" => %{
          fill: %{
            color:
              choose("color_by", %{"category" => {:field, "category"}, :else => {:field, "value"}})
          },
          stroke: %{color: {:color, "background"}, width: 1}
        },
        "rose.label" => %{font: %{size: 11}},
        "rose.total" => %{font: %{size: 18, weight: :bold}}
      },
      frames: %{
        "main" => %{
          kind: "polar",
          margin: var("margin"),
          scales: %{
            "angle" => %{kind: :band},
            "r" => %{kind: :linear, domain: [0, :auto], range: %{ring: var("inner")}},
            "color" => %{
              kind: choose("color_by", %{"category" => :ordinal, :else => :sequential}),
              domain: choose("color_by", %{"category" => :auto, :else => [0, :auto]})
            }
          },
          legend:
            legend("color", :top, %{
              show: choose("legend", %{"none" => false, :else => by_category})
            })
        }
      },
      layers: [
        %{
          kind: "rose",
          data: "data",
          channels: %{"angle" => "category", "value" => "value"},
          options: %{width: 1, pad_angle: var("pad_angle")},
          style: "rose.petal",
          label: %{
            text: "\#{field(category)}",
            anchor: :outward,
            dr: var("label_dr"),
            rotate: :radial,
            style: "rose.label"
          }
        }
      ],
      labels: [
        title_label(),
        %{
          anchor: {:frame, :center},
          text: choose("center_text", %{nil => "", :else => var("center_text")}),
          show: choose("center_text", %{nil => false, :else => true}),
          style: "rose.total"
        }
      ]
    }
  end

  @doc "Its fixtures (spec/14 §1): the gallery's radial bars, a value per month."
  @impl Macaw.Frame.Catalog
  @spec fixtures() :: [map()]
  def fixtures do
    months = ~w(Jan Feb Mar Apr May Jun Jul Aug Sep Oct Nov Dec)
    values = [32, 41, 55, 68, 80, 92, 97, 90, 74, 58, 43, 35]
    rows = for {m, v} <- Enum.zip(months, values), do: %{"month" => m, "hours" => v}

    [
      fixture("charts.rose",
        bind: %{"title" => "Sunshine by month", "center_text" => "Hours"},
        slots: %{"data" => {%{"month" => %{type: :category}, "hours" => %{type: :number}}, rows}},
        bindings: %{"data" => %{"category" => "month", "value" => "hours"}}
      )
    ]
  end
end
