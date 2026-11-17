defmodule Macaw.Frame.Transforms.Density do
  @moduledoc """
  The `density_2d` step (spec/04 §7.2, spec/05 §5.3): a two-dimensional kernel density estimate of the
  pixel points `fields: [x, y]` over the plot (or `size`), contoured, by
  `Macaw.Draw.Contour.Density` (`needs: [:frame]`). `field` weights each point (`1`
  without, and for a `nil` reading); `bandwidth` (`20`) is the kernel's standard deviation
  in pixels, `thresholds` (`20`) a count or a list of density values, `cell` (`4`) the
  grid's cell in pixels. A row with a `nil` or non-numeric coordinate is dropped. One row
  per ring of every threshold, its `value` and closed `path`.

  This is spatial work, where points land on the plot. The density of values along one
  axis (a violin, a ridgeline) is `macaw_data`'s `density`, not this: the two names never
  collide in one registry (#56).
  """
  @behaviour Macaw.Data.Transform

  alias Macaw.Data.Operations.Option
  alias Macaw.Draw.Contour.Density, as: Estimate
  alias Macaw.Frame.Transforms

  @keys %{size: "size", cell_size: "cell", bandwidth: "bandwidth", thresholds: "thresholds"}

  @impl true
  def name, do: "density_2d"

  @doc "What the frame is called when a data layer's rows are laid out by this step (spec/11 §2.2)."
  @spec phrase() :: String.t()
  def phrase, do: "density contour plot"

  @impl true
  def options do
    [
      {"fields", %Option{type: {:pair, :field}, required: true, doc: "the x and y columns"}},
      {"field", %Option{type: :field, default: nil, doc: "the column weighting each point"}},
      {"bandwidth",
       %Option{type: :positive, default: 20, doc: "the kernel's deviation in pixels"}},
      {"thresholds",
       %Option{
         type: {:one_of, [{:integer, 1}, {:list, :number}]},
         default: 20,
         doc: "a count or the density values contoured"
       }},
      {"cell", %Option{type: {:integer, 1}, default: 4, doc: "the grid's cell in pixels"}},
      {"size",
       %Option{
         type: {:pair, :number},
         default: nil,
         doc: "the [width, height] estimated over; the plot's by default"
       }}
    ]
  end

  @impl true
  def needs, do: [:frame]

  @impl true
  def outputs(_node, _columns), do: [{"value", :number}, {"path", :term}]

  @impl true
  def run(%{"fields" => [x, y]} = node, table, context) do
    weights = if node["field"], do: Transforms.values(table, node["field"])

    with {:ok, size} <- Transforms.size(node, context),
         {:ok, estimate} <- estimator(node, size),
         contours when is_list(contours) <-
           Estimate.compute(
             estimate,
             Transforms.values(table, x),
             Transforms.values(table, y),
             weights
           ) do
      case Estimate.columns(contours) do
        %{} = layout -> Transforms.table(outputs(node, []), layout)
        {:error, faults} -> Transforms.fault(faults, @keys)
      end
    else
      {:error, [_ | _] = faults} -> Transforms.fault(faults, @keys)
      {:error, fault} -> {:error, fault}
    end
  end

  defp estimator(node, size) do
    case Estimate.new(
           size: size,
           cell_size: node["cell"],
           bandwidth: node["bandwidth"],
           thresholds: node["thresholds"]
         ) do
      {:ok, estimate} -> {:ok, estimate}
      {:error, faults} -> Transforms.fault(faults, @keys)
    end
  end
end
