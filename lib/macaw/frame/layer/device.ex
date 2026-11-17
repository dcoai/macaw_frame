defmodule Macaw.Frame.Layer.Device do
  @moduledoc """
  Device pixels, covered points and provisional parts (spec/04 §1.12), copied from
  visualize's `Visualize.Chart.Mark.M4`, `.Covered`, `.Provisional` and `.Cut`. Each rule
  is close, not identical, to drawing every row, and each is held to the ink bound of
  visualize spec/15 §8.2 on the raster: beyond one device pixel, at most 0.08 % of the ink
  lost and 0.03 % invented.

  - **A straight line draws at its device pixels** (`m4/3`): a cartesian `line` whose
    curve is linear draws a defined run of more than `4 × w` points (`w` the plot's
    width in device pixels, `ceil(width × resolution)`) as M4 over the points already
    scaled: the first, last, lowest and highest point of each device pixel column the run
    visits. Only the path's points are reduced.
  - **A covered point is not drawn** (`covered/3`): a cartesian `circle` or `symbol`
    layer placing more than `4 × w` points leaves out a point when a later point of the
    layer stands in the same device pixel with the same glyph, size, style and series,
    and that style is fully opaque (`opaque?/1`). The point drawn last is kept.
  - **What a source has not settled is drawn provisional** (`claim/3`, `cut/2`): with a
    delivery's `served.complete_until`, a value at or after the claim is provisional; a
    path is generated whole and then cut at the claim's `x` (an `L` or `H` by
    interpolation, a cubic by de Casteljau), so no curve changes shape. A layer reads the
    claim only when its rows keep their `x` from the source (through `filter`, `take`,
    `window`, `lttb`, `m4`, `sort`, `fold`, `stack`) and its `x` is the slot's window
    field.
  """

  alias Macaw.Data.{Schema, Table}
  alias Macaw.Draw.IR.Path
  alias Macaw.Draw.Scale
  alias Macaw.Frame.Coordinates.Model
  alias Macaw.Frame.Layer.Read

  @keeping ["filter", "take", "window", "lttb", "m4", "sort", "fold", "stack"]
  @steps 40

  @typedoc "Where a reduction draws: `{left, resolution, limit}`."
  @type at :: {number(), number(), non_neg_integer()}
  @typedoc "Where to cut: the boundary's `x`, and the sign of the way time runs along `x`."
  @type cut_at :: {number(), 1 | -1}

  @doc """
  The point limit at a plot width and a resolution: `4 × ceil(width × resolution)`.

      iex> Macaw.Frame.Layer.Device.limit(100, 2)
      800
  """
  @spec limit(number(), number()) :: non_neg_integer()
  def limit(width, resolution), do: 4 * max(ceil(width * resolution), 0)

  @doc "A layer's device resolution: its context's, `1` by default."
  @spec resolution(map()) :: number()
  def resolution(layer) do
    case layer |> Map.get("context", %{}) |> Map.get(:resolution) do
      n when is_number(n) and n > 0 -> n
      _other -> 1
    end
  end

  @doc """
  Where a layer's dense drawing reduces in a model: `{left, resolution, limit}` in a
  cartesian model, `nil` in any other (every point drawn).
  """
  @spec at(map(), Model.t()) :: at() | nil
  def at(layer, %Model{name: :cartesian, plot: plot, box: [x | _], margin: margin}) do
    resolution = resolution(layer)
    {x + margin.left, resolution, limit(plot.width, resolution)}
  end

  def at(_layer, _model), do: nil

  @doc """
  Whether a layer's rows are already reduced by M4 at its device pixel columns (spec/05
  §4.3): its delivery's `served.reduced_with` is `{"m4", n}` with `n` at least
  `ceil(width × resolution)`, so it draws them without reducing again.
  """
  @spec reduced?(map(), Model.t()) :: boolean()
  def reduced?(layer, %Model{plot: %{width: width}}) do
    case layer |> Map.get("context", %{}) |> Map.get(:served, %{}) |> Map.get(:reduced_with) do
      {name, n} when is_integer(n) ->
        to_string(name) == "m4" and n >= ceil(width * resolution(layer))

      _other ->
        false
    end
  end

  def reduced?(_layer, _model), do: false

  # -- M4 ----------------------------------------------------------------------------------

  @doc """
  Each run of points `{x, y}` over the limit reduced by M4 at its device pixel columns,
  every other run as it is: the first, the lowest, the highest and the last point of each
  column the run visits, in order.
  """
  @spec m4([[{number(), number()}]], at()) :: [[{number(), number()}]]
  def m4(runs, at), do: Enum.map(runs, &run(&1, at))

  @doc "Whether any run is over the limit."
  @spec over?([[term()]], at()) :: boolean()
  def over?(runs, {_left, _resolution, limit}), do: Enum.any?(runs, &over_limit?(&1, limit))

  defp run(run, {left, resolution, limit}) do
    if over_limit?(run, limit), do: take(run, 0, visits(run, left, resolution), []), else: run
  end

  defp over_limit?(run, limit), do: match?([_ | _], Enum.drop(run, limit))

  defp visits([{x, y} | rest], left, resolution),
    do: visits(rest, 1, left, resolution, {column(x, left, resolution), 0, 0, y, 0, y, 0}, [])

  defp visits([], _at, _left, _resolution, visit, kept), do: :lists.reverse(flush(visit, kept))

  defp visits([{x, y} | rest], at, left, resolution, visit, kept) do
    c = floor((x + left) * resolution)

    case visit do
      {^c, first, low, low_y, high, high_y, _last} ->
        {low, low_y} = if y < low_y, do: {at, y}, else: {low, low_y}
        {high, high_y} = if y > high_y, do: {at, y}, else: {high, high_y}
        visits(rest, at + 1, left, resolution, {c, first, low, low_y, high, high_y, at}, kept)

      _another ->
        kept = flush(visit, kept)
        visits(rest, at + 1, left, resolution, {c, at, at, y, at, y, at}, kept)
    end
  end

  defp flush({_c, first, low, _low_y, high, _high_y, last}, kept) do
    [first, min(low, high), max(low, high), last]
    |> Enum.dedup()
    |> Enum.reduce(kept, &[&1 | &2])
  end

  defp column(x, left, resolution), do: floor((x + left) * resolution)

  defp take(_run, _at, [], acc), do: :lists.reverse(acc)
  defp take([point | rest], at, [at | kept], acc), do: take(rest, at + 1, kept, [point | acc])
  defp take([_point | rest], at, kept, acc), do: take(rest, at + 1, kept, acc)

  # -- over pixel binaries (macaw_frame#62) ------------------------------------------------

  @doc """
  The runs of a path drawn from two pixel binaries (§1.12): `{first, last}` row ranges of
  consecutive rows where both `xs` and `ys` are placed, broken at an unplaced row and
  before every row of `breaks` (ascending), in one pass over the binaries and no term a
  row.

      iex> xs = <<0.0::float-little-64, 1.0::float-little-64, 2.0::float-little-64, 3.0::float-little-64>>
      iex> ys = <<5.0::float-little-64, 0, 0, 0, 0, 0, 0, 0xF8, 0x7F, 6.0::float-little-64, 7.0::float-little-64>>
      iex> Macaw.Frame.Layer.Device.runs(xs, ys, [3])
      [{0, 0}, {2, 2}, {3, 3}]
  """
  @spec runs(binary(), binary(), [non_neg_integer()]) :: [{non_neg_integer(), non_neg_integer()}]
  def runs(xs, ys, breaks) when is_binary(xs) and is_binary(ys) and is_list(breaks) do
    count = min(byte_size(xs), byte_size(ys)) |> div(8)

    # Each binary walked alone, its match context reused, so no row allocates: the rows
    # either leaves unplaced, then the runs between them and the breaks.
    cuts =
      (unplaced(xs) ++ unplaced(ys))
      |> Enum.map(&{&1, :unplaced})
      |> Kernel.++(for i <- breaks, i < count, do: {i, :break})
      |> Enum.sort()

    cut_runs(cuts, 0, count, [])
  end

  # The rows a pixel binary leaves unplaced, by its NaN slot, never reading a float: none
  # when the binary holds no NaN's bytes anywhere, which one search answers without a pass.
  defp unplaced(pixels) do
    case :binary.match(pixels, <<0, 0, 0, 0, 0, 0, 0xF8, 0x7F>>) do
      :nomatch -> []
      _found -> unplaced(pixels, 0, [])
    end
  end

  defp unplaced(<<0, 0, 0, 0, 0, 0, 0xF8, 0x7F, rest::binary>>, i, acc),
    do: unplaced(rest, i + 1, [i | acc])

  defp unplaced(<<_slot::binary-size(8), rest::binary>>, i, acc), do: unplaced(rest, i + 1, acc)
  defp unplaced(_rest, _i, acc), do: :lists.reverse(acc)

  # The runs of placed rows from `from`, cut at each unplaced row (left out) and before each
  # break (starting a run), in order.
  defp cut_runs([], from, count, acc), do: :lists.reverse(run_to(from, count - 1, acc))

  defp cut_runs([{i, _} | cuts], from, count, acc) when i < from,
    do: cut_runs(cuts, from, count, acc)

  defp cut_runs([{i, :unplaced} | cuts], from, count, acc),
    do: cut_runs(cuts, i + 1, count, run_to(from, i - 1, acc))

  defp cut_runs([{i, :break} | cuts], from, count, acc) do
    case cuts do
      [{^i, :unplaced} | _] -> cut_runs(cuts, from, count, acc)
      _other -> cut_runs(cuts, i, count, run_to(from, i - 1, acc))
    end
  end

  defp run_to(from, to, acc) when to >= from, do: [{from, to} | acc]
  defp run_to(_from, _to, acc), do: acc

  @doc """
  The points `{x, y}` of rows `first` to `last` of two pixel binaries, each read in place:
  a run's points, `m4_slots/5`'s when the run is over the limit.
  """
  @spec points(binary(), binary(), non_neg_integer(), non_neg_integer()) :: [{float(), float()}]
  def points(xs, ys, first, last) do
    n = last - first + 1
    pairs(binary_part(xs, first * 8, n * 8), binary_part(ys, first * 8, n * 8))
  end

  defp pairs(<<x::float-little-64, xs::binary>>, <<y::float-little-64, ys::binary>>),
    do: [{x, y} | pairs(xs, ys)]

  defp pairs(_xs, _ys), do: []

  @doc """
  M4 of the run of rows `first` to `last` of two pixel binaries at its device pixel
  columns (§1.12), as `m4/2` reduces the same run's points: when the run is over the limit,
  the first, lowest, highest and last point of each column it visits, in order, read in
  one pass over the binaries; else every point.
  """
  @spec m4_slots(binary(), binary(), non_neg_integer(), non_neg_integer(), at()) ::
          [{float(), float()}]
  def m4_slots(xs, ys, first, last, {left, resolution, limit}) do
    n = last - first + 1

    if n > limit do
      xb = binary_part(xs, first * 8, n * 8)
      yb = binary_part(ys, first * 8, n * 8)

      # Two passes, each over one binary with its match context reused: the device pixel
      # columns' first rows from `x`, then each column's lowest and highest from `y`.
      starts = column_starts(xb, 0, left, resolution, nil, [])

      starts
      |> Enum.zip(tl(starts) ++ [n])
      |> Enum.flat_map(fn {a, b} -> kept(binary_part(yb, a * 8, (b - a) * 8), a, b - 1) end)
      |> Enum.map(&slot_point(xb, yb, &1))
    else
      points(xs, ys, first, last)
    end
  end

  # The rows where the device pixel column changes, the first included.
  defp column_starts(<<x::float-little-64, rest::binary>>, i, left, resolution, c, acc) do
    case floor((x + left) * resolution) do
      ^c -> column_starts(rest, i + 1, left, resolution, c, acc)
      next -> column_starts(rest, i + 1, left, resolution, next, [i | acc])
    end
  end

  defp column_starts(_rest, _i, _left, _resolution, _c, acc), do: :lists.reverse(acc)

  # A column's kept rows: its first, lowest, highest and last, in order, once each.
  defp kept(ys, first, last) do
    {low, high} = low_high(ys, first, nil, nil, first, first)
    Enum.dedup([first, min(low, high), max(low, high), last])
  end

  defp low_high(<<y::float-little-64, rest::binary>>, i, nil, nil, _low, _high),
    do: low_high(rest, i + 1, y, y, i, i)

  defp low_high(<<y::float-little-64, rest::binary>>, i, low_y, high_y, low, high) do
    cond do
      y < low_y -> low_high(rest, i + 1, y, high_y, i, high)
      y > high_y -> low_high(rest, i + 1, low_y, y, low, i)
      true -> low_high(rest, i + 1, low_y, high_y, low, high)
    end
  end

  defp low_high(_rest, _i, _low_y, _high_y, low, high), do: {low, high}

  @doc """
  A straight line's path commands drawn straight from two pixel binaries over its runs
  (§1.12): `M` at each run's first point and `L` to each next, a run of one point drawing
  nothing, as a linear curve draws the same runs; each run over the limit of `at` written
  from its M4 points, read from the binaries in its pass, so a command is made for each
  point drawn and no term for a row left out. `at` `nil` draws every point.
  """
  @spec commands(binary(), binary(), [{non_neg_integer(), non_neg_integer()}], at() | nil) ::
          [tuple()]
  def commands(xs, ys, runs, at) do
    Enum.flat_map(runs, fn
      {a, a} ->
        []

      {a, b} ->
        points =
          if at != nil and b - a + 1 > elem(at, 2),
            do: m4_slots(xs, ys, a, b, at),
            else: points(xs, ys, a, b)

        case points do
          [{x, y} | rest] -> [{:M, x, y} | for({px, py} <- rest, do: {:L, px, py})]
          [] -> []
        end
    end)
  end

  @doc """
  A straight line's binary canvas records written straight from two pixel binaries over
  its runs (spec/10 §4.3.1, §4.3.8, §4.5): one polyline record a run of two points or more,
  `path32` (`0x05`, f32 pairs) under `:f32`, the default, or `path` (`0x01`, f64 pairs)
  under `:f64`, each `count:u32` little-endian then its points; a run over the limit of `at`
  written from its M4 points. The points are those `commands/4` draws, so the stream and
  the SVG path draw the same line, re-encoded only to the record's width.

      iex> xs = <<0.0::float-little-64, 2.0::float-little-64>>
      iex> ys = <<1.0::float-little-64, 3.0::float-little-64>>
      iex> Macaw.Frame.Layer.Device.records(xs, ys, [{0, 1}], nil, :f64) |> IO.iodata_to_binary()
      <<0x01, 2::little-32, 0.0::little-float-64, 1.0::little-float-64, 2.0::little-float-64, 3.0::little-float-64>>
  """
  @spec records(
          binary(),
          binary(),
          [{non_neg_integer(), non_neg_integer()}],
          at() | nil,
          :f32 | :f64
        ) ::
          iodata()
  def records(xs, ys, runs, at, precision \\ :f32) when precision in [:f32, :f64] do
    for {a, b} <- runs, b > a do
      points =
        if at != nil and b - a + 1 > elem(at, 2),
          do: m4_slots(xs, ys, a, b, at),
          else: points(xs, ys, a, b)

      [opcode(precision), <<length(points)::little-32>>, record_pairs(points, precision)]
    end
  end

  defp opcode(:f32), do: 0x05
  defp opcode(:f64), do: 0x01

  defp record_pairs(points, :f32),
    do: for({x, y} <- points, into: <<>>, do: <<x::little-float-32, y::little-float-32>>)

  defp record_pairs(points, :f64),
    do: for({x, y} <- points, into: <<>>, do: <<x::little-float-64, y::little-float-64>>)

  defp slot_point(xb, yb, i) do
    <<x::float-little-64>> = binary_part(xb, i * 8, 8)
    <<y::float-little-64>> = binary_part(yb, i * 8, 8)
    {x, y}
  end

  # -- covered points ------------------------------------------------------------------------

  @doc """
  The points a dense opaque point layer keeps (§1.12, D-270): of `points`, each `{index,
  x, y, key}` (`key` the glyph, size, style and series that must agree), the last of each
  device pixel and key, in order, when there are more than the limit; every point
  otherwise.
  """
  @spec covered([tuple()], at() | nil, boolean()) :: [tuple()]
  def covered(points, nil, _opaque?), do: points
  def covered(points, _at, false), do: points

  def covered(points, {left, resolution, limit}, true) do
    if match?([_ | _], Enum.drop(points, limit)) do
      points
      |> :lists.reverse()
      |> Enum.reduce({MapSet.new(), []}, fn {_i, x, y, key} = point, {seen, kept} ->
        pixel = {column(x, left, resolution), floor(y * resolution), key}

        if MapSet.member?(seen, pixel),
          do: {seen, kept},
          else: {MapSet.put(seen, pixel), [point | kept]}
      end)
      |> elem(1)
    else
      points
    end
  end

  @doc """
  Whether a resolved style is fully opaque (§1.12): opacities `1` or unset, solid paints,
  the default blend, no effect, a center stroke and no class.
  """
  @spec opaque?(map()) :: boolean()
  def opaque?(style) when is_map(style) do
    Enum.all?([:opacity, :fill_opacity, :stroke_opacity], &(Map.get(style, &1, 1) in [1, 1.0])) and
      Map.get(style, :blend, :normal) in [:normal, nil] and
      Map.get(style, :effect, :none) in [:none, nil] and
      Map.get(style, :placement, :center) in [:center, nil] and
      Map.get(style, :class) == nil and
      not Enum.any?([:fill, :stroke], &match?({:paint, _}, Map.get(style, &1)))
  end

  # -- provisional parts -------------------------------------------------------------------

  @doc """
  A layer's claim over its table (§1.12, D-274): `nil` when the delivery serves none or
  the layer does not read it, else `%{x: pixel, sign: 1 | -1, mask: [boolean]}`, `x` the
  claim's place on the `x` scale, `sign` the way time runs along `x`, `mask` each row's
  state (`true` provisional: its `x` at or after the claim).
  """
  @spec claim(map(), Table.t(), Model.t()) :: map() | nil
  def claim(layer, %Table{} = table, %Model{} = model) do
    case boundary(layer, table, model) do
      {x, sign} ->
        claimed = layer |> Map.get("context", %{}) |> Map.get(:served) |> claimed()
        channels = Map.get(layer, "channels", %{})
        {axis, field} = axis(channels)

        mask =
          case {axis, Map.get(channels, "x1")} do
            {"x0", {:field, end_field}} ->
              Enum.zip_with(Read.field(table, field), Read.field(table, end_field), fn x0, x1 ->
                at_or_after?(x0, claimed) or past?(x1, claimed)
              end)

            _one ->
              table |> Read.field(field) |> Enum.map(&at_or_after?(&1, claimed))
          end

        %{x: x, sign: sign, mask: mask}

      nil ->
        nil
    end
  end

  @doc """
  Where a layer's claim cuts it (§1.12): `{x, sign}`, the claim's place on the `x` scale
  and the way time runs along `x`, or `nil` when the delivery serves none or the layer
  does not read it. A path is cut here and needs no row's state, so the boundary is read
  without the mask `claim/3` adds, and a claim costs a line or an area its cut alone
  (spec/12 §5.7).
  """
  @spec boundary(map(), Table.t(), Model.t()) :: cut_at() | nil
  def boundary(layer, %Table{} = _table, %Model{} = model) do
    context = Map.get(layer, "context", %{})
    claim = context |> Map.get(:served, %{}) |> Map.get(:complete_until)
    {axis, field} = layer |> Map.get("channels", %{}) |> axis()

    with true <- claim != nil,
         true <- field != nil,
         true <- window?(Map.get(context, :schema), field),
         true <- keeps_x?(layer),
         scale when scale != nil <- x_scale(layer, model, axis),
         px when is_number(px) <- Scale.apply(scale, claim) do
      [r0, r1] = range(scale)
      {px * 1.0, if(r1 >= r0, do: 1, else: -1)}
    else
      _none -> nil
    end
  end

  defp claimed(%{complete_until: claim}), do: measure(claim)

  defp at_or_after?(v, claimed) do
    case measure(v) do
      nil -> false
      m -> m >= claimed
    end
  end

  defp past?(v, claimed) do
    case measure(v) do
      nil -> false
      m -> m > claimed
    end
  end

  # The channel a layer's `x` is read by: `x`, else a bar's `x0` (§1.12).
  defp axis(channels) do
    case {Map.get(channels, "x"), Map.get(channels, "x0")} do
      {{:field, f}, _} -> {"x", f}
      {_, {:field, f}} -> {"x0", f}
      _none -> {"x", nil}
    end
  end

  defp window?(%Schema{} = schema, field), do: Schema.window_field(schema) == field
  defp window?(_schema, _field), do: false

  @doc "Whether a layer's steps keep its rows' `x` from the source (§1.12)."
  @spec keeps_x?(map()) :: boolean()
  def keeps_x?(layer) do
    case Map.get(layer, "data") do
      %{} = data ->
        (Map.get(data, :steps) || Map.get(data, "steps") || [])
        |> Enum.all?(fn step ->
          op = if is_map(step), do: Map.get(step, "op") || Map.get(step, :op)
          to_string(op) in @keeping
        end)

      _slot ->
        true
    end
  end

  defp x_scale(layer, %Model{scales: scales} = model, axis) do
    case layer["kind"].scales(layer, model) |> Map.get(axis) do
      name when is_binary(name) -> Map.get(scales, name)
      _pixels -> nil
    end
  end

  defp range(scale) do
    case Map.get(scale, :range) do
      [r0, r1 | _] when is_number(r0) and is_number(r1) -> [r0, r1]
      _other -> [0, 1]
    end
  end

  @doc """
  An instant measured in seconds (§6.5): a `DateTime` or a `NaiveDateTime` by its epoch
  microseconds over 10⁶, a `Date` by its days × 86,400, a number as itself; `nil` for
  anything else.
  """
  @spec measure(term()) :: number() | nil
  def measure(%DateTime{} = t), do: DateTime.to_unix(t, :microsecond) / 1_000_000

  def measure(%NaiveDateTime{} = t) do
    case DateTime.from_naive(t, "Etc/UTC") do
      {:ok, utc} -> measure(utc)
      {:error, _reason} -> nil
    end
  end

  def measure(%Date{} = d), do: Date.diff(d, ~D[1970-01-01]) * 86_400
  def measure(n) when is_number(n), do: n
  def measure(_other), do: nil

  # -- the cut ---------------------------------------------------------------------------------

  @doc """
  A path cut at the claim's `x` into `{settled, provisional}` paths (§1.12): each run
  generated whole, then split where it crosses the boundary, an `L` or `H` by
  interpolation, a cubic by de Casteljau, so no curve changes shape. A closed run is
  never cut.
  """
  @spec cut(Path.t(), cut_at()) :: {Path.t(), Path.t()}
  def cut(%Path{commands: commands}, at) do
    {settled, tail} = commands |> runs() |> Enum.map(&cut_run(&1, at)) |> Enum.unzip()
    {Path.from_commands(Enum.concat(settled)), Path.from_commands(Enum.concat(tail))}
  end

  @doc "One run's commands cut at the claim's `x`: `{settled, provisional}` command lists."
  @spec cut_run([tuple() | :Z], cut_at()) :: {list(), list()}
  def cut_run([], _at), do: {[], []}

  def cut_run([{:M, x, y} = move | rest] = commands, at) do
    tail? = after?(x, at)

    case if(Enum.member?(rest, :Z), do: :closed, else: walk(rest, {x, y}, tail?, [move], at)) do
      :closed -> {commands, []}
      :uncut when tail? -> {[], commands}
      :uncut -> {commands, []}
      {before, later} when tail? -> {later, drawn(before)}
      {before, later} -> {drawn(before), later}
    end
  end

  def cut_run(commands, _at), do: {commands, []}

  defp runs(commands) do
    commands
    |> Enum.chunk_while(
      [],
      fn
        {:M, _, _} = move, [] -> {:cont, [move]}
        {:M, _, _} = move, acc -> {:cont, :lists.reverse(acc), [move]}
        command, acc -> {:cont, [command | acc]}
      end,
      fn
        [] -> {:cont, []}
        acc -> {:cont, :lists.reverse(acc), []}
      end
    )
  end

  defp drawn([{:M, _x, _y}]), do: []
  defp drawn(part), do: part

  defp walk([], _point, _tail?, _kept, _at), do: :uncut

  defp walk([command | rest], point, tail?, kept, at) do
    case target(command, point) do
      {to_x, _to_y} = to ->
        if after?(to_x, at) == tail?,
          do: walk(rest, to, tail?, [command | kept], at),
          else: crossing(command, point, to, rest, kept, at)

      nil ->
        walk(rest, point, tail?, [command | kept], at)
    end
  end

  defp target({:L, x, y}, _point), do: {x, y}
  defp target({:H, x}, {_x, y}), do: {x, y}
  defp target({:V, y}, {x, _y}), do: {x, y}
  defp target({:C, _x1, _y1, _x2, _y2, x, y}, _point), do: {x, y}
  defp target(_other, _point), do: nil

  defp crossing(command, _point, {to_x, to_y}, rest, kept, {to_x, _sign}),
    do: {:lists.reverse([command | kept]), [{:M, to_x, to_y} | rest]}

  defp crossing({:L, to_x, to_y} = line, {x, y}, _to, rest, kept, {boundary, _sign}) do
    join = y + (to_y - y) * (boundary - x) / (to_x - x)
    {:lists.reverse([{:L, boundary, join} | kept]), [{:M, boundary, join}, line | rest]}
  end

  defp crossing({:H, _to_x} = line, {_x, y}, _to, rest, kept, {boundary, _sign}),
    do: {:lists.reverse([{:H, boundary} | kept]), [{:M, boundary, y}, line | rest]}

  defp crossing({:C, x1, y1, x2, y2, x3, y3}, {x0, y0}, _to, rest, kept, {boundary, _sign}) do
    t = parameter({x0, x1, x2, x3}, boundary, 0.0, 1.0, @steps)

    {{ax, ay}, {bx, by}, {_jx, jy}, {cx, cy}, {dx, dy}} =
      casteljau({x0, y0}, {x1, y1}, {x2, y2}, {x3, y3}, t)

    {:lists.reverse([{:C, ax, ay, bx, by, boundary, jy} | kept]),
     [{:M, boundary, jy}, {:C, cx, cy, dx, dy, x3, y3} | rest]}
  end

  defp crossing(command, _point, {to_x, to_y}, rest, kept, _at),
    do: {:lists.reverse([command | kept]), [{:M, to_x, to_y} | rest]}

  defp parameter(_xs, _boundary, lo, hi, 0), do: (lo + hi) / 2

  defp parameter({x0, _x1, _x2, x3} = xs, boundary, lo, hi, steps) do
    mid = (lo + hi) / 2

    if x0 < x3 == bezier(xs, mid) < boundary,
      do: parameter(xs, boundary, mid, hi, steps - 1),
      else: parameter(xs, boundary, lo, mid, steps - 1)
  end

  defp bezier({x0, x1, x2, x3}, t) do
    s = 1 - t
    s * s * s * x0 + 3 * s * s * t * x1 + 3 * s * t * t * x2 + t * t * t * x3
  end

  defp casteljau(p0, p1, p2, p3, t) do
    p01 = mix(p0, p1, t)
    p12 = mix(p1, p2, t)
    p23 = mix(p2, p3, t)
    p012 = mix(p01, p12, t)
    p123 = mix(p12, p23, t)
    {p01, p012, mix(p012, p123, t), p123, p23}
  end

  defp mix({ax, ay}, {bx, by}, t), do: {ax + (bx - ax) * t, ay + (by - ay) * t}

  defp after?(x, {boundary, 1}), do: x >= boundary
  defp after?(x, {boundary, -1}), do: x <= boundary
end
