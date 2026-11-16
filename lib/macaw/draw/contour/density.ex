defmodule Macaw.Draw.Contour.Density do
  @moduledoc """
  Two-dimensional Gaussian kernel density over pixel positions, contoured (spec/09 §12),
  copied from visualize's `Visualize.Contour.Density` and the `density` step of its
  `Visualize.Chart.Transform.Geo`.

      iex> {:ok, d} = Macaw.Draw.Contour.Density.new(size: {40, 40}, cell_size: 2, bandwidth: 4, thresholds: [0.001])
      iex> [%{value: 0.001, coordinates: [[ring]]}] = Macaw.Draw.Contour.Density.compute(d, [20], [20], nil)
      iex> hd(ring) == List.last(ring)
      true

  It is spatial work and stays in the frame: it bins where points land on the plot. The
  density of values along one axis (a violin, a ridgeline) is `macaw_data`'s `density`
  operation, not this. Points come as columns, never rows: visualize's `x/2`, `y/2` and
  `weight/2` accessors over row maps are not carried over.

  The grid has `div(w, cell_size) + 1` columns and `div(h, cell_size) + 1` rows. Each point
  adds `wt · exp(−d² / 2σ²) / 2πσ²` to every cell within `ceil(3 · bandwidth / cell_size)`
  cells of it, `σ = bandwidth / cell_size`, accumulated by cell index in point order and
  laid out as the grid once, so the estimate costs the points times the footprint plus the
  cells, never the points times the grid (D-72). Contours are traced with smoothing on and
  every coordinate multiplied by `cell_size`, so they are in pixels.
  """

  alias Macaw.Draw.Contour
  alias Macaw.Draw.Geo.Options

  defstruct width: 960, height: 500, cell_size: 4, bandwidth: 20, thresholds: 20

  @type t :: %__MODULE__{
          width: number(),
          height: number(),
          cell_size: pos_integer(),
          bandwidth: number(),
          thresholds: [number()] | pos_integer()
        }
  @typedoc "A refusal: faults with their paths."
  @type error :: {:error, [Macaw.Layers.Fault.t()]}

  @doc """
  A density estimator, its options checked at once (spec/09 §12.1): `size` (`{w, h}`
  positive, `{960, 500}`; the Frame passes the plot), `cell_size` (a positive integer, `4`),
  `bandwidth` (positive, `20`, the kernel's standard deviation in pixels) and `thresholds`
  (a list of numbers or a positive count, `20`, over density values).
  """
  @spec new(keyword() | map()) :: {:ok, t()} | error
  def new(opts \\ []) do
    with {:ok, v} <-
           Options.read(opts, [
             {:size, {960, 500}, &Options.positive_pair/1},
             {:cell_size, 4, &Options.positive_integer/1},
             {:bandwidth, 20, &Options.positive_number/1},
             {:thresholds, 20, &Contour.thresholds/1}
           ]) do
      {w, h} = v.size

      {:ok,
       %__MODULE__{
         width: w,
         height: h,
         cell_size: v.cell_size,
         bandwidth: v.bandwidth,
         thresholds: v.thresholds
       }}
    end
  end

  @doc """
  The density contours of the points `{xs[i], ys[i]}` in pixels, each weighted
  `weights[i]` (spec/09 §12.2): `weights` a list of one length with the points, or `nil`
  for weight 1 each. A point with a `nil` or non-numeric coordinate is skipped; a `nil`
  weight is 1. Lists of different lengths are `{[n], {:length, length(xs)}}` at the
  shorter's position.
  """
  @spec compute(t(), [number() | nil], [number() | nil], [number() | nil] | nil) ::
          [Contour.contour_result()] | error
  def compute(%__MODULE__{} = density, xs, ys, weights)
      when is_list(xs) and is_list(ys) and (is_list(weights) or is_nil(weights)) do
    n = length(xs)
    weights = weights || List.duplicate(1, n)

    cond do
      length(ys) != n ->
        {:error, [{[2], {:length, n}}]}

      length(weights) != n ->
        {:error, [{[3], {:length, n}}]}

      true ->
        coords =
          for {{x, y}, w} <- Enum.zip(Enum.zip(xs, ys), weights),
              is_number(x) and is_number(y),
              do: {x, y, if(is_number(w), do: w, else: 1)}

        estimate(density, coords)
    end
  end

  def compute(density, xs, ys, weights) do
    {:error,
     if(is_struct(density, __MODULE__), do: [], else: [{[], {:type, :density}}]) ++
       if(is_list(xs), do: [], else: [{[1], {:type, :list}}]) ++
       if(is_list(ys), do: [], else: [{[2], {:type, :list}}]) ++
       if(is_list(weights) or is_nil(weights), do: [], else: [{[3], {:type, :list}}])}
  end

  defp estimate(density, coords) do
    grid = compute_density_grid(coords, density)

    {:ok, contour} =
      Contour.new(
        size:
          {columns(density.width, density.cell_size), columns(density.height, density.cell_size)},
        thresholds: density.thresholds,
        smooth: true
      )

    contour |> Contour.compute(grid) |> scale_contours(density.cell_size)
  end

  # The grid's columns along a side: `div(side, cell_size) + 1`, a fractional side's whole
  # cells counted.
  defp columns(side, cell_size), do: trunc(side / cell_size) + 1

  @doc "One IR path per threshold, `%{value, path}`, every ring closed (spec/09 §12.2)."
  @spec paths([Contour.contour_result()]) ::
          [%{value: number(), path: Macaw.Draw.IR.Path.t()}] | error
  def paths(contours) when is_list(contours) do
    if Enum.all?(
         contours,
         &match?(%{value: v, coordinates: c} when is_number(v) and is_list(c), &1)
       ),
       do:
         Enum.map(contours, &%{value: &1.value, path: Contour.rings_path(&1.coordinates, true)}),
       else: {:error, [{[], {:type, :contours}}]}
  end

  def paths(_contours), do: {:error, [{[], {:type, :contours}}]}

  @doc "The density layer's columns: one row per ring of every threshold, `\"value\"` and `\"path\"` (closed)."
  @spec columns([Contour.contour_result()]) :: %{String.t() => [term()]} | error
  def columns(contours) when is_list(contours) do
    case paths(contours) do
      {:error, _} = error ->
        error

      _paths ->
        rows =
          for %{value: value, coordinates: polygons} <- contours,
              polygon <- polygons,
              do: {value, Contour.rings_path([polygon], true)}

        %{"value" => Enum.map(rows, &elem(&1, 0)), "path" => Enum.map(rows, &elem(&1, 1))}
    end
  end

  def columns(_contours), do: {:error, [{[], {:type, :contours}}]}

  # ============================================
  # Kernel Density Estimation
  # ============================================

  defp compute_density_grid(coords, density) do
    cell_size = density.cell_size
    grid_width = columns(density.width, cell_size)
    grid_height = columns(density.height, cell_size)

    grid_size = grid_width * grid_height

    # Radius of influence (3 standard deviations)
    radius = ceil(density.bandwidth * 3 / cell_size)
    bw = density.bandwidth / cell_size

    # Each point adds its contribution to the cells of its footprint only, accumulated in a
    # map keyed by cell index in point order and laid out as the grid once (D-72).
    cells =
      Enum.reduce(coords, %{}, fn {px, py, weight}, acc_grid ->
        # Convert to grid coordinates
        gx = px / cell_size
        gy = py / cell_size

        # Grid cell range to update
        x0 = max(0, floor(gx) - radius)
        x1 = min(grid_width - 1, ceil(gx) + radius)
        y0 = max(0, floor(gy) - radius)
        y1 = min(grid_height - 1, ceil(gy) + radius)

        # Add Gaussian contribution to each cell
        Enum.reduce(y0..y1//1, acc_grid, fn cy, grid_y ->
          Enum.reduce(x0..x1//1, grid_y, fn cx, grid_x ->
            # Distance from point to cell center
            dx = cx - gx
            dy = cy - gy
            d2 = dx * dx + dy * dy

            # Gaussian kernel
            k = weight * gaussian_kernel(d2, bw)

            # Update grid
            idx = cy * grid_width + cx
            Map.update(grid_x, idx, k, &(&1 + k))
          end)
        end)
      end)

    for idx <- 0..(grid_size - 1)//1, do: Map.get(cells, idx, 0.0)
  end

  # Gaussian kernel: K(u) = exp(-u²/2) / (2π)
  defp gaussian_kernel(d2, bandwidth) do
    u2 = d2 / (bandwidth * bandwidth)
    :math.exp(-u2 / 2) / (2 * :math.pi() * bandwidth * bandwidth)
  end

  defp scale_contours(contours, cell_size) do
    Enum.map(contours, fn %{coordinates: coords} = contour ->
      %{
        contour
        | coordinates:
            Enum.map(coords, fn polygon ->
              Enum.map(polygon, fn ring ->
                Enum.map(ring, fn [x, y] -> [x * cell_size, y * cell_size] end)
              end)
            end)
      }
    end)
  end
end
