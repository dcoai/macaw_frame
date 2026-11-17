defmodule Macaw.Frame.Charts.Boxplot do
  @moduledoc """
  `charts.boxplot` (spec/13 §7.1), a second-cut chart: a box per category from its first
  to its third quartile, the median across it and whiskers to its least and greatest
  readings within the fences, with the readings beyond as points. Every number is
  macaw_data's (macaw_data#336): `aggregate(fn: ["box", "min", "max"], by: category)`
  writes the quartiles, the whiskers' ends and the extremes as packed float64 columns,
  and the `outliers` step keeps each reading beyond its group's fences as its own input
  row. The `box` kind draws the summary and a `symbol` layer the outliers; the frame
  computes no statistic. New in the second cut.

  `whisker` reads the whiskers: `"tukey"` to the readings within 1.5 IQRs of the box, the
  outliers drawn beyond them when `show_outliers` is set; `"minmax"` to the least and the
  greatest reading, the `min` and `max` of the same step, with no outlier beyond them.

      iex> Macaw.Frame.Charts.Boxplot.id()
      "charts.boxplot"
  """

  use Macaw.Frame.Catalog.Build,
    id: "charts.boxplot",
    doc: "A box plot: each category's quartiles, median, whiskers and outliers."

  # Tukey's fences, 1.5 IQRs beyond the box (macaw_data spec/04 §5).
  @tukey 1.5

  @doc "Its parameters (spec/13 §3, §7.1)."
  @impl Macaw.Frame.Catalog
  @spec parameters() :: [{String.t(), map()}]
  def parameters do
    conventions("Box plot", %{top: 20, right: 20, bottom: 30, left: 64}, [
      param(
        "whisker",
        {:enum, ["tukey", "minmax"]},
        "tukey",
        "whiskers to 1.5 IQRs beyond the box, or to the least and greatest readings"
      ),
      param("show_outliers", :boolean, true, "draw the readings beyond the whiskers"),
      param("width", :number, 0.6, "the share of its band a box spans"),
      param("y_label", :text, nil, "the y axis title; none when nil")
    ])
  end

  @doc "Its slot: `data`, a `category` and a `value`."
  @impl Macaw.Frame.Catalog
  @spec slots() :: %{String.t() => map()}
  def slots do
    %{
      "data" => %{
        requires: %{"category" => role([:category, :text]), "value" => role(:number)},
        doc: "one row per reading"
      }
    }
  end

  @doc "The fragment: macaw_data's box summary under the box kind, its outliers as symbols."
  @impl Macaw.Frame.Catalog
  @spec fragment() :: map()
  def fragment do
    %{
      meta: meta(),
      vars: vars(parameters()),
      slots: slot_nodes(slots()),
      styles: %{
        "boxplot.box" => %{
          fill: %{color: {:series, 1}, opacity: 0.35},
          stroke: %{color: {:series, 1}, width: 1.5}
        },
        "boxplot.outlier" => %{
          fill: :none,
          stroke: %{color: {:series, 1}, width: 1.5},
          marker: %{size: 24}
        }
      },
      frames: %{
        "main" => %{
          kind: "cartesian",
          margin: var("margin"),
          scales: %{
            "x" => %{kind: :band, padding: 0.2},
            "y" => %{kind: :linear, nice: true},
            "color" => %{kind: :ordinal}
          },
          axes: [%{scale: "x", side: :bottom}, %{scale: "y", side: :left}],
          legend: legend("color", :top, %{show: false})
        }
      },
      layers: [boxes(), outliers()],
      labels: [title_label(), axis_label("y", "y_label")]
    }
  end

  # The box layer, its whiskers read by the `whisker` parameter: the fenced ends or the
  # extremes, columns of one step.
  defp boxes do
    %{
      kind: "box",
      data: %{slot: "data", steps: [summary("value", "category")]},
      channels:
        choose_channels("whisker", %{
          "minmax" => whiskers("category", "min", "max"),
          :else => whiskers("category", "low", "high")
        }),
      options: %{width: var("width")},
      style: "boxplot.box"
    }
  end

  @doc false
  # The box summary of `field` by `by` (spec/13 §7.1): macaw_data's `box` at Tukey's
  # fences beside the readings' `min` and `max`, one row a group, every number a packed
  # float64 column (macaw_data#336).
  def summary(field, by) do
    %{
      "op" => "aggregate",
      "field" => field,
      "fn" => ["box", "min", "max"],
      "as" => [["q1", "median", "q3", "low", "high"], "min", "max"],
      "by" => by,
      "whisker" => @tukey
    }
  end

  defp whiskers(by, lo, hi) do
    %{
      "x" => by,
      "q1" => "q1",
      "median" => "median",
      "q3" => "q3",
      "lo" => lo,
      "hi" => hi,
      "series" => by
    }
  end

  # The readings beyond Tukey's fences, each its own row: none beyond the extremes.
  defp outliers do
    %{
      kind: "symbol",
      data: %{
        slot: "data",
        steps: [
          %{"op" => "outliers", "field" => "value", "by" => "category", "whisker" => @tukey}
        ]
      },
      channels: %{"x" => "category", "y" => "value", "series" => "category"},
      style: "boxplot.outlier",
      show: choose("whisker", %{"minmax" => false, :else => var("show_outliers")})
    }
  end

  @doc "Its fixtures (spec/14 §1): three services' response times, a few slow outliers."
  @impl Macaw.Frame.Catalog
  @spec fixtures() :: [map()]
  def fixtures do
    [
      fixture("charts.boxplot",
        bind: %{"title" => "Response times", "y_label" => "Latency (ms)"},
        slots: %{"data" => readings()},
        bindings: %{"data" => %{"category" => "service", "value" => "ms"}}
      )
    ]
  end

  @doc false
  # Three services' readings, `{schema fields, rows}`, each with a slow tail beyond its
  # fences.
  def readings do
    rows =
      for {service, center, spread, slow} <- [
            {"api", 40, 6, [95, 110]},
            {"web", 70, 14, [160]},
            {"batch", 55, 22, []}
          ],
          ms <-
            Enum.map(0..29, fn i ->
              Float.round(center + (rem(i * 17, 31) - 15) / 15 * spread, 1)
            end) ++ slow do
        %{"service" => service, "ms" => ms}
      end

    {%{"service" => %{type: :category}, "ms" => %{type: :number, unit: "ms"}}, rows}
  end
end
