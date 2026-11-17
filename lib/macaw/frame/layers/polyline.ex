defmodule Macaw.Frame.Layers.Polyline do
  @moduledoc """
  The `polyline` kind (spec/04 §5.1): parallel coordinates, new in the second cut.

  | Channel | Role, family | Types | |
  |---|---|---|---|
  | `dimension` | position, `x` | category | req |
  | `value` | position, pixels (the `parallel` step's) | number | req |
  | `id` | identity, read raw | category, text, number | req |

  Parts: `stroke`, `curve`. Paint: `stroke`. One polyline per `id`, in the order its ids
  first appear, through its rows' points in dimension order: each dimension at its band's
  center along `x`, and its `value` in plot pixels as the `parallel` spatial step
  (`Macaw.Frame.Transforms.Parallel`) placed it, each dimension through its own scale, a
  frame concern. The polyline is keyed by its id's first row. Budget: `w`. Summary:
  "parallel coordinates", one item per polyline.
  """

  use Macaw.Frame.Layer

  alias Macaw.Draw.IR.{Element, Path}
  alias Macaw.Frame.Layer.{Channel, Draw, Read, Summary}

  @impl true
  def name, do: :polyline

  @impl true
  def channels,
    do: [
      Channel.new("dimension", required: true, family: "x", types: [:category]),
      Channel.new("value", required: true, types: [:number]),
      Channel.new("id",
        required: true,
        role: :series,
        types: [:category, :text, :number],
        doc: "the identity each polyline joins"
      )
    ]

  @impl true
  def options, do: []

  @impl true
  def models, do: [:cartesian]

  @impl true
  def paint, do: :stroke

  @impl true
  def summary(layer, table, model) do
    summary = Summary.of(layer, table, model, "parallel coordinates", nil, [], where: [])
    lines = lines(layer, table, model)
    rows = Enum.map(lines, &elem(&1, 0))
    %{summary | count: length(rows), reach: rows}
  end

  @impl true
  def draw(%{} = layer, %Macaw.Data.Table{} = table, model) do
    ctx = Draw.context(layer, table, model)

    children =
      for {first, points} <- lines(layer, table, model) do
        [{x, y} | rest] = points

        path =
          Enum.reduce(rest, Path.move_to(Path.new(), x, y), fn {px, py}, p ->
            Path.line_to(p, px, py)
          end)

        %{element: Element.path(path), row: first, series: nil, anchor: List.last(points)}
      end

    Draw.group(ctx, children)
  end

  def draw(_layer, _table, _model), do: {:error, [{[], {:type, :layer}}]}

  # Each id's first row and its placed points in dimension order, ids in order of first
  # appearance.
  defp lines(layer, table, model) do
    read = Read.pixels(layer, table, model)

    read
    |> Read.zip(["dimension", "value", "id"], ["dimension", "value"])
    |> Enum.reject(&is_nil(elem(&1, 3)))
    |> Enum.group_by(&elem(&1, 3))
    |> Enum.map(fn {_id, [{first, _x, _y, _id2} | _] = rows} ->
      {first, rows |> Enum.sort_by(&elem(&1, 1)) |> Enum.map(&{elem(&1, 1), elem(&1, 2)})}
    end)
    |> Enum.sort_by(&elem(&1, 0))
  end
end
