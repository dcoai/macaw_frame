defmodule Macaw.Frame.Charts.Slope do
  @moduledoc """
  `charts.slope` (spec/13 §7.1), a second-cut chart: an entity's `before` and `after`
  readings joined by a `segment` across two band columns, `before` on the left and `after`
  on the right, with a `text` at each end. Each row's two readings are moved under their
  columns by two macaw_data `fold`s (`before` to `k0` and `v0`, `after` to `k1` and `v1`),
  so a segment reads both ends from one row and the column bands are named by the roles;
  the frame computes nothing. A segment that rises is drawn in its series color, as one
  that falls: color is the entity's. New in the second cut.

      iex> Macaw.Frame.Charts.Slope.id()
      "charts.slope"
  """

  use Macaw.Frame.Catalog.Build,
    id: "charts.slope",
    doc: "A slope chart: each entity's change from before to after as a line between two columns."

  @doc "Its parameters (spec/13 §3, §7.1)."
  @impl Macaw.Frame.Catalog
  @spec parameters() :: [{String.t(), map()}]
  def parameters do
    conventions("Slope chart", %{top: 30, right: 110, bottom: 20, left: 110}, [
      param(
        "labels",
        {:enum, ["both", "values", "none"]},
        "both",
        "the end labels: the entity and its value, the value alone, or none"
      )
    ])
  end

  @doc "Its slot: `data`, an `entity` with its `before` and `after` readings."
  @impl Macaw.Frame.Catalog
  @spec slots() :: %{String.t() => map()}
  def slots do
    %{
      "data" => %{
        requires: %{
          "entity" => role([:category, :text]),
          "before" => role(:number),
          "after" => role(:number)
        },
        doc: "one row per entity"
      }
    }
  end

  @doc "The fragment: two folds under a segment per entity and a text at each end."
  @impl Macaw.Frame.Catalog
  @spec fragment() :: map()
  def fragment do
    data = %{
      slot: "data",
      steps: [
        %{"op" => "fold", "fields" => ["before"], "as" => ["k0", "v0"]},
        %{"op" => "fold", "fields" => ["after"], "as" => ["k1", "v1"]}
      ]
    }

    end_label = fn anchor, dx, value ->
      %{
        text:
          choose("labels", %{
            "values" => "\#{field(#{value})}",
            "none" => "",
            :else =>
              if(anchor == :left,
                do: "\#{field(entity)} \#{field(#{value})}",
                else: "\#{field(#{value})} \#{field(entity)}"
              )
          }),
        anchor: anchor,
        dx: dx,
        fit: :none
      }
    end

    %{
      meta: meta(),
      vars: vars(parameters()),
      slots: slot_nodes(slots()),
      styles: %{
        "slope.line" => %{stroke: %{color: {:series, 1}, width: 2}},
        "slope.end" => %{fill: {:series, 1}, stroke: {:color, "background"}},
        "slope.label" => %{font: %{size: 11}, fill: {:color, "text"}}
      },
      frames: %{
        "main" => %{
          kind: "cartesian",
          margin: var("margin"),
          scales: %{
            "x" => %{kind: :band, domain: ["before", "after"], padding: 0},
            "y" => %{kind: :linear, nice: true},
            "color" => %{kind: :ordinal}
          },
          axes: [%{scale: "x", side: :top, ticks: %{size_inner: 0, size_outer: 0}}],
          legend: legend("color", :top, %{show: false})
        }
      },
      layers: [
        %{
          kind: "segment",
          data: data,
          channels: %{
            "x0" => "k0",
            "y0" => "v0",
            "x1" => "k1",
            "y1" => "v1",
            "series" => "entity"
          },
          style: "slope.line"
        },
        %{
          kind: "circle",
          data: data,
          channels: %{"x" => "k0", "y" => "v0", "series" => "entity"},
          options: %{radius: 4},
          style: "slope.end"
        },
        %{
          kind: "circle",
          data: data,
          channels: %{"x" => "k1", "y" => "v1", "series" => "entity"},
          options: %{radius: 4},
          style: "slope.end"
        },
        %{
          kind: "text",
          data: data,
          channels: %{"x" => "k0", "y" => "v0"},
          label: end_label.(:left, -8, "v0"),
          style: "slope.label",
          show: choose("labels", %{"none" => false, :else => true})
        },
        %{
          kind: "text",
          data: data,
          channels: %{"x" => "k1", "y" => "v1"},
          label: end_label.(:right, 8, "v1"),
          style: "slope.label",
          show: choose("labels", %{"none" => false, :else => true})
        }
      ],
      labels: [title_label()]
    }
  end

  @doc "Its fixtures (spec/14 §1): five services' error rates before and after a release."
  @impl Macaw.Frame.Catalog
  @spec fixtures() :: [map()]
  def fixtures do
    rows =
      for {service, before, after_} <- [
            {"api", 2.4, 1.1},
            {"web", 1.8, 2.2},
            {"search", 3.5, 1.9},
            {"billing", 0.9, 0.8},
            {"mail", 1.2, 2.9}
          ],
          do: %{"service" => service, "r1" => before, "r2" => after_}

    [
      fixture("charts.slope",
        bind: %{"title" => "Error rate (%) by release"},
        slots: %{
          "data" =>
            {%{
               "service" => %{type: :category},
               "r1" => %{type: :number},
               "r2" => %{type: :number}
             }, rows}
        },
        bindings: %{"data" => %{"entity" => "service", "before" => "r1", "after" => "r2"}}
      )
    ]
  end
end
