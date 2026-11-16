defmodule Macaw.Draw.Geo.Tiles do
  @moduledoc """
  The arithmetic of a slippy-map basemap (spec/09 §7, visualize #475), copied from
  visualize's `Visualize.Geo.Tiles`: whether a projection has tiles, the zoom level whose
  256-pixel tiles match it, the tiles covering a plot, where each goes in plot pixels, and
  the values of its address.

  **It never fetches anything, and a tile is an asset, never data.** The tile layer kind
  declares a proxy route whose URL template is the design's; for each tile `cover/3`
  answers, the Frame asks `Macaw.Component.Proxy.path(component, "tiles",
  Tiles.values(tile, subdomains))` for the same-origin path an `<image href>` uses, in
  every output it writes (§7.5). visualize's `url/3`, which put a provider's URL in the
  page, is not carried over.

      iex> alias Macaw.Draw.Geo.{Projection, Tiles}
      iex> {:ok, p} = Projection.new(:mercator, scale: 256 / (2 * :math.pi()), translate: {128, 128})
      iex> Tiles.zoom(p)
      0
      iex> {:ok, [tile]} = Tiles.cover(p, {256, 256})
      iex> {tile.z, tile.x, tile.y, Float.round(tile.left, 6), Float.round(tile.size, 6)}
      {0, 0, 0, 0.0, 256.0}
      iex> Tiles.values(tile, ["a", "b"])
      %{"s" => "a", "x" => "0", "y" => "0", "z" => "0"}
  """

  alias Macaw.Draw.Geo.{Options, Projection}
  alias Macaw.Draw.Scale.Check

  @tile 256

  @typedoc "One tile of the covering set: its address and its square in plot pixels."
  @type tile :: %{
          z: non_neg_integer(),
          x: non_neg_integer(),
          y: non_neg_integer(),
          left: float(),
          top: float(),
          size: float()
        }

  @typedoc "A refusal: faults with their paths."
  @type error :: {:error, [Macaw.Layers.Fault.t()]}

  @doc """
  `:ok` when the projection is tile-aligned (spec/09 §7.1): `:mercator`, a zero center
  latitude, no tilt and no roll; else `{:error, reason}`, checked in that order.

      iex> {:ok, o} = Macaw.Draw.Geo.Projection.new(:orthographic)
      iex> Macaw.Draw.Geo.Tiles.aligned(o)
      {:error, {:type, :orthographic}}
  """
  @spec aligned(Projection.t()) :: :ok | {:error, {:type, atom()} | :center | :rotate} | error
  def aligned(%Projection{type: type}) when type != :mercator, do: {:error, {:type, type}}
  def aligned(%Projection{center: {_lon, lat}}) when lat != 0, do: {:error, :center}

  def aligned(%Projection{rotate: {_lambda, phi, gamma}}) when phi != 0 or gamma != 0,
    do: {:error, :rotate}

  def aligned(%Projection{}), do: :ok
  def aligned(_proj), do: Check.bad(:projection)

  @doc """
  The zoom level whose 256-pixel tiles are nearest the projection's scale (spec/09 §7.2):
  `round(log2(2πk / 256))`, half away from zero, clamped to `[0, max_zoom]`. Option
  `max_zoom` (a non-negative integer, `19`).
  """
  @spec zoom(Projection.t(), keyword() | map()) :: non_neg_integer() | error
  def zoom(proj, opts \\ [])

  def zoom(%Projection{scale: k}, opts) do
    with {:ok, %{max_zoom: max_zoom}} <- read(opts, [:max_zoom]), do: level(k, max_zoom)
  end

  def zoom(_proj, _opts), do: Check.bad(:projection)

  defp level(k, max_zoom) do
    z = round(:math.log2(world(k) / @tile))
    z |> max(0) |> min(max_zoom)
  end

  @doc """
  The tiles covering a plot of `{width, height}` pixels (spec/09 §7.3), in row-then-column
  order: `{:ok, tiles}`, each with its wrapped column `x`, its row `y` and its square in
  plot pixels; `{:error, reason}` of `aligned/1` for a projection that has no tiles, and
  `{:error, {:too_many_tiles, n}}` for a cover of more than `max_tiles`. Options
  `max_zoom` (`19`) and `max_tiles` (a positive integer, `1024`, decision 8).
  """
  @spec cover(Projection.t(), {number(), number()}, keyword() | map()) ::
          {:ok, [tile()]}
          | {:error, {:type, atom()} | :center | :rotate}
          | {:error, {:too_many_tiles, pos_integer() | :unbounded}}
          | error
  def cover(proj, size, opts \\ [])

  def cover(%Projection{} = proj, {width, height}, opts)
      when is_number(width) and is_number(height) and width >= 0 and height >= 0 do
    with {:ok, %{max_zoom: max_zoom, max_tiles: max_tiles}} <- read(opts, [:max_zoom, :max_tiles]),
         :ok <- aligned(proj) do
      z = level(proj.scale, max_zoom)
      n = Integer.pow(2, z)
      w = world(proj.scale)
      t = w / n
      covered(z, n, t, origin(proj, w), {width, height}, max_tiles)
    end
  end

  def cover(proj, _size, _opts) when is_struct(proj, Projection),
    do: {:error, [{[1], {:type, :size}}]}

  def cover(_proj, _size, _opts), do: Check.bad(:projection)

  # A tile smaller than a 1e-100th of a pixel: the plot would hold more tiles than any
  # count, and dividing by it could leave the floats.
  defp covered(_z, _n, t, _origin, _size, _max_tiles) when t < 1.0e-100,
    do: {:error, {:too_many_tiles, :unbounded}}

  defp covered(z, n, t, {x0, y0}, {width, height}, max_tiles) do
    {c0, c1} = {floor(-x0 / t), ceil((width - x0) / t) - 1}
    {r0, r1} = {max(0, floor(-y0 / t)), min(n - 1, ceil((height - y0) / t) - 1)}
    count = max(0, c1 - c0 + 1) * max(0, r1 - r0 + 1)

    if count > max_tiles do
      {:error, {:too_many_tiles, count}}
    else
      {:ok,
       for j <- r0..r1//1, i <- c0..c1//1 do
         %{z: z, x: Integer.mod(i, n), y: j, left: x0 + i * t, top: y0 + j * t, size: t}
       end}
    end
  end

  @doc """
  The values the proxy route's placeholders take for a tile (spec/09 §7.4): `"z"`, `"x"`
  (wrapped) and `"y"` as decimal integers, and, when `subdomains` is non-empty, `"s"`,
  `subdomains[rem(x + y, n)]` (Leaflet's rule, decision 9).
  """
  @spec values(%{z: integer(), x: integer(), y: integer()}, [String.t()]) ::
          %{String.t() => String.t()} | error
  def values(%{z: z, x: x, y: y}, subdomains)
      when is_integer(z) and is_integer(x) and is_integer(y) and is_list(subdomains) do
    address = %{
      "z" => Integer.to_string(z),
      "x" => Integer.to_string(x),
      "y" => Integer.to_string(y)
    }

    case subdomains do
      [] -> address
      _ -> Map.put(address, "s", Enum.at(subdomains, Integer.mod(x + y, length(subdomains))))
    end
  end

  def values(tile, subdomains) do
    tile? =
      match?(%{z: z, x: x, y: y} when is_integer(z) and is_integer(x) and is_integer(y), tile)

    {:error,
     if(tile?, do: [], else: [{[], {:type, :tile}}]) ++
       if(is_list(subdomains), do: [], else: [{[1], {:type, :list}}])}
  end

  @doc """
  What the tile layer kind runs when its document compiles (spec/09 §7.4): `:ok`, or
  every fault of the template at once: `{[:subdomains], :required}` for `{s}` with no
  subdomains, `{[:url], {:placeholder, name}}` for a placeholder other than `{z}`, `{x}`,
  `{y}` and `{s}`. Every other character is the provider's own and is not read here.
  """
  @spec check_template(String.t(), [String.t()]) :: :ok | error
  def check_template(template, subdomains) when is_binary(template) and is_list(subdomains) do
    names = placeholders(template, [])

    faults =
      for(name <- Enum.uniq(names), name not in ~w(z x y s), do: {[:url], {:placeholder, name}}) ++
        if("s" in names and subdomains == [], do: [{[:subdomains], :required}], else: [])

    if faults == [], do: :ok, else: {:error, Macaw.Layers.Fault.sort(faults)}
  end

  def check_template(template, subdomains),
    do: Check.types([{template, :string}, {subdomains, :list}])

  # The names between braces, in order.
  defp placeholders(text, acc) do
    case :binary.split(text, "{") do
      [_before, rest] ->
        case :binary.split(rest, "}") do
          [name, after_] -> placeholders(after_, [name | acc])
          [_unclosed] -> Enum.reverse(acc)
        end

      [_none] ->
        Enum.reverse(acc)
    end
  end

  defp read(opts, keys) do
    table = [
      {:max_zoom, 19, &Options.non_negative_integer/1},
      {:max_tiles, 1024, &Options.positive_integer/1}
    ]

    Options.read(opts, Enum.filter(table, &(elem(&1, 0) in keys)))
  end

  # The world's width in plot pixels: one radian of longitude is `k` pixels (§7.2).
  defp world(k), do: 2 * :math.pi() * k

  # The plot pixel of the world's top-left corner, longitude −180° and the latitude whose
  # Mercator ordinate is π (§7.3): the central meridian is the rotation's lambda plus the
  # center's longitude.
  defp origin(%Projection{translate: {tx, ty}, center: {lon, _}, rotate: {lambda, _, _}}, w) do
    m = lambda + lon
    {tx - w * (m + 180) / 360, ty - w / 2}
  end
end
