defmodule Macaw.Frame.Charts.Bullet do
  @moduledoc """
  `charts.bullet` (spec/13 §7.1), a second-cut chart: the newest row's `value` as a bar
  over its qualitative `ranges` (a `many` role, each a range's bound) shaded in the
  theme's `grid`, with a `rule`-like mark at its `target`. Each range is a translucent
  `rect` from the poor end of the measure to its bound, so where ranges overlap the shade
  deepens: the poorest range is the darkest. `polarity` says which end is poor:
  `"higher_is_better"` shades from the measure's zero, `"lower_is_better"` from its far
  end. The ranges are a `fold` of their fields (macaw_data's), the newest row a `take`;
  the frame computes nothing. The target is a `segment` across the middle of the bar's
  band, so it stands out of the value's bar. New in the second cut.

      iex> Macaw.Frame.Charts.Bullet.id()
      "charts.bullet"
  """

  use Macaw.Frame.Catalog.Build,
    id: "charts.bullet",
    doc: "A bullet chart: a value against its target over shaded qualitative ranges."

  @doc "Its parameters (spec/13 §3, §7.1)."
  @impl Macaw.Frame.Catalog
  @spec parameters() :: [{String.t(), map()}]
  def parameters do
    conventions("Bullet chart", %{top: 20, right: 20, bottom: 30, left: 20}, [
      param(
        "orientation",
        {:enum, ["horizontal", "vertical"]},
        "horizontal",
        "a horizontal bar along x, or a vertical one along y"
      ),
      param(
        "polarity",
        {:enum, ["higher_is_better", "lower_is_better"]},
        "higher_is_better",
        "which end of the measure is poor, so its ranges shade from there"
      )
    ])
  end

  @doc "Its slot: `data`, a `value`, an optional `target` and optional `ranges`."
  @impl Macaw.Frame.Catalog
  @spec slots() :: %{String.t() => map()}
  def slots do
    %{
      "data" => %{
        requires: %{
          "value" => role(:number),
          "target" => role(:number, optional: true),
          "ranges" => role(:number, many: true, optional: true)
        },
        doc: "the measure's readings; the newest is drawn"
      }
    }
  end

  @doc "The fragment: range rects, the value's rect and the target's segment."
  @impl Macaw.Frame.Catalog
  @spec fragment() :: map()
  def fragment do
    newest = %{"op" => "take", "n" => 1}

    # Along the measure (`m`) and across it (`c`): x and y, or y and x.
    along = fn m0, m1, c0, c1 ->
      choose_channels("orientation", %{
        "vertical" => %{"y0" => m0, "y1" => m1, "x0" => c0, "x1" => c1},
        :else => %{"x0" => m0, "x1" => m1, "y0" => c0, "y1" => c1}
      })
    end

    measure = %{kind: :linear, domain: [0, :auto], nice: true}
    across = %{kind: :linear, domain: [0, 1]}

    poor_end =
      choose("polarity", %{"lower_is_better" => {:scale, :max}, :else => {:scale, :min}})

    %{
      meta: meta(),
      vars: vars(parameters()),
      slots: slot_nodes(slots()),
      styles: %{
        "bullet.range" => %{fill: %{color: {:color, "axis"}, opacity: 0.22}, stroke: :none},
        "bullet.value" => %{fill: {:color, "text"}, stroke: :none},
        "bullet.target" => %{stroke: %{color: {:color, "text"}, width: 3}}
      },
      frames: %{
        "main" => %{
          kind: "cartesian",
          margin: var("margin"),
          scales: %{
            "x" => choose("orientation", %{"vertical" => across, :else => measure}),
            "y" => choose("orientation", %{"vertical" => measure, :else => across})
          },
          axes: [
            %{
              scale: choose("orientation", %{"vertical" => "y", :else => "x"}),
              side: choose("orientation", %{"vertical" => :left, :else => :bottom})
            }
          ],
          legend: legend("x", :top, %{show: false})
        }
      },
      layers: [
        %{
          id: "bullet.ranges",
          kind: "rect",
          data: %{
            slot: "data",
            steps: [newest, %{"op" => "fold", "fields" => ["ranges"], "as" => ["range", "bound"]}]
          },
          channels: along.(poor_end, "bound", 0, 1),
          style: "bullet.range"
        },
        %{
          id: "bullet.value",
          kind: "rect",
          data: %{slot: "data", steps: [newest]},
          channels: along.(0, "value", 0.35, 0.65),
          style: "bullet.value"
        },
        %{
          id: "bullet.target",
          kind: "segment",
          data: %{slot: "data", steps: [newest]},
          channels:
            choose_channels("orientation", %{
              "vertical" => %{"y0" => "target", "y1" => "target", "x0" => 0.2, "x1" => 0.8},
              :else => %{"x0" => "target", "x1" => "target", "y0" => 0.2, "y1" => 0.8}
            }),
          style: "bullet.target"
        }
      ],
      labels: [title_label()]
    }
  end

  @doc "Its fixtures (spec/14 §1): revenue against its target over three ranges."
  @impl Macaw.Frame.Catalog
  @spec fixtures() :: [map()]
  def fixtures do
    rows =
      for {day, revenue} <- [{0, 180}, {1, 214}, {2, 236}] do
        %{
          "at" => DateTime.add(t0(), day * 86_400),
          "revenue" => revenue,
          "target" => 250,
          "poor" => 150,
          "fair" => 225,
          "good" => 300
        }
      end

    number = %{type: :number}

    [
      fixture("charts.bullet",
        bind: %{"title" => "Revenue"},
        slots: %{
          "data" =>
            {%{
               "at" => %{type: :time},
               "revenue" => number,
               "target" => number,
               "poor" => number,
               "fair" => number,
               "good" => number
             }, rows}
        },
        bindings: %{
          "data" => %{
            "value" => "revenue",
            "target" => "target",
            "ranges" => ["good", "fair", "poor"]
          }
        }
      )
    ]
  end
end
