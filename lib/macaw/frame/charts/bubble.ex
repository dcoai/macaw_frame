defmodule Macaw.Frame.Charts.Bubble do
  @moduledoc """
  `charts.bubble` (spec/13 §4.8): `charts.scatter` with each circle sized through a `sqrt`
  size scale, drawn largest first so small bubbles stay visible, and labeled where a label
  fits. Copied from the gallery's `Examples.Charts.BubbleChart`
  (`examples/lib/examples/charts/bubble_chart.ex`).

      iex> Macaw.Frame.Charts.Bubble.id()
      "charts.bubble"
  """

  use Macaw.Frame.Catalog.Build,
    id: "charts.bubble",
    doc: "A bubble chart: one circle per row at its x and y, its area its size."

  alias Macaw.Frame.Charts.Scatter

  @doc "Its parameters (spec/13 §3, §4.8)."
  @impl Macaw.Frame.Catalog
  @spec parameters() :: [{String.t(), map()}]
  def parameters do
    conventions(
      "Bubble chart",
      cartesian_margin(),
      [
        param("opacity", :number, 0.6, "a bubble's fill opacity"),
        param("max_radius", :number, 30, "the largest bubble's radius"),
        param("label_points", :boolean, false, "label each bubble where its label fits")
      ] ++ Scatter.axes_params()
    )
  end

  @doc "Its slot: `charts.scatter`'s and a `size`."
  @impl Macaw.Frame.Catalog
  @spec slots() :: %{String.t() => map()}
  def slots do
    %{"data" => slot} = Scatter.slots()
    %{"data" => %{slot | requires: Map.put(slot.requires, "size", role(:number))}}
  end

  @doc "The fragment: circles sized by a sqrt scale, sorted largest first."
  @impl Macaw.Frame.Catalog
  @spec fragment() :: map()
  def fragment do
    bubbles = %{
      kind: "circle",
      data: %{
        slot: "data",
        steps: [%{"op" => "sort", "field" => "size", "order" => "descending"}]
      },
      channels: %{"x" => "x", "y" => "y", "value" => "size", "series" => "series"},
      style: "bubble.bubble",
      label: %{
        text: choose("label_points", %{true => "\#{field(label)}", :else => ""}),
        anchor: :middle,
        fit: :hide,
        style: "bubble.label"
      }
    }

    %{
      meta: meta(),
      vars: vars(parameters()),
      slots: slot_nodes(slots()),
      styles: %{
        "bubble.bubble" => %{
          fill: %{color: {:series, 1}, opacity: var("opacity")},
          stroke: %{color: {:color, "background"}, width: 1}
        },
        "bubble.label" => %{fill: {:contrast, :under}, font: %{size: 10}}
      },
      frames: %{
        "main" =>
          Scatter.frame(%{
            "size" => %{kind: :sqrt, domain: [0, :auto], range: [0, var("max_radius")]}
          })
      },
      layers: [bubbles],
      labels: [title_label(), axis_label("x", "x_label"), axis_label("y", "y_label")]
    }
  end

  @doc "Its fixtures (spec/14 §1): the gallery's countries by income, life and population."
  @impl Macaw.Frame.Catalog
  @spec fixtures() :: [map()]
  def fixtures do
    rows =
      for {name, region, income, life, pop} <- [
            {"Aland", "north", 52, 82, 40},
            {"Borea", "north", 44, 80, 12},
            {"Cyra", "south", 12, 66, 95},
            {"Dalm", "south", 8, 61, 30},
            {"Eris", "east", 28, 74, 60},
            {"Fenn", "east", 35, 77, 8},
            {"Gale", "south", 18, 70, 22},
            {"Hale", "north", 60, 83, 5}
          ],
          do: %{
            "country" => name,
            "region" => region,
            "income" => income,
            "life" => life,
            "people" => pop
          }

    [
      fixture("charts.bubble",
        bind: %{
          "title" => "Income and life",
          "label_points" => true,
          "x_label" => "Income (k)",
          "y_label" => "Life (years)"
        },
        slots: %{
          "data" =>
            {%{
               "country" => %{type: :text},
               "region" => %{type: :category},
               "income" => %{type: :number},
               "life" => %{type: :number},
               "people" => %{type: :number}
             }, rows}
        },
        bindings: %{
          "data" => %{
            "x" => "income",
            "y" => "life",
            "size" => "people",
            "series" => "region",
            "label" => "country"
          }
        }
      )
    ]
  end
end
