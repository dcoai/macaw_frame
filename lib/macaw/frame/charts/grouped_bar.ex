defmodule Macaw.Frame.Charts.GroupedBar do
  @moduledoc """
  `charts.grouped_bar` (spec/13 §4.4): each series' bar placed inside its category's band
  by an `x_offset` band over the series, colored by series. Copied from the gallery's
  `Examples.Charts.GroupedBarChart` (`examples/lib/examples/charts/grouped_bar_chart.ex`).

      iex> Macaw.Frame.Charts.GroupedBar.id()
      "charts.grouped_bar"
  """

  use Macaw.Frame.Catalog.Build,
    id: "charts.grouped_bar",
    doc: "A grouped bar chart: the series' bars side by side within each category."

  alias Macaw.Frame.Charts.Bar

  @doc "Its parameters (spec/13 §3, §4.4): the padding `0.2`."
  @impl Macaw.Frame.Catalog
  @spec parameters() :: [{String.t(), map()}]
  def parameters, do: conventions("Grouped bar chart", cartesian_margin(), Bar.shared(0.2))

  @doc "Its slot: `data`, a `category`, a `series` and a `value`, long form."
  @impl Macaw.Frame.Catalog
  @spec slots() :: %{String.t() => map()}
  def slots do
    %{
      "data" => %{
        requires: %{
          "category" => role([:category, :text]),
          "series" => role([:category, :text]),
          "value" => role(:number)
        },
        doc: "one row per category and series"
      }
    }
  end

  @doc "The fragment: a rect per row offset within its category by its series."
  @impl Macaw.Frame.Catalog
  @spec fragment() :: map()
  def fragment do
    bars = %{
      kind: "rect",
      data: "data",
      channels: %{
        "x0" => "category",
        "x1" => "category",
        "y0" => 0,
        "y1" => "value",
        "series" => "series"
      },
      offset: %{x: "series"},
      options: %{corner_radius: var("corner_radius")},
      label: Bar.value_label(:y1, "value"),
      style: "grouped_bar.bar"
    }

    %{
      meta: meta(),
      vars: vars(parameters()),
      slots: slot_nodes(slots()),
      styles: %{"grouped_bar.bar" => %{stroke: :none}},
      frames: %{
        "main" => %{
          kind: "cartesian",
          margin: var("margin"),
          scales: %{
            "x" => %{kind: :band, padding: var("padding")},
            "x_offset" => %{kind: :band, padding: 0.05},
            "y" => %{kind: :linear, domain: [0, :auto], nice: true},
            "color" => %{kind: :ordinal}
          },
          axes: [
            %{scale: "x", side: :bottom},
            %{scale: "y", side: :left, ticks: 5, grid: true, format: var("value_format")}
          ],
          legend: legend("color", :top)
        }
      },
      layers: [bars],
      labels: [title_label()]
    }
  end

  @doc "Its fixtures (spec/14 §1): the gallery's grouped bars, three years by quarter."
  @impl Macaw.Frame.Catalog
  @spec fixtures() :: [map()]
  def fixtures do
    data = %{"2024" => [20, 25, 22, 30], "2025" => [24, 27, 26, 33], "2026" => [28, 30, 31, 36]}

    rows =
      for {year, values} <- Enum.sort(data),
          {v, i} <- Enum.with_index(values),
          do: %{"quarter" => "Q#{i + 1}", "year" => year, "revenue" => v}

    [
      fixture("charts.grouped_bar",
        bind: %{"title" => "Revenue by quarter"},
        slots: %{
          "data" =>
            {%{
               "quarter" => %{type: :category},
               "year" => %{type: :category},
               "revenue" => %{type: :number}
             }, rows}
        },
        bindings: %{
          "data" => %{"category" => "quarter", "series" => "year", "value" => "revenue"}
        }
      )
    ]
  end
end
