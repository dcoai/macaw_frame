defmodule Macaw.Frame.Transforms.Parallel do
  @moduledoc """
  The `parallel` step (spec/04 §5.1, §7.1): parallel coordinates' per-dimension scales, a
  frame concern (`needs: [:frame]`), for the `polyline` kind.

  Its rows are long, one a dimension's reading (a `fold`'s output): `fields: [dimension,
  value]` (`["key", "value"]` by default). Each dimension is placed through its own
  linear scale onto the plot's height, its domain the dimension's readings' `extent`
  (`macaw_data`'s aggregate, never the step's own arithmetic), or with `normalize:
  "zero"` that extent widened to hold zero. The step adds `as` (`"y"`), the reading's
  pixel along `y`, the low end at the plot's bottom; a dimension of one reading sits at
  the middle and a `nil` or non-numeric reading places nothing (`nil`).
  """
  @behaviour Macaw.Data.Transform

  alias Macaw.Data.Operations
  alias Macaw.Data.Operations.Option
  alias Macaw.Draw.Scale
  alias Macaw.Frame.Transforms

  @impl true
  def name, do: "parallel"

  @impl true
  def options do
    [
      {"fields",
       %Option{type: {:pair, :field}, default: ["key", "value"], doc: "the dimension and value"}},
      {"normalize",
       %Option{type: {:enum, [:extent, :zero]}, default: :extent, doc: "each dimension's domain"}},
      {"as", %Option{type: :name, default: "y", doc: "the added pixel column"}}
    ]
  end

  @impl true
  def needs, do: [:frame]

  @impl true
  def outputs(node, columns), do: Transforms.merged(columns, [{as(node), :number}])

  @impl true
  def run(%{"fields" => [dimension, value]} = node, table, context) do
    with {:ok, {_w, height}} <- Transforms.size(%{}, context) do
      keys = Transforms.values(table, dimension)
      readings = Transforms.values(table, value)
      scales = scales(keys, readings, node["normalize"], height)

      placed =
        Enum.zip_with(keys, readings, fn key, reading ->
          case Map.get(scales, key) do
            nil -> nil
            _scale when not is_number(reading) -> nil
            scale -> pixel(Scale.apply(scale, reading))
          end
        end)

      rows = :lists.seq(0, Macaw.Data.Table.size(table) - 1)
      Transforms.joined(table, [{as(node), :number}], rows, %{as(node) => placed})
    end
  end

  def run(_node, _table, _context), do: {:error, {"fields", {:type, :pair}}}

  defp pixel(p) when is_number(p), do: p * 1.0
  defp pixel(_unplaced), do: nil

  defp as(node), do: to_string(Map.get(node, "as") || "y")

  # Each dimension's scale: its readings' extent (zero held with `:zero`) onto the plot's
  # height, its low end at the bottom.
  defp scales(keys, readings, normalize, height) do
    registry = Operations.registry()

    keys
    |> Enum.zip(readings)
    |> Enum.group_by(&elem(&1, 0), &elem(&1, 1))
    |> Map.new(fn {key, values} ->
      numbers = Enum.filter(values, &is_number/1)

      domain =
        case Operations.aggregate(registry, "extent", numbers, %{}) do
          {:ok, [lo, hi]} -> held(lo, hi, normalize)
          _none -> nil
        end

      {key, scale(domain, height)}
    end)
  end

  defp held(lo, hi, :zero), do: [min(lo, 0), max(hi, 0)]
  defp held(lo, hi, _extent), do: [lo, hi]

  defp scale(nil, _height), do: nil

  # One reading: the dimension's middle.
  defp scale([same, same], height), do: scale([same - 1, same + 1], height)

  defp scale(domain, height) do
    case Scale.new(:linear, domain: domain, range: [height, 0]) do
      {:ok, scale} -> scale
      {:error, _faults} -> nil
    end
  end
end
