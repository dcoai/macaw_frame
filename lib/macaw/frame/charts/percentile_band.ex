defmodule Macaw.Frame.Charts.PercentileBand do
  @moduledoc """
  `charts.percentile_band` (spec/13 §4.12): the outer and inner bands and the median of a
  latency over time, broken at gaps, a dashed `bad` rule at the target when given, and
  median points colored by which side of the target they are on under the polarity.
  Copied from the gallery's board demo latency design (`Examples.BoardDemo`,
  `examples/lib/examples/board_demo/latency.ex`).

      iex> Macaw.Frame.Charts.PercentileBand.id()
      "charts.percentile_band"
  """

  use Macaw.Frame.Catalog.Build,
    id: "charts.percentile_band",
    doc:
      "A percentile band chart: a median over time inside its inner and outer percentile bands."

  @polarities ["higher_is_better", "lower_is_better"]

  @doc "Its parameters (spec/13 §3, §4.12)."
  @impl Macaw.Frame.Catalog
  @spec parameters() :: [{String.t(), map()}]
  def parameters do
    conventions("Percentile band chart", cartesian_margin(), [
      param("target", :number, nil, "a dashed bad rule at this reading; none when nil"),
      param(
        "polarity",
        {:enum, @polarities},
        "lower_is_better",
        "which side of the target is good"
      ),
      param(
        "show_median_points",
        :boolean,
        false,
        "a point at each median, colored by its side of the target"
      )
    ])
  end

  @doc "Its slot: `data`, a time `x`, the `median` and four optional band edges."
  @impl Macaw.Frame.Catalog
  @spec slots() :: %{String.t() => map()}
  def slots do
    band = role(:number, optional: true)

    %{
      "data" => %{
        requires: %{
          "x" => role(:time, window: true),
          "median" => role(:number),
          "p25" => band,
          "p75" => band,
          "p5" => band,
          "p95" => band
        },
        doc: "one row per interval: its median and its percentiles"
      }
    }
  end

  @doc "The fragment: a percentile band layer, its target rule and its median points."
  @impl Macaw.Frame.Catalog
  @spec fragment() :: map()
  def fragment do
    target? = choose("target", %{nil => false, :else => true})

    %{
      meta: meta(),
      vars: vars(parameters()),
      slots: slot_nodes(slots()),
      styles: %{
        "percentile_band.target" => ["bad", %{stroke: %{dash: [4, 3], width: 1.5}}],
        "percentile_band.point" => %{fill: %{color: {:field, "median"}}, stroke: :none}
      },
      frames: %{
        "main" => %{
          kind: "cartesian",
          margin: var("margin"),
          scales: %{
            "x" => %{kind: :time},
            "y" => %{kind: :linear, domain: [0, :auto], nice: true},
            "color" => %{
              kind: :threshold,
              domain: [choose("target", %{nil => 0, :else => var("target")})],
              range: {:ramp, "status"},
              polarity: var("polarity")
            }
          },
          axes: [
            %{scale: "x", side: :bottom},
            %{scale: "y", side: :left, ticks: 4, grid: true}
          ],
          legend:
            legend("color", :top, %{
              show:
                choose("legend", %{
                  "none" => false,
                  :else => choose("target", %{nil => false, :else => true})
                })
            })
        }
      },
      layers: [
        %{
          kind: "percentile_band",
          data: "data",
          channels: %{
            "x" => "x",
            "median" => "median",
            "inner_lo" => "p25",
            "inner_hi" => "p75",
            "outer_lo" => "p5",
            "outer_hi" => "p95"
          }
        },
        %{
          kind: "rule",
          data: %{slot: "data", steps: [%{"op" => "take", "n" => 1}]},
          channels: %{"y" => choose("target", %{nil => 0, :else => var("target")})},
          style: "percentile_band.target",
          show: target?
        },
        %{
          kind: "circle",
          data: "data",
          channels: %{"x" => "x", "y" => "median"},
          options: %{radius: 2.5},
          style: "percentile_band.point",
          show: var("show_median_points")
        }
      ],
      labels: [title_label()]
    }
  end

  @doc "Its fixtures (spec/14 §1): a latency's percentiles over two hours, with a gap."
  @impl Macaw.Frame.Catalog
  @spec fixtures() :: [map()]
  def fixtures do
    rows =
      for i <- 0..47, i not in 20..22 do
        m = 120 + 40 * :math.sin(i / 6)

        %{
          "at" => DateTime.add(t0(), i * 150),
          "p50" => Float.round(m, 1),
          "p25" => Float.round(m * 0.8, 1),
          "p75" => Float.round(m * 1.25, 1),
          "p5" => Float.round(m * 0.6, 1),
          "p95" => Float.round(m * 1.7, 1)
        }
      end

    fields =
      Map.new(
        ["p50", "p25", "p75", "p5", "p95"],
        &{&1, %{type: :number, unit: "ms", continuity: 150}}
      )

    [
      fixture("charts.percentile_band",
        bind: %{"title" => "Latency", "target" => 180, "show_median_points" => true},
        slots: %{"data" => {Map.put(fields, "at", %{type: :time, window: true}), rows}},
        bindings: %{
          "data" => %{
            "x" => "at",
            "median" => "p50",
            "p25" => "p25",
            "p75" => "p75",
            "p5" => "p5",
            "p95" => "p95"
          }
        }
      )
    ]
  end
end
