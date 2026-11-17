defmodule Macaw.Frame.Charts.Density do
  @moduledoc """
  `charts.density` (spec/13 §7.1), a second-cut chart: a kernel density estimate of a
  number's readings, one filled area per series. The estimate is macaw_data's `density`
  operation (macaw_data#309), grouped by `series` when it is bound, never the frame's:
  the area reads its `value` and `density` columns as `x` and `y`. New in the second cut.

      iex> Macaw.Frame.Charts.Density.id()
      "charts.density"
  """

  use Macaw.Frame.Catalog.Build,
    id: "charts.density",
    doc: "A density plot: the estimated distribution of a number's readings, an area per series."

  @doc "Its parameters (spec/13 §3, §7.1)."
  @impl Macaw.Frame.Catalog
  @spec parameters() :: [{String.t(), map()}]
  def parameters do
    conventions("Density plot", cartesian_margin(), [
      param("bandwidth", :number, nil, "the kernel's bandwidth; Scott's rule when nil"),
      param("fill_opacity", :number, 0.35, "an area's opacity"),
      param("x_label", :text, nil, "the x axis title; none when nil")
    ])
  end

  @doc "Its slot: `data`, a `value` and an optional `series`."
  @impl Macaw.Frame.Catalog
  @spec slots() :: %{String.t() => map()}
  def slots do
    %{
      "data" => %{
        requires: %{
          "value" => role(:number),
          "series" => role([:category, :text], optional: true)
        },
        doc: "one row per reading"
      }
    }
  end

  @doc false
  # A layer over the `density` step of the `data` slot's `field` grouped by `by`, at the
  # `bandwidth` parameter (spec/13 §7.1), as two layers shown by it: Scott's rule is the
  # step's own default, so a nil bandwidth draws the layer whose step leaves the option
  # out. A choice stands for a value, never for a whole step, so it can't drop the option.
  def estimated(layer, field, by) do
    step = %{"op" => "density", "field" => field, "by" => by, "n" => 64}
    # The hidden layer still validates: its bandwidth holds a stand-in while nil.
    given = choose("bandwidth", %{nil => 1, :else => var("bandwidth")})

    [
      Map.merge(layer, %{
        data: %{slot: "data", steps: [step]},
        show: choose("bandwidth", %{nil => true, :else => false})
      }),
      Map.merge(layer, %{
        data: %{slot: "data", steps: [Map.put(step, "bandwidth", given)]},
        show: choose("bandwidth", %{nil => false, :else => true})
      })
    ]
  end

  @doc "The fragment: macaw_data's density by series under an area and its edge."
  @impl Macaw.Frame.Catalog
  @spec fragment() :: map()
  def fragment do
    channels = %{"x" => "value", "y" => "density", "series" => "series"}

    %{
      meta: meta(),
      vars: vars(parameters()),
      slots: slot_nodes(slots()),
      styles: %{
        "density.fill" => %{
          fill: %{color: {:series, 1}, opacity: var("fill_opacity")},
          stroke: :none,
          curve: %{type: :monotone_x}
        },
        "density.edge" => %{
          stroke: %{color: {:series, 1}, width: 1.5},
          curve: %{type: :monotone_x}
        }
      },
      frames: %{
        "main" => %{
          kind: "cartesian",
          margin: var("margin"),
          scales: %{
            "x" => %{kind: :linear, nice: true},
            "y" => %{kind: :linear, domain: [0, :auto]},
            "color" => %{kind: :ordinal}
          },
          axes: [%{scale: "x", side: :bottom}, %{scale: "y", side: :left, ticks: 4}],
          legend: legend("color", :top, %{min_entries: 2})
        }
      },
      layers:
        estimated(%{kind: "area", channels: channels, style: "density.fill"}, "value", "series") ++
          estimated(%{kind: "line", channels: channels, style: "density.edge"}, "value", "series"),
      labels: [title_label(), axis_label("x", "x_label")]
    }
  end

  @doc "Its fixtures (spec/14 §1): two services' response times."
  @impl Macaw.Frame.Catalog
  @spec fixtures() :: [map()]
  def fixtures do
    [
      fixture("charts.density",
        bind: %{"title" => "Response times", "x_label" => "Latency (ms)"},
        slots: %{"data" => readings()},
        bindings: %{"data" => %{"value" => "ms", "series" => "service"}}
      )
    ]
  end

  @doc false
  # Two services' readings, `{schema fields, rows}`: a fast narrow one and a slow wide one.
  def readings do
    rows =
      for {service, center, spread} <- [{"api", 40, 6}, {"web", 70, 14}], i <- 0..39 do
        # A deterministic spread: a folded index around the center.
        offset = (rem(i * 17, 41) - 20) / 20 * spread + rem(i, 3) * 1.5
        %{"service" => service, "ms" => Float.round(center + offset, 1)}
      end

    {%{"service" => %{type: :category}, "ms" => %{type: :number, unit: "ms"}}, rows}
  end
end
