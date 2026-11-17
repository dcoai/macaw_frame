defmodule Macaw.Frame.Charts.Parallel do
  @moduledoc """
  `charts.parallel` (spec/13 §7.1), a second-cut chart: parallel coordinates, a polyline
  per row through its `dimensions` (a `many` role), each dimension a band along `x` with
  its own scale up `y`. The rows are folded long by macaw_data's `fold`, and the `parallel`
  spatial step (`Macaw.Frame.Transforms.Parallel`) places each reading through its
  dimension's scale, its domain the dimension's `extent` (macaw_data's), or with
  `normalize: "zero"` that extent widened to zero; the `polyline` kind draws one line per
  row's declared identity. `normalize` applies to every dimension: the step takes one
  (decision, macaw_frame#89). New in the second cut.

      iex> Macaw.Frame.Charts.Parallel.id()
      "charts.parallel"
  """

  use Macaw.Frame.Catalog.Build,
    id: "charts.parallel",
    doc: "Parallel coordinates: each row as a line across its dimensions, each on its own scale."

  @doc "Its parameters (spec/13 §3, §7.1)."
  @impl Macaw.Frame.Catalog
  @spec parameters() :: [{String.t(), map()}]
  def parameters do
    conventions("Parallel coordinates", %{top: 30, right: 30, bottom: 20, left: 30}, [
      param(
        "normalize",
        {:enum, ["extent", "zero"]},
        "extent",
        "each dimension's domain: its readings' extent, or that extent widened to zero"
      ),
      param("stroke_width", :number, 1.5, "a line's width"),
      param("opacity", :number, 0.7, "a line's opacity")
    ])
  end

  @doc "Its slot: `data`, its `dimensions` (many) and its declared identity `id`."
  @impl Macaw.Frame.Catalog
  @spec slots() :: %{String.t() => map()}
  def slots do
    %{
      "data" => %{
        requires: %{
          "dimensions" => role(:number, many: true),
          "id" => role([:category, :text], identity: true)
        },
        doc: "one row per item, a reading per dimension"
      }
    }
  end

  @doc "The fragment: fold and the parallel step under a polyline per item."
  @impl Macaw.Frame.Catalog
  @spec fragment() :: map()
  def fragment do
    %{
      meta: meta(),
      vars: vars(parameters()),
      slots: slot_nodes(slots()),
      styles: %{
        "parallel.line" => %{
          stroke: %{color: {:series, 1}, width: var("stroke_width"), opacity: var("opacity")}
        }
      },
      frames: %{
        "main" => %{
          kind: "cartesian",
          margin: var("margin"),
          scales: %{"x" => %{kind: :band, padding: 0}},
          axes: [%{scale: "x", side: :top, grid: true}],
          legend: legend("x", :top, %{show: false})
        }
      },
      layers: [
        %{
          kind: "polyline",
          data: %{
            slot: "data",
            steps: [
              %{"op" => "fold", "fields" => ["dimensions"]},
              %{"op" => "parallel", "normalize" => var("normalize")}
            ]
          },
          channels: %{"dimension" => "key", "value" => "y", "id" => "id"},
          style: "parallel.line"
        }
      ],
      labels: [title_label()]
    }
  end

  @doc "Its fixtures (spec/14 §1): hosts by CPU, memory, disk and latency."
  @impl Macaw.Frame.Catalog
  @spec fixtures() :: [map()]
  def fixtures do
    rows =
      for i <- 0..11 do
        %{
          "host" => "host-#{i}",
          "cpu" => 20 + rem(i * 37, 70),
          "memory" => 2 + rem(i * 5, 14),
          "disk" => 100 + rem(i * 211, 800),
          "latency" => 10 + rem(i * 23, 90)
        }
      end

    [
      fixture("charts.parallel",
        bind: %{"title" => "Hosts"},
        slots: %{
          "data" =>
            {%{
               "host" => %{type: :text, identity: true},
               "cpu" => %{type: :number},
               "memory" => %{type: :number},
               "disk" => %{type: :number},
               "latency" => %{type: :number}
             }, rows}
        },
        bindings: %{
          "data" => %{"dimensions" => ["cpu", "memory", "disk", "latency"], "id" => "host"}
        }
      )
    ]
  end
end
