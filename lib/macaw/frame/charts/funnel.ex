defmodule Macaw.Frame.Charts.Funnel do
  @moduledoc """
  `charts.funnel` (spec/13 §7.1), a second-cut chart: a stage per row, in the rows' order,
  a bar centered across the plot whose width is its value's share of the greatest stage,
  at least `neck` of the plot, labeled with its conversion share of the first stage. The
  widths and shares are the `funnel` spatial step's (`Macaw.Frame.Transforms.Funnel`, over
  macaw_data's `max`), a frame concern; the bars are `rect`s at its pixel edges along `x`
  and a band per stage along `y`. New in the second cut.

      iex> Macaw.Frame.Charts.Funnel.id()
      "charts.funnel"
  """

  use Macaw.Frame.Catalog.Build,
    id: "charts.funnel",
    doc: "A funnel: each stage's value as a centered bar, with its conversion from the first."

  @doc "Its parameters (spec/13 §3, §7.1)."
  @impl Macaw.Frame.Catalog
  @spec parameters() :: [{String.t(), map()}]
  def parameters do
    conventions("Funnel chart", %{top: 20, right: 20, bottom: 20, left: 90}, [
      param("neck", :number, 0.3, "the narrowest stage's least width, a share of the plot"),
      param("show_share", :boolean, true, "label each stage with its share of the first"),
      param("padding", :number, 0.15, "the gap between stages, a share of a stage's band")
    ])
  end

  @doc "Its slot: `data`, a `stage` and its `value`, in funnel order."
  @impl Macaw.Frame.Catalog
  @spec slots() :: %{String.t() => map()}
  def slots do
    %{
      "data" => %{
        requires: %{"stage" => role([:category, :text]), "value" => role(:number)},
        doc: "one row per stage, the first the widest"
      }
    }
  end

  @doc "The fragment: the funnel step under a rect per stage on a band per stage."
  @impl Macaw.Frame.Catalog
  @spec fragment() :: map()
  def fragment do
    %{
      meta: meta(),
      vars: vars(parameters()),
      slots: slot_nodes(slots()),
      styles: %{
        "funnel.stage" => %{fill: {:series, 1}, stroke: :none},
        "funnel.share" => %{font: %{size: 11}, fill: {:contrast, :under}}
      },
      frames: %{
        "main" => %{
          kind: "cartesian",
          margin: var("margin"),
          scales: %{"y" => %{kind: :band, padding: var("padding")}},
          axes: [%{scale: "y", side: :left, ticks: %{size_inner: 0, size_outer: 0}}],
          legend: legend("y", :top, %{show: false})
        }
      },
      layers: [
        %{
          kind: "rect",
          data: %{
            slot: "data",
            steps: [%{"op" => "funnel", "field" => "value", "neck" => var("neck")}]
          },
          channels: %{"x0" => "x0", "x1" => "x1", "y0" => "stage", "y1" => "stage"},
          style: "funnel.stage",
          label: %{
            text:
              choose("show_share", %{
                true => "\#{field(value)} (\#{field(share)})",
                :else => "\#{field(value)}"
              }),
            anchor: :middle,
            fit: :hide,
            style: "funnel.share"
          }
        }
      ],
      labels: [title_label()]
    }
  end

  @doc "Its fixtures (spec/14 §1): a sign-up funnel's five stages."
  @impl Macaw.Frame.Catalog
  @spec fixtures() :: [map()]
  def fixtures do
    rows =
      for {stage, n} <- [
            {"Visited", 12_000},
            {"Signed up", 4_800},
            {"Verified", 3_000},
            {"Subscribed", 900},
            {"Renewed", 420}
          ],
          do: %{"stage" => stage, "people" => n}

    [
      fixture("charts.funnel",
        bind: %{"title" => "Sign-ups"},
        slots: %{
          "data" => {%{"stage" => %{type: :category}, "people" => %{type: :number}}, rows}
        },
        bindings: %{"data" => %{"stage" => "stage", "value" => "people"}}
      )
    ]
  end
end
