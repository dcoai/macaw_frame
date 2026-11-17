defmodule Macaw.Frame.Charts.Scatter do
  @moduledoc """
  `charts.scatter` (spec/13 §4.7): a circle per row colored by its series, a legend from
  two series. Copied from visualize's `Visualize.Chart.Presets.scatter_plot/1`; its `x`
  scale is the `x_scale` parameter, since a fragment cannot read its data (spec/13
  decisions).

      iex> Macaw.Frame.Charts.Scatter.id()
      "charts.scatter"
  """

  use Macaw.Frame.Catalog.Build,
    id: "charts.scatter",
    doc: "A scatter plot: one point per row at its x and y, colored by series."

  @doc false
  # The point charts' shared parameters: the `x` scale's kind and the axis titles.
  def axes_params do
    [
      param(
        "x_scale",
        {:enum, ["linear", "time"]},
        "linear",
        "the x scale's kind, by the bound x field's type"
      ),
      param("x_label", :text, nil, "the x axis title; none when nil"),
      param("y_label", :text, nil, "the y axis title; none when nil")
    ]
  end

  @doc "Its parameters (spec/13 §3, §4.7)."
  @impl Macaw.Frame.Catalog
  @spec parameters() :: [{String.t(), map()}]
  def parameters do
    conventions(
      "Scatter plot",
      cartesian_margin(),
      [
        param("radius", :number, 5, "a point's radius"),
        param("opacity", :number, 0.7, "a point's opacity")
      ] ++ axes_params()
    )
  end

  @doc "Its slot: `data`, an `x`, a `y`, an optional `series` and an optional `label`."
  @impl Macaw.Frame.Catalog
  @spec slots() :: %{String.t() => map()}
  def slots do
    %{
      "data" => %{
        requires: %{
          "x" => role([:number, :time]),
          "y" => role(:number),
          "series" => role([:category, :text], optional: true),
          "label" => role(:text, optional: true)
        },
        doc: "one row per point"
      }
    }
  end

  @doc "The fragment: a circle layer over two linear scales."
  @impl Macaw.Frame.Catalog
  @spec fragment() :: map()
  def fragment do
    %{
      meta: meta(),
      vars: vars(parameters()),
      slots: slot_nodes(slots()),
      styles: %{
        "scatter.point" => %{fill: %{color: {:series, 1}, opacity: var("opacity")}, stroke: :none}
      },
      frames: %{"main" => frame(%{})},
      layers: [
        %{
          kind: "circle",
          data: "data",
          channels: %{"x" => "x", "y" => "y", "series" => "series"},
          options: %{radius: var("radius")},
          style: "scatter.point"
        }
      ],
      labels: [title_label(), axis_label("x", "x_label"), axis_label("y", "y_label")]
    }
  end

  @doc false
  # The point charts' frame: `x` by `x_scale`, `y` linear, both nice, a series color.
  def frame(extra) do
    %{
      kind: "cartesian",
      margin: var("margin"),
      scales:
        Map.merge(
          %{
            "x" => %{kind: var("x_scale"), nice: true},
            "y" => %{kind: :linear, nice: true},
            "color" => %{kind: :ordinal}
          },
          extra
        ),
      axes: [%{scale: "x", side: :bottom}, %{scale: "y", side: :left}],
      legend: legend("color", :top, %{min_entries: 2})
    }
  end

  @doc "Its fixtures (spec/14 §1): two clusters of hosts by latency and load."
  @impl Macaw.Frame.Catalog
  @spec fixtures() :: [map()]
  def fixtures do
    rows =
      for {zone, dx, dy} <- [{"east", 20, 30}, {"west", 55, 60}], i <- 0..14 do
        %{
          "zone" => zone,
          "load" => dx + rem(i * 7, 23) * 1.0,
          "latency" => dy + rem(i * 11, 17) * 1.5,
          "host" => "#{zone}-#{i}"
        }
      end

    [
      fixture("charts.scatter",
        bind: %{
          "title" => "Load and latency",
          "x_label" => "Load (%)",
          "y_label" => "Latency (ms)"
        },
        slots: %{
          "data" =>
            {%{
               "load" => %{type: :number},
               "latency" => %{type: :number},
               "zone" => %{type: :category},
               "host" => %{type: :text}
             }, rows}
        },
        bindings: %{
          "data" => %{"x" => "load", "y" => "latency", "series" => "zone", "label" => "host"}
        }
      )
    ]
  end
end
