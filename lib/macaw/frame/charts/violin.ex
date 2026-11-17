defmodule Macaw.Frame.Charts.Violin do
  @moduledoc """
  `charts.violin` (spec/13 §7.1), a second-cut chart: a violin per category, the mirrored
  kernel density estimate of its readings. The estimate is macaw_data's `density`
  operation grouped by `category` (macaw_data#309), drawn by the `violin` kind, which
  scales each point's density to the band; the frame computes no statistic. New in the
  second cut.

  **Not yet built:** the contract's `show_box`, an inner box over the `box` aggregate,
  waits on macaw_data#336, which splits that aggregate's summary into the columns the
  `box` kind reads (decision, macaw_frame#89).

      iex> Macaw.Frame.Charts.Violin.id()
      "charts.violin"
  """

  use Macaw.Frame.Catalog.Build,
    id: "charts.violin",
    doc: "A violin plot: each category's distribution as a mirrored density."

  alias Macaw.Frame.Charts.Density

  @doc "Its parameters (spec/13 §3, §7.1)."
  @impl Macaw.Frame.Catalog
  @spec parameters() :: [{String.t(), map()}]
  def parameters do
    conventions("Violin plot", %{top: 20, right: 20, bottom: 30, left: 64}, [
      param("bandwidth", :number, nil, "the kernel's bandwidth; Scott's rule when nil"),
      param("width", :number, 0.9, "the share of its band the widest violin spans"),
      param("y_label", :text, nil, "the y axis title; none when nil")
    ])
  end

  @doc "Its slot: `data`, a `category` and a `value`."
  @impl Macaw.Frame.Catalog
  @spec slots() :: %{String.t() => map()}
  def slots do
    %{
      "data" => %{
        requires: %{"category" => role([:category, :text]), "value" => role(:number)},
        doc: "one row per reading"
      }
    }
  end

  @doc "The fragment: macaw_data's density by category under the violin kind."
  @impl Macaw.Frame.Catalog
  @spec fragment() :: map()
  def fragment do
    %{
      meta: meta(),
      vars: vars(parameters()),
      slots: slot_nodes(slots()),
      styles: %{
        "violin.body" => %{
          fill: %{color: {:series, 1}, opacity: 0.7},
          stroke: :none
        }
      },
      frames: %{
        "main" => %{
          kind: "cartesian",
          margin: var("margin"),
          scales: %{
            "x" => %{kind: :band, padding: 0.1},
            "y" => %{kind: :linear, nice: true},
            "color" => %{kind: :ordinal}
          },
          axes: [%{scale: "x", side: :bottom}, %{scale: "y", side: :left}],
          legend: legend("color", :top, %{show: false})
        }
      },
      layers:
        Density.estimated(
          %{
            kind: "violin",
            channels: %{
              "x" => "category",
              "y" => "value",
              "density" => "density",
              "series" => "category"
            },
            options: %{width: var("width")},
            style: "violin.body"
          },
          "value",
          "category"
        ),
      labels: [title_label(), axis_label("y", "y_label")]
    }
  end

  @doc "Its fixtures (spec/14 §1): three services' response times."
  @impl Macaw.Frame.Catalog
  @spec fixtures() :: [map()]
  def fixtures do
    rows =
      for {service, center, spread} <- [{"api", 40, 6}, {"web", 70, 14}, {"batch", 55, 22}],
          i <- 0..39 do
        offset = (rem(i * 17, 41) - 20) / 20 * spread + rem(i, 3) * 1.5
        %{"service" => service, "ms" => Float.round(center + offset, 1)}
      end

    [
      fixture("charts.violin",
        bind: %{"title" => "Response times", "y_label" => "Latency (ms)"},
        slots: %{
          "data" =>
            {%{"service" => %{type: :category}, "ms" => %{type: :number, unit: "ms"}}, rows}
        },
        bindings: %{"data" => %{"category" => "service", "value" => "ms"}}
      )
    ]
  end
end
