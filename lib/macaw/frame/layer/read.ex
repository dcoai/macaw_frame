defmodule Macaw.Frame.Layer.Read do
  @moduledoc """
  Reading a layer's channels from its packed columns through the frame's scales (spec/04
  §1.3, §1.12), copied from visualize's `Visualize.Chart.Mark.Channels` and
  `Visualize.Chart.Mark.Pixels`.

  A channel's value in a checked layer is `{:field, name}`, a number, or `{:scale, :min |
  :max | :boundary}`. Every row is read at once, **from the packed column**, never row by
  row through `Macaw.Data.Table.get/2`:

    * a field reads its column and maps it through the channel's scale when the frame
      declares that scale, else reads it as pixels. A `:number` field, and a `:time` field
      through a time scale, is read where it lies (`Macaw.Frame.Columns.numbers/2`) and
      mapped by `Macaw.Draw.Scale.apply_column/2` to a **pixel binary** in one pass, no
      value decoded (macaw_frame#62); a `:category` field held as a dictionary, through a
      band or a color scale, places or colors each dictionary entry once and writes its
      codes in one pass, no string decoded a row (macaw_frame#82); any other field is
      decoded once (`Macaw.Frame.Columns.read/3`);
    * a number is the constant, mapped likewise, for every row;
    * `{:scale, :min}` and `{:scale, :max}` are the low and the high end of the domain of
      the channel's scale (by value where numeric, the first and last member where
      discrete), mapped like a reading; a channel whose scale is not declared places
      nothing;
    * `{:scale, :boundary}` is the delivery's `served.complete_until` through the scale:
      a layer reading it draws one element from its first row (`boundary?/1`);
    * through a `band` scale a `:position` channel is the band's center and an `:edge`
      channel its start (`x0`, `y0`) or end (`x1`, `y1`); an `offset` places the inner
      band inside it (`x_offset`, `y_offset`);
    * a reading the scale cannot place is **unplaced**: the column holds `nil` there, the
      mask `placed/1` reads, never a raise.

  `pixels/3` answers `%Macaw.Frame.Layer.Read{}`: `count` rows, `columns` each channel's
  pixel column, `raw` the raw readings of the channels read unmapped (`series`, `path`, a
  text's `value`), in index order. Nothing is transposed into a map per row (§1.12): a kind
  zips the columns it draws (`zip/3`), and reads a row by index only for an edge that names
  it. The read is one pass per channel; the Frame caches it per delivery (§1.3).
  """

  alias Macaw.Data.Table
  alias Macaw.Draw.Scale
  alias Macaw.Draw.Scale.Band
  alias Macaw.Frame.Coordinates.Model
  alias Macaw.Frame.Layer.Channel
  alias Macaw.Layers.Names

  defstruct count: 0, columns: %{}, raw: %{}

  @type column :: [number() | nil]
  @typedoc "A pixel binary: float64 little-endian, a slot a row, NaN where unplaced."
  @type pixels :: binary()
  @type t :: %__MODULE__{
          count: non_neg_integer(),
          columns: %{String.t() => column() | pixels()},
          raw: %{String.t() => list()}
        }

  @raw_roles [:series, :geometry, :text]

  @doc """
  Every channel of a checked layer read over `table` in `model` (§1.3): the pixel columns
  of the channels its kind maps, the raw columns of those read unmapped. A layer reading
  `{:scale, :boundary}` reads its table's first row only. A layer the realization placed
  over this same table (`Macaw.Frame.Placements`, spec/11 §5.5) answers that placement,
  read rather than placed again.
  """
  @spec pixels(map(), Table.t(), Model.t()) :: t()
  def pixels(%{"kind" => _module} = layer, %Table{} = table, %Model{} = model) do
    case Map.get(layer, "context") do
      %{placed: {^table, %__MODULE__{} = read}} -> read
      _none -> place_layer(layer, table, model)
    end
  end

  def pixels(_layer, _table, _model), do: %__MODULE__{}

  @doc false
  # The placement itself: every channel read over the table, as `pixels/3` answers it.
  @spec place_layer(map(), Table.t(), Model.t()) :: t()
  def place_layer(%{"kind" => module} = layer, %Table{} = table, %Model{} = model) do
    table = if boundary?(layer), do: Table.slice(table, 0, min(1, Table.size(table))), else: table
    count = Table.size(table)
    declared = Map.new(module.channels(), &{&1.name, &1})
    scales = module.scales(layer, model)

    {columns, raw} =
      layer
      |> Map.get("channels", %{})
      |> Enum.reduce({%{}, %{}}, fn {name, reading}, {columns, raw} ->
        channel = Map.get(declared, name) || Channel.new(name, [])

        if channel.role in @raw_roles do
          {columns, Map.put(raw, name, values(reading, table, count))}
        else
          column = channel(layer, channel, reading, table, count, scales, model)
          {Map.put(columns, name, column), raw}
        end
      end)

    %__MODULE__{count: count, columns: columns, raw: raw}
  end

  def place_layer(_layer, _table, _model), do: %__MODULE__{}

  @doc """
  One channel's pixel column over `table` (§1.3): its reading mapped through `scale` (a
  realized `Macaw.Draw.Scale`, or `nil` for pixels), `nil` where unplaced. `channel` is the
  declaration, for the band rule; `offset` an inner band `{scale, column}` or `nil`.
  """
  @spec column(Channel.t(), term(), Table.t(), struct() | nil, keyword()) :: column()
  def column(%Channel{} = channel, reading, %Table{} = table, scale, opts \\ []) do
    count = Table.size(table)
    served = Keyword.get(opts, :served, %{})
    offset = Keyword.get(opts, :offset)

    case reading do
      {:scale, at} when at in [:min, :max] ->
        List.duplicate(scale_end(scale, at, channel), count)

      {:scale, :boundary} ->
        List.duplicate(boundary(scale, served, channel), count)

      _field_or_constant ->
        reading
        |> values(table, count)
        |> placed(scale, channel, offset)
    end
  end

  @doc "Whether a layer reads its slot's boundary: one element, not one per row (§1.3)."
  @spec boundary?(map()) :: boolean()
  def boundary?(layer) when is_map(layer) do
    layer |> Map.get("channels", %{}) |> Map.values() |> Enum.member?({:scale, :boundary})
  end

  def boundary?(_layer), do: false

  @doc """
  The unplaced mask of a column: `true` where a reading is placed (§1.3).

      iex> Macaw.Frame.Layer.Read.placed([1.0, nil, 3.0])
      [true, false, true]
  """
  @spec placed(column()) :: [boolean()]
  def placed(column) when is_list(column), do: Enum.map(column, &is_number/1)

  @doc """
  A channel's pixel column of a read as a list, `nil` in every row where the layer gives
  none or the reading is unplaced; a pixel binary (`binary/2`) read out a float a row.
  """
  @spec get(t(), String.t()) :: column()
  def get(%__MODULE__{count: count, columns: columns, raw: raw}, name) do
    case Map.fetch(columns, name) do
      {:ok, pixels} when is_binary(pixels) -> floats(pixels)
      {:ok, column} -> column
      :error -> Map.get_lazy(raw, name, fn -> List.duplicate(nil, count) end)
    end
  end

  @doc """
  A channel's pixel column of a read as a **pixel binary** (spec/04 §1.3): float64
  little-endian, a slot a row, NaN where unplaced, as `Macaw.Draw.Scale.apply_column/2`
  answers it; `nil` for a channel the read does not place by number (a color, a raw
  reading). A channel placed from a packed column holds its binary as mapped, one pass and
  no list; any other numeric column is written into one.

      iex> read = %Macaw.Frame.Layer.Read{count: 2, columns: %{"x" => [1.0, nil]}}
      iex> pixels = Macaw.Frame.Layer.Read.binary(read, "x")
      iex> Macaw.Frame.Layer.Read.floats(pixels)
      [1.0, nil]
  """
  @spec binary(t(), String.t()) :: binary() | nil
  def binary(%__MODULE__{columns: columns}, name) do
    case Map.get(columns, name) do
      pixels when is_binary(pixels) ->
        pixels

      [_ | _] = column ->
        if Enum.all?(column, &(is_number(&1) or is_nil(&1))), do: pixels(column)

      [] ->
        <<>>

      nil ->
        nil
    end
  end

  @doc """
  A pixel binary read out as a list: each slot's float, `nil` where it holds NaN.

      iex> Macaw.Frame.Layer.Read.floats(<<1.5::float-little-64, 0, 0, 0, 0, 0, 0, 0xF8, 0x7F>>)
      [1.5, nil]
  """
  @spec floats(binary()) :: column()
  def floats(<<x::float-little-64, rest::binary>>), do: [x | floats(rest)]
  def floats(<<_unplaced::64, rest::binary>>), do: [nil | floats(rest)]
  def floats(<<>>), do: []

  @doc """
  Slot `i` of a pixel binary: its float, `nil` where unplaced or past the end; read in
  place, at no cost of the rows.

      iex> Macaw.Frame.Layer.Read.slot(<<1.5::float-little-64, 2.5::float-little-64>>, 1)
      2.5
  """
  @spec slot(binary(), non_neg_integer()) :: float() | nil
  def slot(pixels, i) when is_binary(pixels) and is_integer(i) and i >= 0 do
    if (i + 1) * 8 <= byte_size(pixels) do
      case binary_part(pixels, i * 8, 8) do
        <<x::float-little-64>> -> x
        _unplaced -> nil
      end
    end
  end

  def slot(_pixels, _i), do: nil

  @nan Macaw.Draw.Scale.Column.nan()

  defp pixels(column) do
    for v <- column, into: <<>>, do: if(is_number(v), do: <<v::float-little-64>>, else: @nan)
  end

  @doc "Whether the read holds a channel."
  @spec has?(t(), String.t()) :: boolean()
  def has?(%__MODULE__{columns: columns, raw: raw}, name),
    do: Map.has_key?(columns, name) or Map.has_key?(raw, name)

  @doc """
  The rows' columns of `names` zipped, one tuple per row `{index, value…}` in index order,
  kept where every name of `required` is placed (§1.12): the one pass a kind draws its
  elements in, never a map per row.

      iex> read = %Macaw.Frame.Layer.Read{count: 3, columns: %{"x" => [0, 1, nil], "y" => [5, nil, 7]}}
      iex> Macaw.Frame.Layer.Read.zip(read, ["x", "y"], ["x"])
      [{0, 0, 5}, {1, 1, nil}]
  """
  @spec zip(t(), [String.t()], [String.t()]) :: [tuple()]
  def zip(%__MODULE__{count: count} = read, names, required) do
    need = for {name, at} <- Enum.with_index(names, 1), name in required, do: at
    zipped(Enum.map(names, &get(read, &1)), need, count, 0, [])
  end

  defp zipped(_columns, _need, count, count, acc), do: :lists.reverse(acc)

  defp zipped(columns, need, count, i, acc) do
    {heads, tails} = heads_tails(columns)
    point = List.to_tuple([i | heads])
    acc = if placed?(point, need), do: [point | acc], else: acc
    zipped(tails, need, count, i + 1, acc)
  end

  defp heads_tails([[head | tail] | columns]) do
    {heads, tails} = heads_tails(columns)
    {[head | heads], [tail | tails]}
  end

  defp heads_tails([[] | columns]) do
    {heads, tails} = heads_tails(columns)
    {[nil | heads], [[] | tails]}
  end

  defp heads_tails([]), do: {[], []}

  defp placed?(_point, []), do: true
  defp placed?(point, [at | need]), do: is_number(elem(point, at)) and placed?(point, need)

  @doc """
  A field's raw values over a table, by either spelling of its name (`Macaw.Data.Table
  .column/2`), `nil` in every row where the table has no such column.
  """
  @spec field(Table.t(), term()) :: list()
  def field(%Table{} = table, name) do
    case column_name(table, name) do
      nil -> List.duplicate(nil, Table.size(table))
      found -> Macaw.Frame.Columns.read(table, found)
    end
  end

  def field(_table, _name), do: []

  @doc """
  A source's table read through a surface's binding of a layer's roles (§1.2): each role's
  column is the source field `bindings` binds it to (`%{role => field}`), every other
  column as it is, so a design written against `"t"` and `"cpu"` reads a source whose
  fields are `"timestamp"` and `"load"` (`Macaw.Frame.Columns.bound/2`).
  """
  @spec bound(Table.t(), map()) :: Table.t()
  def bound(%Table{} = table, bindings) when is_map(bindings),
    do: Macaw.Frame.Columns.bound(table, bindings)

  def bound(%Table{} = table, _bindings), do: table

  @doc "The rows of a table at `indices`, read by index in one gather: the edge that names a row."
  @spec rows_at(Table.t(), [non_neg_integer()]) :: [map()]
  def rows_at(%Table{} = table, indices) when is_list(indices),
    do: Macaw.Frame.Columns.rows_at(table, indices)

  # -- one channel ------------------------------------------------------------------------

  defp channel(layer, channel, reading, table, count, scales, model) do
    name = Map.get(scales, channel.name, :pixels)
    scale = if is_binary(name), do: Map.get(model.scales, name)
    served = layer |> Map.get("context", %{}) |> Map.get(:served, %{})
    offset = offset(layer, channel, table, model)

    case {reading, scale, channel.role} do
      {{:scale, _at}, nil, _role} ->
        List.duplicate(nil, count)

      {_reading, nil, :color} ->
        values(reading, table, count)

      {_reading, scale, :color} ->
        case dictionary(reading, table) do
          {:ok, pieces} -> Enum.flat_map(pieces, &colored(scale, &1))
          :error -> reading |> values(table, count) |> Enum.map(&color(scale, &1))
        end

      _other ->
        with :error <- banded(reading, table, scale, channel, offset),
             {:ok, name} <- packable(reading, table, scale, offset) do
          packed(table, name, scale)
        else
          {:ok, pixels} when is_binary(pixels) -> pixels
          :error -> column(channel, reading, table, scale, served: served, offset: offset)
        end
    end
  end

  # A `:category` field read from its packed dictionary (spec/04 §1.3, spec/12 §3): its
  # pieces when every chunk holds the column as a dictionary of strings, else `:error`, and
  # the field reads by value (booleans beside the strings, a list form).
  defp dictionary(reading, table) do
    with name when is_binary(name) <- reading_field(reading),
         found when found != nil <- column_name(table, name),
         :category <- Macaw.Frame.Columns.type(table, found),
         [_ | _] = pieces <- Macaw.Frame.Columns.packed(table, found),
         true <- Enum.all?(pieces, &match?({{:dictionary, _, _, _, nil}, _, _}, &1)) do
      {:ok, pieces}
    else
      _other -> :error
    end
  end

  # A `:category` field through a band scale (spec/04 §1.3): each chunk's dictionary entry
  # placed once, its codes written into a pixel binary in one pass over the code buffer,
  # never decoded into a list of strings; a missing slot, or an entry the band does not
  # hold, unplaced (NaN).
  defp banded(reading, table, %Band{} = scale, channel, nil) do
    case dictionary(reading, table) do
      {:ok, pieces} ->
        {:ok, pieces |> Enum.map(&band_piece(scale, channel, &1)) |> IO.iodata_to_binary()}

      :error ->
        :error
    end
  end

  defp banded(_reading, _table, _scale, _channel, _offset), do: :error

  defp band_piece(scale, channel, {{:dictionary, codes, validity, {offsets, data}, nil}, at, n}) do
    slots =
      by_entry(offsets, data, fn entry ->
        case place(scale, channel, entry) do
          x when is_number(x) -> <<x::float-little-64>>
          nil -> @nan
        end
      end)

    run = binary_part(codes, at * 4, n * 4)

    case validity do
      nil -> for <<c::little-32 <- run>>, into: <<>>, do: elem(slots, c)
      bits -> banded_slots(run, bits, at, slots, [])
    end
  end

  # A color channel over a dictionary: each entry's color found once, a row's the color of
  # its code, `nil` for a missing slot, as `color/2` reads a value.
  defp colored(scale, {{:dictionary, codes, validity, {offsets, data}, nil}, at, n}) do
    colors = by_entry(offsets, data, &color(scale, &1))
    run = binary_part(codes, at * 4, n * 4)

    case validity do
      nil -> for <<c::little-32 <- run>>, do: elem(colors, c)
      bits -> colored_slots(run, bits, at, colors)
    end
  end

  defp colored_slots(<<c::little-32, rest::binary>>, bits, i, colors) do
    color = if valid?(bits, i), do: elem(colors, c)
    [color | colored_slots(rest, bits, i + 1, colors)]
  end

  defp colored_slots(<<>>, _bits, _i, _colors), do: []

  defp by_entry(offsets, data, fun),
    do: offsets |> entries(data) |> Enum.map(fun) |> List.to_tuple()

  defp valid?(bits, i),
    do: Bitwise.band(:binary.at(bits, div(i, 8)), Bitwise.bsl(1, rem(i, 8))) != 0

  # The dictionary's entries from its int32 offsets into its data.
  defp entries(<<o::signed-little-32, rest::binary>>, data) do
    case rest do
      <<next::signed-little-32, _::binary>> ->
        [binary_part(data, o, next - o) | entries(rest, data)]

      <<>> ->
        []
    end
  end

  defp banded_slots(<<c::little-32, rest::binary>>, bits, i, slots, acc) do
    slot = if valid?(bits, i), do: elem(slots, c), else: @nan

    banded_slots(rest, bits, i + 1, slots, [acc | slot])
  end

  defp banded_slots(<<>>, _bits, _i, _slots, acc), do: IO.iodata_to_binary(acc)

  # A field read by number from its packed column (spec/04 §1.3): a `:number` column
  # through any scale but a band (whose position is its band's, not `apply/2`'s) or as
  # pixels, a `:time` column through a time scale; mapped in one pass to a pixel binary,
  # a position at or past 1.0e300 unplaced as `place/3` leaves it.
  defp packable(reading, table, scale, nil) do
    with name when is_binary(name) <- reading_field(reading),
         found when found != nil <- column_name(table, name) do
      case {Macaw.Frame.Columns.type(table, found), scale} do
        {_type, %Band{}} -> :error
        {:time, %Macaw.Draw.Scale.Time{}} -> {:ok, found}
        {:time, _other} -> :error
        {:number, _scale} -> {:ok, found}
        _other -> :error
      end
    else
      _none -> :error
    end
  end

  defp packable(_reading, _table, _scale, _offset), do: :error

  defp reading_field({:field, name}), do: name
  defp reading_field(name) when is_binary(name), do: name
  defp reading_field(_reading), do: nil

  @pixels %Macaw.Draw.Scale.Linear{domain: [0, 1], range: [0, 1]}

  defp packed(table, name, scale) do
    scale = scale || @pixels

    table
    |> Macaw.Frame.Columns.numbers(name)
    |> Enum.map(&Macaw.Draw.Scale.Column.map(scale, &1, finite: scale != @pixels))
    |> IO.iodata_to_binary()
  end

  # The inner band of a channel's family, when the layer's `offset` names one (D-109).
  defp offset(layer, %Channel{family: family}, table, model) when is_binary(family) do
    with field when field != nil <- layer |> Map.get("offset", %{}) |> Map.get(family),
         %Band{} = inner <- Map.get(model.scales, family <> "_offset") do
      {inner, field(table, Channel.field(field) || field)}
    else
      _none -> nil
    end
  end

  defp offset(_layer, _channel, _table, _model), do: nil

  defp values({:field, name}, table, _count), do: field(table, name)
  defp values(name, table, _count) when is_binary(name), do: field(table, name)
  defp values(n, _table, count) when is_number(n), do: List.duplicate(n, count)
  defp values(_reading, _table, count), do: List.duplicate(nil, count)

  defp placed(values, nil, _channel, _offset),
    do: Enum.map(values, &if(is_number(&1), do: &1 * 1.0))

  defp placed(values, scale, channel, nil), do: Enum.map(values, &place(scale, channel, &1))

  defp placed(values, %Band{} = outer, channel, {inner, inner_values}) do
    Enum.zip_with(values, inner_values, fn value, inner_value ->
      with start when is_number(start) <- Scale.apply(outer, category(value)),
           true <- inner_value != nil,
           inner_start when is_number(inner_start) <-
             Scale.apply(inner, category(inner_value)) do
        (start + inner_start + Scale.bandwidth(inner) * share(channel)) * 1.0
      else
        _unplaced -> nil
      end
    end)
  end

  defp placed(values, scale, channel, _offset), do: placed(values, scale, channel, nil)

  defp place(_scale, _channel, nil), do: nil

  defp place(%Band{} = scale, channel, value) do
    case Scale.apply(scale, category(value)) do
      start when is_number(start) -> (start + Scale.bandwidth(scale) * share(channel)) * 1.0
      _unplaced -> nil
    end
  end

  defp place(scale, _channel, value) do
    case Scale.apply(scale, category(value)) do
      n when is_number(n) -> if finite?(n), do: n * 1.0
      _unplaced -> nil
    end
  end

  defp finite?(n), do: is_number(n) and n == n and abs(n) < 1.0e300

  # A color channel keeps its scale's output: a color, the scale's `unknown` outside its
  # domain, `nil` for no reading.
  defp color(_scale, nil), do: nil

  defp color(scale, value) do
    case Scale.apply(scale, category(value)) do
      {:error, _faults} -> nil
      color -> color
    end
  end

  # Where in a band a channel lands: the center for a position, the start or end for an edge.
  defp share(%Channel{role: :edge, name: name}) do
    if String.ends_with?(name, "1"), do: 1, else: 0
  end

  defp share(_channel), do: 0.5

  defp scale_end(nil, _at, _channel), do: nil

  defp scale_end(scale, at, channel) do
    case Map.get(scale, :domain) do
      [_ | _] = domain ->
        value =
          if Enum.all?(domain, &is_number/1) and not discrete?(scale),
            do: if(at == :min, do: Enum.min(domain), else: Enum.max(domain)),
            else: if(at == :min, do: hd(domain), else: List.last(domain))

        place(scale, channel, value)

      _none ->
        nil
    end
  end

  defp discrete?(scale),
    do: is_struct(scale, Band) or is_struct(scale, Macaw.Draw.Scale.Ordinal)

  defp boundary(nil, _served, _channel), do: nil

  defp boundary(scale, served, channel) do
    case Map.get(served || %{}, :complete_until) do
      nil -> nil
      claim -> place(scale, channel, claim)
    end
  end

  # A category is matched by its spelling (D-195): an atom and a string are one value.
  defp category(value) when is_atom(value) and value not in [nil, true, false],
    do: Atom.to_string(value)

  defp category(value), do: value

  @doc """
  The table's own name of a field, by either spelling (`"v"` finds `:v` and the other
  way round); `nil` where the table has no such column.
  """
  @spec name(Table.t(), term()) :: Table.name() | nil
  def name(%Table{} = table, field), do: column_name(table, field)
  def name(_table, _field), do: nil

  defp column_name(table, name) do
    names = Table.names(table)
    spelled = if is_atom(name) and name != nil, do: Atom.to_string(name), else: name

    cond do
      spelled in names -> spelled
      true -> Enum.find(names, &Names.same?(&1, spelled))
    end
  end
end
