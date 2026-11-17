defmodule Macaw.Frame.Charts.CalendarHeatmap do
  @moduledoc """
  `charts.calendar_heatmap` (spec/13 §7.1), a second-cut chart: a cell per day, its column
  the day's week and its row its weekday, its color its value through a `sequential` or
  `diverging` scale. The calendar parts are macaw_data's `time_parts` operation
  (macaw_data#309) over the `day` window field: `iso_week`, `weekday` and `month`, never
  the frame's arithmetic. New in the second cut.

  **Not yet built** (decision, macaw_frame#89): the contract's `week_start` and its month
  outlines wait on macaw_data#336. `time_parts` numbers ISO weeks, which start on Monday;
  a week from another first day is a part it does not have yet. A month's outline needs
  its first and last week in one row, which `aggregate` gives one at a time. Until then
  weeks start on Monday and the months are told apart by the x axis's week numbers.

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
      param("gap", :number, 2, "the cell outline's width, in the background color")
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

  @doc "The fragment: time_parts under a rect per day on week and weekday bands."
  @impl Macaw.Frame.Catalog
  @spec fragment() :: map()
  def fragment do
    parts = %{
      "op" => "time_parts",
      "field" => "day",
      "parts" => ["iso_week", "weekday", "month"]
    }

    %{
      meta: meta(),
      vars: vars(parameters()),
      slots: slot_nodes(slots()),
      styles: %{
        "calendar_heatmap.cell" => %{
          stroke: %{color: {:color, "background"}, width: var("gap")}
        }
      },
      frames: %{
        "main" => %{
          kind: "cartesian",
          margin: var("margin"),
          scales: %{
            "x" => %{kind: :band},
            "y" => %{kind: :band, domain: [1, 2, 3, 4, 5, 6, 7]},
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
            "x0" => "iso_week",
            "x1" => "iso_week",
            "y0" => "weekday",
            "y1" => "weekday",
            "value" => "value"
          },
          style: "calendar_heatmap.cell"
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
