defmodule Macaw.Frame.Charts.CalendarHeatmap do
  @moduledoc """
  `charts.calendar_heatmap` (spec/13 §7.1), a second-cut chart: a cell per day, its column
  the day's week and its row its weekday, its color its value through a `sequential` or
  `diverging` scale, each month outlined. The calendar parts are macaw_data's `time_parts`
  operation (macaw_data#309, #336) over the `day` window field: `week`, `weekday` and
  `month`, the weeks and weekdays starting on `week_start` (`"monday"`), never the
  frame's arithmetic. New in the second cut.

  **Month outlines** (decision, macaw_frame#96): a closed path around each month's cells,
  stepped where a month starts or ends within a week, so two months meet along the
  calendar's own stepped line rather than a box over whole weeks. The path is a frame
  concern, the `month_outline` spatial step over the same parts: it places the cells on
  the frame's own bands (the weeks in order of first appearance and the weekdays `1` to
  `7`, neither padded) and draws under a `path` layer above the cells. Weeks are numbered
  within a year, so a calendar spans one year.

      iex> Macaw.Frame.Charts.CalendarHeatmap.id()
      "charts.calendar_heatmap"
  """

  use Macaw.Frame.Catalog.Build,
    id: "charts.calendar_heatmap",
    doc: "A calendar heatmap: a cell per day by week and weekday, its color its value."

  @doc "Its parameters (spec/13 §3, §7.1)."
  @impl Macaw.Frame.Catalog
  @spec parameters() :: [{String.t(), map()}]
  def parameters do
    conventions("Calendar heatmap", %{top: 20, right: 20, bottom: 30, left: 30}, [
      param("scheme", {:enum, ["sequential", "diverging"]}, "sequential", "the color scale"),
      param("legend_title", :text, "", "the legend's title"),
      param("gap", :number, 2, "the cell outline's width, in the background color"),
      param(
        "week_start",
        {:enum, ~w(monday tuesday wednesday thursday friday saturday sunday)},
        "monday",
        "the day a week starts on, the calendar's first row"
      ),
      param("show_months", :boolean, true, "outline each month")
    ])
  end

  @doc "Its slot: `data`, a `day` (the window field) and its `value`."
  @impl Macaw.Frame.Catalog
  @spec slots() :: %{String.t() => map()}
  def slots do
    %{
      "data" => %{
        requires: %{"day" => role(:time, window: true), "value" => role(:number)},
        doc: "one row per day"
      }
    }
  end

  @doc "The fragment: time_parts under a rect per day on week and weekday bands, months outlined."
  @impl Macaw.Frame.Catalog
  @spec fragment() :: map()
  def fragment do
    parts = %{
      "op" => "time_parts",
      "field" => "day",
      "parts" => ["week", "weekday", "month"],
      "week_start" => var("week_start")
    }

    %{
      meta: meta(),
      vars: vars(parameters()),
      slots: slot_nodes(slots()),
      styles: %{
        "calendar_heatmap.cell" => %{
          stroke: %{color: {:color, "background"}, width: var("gap")}
        },
        "calendar_heatmap.month" => %{fill: :none, stroke: %{color: {:color, "text"}, width: 1.5}}
      },
      frames: %{
        "main" => %{
          kind: "cartesian",
          margin: var("margin"),
          scales: %{
            "x" => %{kind: :band, padding: 0},
            "y" => %{kind: :band, domain: [1, 2, 3, 4, 5, 6, 7], padding: 0},
            "color" => %{
              kind: var("scheme"),
              domain: choose("scheme", %{"diverging" => :auto, :else => [0, :auto]})
            }
          },
          axes: [
            %{scale: "x", side: :bottom},
            %{
              scale: "y",
              side: :left,
              ticks: %{values: [1, 3, 5, 7], size_inner: 0, size_outer: 0}
            }
          ],
          legend: legend("color", :top, %{title: var("legend_title")})
        }
      },
      layers: [
        %{
          kind: "rect",
          data: %{slot: "data", steps: [parts]},
          channels: %{
            "x0" => "week",
            "x1" => "week",
            "y0" => "weekday",
            "y1" => "weekday",
            "value" => "value"
          },
          style: "calendar_heatmap.cell"
        },
        %{
          kind: "path",
          data: %{slot: "data", steps: [parts, %{"op" => "month_outline"}]},
          channels: %{"path" => "path"},
          style: "calendar_heatmap.month",
          show: var("show_months")
        }
      ],
      labels: [title_label()]
    }
  end

  @doc "Its fixtures (spec/14 §1): a quarter of daily deploys, fewer at weekends."
  @impl Macaw.Frame.Catalog
  @spec fixtures() :: [map()]
  def fixtures do
    rows =
      for d <- 0..90 do
        day = Date.add(~D[2026-01-01], d)
        weekend? = Date.day_of_week(day) in [6, 7]
        n = if weekend?, do: rem(d * 7, 3), else: 4 + rem(d * 13, 9)
        %{"day" => DateTime.new!(day, ~T[00:00:00]), "deploys" => n}
      end

    [
      fixture("charts.calendar_heatmap",
        bind: %{"title" => "Deploys by day", "legend_title" => "Deploys"},
        slots: %{
          "data" =>
            {%{"day" => %{type: :time, window: true}, "deploys" => %{type: :number}}, rows}
        },
        bindings: %{"data" => %{"day" => "day", "value" => "deploys"}}
      )
    ]
  end
end
