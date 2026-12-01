defmodule Macaw.Frame.Transforms.Gantt do
  @moduledoc """
  The `gantt` step (spec/04 §5.2, §7.2): tasks as bars against a time axis, in rows grouped
  by section, laid out by `Macaw.Draw.Layout.Gantt` (macaw_draw spec/08 §14) across the plot
  (`needs: [:frame]`), for the `node`, `edge`, `lane` and `grid` kinds of a Gantt chart
  or a timeline.

  Its input is the **tasks**, one a row, read by the options naming their columns: `id`
  (a row without one is `"t<row>"`), `label`, `section`, `from` (a `Date`, a `DateTime`
  or a number), `to`, `duration` (`"3d"`, `"2w"`, `"4h"`, `"30m"`, `"10s"`, read when
  there is no `to`), `after` (the ids it waits on, a list or a space-separated text) and
  `state` (a text of words; `milestone` among them, or `milestone: true` for every row,
  makes the task a milestone). A task's start is its `from`, else the latest end of its
  `after`, else the previous task's end (macaw_draw spec/08 §14.1). The time scale spans the tasks'
  starts and ends across the plot's width from `left` (`0`, the room a section's header
  takes), its ticks the grid, one each 80 pixels of it; every row is moved down by `top` (`24`), the grid's header. `row_height` (`24`) and `row_pad` (`4`) reach the
  layout.

  Outputs, one table each:

  - `"bars"`: the task rows that are no milestone, with `x`, `y` (the center), `width`,
    `height`, `x0`, `y0`, `x1`, `y1`: what a `node` draws; and `start` and `end`, the
    task's start and end as the layout resolved them, what a summary says;
  - `"milestones"`: the milestone rows with `x`, `y`, `width`, `height` and `shape`
    `diamond`, and `start` and `end`, both its date;
  - `"dependencies"`: `source`, `target` and the routed `path`, one per `after` edge, with
    its ends' places and bearings: what an `edge` draws;
  - `"grid"`: one row per tick, `x0` the tick, `x1` the next tick (the plot's right edge
    for the last), `label` the tick written by the scale's format, `y0`, `y1`: what a
    `grid` draws;
  - `"sections"`: one row per section, `label` (`""` for the unnamed), `y0`, `y1`: what a
    horizontal `lane` draws.

  A task with no start is `{"from", :required}`; an `after` naming no task
  `{"after", {:unknown_task, id}}`; a cycle `{"after", {:cycle, ids}}`; an end before its
  start `{"to", :before_start}`.
  """
  @behaviour Macaw.Data.Transform

  alias Macaw.Data.Operations
  alias Macaw.Data.Operations.Option
  alias Macaw.Data.Table
  alias Macaw.Draw.Format
  alias Macaw.Draw.Layout.Gantt
  alias Macaw.Draw.Scale.{Linear, Time}
  alias Macaw.Frame.Transforms
  alias Macaw.Frame.Transforms.Diagrams

  @units %{"s" => :second, "m" => :minute, "h" => :hour, "d" => :day, "w" => :week}
  @box ~w(x y width height x0 y0 x1 y1)
  # The least width of a grid column, so its header reads.
  @column 80
  @ends ~w(start_x start_y start_angle end_x end_y end_angle)
  # A task's resolved start and end, as the layout placed it, what a summary says.
  @span [{"start", :term}, {"end", :term}]

  @impl true
  def name, do: "gantt"

  @doc "What the frame is called when a data layer's rows are laid out by this step (spec/11 §2.2)."
  @spec phrase() :: String.t()
  def phrase, do: "Gantt chart"

  @doc """
  What the frame is called by this step's node (spec/13 §7.3): a `"timeline"` when every
  task is a milestone, else a `"Gantt chart"`.
  """
  @spec phrase(map()) :: String.t()
  def phrase(%{"milestone" => true}), do: "timeline"
  def phrase(_node), do: phrase()

  @impl true
  def options do
    [
      {"id", %Option{type: :name, default: "id", doc: "the tasks' id column"}},
      {"label", %Option{type: :name, default: "label", doc: "the tasks' label column"}},
      {"section", %Option{type: :name, default: "section", doc: "the tasks' section column"}},
      {"from", %Option{type: :name, default: "from", doc: "the tasks' start column"}},
      {"to", %Option{type: :name, default: "to", doc: "the tasks' end column"}},
      {"duration", %Option{type: :name, default: "duration", doc: "the tasks' duration column"}},
      {"after", %Option{type: :name, default: "after", doc: "the tasks' predecessors column"}},
      {"state", %Option{type: :name, default: "state", doc: "the tasks' state column"}},
      {"milestone", %Option{type: :boolean, default: false, doc: "every task a milestone"}},
      {"row_height", %Option{type: :positive, default: 24, doc: "a task row's height"}},
      {"row_pad", %Option{type: :number, default: 4, doc: "a bar's inset in its row"}},
      {"top", %Option{type: :number, default: 24, doc: "the grid header above the rows"}},
      {"left",
       %Option{type: :number, default: 0, doc: "the section headers left of the time axis"}},
      {"output",
       %Option{
         type: {:enum, [:bars, :milestones, :dependencies, :grid, :sections]},
         default: :bars,
         doc: "the rows answered"
       }}
    ]
  end

  @impl true
  def needs, do: [:frame]

  @impl true
  def outputs(%{"output" => :dependencies}, _columns),
    do: [{"source", :term}, {"target", :term}, {"path", :term}] ++ numbers(@ends)

  def outputs(%{"output" => :grid}, _columns),
    do: [{"x0", :number}, {"x1", :number}, {"label", :term}, {"y0", :number}, {"y1", :number}]

  def outputs(%{"output" => :sections}, _columns),
    do: [{"label", :term}, {"y0", :number}, {"y1", :number}]

  def outputs(%{"output" => :milestones}, columns),
    do: Transforms.merged(columns, numbers(@box) ++ [{"shape", :term}] ++ @span)

  def outputs(_node, columns), do: Transforms.merged(columns, numbers(@box) ++ @span)

  defp numbers(names), do: Enum.map(names, &{&1, :number})

  @impl true
  def run(node, %Table{} = table, context) do
    columns = outputs(node, Operations.columns(table))

    with {:ok, {w, _h}} <- Transforms.size(node, context),
         {:ok, gantt} <- layout(node, w),
         tasks = tasks(node, table),
         {:ok, scale} <- scale(gantt, tasks, {node["left"], w}),
         {:ok, result} <- generate(gantt, tasks, scale) do
      answer(node["output"], node, table, result, scale, w, columns)
    end
  end

  def run(_node, _table, _context), do: {:error, {"op", {:type, :table}}}

  # The grid's ticks: one each `@column` pixels of the time axis, at least two.
  defp layout(node, w) do
    ticks = max(2, trunc((w - node["left"]) / @column))

    case Gantt.new(row_height: node["row_height"], row_pad: node["row_pad"], ticks: ticks) do
      {:ok, gantt} -> {:ok, gantt}
      {:error, faults} -> fault(faults)
    end
  end

  # Each row a task map, its fields read from the columns the options name.
  defp tasks(node, table) do
    every? = node["milestone"] == true

    [
      Transforms.values(table, node["id"]),
      Transforms.values(table, node["section"]),
      Transforms.values(table, node["from"]),
      Transforms.values(table, node["to"]),
      Transforms.values(table, node["duration"]),
      Transforms.values(table, node["after"]),
      Transforms.values(table, node["state"])
    ]
    |> Enum.zip()
    |> Enum.with_index()
    |> Enum.map(fn {{id, section, from, to, duration, after_, state}, i} ->
      %{
        id: Diagrams.name(id) || "t#{i}",
        row: i,
        section: Diagrams.name(section),
        start: from,
        end: to || duration(duration),
        after: after_ids(after_),
        milestone: every? or milestone?(state)
      }
      |> Enum.reject(fn {_key, value} -> value == nil end)
      |> Map.new()
    end)
  end

  defp duration(text) when is_binary(text) do
    case Regex.run(~r/^\s*(\d+(?:\.\d+)?)\s*([smhdw])\s*$/, text) do
      [_all, n, unit] -> {number(n), Map.fetch!(@units, unit)}
      nil -> nil
    end
  end

  defp duration(_value), do: nil

  defp number(text) do
    case Integer.parse(text) do
      {n, ""} -> n
      _decimal -> String.to_float(text)
    end
  end

  defp after_ids(nil), do: nil
  defp after_ids(""), do: nil
  defp after_ids(ids) when is_list(ids), do: Enum.map(ids, &Diagrams.name/1)
  defp after_ids(text) when is_binary(text), do: String.split(text)
  defp after_ids(other), do: [Diagrams.name(other)]

  defp milestone?(state) when is_binary(state), do: "milestone" in String.split(state, [",", " "])
  defp milestone?(_state), do: false

  # The scale across the plot spanning every task's start and end, resolved by a first
  # layout under a placeholder scale; numbers lay out on a linear scale.
  defp scale(gantt, tasks, range) do
    numeric? = Enum.any?(tasks, &is_number(Map.get(&1, :start)))

    probe =
      if numeric?,
        do: linear([0, 1], range),
        else: time([~D[1970-01-01], ~D[1970-01-02]], range)

    with {:ok, scale} <- probe,
         {:ok, laid} <- generate(gantt, tasks, scale) do
      times =
        Enum.flat_map(laid.bars, &[&1.start, &1.end]) ++ Enum.map(laid.milestones, & &1.start)

      case Enum.min_max_by(times, &instant/1, fn -> nil end) do
        nil ->
          probe

        {lo, hi} ->
          if numeric?, do: linear(spread(lo, hi), range), else: time(spread(lo, hi), range)
      end
    end
  end

  defp spread(lo, hi) when is_number(lo) and is_number(hi) and lo == hi, do: [lo, lo + 1]
  defp spread(%Date{} = lo, %Date{} = hi) when lo == hi, do: [lo, Date.add(hi, 1)]

  defp spread(lo, hi) do
    if instant(lo) == instant(hi), do: [lo, DateTime.add(as_datetime(hi), 86_400)], else: [lo, hi]
  end

  defp as_datetime(%DateTime{} = t), do: t
  defp as_datetime(%NaiveDateTime{} = t), do: DateTime.from_naive!(t, "Etc/UTC")
  defp as_datetime(%Date{} = d), do: DateTime.new!(d, ~T[00:00:00], "Etc/UTC")

  # A time's order key: microseconds since the epoch, a number as it is.
  defp instant(%DateTime{} = t), do: DateTime.to_unix(t, :microsecond)

  defp instant(%NaiveDateTime{} = t),
    do: NaiveDateTime.diff(t, ~N[1970-01-01 00:00:00], :microsecond)

  defp instant(%Date{} = d), do: Date.diff(d, ~D[1970-01-01]) * 86_400_000_000
  defp instant(n) when is_number(n), do: n
  defp instant(_other), do: 0

  defp linear(domain, {left, width}) do
    with {:ok, scale} <- Linear.domain(Linear.new(), domain),
         {:ok, scale} <- Linear.range(scale, [min(left, width), width]),
         do: {:ok, scale},
         else: (_fault -> {:error, {"from", {:type, :instant}}})
  end

  defp time(domain, {left, width}) do
    with {:ok, scale} <- Time.domain(Time.new(), domain),
         {:ok, scale} <- Time.range(scale, [min(left, width), width]),
         do: {:ok, scale},
         else: (_fault -> {:error, {"from", {:type, :instant}}})
  end

  defp generate(gantt, tasks, scale) do
    case Gantt.generate(gantt, tasks, scale) do
      {:ok, result} -> {:ok, result}
      {:error, faults} -> fault(faults)
    end
  end

  defp fault([{[:tasks, _i, key], reason} | _]) when key in [:start, :end, :after],
    do: {:error, {Map.fetch!(%{start: "from", end: "to", after: "after"}, key), reason}}

  defp fault([{[:tasks, _i, :id], reason} | _]), do: {:error, {"id", reason}}
  defp fault([{_path, reason} | _]), do: {:error, {"op", reason}}

  defp answer(:bars, node, table, result, _scale, _w, columns) do
    top = node["top"]
    bars = result.bars

    added = %{
      "x" => Enum.map(bars, &((&1.x0 + &1.x1) / 2)),
      "y" => Enum.map(bars, &((&1.y0 + &1.y1) / 2 + top)),
      "width" => Enum.map(bars, &(&1.x1 - &1.x0)),
      "height" => Enum.map(bars, &(&1.y1 - &1.y0)),
      "x0" => Enum.map(bars, & &1.x0),
      "y0" => Enum.map(bars, &(&1.y0 + top)),
      "x1" => Enum.map(bars, & &1.x1),
      "y1" => Enum.map(bars, &(&1.y1 + top)),
      "start" => Enum.map(bars, & &1.start),
      "end" => Enum.map(bars, & &1.end)
    }

    picked(table, bars, added, columns)
  end

  defp answer(:milestones, node, table, result, _scale, _w, columns) do
    top = node["top"]
    ms = result.milestones

    added = %{
      "x" => Enum.map(ms, & &1.x),
      "y" => Enum.map(ms, &(&1.y + top)),
      "width" => Enum.map(ms, &(2 * &1.size)),
      "height" => Enum.map(ms, &(2 * &1.size)),
      "x0" => Enum.map(ms, &(&1.x - &1.size)),
      "y0" => Enum.map(ms, &(&1.y - &1.size + top)),
      "x1" => Enum.map(ms, &(&1.x + &1.size)),
      "y1" => Enum.map(ms, &(&1.y + &1.size + top)),
      "shape" => Enum.map(ms, fn _m -> "diamond" end),
      "start" => Enum.map(ms, & &1.start),
      "end" => Enum.map(ms, & &1.start)
    }

    picked(table, ms, added, columns)
  end

  defp answer(:dependencies, node, _table, result, _scale, _w, columns) do
    deps = result.dependencies
    paths = Enum.map(deps, &Diagrams.moved(&1.path, {0, node["top"]}))
    starts = Enum.map(paths, &Diagrams.start/1)
    ends = Enum.map(paths, &Diagrams.finish/1)

    Transforms.table(columns, %{
      "source" => Enum.map(deps, & &1.from),
      "target" => Enum.map(deps, & &1.to),
      "path" => paths,
      "start_x" => Enum.map(starts, &elem(&1, 0)),
      "start_y" => Enum.map(starts, &elem(&1, 1)),
      "start_angle" => Enum.map(starts, &elem(&1, 2)),
      "end_x" => Enum.map(ends, &elem(&1, 0)),
      "end_y" => Enum.map(ends, &elem(&1, 1)),
      "end_angle" => Enum.map(ends, &elem(&1, 2))
    })
  end

  defp answer(:grid, node, _table, result, scale, w, columns) do
    xs = Enum.map(result.grid, & &1.x)
    format = format(scale)
    bottom = node["top"] + result.height

    Transforms.table(columns, %{
      "x0" => xs,
      "x1" => tl(xs) ++ [w],
      "label" => Enum.map(result.grid, &Format.write(format, &1.tick)),
      "y0" => Enum.map(xs, fn _x -> 0 end),
      "y1" => Enum.map(xs, fn _x -> bottom end)
    })
  end

  defp answer(:sections, node, _table, result, _scale, _w, columns) do
    top = node["top"]
    sections = result.sections

    Transforms.table(columns, %{
      "label" => Enum.map(sections, &(&1.name || "")),
      "y0" => Enum.map(sections, &(&1.y0 + top)),
      "y1" => Enum.map(sections, &(&1.y1 + top))
    })
  end

  defp format(scale) do
    case Format.for_scale(scale) do
      {:ok, format} -> format
      _none -> nil
    end
  end

  defp picked(table, records, added, columns),
    do:
      Transforms.table(
        columns,
        Map.merge(Transforms.picked(table, Enum.map(records, & &1.row)), added)
      )
end
