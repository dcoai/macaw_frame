defmodule Macaw.Frame.Charts.Ridgeline do
  @moduledoc """
  `charts.ridgeline` (spec/13 §7.1), a second-cut chart: a density per series, each a ridge
  on its own baseline, the ridges stacked down the plot and overlapping by `overlap`. The
  estimate is macaw_data's `density` operation grouped by `series` (macaw_data#309), never
  the frame's. The baselines are a frame concern: the `ridge` spatial step places each
  series on a band scale down the plot's height, the series its domain, and writes each
  row's `baseline` pixel and its `top`, the baseline less the density scaled so the
  greatest density spans `1 + overlap` bands (decision, macaw_frame#96). An `area` draws
  each ridge from `y0` its baseline to `y` its top, and a `text` names each ridge at the
  left of its baseline. The x axis is the readings'; the y axis is the ridges', so it
  draws none. New in the second cut.

      iex> Macaw.Frame.Charts.Ridgeline.id()
      "charts.ridgeline"
  """

  use Macaw.Frame.Catalog.Build,
    id: "charts.ridgeline",
    doc: "A ridgeline plot: each series' distribution as a ridge on its own baseline."

  alias Macaw.Frame.Charts.Density

  @doc "Its parameters (spec/13 §3, §7.1)."
  @impl Macaw.Frame.Catalog
  @spec parameters() :: [{String.t(), map()}]
  def parameters do
    conventions("Ridgeline plot", %{top: 20, right: 20, bottom: 30, left: 72}, [
      param("overlap", :number, 1, "how far a ridge reaches into the ones above, in bands"),
      param("bandwidth", :number, nil, "the kernel's bandwidth; Scott's rule when nil"),
      param("fill_opacity", :number, 0.7, "a ridge's opacity"),
      param("x_label", :text, nil, "the x axis title; none when nil")
    ])
  end

  @doc "Its slot: `data`, a `value` and its `series`."
  @impl Macaw.Frame.Catalog
  @spec slots() :: %{String.t() => map()}
  def slots do
    %{
      "data" => %{
        requires: %{"value" => role(:number), "series" => role([:category, :text])},
        doc: "one row per reading"
      }
    }
  end

  @doc "The fragment: density by series, the ridge step, an area per ridge and its name."
  @impl Macaw.Frame.Catalog
  @spec fragment() :: map()
  def fragment do
    ridge = %{
      "op" => "ridge",
      "field" => "density",
      "by" => "series",
      "overlap" => var("overlap")
    }

    # Each ridge's first point names it: one row a series, at its baseline.
    first = %{
      "op" => "aggregate",
      "field" => "baseline",
      "fn" => "first",
      "as" => "baseline",
      "by" => "series"
    }

    %{
      meta: meta(),
      vars: vars(parameters()),
      slots: slot_nodes(slots()),
      styles: %{
        "ridgeline.ridge" => %{
          fill: %{color: {:series, 1}, opacity: var("fill_opacity")},
          stroke: %{color: {:color, "background"}, width: 1},
          curve: %{type: :monotone_x}
        },
        "ridgeline.name" => %{font: %{size: 11}, fill: {:color, "text"}}
      },
      frames: %{
        "main" => %{
          kind: "cartesian",
          margin: var("margin"),
          scales: %{
            "x" => %{kind: :linear, nice: true},
            "color" => %{kind: :ordinal}
          },
          axes: [%{scale: "x", side: :bottom}],
          legend: legend("color", :top, %{show: false})
        }
      },
      layers:
        Enum.map(
          Density.estimated(
            %{
              kind: "area",
              channels: %{"x" => "value", "y" => "top", "y0" => "baseline", "series" => "series"},
              style: "ridgeline.ridge"
            },
            "value",
            "series"
          ),
          &Map.update!(&1, :data, fn data -> %{data | steps: data.steps ++ [ridge]} end)
        ) ++
          Enum.map(
            Density.estimated(
              %{
                kind: "text",
                channels: %{"x" => {:scale, :min}, "y" => "baseline"},
                label: %{text: "\#{field(series)}", anchor: :left, dx: -2, fit: :none},
                style: "ridgeline.name"
              },
              "value",
              "series"
            ),
            &Map.update!(&1, :data, fn data -> %{data | steps: data.steps ++ [ridge, first]} end)
          ),
      labels: [title_label(), axis_label("x", "x_label")]
    }
  end

  @doc "Its fixtures (spec/14 §1): five regions' response times."
  @impl Macaw.Frame.Catalog
  @spec fixtures() :: [map()]
  def fixtures do
    rows =
      for {region, center, spread} <- [
            {"us-east", 40, 6},
            {"us-west", 52, 9},
            {"eu", 65, 12},
            {"asia", 80, 10},
            {"sa", 95, 18}
          ],
          i <- 0..39 do
        # Two folded indexes summed: a spread that gathers about its center.
        offset = (rem(i * 17, 41) - 20 + rem(i * 29, 37) - 18) / 38 * spread * 1.5
        %{"region" => region, "ms" => Float.round(center + offset, 1)}
      end

    [
      fixture("charts.ridgeline",
        bind: %{"title" => "Response times by region", "x_label" => "Latency (ms)"},
        slots: %{
          "data" =>
            {%{"region" => %{type: :category}, "ms" => %{type: :number, unit: "ms"}}, rows}
        },
        bindings: %{"data" => %{"value" => "ms", "series" => "region"}}
      )
    ]
  end
end
