defmodule Macaw.Frame.Charts.Dumbbell do
  @moduledoc """
  `charts.dumbbell` (spec/13 §7.1), a second-cut chart: each category's `from` and `to`
  readings as two circles joined by a `segment`, on a band per category. `orientation`
  lays the categories down the left (`"horizontal"`, the readings along `x`) or along the
  bottom (`"vertical"`). It needs no statistic. New in the second cut.

      iex> Macaw.Frame.Charts.Dumbbell.id()
      "charts.dumbbell"
  """

  use Macaw.Frame.Catalog.Build,
    id: "charts.dumbbell",
    doc: "A dumbbell chart: each category's two readings as dots joined by a bar."

  @doc "Its parameters (spec/13 §3, §7.1)."
  @impl Macaw.Frame.Catalog
  @spec parameters() :: [{String.t(), map()}]
  def parameters do
    conventions("Dumbbell chart", %{top: 30, right: 20, bottom: 30, left: 80}, [
      param(
        "orientation",
        {:enum, ["horizontal", "vertical"]},
        "horizontal",
        "categories down the left with readings along x, or along the bottom with readings up y"
      ),
      param("radius", :number, 6, "an end's radius"),
      param("from_label", :text, "From", "the from end's name in the legend"),
      param("to_label", :text, "To", "the to end's name in the legend")
    ])
  end

  @doc "Its slot: `data`, a `category` and its `from` and `to` readings."
  @impl Macaw.Frame.Catalog
  @spec slots() :: %{String.t() => map()}
  def slots do
    %{
      "data" => %{
        requires: %{
          "category" => role([:category, :text]),
          "from" => role(:number),
          "to" => role(:number)
        },
        doc: "one row per category"
      }
    }
  end

  @doc "The fragment: a segment and two circles per row."
  @impl Macaw.Frame.Catalog
  @spec fragment() :: map()
  def fragment do
    at = fn reading ->
      choose_channels("orientation", %{
        "vertical" => %{"x" => "category", "y" => reading},
        :else => %{"x" => reading, "y" => "category"}
      })
    end

    %{
      meta: meta(),
      vars: vars(parameters()),
      slots: slot_nodes(slots()),
      styles: %{
        "dumbbell.bar" => %{stroke: %{color: {:color, "grid"}, width: 3}},
        "dumbbell.from" => %{fill: {:series, 1}, stroke: {:color, "background"}},
        "dumbbell.to" => %{fill: {:series, 2}, stroke: {:color, "background"}}
      },
      frames: %{
        "main" => %{
          kind: "cartesian",
          margin: var("margin"),
          scales: %{
            "x" =>
              choose("orientation", %{
                "vertical" => %{kind: :band, padding: 0.4},
                :else => %{kind: :linear, nice: true}
              }),
            "y" =>
              choose("orientation", %{
                "vertical" => %{kind: :linear, nice: true},
                :else => %{kind: :band, padding: 0.4}
              }),
            "color" => %{kind: :ordinal, domain: [var("from_label"), var("to_label")]}
          },
          axes: [%{scale: "x", side: :bottom}, %{scale: "y", side: :left}],
          legend: legend("color", :top)
        }
      },
      layers: [
        %{
          kind: "segment",
          data: "data",
          channels:
            choose_channels("orientation", %{
              "vertical" => %{
                "x0" => "category",
                "x1" => "category",
                "y0" => "from",
                "y1" => "to"
              },
              :else => %{"x0" => "from", "x1" => "to", "y0" => "category", "y1" => "category"}
            }),
          style: "dumbbell.bar"
        },
        %{
          kind: "circle",
          data: "data",
          channels: at.("from"),
          options: %{radius: var("radius")},
          style: "dumbbell.from"
        },
        %{
          kind: "circle",
          data: "data",
          channels: at.("to"),
          options: %{radius: var("radius")},
          style: "dumbbell.to"
        }
      ],
      labels: [
        title_label()
      ]
    }
  end

  @doc "Its fixtures (spec/14 §1): page load times before and after a cache, by page."
  @impl Macaw.Frame.Catalog
  @spec fixtures() :: [map()]
  def fixtures do
    rows =
      for {page, before, after_} <- [
            {"/home", 1.8, 0.9},
            {"/search", 2.6, 1.4},
            {"/cart", 1.2, 1.0},
            {"/login", 0.8, 0.7},
            {"/report", 4.1, 2.2}
          ],
          do: %{"page" => page, "before" => before, "after" => after_}

    [
      fixture("charts.dumbbell",
        bind: %{
          "title" => "Load time (s)",
          "from_label" => "Before cache",
          "to_label" => "After cache"
        },
        slots: %{
          "data" =>
            {%{
               "page" => %{type: :category},
               "before" => %{type: :number, unit: "s"},
               "after" => %{type: :number, unit: "s"}
             }, rows}
        },
        bindings: %{"data" => %{"category" => "page", "from" => "before", "to" => "after"}}
      )
    ]
  end
end
