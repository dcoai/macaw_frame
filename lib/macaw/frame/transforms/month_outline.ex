defmodule Macaw.Frame.Transforms.MonthOutline do
  @moduledoc """
  The `month_outline` step (spec/04 §7.1, spec/13 §7.1): a calendar heatmap's month
  outlines, a frame concern (`needs: [:frame]`), drawn by a `path` layer.

  Its rows are days with their calendar parts (`macaw_data`'s `time_parts`): `fields:
  [week, weekday]` (`["week", "weekday"]` by default) place each day in its cell, and `by`
  (`"month"`) groups the days. The cells are the calendar's own bands: the weeks along
  the plot's width in order of first appearance and the weekdays `1` to `7` down its
  height, each a band scale without padding, as the calendar's frame declares them. A
  month's outline is the closed path around its cells: the column of its first day from
  that day down, its whole weeks, and the column of its last day down to that day, so
  two months meet along a stepped line. One row a month, in order of first appearance,
  with `by` and the outline under `path`. A day without a number for its week, or a weekday
  outside `1` to `7`, places nothing.
  """
  @behaviour Macaw.Data.Transform

  alias Macaw.Data.Operations.Option
  alias Macaw.Draw.IR.Path
  alias Macaw.Draw.Scale
  alias Macaw.Frame.Transforms

  @weekdays [1, 2, 3, 4, 5, 6, 7]

  @impl true
  def name, do: "month_outline"

  @impl true
  def options do
    [
      {"fields",
       %Option{
         type: {:pair, :field},
         default: ["week", "weekday"],
         doc: "each day's week and weekday"
       }},
      {"by", %Option{type: :field, default: "month", doc: "the month a day belongs to"}}
    ]
  end

  @impl true
  def needs, do: [:frame]

  @impl true
  def outputs(node, columns) do
    by = by(node)

    [{Transforms.name_in(Enum.map(columns, &elem(&1, 0)), by) || by, type(columns, by)}] ++
      [{"path", :term}]
  end

  defp type(columns, by), do: Transforms.type_of(columns, by, :number)

  @impl true
  def run(%{"fields" => [week, weekday]} = node, table, context) do
    with {:ok, {width, height}} <- Transforms.size(%{}, context) do
      weeks = Transforms.values(table, week)
      days = Transforms.values(table, weekday)
      months = Transforms.values(table, by(node))

      cells =
        [weeks, days, months]
        |> Enum.zip()
        |> Enum.filter(fn {w, d, _m} -> is_number(w) and d in @weekdays end)

      columns = cells |> Enum.map(&elem(&1, 0)) |> Enum.uniq()
      x = band(columns, width)
      y = band(@weekdays, height)
      order = columns |> Enum.with_index() |> Map.new()

      outlines =
        cells
        |> Enum.group_by(&elem(&1, 2), fn {w, d, _m} -> {Map.fetch!(order, w), w, d} end)
        |> Map.new(fn {month, placed} -> {month, outline(placed, x, y)} end)

      keys = months |> Enum.uniq() |> Enum.filter(&Map.has_key?(outlines, &1))
      [{name, type}, path] = outputs(node, Macaw.Data.Operations.columns(table))

      Transforms.table([{name, type}, path], %{
        name => keys,
        "path" => Enum.map(keys, &Map.fetch!(outlines, &1))
      })
    end
  end

  def run(_node, _table, _context), do: {:error, {"fields", {:type, {:pair, :field}}}}

  defp by(node), do: to_string(Map.get(node, "by") || "month")

  defp band(domain, extent) do
    case Scale.new(:band, domain: domain, range: [0, extent], padding: 0) do
      {:ok, scale} -> scale
      {:error, _faults} -> nil
    end
  end

  # The closed path around a month's cells, `{column, week, weekday}` each: its first
  # day's column from that day down, the columns between, its last day's column down to
  # that day. The first and last day are the least and greatest cells in column order.
  defp outline(placed, x, y) do
    {c0, w0, r0} = Enum.min(placed)
    {c1, w1, r1} = Enum.max(placed)
    {left, right} = {start(x, w0), finish(x, w0)}
    {last_left, last_right} = {start(x, w1), finish(x, w1)}
    {top, bottom} = {start(y, 1), finish(y, 7)}

    points =
      if c0 == c1,
        do: [
          {left, start(y, r0)},
          {right, start(y, r0)},
          {right, finish(y, r1)},
          {left, finish(y, r1)}
        ],
        else: [
          {right, top},
          {last_right, top},
          {last_right, finish(y, r1)},
          {last_left, finish(y, r1)},
          {last_left, bottom},
          {left, bottom},
          {left, start(y, r0)},
          {right, start(y, r0)}
        ]

    polygon(points)
  end

  defp polygon([{x, y} | rest]) do
    rest
    |> Enum.reduce(Path.move_to(Path.new(), x, y), fn {px, py}, path ->
      Path.line_to(path, px, py)
    end)
    |> Path.close()
  end

  defp start(band, value), do: Scale.apply(band, value) * 1.0
  defp finish(band, value), do: start(band, value) + Scale.bandwidth(band)
end
