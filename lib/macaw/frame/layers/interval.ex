defmodule Macaw.Frame.Layers.Interval do
  @moduledoc """
  The `interval` kind (spec/04 §5.1): an error bar per row, new in the second cut.

  | Channel | Role, family | Types | |
  |---|---|---|---|
  | `x` | position, `x` | time, number, category | one of `x`, `y` |
  | `lo`, `hi` | position, `y` (`x` across) | number | req |
  | `y` | position, `y` | number, category | one of `x`, `y` |
  | `series` | series | category, text, number | |

  Options: `cap` (`6`, the caps' width in pixels). Parts: `stroke`. Paint: `stroke`. One
  group per row: a line from `lo` to `hi` at `x` with a cap across each end. Given `y`
  instead of `x` it draws across: `lo` and `hi` are then positions along `x`, which the
  model's table reads as it reads `x0` and `x1` (`Macaw.Frame.Layer.Channel.read_as/3`).
  Needs no statistic. Anchor: the bar's `hi` end. Budget: `w`. Summary: "error bar chart".
  """

  use Macaw.Frame.Layer

  alias Macaw.Data.Operations.Option
  alias Macaw.Draw.IR.Element
  alias Macaw.Frame.Layer.{Channel, Draw, Read, Summary}

  @impl true
  def name, do: :interval

  @impl true
  def channels,
    do: [
      Channel.new("x",
        required: {:one_of, ["x", "y"]},
        family: "x",
        types: [:time, :number, :category]
      ),
      Channel.new("lo", required: true, family: "y", types: [:number]),
      Channel.new("hi", required: true, family: "y", types: [:number]),
      Channel.new("y",
        required: {:one_of, ["x", "y"]},
        family: "y",
        types: [:number, :category]
      ),
      Channel.new("series", role: :series)
    ]

  @impl true
  def options,
    do: [{"cap", %Option{type: {:number, 0, 1000}, default: 6, doc: "the caps' width"}}]

  @impl true
  def models, do: [:cartesian]

  @impl true
  def paint, do: :stroke

  @impl true
  def summary(layer, table, model) do
    at = if across?(layer), do: "y", else: "x"
    Summary.of(layer, table, model, "error bar chart", nil, [at, "lo", "hi"], where: at)
  end

  @impl true
  def draw(%{} = layer, %Macaw.Data.Table{} = table, model) do
    ctx = Draw.context(layer, table, model)
    read = Read.pixels(layer, table, model)
    cap = number(layer["options"]["cap"], 6) / 2
    across? = across?(layer)
    at = if across?, do: "y", else: "x"

    children =
      for {i, p, lo, hi, s} <- Read.zip(read, [at, "lo", "hi", "series"], [at, "lo", "hi"]) do
        lines =
          if across?,
            do: [
              Element.line(lo, p, hi, p),
              Element.line(lo, p - cap, lo, p + cap),
              Element.line(hi, p - cap, hi, p + cap)
            ],
            else: [
              Element.line(p, lo, p, hi),
              Element.line(p - cap, lo, p + cap, lo),
              Element.line(p - cap, hi, p + cap, hi)
            ]

        anchor = if across?, do: {hi, p}, else: {p, hi}

        %{
          element: Element.group(lines, style: %{class: "interval"}),
          row: i,
          series: s,
          anchor: anchor
        }
      end

    Draw.group(ctx, children)
  end

  def draw(_layer, _table, _model), do: {:error, [{[], {:type, :layer}}]}

  # An interval given `y` and no `x` draws across.
  defp across?(layer) do
    channels = Map.get(layer, "channels") || %{}
    Map.has_key?(channels, "y") and not Map.has_key?(channels, "x")
  end

  defp number(n, _default) when is_number(n), do: n
  defp number(_n, default), do: default
end
