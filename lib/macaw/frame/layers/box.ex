defmodule Macaw.Frame.Layers.Box do
  @moduledoc """
  The `box` kind (spec/04 §5.1): a box plot's box per row, new in the second cut.

  | Channel | Role, family | Types | |
  |---|---|---|---|
  | `x` | position, `x` | category | req |
  | `q1`, `median`, `q3` | position, `y` | number | req |
  | `lo`, `hi` | position, `y` | number | |
  | `series` | series | category, text, number | |

  Options: `width` (`1`, the share of the band the box spans). Parts: `fill`, `stroke`.
  Paint: `fill`. One group per row: a box from `q1` to `q3` across the band, the median
  line across it, and whiskers to `lo` and `hi` with caps half the box's width, each where
  given. The statistic is never the kind's: `q1`, `median`, `q3`, `lo` and `hi` are read
  from columns, the `box` aggregate's (macaw_data#309); its outliers are a `symbol` layer
  over the step's outlier output. Anchor: the box's center. Extent: its width. Budget:
  `ceil(w / 2)`. Summary: "box plot", extremes over `median`.
  """

  use Macaw.Frame.Layer

  alias Macaw.Data.Operations.Option
  alias Macaw.Draw.IR.Element
  alias Macaw.Frame.Layer.{Budget, Channel, Draw, Read, Summary}
  alias Macaw.Frame.Layers.Bands

  @impl true
  def name, do: :box

  @impl true
  def channels do
    y = [family: "y", types: [:number]]

    [
      Channel.new("x", required: true, family: "x", types: [:category]),
      Channel.new("q1", [required: true] ++ y),
      Channel.new("median", [required: true] ++ y),
      Channel.new("q3", [required: true] ++ y),
      Channel.new("lo", y),
      Channel.new("hi", y),
      Channel.new("series", role: :series)
    ]
  end

  @impl true
  def options,
    do: [
      {"width",
       %Option{type: {:number, 0, 1}, default: 1, doc: "the share of the band the box spans"}}
    ]

  @impl true
  def models, do: [:cartesian]

  @impl true
  def paint, do: :fill

  @impl true
  def closed?, do: true

  @impl true
  def budget(_layer, width), do: Budget.hint(:bars, width)

  @impl true
  def extent(%{extent: w}, _at), do: w
  def extent(_element, _at), do: :none

  @impl true
  def summary(layer, table, model),
    do: Summary.of(layer, table, model, "box plot", "median", ["x", "q1", "median", "q3"])

  @impl true
  def draw(%{} = layer, %Macaw.Data.Table{} = table, model) do
    ctx = Draw.context(layer, table, model)
    read = Read.pixels(layer, table, model)
    share = number(layer["options"]["width"], 1)
    half = Bands.width(layer, model, "x", __MODULE__) * share / 2

    children =
      for {i, x, q1, median, q3, lo, hi, s} <-
            Read.zip(
              read,
              ["x", "q1", "median", "q3", "lo", "hi", "series"],
              ["x", "q1", "median", "q3"]
            ) do
        top = min(q1, q3)
        height = abs(q3 - q1)
        line = %{stroke: :current_color, stroke_width: 1}

        whiskers =
          for from <- [lo, hi], is_number(from) do
            # A whisker reaches the box's nearer end.
            to = if abs(from - q1) <= abs(from - q3), do: q1, else: q3

            [
              Element.line(x, from, x, to, line),
              Element.line(x - half / 2, from, x + half / 2, from, line)
            ]
          end

        box = Element.rect(x - half, top, 2 * half, height, %{})
        center = Element.line(x - half, median, x + half, median, %{line | stroke_width: 2})

        %{
          element: Element.group(List.flatten(whiskers) ++ [box, center], style: %{class: "box"}),
          row: i,
          series: s,
          anchor: {x, median},
          extent: 2 * half
        }
      end

    Draw.group(ctx, children)
  end

  def draw(_layer, _table, _model), do: {:error, [{[], {:type, :layer}}]}

  defp number(n, _default) when is_number(n), do: n
  defp number(_n, default), do: default
end
