defmodule Macaw.Frame.Columns do
  @moduledoc """
  The one place the Frame and its layers read a table's columns (spec/05 §4.2, spec/12
  §3): data stays columnar and uncopied along the whole path, a delivery's
  `Macaw.Data.Table` held as it arrived, and every read of its values goes through this
  module.

  **Packed reads** hand on the chunks' own buffers (macaw_data spec/01 §1.1.6), nothing
  decoded and nothing copied:

  - `packed/2` a column's pieces, one a chunk, and `window/4` a run of its rows, every
    buffer a sub-binary of its chunk's;
  - `numbers/2` a `:number` or `:time` column as int64 or float64 pieces, a time as integer
    microseconds, which `Macaw.Draw.Scale.apply_column/2` maps to pixels in one pass;
  - `extent/2`, `count_valid/2` and `fold/4`, read from the buffers.

  **The decoding edge** is `read/3`: a column's values as a list, the whole column or, with
  `window: {first, count}`, only that run of rows, for what must be terms (a category, a
  text, a reading a summary writes). Every decode in the Frame is a
  `Macaw.Data.Table.column/2` call made here, so a layer kit counts it (spec/04 §3,
  `:no_decode`). `rows_at/2` answers rows at some indices, the edge that names a row;
  `type/2` a column's type and `names/1` its names, decoding nothing; `bound/2` a table read
  through a cell's binding of roles to fields, which rebuilds a table only when a binding
  names a field other than its role: an identity binding answers the table as given.
  """

  alias Macaw.Data.Table

  @doc """
  A column's values by name (spec/05 §4.2): a list, `[]` for a name the table lacks or a
  table that is no table. `window: {first, count}` reads only that run of rows.

      iex> {:ok, t} = Macaw.Data.Table.from([%{"v" => 1}, %{"v" => 2}, %{"v" => 3}])
      iex> {Macaw.Frame.Columns.read(t, "v"), Macaw.Frame.Columns.read(t, "v", window: {1, 2})}
      {[1, 2, 3], [2, 3]}
  """
  @spec read(term(), term(), keyword()) :: list()
  def read(table, name, opts \\ [])

  def read(%Table{} = table, name, opts) when is_list(opts) do
    case Keyword.get(opts, :window) do
      {first, count} when is_integer(first) and is_integer(count) and first >= 0 and count >= 0 ->
        table |> Table.slice(first, count) |> column(name)

      _whole ->
        column(table, name)
    end
  end

  def read(_table, _name, _opts), do: []

  defp column(%Table{} = table, name), do: Table.column(table, name) || []
  defp column(_table, _name), do: []

  # -- packed reads (macaw_data spec/01 §1.1.6) ------------------------------------------

  @typedoc "A run of a column in one chunk: `{encoding, offset, count}` (macaw_data's piece)."
  @type piece :: Table.piece()

  @typedoc "A number piece: int64 or float64 slots, a validity bitmap or `nil`, and the run."
  @type number_piece ::
          {{:int64 | :float64, binary(), binary() | nil}, non_neg_integer(), non_neg_integer()}

  @doc """
  A column as its chunks hold it (`Macaw.Data.Table.packed/2`): one piece a chunk the table
  reads, nothing decoded or copied; `nil` for a name the table lacks or a value that is no
  table.

      iex> t = Macaw.Data.Table.new!([{"v", :number, [1, 2]}])
      iex> [{{:int64, data, _validity}, 0, 2}] = Macaw.Frame.Columns.packed(t, "v")
      iex> data
      <<1::signed-little-64, 2::signed-little-64>>
  """
  @spec packed(term(), term()) :: [piece()] | nil
  def packed(%Table{} = table, name), do: Table.packed(table, name)
  def packed(_table, _name), do: nil

  @doc """
  Rows `first` to `first + count - 1` of a column as pieces (`Macaw.Data.Table.window/4`),
  every buffer a sub-binary of its chunk's; `nil` for a name the table lacks, a value that
  is no table, or a run that is no pair of non-negative integers.
  """
  @spec window(term(), term(), term(), term()) :: [piece()] | nil
  def window(%Table{} = table, name, first, count) do
    case Table.window(table, name, first, count) do
      {:ok, pieces} -> pieces
      {:error, _faults} -> nil
    end
  end

  def window(_table, _name, _first, _count), do: nil

  @doc """
  A `:number` or `:time` column as number pieces (spec/04 §1.3): int64 or float64 slots with
  their bitmap, a time as integer microseconds since the epoch (a naive time as its
  wall-clock microseconds, a date as its midnight's), what
  `Macaw.Draw.Scale.apply_column/2` maps. The int64 and float64 numbers and every time but
  a date hand on the chunk's own buffers; an integral column its float slots, which read
  the same values. A date, a union of integers and floats and a list form are written once
  into a buffer of their own. `nil` for a name the table lacks, a column of another type,
  or a value that is no table.

      iex> t = Macaw.Data.Table.new!([{"t", :time, [~U[1970-01-01 00:00:01Z], nil]}])
      iex> [{{:int64, us, validity}, 0, 2}] = Macaw.Frame.Columns.numbers(t, "t")
      iex> {us, validity}
      {<<1_000_000::signed-little-64, 0::64>>, <<1>>}
  """
  @spec numbers(term(), term()) :: [number_piece()] | nil
  def numbers(%Table{} = table, name) do
    case Table.column_type(table, name) do
      type when type in [:number, :time] -> Enum.map(Table.packed(table, name), &number_piece/1)
      _other -> nil
    end
  end

  def numbers(_table, _name), do: nil

  @us_day 86_400_000_000

  defp number_piece({{form, data, validity}, offset, count}) when form in [:int64, :float64],
    do: {{form, data, validity}, offset, count}

  defp number_piece({{:integral, data, validity, _integral}, offset, count}),
    do: {{:float64, data, validity}, offset, count}

  defp number_piece({{time, us, validity, _precision}, offset, count})
       when time in [:utc, :naive],
       do: {{:int64, us, validity}, offset, count}

  defp number_piece({{:zoned, us, validity, _precision, _zones, _codes}, offset, count}),
    do: {{:int64, us, validity}, offset, count}

  defp number_piece({{:date, days, validity}, offset, count}) do
    us = for <<d::signed-little-32 <- days>>, into: <<>>, do: <<d * @us_day::signed-little-64>>
    {{:int64, us, validity}, offset, count}
  end

  defp number_piece({{:union, types, offsets, {ints, valid}, floats}, offset, count}) do
    values =
      for i <- offset..(offset + count - 1)//1 do
        <<at::signed-little-32>> = binary_part(offsets, i * 4, 4)
        union_value(:binary.at(types, i), at, ints, valid, floats)
      end

    {from_values(values), 0, count}
  end

  defp number_piece({{:list, values}, offset, count}),
    do: {values |> Enum.drop(offset) |> Enum.take(count) |> from_values(), 0, count}

  defp union_value(0, at, ints, valid, _floats) do
    if Bitwise.band(:binary.at(valid, div(at, 8)), Bitwise.bsl(1, rem(at, 8))) != 0 do
      <<v::signed-little-64>> = binary_part(ints, at * 8, 8)
      v
    end
  end

  defp union_value(_float, at, _ints, _valid, floats) do
    <<v::float-little-64>> = binary_part(floats, at * 8, 8)
    v
  end

  # Values, `nil` where missing, as one int64 buffer when every present value is an integer
  # that fits, else float64, with their bitmap.
  defp from_values(values) do
    form =
      if Enum.all?(values, &(is_nil(&1) or (is_integer(&1) and abs(&1) < 0x7FFFFFFFFFFFFFFF))),
        do: :int64,
        else: :float64

    data =
      for v <- values, into: <<>> do
        case {form, v} do
          {_form, nil} -> <<0::64>>
          {:int64, v} -> <<v::signed-little-64>>
          {:float64, v} when is_number(v) -> <<v * 1.0::float-little-64>>
          {:float64, _other} -> <<0::64>>
        end
      end

    {form, data, bitmap(Enum.map(values, &is_number/1))}
  end

  defp bitmap(present) do
    present
    |> Enum.chunk_every(8, 8, Stream.cycle([false]))
    |> Enum.map(fn bits ->
      bits
      |> Enum.with_index()
      |> Enum.reduce(0, fn {p, i}, b -> if p, do: b + Bitwise.bsl(1, i), else: b end)
    end)
    |> :erlang.list_to_binary()
  end

  @doc """
  The least and the greatest of a column's present values (`Macaw.Data.Table.extent/2`),
  read from its buffers, decoding only the two answered; `nil` for a column with none, of
  another type, a name the table lacks or a value that is no table.
  """
  @spec extent(term(), term()) :: {term(), term()} | nil
  def extent(%Table{} = table, name) do
    if Table.column_type(table, name), do: Table.extent(table, name)
  end

  def extent(_table, _name), do: nil

  @doc """
  How many of a column's values are present (`Macaw.Data.Table.count_valid/2`), counted
  from its bitmaps; `nil` for a name the table lacks or a value that is no table.
  """
  @spec count_valid(term(), term()) :: non_neg_integer() | nil
  def count_valid(%Table{} = table, name), do: Table.count_valid(table, name)
  def count_valid(_table, _name), do: nil

  @doc """
  `fun.(value, acc)` over a column's values in row order, `nil` where missing
  (`Macaw.Data.Table.fold_column/4`): read from the buffers, no list built; `acc` for a
  name the table lacks or a value that is no table.
  """
  @spec fold(term(), term(), acc, (term(), acc -> acc)) :: acc when acc: term()
  def fold(%Table{} = table, name, acc, fun) when is_function(fun, 2) do
    case Table.fold_column(table, name, acc, fun) do
      nil -> acc
      folded -> folded
    end
  end

  def fold(_table, _name, acc, _fun), do: acc

  @doc """
  A column's values at some rows, `indices` ascending: a tuple with one value an index,
  `nil` past the end or for a name the table lacks (spec/04 §1.12). One pass over the
  column's buffers (`Macaw.Data.Table.fold_column/4`) keeps the values named and builds no
  list of the rest, so an edge that names a few rows never decodes a column whole.

      iex> t = Macaw.Data.Table.new!([{"v", :number, [10, 20, 30, 40]}])
      iex> Macaw.Frame.Columns.pick(t, "v", [1, 3, 9])
      {20, 40, nil}
  """
  @spec pick(term(), term(), [non_neg_integer()]) :: tuple()
  def pick(%Table{} = table, name, indices) when is_list(indices) do
    case Table.column_type(table, name) do
      nil ->
        List.to_tuple(Enum.map(indices, fn _i -> nil end))

      _type ->
        {_at, rest, kept} =
          Table.fold_column(table, name, {0, indices, []}, fn
            _v, {at, [], kept} -> {at + 1, [], kept}
            v, {at, [at | _] = named, kept} -> kept(v, at, named, kept)
            _v, {at, rest, kept} -> {at + 1, rest, kept}
          end)

        List.to_tuple(:lists.reverse(kept) ++ Enum.map(rest, fn _i -> nil end))
    end
  end

  def pick(_table, _name, indices) when is_list(indices),
    do: List.to_tuple(Enum.map(indices, fn _i -> nil end))

  # The value at `at` kept once for each time `at` is named.
  defp kept(v, at, [at | rest], kept), do: kept(v, at, rest, [v | kept])
  defp kept(_v, at, rest, kept), do: {at + 1, rest, kept}

  @doc """
  The rows at `indices`, ascending, as a table of the same columns read where they lie
  (spec/04 §1.12): each run of consecutive indices a view of the chunks it spans, so
  nothing is decoded or copied. A value that is no table answers itself.

      iex> t = Macaw.Data.Table.new!([{"v", :number, [10, 20, 30, 40]}])
      iex> t |> Macaw.Frame.Columns.gather([0, 2, 3]) |> Macaw.Frame.Columns.read("v")
      [10, 30, 40]
  """
  @spec gather(Table.t(), [non_neg_integer()]) :: Table.t()
  def gather(%Table{} = table, indices) when is_list(indices) do
    header = for name <- Table.names(table), do: {name, Table.column_type(table, name)}

    views =
      for {start, count} <- runs(indices, []),
          view <- table |> Table.slice(start, count) |> Table.chunks(),
          do: view

    case Table.from_chunks(header, views) do
      {:ok, gathered} -> gathered
      {:error, _faults} -> Table.slice(table, 0, 0)
    end
  end

  def gather(table, _indices), do: table

  defp runs([], acc), do: :lists.reverse(acc)

  defp runs([i | rest], [{start, n} | acc]) when i == start + n,
    do: runs(rest, [{start, n + 1} | acc])

  defp runs([i | rest], acc), do: runs(rest, [{i, 1} | acc])

  @doc "A table's column names, in its order, `[]` for a value that is no table; reads no value."
  @spec names(term()) :: [String.t()]
  def names(%Table{} = table), do: Table.names(table)
  def names(_table), do: []

  @doc "A column's type, `nil` for a name the table lacks; reads no value."
  @spec type(term(), term()) :: Table.type() | nil
  def type(%Table{} = table, name), do: Table.column_type(table, name)
  def type(_table, _name), do: nil

  @doc """
  The rows at `indices` as row maps, in one gather (spec/04 §1.2); an index the table lacks
  answers `%{}` in its place.
  """
  @spec rows_at(term(), [non_neg_integer()]) :: [map()]
  def rows_at(%Table{} = table, indices) when is_list(indices) do
    case Table.rows_at(table, indices) do
      {:ok, rows} -> Enum.map(rows, &(&1 || %{}))
      {:error, _faults} -> Enum.map(indices, fn _i -> %{} end)
    end
  end

  def rows_at(_table, indices) when is_list(indices), do: Enum.map(indices, fn _i -> %{} end)
  def rows_at(_table, _indices), do: []

  @doc """
  A table read through a binding of roles to fields (`%{role => field}`, spec/05 §1.3):
  each bound field's column under its role's name, every other column as it is. A binding
  whose every field is its role's name answers the table as given, with nothing read.
  """
  @spec bound(Table.t(), map()) :: Table.t()
  def bound(%Table{} = table, bindings) when is_map(bindings) do
    renames =
      for {role, field} <- bindings, is_binary(field), field != role, into: %{}, do: {field, role}

    if renames == %{} do
      table
    else
      columns =
        for name <- Table.names(table),
            do: {Map.get(renames, name, name), type(table, name), read(table, name)}

      case Table.new(columns) do
        {:ok, renamed} -> renamed
        {:error, _faults} -> table
      end
    end
  end

  def bound(table, _bindings), do: table
end
