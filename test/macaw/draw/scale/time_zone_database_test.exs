defmodule Macaw.Draw.Scale.TimeZoneDatabaseTest do
  # A host without a time zone database (spec/06 §8.4): Elixir's default
  # Calendar.UTCOnlyTimeZoneDatabase shows no zone but Etc/UTC, and a zoned time scale says
  # so by name as a value. The database is global, so this module swaps it synchronously
  # and restores the suite's own on exit.
  use ExUnit.Case, async: false

  alias Macaw.Draw.Scale.Time

  setup do
    suite = Calendar.get_time_zone_database()
    Calendar.put_time_zone_database(Calendar.UTCOnlyTimeZoneDatabase)
    on_exit(fn -> Calendar.put_time_zone_database(suite) end)
  end

  test "a host with no database refuses the zone by name, never falling back to UTC" do
    assert Time.check_zone("America/New_York") == {:error, :utc_only_time_zone_database}

    assert Time.zone(Time.new(), "America/New_York") ==
             {:error, [{[], {:zone, "America/New_York", :utc_only_time_zone_database}}]}

    # A scale zoned while a database was configured reports the zone it can no longer show.
    %Time{} = dated = Time.domain!(Time.new(), [~D[2024-01-01], ~D[2024-02-01]])
    scale = %{dated | zone: "Europe/Paris"}

    assert Time.ticks(scale, 4) ==
             {:error, [{[], {:zone, "Europe/Paris", :utc_only_time_zone_database}}]}
  end
end
