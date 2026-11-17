defmodule Macaw.Frame.Charts.StackedArea do
  @moduledoc """
  `charts.stacked_area` (spec/13 §4.3): the many `values` role stacked by `macaw_data`'s
  `stack` and one area per key between its `y0` and `y1`; `offset` and `order` reach the
  step, and under `silhouette` or `wiggle` it is a streamgraph. Copied from the gallery's
  `Examples.Charts.StackedAreaChart` (`examples/lib/examples/charts/stacked_area_chart.ex`).

      iex> Macaw.Frame.Charts.StackedArea.id()
      "charts.stacked_area"
  """

  use Macaw.Frame.Catalog.Build,
    id: "charts.stacked_area",
    doc: "A stacked area chart, or a streamgraph: one area per series stacked over the last."

  alias Macaw.Frame.Charts.Line

  @doc "Its parameters (spec/13 §3, §4.3)."
  @impl Macaw.Frame.Catalog
  @spec parameters() :: [{String.t(), map()}]
  def parameters do
    conventions("Stacked area chart", cartesian_margin(), [
      param(
        "offset",
        {:enum, ["none", "expand", "silhouette", "wiggle"]},
        "none",
        "the baselines: silhouette or wiggle is a streamgraph"
      ),
      param(
        "order",
        {:enum, ["none", "ascending", "descending", "inside_out", "reverse", "appearance"]},
        "none",
        "the stacking order"
      ),
      param("curve", {:enum, Line.curves()}, "monotone_x", "the areas' interpolation"),
      param("opacity", :number, 0.8, "each area's opacity"),
      param(
        "x_scale",
        {:enum, ["time", "linear"]},
        "time",
        "the x scale's kind, by the bound x field's type"
      ),
      param("y_label", :text, nil, "the y axis title; none when nil")
    ])
  end

  @doc "Its slot: `data`, an `x` and the many `values`, one field per series."
  @impl Macaw.Frame.Catalog
  @spec slots() :: %{String.t() => map()}
  def slots do
    %{
      "data" => %{
        requires: %{
          "x" => role([:time, :number], window: true),
          "values" => role(:number, many: true)
        },
        doc: "one row per x, a field per series"
      }
    }
  end

  @doc "The fragment: an area layer over the stack of the values role."
  @impl Macaw.Frame.Catalog
  @spec fragment() :: map()
  def fragment do
    %{
      meta: meta(),
      vars: vars(parameters()),
      slots: slot_nodes(slots()),
      styles: %{
        "stacked_area.layer" => %{
          opacity: var("opacity"),
          stroke: :none,
          curve: %{type: var("curve")}
        }
      },
      frames: %{
        "main" => %{
          kind: "cartesian",
          margin: var("margin"),
          scales: %{
            "x" => %{kind: var("x_scale")},
            "y" => %{
              kind: :linear,
              domain:
                choose("offset", %{"none" => [0, :auto], "expand" => [0, 1], :else => :auto}),
              nice: true
            },
            "color" => %{kind: :ordinal}
          },
          axes: [%{scale: "x", side: :bottom}, %{scale: "y", side: :left}],
          legend: legend("color", :top)
        }
      },
      layers: [
        %{
          kind: "area",
          data: %{
            slot: "data",
            steps: [
              %{
                "op" => "stack",
                "fields" => ["values"],
                "order" => var("order"),
                "offset" => var("offset")
              }
            ]
          },
          channels: %{"x" => "x", "y" => "y1", "y0" => "y0", "series" => "key"},
          style: "stacked_area.layer"
        }
      ],
      labels: [title_label(), axis_label("y", "y_label")]
    }
  end

  @doc "Its fixtures (spec/14 §1): three series over a day."
  @impl Macaw.Frame.Catalog
  @spec fixtures() :: [map()]
  def fixtures do
    rows =
      for i <- 0..23 do
        %{
          "at" => DateTime.add(t0(), i * 3600),
          "api" => Float.round(20 + 10 * :math.sin(i / 3), 2),
          "web" => Float.round(15 + 8 * :math.cos(i / 4), 2),
          "batch" => 5.0 + rem(i * 5, 9)
        }
      end

    [
      fixture("charts.stacked_area",
        bind: %{"title" => "Requests by service", "offset" => "wiggle"},
        slots: %{
          "data" =>
            {%{
               "at" => %{type: :time, window: true},
               "api" => %{type: :number},
               "web" => %{type: :number},
               "batch" => %{type: :number}
             }, rows}
        },
        bindings: %{"data" => %{"x" => "at", "values" => ["api", "web", "batch"]}}
      )
    ]
  end
end
