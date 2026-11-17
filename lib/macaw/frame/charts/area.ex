defmodule Macaw.Frame.Charts.Area do
  @moduledoc """
  `charts.area` (spec/13 §4.2): a filled area to the clamped zero baseline under its edge
  line, per series, both broken at the same gaps. Copied from visualize's
  `Visualize.Chart.Presets.area_chart/1`.

      iex> Macaw.Frame.Charts.Area.id()
      "charts.area"
  """

  use Macaw.Frame.Catalog.Build,
    id: "charts.area",
    doc: "An area chart: a filled area under each series' line, from a zero baseline."

  alias Macaw.Frame.Charts.Line

  @doc "Its parameters (spec/13 §3, §4.2)."
  @impl Macaw.Frame.Catalog
  @spec parameters() :: [{String.t(), map()}]
  def parameters do
    conventions("Area chart", cartesian_margin(), [
      param(
        "x_scale",
        {:enum, ["time", "linear", "band"]},
        "time",
        "the x scale's kind; it must match the bound x field's type"
      ),
      param("curve", {:enum, Line.curves()}, "linear", "the area's and the edge's interpolation"),
      param("stroke_width", :number, 2, "the edge line's width"),
      param("fill_opacity", :number, 0.3, "the area's opacity"),
      param("x_label", :text, nil, "the x axis title; none when nil"),
      param("y_label", :text, nil, "the y axis title; none when nil")
    ])
  end

  @doc "Its slot: as `charts.line`'s (spec/13 §4.2)."
  @impl Macaw.Frame.Catalog
  @spec slots() :: %{String.t() => map()}
  def slots, do: Line.slots()

  @doc "The fragment: an area layer and its edge line over one slot."
  @impl Macaw.Frame.Catalog
  @spec fragment() :: map()
  def fragment do
    channels = %{"x" => "x", "y" => "y", "series" => "series"}

    %{
      meta: meta(),
      vars: vars(parameters()),
      slots: slot_nodes(slots()),
      styles: %{
        "area.fill" => %{
          fill: %{color: {:series, 1}, opacity: var("fill_opacity")},
          stroke: :none,
          curve: %{type: var("curve")}
        },
        "area.edge" => %{
          stroke: %{color: {:series, 1}, width: var("stroke_width")},
          curve: %{type: var("curve")}
        }
      },
      frames: %{
        "main" => %{
          kind: "cartesian",
          margin: var("margin"),
          scales: %{
            "x" => %{
              kind: var("x_scale"),
              padding: choose("x_scale", %{"band" => 0.1, :else => 0})
            },
            "y" => %{kind: :linear, domain: [0, :auto]},
            "color" => %{kind: :ordinal}
          },
          axes: [%{scale: "x", side: :bottom}, %{scale: "y", side: :left}],
          legend: legend("color", :top, %{min_entries: 2})
        }
      },
      layers: [
        %{kind: "area", data: "data", channels: channels, style: "area.fill"},
        %{kind: "line", data: "data", channels: channels, style: "area.edge"}
      ],
      labels: [title_label(), axis_label("x", "x_label"), axis_label("y", "y_label")]
    }
  end

  @doc "Its fixtures (spec/14 §1): one series with a gap in its readings."
  @impl Macaw.Frame.Catalog
  @spec fixtures() :: [map()]
  def fixtures do
    rows =
      for i <- 0..29, i not in 12..14 do
        %{
          "at" => DateTime.add(t0(), i * 600),
          "bytes" => Float.round(30 + 12 * :math.cos(i / 5) + rem(i * 7, 5) * 1.0, 2)
        }
      end

    [
      fixture("charts.area",
        bind: %{"title" => "Throughput", "y_label" => "MB/s"},
        slots: %{
          "data" =>
            {%{
               "at" => %{type: :time, window: true},
               "bytes" => %{type: :number, continuity: 600}
             }, rows}
        },
        bindings: %{"data" => %{"x" => "at", "y" => "bytes"}}
      )
    ]
  end
end
