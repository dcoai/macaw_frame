defmodule Macaw.Frame.Charts.Candlestick do
  @moduledoc """
  `charts.candlestick` (spec/13 §7.1), a second-cut chart: a candle per interval, its body
  from the interval's first price to its last and its wick from the least to the greatest.
  The candles are macaw_data's (macaw_data#336): the `bucket` step adds each reading's
  interval start over the `t` window field, and `aggregate(fn: ["first", "max", "min",
  "last"], by: "bucket")` makes one row an interval holding its open, high, low and close.
  The `candle` kind draws them, a rise in the theme's `good` and a fall in its `bad`, each
  with its glyph; `style: "ohlc"` draws ticks instead of bodies. The frame computes no
  statistic. New in the second cut.

      iex> Macaw.Frame.Charts.Candlestick.id()
      "charts.candlestick"
  """

  use Macaw.Frame.Catalog.Build,
    id: "charts.candlestick",
    doc: "A candlestick chart: each interval's open, high, low and close."

  @doc "Its parameters (spec/13 §3, §7.1)."
  @impl Macaw.Frame.Catalog
  @spec parameters() :: [{String.t(), map()}]
  def parameters do
    conventions("Candlestick chart", %{top: 20, right: 20, bottom: 30, left: 64}, [
      param("interval", :text, "1d", ~s(each candle's span: "15m", "1h", "1d", "1w")),
      param(
        "style",
        {:enum, ["candle", "ohlc"]},
        "candle",
        "a body from open to close, or open and close ticks on a bar"
      ),
      param("y_label", :text, nil, "the y axis title; none when nil")
    ])
  end

  @doc "Its slot: `data`, a `t` (the window field) and its `price`."
  @impl Macaw.Frame.Catalog
  @spec slots() :: %{String.t() => map()}
  def slots do
    %{
      "data" => %{
        requires: %{"t" => role(:time, window: true), "price" => role(:number)},
        doc: "one row per trade or reading, in time order"
      }
    }
  end

  @doc "The fragment: bucket and one aggregate of four statistics under the candle kind."
  @impl Macaw.Frame.Catalog
  @spec fragment() :: map()
  def fragment do
    %{
      meta: meta(),
      vars: vars(parameters()),
      slots: slot_nodes(slots()),
      styles: %{"candlestick.candle" => %{stroke: %{width: 1}}},
      frames: %{
        "main" => %{
          kind: "cartesian",
          margin: var("margin"),
          scales: %{
            # Nice ends hold the first and last candles' bodies inside the plot.
            "x" => %{kind: :time, nice: true},
            "y" => %{kind: :linear, nice: true}
          },
          axes: [%{scale: "x", side: :bottom}, %{scale: "y", side: :left}],
          legend: legend("y", :top, %{show: false})
        }
      },
      layers: [
        %{
          kind: "candle",
          data: %{
            slot: "data",
            steps: [
              %{"op" => "bucket", "field" => "t", "every" => var("interval")},
              %{
                "op" => "aggregate",
                "field" => "price",
                "fn" => ["first", "max", "min", "last"],
                "as" => ["open", "high", "low", "close"],
                "by" => "bucket"
              }
            ]
          },
          channels: %{
            "x" => "bucket",
            "open" => "open",
            "high" => "high",
            "low" => "low",
            "close" => "close"
          },
          options: %{ohlc: choose("style", %{"ohlc" => true, :else => false})},
          style: "candlestick.candle"
        }
      ],
      labels: [title_label(), axis_label("y", "y_label")]
    }
  end

  @doc "Its fixtures (spec/14 §1): three weeks of prices every four hours, a candle a day."
  @impl Macaw.Frame.Catalog
  @spec fixtures() :: [map()]
  def fixtures do
    [
      fixture("charts.candlestick",
        bind: %{"title" => "Price by day", "y_label" => "Price"},
        slots: %{"data" => prices()},
        bindings: %{"data" => %{"t" => "t", "price" => "price"}}
      )
    ]
  end

  @doc false
  # Prices every four hours over 21 days, `{schema fields, rows}`: a deterministic walk, each day
  # rising or falling through its hours by a pattern of its own, so some days close up
  # and some down.
  def prices do
    rows =
      for step <- 0..(21 * 6 - 1) do
        hour = step * 4
        day = div(hour, 24)
        direction = Enum.at([1, -1, 1, 1, -1, -1, 1], rem(day, 7))
        noise = rem(hour * 37, 23) - 11
        swing = (rem(hour, 24) - 12) * direction

        %{
          "t" => DateTime.add(t0(), hour * 3600),
          "price" => Float.round(100 + day * 0.8 + noise * 0.25 + swing * 0.3, 2)
        }
      end

    {%{"t" => %{type: :time, window: true}, "price" => %{type: :number}}, rows}
  end
end
