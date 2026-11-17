defmodule Macaw.Frame.Transforms.Hexbin do
  @moduledoc """
  The `hexbin` step (spec/04 §7.2): the pixel points `fields: [x, y]` binned into hexagons
  of `radius` (`20`), by `Macaw.Draw.Layout.Hexbin` (`needs: [:frame]`: pixel binning is
  spatial, spec/05 §5.3). A row with a `nil` or non-numeric coordinate is dropped.
  `output: "cells"` answers one row per non-empty cell, `x`, `y`, `count` and its hexagon's
  `path`; `"points"` one row per binned input row, its columns with its cell's `cx`, `cy`
  and `count`.
  """
  @behaviour Macaw.Data.Transform

  alias Macaw.Data.Operations
  alias Macaw.Data.Operations.Option
  alias Macaw.Draw.Layout.Hexbin
  alias Macaw.Frame.Transforms

  @impl true
  def name, do: "hexbin"

  @doc "What the frame is called when a data layer's rows are laid out by this step (spec/11 §2.2)."
  @spec phrase() :: String.t()
  def phrase, do: "hexbin chart"

  @impl true
  def options do
    [
      {"fields", %Option{type: {:pair, :field}, required: true, doc: "the x and y columns"}},
      {"radius", %Option{type: :positive, default: 20, doc: "the hexagons' radius in pixels"}},
      {"output",
       %Option{type: {:enum, [:cells, :points]}, default: :cells, doc: "the rows answered"}}
    ]
  end

  @impl true
  def needs, do: [:frame]

  @impl true
  def outputs(%{"output" => :points}, columns), do: Transforms.merged(columns, added())

  def outputs(_node, _columns),
    do: [{"x", :number}, {"y", :number}, {"count", :number}, {"path", :term}]

  defp added, do: [{"cx", :number}, {"cy", :number}, {"count", :number}]

  @impl true
  def run(%{"fields" => [x, y], "radius" => radius} = node, table, _context) do
    points = Transforms.points(Transforms.values(table, x), Transforms.values(table, y))

    with {:ok, cells} <- binned(points, radius) do
      case {node["output"], Hexbin.columns(cells, node["output"], radius)} do
        {:points, %{"row" => rows} = layout} ->
          Transforms.joined(table, added(), rows, layout)

        {:cells, %{} = layout} ->
          Transforms.table(outputs(node, Operations.columns(table)), layout)

        {_output, {:error, faults}} ->
          Transforms.fault(faults, %{radius: "radius"})
      end
    end
  end

  # Every point, a dropped one `nil`, so a cell's members are input rows.
  defp binned(points, radius) do
    case Hexbin.bin(Enum.map(points, &(&1 || {nil, nil})), radius) do
      {:ok, cells} -> {:ok, cells}
      {:error, faults} -> Transforms.fault(faults, %{radius: "radius"})
    end
  end
end
