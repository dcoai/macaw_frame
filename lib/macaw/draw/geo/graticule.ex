defmodule Macaw.Draw.Geo.Graticule do
  @moduledoc """
  The graticule, d3-geo's `geoGraticule`: meridians, parallels and their outline as
  GeoJSON that `Macaw.Draw.Geo.Path` clips and projects like any geometry (spec/09 §6).
  visualize had none; this is a port of d3-geo's `src/graticule.js`.

      iex> {:ok, g} = Macaw.Draw.Geo.Graticule.new()
      iex> g |> Macaw.Draw.Geo.Graticule.lines() |> length()
      53

  Every line is sampled every `precision` degrees, meridians as well as parallels: d3
  samples a meridian every 90° and leaves the curve to its stream's adaptive resampling,
  which `Macaw.Draw` does not have, so a meridian under a conic or an azimuthal projection
  curves as it should here (decision 3).
  """

  alias Macaw.Draw.Geo.Options
  alias Macaw.Draw.Scale.Check

  # d3's ε, in degrees here, as the graticule works in degrees.
  @epsilon 1.0e-6

  defstruct extent_major: [[-180, -90 + @epsilon], [180, 90 - @epsilon]],
            extent_minor: [[-180, -80 - @epsilon], [180, 80 + @epsilon]],
            step_major: [90, 360],
            step_minor: [10, 10],
            precision: 2.5

  @type extent :: [[number()]]
  @type t :: %__MODULE__{
          extent_major: extent(),
          extent_minor: extent(),
          step_major: [number()],
          step_minor: [number()],
          precision: number()
        }
  @typedoc "A GeoJSON geometry, string keys."
  @type geometry :: %{String.t() => term()}

  @doc """
  A graticule, its options checked at once (spec/09 §6.1): `extent_major`, `extent_minor`
  (`[[lon0, lat0], [lon1, lat1]]`, the first corner below and west of the second, else
  `{[key], :inverted}`), `step_major`, `step_minor` (`[dlon, dlat]` of positive numbers)
  and `precision` (positive, `2.5`). `extent` sets both extents and `step` the minor step,
  as d3's `extent` and `step` do; a key naming one of them alone wins over it.
  """
  @spec new(keyword() | map()) :: {:ok, t()} | {:error, [Macaw.Layers.Fault.t()]}
  def new(opts \\ []) do
    defaults = %__MODULE__{}

    with {:ok, v} <-
           Options.read(opts, [
             {:extent, nil, Options.nilable(&Options.extent/1)},
             {:extent_major, nil, Options.nilable(&Options.extent/1)},
             {:extent_minor, nil, Options.nilable(&Options.extent/1)},
             {:step, nil, Options.nilable(&step/1)},
             {:step_major, nil, Options.nilable(&step/1)},
             {:step_minor, nil, Options.nilable(&step/1)},
             {:precision, 2.5, &Options.positive_number/1}
           ]) do
      {:ok,
       %__MODULE__{
         extent_major: v.extent_major || v.extent || defaults.extent_major,
         extent_minor: v.extent_minor || v.extent || defaults.extent_minor,
         step_major: v.step_major || defaults.step_major,
         step_minor: v.step_minor || v.step || defaults.step_minor,
         precision: v.precision
       }}
    end
  end

  defp step(v) do
    case Options.positive_pair(v) do
      {:ok, {a, b}} -> {:ok, [a, b]}
      {:error, _} -> {:error, {:type, :positive_pair}}
    end
  end

  @doc """
  One `LineString` per line (spec/09 §6.2): the major meridians, the major parallels, the
  minor meridians not on a major one, and the minor parallels not on a major one, in that
  order.
  """
  @spec lines(t()) :: [geometry()] | {:error, [Macaw.Layers.Fault.t()]}
  def lines(%__MODULE__{} = g) do
    Enum.map(coordinates(g), &%{"type" => "LineString", "coordinates" => &1})
  end

  def lines(_g), do: Check.bad(:graticule)

  @doc "Every line as one `MultiLineString`: d3's `graticule()`."
  @spec multi_line(t()) :: geometry() | {:error, [Macaw.Layers.Fault.t()]}
  def multi_line(%__MODULE__{} = g),
    do: %{"type" => "MultiLineString", "coordinates" => coordinates(g)}

  def multi_line(_g), do: Check.bad(:graticule)

  @doc """
  The `Polygon` bounding the major extent: the meridian at its west edge up, the parallel
  at its north edge east, the meridian at its east edge down and the parallel at its south
  edge west, each sampled at `precision`, shared corners once.
  """
  @spec outline(t()) :: geometry() | {:error, [Macaw.Layers.Fault.t()]}
  def outline(%__MODULE__{extent_major: [[x0, y0], [x1, y1]], precision: p}) do
    ring =
      meridian(x0, y0, y1, p) ++
        tl(parallel(y1, x0, x1, p)) ++
        tl(Enum.reverse(meridian(x1, y0, y1, p))) ++
        tl(Enum.reverse(parallel(y0, x0, x1, p)))

    %{"type" => "Polygon", "coordinates" => [ring]}
  end

  def outline(_g), do: Check.bad(:graticule)

  @doc "The defaults' `multi_line/1`: d3's `geoGraticule10`."
  @spec ten() :: geometry()
  def ten, do: multi_line(%__MODULE__{})

  defp coordinates(%__MODULE__{} = g) do
    [[mx0, my0], [mx1, my1]] = g.extent_major
    [[x0, y0], [x1, y1]] = g.extent_minor
    [dmx, dmy] = g.step_major
    [dx, dy] = g.step_minor
    p = g.precision

    Enum.map(range(ceil_to(mx0, dmx), mx1, dmx), &meridian(&1, my0, my1, p)) ++
      Enum.map(range(ceil_to(my0, dmy), my1, dmy), &parallel(&1, mx0, mx1, p)) ++
      for(x <- range(ceil_to(x0, dx), x1, dx), off?(x, dmx), do: meridian(x, y0, y1, p)) ++
      for(y <- range(ceil_to(y0, dy), y1, dy), off?(y, dmy), do: parallel(y, x0, x1, p))
  end

  # JavaScript's `%` keeps the dividend's sign, as `:math.fmod/2` does.
  defp off?(v, step), do: abs(:math.fmod(v * 1.0, step * 1.0)) > @epsilon

  defp ceil_to(v, step), do: Float.ceil(v / step) * step

  # graticuleX: a meridian at `x` from `y0` to `y1`, sampled every `p`, ending on `y1`.
  defp meridian(x, y0, y1, p),
    do: Enum.map(range(y0, y1 - @epsilon, p) ++ [y1], &[x * 1.0, &1 * 1.0])

  # graticuleY: a parallel at `y` from `x0` to `x1`, sampled every `p`, ending on `x1`.
  defp parallel(y, x0, x1, p),
    do: Enum.map(range(x0, x1 - @epsilon, p) ++ [x1], &[&1 * 1.0, y * 1.0])

  # d3-array's `range(start, stop, step)`: `start + i · step` for each `i` below
  # `ceil((stop − start) / step)`.
  defp range(start, stop, step) do
    n = max(0, trunc(Float.ceil((stop - start) / step)))
    for i <- 0..(n - 1)//1, do: start + i * step
  end
end
