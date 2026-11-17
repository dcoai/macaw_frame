Calendar.put_time_zone_database(Tz.TimeZoneDatabase)

# macaw_frame's Work, Grid, FrameLoop and PNG (spec/12 §1, §5.1, §5.5; spec/14 §3), the
# package's own.
for name <- ~w(work grid frame_loop png),
    do: Code.require_file(Path.expand("../../test/support/#{name}.ex", __DIR__))

# The pairs: each Frame fixture's visualize design, and the grid's.
for name <- ~w(scenes grid_pair),
    do: Code.require_file(Path.expand("support/#{name}.ex", __DIR__))

# The raster check runs the resvg MACAW_FRAME_RESVG names, as the package's raster tests
# do (spec/14 §6); with none, the :resvg test is excluded and says so.
resvg =
  case System.get_env("MACAW_FRAME_RESVG") do
    nil ->
      IO.puts("no resvg: the :resvg test is excluded (set MACAW_FRAME_RESVG to run it)")
      [:resvg]

    _path ->
      []
  end

ExUnit.start(exclude: [:benchmark | resvg])
