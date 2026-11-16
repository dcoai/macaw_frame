defmodule Macaw.Draw.Scale.TimeTest do
  # The time scale's values, its instants column and its calendar ticks (spec/06 §8.2,
  # §8.3), its snapping copied from visualize's time_test.
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Macaw.Draw.Scale.Time

  defp built(d0, d1, range \\ [0, 1]),
    do: Time.new() |> Time.domain!([d0, d1]) |> Time.range!(range)

  defp ticks(d0, d1, count \\ 10), do: Time.ticks(built(d0, d1), count)
  defp midnight?(dt), do: DateTime.to_time(dt) == ~T[00:00:00]
  defp us(dt), do: DateTime.to_unix(dt, :microsecond)

  # scales-time-values
  @tag verifies: ["spec/06-draw-scales.md#scales-time-values-rule"]
  test "DateTime, NaiveDateTime, Date and integer microseconds reduce to the same Unix microseconds for the same instant and map alike; two instants 400 ms apart map to distinct positions; any other value applies to nil; invert, ticks and nice answer DateTime in the scale's zone, UTC without one, invert at microsecond precision",
    do: scales_time_values()

  defp scales_time_values do
    s = built(~U[2024-01-01 00:00:00Z], ~U[2024-01-03 00:00:00Z], [0, 480])
    midnight = ~U[2024-01-02 00:00:00Z]

    for value <- [midnight, ~N[2024-01-02 00:00:00], ~D[2024-01-02], us(midnight)] do
      assert Time.apply(s, value) == 240.0
    end

    by_int = built(us(~U[2024-01-01 00:00:00Z]), us(~U[2024-01-03 00:00:00Z]), [0, 480])
    assert Time.apply(by_int, midnight) == 240.0

    fine = built(~U[2024-01-01 00:00:00Z], ~U[2024-01-01 00:00:10Z], [0, 1000])
    a = Time.apply(fine, ~U[2024-01-01 00:00:05.000000Z])
    b = Time.apply(fine, ~U[2024-01-01 00:00:05.400000Z])
    assert a != b
    assert_in_delta b - a, 40.0, 1.0e-9

    for value <- [nil, 5.5, "2024-01-02", :now, ~T[12:00:00], %{}] do
      assert Time.apply(s, value) == nil
    end

    assert Time.apply(Time.new(), midnight) == nil
    assert Time.ticks(Time.new(), 10) == []

    at = Time.invert(fine, 54)
    assert at == ~U[2024-01-01 00:00:00.540000Z]
    assert at.microsecond == {540_000, 6}
    assert %DateTime{time_zone: "Etc/UTC"} = at

    for t <- ticks(~D[2024-01-01], ~D[2024-01-04], 3), do: assert(t.time_zone == "Etc/UTC")
    [n0, n1] = Time.nice(s).domain
    assert %DateTime{time_zone: "Etc/UTC"} = n0
    assert %DateTime{time_zone: "Etc/UTC"} = n1
  end

  # scales-time-instants
  @tag verifies: ["spec/06-draw-scales.md#scales-time-instants"]
  property "apply_instants over generated lists of integer microseconds and nils equals Enum.map with apply/2, nil for nil, clamped alike, and reads the domain's ends once" do
    check all(
            t0 <- integer(0..4_000_000_000_000_000),
            span <- integer(-1_000_000_000_000..1_000_000_000_000),
            clamp? <- boolean(),
            instants <- list_of(one_of([constant(nil), integer(0..4_000_000_000_000_000)]))
          ) do
      s = built(t0, t0 + span, [0, 700]) |> Time.clamp(clamp?)

      expected =
        Enum.map(instants, fn
          nil -> nil
          us -> Time.apply(s, us)
        end)

      assert Time.apply_instants(s, instants) == expected
    end
  end

  # scales-time-ticks
  @tag verifies: ["spec/06-draw-scales.md#scales-time-ticks"]
  test "the interval is the bracketing row closer in ratio, {:second, 1} below a second and a nice multiple of years above one; every tick is a boundary inside the domain, the first never before d0; two-day ticks restart on the 1st; month steps clamp the day; nice extends to the count-10 interval's boundaries; d3-time's reference cases hold",
    do: scales_time_ticks()

  defp scales_time_ticks do
    # 58 days / 10 = 5.8 days: between 2 days (2.9×) and a week (1.2×), the week.
    assert Time.interval(58 * 86_400, 10) == {:week, 1}
    assert Time.interval(365 * 86_400, 10) == {:month, 1}
    assert Time.interval(200 * 86_400, 10) == {:month, 1}
    assert Time.interval(3 * 3600, 10) == {:minute, 15}
    assert Time.interval(0, 10) == {:second, 1}
    assert Time.interval(0.4, 10) == {:second, 1}
    assert Time.interval(1000 * 365 * 86_400, 10) == {:year, 100}

    secs = ticks(~U[2024-01-01 00:00:03Z], ~U[2024-01-01 00:00:47Z])
    assert Enum.map(secs, & &1.second) == [5, 10, 15, 20, 25, 30, 35, 40, 45]

    quarters = ticks(~U[2024-01-01 10:07:00Z], ~U[2024-01-01 12:07:00Z])
    assert List.first(quarters) == ~U[2024-01-01 10:15:00Z]
    assert List.last(quarters) == ~U[2024-01-01 12:00:00Z]
    assert length(quarters) == 8

    hours = ticks(~U[2024-01-01 01:30:00Z], ~U[2024-01-02 01:30:00Z])
    assert Enum.map(hours, & &1.hour) == [3, 6, 9, 12, 15, 18, 21, 0]

    days = ticks(~U[2024-01-01 12:00:00Z], ~U[2024-01-11 12:00:00Z])
    assert List.first(days) == ~U[2024-01-02 00:00:00Z]
    assert List.last(days) == ~U[2024-01-11 00:00:00Z]
    assert Enum.all?(days, &midnight?/1) and length(days) == 10

    two_day = ticks(~D[2024-01-20], ~D[2024-02-10])
    assert Enum.map(two_day, & &1.day) == [21, 23, 25, 27, 29, 31, 1, 3, 5, 7, 9]

    weeks = ticks(~D[2024-01-03], ~D[2024-03-01])
    assert List.first(weeks) == ~U[2024-01-08 00:00:00Z]
    assert Enum.all?(weeks, &(Date.day_of_week(DateTime.to_date(&1)) == 1))

    months = ticks(~D[2024-01-31], ~D[2024-08-15])
    assert Enum.map(months, &DateTime.to_date/1) == Enum.map(2..8, &Date.new!(2024, &1, 1))

    q = ticks(~D[2024-01-15], ~D[2026-01-15])
    assert Enum.all?(q, &(&1.month in [1, 4, 7, 10] and &1.day == 1))

    assert Enum.map(ticks(~D[2000-06-01], ~D[2010-06-01]), & &1.year) == Enum.to_list(2001..2010)

    assert Enum.map(ticks(~D[2000-01-01], ~D[2024-01-01]), & &1.year) ==
             Enum.to_list(2000..2024//2)

    assert Enum.map(ticks(~D[1900-01-01], ~D[2000-01-01]), & &1.year) ==
             Enum.to_list(1900..2000//10)

    assert Enum.map(ticks(~D[1700-06-01], ~D[2000-06-01]), & &1.year) ==
             Enum.to_list(1720..2000//20)

    assert ticks(~U[2024-01-01 00:00:05Z], ~U[2024-01-01 00:00:05Z]) == [~U[2024-01-01 00:00:05Z]]

    assert ticks(~D[2024-01-08], ~D[2024-01-01]) ==
             Enum.reverse(ticks(~D[2024-01-01], ~D[2024-01-08]))

    nice = built(~U[2024-01-01 12:00:00Z], ~U[2024-01-11 12:00:00Z]) |> Time.nice()
    assert nice.domain == [~U[2024-01-01 00:00:00Z], ~U[2024-01-12 00:00:00Z]]

    assert Time.nice(built(~D[2000-06-01], ~D[2010-06-01])).domain ==
             [~U[2000-01-01 00:00:00Z], ~U[2011-01-01 00:00:00Z]]

    aligned = built(~U[2024-01-01 00:00:00Z], ~U[2024-01-08 00:00:00Z])
    assert Time.nice(aligned).domain == aligned.domain
  end

  defp domains do
    gen all(
          start <- integer(0..4_000_000_000),
          span <- integer(60..(200 * 365 * 86_400)),
          count <- integer(2..20)
        ) do
      {DateTime.from_unix!(start), DateTime.from_unix!(start + span), count}
    end
  end

  property "ticks are ascending, inside the domain, about count long, each on a boundary of its interval" do
    check all({d0, d1, count} <- domains()) do
      list = ticks(d0, d1, count)
      assert list == Enum.sort(list, DateTime)
      assert list == Enum.uniq(list)
      assert Enum.all?(list, &(DateTime.compare(&1, d0) != :lt))
      assert Enum.all?(list, &(DateTime.compare(&1, d1) != :gt))
      assert length(list) <= 2.2 * count + 2
      assert length(list) >= count / 2.2 - 2

      {unit, n} = Time.interval(DateTime.to_unix(d1) - DateTime.to_unix(d0), count)

      for tick <- list do
        unix = DateTime.to_unix(tick)
        date = DateTime.to_date(tick)

        case unit do
          :second -> assert rem(unix, n) == 0
          :minute -> assert rem(unix, 60 * n) == 0
          :hour -> assert rem(unix, 3600 * n) == 0
          :day -> assert midnight?(tick) and rem(date.day - 1, n) == 0
          :week -> assert midnight?(tick) and Date.day_of_week(date) == 1
          :month -> assert midnight?(tick) and date.day == 1 and rem(date.month - 1, n) == 0
          :year -> assert midnight?(tick) and date.month == 1 and rem(date.year, n) == 0
        end
      end
    end
  end

  test "a domain element of another kind is a fault at its index" do
    assert Time.domain(Time.new(), [~D[2024-01-01], "2024"]) == {:error, [{[1], {:type, :time}}]}

    assert Time.domain(Time.new(), [1.5, nil]) ==
             {:error, [{[0], {:type, :time}}, {[1], {:type, :time}}]}

    assert Time.domain(Time.new(), ~D[2024-01-01]) == {:error, [{[], {:type, :pair}}]}
  end
end
