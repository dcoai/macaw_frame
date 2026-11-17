defmodule Macaw.Frame.Charts.Line do
  @moduledoc """
  `charts.line` (spec/13 §4.1): one line per series through the `x` scale its `x_scale`
  parameter names, points on demand, axis titles when given, and a legend only from two
  series. Copied from visualize's `Visualize.Chart.Presets.line_chart/1` and
  `Visualize.Components.line_chart/1`: the `x` scale its first datum chose is the
  `x_scale` parameter, its accessors a slot's roles, its colors theme roles.

      iex> Macaw.Frame.Charts.Line.id()
      "charts.line"
  """

  use Macaw.Frame.Catalog.Build,
    id: "charts.line",
    doc:
      "A line chart: one line per series over time, numbers or categories, with optional points."

  @curves ~w(linear step step_before step_after basis cardinal catmull_rom monotone_x monotone_y natural)

  @doc "The curve names a series chart's `curve` parameter takes."
  @spec curves() :: [String.t(), ...]
  def curves, do: @curves

  @doc "Its parameters (spec/13 §3, §4.1)."
  @impl Macaw.Frame.Catalog
  @spec parameters() :: [{String.t(), map()}]
  def parameters do
    conventions("Line chart", cartesian_margin(), [
      param(
        "x_scale",
        {:enum, ["time", "linear", "band"]},
        "time",
        "the x scale's kind; it must match the bound x field's type"
      ),
      param("curve", {:enum, @curves}, "linear", "the line's interpolation"),
      param("stroke_width", :number, 2, "the line's width"),
      param("show_points", :boolean, false, "draw a point at every reading"),
      param("point_radius", :number, 4, "a point's radius"),
      param("x_label", :text, nil, "the x axis title; none when nil"),
      param("y_label", :text, nil, "the y axis title; none when nil"),
      param("y_zero", :boolean, false, "start the y domain at zero")
    ])
  end

  @doc "Its slot: `data`, with `x`, `y` and an optional `series` (spec/13 §4.1)."
  @impl Macaw.Frame.Catalog
  @spec slots() :: %{String.t() => map()}
  def slots do
    %{
      "data" => %{
        requires: %{
          "x" => role([:time, :number, :category], window: true),
          "y" => role(:number),
          "series" => role([:category, :text], optional: true)
        },
        doc: "the readings, one row each"
      }
    }
  end

  @doc "The fragment: a cartesian frame of one line layer and its optional points."
  @impl Macaw.Frame.Catalog
  @spec fragment() :: map()
  def fragment do
    channels = %{"x" => "x", "y" => "y", "series" => "series"}

    %{
      meta: meta(),
      vars: vars(parameters()),
      slots: slot_nodes(slots()),
      styles: %{
        "line.trace" => %{
          stroke: %{color: {:series, 1}, width: var("stroke_width")},
          curve: %{type: var("curve")}
        },
        "line.point" => %{fill: {:series, 1}, stroke: :none}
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
            "y" => %{
              kind: :linear,
              domain: choose("y_zero", %{true => [0, :auto], :else => :auto})
            },
            "color" => %{kind: :ordinal}
          },
          axes: [%{scale: "x", side: :bottom}, %{scale: "y", side: :left}],
          legend: legend("color", :top, %{min_entries: 2})
        }
      },
      layers: [
        %{kind: "line", data: "data", channels: channels, style: "line.trace"},
        %{
          kind: "circle",
          data: "data",
          channels: channels,
          options: %{radius: var("point_radius")},
          style: "line.point",
          show: var("show_points")
        }
      ],
      labels: [title_label(), axis_label("x", "x_label"), axis_label("y", "y_label")]
    }
  end

  @doc "Its fixtures (spec/14 §1)."
  @impl Macaw.Frame.Catalog
  @spec fixtures() :: [map()]
  def fixtures do
    rows =
      for host <- ["web-1", "web-2"], i <- 0..23 do
        phase = if host == "web-1", do: 0, else: 1.3

        %{
          "at" => DateTime.add(t0(), i * 900),
          "load" => Float.round(40 + 25 * :math.sin(i / 4 + phase), 2),
          "host" => host
        }
      end

    fields = %{
      "at" => %{type: :time, window: true},
      "load" => %{type: :number},
      "host" => %{type: :category}
    }

    bind = %{
      "title" => "CPU",
      "curve" => "monotone_x",
      "show_points" => true,
      "y_label" => "Load (%)"
    }

    bindings = %{"data" => %{"x" => "at", "y" => "load", "series" => "host"}}

    [
      fixture("charts.line", bind: bind, slots: %{"data" => {fields, rows}}, bindings: bindings),
      # The kit's `:token` pair: equal settings, other data.
      fixture("charts.line other data",
        bind: bind,
        slots: %{"data" => {fields, Enum.map(rows, &Map.update!(&1, "load", fn v -> v / 2 end))}},
        bindings: bindings
      )
    ]
  end
end
