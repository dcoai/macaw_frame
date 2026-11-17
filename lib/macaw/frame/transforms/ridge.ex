defmodule Macaw.Frame.Transforms.Ridge do
  @moduledoc """
  The `ridge` step (spec/04 §7.1, spec/13 §7.1): a ridgeline's baselines, a frame concern
  (`needs: [:frame]`), for an `area` per series.

  Its rows are a density estimate's (`macaw_data`'s `density` by `by`): `field` is each
  point's density, `by` its series. Each series is a band of a **band scale down the
  plot's height**, its domain the series in order of first appearance (a `nil` series a
  band of its own), padding none. A ridge rises from its band's bottom by up to `1 +
  overlap` band steps, so `overlap` (`1`) of a step reaches into the bands above it; the
  band scale's range starts that far below the plot's top, so the first ridge's peak stays
  in the plot. The step adds `baseline`, the row's ridge's pixel along `y`, and `top`, the
  baseline less the density scaled so that the greatest density of every series
  (`macaw_data`'s `max`, never the step's own arithmetic) spans a ridge's height. A
  density that is no number places no `top` (`nil`). The area draws from `baseline` to
  `top`; the statistic is `macaw_data`'s.
  """
  @behaviour Macaw.Data.Transform

  alias Macaw.Data.Operations
  alias Macaw.Data.Operations.Option
  alias Macaw.Draw.Scale
  alias Macaw.Frame.Transforms

  @impl true
  def name, do: "ridge"

  @impl true
  def options do
    [
      {"field", %Option{type: :field, required: true, doc: "each point's density"}},
      {"by", %Option{type: :field, required: true, doc: "each point's series, its ridge"}},
      {"overlap",
       %Option{
         type: {:number, 0, 10},
         default: 1,
         doc: "how far a ridge reaches into the bands above, in band steps"
       }}
    ]
  end

  @impl true
  def needs, do: [:frame]

  @impl true
  def outputs(_node, columns), do: Transforms.merged(columns, added())

  defp added, do: [{"baseline", :number}, {"top", :number}]

  @impl true
  def run(%{"field" => field, "by" => by} = node, table, context) do
    with {:ok, {_width, height}} <- Transforms.size(%{}, context) do
      densities = Transforms.values(table, field)
      series = Transforms.values(table, by)
      overlap = Map.get(node, "overlap") || 1

      bands = series |> Enum.uniq() |> Enum.with_index() |> Map.new()
      n = map_size(bands)
      band = band(n, overlap, height)
      scale = height(band, overlap, densities)

      placed =
        Enum.zip_with(series, densities, fn key, density ->
          base = baseline(band, Map.fetch!(bands, key))
          {base, top(base, density, scale)}
        end)

      layout = %{
        "baseline" => Enum.map(placed, &elem(&1, 0)),
        "top" => Enum.map(placed, &elem(&1, 1))
      }

      Transforms.joined(table, added(), :lists.seq(0, Macaw.Data.Table.size(table) - 1), layout)
    end
  end

  def run(%{"field" => _field}, _table, _context), do: {:error, {"by", :required}}
  def run(_node, _table, _context), do: {:error, {"field", :required}}

  # The series' band scale, a band an index: its range starts `overlap` steps below the
  # plot's top, so `n + overlap` steps fill the height.
  defp band(0, _overlap, _height), do: nil

  defp band(n, overlap, height) do
    reserve = height * overlap / (n + overlap)

    case Scale.new(:band, domain: Enum.to_list(0..(n - 1)), range: [reserve, height], padding: 0) do
      {:ok, scale} -> scale
      {:error, _faults} -> nil
    end
  end

  defp baseline(nil, _index), do: nil

  defp baseline(band, index) do
    case Scale.apply(band, index) do
      start when is_number(start) -> (start + Scale.bandwidth(band)) * 1.0
      _unplaced -> nil
    end
  end

  # Pixels a unit of density: a ridge's height over the greatest density.
  defp height(nil, _overlap, _densities), do: nil

  defp height(band, overlap, densities) do
    numbers = Enum.filter(densities, &is_number/1)

    case Operations.aggregate(Operations.registry(), "max", numbers, %{}) do
      {:ok, max} when is_number(max) and max > 0 -> Scale.bandwidth(band) * (1 + overlap) / max
      _none -> nil
    end
  end

  defp top(base, density, scale)
       when is_number(base) and is_number(density) and is_number(scale),
       do: base - density * scale

  defp top(base, _density, nil) when is_number(base), do: base
  defp top(_base, _density, _scale), do: nil
end
