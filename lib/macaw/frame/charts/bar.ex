defmodule Macaw.Frame.Charts.Bar do
  @moduledoc """
  `charts.bar` (spec/13 §4.4): one bar per category from zero to its value, down from zero
  for a negative value, with an optional label of the value past each bar's end. Copied
  from visualize's `Visualize.Chart.Presets.bar_chart/1`: its accessors are the slot's
  roles, its fill the theme's `series_1`.

      iex> Macaw.Frame.Charts.Bar.id()
      "charts.bar"
  """

  use Macaw.Frame.Catalog.Build,
    id: "charts.bar",
    doc: "A bar chart: one bar per category, from zero to its value."

  @doc false
  # The parameters the four bar charts share (spec/13 §4.4), the padding's default theirs.
  def shared(padding) do
    [
      param("padding", :number, padding, "the band's padding between bars"),
      param("corner_radius", :number, 0, "a bar's corner radius"),
      param("label_values", :boolean, false, "a label of the value past each bar's end"),
      param("value_format", :string, nil, "the value axis's tick format; derived when nil")
    ]
  end

  @doc false
  # The value label (spec/13 §4.4): each bar's `field` past its end (the `y1` edge, or `x1`
  # for horizontal bars), its text empty, so nothing is drawn, unless `label_values`.
  def value_label(edge, field) do
    %{
      text: choose("label_values", %{true => "\#{field(#{field})}", :else => ""}),
      anchor: edge
    }
  end

  @doc "Its parameters (spec/13 §3, §4.4)."
  @impl Macaw.Frame.Catalog
  @spec parameters() :: [{String.t(), map()}]
  def parameters, do: conventions("Bar chart", cartesian_margin(), shared(0.1))

  @doc "Its slot: `data`, a `category` and its `value`."
  @impl Macaw.Frame.Catalog
  @spec slots() :: %{String.t() => map()}
  def slots do
    %{
      "data" => %{
        requires: %{"category" => role([:category, :text]), "value" => role(:number)},
        doc: "one row per bar"
      }
    }
  end

  @doc "The fragment: a band x, a linear y through zero, and a rect per row."
  @impl Macaw.Frame.Catalog
  @spec fragment() :: map()
  def fragment do
    bars = %{
      kind: "rect",
      data: "data",
      channels: %{"x0" => "category", "x1" => "category", "y0" => 0, "y1" => "value"},
      options: %{corner_radius: var("corner_radius")},
      style: "bar.bar",
      label: value_label(:y1, "value")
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
            "x" => %{kind: :band, padding: var("padding")},
            "y" => %{kind: :linear, nice: true}
          },
          axes: [
            %{scale: "x", side: :bottom},
            %{scale: "y", side: :left, format: var("value_format")}
          ],
          legend: legend("y", :top, %{show: false})
        }
      },
      layers: [bars],
      labels: [title_label()]
    }
  end

  @doc "Its fixtures (spec/14 §1): visualize's bar fixture, requests by endpoint."
  @impl Macaw.Frame.Catalog
  @spec fixtures() :: [map()]
  def fixtures do
    rows =
      for {name, n} <- [
            {"/home", 42},
            {"/search", 31},
            {"/cart", 18},
            {"/login", 25},
            {"/api", 57}
          ],
          do: %{"endpoint" => name, "requests" => n}

    [
      fixture("charts.bar",
        bind: %{"title" => "Requests by endpoint", "label_values" => true},
        slots: %{
          "data" => {%{"endpoint" => %{type: :category}, "requests" => %{type: :number}}, rows}
        },
        bindings: %{"data" => %{"category" => "endpoint", "value" => "requests"}}
      )
    ]
  end
end
