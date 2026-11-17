defmodule Macaw.Frame.Charts.Heatmap do
  @moduledoc """
  `charts.heatmap` (spec/13 §4.9): a cell per row colored through a sequential or
  diverging scale, over band or continuous `x`, its legend titled on top. Copied from the
  gallery's `Examples.Charts.Heatmap` (`examples/lib/examples/charts/heatmap.ex`); whether
  `x` is a band or continuous with `x_end` is the `x_scale` parameter, since a fragment
  cannot read its bindings.

      iex> Macaw.Frame.Charts.Heatmap.id()
      "charts.heatmap"
  """

  use Macaw.Frame.Catalog.Build,
    id: "charts.heatmap",
    doc: "A heatmap: a cell per row and column, its color its value."

  @doc "Its parameters (spec/13 §3, §4.9)."
  @impl Macaw.Frame.Catalog
  @spec parameters() :: [{String.t(), map()}]
  def parameters do
    conventions("Heatmap", cartesian_margin(), [
      param("scheme", {:enum, ["sequential", "diverging"]}, "sequential", "the color scale"),
      param("legend_title", :text, "", "the legend's title"),
      param("gap", :number, 1, "the cell outline's width, in the background color"),
      param(
        "x_scale",
        {:enum, ["band", "linear"]},
        "band",
        "band over x, or linear from x to x_end"
      )
    ])
  end

  @doc "Its slot: `data`, an `x`, an optional `x_end`, a `y` and a `value`."
  @impl Macaw.Frame.Catalog
  @spec slots() :: %{String.t() => map()}
  def slots do
    %{
      "data" => %{
        requires: %{
          "x" => role([:category, :number]),
          "x_end" => role(:number, optional: true),
          "y" => role([:category, :text]),
          "value" => role(:number)
        },
        doc: "one row per cell"
      }
    }
  end

  @doc "The fragment: a rect per cell through a color scale."
  @impl Macaw.Frame.Catalog
  @spec fragment() :: map()
  def fragment do
    %{
      meta: meta(),
      vars: vars(parameters()),
      slots: slot_nodes(slots()),
      styles: %{
        "heatmap.cell" => %{stroke: %{color: {:color, "background"}, width: var("gap")}}
      },
      frames: %{
        "main" => %{
          kind: "cartesian",
          margin: var("margin"),
          scales: %{
            "x" => %{kind: var("x_scale")},
            "y" => %{kind: :band},
            "color" => %{
              kind: var("scheme"),
              domain: choose("scheme", %{"diverging" => :auto, :else => [0, :auto]})
            }
          },
          axes: [
            %{
              scale: "x",
              side: :bottom,
              ticks: choose("x_scale", %{"linear" => 6, :else => nil})
            },
            %{scale: "y", side: :left}
          ],
          legend: legend("color", :top, %{title: var("legend_title")})
        }
      },
      layers: [
        %{
          kind: "rect",
          data: "data",
          channels: %{
            "x0" => "x",
            "x1" => choose("x_scale", %{"linear" => "x_end", :else => "x"}),
            "y0" => "y",
            "y1" => "y",
            "value" => "value"
          },
          style: "heatmap.cell"
        }
      ],
      labels: [title_label()]
    }
  end

  @doc "Its fixtures (spec/14 §1): the gallery's heatmap, requests by weekday and hour."
  @impl Macaw.Frame.Catalog
  @spec fixtures() :: [map()]
  def fixtures do
    days = ~w(Mon Tue Wed Thu Fri Sat Sun)
    hours = for h <- 0..11, do: "#{String.pad_leading(Integer.to_string(h * 2), 2, "0")}h"

    rows =
      for {d, i} <- Enum.with_index(days), {h, j} <- Enum.with_index(hours) do
        busy = if i < 5, do: 1.0, else: 0.4
        v = busy * (20 + 60 * :math.exp(-:math.pow(j - 6.5, 2) / 8)) + rem(i * 13 + j * 7, 11)
        %{"day" => d, "hour" => h, "requests" => Float.round(v, 1)}
      end

    [
      fixture("charts.heatmap",
        bind: %{"title" => "Requests by hour", "legend_title" => "Requests"},
        slots: %{
          "data" =>
            {%{
               "day" => %{type: :category},
               "hour" => %{type: :category},
               "requests" => %{type: :number}
             }, rows}
        },
        bindings: %{"data" => %{"x" => "hour", "y" => "day", "value" => "requests"}}
      )
    ]
  end
end
