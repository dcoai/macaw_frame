Calendar.put_time_zone_database(Tz.TimeZoneDatabase)

# The raster tests run the resvg binary MACAW_FRAME_RESVG names, passed as the :resvg
# option (spec/14 §6): a value naming nothing executable stops the suite, and no binary at
# all excludes the :resvg tests with one line. No application environment is set.
exclude =
  case Macaw.Frame.Test.Resvg.setup() do
    :ok ->
      []

    {:exclude, line} ->
      IO.puts(line)
      [:resvg]

    {:stop, line} ->
      IO.puts(:stderr, line)
      System.halt(1)
  end

# A time is a :benchmark test, run on demand (`mix test --only benchmark`), never a gate:
# the default suite counts reductions alone (spec/12 §1.1).
ExUnit.start(
  exclude: [:benchmark | exclude],
  formatters: [ExUnit.CLIFormatter, Surfex.ExUnitFormatter]
)
