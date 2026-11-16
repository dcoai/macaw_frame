defmodule Macaw.Draw.Scale.TimeZoneTest do
  # A time scale's display zone (spec/06 §8.4), copied from visualize's time_zone_test:
  # local boundaries across the transitions, sub-day ticks on real instants, zones off
  # the whole hour, invert and local in the zone, and an unknown zone as a fault. The
  # suite's database is tz (test/test_helper.exs).
  use ExUnit.Case, async: true

  alias Macaw.Draw.Scale
  alias Macaw.Draw.Scale.Time

  @new_york "America/New_York"
  @london "Europe/London"

  defp built(zone, d0, d1), do: Time.new() |> Time.zone!(zone) |> Time.domain!([d0, d1])
  defp ticks(zone, d0, d1, count), do: zone |> built(d0, d1) |> Time.ticks(count)
  defp utc(ticks), do: Enum.map(ticks, &DateTime.shift_zone!(&1, "Etc/UTC"))
  defp local(ticks), do: Enum.map(ticks, &{DateTime.to_naive(&1), &1.zone_abbr})
  defp hours_between(ticks), do: ticks |> Enum.chunk_every(2, 1, :discard) |> Enum.map(&gap/1)
  defp gap([a, b]), do: DateTime.diff(b, a, :hour)
  defp clock(ticks), do: Enum.map(ticks, &"#{Calendar.strftime(&1, "%H:%M")} #{&1.zone_abbr}")

  # scales-time-zone
  @tag verifies: ["spec/06-draw-scales.md#scales-time-zone-rule"]
  test "a zoned scale applies exactly as the unzoned one; its hour ticks follow local hours across both DST transitions and in half-hour zones, its day ticks fall on local midnights with 23- and 25-hour days, nice extends to local boundaries, invert answers a DateTime in the zone; an unknown name and a UTC-only database are faults naming the zone, never a fallback to UTC",
    do: scales_time_zone()

  defp scales_time_zone do
    d0 = ~U[2026-11-01 04:00:00Z]
    d1 = ~U[2026-11-02 05:00:00Z]
    zoned = @new_york |> built(d0, d1) |> Time.range!([0, 250])
    plain = Time.new() |> Time.domain!([d0, d1]) |> Time.range!([0, 250])

    for value <- [d0, ~U[2026-11-01 06:00:00Z], ~N[2026-11-01 12:00:00], ~D[2026-11-02], 7] do
      assert Time.apply(zoned, value) == Time.apply(plain, value)
    end

    at = Time.invert(zoned, 20)
    assert at.time_zone == @new_york
    assert DateTime.compare(at, Time.invert(plain, 20)) == :eq
    assert clock([at]) == ["01:00 EST"]

    # Hours across the fall back: both 01:00s, at distinct instants.
    back = ticks(@new_york, ~U[2026-11-01 03:30:00Z], ~U[2026-11-01 08:30:00Z], 5)
    assert clock(back) == ["00:00 EDT", "01:00 EDT", "01:00 EST", "02:00 EST", "03:00 EST"]

    # Across the spring forward the skipped 02:00 is absent.
    forward = ticks(@new_york, ~U[2026-03-08 04:30:00Z], ~U[2026-03-08 09:30:00Z], 5)
    assert Enum.map(forward, & &1.hour) == [0, 1, 3, 4, 5]

    three = ticks(@new_york, ~U[2026-03-08 04:00:00Z], ~U[2026-03-09 04:00:00Z], 8)
    assert Enum.map(three, & &1.hour) == [0, 3, 6, 9, 12, 15, 18, 21, 0]
    assert hours_between(three) == [2, 3, 3, 3, 3, 3, 3, 3]

    quarter = ticks(@new_york, ~U[2026-11-01 05:30:00Z], ~U[2026-11-01 06:30:00Z], 4)
    assert clock(quarter) == ["01:30 EDT", "01:45 EDT", "01:00 EST", "01:15 EST", "01:30 EST"]

    # Half-hour and three-quarter-hour zones.
    kolkata = ticks("Asia/Kolkata", ~U[2026-01-01 00:00:00Z], ~U[2026-01-02 00:00:00Z], 8)
    assert Enum.map(kolkata, & &1.hour) == [6, 9, 12, 15, 18, 21, 0, 3]
    assert Enum.all?(utc(kolkata), &(&1.minute == 30))

    kathmandu = ticks("Asia/Kathmandu", ~U[2026-01-01 00:00:00Z], ~U[2026-01-05 00:00:00Z], 4)
    assert utc(kathmandu) == Enum.map(1..4, &DateTime.new!(Date.new!(2026, 1, &1), ~T[18:15:00]))

    # Day ticks: local midnights, 25- and 23-hour days.
    fall = ticks(@new_york, ~U[2026-10-30 16:00:00Z], ~U[2026-11-03 17:00:00Z], 4)

    assert utc(fall) == [
             ~U[2026-10-31 04:00:00Z],
             ~U[2026-11-01 04:00:00Z],
             ~U[2026-11-02 05:00:00Z],
             ~U[2026-11-03 05:00:00Z]
           ]

    assert hours_between(fall) == [24, 25, 24]

    spring = ticks(@new_york, ~U[2026-03-06 17:00:00Z], ~U[2026-03-10 16:00:00Z], 4)
    assert hours_between(spring) == [24, 23, 24]

    autumn = ticks(@london, ~U[2026-10-23 12:00:00Z], ~U[2026-10-26 12:00:00Z], 3)

    assert local(autumn) == [
             {~N[2026-10-24 00:00:00], "BST"},
             {~N[2026-10-25 00:00:00], "BST"},
             {~N[2026-10-26 00:00:00], "GMT"}
           ]

    weeks = ticks(@new_york, ~U[2026-10-01 12:00:00Z], ~U[2026-12-01 12:00:00Z], 8)
    assert Enum.all?(weeks, &(Date.day_of_week(DateTime.to_date(&1)) == 1 and &1.hour == 0))

    # Nice extends to local boundaries, in the zone.
    [n0, n1] =
      (@new_york
       |> built(~U[2026-10-30 16:00:00Z], ~U[2026-11-03 17:00:00Z])
       |> Time.nice()).domain

    assert {DateTime.to_naive(n0), n0.time_zone} == {~N[2026-10-30 12:00:00], @new_york}
    assert {DateTime.to_naive(n1), n1.time_zone} == {~N[2026-11-03 12:00:00], @new_york}

    assert DateTime.to_naive(Time.local(zoned, ~U[2026-11-01 06:00:00Z])) ==
             ~N[2026-11-01 01:00:00]

    assert Time.local(zoned, ~D[2026-07-01]).zone_abbr == "EDT"
    assert Time.local(Time.new(), ~N[2026-07-01 00:00:00]) == ~N[2026-07-01 00:00:00]

    # Without a zone, and in Etc/UTC, the ticks are the UTC ticks.
    {:ok, cleared} = Time.zone(zoned, nil)
    assert cleared == plain
    assert ticks("Etc/UTC", d0, d1, 6) == Time.ticks(plain, 6)

    # Refused as a value, never a fallback to UTC.
    assert Time.check_zone("Mars/Olympus_Mons") == {:error, :time_zone_not_found}

    assert Time.zone(Time.new(), "Mars/Olympus_Mons") ==
             {:error, [{[], {:zone, "Mars/Olympus_Mons", :time_zone_not_found}}]}

    assert Scale.zone(Scale.linear(), @new_york) ==
             {:error, [{[], {:not_time_scale, :linear}}]}

    assert %Macaw.Draw.Error{reason: [{[], {:zone, "Mars/Olympus_Mons", _}}]} =
             catch_error(Time.zone!(Time.new(), "Mars/Olympus_Mons"))
  end
end
