# The uses of a call spec/00 §4.4 bans that macaw_frame keeps, read by ci/rules.exs
# (dco-tek/macaw/macaw#280). Each use names the file, the call, how many sites it allows,
# and why; a test_code entry names a file under lib/ that is test code that ships:
#
#   %{file: "test/x_test.exs", call: "Process.sleep", count: 1, reason: "..."}
#   %{test_code: "lib/x/conformance.ex", reason: "..."}
#
# More or fewer sites than `count` fail the check, so the list shrinks as uses go.
[
  %{
    file: "test/macaw/draw/render/raster_conformance_test.exs",
    call: ":timer.tc",
    count: 1,
    reason:
      "the :benchmark test of spec/12 §5.8 (perf-raster-ms) reports the version probe's and a whole raster render's median milliseconds side by side; excluded from the default suite, whose raster gate counts ports"
  },
  %{
    file: "test/macaw/frame/perf_grid_test.exs",
    call: ":timer.tc",
    count: 1,
    reason:
      "the :benchmark test of spec/12 §5.1 (perf-grid-ms) reports the milliseconds a move stands for; excluded from the default suite, whose gates count reductions"
  },
  %{
    file: "test/macaw/frame/client/canvas_test.exs",
    call: ":timer.tc",
    count: 1,
    reason:
      "the :benchmark test of spec/12 §5.1 (perf-grid-ms) on the canvas commands and the binary canvas; excluded from the default suite, whose gates count reductions"
  },
  %{
    file: "test/macaw/frame/perf_live_test.exs",
    call: ":timer.tc",
    count: 1,
    reason:
      "the :benchmark test of spec/12 §5.5 (perf-live-frame-ms) reports a frame's median and p95 milliseconds; excluded from the default suite, whose gates count reductions"
  }
]
