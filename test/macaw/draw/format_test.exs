defmodule Macaw.Draw.FormatTest do
  # The tick format derived from a realized scale (spec/06 §18), visualize's
  # format_auto_test cases carried over to macaw_data's writers.
  use ExUnit.Case, async: true

  alias Macaw.Draw.{Format, Scale}

  @t0 ~U[2024-03-04 00:00:00Z]
  defp span(seconds), do: [@t0, DateTime.add(@t0, seconds, :second)]
  defp pattern(domain, opts \\ []), do: domain |> Format.time_pattern(opts) |> elem(1)
  defp writer(scale, opts \\ []), do: &Format.write(Format.for_scale!(scale, opts), &1)

  # scales-format-time
  @tag verifies: ["spec/06-draw-scales.md#scales-format-time"]
  test "time_pattern names the units the span and interval need, per the table, with seconds when the interval is; one pattern serves every tick; a zoned time scale's format writes each tick in the zone's wall clock",
    do: scales_format_time()

  defp scales_format_time do
    assert pattern(span(2 * 3600), count: 7) == "%H:%M"
    assert pattern(span(3 * 86_400), count: 7) == "%a %H:%M"
    assert pattern(span(61 * 86_400), count: 7) == "%b %d"
    assert pattern(span(730 * 86_400), count: 7) == "%b %Y"
    assert pattern(span(3 * 86_400), count: 2) == "%a %d"
    assert pattern(span(61 * 86_400), count: 400) == "%b %d %H:%M"
    assert pattern(span(90), count: 10) == "%H:%M:%S"
    assert pattern(span(20 * 365 * 86_400), count: 7) == "%Y"
    assert pattern(span(86_400), count: 7) == "%H:%M"
    assert pattern(span(86_401), count: 7) == "%a %H:%M"
    assert pattern(span(7 * 86_400), count: 2) == "%a %d"
    assert pattern(span(7 * 86_400 + 1), count: 2) == "%b %d"
    assert pattern(span(92 * 86_400), count: 7) == "%b %d"
    assert pattern(span(93 * 86_400), count: 7) == "%b %Y"
    [a, b] = span(2 * 3600)
    assert pattern([b, a]) == "%H:%M"
    assert pattern([~D[2024-01-01], ~D[2024-03-01]], count: 7) == "%b %d"
    assert pattern([~N[2024-01-01 00:00:00], ~N[2024-01-01 06:00:00]]) == "%H:%M"
    assert Format.time_pattern([~D[2024-01-01], "x"]) == {:error, [{[1], {:type, :time}}]}

    zoned = Scale.new!(:time, domain: span(2 * 3600), zone: "America/New_York")
    f = writer(zoned, count: 4)
    assert f.(~U[2024-03-04 01:00:00Z]) == "20:00"
    assert f.(:other) == "other"
    assert Format.for_scale!(zoned, count: 4) == Format.for_scale!(zoned, count: 4)
    assert %Format{kind: :time, zone: "America/New_York"} = Format.for_scale!(zoned, count: 4)
  end

  # scales-format-number
  @tag verifies: ["spec/06-draw-scales.md#scales-format-number"]
  test "notation is plain below 1,000, grouped below a million and one SI prefix from a million; for_scale writes linear, power and radial ticks by the domain's notation, log and symlog by per-value SI when the domain reaches a million, and answers nil for band, ordinal and the discretizing scales; every case of visualize's Format.Auto tests writes byte for byte what visualize wrote",
    do: scales_format_number()

  defp scales_format_number do
    assert Format.notation([0, 900]) == :plain
    assert Format.notation([0, 90_000]) == :grouped
    assert Format.notation([0, 9_000_000]) == {:si, 6}
    assert Format.notation([-1500, 10]) == :grouped
    assert Format.notation([-2.0e9, 0]) == {:si, 9}
    assert Format.notation([999.9, 0]) == :plain
    assert Format.notation([1_000_000, 0]) == {:si, 6}
    assert Format.notation([]) == :plain

    plain = writer(Scale.new!(:linear, domain: [0, 900]))
    assert Enum.map([0, 450, 900], plain) == ["0", "450", "900"]
    grouped = writer(Scale.new!(:linear, domain: [0, 90_000]))
    assert Enum.map([0, 45_000, 90_000], grouped) == ["0", "45,000", "90,000"]
    assert grouped.(-1_234_567) == "-1,234,567"
    assert grouped.(12_500.5) == "12,500.5"
    assert grouped.(1000.0) == "1,000"
    assert grouped.("n/a") == "n/a"
    si = writer(Scale.new!(:power, domain: [0, 9_000_000]))

    assert Enum.map([0, 4_500_000, 9_000_000, 500_000, -2_500_000], si) == [
             "0",
             "4.5M",
             "9M",
             "0.5M",
             "-2.5M"
           ]

    assert writer(Scale.new!(:radial, domain: [0, 3.2e12])).(3.2e12) == "3.2T"
    assert writer(Scale.new!(:linear, domain: [0, 2_000_000])).(1_500_000) == "1.5M"

    log = writer(Scale.new!(:log, domain: [1, 1.0e9]))

    assert Enum.map([0.01, 1, 100, 1000, 1.0e4, 1.0e6, 2.0e9], log) == [
             "0.01",
             "1",
             "100",
             "1k",
             "10k",
             "1M",
             "2G"
           ]

    assert writer(Scale.new!(:log, domain: [1, 10_000])).(10_000) == "10,000"
    assert writer(Scale.new!(:symlog, domain: [-1.0e6, 1.0e6])).(1000) == "1k"

    for scale <- [
          Scale.band(),
          Scale.ordinal(),
          Scale.quantile(),
          Scale.quantize(),
          Scale.threshold()
        ] do
      assert Format.for_scale(scale) == {:ok, nil}
    end

    assert Format.for_scale(Scale.linear(), locale: "fr") ==
             {:error, [{[:locale], {:type, :locale}}]}

    {:ok, german} = Macaw.Data.Format.Locale.new(decimal: ",", thousands: ".")

    assert writer(Scale.new!(:linear, domain: [0, 90_000]), locale: german).(12_500.5) ==
             "12.500,5"
  end
end
