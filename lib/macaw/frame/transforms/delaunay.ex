defmodule Macaw.Frame.Transforms.Delaunay do
  @moduledoc """
  The `delaunay` step (spec/04 §7.2): the Delaunay triangulation of the pixel points
  `fields: [x, y]`, by `Macaw.Draw.Geo.Delaunay` (`needs: [:frame]`). A row with a `nil`
  or non-numeric coordinate is dropped. `output: "triangles"` answers one row per
  triangle, `index`, `vertices` (its three input rows) and its `path`; `"hull"` one row,
  the closed hull's `path`, or none for fewer than three hull points.
  """
  @behaviour Macaw.Data.Transform

  alias Macaw.Data.Operations.Option
  alias Macaw.Draw.Geo.Delaunay
  alias Macaw.Frame.Transforms

  @impl true
  def name, do: "delaunay"

  @doc "What the frame is called when a data layer's rows are laid out by this step (spec/11 §2.2)."
  @spec phrase() :: String.t()
  def phrase, do: "triangulation"

  @impl true
  def options do
    [
      {"fields", %Option{type: {:pair, :field}, required: true, doc: "the x and y columns"}},
      {"output",
       %Option{type: {:enum, [:triangles, :hull]}, default: :triangles, doc: "the rows answered"}}
    ]
  end

  @impl true
  def needs, do: [:frame]

  @impl true
  def outputs(%{"output" => :hull}, _columns), do: [{"path", :term}]

  def outputs(_node, _columns),
    do: [{"index", :number}, {"vertices", :term}, {"path", :term}]

  @impl true
  def run(%{"fields" => [x, y]} = node, table, _context) do
    {rows, points} = located(table, x, y)

    case Delaunay.new(points) do
      %Delaunay{} = delaunay ->
        case Delaunay.columns(delaunay, node["output"], rows) do
          %{} = layout -> Transforms.table(outputs(node, []), layout)
          {:error, faults} -> Transforms.fault(faults, %{})
        end

      {:error, faults} ->
        Transforms.fault(faults, %{})
    end
  end

  @doc false
  # The rows with both coordinates numbers, and their points, in order.
  @spec located(Macaw.Data.Table.t(), term(), term()) ::
          {[non_neg_integer()], [{number(), number()}]}
  def located(table, x, y) do
    table
    |> Transforms.values(x)
    |> Transforms.points(Transforms.values(table, y))
    |> Enum.with_index()
    |> Enum.reject(fn {point, _row} -> is_nil(point) end)
    |> Enum.map(fn {point, row} -> {row, point} end)
    |> Enum.unzip()
  end
end
