defmodule Macaw.Frame.Charts.Gauge do
  @moduledoc """
  `charts.gauge` (spec/13 §4.10): three status zones with their glyphs, a fill to the
  reading and a needle at the newest row over the sweep, the reading labeled with its
  unit; `polarity` reverses the zones. Copied from the gallery's `Examples.Charts.GaugeChart`
  (`examples/lib/examples/charts/gauge_chart.ex`). The zones come from the parameters, not
  a slot: each is a `rect` at constant edges over the slot's newest row, its role's glyph
  written as its label at its middle, so the zones read in grayscale.

      iex> Macaw.Frame.Charts.Gauge.id()
      "charts.gauge"
  """

  use Macaw.Frame.Catalog.Build,
    id: "charts.gauge",
    doc: "A gauge: the newest reading as a needle over good, warning and bad zones."

  # Each role's glyph (macaw_layers 04: `Macaw.Layers.Theme.cue/1`) as text.
  @glyphs %{"good" => "●", "warning" => "▲", "bad" => "✕"}

  @doc "Its parameters (spec/13 §3, §4.10)."
  @impl Macaw.Frame.Catalog
  @spec parameters() :: [{String.t(), map()}]
  def parameters do
    conventions("Gauge", %{top: 20, right: 20, bottom: 20, left: 20}, [
      param("min", :number, 0, "the dial's lowest reading"),
      param("max", :number, 100, "the dial's highest reading"),
      param("start", :number, -120, "the dial's start, degrees clockwise from 12 o'clock"),
      param("sweep", :number, 240, "the dial's sweep, in degrees"),
      param("warning_at", :number, 60, "where the warning zone starts, in the reading's units"),
      param("bad_at", :number, 85, "where the bad zone starts"),
      param(
        "polarity",
        {:enum, ["higher_is_better", "lower_is_better"]},
        "lower_is_better",
        "which end of the dial is good"
      ),
      param("unit", :string, "", "the reading's unit, after the value"),
      param("ticks", :integer, 5, "the dial's tick count")
    ])
  end

  @doc "Its slot: `data`, one `value`; the newest row is the reading."
  @impl Macaw.Frame.Catalog
  @spec slots() :: %{String.t() => map()}
  def slots, do: %{"data" => %{requires: %{"value" => role(:number)}, doc: "the readings"}}

  @doc "The fragment: a polar frame of the zones, the fill and the needle."
  @impl Macaw.Frame.Catalog
  @spec fragment() :: map()
  def fragment do
    newest = %{slot: "data", steps: [%{"op" => "take", "n" => 1}]}

    %{
      meta: meta(),
      vars: vars(parameters()),
      slots: slot_nodes(slots()),
      styles: %{
        "gauge.zone" => %{opacity: 0.35},
        "gauge.glyph" => %{fill: {:contrast, :under}, font: %{size: 14}},
        "gauge.fill" => %{fill: {:series, 1}, opacity: 0.8},
        "gauge.needle" => %{
          fill: {:color, "text"},
          stroke: %{color: {:color, "background"}, width: 1}
        },
        "gauge.reading" => %{font: %{size: 20, weight: :bold}},
        "gauge.dial" => "axis"
      },
      frames: %{
        "main" => %{
          kind: "polar",
          margin: var("margin"),
          scales: %{
            "angle" => %{
              kind: :linear,
              domain: [var("min"), var("max")],
              start: var("start"),
              sweep: var("sweep")
            },
            "r" => %{kind: :linear, domain: [0, 1]},
            "color" => %{
              kind: :threshold,
              domain: [var("warning_at"), var("bad_at")],
              range: {:ramp, "status"},
              polarity: var("polarity")
            }
          },
          axes: [
            %{
              scale: "angle",
              side: :bottom,
              ticks: var("ticks"),
              radius: 0.85,
              unit: var("unit"),
              style: "gauge.dial"
            }
          ],
          legend: legend("color", :top, %{show: false})
        }
      },
      layers: [
        zone(newest, "min", "warning_at", "good", "bad"),
        zone(newest, "warning_at", "bad_at", "warning", "warning"),
        zone(newest, "bad_at", "max", "bad", "good"),
        %{
          kind: "rect",
          data: newest,
          channels: %{"x0" => var("min"), "x1" => "value", "y0" => 0.55, "y1" => 0.68},
          style: "gauge.fill"
        },
        %{
          kind: "needle",
          data: newest,
          channels: %{"x" => "value", "y" => 0.8},
          options: %{width: 8, tail: 14, hub: 7},
          style: "gauge.needle",
          label: %{text: "\#{field(value)}\#{var(unit)}", dr: 30, style: "gauge.reading"}
        }
      ],
      labels: [title_label()]
    }
  end

  # A zone from `from` to `to` in the role it has when lower is better, `reversed` its role
  # when higher is.
  defp zone(data, from, to, role, reversed) do
    role = choose("polarity", %{"higher_is_better" => reversed, :else => role})

    %{
      kind: "rect",
      data: data,
      channels: %{"x0" => var(from), "x1" => var(to), "y0" => 0.7, "y1" => 0.85},
      style: [role, "gauge.zone"],
      label: %{
        text: glyph(from),
        anchor: :middle,
        style: "gauge.glyph"
      }
    }
  end

  defp glyph(from) do
    {lower, higher} =
      case from do
        "min" -> {"good", "bad"}
        "warning_at" -> {"warning", "warning"}
        "bad_at" -> {"bad", "good"}
      end

    choose("polarity", %{"higher_is_better" => @glyphs[higher], :else => @glyphs[lower]})
  end

  @doc "Its fixtures (spec/14 §1): the gallery's gauge, a load reading of 72 percent."
  @impl Macaw.Frame.Catalog
  @spec fixtures() :: [map()]
  def fixtures do
    rows =
      for {v, i} <- Enum.with_index([40, 55, 72]),
          do: %{"at" => DateTime.add(t0(), i * 60), "load" => v}

    [
      fixture("charts.gauge",
        bind: %{"title" => "CPU load", "unit" => "%"},
        slots: %{
          "data" => {%{"at" => %{type: :time, window: true}, "load" => %{type: :number}}, rows}
        },
        bindings: %{"data" => %{"value" => "load"}}
      )
    ]
  end
end
