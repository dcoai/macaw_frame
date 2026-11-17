defmodule Macaw.Frame.Charts.Pie do
  @moduledoc """
  `charts.pie` (spec/13 §4.5): a pie, or a donut through `inner`, over its values with the
  pad angle, a ring from `inner` to the outer radius, contrast labels hidden where they
  don't fit, and a center text in a donut. Copied from visualize's
  `Visualize.Chart.Presets.pie_chart/1` and the gallery's `Examples.Charts.DonutChart`
  (`examples/lib/examples/charts/donut_chart.ex`); the preset's outer radius `R − 10` is
  the frame's margin of `10`.

      iex> Macaw.Frame.Charts.Pie.id()
      "charts.pie"
  """

  use Macaw.Frame.Catalog.Build,
    id: "charts.pie",
    doc: "A pie or donut chart: each value's share of the whole as a slice."

  @doc "Its parameters (spec/13 §3, §4.5)."
  @impl Macaw.Frame.Catalog
  @spec parameters() :: [{String.t(), map()}]
  def parameters do
    conventions("Pie chart", %{top: 10, right: 10, bottom: 10, left: 10}, [
      param(
        "inner",
        :number,
        0,
        "the hole's radius as a share of the outer: 0 a pie, 0.6 the gallery's donut"
      ),
      param("pad_angle", :number, 0.02, "the gap between slices, in radians"),
      param("show_labels", :boolean, true, "label each slice with its label where it fits"),
      param("center_text", :text, nil, "a donut's center label, two lines allowed")
    ])
  end

  @doc "Its slot: `data`, a `value` and an optional `label`."
  @impl Macaw.Frame.Catalog
  @spec slots() :: %{String.t() => map()}
  def slots do
    %{
      "data" => %{
        requires: %{"value" => role(:number), "label" => role([:category, :text], optional: true)},
        doc: "one row per slice"
      }
    }
  end

  @doc "The fragment: a polar frame of one arc layer and its labels."
  @impl Macaw.Frame.Catalog
  @spec fragment() :: map()
  def fragment do
    slices = %{
      kind: "arc",
      data: "data",
      channels: %{"value" => "value", "inner" => var("inner"), "outer" => 1, "series" => "label"},
      options: %{pad_angle: var("pad_angle")},
      style: "pie.slice",
      label: %{
        text: choose("show_labels", %{true => "\#{field(label)}", :else => ""}),
        anchor: :middle,
        fit: :hide,
        style: "pie.label"
      }
    }

    %{
      meta: meta(),
      vars: vars(parameters()),
      slots: slot_nodes(slots()),
      styles: %{
        "pie.slice" => %{stroke: %{color: {:color, "background"}, width: 2}},
        "pie.label" => %{fill: {:contrast, :under}},
        "pie.total" => %{font: %{size: 22, weight: :bold}}
      },
      frames: %{
        "main" => %{
          kind: "polar",
          margin: var("margin"),
          scales: %{"r" => %{kind: :linear, domain: [0, 1]}, "color" => %{kind: :ordinal}},
          legend: %{
            scale: "color",
            position:
              choose("legend", %{
                "top" => :top,
                "bottom" => :bottom,
                "left" => :left,
                "right" => :right,
                :else => :top
              }),
            inside: false,
            show:
              choose("legend", %{
                "none" => false,
                "auto" => choose("inner", %{0 => false, 0.0 => false, :else => true}),
                :else => true
              })
          }
        }
      },
      layers: [slices],
      labels: [
        title_label(),
        %{
          anchor: {:frame, :center},
          text: choose("center_text", %{nil => "", :else => var("center_text")}),
          show: choose("center_text", %{nil => false, :else => true}),
          style: "pie.total"
        }
      ]
    }
  end

  @doc "Its fixtures (spec/14 §1): visualize's pie fixture as the gallery's donut."
  @impl Macaw.Frame.Catalog
  @spec fixtures() :: [map()]
  def fixtures do
    rows =
      for {name, n} <- [{"Chrome", 63}, {"Safari", 19}, {"Edge", 6}, {"Firefox", 4}, {"Other", 8}],
          do: %{"browser" => name, "share" => n}

    [
      fixture("charts.pie",
        bind: %{"title" => "Browsers", "inner" => 0.6, "center_text" => "100%\nshare"},
        slots: %{
          "data" => {%{"browser" => %{type: :category}, "share" => %{type: :number}}, rows}
        },
        bindings: %{"data" => %{"value" => "share", "label" => "browser"}}
      )
    ]
  end
end
