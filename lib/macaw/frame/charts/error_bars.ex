defmodule Macaw.Frame.Charts.ErrorBars do
  @moduledoc """
  `charts.error_bars` (spec/13 §7.1), a second-cut chart: an error bar per row from its
  `lo` to its `hi` (the `interval` kind) and a point at its `value` (a `symbol`), colored
  by an optional `series`. It needs no statistic: the bounds are the rows' own. The
  `orientation` parameter lays the bars `"vertical"` (a band or a number along `x`) or
  `"horizontal"` (`x` along `y`, the bounds along `x`). New in the second cut.

      iex> Macaw.Frame.Charts.ErrorBars.id()
      "charts.error_bars"
  """

  use Macaw.Frame.Catalog.Build,
    id: "charts.error_bars",
    doc: "Error bars: each row's value with the interval from its low to its high bound."

  @doc "Its parameters (spec/13 §3, §7.1)."
  @impl Macaw.Frame.Catalog
  @spec parameters() :: [{String.t(), map()}]
  def parameters do
    conventions("Error bar chart", %{top: 20, right: 20, bottom: 30, left: 64}, [
      param("cap", :number, 8, "the caps' width, pixels"),
      param(
        "orientation",
        {:enum, ["vertical", "horizontal"]},
        "vertical",
        "vertical bars over x, or horizontal bars over y"
      ),
      param("point_size", :number, 48, "the value's point, square pixels"),
      param("value_label", :text, nil, "the value axis title; none when nil")
    ])
  end

  @doc "Its slot: `data`, an `x`, a `value`, its `lo` and `hi` bounds, an optional `series`."
  @impl Macaw.Frame.Catalog
  @spec slots() :: %{String.t() => map()}
  def slots do
    %{
      "data" => %{
        requires: %{
          "x" => role([:category, :text]),
          "value" => role(:number),
          "lo" => role(:number),
          "hi" => role(:number),
          "series" => role([:category, :text], optional: true)
        },
        doc: "one row per measurement: its value and its interval"
      }
    }
  end

  @doc "The fragment: an interval layer and a symbol layer over one band scale."
  @impl Macaw.Frame.Catalog
  @spec fragment() :: map()
  def fragment do
    %{
      meta: meta(),
      vars: vars(parameters()),
      slots: slot_nodes(slots()),
      styles: %{
        "error_bars.bar" => %{stroke: %{color: {:series, 1}, width: 1.5}},
        "error_bars.point" => %{fill: {:series, 1}, stroke: {:color, "background"}}
      },
      frames: %{
        "main" => %{
          kind: "cartesian",
          margin: var("margin"),
          scales: %{
            "x" =>
              choose("orientation", %{
                "horizontal" => %{kind: :linear, nice: true},
                :else => %{kind: :band, padding: 0.3}
              }),
            "y" =>
              choose("orientation", %{
                "horizontal" => %{kind: :band, padding: 0.3},
                :else => %{kind: :linear, nice: true}
              }),
            "color" => %{kind: :ordinal}
          },
          axes: [%{scale: "x", side: :bottom}, %{scale: "y", side: :left}],
          legend: legend("color", :top, %{min_entries: 2})
        }
      },
      # An interval reads its position as `x` or, across, as `y`: one layer for each,
      # shown by the orientation, since a choice stands for a reading, not a channel.
      layers: [
        %{
          kind: "interval",
          data: "data",
          channels: %{"x" => "x", "lo" => "lo", "hi" => "hi", "series" => "series"},
          options: %{cap: var("cap")},
          style: "error_bars.bar",
          show: choose("orientation", %{"horizontal" => false, :else => true})
        },
        %{
          kind: "interval",
          data: "data",
          channels: %{"y" => "x", "lo" => "lo", "hi" => "hi", "series" => "series"},
          options: %{cap: var("cap")},
          style: "error_bars.bar",
          show: choose("orientation", %{"horizontal" => true, :else => false})
        },
        %{
          kind: "symbol",
          data: "data",
          channels:
            choose_channels("orientation", %{
              "horizontal" => %{"x" => "value", "y" => "x", "series" => "series"},
              :else => %{"x" => "x", "y" => "value", "series" => "series"}
            }),
          style: ["error_bars.point", %{marker: %{size: var("point_size")}}]
        }
      ],
      labels: [
        title_label(),
        %{
          anchor: choose("orientation", %{"horizontal" => {:axis, "x"}, :else => {:axis, "y"}}),
          text: choose("value_label", %{nil => "", :else => var("value_label")}),
          show: choose("value_label", %{nil => false, :else => true})
        }
      ]
    }
  end

  @doc "Its fixtures (spec/14 §1): a benchmark's means with their confidence intervals."
  @impl Macaw.Frame.Catalog
  @spec fixtures() :: [map()]
  def fixtures do
    rows =
      for {step, mean, half} <- [
            {"parse", 35, 5},
            {"render", 48, 7},
            {"encode", 29, 3},
            {"send", 40, 6}
          ] do
        %{"step" => step, "ms" => mean, "lo" => mean - half, "hi" => mean + half}
      end

    [
      fixture("charts.error_bars",
        bind: %{"title" => "Step times", "value_label" => "Time (ms)"},
        slots: %{
          "data" =>
            {%{
               "step" => %{type: :category},
               "ms" => %{type: :number, unit: "ms"},
               "lo" => %{type: :number, unit: "ms"},
               "hi" => %{type: :number, unit: "ms"}
             }, rows}
        },
        bindings: %{"data" => %{"x" => "step", "value" => "ms", "lo" => "lo", "hi" => "hi"}}
      )
    ]
  end
end
