defmodule Macaw.Frame.Hooks.Crosshair do
  @moduledoc """
  The crosshair's data arrays (spec/10 §7.4), copied from visualize's
  `Visualize.Hooks.Crosshair` (its `attrs/3` and `at_resolution/3`): `FrameCrosshair` snaps
  a rule and a marker per series to the nearest x of arrays the server wrote once, so it
  serves SVG and canvas alike (visualize D-76).

  `attrs(value, layer)` answers `{:ok, attrs}` for a cartesian layer with `x` and `y`
  channels, `{:error, :not_cartesian}` for a layer of a polar, geographic, layout or
  facet frame, `{:error, :no_xy}` for one without both channels or not drawn
  (visualize raised `ArgumentError`):

  - `data-mw-xs`: the distinct x pixels, ascending, plot coordinates, **at the frame's
    resolution** (`at_resolution/3`);
  - `data-mw-ys`: one array per series parallel to them, `null` where a series has none;
  - `data-mw-plot`: `left,top,width,height`; `data-mw-size`: the frame's size;
  - `data-mw-hover` (`Macaw.Frame.Hooks.States`) and `data-mw-x` for the bus
    (`Macaw.Frame.Hit.attrs/1`).

  The arrays are read from the layer's placement, the pixel columns the realization
  placed once (`Macaw.Frame.Placements`), never from rows (spec/12 §3).
  """

  alias Macaw.Draw.IR.Path
  alias Macaw.Frame.{Hit, Placements, Value}
  alias Macaw.Frame.Hooks.States
  alias Macaw.Frame.Layer.Read

  @doc """
  The crosshair's attributes for the layer of index `layer` of `value`'s drawing; with
  `arrays: false` every attribute but `data-mw-xs` and `data-mw-ys`, reading no pixel: a
  crosshair no client has armed (spec/10 §7, visualize #1066).
  """
  @spec attrs(Value.t(), non_neg_integer(), keyword()) ::
          {:ok, [{String.t(), String.t()}]} | {:error, :not_cartesian | :no_xy}
  def attrs(value, layer, opts \\ [])

  def attrs(%Value{drawing: %{layers: layers, models: models}} = value, layer, opts)
      when is_integer(layer) and is_list(opts) do
    with %{} = drawn <- Enum.find(layers, &(&1.index == layer)) || {:error, :no_xy},
         %{} = model <- Map.fetch!(models, drawn.frame),
         :ok <- cartesian(model),
         %Read{} = read <- Placements.fetch(Placements.new(value), drawn) || {:error, :no_xy},
         :ok <- xy(read) do
      ratio = if is_number(value.context.ratio), do: value.context.ratio, else: 1
      [bx, by | _] = model.box
      {left, top} = {bx + model.margin.left, by + model.margin.top}
      {w, h} = value.context.size

      arrays =
        if Keyword.get(opts, :arrays, true) do
          {xs, ys} = arrays(read, model.plot.width, ratio)
          [{"data-mw-xs", JSON.encode!(xs)}, {"data-mw-ys", JSON.encode!(ys)}]
        else
          []
        end

      attrs =
        arrays ++
          [
            {"data-mw-plot", join([left, top, model.plot.width, model.plot.height])},
            {"data-mw-size", join([w, h])}
          ] ++
          States.attrs(value, :hover) ++
          for({"data-mw-x" = k, v} <- Hit.attrs(model), do: {k, v})

      {:ok, attrs}
    end
  end

  def attrs(_value, _layer, _opts), do: {:error, :no_xy}

  defp cartesian(%{name: :cartesian, module: module})
       when module != Macaw.Frame.Coordinates.Facet, do: :ok

  defp cartesian(_model), do: {:error, :not_cartesian}

  defp xy(read),
    do: if(Read.has?(read, "x") and Read.has?(read, "y"), do: :ok, else: {:error, :no_xy})

  # The arrays read in place from the pixel binaries the line draws from: one pass over
  # `x` and `y` keeps the distinct x at the frame's resolution with the row first holding
  # each, so a row the resolution leaves out builds no term (spec/12 §3, §5.6). A column
  # not held as a binary, or placed x that do not ascend, read as lists (`listed/3`).
  defp arrays(read, width, ratio) do
    xb = Read.binary(read, "x")
    yb = Read.binary(read, "y")
    columns = ceil(width * ratio * 1.0)

    with true <- is_binary(xb) and is_binary(yb) and ratio > 0,
         {:ok, kept} <- scan(xb, yb, 0, ratio, columns, nil, 0, [], nil, nil, []) do
      if Read.has?(read, "series"),
        do: by_series(kept, xb, yb, Read.get(read, "series")),
        else: {Enum.map(kept, &elem(&1, 0)), ys(kept, yb)}
    else
      _listed -> listed(read, width, ratio)
    end
  end

  defp ys([], _yb), do: []
  defp ys(kept, yb), do: [Enum.map(kept, fn {_x, i} -> Read.slot(yb, i) end)]

  # One pass over the rows placed in both binaries, `{x, row}` of each distinct x kept:
  # every one while there are no more than `columns`, else the column's thinning of
  # `at_resolution/3`. A placed x below the one before answers `:unsorted`.
  defp scan(
         <<x::float-little-64, xs::binary>>,
         <<_y::float-little-64, ys::binary>>,
         i,
         r,
         columns,
         last,
         n,
         all,
         before,
         current,
         acc
       ) do
    cond do
      last == nil or x > last ->
        all = if n < columns, do: [{x, i} | all], else: :over
        {before, current, acc} = step({x, i}, r, before, current, acc)
        scan(xs, ys, i + 1, r, columns, x, n + 1, all, before, current, acc)

      x == last ->
        scan(xs, ys, i + 1, r, columns, last, n, all, before, current, acc)

      true ->
        :unsorted
    end
  end

  defp scan(
         <<_x::64, xs::binary>>,
         <<_y::64, ys::binary>>,
         i,
         r,
         columns,
         last,
         n,
         all,
         b,
         c,
         acc
       ),
       do: scan(xs, ys, i + 1, r, columns, last, n, all, b, c, acc)

  defp scan(_xs, _ys, _i, _r, _columns, _last, _n, :over, before, current, acc),
    do: {:ok, :lists.reverse(settled(current, before, nil, acc))}

  defp scan(_xs, _ys, _i, _r, _columns, _last, _n, all, _before, _current, _acc),
    do: {:ok, :lists.reverse(all)}

  # The thinning's step over one new distinct x, as `thin/5` takes it.
  defp step(point, r, _before, nil, acc), do: {nil, opened(point, r), acc}

  defp step({x, _i} = point, r, before, {column, center, lo, best, distance, _hi} = current, acc) do
    case floor(x * r) do
      ^column ->
        d = abs(x - center)

        if d < distance,
          do: {before, {column, center, lo, point, d, point}, acc},
          else: {before, {column, center, lo, best, distance, point}, acc}

      next ->
        {column, opened(point, r), settled(current, before, next, acc)}
    end
  end

  defp opened({x, _i} = point, r) do
    {column, center, _lo, _best, distance, _hi} = open(x, r)
    {column, center, point, point, distance, point}
  end

  # Each series' y at each kept x, the first row of the series that holds it, with the
  # series in order of first appearance: one walk over the rows, the kept x ascending.
  defp by_series(kept, xb, yb, series) do
    xs = Enum.map(kept, &elem(&1, 0))
    {held, names} = held(xb, yb, series, xs, %{}, %{})

    ys =
      for name <- names |> Enum.sort_by(&elem(&1, 1)) |> Enum.map(&elem(&1, 0)) do
        at = Map.get(held, name, %{})
        Enum.map(xs, &Map.get(at, &1))
      end

    {xs, ys}
  end

  defp held(
         <<x::float-little-64, xs::binary>>,
         <<y::float-little-64, ys::binary>>,
         [s | series],
         kept,
         held,
         names
       ) do
    names = Map.put_new(names, s, map_size(names))
    kept = Enum.drop_while(kept, &(&1 < x))

    held =
      case kept do
        [k | _] when k == x -> Map.update(held, s, %{k => y}, &Map.put_new(&1, k, y))
        _other -> held
      end

    held(xs, ys, series, kept, held, names)
  end

  defp held(<<_x::64, xs::binary>>, <<_y::64, ys::binary>>, [_s | series], kept, held, names),
    do: held(xs, ys, series, kept, held, names)

  defp held(_xs, _ys, _series, _kept, held, names), do: {held, Enum.to_list(names)}

  # The arrays over the channels read as lists: x in any order.
  defp listed(read, width, ratio) do
    xs = Read.get(read, "x")
    ys = Read.get(read, "y")
    series = if Read.has?(read, "series"), do: Read.get(read, "series")

    {placed, names} = placed(xs, ys, series || List.duplicate(nil, length(xs)), [], %{})
    kept = placed |> Enum.map(&elem(&1, 0)) |> distinct() |> at_resolution(width, ratio)
    at = MapSet.new(kept)

    # One walk over the placed points: each kept x's y per series, the first that holds it.
    by_series =
      Enum.reduce(placed, %{}, fn {x, y, s}, acc ->
        if MapSet.member?(at, x),
          do: Map.update(acc, s, %{x => y}, &Map.put_new(&1, x, y)),
          else: acc
      end)

    ys =
      for name <- names |> Enum.sort_by(&elem(&1, 1)) |> Enum.map(&elem(&1, 0)) do
        held = Map.get(by_series, name, %{})
        Enum.map(kept, &Map.get(held, &1))
      end

    {kept, ys}
  end

  # The points with both coordinates, in order, and each series' first appearance.
  defp placed([x | xs], [y | ys], [s | series], acc, names) when is_number(x) and is_number(y),
    do: placed(xs, ys, series, [{x, y, s} | acc], Map.put_new(names, s, map_size(names)))

  defp placed([_x | xs], [_y | ys], [_s | series], acc, names),
    do: placed(xs, ys, series, acc, names)

  defp placed(_xs, _ys, _series, acc, names), do: {:lists.reverse(acc), Enum.to_list(names)}

  # Distinct values, ascending: one pass when already ascending, a sort otherwise.
  defp distinct([]), do: []
  defp distinct([x | rest] = xs), do: ascending(rest, x, [x], xs)

  defp ascending([x | rest], last, acc, xs) when x === last, do: ascending(rest, last, acc, xs)
  defp ascending([x | rest], last, acc, xs) when x > last, do: ascending(rest, x, [x | acc], xs)
  defp ascending([_x | _rest], _last, _acc, xs), do: xs |> Enum.uniq() |> Enum.sort()
  defp ascending([], _last, acc, _xs), do: :lists.reverse(acc)

  @doc """
  Distinct ascending x pixels kept at `resolution` over a plot `width` (visualize #1065,
  D-269): with more values than the plot has device-pixel columns, each column keeps the
  x nearest its center, and its lowest when the column before it holds none and its
  highest when the column after it holds none; with no more values than columns every one
  is kept.

      iex> Macaw.Frame.Hooks.Crosshair.at_resolution([0.1, 0.4, 0.6, 2.2], 1, 1)
      [0.1, 0.6, 2.2]
  """
  @spec at_resolution([number()], number(), number()) :: [number()]
  def at_resolution(xs, width, resolution)
      when is_list(xs) and is_number(width) and is_number(resolution) and resolution > 0 do
    if length(xs) <= ceil(width * resolution * 1.0), do: xs, else: thin(xs, resolution)
  end

  def at_resolution(xs, _width, _resolution), do: if(is_list(xs), do: xs, else: [])

  defp thin([], _resolution), do: []
  defp thin([x | rest], resolution), do: thin(rest, resolution, nil, open(x, resolution), [])

  defp thin(
         [x | rest],
         resolution,
         before,
         {column, center, lo, best, distance, _hi} = current,
         acc
       ) do
    case floor(x * resolution) do
      ^column ->
        d = abs(x - center)

        next =
          if d < distance,
            do: {column, center, lo, x, d, x},
            else: {column, center, lo, best, distance, x}

        thin(rest, resolution, before, next, acc)

      next ->
        acc = settled(current, before, next, acc)
        thin(rest, resolution, column, open(x, resolution), acc)
    end
  end

  defp thin([], _resolution, before, open, acc),
    do: :lists.reverse(settled(open, before, nil, acc))

  defp open(x, resolution) do
    column = floor(x * resolution)
    center = (column + 0.5) / resolution
    {column, center, x, x, abs(x - center), x}
  end

  defp settled({column, _center, lo, best, _distance, hi}, before, after_, acc) do
    acc = if before != column - 1, do: [lo | acc], else: acc
    acc = if acc == [] or best !== hd(acc), do: [best | acc], else: acc
    if after_ != column + 1 and hi !== hd(acc), do: [hi | acc], else: acc
  end

  defp join(numbers), do: Enum.map_join(numbers, ",", &Path.format_number/1)
end
