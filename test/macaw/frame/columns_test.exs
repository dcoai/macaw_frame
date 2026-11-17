defmodule Macaw.Frame.ColumnsTest do
  # The one accessor of a table's columns (spec/05 §4.2), over macaw_data's packed readers
  # (macaw_data spec/01 §1.1.6): numbers and times handed on as their chunks hold them,
  # one decoding edge, and named rows read without decoding a column (macaw_frame#62).
  use ExUnit.Case, async: true

  alias Macaw.Data.Table
  alias Macaw.Frame.Columns
  alias Macaw.Frame.Test.Trace

  doctest Macaw.Frame.Columns

  defp values({{:int64, data, validity}, offset, count}),
    do: slots(data, validity, offset, count, fn <<v::signed-little-64>> -> v end)

  defp values({{:float64, data, validity}, offset, count}),
    do: slots(data, validity, offset, count, fn <<v::float-little-64>> -> v end)

  defp slots(data, validity, offset, count, read) do
    for i <- offset..(offset + count - 1)//1 do
      present? =
        validity == nil or
          Bitwise.band(:binary.at(validity, div(i, 8)), Bitwise.bsl(1, rem(i, 8))) != 0

      if present?, do: read.(binary_part(data, i * 8, 8))
    end
  end

  defp us(nil), do: nil
  defp us(%DateTime{} = t), do: DateTime.to_unix(t, :microsecond)
  defp us(%NaiveDateTime{} = t), do: NaiveDateTime.diff(t, ~N[1970-01-01 00:00:00], :microsecond)
  defp us(%Date{} = d), do: Date.diff(d, ~D[1970-01-01]) * 86_400_000_000

  # data-delivery-packed
  @tag verifies: ["spec/05-data-and-state.md#data-delivery-packed"]
  test "Columns.numbers/2 hands on every int64, float64 and time buffer of every chunk as the chunk holds it, a window's as sub-binaries of the chunk's, and a date, a union or a list form as int64 or float64 of the same values; Columns.read/3 is the one decode, and pick/3 and gather/2 read named rows without decoding a column",
    do: data_delivery_packed()

  defp data_delivery_packed do
    big = 0x7FFFFFFFFFFFFFFF + 10

    columns = [
      {"i", :number, Enum.map(1..20, &if(rem(&1, 7) == 0, do: nil, else: &1))},
      {"f", :number, Enum.map(1..20, &(&1 * 0.5))},
      {"u", :number, Enum.map(1..20, &if(rem(&1, 2) == 0, do: &1, else: &1 + 0.25))},
      {"l", :number, [big | Enum.map(2..20, & &1)]},
      {"t", :time, Enum.map(1..20, &DateTime.add(~U[2026-01-01 00:00:00Z], &1))},
      {"n", :time, Enum.map(1..20, &NaiveDateTime.add(~N[2026-01-01 00:00:00], &1))},
      {"d", :time, Enum.map(1..20, &Date.add(~D[2026-01-01], &1))},
      {"c", :category, Enum.map(1..20, &"c#{rem(&1, 3)}")}
    ]

    table = Table.new!(columns)

    for {name, type, list} <- columns, type in [:number, :time] do
      pieces = Columns.numbers(table, name)
      read = Enum.flat_map(pieces, &values/1)
      expected = if type == :time, do: Enum.map(list, &us/1), else: list
      assert Enum.map(read, &(&1 && &1 * 1.0)) == Enum.map(expected, &(&1 && &1 * 1.0)), name
    end

    # The int64, float64 and time buffers are the chunk's own: the packed piece's binary.
    for name <- ["i", "f", "t", "n"] do
      [{packed, _offset, _count}] = Table.packed(table, name)
      [{{_form, data, _validity}, _o, _c}] = Columns.numbers(table, name)
      assert data === elem(packed, 1)
    end

    # A window is a sub-binary of the chunk's buffer (one past 64 bytes, which the VM
    # never copies).
    long = Table.new!([{"i", :number, Enum.to_list(1..200)}])
    [{{:int64, sub, _v}, offset, 50}] = Columns.window(long, "i", 9, 50)
    [{{:int64, whole, _v2}, 0, 200}] = Table.packed(long, "i")
    assert :binary.referenced_byte_size(sub) == :binary.referenced_byte_size(whole)
    assert byte_size(sub) < byte_size(whole) and offset == 1

    assert Columns.numbers(table, "c") == nil and Columns.numbers(table, "nope") == nil
    assert Columns.numbers(:nope, "i") == nil
    assert Columns.extent(table, "i") == {1, 20}
    assert Columns.count_valid(table, "i") == 18
    assert Columns.fold(table, "f", 0.0, &(&1 + &2)) == 105.0

    # Only read/3 decodes; pick/3 and gather/2 read named rows without a decode.
    {counts, {picked, gathered}} =
      Trace.count(
        fn ->
          {Columns.pick(table, "i", [0, 6, 9, 9, 30]), Columns.gather(table, [1, 2, 5])}
        end,
        [{Table, :column, 2}]
      )

    assert counts[{Table, :column, 2}] == 0
    assert picked == {1, nil, 10, 10, nil}
    assert Columns.read(gathered, "i") == [2, 3, 6]
    assert Columns.read(gathered, "c") == ["c2", "c0", "c0"]

    {counts, _values} = Trace.count(fn -> Columns.read(table, "i") end, [{Table, :column, 2}])
    assert counts[{Table, :column, 2}] == 1
  end
end
