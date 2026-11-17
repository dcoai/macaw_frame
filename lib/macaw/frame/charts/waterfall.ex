defmodule Macaw.Frame.Charts.Waterfall do
  @moduledoc """
  `charts.waterfall` (spec/13 §7.1), a second-cut chart: a bar per category from the
  running total before it to the running total after it, so the bars step from the first
  delta to the last, then a total bar from zero. The running totals are macaw_data's
  `cumulative` step with `before:` (macaw_data#336): each row holds the exact sum of the
  deltas strictly before it and up to it, so a bar's foot is, to the bit, the previous
  bar's head. The total is macaw_data's `sum` of the deltas, the same exact sum, folded
  into one row under the `total_label` category. The frame computes no statistic.

  A rise is the theme's `good` and a fall its `bad` (`polarity: "higher_is_better"`, the
  default), or the reverse when lower is better: two `rect` layers over macaw_data's
  `filter` on the delta's sign, each in its role. An unfilled layer over every step comes
  first, so the categories lie along x in the rows' order, and labels each bar at its head
  with its signed delta, so a rise and a fall read apart without their hues. New in the
  second cut.

      iex> Macaw.Frame.Charts.Waterfall.id()
      "charts.waterfall"
  """

  use Macaw.Frame.Catalog.Build,
    id: "charts.waterfall",
    doc: "A waterfall chart: each category's change from the running total, and the total."

  @doc "Its parameters (spec/13 §3, §7.1)."
  @impl Macaw.Frame.Catalog
  @spec parameters() :: [{String.t(), map()}]
  def parameters do
    conventions("Waterfall chart", %{top: 20, right: 20, bottom: 30, left: 64}, [
      param("show_total", :boolean, true, "draw the total as a last bar from zero"),
      param("total_label", :text, "Total", "the total bar's category"),
      param(
        "polarity",
        {:enum, ["higher_is_better", "lower_is_better"]},
        "higher_is_better",
        "whether a rise is good or bad"
      ),
      param("padding", :number, 0.2, "the gap between bars, a share of a band"),
      param("y_label", :text, nil, "the y axis title; none when nil")
    ])
  end

  @doc "Its slot: `data`, a `category` and its `delta`, in order."
  @impl Macaw.Frame.Catalog
  @spec slots() :: %{String.t() => map()}
  def slots do
    %{
      "data" => %{
        requires: %{"category" => role([:category, :text]), "delta" => role(:number)},
        doc: "one row per step, in the order the total runs"
      }
    }
  end

  @doc "The fragment: cumulative with before under a rect per step, and the total's rect."
  @impl Macaw.Frame.Catalog
  @spec fragment() :: map()
  def fragment do
    running = %{"op" => "cumulative", "field" => "delta", "as" => "after", "before" => "before"}
    bar = %{"x0" => "category", "x1" => "category", "y0" => "before", "y1" => "after"}

    %{
      meta: meta(),
      vars: vars(parameters()),
      slots: slot_nodes(slots()),
      styles: %{
        "waterfall.order" => %{fill: :none, stroke: :none},
        "waterfall.step" => %{stroke: :none},
        "waterfall.total" => %{fill: {:color, "axis"}, stroke: :none},
        "waterfall.label" => %{font: %{size: 11}, fill: {:color, "text"}},
        "waterfall.total_label" => %{font: %{size: 11}, fill: {:contrast, :under}}
      },
      frames: %{
        "main" => %{
          kind: "cartesian",
          margin: var("margin"),
          scales: %{
            "x" => %{kind: :band, padding: var("padding")},
            "y" => %{kind: :linear, nice: true}
          },
          axes: [%{scale: "x", side: :bottom}, %{scale: "y", side: :left}],
          legend: legend("x", :top, %{show: false})
        }
      },
      layers: [
        # Every step in its order, unfilled: it orders the categories along x and labels
        # each bar with its signed delta at its head, a cue apart from the hue.
        %{
          id: "waterfall.steps",
          kind: "rect",
          data: %{slot: "data", steps: [running]},
          channels: bar,
          style: "waterfall.order",
          label: %{
            text: "\#{field(delta)}",
            anchor: :y1,
            fit: :none,
            style: "waterfall.label"
          }
        },
        bars("waterfall.rises", running, "gte", bar, "good", "bad"),
        bars("waterfall.falls", running, "lt", bar, "bad", "good"),
        %{
          id: "waterfall.total",
          kind: "rect",
          data: %{
            slot: "data",
            steps: [
              %{"op" => "sum", "field" => "delta", "as" => var("total_label")},
              %{"op" => "fold", "fields" => [var("total_label")], "as" => ["key", "total"]}
            ]
          },
          channels: %{"x0" => "key", "x1" => "key", "y0" => 0, "y1" => "total"},
          style: "waterfall.total",
          label: %{
            text: "\#{field(total)}",
            anchor: :middle,
            fit: :hide,
            style: "waterfall.total_label"
          },
          show: var("show_total")
        }
      ],
      labels: [title_label(), axis_label("y", "y_label")]
    }
  end

  # The rises or the falls (`filter` on the delta's sign, macaw_data's), in the theme's
  # role for them: `role` when higher is better, `reversed` when lower is.
  defp bars(id, running, test, channels, role, reversed) do
    %{
      id: id,
      kind: "rect",
      data: %{
        slot: "data",
        steps: [running, %{"op" => "filter", "field" => "delta", "test" => test, "value" => 0}]
      },
      channels: channels,
      style: [
        choose("polarity", %{"lower_is_better" => reversed, :else => role}),
        "waterfall.step"
      ]
    }
  end

  @doc "Its fixtures (spec/14 §1): a quarter's cash flow, from the opening balance."
  @impl Macaw.Frame.Catalog
  @spec fixtures() :: [map()]
  def fixtures do
    rows =
      for {item, delta} <- [
            {"Opening", 120},
            {"Sales", 85},
            {"Services", 30},
            {"Payroll", -95},
            {"Rent", -25},
            {"Tax", -40},
            {"Refunds", 12}
          ],
          do: %{"item" => item, "change" => delta}

    [
      fixture("charts.waterfall",
        bind: %{"title" => "Cash flow", "y_label" => "Balance (k$)"},
        slots: %{
          "data" => {%{"item" => %{type: :category}, "change" => %{type: :number}}, rows}
        },
        bindings: %{"data" => %{"category" => "item", "delta" => "change"}}
      )
    ]
  end
end
