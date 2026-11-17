defmodule Macaw.Frame.Test.SecondCutFixtures do
  @moduledoc """
  The second cut's chart and map kinds' fixture sets (spec/04 §3, §5.1, §5.3): one fixture
  per distinct shape of a kind's declarations and at least one per model it draws in, each
  with its SVG goldens under `test/support/golden/layers/<kind>/`. Where a kind reads a
  statistic or a spatial step's output, its fixture's rows are that operation's or step's
  answer (`density`, `parallel`), never computed here.
  """

  alias Macaw.Data.{Operations, Table}

  @margin %{top: 10, right: 10, bottom: 10, left: 10}

  @boxes [
    %{"c" => "a", "q1" => 4, "m" => 6, "q3" => 9, "lo" => 1, "hi" => 13, "s" => "p"},
    %{"c" => "b", "q1" => 6, "m" => 8, "q3" => 11, "lo" => 3, "hi" => 16, "s" => "p"},
    %{"c" => "c", "q1" => 2, "m" => 3, "q3" => 5, "lo" => nil, "hi" => nil, "s" => "q"},
    %{"c" => "z", "q1" => 2, "m" => 3, "q3" => 5, "lo" => 0, "hi" => 7, "s" => "q"}
  ]

  @candles [
    %{"t" => 1, "o" => 10, "h" => 14, "l" => 8, "c" => 12},
    %{"t" => 2, "o" => 12, "h" => 13, "l" => 7, "c" => 9},
    %{"t" => 3, "o" => 9, "h" => 9, "l" => 9, "c" => 9},
    %{"t" => 4, "o" => 9, "h" => 16, "l" => 9, "c" => 15},
    %{"t" => 6, "o" => 15, "h" => 18, "l" => nil, "c" => 14}
  ]

  @intervals [
    %{"k" => "a", "lo" => 2, "hi" => 6, "s" => "p"},
    %{"k" => "b", "lo" => 4, "hi" => 9, "s" => "p"},
    %{"k" => "c", "lo" => 1, "hi" => 3, "s" => "q"},
    %{"k" => "d", "lo" => nil, "hi" => 5, "s" => nil}
  ]

  @slopes [
    %{"a" => "before", "b" => "after", "y0" => 3, "y1" => 8, "s" => "up"},
    %{"a" => "before", "b" => "after", "y0" => 7, "y1" => 4, "s" => "down"},
    %{"a" => "before", "b" => "after", "y0" => 5, "y1" => nil, "s" => "up"}
  ]

  @ends [
    %{"x0" => 20, "y0" => 90, "x1" => 160, "y1" => 30, "v" => 2, "s" => "a"},
    %{"x0" => 40, "y0" => 40, "x1" => 120, "y1" => 100, "v" => 6, "s" => "b"},
    %{"x0" => 150, "y0" => 20, "x1" => 60, "y1" => 80, "v" => nil, "s" => "a"},
    %{"x0" => nil, "y0" => 20, "x1" => 60, "y1" => 80, "v" => 1, "s" => "b"}
  ]

  defp fixture(name, layer, model, rows, size \\ {200, 120}),
    do: %{name: name, layer: layer, model: model, rows: rows, schema: nil, size: size}

  defp cartesian(scales), do: %{kind: "cartesian", margin: @margin, scales: scales}

  @doc "A second-cut kind's fixture set, by its name."
  @spec of(String.t()) :: [map()]
  def of("box") do
    model =
      cartesian(%{
        "x" => %{kind: :band, domain: ["a", "b", "c", "z"], padding: 0.2},
        "y" => %{kind: :linear, domain: [0, 20]}
      })

    [
      fixture(
        "boxes",
        %{
          kind: "box",
          channels: %{
            "x" => "c",
            "q1" => "q1",
            "median" => "m",
            "q3" => "q3",
            "lo" => "lo",
            "hi" => "hi",
            "series" => "s"
          }
        },
        model,
        @boxes
      ),
      fixture(
        "narrow labeled",
        %{
          kind: "box",
          channels: %{"x" => "c", "q1" => "q1", "median" => "m", "q3" => "q3"},
          options: %{"width" => 0.5},
          label: %{text: "\#{field(m)}"}
        },
        model,
        @boxes
      )
    ]
  end

  def of("violin") do
    model =
      cartesian(%{
        "x" => %{kind: :band, domain: ["a", "b"], padding: 0.1},
        "y" => %{kind: :linear, domain: [0, 12]}
      })

    readings =
      for {c, values} <- [{"a", [2, 3, 3, 4, 5, 5, 6, 9]}, {"b", [5, 6, 7, 7, 8, 8, 8, 10]}],
          v <- values,
          do: %{"c" => c, "v" => v}

    {:ok, registry} = Operations.registry([])
    density = %{"op" => "density", "field" => "v", "by" => "c", "n" => 12, "extent" => [0, 12]}
    {:ok, table} = Operations.apply(registry, [density], readings)

    [
      fixture(
        "densities",
        %{
          kind: "violin",
          channels: %{"x" => "c", "y" => "value", "density" => "density", "series" => "c"}
        },
        model,
        table
      ),
      fixture(
        "narrow",
        %{
          kind: "violin",
          channels: %{"x" => "c", "y" => "value", "density" => "density"},
          options: %{"width" => 0.6}
        },
        model,
        table
      )
    ]
  end

  def of("candle") do
    model =
      cartesian(%{
        "x" => %{kind: :linear, domain: [0, 7]},
        "y" => %{kind: :linear, domain: [5, 20]}
      })

    channels = %{"x" => "t", "open" => "o", "high" => "h", "low" => "l", "close" => "c"}

    [
      fixture("candles", %{kind: "candle", channels: channels}, model, @candles),
      fixture(
        "ohlc",
        %{kind: "candle", channels: channels, options: %{"ohlc" => true, "width" => 10}},
        model,
        @candles
      )
    ]
  end

  def of("interval") do
    band = %{kind: :band, domain: ["a", "b", "c", "d"], padding: 0.3}
    linear = %{kind: :linear, domain: [0, 10]}

    [
      fixture(
        "error bars",
        %{kind: "interval", channels: %{"x" => "k", "lo" => "lo", "hi" => "hi", "series" => "s"}},
        cartesian(%{"x" => band, "y" => linear}),
        @intervals
      ),
      fixture(
        "across",
        %{kind: "interval", channels: %{"y" => "k", "lo" => "lo", "hi" => "hi"}},
        cartesian(%{"x" => linear, "y" => band}),
        @intervals
      ),
      fixture(
        "wide caps",
        %{
          kind: "interval",
          channels: %{"x" => "k", "lo" => "lo", "hi" => "hi"},
          options: %{"cap" => 14}
        },
        cartesian(%{"x" => band, "y" => linear}),
        @intervals
      )
    ]
  end

  def of("segment") do
    columns = %{kind: :band, domain: ["before", "after"]}
    linear = %{kind: :linear, domain: [0, 10]}

    pixels =
      for row <- @ends, do: Map.take(row, ["x0", "y0", "x1", "y1", "s"])

    [
      fixture(
        "slope",
        %{
          kind: "segment",
          channels: %{"x0" => "a", "y0" => "y0", "x1" => "b", "y1" => "y1", "series" => "s"}
        },
        cartesian(%{"x" => columns, "y" => linear}),
        @slopes
      ),
      fixture(
        "dumbbell",
        %{
          kind: "segment",
          channels: %{"x0" => "y0", "y0" => "a", "x1" => "y1", "y1" => "a"},
          style: %{stroke: %{width: 3}}
        },
        cartesian(%{"x" => linear, "y" => %{kind: :band, domain: ["before"]}}),
        @slopes
      ),
      fixture(
        "radial",
        %{kind: "segment", channels: %{"x0" => "y0", "y0" => 2, "x1" => "y1", "y1" => 8}},
        %{
          kind: "polar",
          margin: @margin,
          scales: %{"angle" => linear, "r" => linear}
        },
        @slopes
      ),
      fixture(
        "map",
        %{
          kind: "segment",
          channels: %{"x0" => "x0", "y0" => "y0", "x1" => "x1", "y1" => "y1", "series" => "s"}
        },
        %{kind: "geographic", projection: %{type: "mercator"}},
        pixels
      )
    ]
  end

  def of("polyline") do
    rows =
      for {id, a, b, c} <- [{"p1", 1, 30, 0.2}, {"p2", 4, 10, 0.9}, {"p3", 2, 25, nil}] do
        %{"id" => id, "a" => a, "b" => b, "c" => c}
      end

    {:ok, registry} = Operations.registry([Macaw.Frame.Package])

    steps = [
      %{"op" => "fold", "fields" => ["a", "b", "c"]},
      %{"op" => "parallel"}
    ]

    {:ok, table} =
      Operations.apply(registry, steps, rows, %{
        frame: %{width: 180, height: 100, center: [90, 50]}
      })

    model = cartesian(%{"x" => %{kind: :band, domain: ["a", "b", "c"], padding: 0}})

    [
      fixture(
        "parallel",
        %{kind: "polyline", channels: %{"dimension" => "key", "value" => "y", "id" => "id"}},
        model,
        table
      ),
      fixture(
        "curved",
        %{
          kind: "polyline",
          channels: %{"dimension" => "key", "value" => "y", "id" => "id"},
          style: %{curve: :monotone_x, stroke: %{width: 2}}
        },
        model,
        table
      )
    ]
  end

  def of("flow") do
    geographic = %{kind: "geographic", projection: %{type: "mercator"}}

    [
      fixture(
        "flows",
        %{
          kind: "flow",
          channels: %{
            "x0" => "x0",
            "y0" => "y0",
            "x1" => "x1",
            "y1" => "y1",
            "value" => "v",
            "series" => "s"
          }
        },
        geographic,
        @ends
      ),
      fixture(
        "great circles",
        %{
          kind: "flow",
          channels: %{"x0" => "x0", "y0" => "y0", "x1" => "x1", "y1" => "y1"},
          options: %{"great_circle" => true}
        },
        geographic,
        @ends
      ),
      fixture(
        "plane",
        %{
          kind: "flow",
          channels: %{"x0" => "x0", "y0" => "y0", "x1" => "x1", "y1" => "y1", "value" => "v"},
          options: %{"curvature" => -0.4, "width" => 3}
        },
        cartesian(%{
          "x" => %{kind: :linear, domain: [0, 200]},
          "y" => %{kind: :linear, domain: [0, 120]}
        }),
        @ends
      )
    ]
  end

  @doc "Every second-cut chart and map kind's name."
  @spec kinds() :: [String.t()]
  def kinds, do: ~w(box violin candle interval segment polyline flow)

  @doc false
  @spec table(map()) :: Table.t()
  def table(%{rows: %Table{} = table}), do: table
  def table(%{rows: rows}), do: rows |> Table.from() |> elem(1)
end
