defmodule Macaw.Frame.Charts.StackedBar do
  @moduledoc """
  `charts.stacked_bar` (spec/13 §4.4): the many `values` role stacked by `macaw_data`'s
  `stack`, one segment per key in each category's bar, a legend of the keys. Copied from
  visualize's `Visualize.Chart.Presets.stacked_bar_chart/1`.

      iex> Macaw.Frame.Charts.StackedBar.id()
      "charts.stacked_bar"
  """

  use Macaw.Frame.Catalog.Build,
    id: "charts.stacked_bar",
    doc: "A stacked bar chart: each category's bar split into its series."

  alias Macaw.Frame.Charts.Bar

  @doc "Its parameters (spec/13 §3, §4.4)."
  @impl Macaw.Frame.Catalog
  @spec parameters() :: [{String.t(), map()}]
  def parameters, do: conventions("Stacked bar chart", cartesian_margin(), Bar.shared(0.1))

  @doc "Its slot: `data`, a `category` and the many `values`, one field per series."
  @impl Macaw.Frame.Catalog
  @spec slots() :: %{String.t() => map()}
  def slots do
    %{
      "data" => %{
        requires: %{
          "category" => role([:category, :text]),
          "values" => role(:number, many: true)
        },
        doc: "one row per category, a field per series"
      }
    }
  end

  @doc "The fragment: a rect per stacked segment over the stack of the values role."
  @impl Macaw.Frame.Catalog
  @spec fragment() :: map()
  def fragment do
    segments = %{
      kind: "rect",
      data: %{slot: "data", steps: [%{"op" => "stack", "fields" => ["values"]}]},
      channels: %{
        "x0" => "category",
        "x1" => "category",
        "y0" => "y0",
        "y1" => "y1",
        "series" => "key"
      },
      options: %{corner_radius: var("corner_radius")},
      label: Bar.value_label(:y1, "value"),
      style: "stacked_bar.segment"
    }

    %{
      meta: meta(),
      vars: vars(parameters()),
      slots: slot_nodes(slots()),
      styles: %{"stacked_bar.segment" => %{stroke: :none}},
      frames: %{
        "main" => %{
          kind: "cartesian",
          margin: var("margin"),
          scales: %{
            "x" => %{kind: :band, padding: var("padding")},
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
      layers: [segments],
      labels: [title_label()]
    }
  end

  @doc "Its fixtures (spec/14 §1): visualize's stacked bar fixture, three keys a quarter."
  @impl Macaw.Frame.Catalog
  @spec fixtures() :: [map()]
  def fixtures do
    rows =
      for {q, a, b, c} <- [
            {"Q1", 12, 8, 5},
            {"Q2", 15, 9, 7},
            {"Q3", 9, 14, 6},
            {"Q4", 18, 11, 9}
          ],
          do: %{"quarter" => q, "north" => a, "south" => b, "west" => c}

    fields = Map.new(["north", "south", "west"], &{&1, %{type: :number}})

    [
      fixture("charts.stacked_bar",
        bind: %{"title" => "Sales by region"},
        slots: %{"data" => {Map.put(fields, "quarter", %{type: :category}), rows}},
        bindings: %{"data" => %{"category" => "quarter", "values" => ["north", "south", "west"]}}
      )
    ]
  end
end
