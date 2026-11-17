defmodule Macaw.Frame.Transforms.Funnel do
  @moduledoc """
  The `funnel` step (spec/04 §5.1, §7.1): a funnel's stages as centered widths across the
  plot, a frame concern (`needs: [:frame]`), drawn by a `rect` layer.

  One row a stage, in the rows' order: `field` is the stage's value. Each stage spans the
  plot's width in proportion to its value over the greatest stage's (`macaw_data`'s `max`,
  never the step's own), at least `neck` (`0`) of the width, centered: the step adds `x0`
  and `x1`, its pixel edges, and `share`, the stage's value over the first stage's, its
  conversion. A `nil` or non-numeric value places nothing (`nil`s).
  """
  @behaviour Macaw.Data.Transform

  alias Macaw.Data.Operations
  alias Macaw.Data.Operations.Option
  alias Macaw.Frame.Transforms

  @impl true
  def name, do: "funnel"

  @impl true
  def options do
    [
      {"field", %Option{type: :field, required: true, doc: "each stage's value"}},
      {"neck",
       %Option{type: {:number, 0, 1}, default: 0, doc: "the narrowest width, a share of the plot"}}
    ]
  end

  @impl true
  def needs, do: [:frame]

  @impl true
  def outputs(_node, columns), do: Transforms.merged(columns, added())

  defp added, do: [{"x0", :number}, {"x1", :number}, {"share", :number}]

  @impl true
  def run(%{"field" => field} = node, table, context) do
    with {:ok, {width, _h}} <- Transforms.size(%{}, context) do
      values = Transforms.values(table, field)
      numbers = Enum.filter(values, &is_number/1)
      neck = Map.get(node, "neck") || 0

      greatest =
        case Operations.aggregate(Operations.registry(), "max", numbers, %{}) do
          {:ok, max} when is_number(max) and max > 0 -> max
          _none -> nil
        end

      first = Enum.find(values, &is_number/1)

      spans =
        Enum.map(values, fn
          v when is_number(v) and greatest != nil ->
            w = width * max(abs(v) / greatest, neck)
            {(width - w) / 2, (width + w) / 2, share(v, first)}

          v when is_number(v) ->
            {width / 2, width / 2, share(v, first)}

          _none ->
            {nil, nil, nil}
        end)

      layout = %{
        "x0" => Enum.map(spans, &elem(&1, 0)),
        "x1" => Enum.map(spans, &elem(&1, 1)),
        "share" => Enum.map(spans, &elem(&1, 2))
      }

      Transforms.joined(table, added(), :lists.seq(0, Macaw.Data.Table.size(table) - 1), layout)
    end
  end

  def run(_node, _table, _context), do: {:error, {"field", :required}}

  defp share(_v, first) when not is_number(first) or first == 0, do: nil
  defp share(v, first), do: v / first
end
