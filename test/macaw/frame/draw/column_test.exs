defmodule Macaw.Frame.Draw.ColumnTest do
  # macaw_draw's apply_column/2 over macaw_data's own packing (spec/04 §1.13.1): the
  # columns the Frame draws are macaw_data's packed pieces, whole and windowed, and Draw
  # maps them as it maps the encoding it is specified against (macaw_draw spec/06 §3.3,
  # where the rule is held over columns packed by hand).
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Macaw.Data.Table
  alias Macaw.Draw.Scale

  # A pixel binary read out: each slot's float, nil where it holds NaN.
  defp floats(<<x::float-little-64, rest::binary>>), do: [x | floats(rest)]
  defp floats(<<_nan::64, rest::binary>>), do: [nil | floats(rest)]
  defp floats(<<>>), do: []

  defp expected(scale, values) do
    for v <- values do
      case v && Scale.apply(scale, v) do
        n when is_number(n) -> n * 1.0
        _unplaced -> nil
      end
    end
  end

  defp scales do
    t0 = ~U[2026-01-01 00:00:00Z]

    [
      Scale.new!(:linear, domain: [0, 1000], range: [0, 700]),
      Scale.new!(:linear, domain: [500, -20], range: [300, 0], clamp: true),
      Scale.new!(:linear, domain: [3, 3], range: [0, 100]),
      Scale.new!(:log, domain: [1, 1000], range: [0, 100]),
      Scale.new!(:symlog, domain: [-100, 100], range: [0, 10]),
      Scale.new!(:sqrt, domain: [0, 100], range: [0, 10]),
      Scale.new!(:band, domain: [1, 2, 3], range: [0, 90]),
      Scale.new!(:ordinal, domain: [1, 2], range: [10, 20]),
      Scale.new!(:time, domain: [t0, DateTime.add(t0, 3600)], range: [0, 360]),
      Scale.new!(:time, domain: [t0, DateTime.add(t0, 60)], range: [0, 60], clamp: true)
    ]
  end

  @t0_us 1_767_225_600_000_000

  defp values(:int64),
    do: StreamData.one_of([StreamData.constant(nil), StreamData.integer(-2_000..2_000)])

  defp values(:float64),
    do: StreamData.one_of([StreamData.constant(nil), StreamData.float(min: -2.0e3, max: 2.0e3)])

  defp values(:instants),
    do:
      StreamData.one_of([
        StreamData.constant(nil),
        StreamData.map(StreamData.integer(-600..4_200), &(@t0_us + &1 * 1_000_000))
      ])

  # kinds-draw-columns
  @tag verifies: ["spec/04-layer-kinds.md#kinds-draw-columns"]
  test "over generated int64, float64 and instant columns with missing values that macaw_data packs, whole and as window pieces at every offset, apply_column/2 of every continuous and discrete scale equals mapping apply/2 over the decoded values, bit for bit",
    do: draw_columns()

  defp draw_columns do
    check all(
            form <- StreamData.member_of([:int64, :float64, :instants]),
            list <- StreamData.list_of(values(form), min_length: 1, max_length: 40),
            first <- StreamData.integer(0..(length(list) - 1)),
            count <- StreamData.integer(0..(length(list) - first))
          ) do
      # Floats with an integer among them keep their float form; the column is packed by
      # macaw_data as it packs any delivery.
      list = if form == :float64, do: Enum.map(list, &(&1 && &1 * 1.0)), else: list
      table = Table.new!([{"v", :number, list}])
      {:ok, pieces} = Table.window(table, "v", first, count)
      whole = Table.packed(table, "v")
      run = Enum.slice(list, first, count)

      for scale <- scales() do
        windowed = pieces |> Enum.map(&Scale.apply_column(scale, &1)) |> IO.iodata_to_binary()
        assert floats(windowed) === expected(scale, run), inspect({scale, run})

        all = whole |> Enum.map(&Scale.apply_column(scale, &1)) |> IO.iodata_to_binary()
        assert floats(all) === expected(scale, list)
      end
    end
  end
end
