defmodule Macaw.Frame.PackedDrawTest do
  # A line drawn from its pixel binaries (spec/04 §1.12, macaw_frame#62): runs, M4, gaps
  # and the summary read from the binaries, held to the per-row drawing.
  use ExUnit.Case, async: true
  use ExUnitProperties

  import Macaw.Frame.Test.LayerDraw

  alias Macaw.Frame.Layer.Device
  alias Macaw.Frame.Layers.Line

  @nan <<0, 0, 0, 0, 0, 0, 0xF8, 0x7F>>

  defp pixels(column),
    do: for(v <- column, into: <<>>, do: if(v, do: <<v::float-little-64>>, else: @nan))

  # The per-row drawing's runs: placed points, broken at an unplaced one and before a gap.
  defp listed_runs(xs, ys, breaks) do
    {runs, run} =
      [xs, ys]
      |> Enum.zip_with(& &1)
      |> Enum.with_index()
      |> Enum.reduce({[], []}, fn {[x, y], i}, {runs, run} ->
        cond do
          x == nil or y == nil -> {ended(run, runs), []}
          i in breaks -> {ended(run, runs), [{x, y}]}
          true -> {runs, [{x, y} | run]}
        end
      end)

    Enum.reverse(ended(run, runs))
  end

  defp ended([], runs), do: runs
  defp ended(run, runs), do: [Enum.reverse(run) | runs]

  defp pixel,
    do: StreamData.one_of([StreamData.constant(nil), StreamData.float(min: 0.0, max: 99.0)])

  # layers-device-packed
  @tag verifies: ["spec/04-layer-kinds.md#layers-device-packed"]
  test "over generated pixel binaries with unplaced rows and gaps, the runs and M4 points read from the binaries are the per-row drawing's at every limit; a line drawn from its binaries writes the per-row path, and its summary the per-row count, extremes and reach",
    do: layers_device_packed()

  defp layers_device_packed do
    check all(
            n <- StreamData.integer(0..60),
            xs <- StreamData.list_of(pixel(), length: n),
            ys <- StreamData.list_of(pixel(), length: n),
            breaks <- StreamData.list_of(StreamData.integer(0..max(n - 1, 0)), max_length: 4),
            limit <- StreamData.integer(1..12)
          ) do
      xs = Enum.sort_by(xs, &(&1 || 0.0))
      breaks = if n == 0, do: [], else: breaks |> Enum.uniq() |> Enum.sort()
      at = {0, 1, limit}
      {xb, yb} = {pixels(xs), pixels(ys)}
      runs = Device.runs(xb, yb, breaks)
      listed = listed_runs(xs, ys, breaks)

      assert Enum.map(runs, fn {a, b} -> Device.points(xb, yb, a, b) end) == listed

      assert Enum.map(runs, fn {a, b} -> Device.m4_slots(xb, yb, a, b, at) end) ==
               Device.m4(listed, at)
    end

    # A line over a window field with a gap, past its limit: from the binaries, as row by row.
    schema =
      Macaw.Data.Schema.new!(%{
        "t" => %{type: :number, window: true},
        "v" => %{type: :number, continuity: 0.01}
      })

    rows =
      for i <- 0..1_999, i not in 700..710, do: %{"t" => i / 200, "v" => 5 + 4 * :math.sin(i / 9)}

    frame = %{
      kind: "cartesian",
      margin: %{top: 0, right: 0, bottom: 0, left: 0},
      scales: %{
        "x" => %{kind: :linear, domain: [0, 10]},
        "y" => %{kind: :linear, domain: [0, 10]}
      }
    }

    node = %{kind: "line", channels: %{"x" => "t", "y" => "v"}}
    {group, _svg, layer, model} = draw(node, rows, frame, size: {100, 100}, schema: schema)
    [path] = of_type(group, :path)

    # The same rows drawn per row: a constant series takes the line off its packed path.
    series = Enum.map(rows, &Map.put(&1, "s", "a"))
    keyed = %{node | channels: Map.put(node.channels, "series", "s")}
    {per_row, _, _, _} = draw(keyed, series, frame, size: {100, 100}, schema: schema)
    [listed] = of_type(per_row, :path)
    assert d(path) == d(listed)
    assert length(String.split(d(path), "M")) == 3

    summary = Line.summary(layer, table(rows), model)
    vs = Enum.map(rows, & &1["v"])
    assert {summary.count, length(summary.reach)} == {length(rows), length(rows)}
    assert summary.reach == Enum.to_list(0..(length(rows) - 1))

    assert [%{least: least, greatest: greatest}] = summary.extremes
    assert Enum.at(vs, least) == Enum.min(vs) and Enum.at(vs, greatest) == Enum.max(vs)
  end
end
