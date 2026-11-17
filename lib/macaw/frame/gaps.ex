defmodule Macaw.Frame.Gaps do
  @moduledoc """
  Gap breaking over packed columns (spec/04 §6), copied from visualize's
  `Visualize.Board.Rows` without the board's state and named for the frame.

  A series is **placed by its window field and broken at every gap longer than the
  source's continuity, or the delivery's resolution if that is larger**. This is a property
  of the `line`, `area` and `percentile_band` kinds, read from the delivery and the slot's
  schema:

  1. **The axis**: the field the layer's `x` reads, when it is the slot's window field; for a
     line over a `projection` step's pixels (a route), the slot's window field, its value
     fields the projected longitude and latitude. Any other layer whose `x` is not the
     window field is not gap-broken.
  2. **Order**: rows in window-field order; a delivery whose window column is already
     non-decreasing is used as it is, otherwise a stable sort permutation of the column.
     The delivery is never rewritten.
  3. **Series**: gaps are measured within a series: the layer's `series` field, else the
     slot's declared identity, else the whole delivery.
  4. **The threshold**, per value field: `max(continuity, resolution)`, the field's schema
     `continuity` and the delivery's `served.resolution` (a number as it is, a name as its
     seconds, an unknown name or `nil` as `0`). A field with no `continuity` never breaks.
  5. **The measure**: an instant in seconds, a number as itself (`Macaw.Frame.Layer.Device
     .measure/1`).
  6. **The break** is a mask (`gap`): `true` at a row a gap precedes in its series, where
     its window reading and the previous placed row's differ by more than any of its value
     fields' thresholds. No row is inserted.

  `of/3` is one pass over the window column per series, linear in the rows; the Frame keeps
  its answer per delivery.
  """

  alias Macaw.Data.{Schema, Table}
  alias Macaw.Frame.Layer.{Device, Read}

  defstruct order: nil, gap: nil, window: nil

  @type t :: %__MODULE__{
          order: [non_neg_integer()] | nil,
          gap: tuple() | MapSet.t(non_neg_integer()) | nil,
          window: String.t() | nil
        }

  # The axis a layer is placed by and the value fields it breaks on: the field its `x`
  # reads and its value channels' fields; or, for a line over a `projection` step's pixels
  # (a route, spec/04 §5.3, §6), the slot's window field and the projected longitude and
  # latitude, so a track breaks where its readings are further apart than they continue.
  defp axis(layer, channels, values, window) do
    case {Map.get(channels, "x"), projected(layer)} do
      {{:field, "x"}, [_lon, _lat] = fields} ->
        {window, fields}

      {{:field, field}, _} ->
        {field, for(channel <- values, {:field, f} <- [Map.get(channels, channel)], do: f)}

      _none ->
        nil
    end
  end

  # The longitude and latitude a layer's last data step projects, else nil.
  defp projected(%{"data" => %{steps: steps}}) when is_list(steps) and steps != [],
    do: projected_step(List.last(steps))

  defp projected(%{"data" => %{"steps" => steps}}) when is_list(steps) and steps != [],
    do: projected_step(List.last(steps))

  defp projected(_layer), do: nil

  defp projected_step(%{"op" => "projection", "fields" => [lon, lat]})
       when is_binary(lon) and is_binary(lat),
       do: [lon, lat]

  defp projected_step(_step), do: nil

  @resolutions %{
    "second" => 1,
    "minute" => 60,
    "hour" => 3600,
    "day" => 86_400,
    "week" => 604_800
  }

  @doc """
  A layer's window order and gaps over its table (§6). `values` are the value channels the
  layer reads (`["y"]` for a line). `order` is the rows' indices in window order, `nil` when
  the layer is not placed by a window field (its rows as they are); `gap` a tuple with one
  boolean per row, `true` where a gap precedes it, `nil` where nothing breaks.

      iex> {:ok, schema} = Macaw.Data.Schema.new(%{"t" => %{type: :number, window: true},
      ...>   "v" => %{type: :number, continuity: 5}})
      iex> {:ok, table} = Macaw.Data.Table.from([%{"t" => 12, "v" => 3}, %{"t" => 0, "v" => 1}, %{"t" => 2, "v" => 2}])
      iex> layer = %{"channels" => %{"x" => {:field, "t"}, "y" => {:field, "v"}}, "context" => %{schema: schema}}
      iex> gaps = Macaw.Frame.Gaps.of(layer, table, ["y"])
      iex> {gaps.order, gaps.gap}
      {[1, 2, 0], {true, false, false}}
  """
  @spec of(map(), Table.t(), [String.t()]) :: t()
  def of(layer, %Table{} = table, values) when is_map(layer) and is_list(values) do
    context = Map.get(layer, "context", %{})
    schema = Map.get(context, :schema)
    channels = Map.get(layer, "channels", %{})

    with %Schema{} <- schema,
         window when window != nil <- Schema.window_field(schema),
         {field, fields} <- axis(layer, channels, values, window),
         true <- window == field do
      resolution = resolution(context |> Map.get(:served, %{}) |> Map.get(:resolution))

      thresholds =
        for f <- fields,
            {:ok, c} when is_number(c) <- [Schema.fetch(schema, f, :continuity)],
            do: max(c, resolution)

      threshold = if thresholds != [], do: Enum.min(thresholds)

      case packed(layer, table, schema, field, threshold) do
        {:ok, gap} ->
          %__MODULE__{order: nil, gap: gap, window: field}

        :unpacked ->
          readings = measures(table, field)
          order = order(readings)

          gap =
            if threshold, do: breaks(readings, order, series(layer, table, schema), threshold)

          %__MODULE__{order: order, gap: gap, window: field}
      end
    else
      _not_placed -> %__MODULE__{}
    end
  end

  def of(_layer, _table, _values), do: %__MODULE__{}

  @doc """
  A delivery's resolution in the window field's units (§6.4): a number as it is, a name as
  its seconds, an unknown name or `nil` as `0`.

      iex> {Macaw.Frame.Gaps.resolution("hour"), Macaw.Frame.Gaps.resolution(15), Macaw.Frame.Gaps.resolution(nil)}
      {3600, 15, 0}
  """
  @spec resolution(term()) :: number()
  def resolution(n) when is_number(n), do: n
  def resolution(name) when is_binary(name), do: Map.get(@resolutions, name, 0)
  def resolution(name) when is_atom(name) and name != nil, do: resolution(Atom.to_string(name))
  def resolution(_other), do: 0

  @doc "Whether a row's gap mask says a gap precedes it."
  @spec gap?(t(), non_neg_integer()) :: boolean()
  def gap?(%__MODULE__{gap: nil}, _i), do: false
  def gap?(%__MODULE__{gap: %MapSet{} = gap}, i), do: MapSet.member?(gap, i)
  def gap?(%__MODULE__{gap: gap}, i) when i < tuple_size(gap), do: elem(gap, i)
  def gap?(_gaps, _i), do: false

  @doc "The rows' indices in drawing order: the window order, else the delivery's."
  @spec order(t(), non_neg_integer()) :: [non_neg_integer()]
  def order(%__MODULE__{order: nil}, count), do: Enum.to_list(0..(count - 1)//1)
  def order(%__MODULE__{order: order}, _count), do: order

  # The stable window order, `nil` readings last; the identity order when the column is
  # already non-decreasing (one pass).
  defp order(readings) do
    if sorted?(readings) do
      Enum.to_list(0..(length(readings) - 1)//1)
    else
      readings
      |> Enum.with_index()
      |> Enum.sort_by(fn {r, _i} -> if r == nil, do: {1, 0}, else: {0, r} end)
      |> Enum.map(&elem(&1, 1))
    end
  end

  defp sorted?([a | [b | _] = rest]) when is_number(a) and is_number(b),
    do: a <= b and sorted?(rest)

  defp sorted?([_a]), do: true
  defp sorted?([]), do: true
  defp sorted?(_unplaced), do: false

  @doc """
  The rows a gap precedes, ascending (§6): `[]` where nothing breaks. What a layer drawing
  from its pixel binaries splits its runs at.
  """
  @spec breaks(t()) :: [non_neg_integer()]
  def breaks(%__MODULE__{gap: nil}), do: []
  def breaks(%__MODULE__{gap: %MapSet{} = gap}), do: gap |> MapSet.to_list() |> Enum.sort()

  def breaks(%__MODULE__{gap: gap}) when is_tuple(gap),
    do: for({true, i} <- Enum.with_index(Tuple.to_list(gap)), do: i)

  # The packed path (macaw_frame#62): one series (no series field, no declared identity)
  # whose window column has every value present is read from its buffers in one pass,
  # which checks the column is non-decreasing and marks each row more than the threshold
  # after the one before; it answers the gaps as a set of rows, the order its own. A
  # column out of order, with a missing value, or of mixed forms is read by `measures/2`.
  defp packed(layer, table, schema, field, threshold) do
    one? =
      not match?({:field, _}, layer |> Map.get("channels", %{}) |> Map.get("series")) and
        Schema.identity(schema) == []

    with true <- one?,
         name when name != nil <- Read.name(table, field),
         type when type in [:number, :time] <- Macaw.Frame.Columns.type(table, name),
         pieces when is_list(pieces) <- Macaw.Frame.Columns.numbers(table, name),
         true <- Macaw.Frame.Columns.count_valid(table, name) == Table.size(table),
         {:ok, form, slots} <- slots(pieces) do
      scale = if type == :time, do: 1_000_000, else: 1
      walk(form, slots, threshold, scale, 0, nil, [])
    else
      _other -> :unpacked
    end
  end

  defp slots(pieces) do
    case Enum.uniq(for {{form, _data, _validity}, _offset, _count} <- pieces, do: form) do
      [form] ->
        bytes =
          for {{_f, data, _v}, offset, count} <- pieces,
              do: binary_part(data, offset * 8, count * 8)

        {:ok, form, IO.iodata_to_binary(bytes)}

      [] ->
        {:ok, :int64, <<>>}

      _mixed ->
        :mixed
    end
  end

  defp walk(_form, <<>>, nil, _scale, _i, _was, _gaps), do: {:ok, nil}
  defp walk(_form, <<>>, _threshold, _scale, _i, _was, gaps), do: {:ok, MapSet.new(gaps)}

  # One step a slot: out of order ends the walk; a reading further than the threshold
  # after the one before is a gap.
  defp walk(:int64, <<v::signed-little-64, _::binary>>, _threshold, _scale, _i, was, _gaps)
       when is_integer(was) and v < was,
       do: :unpacked

  defp walk(:int64, <<v::signed-little-64, rest::binary>>, threshold, scale, i, was, gaps) do
    gaps =
      if threshold != nil and was != nil and
           ((scale == 1 and v - was > threshold) or v / scale - was / scale > threshold),
         do: [i | gaps],
         else: gaps

    walk(:int64, rest, threshold, scale, i + 1, v, gaps)
  end

  defp walk(:float64, <<v::float-little-64, _::binary>>, _threshold, _scale, _i, was, _gaps)
       when is_float(was) and v < was,
       do: :unpacked

  defp walk(:float64, <<v::float-little-64, rest::binary>>, threshold, scale, i, was, gaps) do
    gaps =
      if threshold != nil and was != nil and
           ((scale == 1 and v - was > threshold) or v / scale - was / scale > threshold),
         do: [i | gaps],
         else: gaps

    walk(:float64, rest, threshold, scale, i + 1, v, gaps)
  end

  # Each row's window reading as its measure, read from the buffers (no decoded column):
  # an instant in seconds, a number as itself.
  defp measures(table, field) do
    case Read.name(table, field) do
      nil ->
        List.duplicate(nil, Table.size(table))

      name ->
        table
        |> Macaw.Frame.Columns.fold(name, [], fn v, acc -> [Device.measure(v) | acc] end)
        |> :lists.reverse()
    end
  end

  # Each row's series key: the layer's series field, else the declared identity, else one.
  defp series(layer, table, schema) do
    case layer |> Map.get("channels", %{}) |> Map.get("series") do
      {:field, f} ->
        Read.field(table, f)

      _none ->
        case Schema.identity(schema) do
          [] -> List.duplicate(:all, Table.size(table))
          fields -> fields |> Enum.map(&Read.field(table, &1)) |> Enum.zip_with(& &1)
        end
    end
  end

  defp breaks(readings, order, series, threshold) do
    at = List.to_tuple(readings)
    key = List.to_tuple(series)

    {marks, _last} =
      Enum.reduce(order, {%{}, %{}}, fn i, {marks, last} ->
        reading = elem(at, i)
        s = elem(key, i)

        gap? =
          case Map.fetch(last, s) do
            {:ok, was} when is_number(reading) and is_number(was) -> reading - was > threshold
            _first -> false
          end

        last = if is_number(reading), do: Map.put(last, s, reading), else: last
        {if(gap?, do: Map.put(marks, i, true), else: marks), last}
      end)

    0..(length(readings) - 1)//1 |> Enum.map(&Map.has_key?(marks, &1)) |> List.to_tuple()
  end
end
