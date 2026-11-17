defmodule Macaw.Frame.Layers.Candle do
  @moduledoc """
  The `candle` kind (spec/04 §5.1): a candlestick, or an OHLC bar, per row, new in the
  second cut.

  | Channel | Role, family | Types | |
  |---|---|---|---|
  | `x` | position, `x` | time, number | req |
  | `open`, `high`, `low`, `close` | position, `y` | number | req |

  Options: `ohlc` (`false`: ticks instead of a body), `width` (the body's width in pixels;
  by default seven tenths of the narrowest step between candles). Parts: `fill`, `stroke`.
  Paint: none of its own: a candle is the theme's `good` when it closes at or above its
  open and `bad` otherwise, each with its role's dash on its outline (`Macaw.Layers.Theme
  .cue/1`), so a rise and a fall read apart without their hues. One group per row: a wick
  from `low` to `high` and a body from `open` to `close`; with `ohlc`, a bar from `low`
  to `high` with the open's tick left and the close's right. The readings are the
  bucket's `first`, `max`, `min` and `last` (macaw_data#309), never the kind's own.
  Budget: `ceil(w / 3)`. Summary: "candlestick chart", or "OHLC chart", extremes over
  `close`.
  """

  use Macaw.Frame.Layer

  alias Macaw.Data.Operations.Option
  alias Macaw.Draw.IR.Element
  alias Macaw.Frame.Layer.{Budget, Channel, Draw, Read, Summary}
  alias Macaw.Frame.Layers.Bands
  alias Macaw.Layers.{Color, Theme}

  @impl true
  def name, do: :candle

  @impl true
  def channels do
    y = [required: true, family: "y", types: [:number]]

    [
      Channel.new("x", required: true, family: "x", types: [:time, :number]),
      Channel.new("open", y),
      Channel.new("high", y),
      Channel.new("low", y),
      Channel.new("close", y)
    ]
  end

  @impl true
  def options,
    do: [
      {"ohlc", %Option{type: :boolean, default: false, doc: "ticks instead of a body"}},
      {"width", %Option{type: :positive, default: nil, doc: "the body's width in pixels"}}
    ]

  @impl true
  def models, do: [:cartesian]

  @impl true
  def parts, do: [:fill, :stroke]

  @impl true
  def paint, do: nil

  @impl true
  def closed?, do: true

  @impl true
  def legend(_layer, _scale), do: %{fields: [], swatch: :fill}

  @impl true
  def budget(_layer, width), do: Budget.hint(:candles, width)

  @impl true
  def summary(layer, table, model) do
    word = if layer["options"]["ohlc"] == true, do: "OHLC chart", else: "candlestick chart"
    Summary.of(layer, table, model, word, "close", ["x", "open", "high", "low", "close"])
  end

  @impl true
  def draw(%{} = layer, %Macaw.Data.Table{} = table, model) do
    ctx = Draw.context(layer, table, model)
    read = Read.pixels(layer, table, model)

    rows =
      Read.zip(read, ["x", "open", "high", "low", "close"], ["x", "open", "high", "low", "close"])

    width =
      case layer["options"]["width"] do
        w when is_number(w) and w > 0 -> w
        _auto -> Bands.step(Enum.map(rows, &elem(&1, 1)), 0.7, 6)
      end

    looks = %{good: look(ctx, "good"), bad: look(ctx, "bad")}
    ohlc? = layer["options"]["ohlc"] == true

    children =
      for {i, x, open, high, low, close} <- rows do
        # A pixel `y` grows downward: a close at or above its open is at or above it.
        role = if close <= open, do: :good, else: :bad
        look = Map.fetch!(looks, role)

        parts =
          if ohlc?,
            do: ticks(x, open, high, low, close, width, look),
            else: body(x, open, high, low, close, width, look)

        %{
          element: Element.group(parts, style: %{class: "candle candle-#{role}"}),
          row: i,
          series: nil,
          anchor: {x, close},
          extent: width
        }
      end

    Draw.group(ctx, children)
  end

  def draw(_layer, _table, _model), do: {:error, [{[], {:type, :layer}}]}

  defp body(x, open, high, low, close, width, look) do
    [
      Element.line(x, high, x, low, look.stroke),
      Element.rect(x - width / 2, min(open, close), width, max(abs(close - open), 1), look.fill)
    ]
  end

  defp ticks(x, open, high, low, close, width, look) do
    [
      Element.line(x, high, x, low, look.stroke),
      Element.line(x - width / 2, open, x, open, look.stroke),
      Element.line(x, close, x + width / 2, close, look.stroke)
    ]
  end

  # A role's paint and its cue's dash, resolved once per layer.
  defp look(ctx, role) do
    color =
      case Color.resolve({:color, role}, ctx.theme, ctx.mode) do
        {:ok, %Color{} = literal} -> Color.to_css(literal)
        {:ok, written} -> written
        {:error, _faults} -> :current_color
      end

    dash =
      case Theme.cue(role) do
        {:ok, %{dash: dash}} when is_binary(dash) -> %{stroke_dasharray: dash}
        _solid -> %{}
      end

    %{
      stroke: %{stroke: color, stroke_width: 1},
      fill: Map.merge(%{fill: color, stroke: color, stroke_width: 1}, dash)
    }
  end
end
