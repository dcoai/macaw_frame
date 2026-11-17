defmodule Macaw.Frame.Charts.HorizontalBar do
  @moduledoc """
  `charts.horizontal_bar` (spec/13 §4.4): `charts.bar` turned on its side, the categories
  on a band `y` reading top to bottom and the values along `x` from zero. Copied from
  visualize's `Visualize.Chart.Presets.horizontal_bar_chart/1`.

      iex> Macaw.Frame.Charts.HorizontalBar.id()
      "charts.horizontal_bar"
  """

  use Macaw.Frame.Catalog.Build,
    id: "charts.horizontal_bar",
    doc: "A horizontal bar chart: one bar per category, read top to bottom."

  alias Macaw.Frame.Charts.Bar

  @doc "Its parameters (spec/13 §3, §4.4): a left margin of 100 for the categories."
  @impl Macaw.Frame.Catalog
  @spec parameters() :: [{String.t(), map()}]
  def parameters,
    do: conventions("Bar chart", %{top: 20, right: 20, bottom: 30, left: 100}, Bar.shared(0.1))

  @doc "Its slot: as `charts.bar`'s."
  @impl Macaw.Frame.Catalog
  @spec slots() :: %{String.t() => map()}
  def slots, do: Bar.slots()

  @doc "The fragment: a linear x through zero, a band y, and a rect per row."
  @impl Macaw.Frame.Catalog
  @spec fragment() :: map()
  def fragment do
    bars = %{
      kind: "rect",
      data: "data",
      channels: %{"x0" => 0, "x1" => "value", "y0" => "category", "y1" => "category"},
      options: %{corner_radius: var("corner_radius")},
      label: Bar.value_label(:x1, "value"),
      style: "bar.bar"
    }

    %{
      meta: meta(),
      vars: vars(parameters()),
      slots: slot_nodes(slots()),
      styles: %{"bar.bar" => %{fill: {:series, 1}}},
      frames: %{
        "main" => %{
          kind: "cartesian",
          margin: var("margin"),
          scales: %{
            "x" => %{kind: :linear, nice: true},
            "y" => %{kind: :band, padding: var("padding")}
          },
          axes: [
            %{scale: "x", side: :bottom, format: var("value_format")},
            %{scale: "y", side: :left}
          ],
          legend: legend("x", :top, %{show: false})
        }
      },
      layers: [bars],
      labels: [title_label()]
    }
  end

  @doc "Its fixtures (spec/14 §1): visualize's horizontal bar fixture, languages by use."
  @impl Macaw.Frame.Catalog
  @spec fixtures() :: [map()]
  def fixtures do
    rows =
      for {name, n} <- [{"Elixir", 38}, {"Erlang", 21}, {"Rust", 27}, {"Zig", 9}, {"Go", 33}],
          do: %{"language" => name, "share" => n}

    [
      fixture("charts.horizontal_bar",
        bind: %{"title" => "Languages", "label_values" => true},
        slots: %{
          "data" => {%{"language" => %{type: :category}, "share" => %{type: :number}}, rows}
        },
        bindings: %{"data" => %{"category" => "language", "value" => "share"}}
      )
    ]
  end
end
