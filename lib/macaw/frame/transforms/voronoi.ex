defmodule Macaw.Frame.Transforms.Voronoi do
  @moduledoc """
  The `voronoi` step (spec/04 §7.2): the Voronoi diagram of the pixel points
  `fields: [x, y]` bounded by the plot (or `size`), by `Macaw.Draw.Geo.Voronoi`
  (`needs: [:frame]`). A row with a `nil` or non-numeric coordinate is dropped.
  `output: "cells"` answers one row per kept input row, its columns with `index` and its
  clipped cell's `path`; `"edges"` one row per edge, `x0`, `y0`, `x1`, `y1` and its `path`.
  """
  @behaviour Macaw.Data.Transform

  alias Macaw.Data.Operations
  alias Macaw.Data.Operations.Option
  alias Macaw.Draw.Geo.Voronoi
  alias Macaw.Frame.Transforms
  alias Macaw.Frame.Transforms.Delaunay

  @impl true
  def name, do: "voronoi"

  @doc "What the frame is called when a data layer's rows are laid out by this step (spec/11 §2.2)."
  @spec phrase() :: String.t()
  def phrase, do: "Voronoi diagram"

  @impl true
  def options do
    [
      {"fields", %Option{type: {:pair, :field}, required: true, doc: "the x and y columns"}},
      {"size",
       %Option{
         type: {:pair, :number},
         default: nil,
         doc: "the [width, height] the cells are bounded by; the plot's by default"
       }},
      {"output",
       %Option{type: {:enum, [:cells, :edges]}, default: :cells, doc: "the rows answered"}}
    ]
  end

  @impl true
  def needs, do: [:frame]

  @impl true
  def outputs(%{"output" => :edges}, _columns),
    do: Enum.map(~w(x0 y0 x1 y1), &{&1, :number}) ++ [{"path", :term}]

  def outputs(_node, columns), do: Transforms.merged(columns, added())

  defp added, do: [{"index", :number}, {"path", :term}]

  @impl true
  def run(%{"fields" => [x, y]} = node, table, context) do
    {rows, points} = Delaunay.located(table, x, y)

    with {:ok, {w, h}} <- Transforms.size(node, context),
         {:ok, voronoi} <- diagram(points, {0, 0, w, h}) do
      case {node["output"], Voronoi.columns(voronoi, node["output"], rows)} do
        {:cells, %{"row" => rows} = layout} ->
          Transforms.joined(table, added(), rows, layout)

        {:edges, %{} = layout} ->
          Transforms.table(outputs(node, Operations.columns(table)), layout)

        {_output, {:error, faults}} ->
          Transforms.fault(faults, %{})
      end
    end
  end

  defp diagram(points, bounds) do
    case Voronoi.new(points, bounds) do
      {:ok, voronoi} -> {:ok, voronoi}
      {:error, faults} -> Transforms.fault(faults, %{bounds: "size"})
    end
  end
end
