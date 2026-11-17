defmodule Macaw.Frame.Layers.Violin do
  @moduledoc """
  The `violin` kind (spec/04 §5.1): a mirrored area per category, new in the second cut.

  | Channel | Role, family | Types | |
  |---|---|---|---|
  | `x` | position, `x` | category | req |
  | `y` | position, `y` | number | req |
  | `density` | size (pixels before scaling) | number | req |
  | `series` | series | category, text, number | |

  Options: `width` (`1`, the share of the band the widest violin spans). Parts: `fill`,
  `stroke`. Paint: `fill`. The rows are a density estimate's points, the `density`
  operation's (macaw_data#309), never the kind's own: each category's rows, in `y` order,
  draw one closed path mirrored about the band's center, its half-width at each point the
  point's density scaled to the band, so the densest point of the layer spans the band.
  The path is keyed by its category's first row. Budget: `4 × w`. Summary: "violin plot".
  """

  use Macaw.Frame.Layer

  alias Macaw.Data.Operations.Option
  alias Macaw.Draw.IR.{Element, Path}
  alias Macaw.Frame.Layer.{Budget, Channel, Draw, Read, Summary}
  alias Macaw.Frame.Layers.Bands

  @impl true
  def name, do: :violin

  @impl true
  def channels,
    do: [
      Channel.new("x", required: true, family: "x", types: [:category]),
      Channel.new("y", required: true, family: "y", types: [:number]),
      Channel.new("density", required: true, role: :size, types: [:number]),
      Channel.new("series", role: :series)
    ]

  @impl true
  def options,
    do: [
      {"width",
       %Option{type: {:number, 0, 1}, default: 1, doc: "the share of the band at the densest"}}
    ]

  @impl true
  def models, do: [:cartesian]

  @impl true
  def paint, do: :fill

  @impl true
  def closed?, do: true

  @impl true
  def budget(_layer, width), do: Budget.hint(:continuous, width)

  @impl true
  def summary(layer, table, model),
    do: Summary.of(layer, table, model, "violin plot", "y", ["x", "y", "density"])

  @impl true
  def draw(%{} = layer, %Macaw.Data.Table{} = table, model) do
    ctx = Draw.context(layer, table, model)
    read = Read.pixels(layer, table, model)
    share = number(layer["options"]["width"], 1)
    half = Bands.width(layer, model, "x", __MODULE__) * share / 2
    points = Read.zip(read, ["x", "y", "density", "series"], ["x", "y", "density"])
    densest = points |> Enum.map(&abs(elem(&1, 3))) |> Enum.max(fn -> 0 end)
    scale = if densest > 0, do: half / densest, else: 0

    children =
      points
      |> Enum.group_by(&elem(&1, 1))
      |> Enum.sort_by(fn {_x, [first | _]} -> elem(first, 0) end)
      |> Enum.map(fn {x, rows} ->
        {first, _x, _y, _d, s} = hd(rows)
        rows = Enum.sort_by(rows, &elem(&1, 2))
        right = for {_i, _x, y, d, _s} <- rows, do: {x + abs(d) * scale, y}
        left = for {_i, _x, y, d, _s} <- Enum.reverse(rows), do: {x - abs(d) * scale, y}

        %{
          element: Element.path(outline(right ++ left)),
          row: first,
          series: s,
          anchor: {x, rows |> hd() |> elem(2)}
        }
      end)

    Draw.group(ctx, children)
  end

  def draw(_layer, _table, _model), do: {:error, [{[], {:type, :layer}}]}

  defp outline([{x, y} | rest]) do
    rest
    |> Enum.reduce(Path.move_to(Path.new(), x, y), fn {px, py}, path ->
      Path.line_to(path, px, py)
    end)
    |> Path.close()
  end

  defp number(n, _default) when is_number(n), do: n
  defp number(_n, default), do: default
end
