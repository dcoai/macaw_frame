defmodule Macaw.Draw.Scale.ColumnTest do
  # A packed column mapped to a pixel binary in one pass (spec/06 §3.3, macaw_frame#62):
  # Macaw.Draw.Scale.apply_column/2 over macaw_data's packed pieces, held to apply/2 of
  # each decoded value, and its cost a value.
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Macaw.Data.Table
  alias Macaw.Draw.Scale
  alias Macaw.Frame.Test.Work

  doctest Macaw.Draw.Scale, only: [apply_column: 2]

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

  # scales-apply-column-rule
  @tag verifies: ["spec/06-draw-scales.md#scales-apply-column-rule"]
  test "over generated int64 and float64 columns with missing values, whole and as window pieces at every offset, apply_column/2 of every continuous and discrete scale equals mapping apply/2 over the decoded values, bit for bit, NaN where apply/2 answers no number or the value is missing; a time scale reads int64 as microseconds and places no float; a value that is no column is a type fault at it",
    do: apply_column_rule()

  defp apply_column_rule do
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

    time = Scale.new!(:time, domain: [~U[2026-01-01 00:00:00Z], ~U[2026-01-02 00:00:00Z]])
    assert floats(Scale.apply_column(time, {:float64, <<1.0::float-little-64>>})) == [nil]

    assert floats(Scale.apply_column(time, {:int64, <<@t0_us::signed-little-64>>})) == [0.0]

    linear = Scale.new!(:linear, domain: [0, 10], range: [0, 100])

    for bad <- [nil, {:int64, <<1, 2, 3>>}, {:utf8, <<>>}, {{:int64, <<0::64>>, nil}, 1, 1}] do
      assert Scale.apply_column(linear, bad) == {:error, [{[1], {:type, :column}}]}
    end

    assert Scale.apply_column(:linear, {:int64, <<>>}) == {:error, [{[], {:type, :scale}}]}
  end

  # scales-apply-column-cost
  @tag :gate
  @tag verifies: ["spec/06-draw-scales.md#scales-apply-column-cost"]
  test "apply_column/2 maps 100,000 int64 values through a linear scale, and 100,000 microsecond instants through a time scale, in under 1.2 reductions a value, building no list" do
    n = 100_000
    ints = for i <- 1..n, into: <<>>, do: <<i::signed-little-64>>
    instants = for i <- 1..n, into: <<>>, do: <<@t0_us + i * 1_000_000::signed-little-64>>
    linear = Scale.new!(:linear, domain: [0, n], range: [0, 700])
    time = Scale.new!(:time, domain: [~U[2026-01-01 00:00:00Z], ~U[2026-01-03 00:00:00Z]])

    {lin, pixels} = Work.gate(fn -> Scale.apply_column(linear, {:int64, ints}) end)
    {tim, _} = Work.gate(fn -> Scale.apply_column(time, {:int64, instants}) end)

    # Measured 2026-11-17: 100,125 and 101,275 reductions over 100,000 values.
    assert byte_size(pixels) == n * 8
    assert lin < 1.2 * n, "linear: #{lin}"
    assert tim < 1.2 * n, "time: #{tim}"
  end
end
