defmodule Macaw.Frame.Charts.Sparkline do
  @moduledoc """
  `charts.sparkline` (spec/13 §4.14): the Sparkline component's document
  (`Macaw.Frame.Sparkline`, spec/01 §6): a furnitureless line with an optional area under
  it, a dot at the newest reading and a rule at the field's declared target, broken at
  gaps, named by the bound field's label and summarized by its first, last, least and
  greatest readings.

      iex> Macaw.Frame.Charts.Sparkline.id()
      "charts.sparkline"
  """

  use Macaw.Frame.Catalog.Build,
    id: "charts.sparkline",
    doc: "A sparkline: a small furnitureless line of one series, its newest reading marked."

  alias Macaw.Frame.Fact

  @doc "Its parameters (spec/13 §3, §4.14)."
  @impl Macaw.Frame.Catalog
  @spec parameters() :: [{String.t(), map()}]
  def parameters do
    conventions("Sparkline", %{top: 2, right: 3, bottom: 2, left: 1}, [
      param(
        "x_scale",
        {:enum, ["time", "linear"]},
        "time",
        "the x scale's kind, by the bound x field's type"
      ),
      param("fill", :boolean, false, "an area under the line"),
      param("stroke_width", :number, 1.5, "the line's width"),
      param("last_point", :boolean, true, "a dot at the newest reading"),
      param("band", :boolean, false, "a rule at the y field's declared target")
    ])
  end

  @doc "Its slot: `data`, an `x` and a `y` (spec/13 §4.14)."
  @impl Macaw.Frame.Catalog
  @spec slots() :: %{String.t() => map()}
  def slots do
    %{
      "data" => %{
        requires: %{"x" => role([:time, :number], window: true), "y" => role(:number)},
        doc: "the readings"
      }
    }
  end

  @doc "The fragment: a line, its optional area, newest point and target rule, no furniture."
  @impl Macaw.Frame.Catalog
  @spec fragment() :: map()
  def fragment do
    channels = %{"x" => "x", "y" => "y"}

    %{
      meta: meta(),
      vars: vars(parameters()),
      slots: slot_nodes(slots()),
      styles: %{
        "sparkline.trace" => %{stroke: %{color: {:series, 1}, width: var("stroke_width")}},
        "sparkline.fill" => %{fill: %{color: {:series, 1}, opacity: 0.2}, stroke: :none},
        "sparkline.last" => %{fill: {:series, 1}, stroke: :none},
        "sparkline.target" => ["muted", %{stroke: %{dash: [2, 2], width: 1}}]
      },
      frames: %{
        "main" => %{
          kind: "cartesian",
          margin: var("margin"),
          scales: %{"x" => %{kind: var("x_scale")}, "y" => %{kind: :linear}},
          legend: legend("y", :top, %{show: false})
        }
      },
      layers: [
        %{
          kind: "area",
          data: "data",
          channels: channels,
          style: "sparkline.fill",
          show: var("fill")
        },
        %{kind: "line", data: "data", channels: channels, style: "sparkline.trace"},
        %{
          kind: "circle",
          data: %{slot: "data", steps: [%{"op" => "take", "n" => 1}]},
          channels: channels,
          options: %{radius: 2},
          style: "sparkline.last",
          show: var("last_point")
        },
        %{
          kind: "rule",
          data: %{slot: "data", steps: [%{"op" => "take", "n" => 1}]},
          channels: %{"y" => %Fact{slot: "data", field: "y", key: :target}},
          style: "sparkline.target",
          show: var("band")
        }
      ],
      labels: [title_label()]
    }
  end

  @doc "Its fixtures (spec/14 §1): an hour of a latency with a declared target."
  @impl Macaw.Frame.Catalog
  @spec fixtures() :: [map()]
  def fixtures do
    rows =
      for i <- 0..59 do
        %{
          "at" => DateTime.add(t0(), i * 60),
          "p50" => Float.round(20 + 8 * :math.sin(i / 4) + rem(i, 3) * 1.0, 2)
        }
      end

    [
      fixture("charts.sparkline",
        bind: %{"title" => "p50", "fill" => true, "band" => true},
        slots: %{
          "data" =>
            {%{
               "at" => %{type: :time, window: true},
               "p50" => %{type: :number, unit: "ms", label: "p50", target: 25}
             }, rows}
        },
        bindings: %{"data" => %{"x" => "at", "y" => "p50"}}
      )
    ]
  end
end
