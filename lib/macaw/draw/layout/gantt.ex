defmodule Macaw.Draw.Layout.Gantt do
  @moduledoc """
  The Gantt time grid (spec/08 §14): tasks as bars against a time axis, in rows grouped by
  section, with dependency arrows and the grid behind them.

      iex> alias Macaw.Draw.Layout.Gantt
      iex> alias Macaw.Draw.Scale.Linear
      iex> scale = Linear.new() |> Linear.domain!([0, 10]) |> Linear.range!([0, 100])
      iex> {:ok, gantt} = Gantt.new(row_height: 20, row_pad: 2)
      iex> tasks = [%{id: "a", start: 0, end: 4}, %{id: "b", after: ["a"], end: {3, :second}}]
      iex> {:ok, result} = Gantt.generate(gantt, tasks, scale)
      iex> Enum.map(result.bars, &{&1.id, &1.x0, &1.x1})
      [{"a", 0.0, 40.0}, {"b", 40.0, 70.0}]

  Times are mapped through `scale`, a `Macaw.Draw.Scale.Time` (or `Linear`, for a grid of
  numbers) whose range is the plot's width, and the scale's ticks are the grid.

  **Resolving times** (§14.1), in task order as a topological walk of `after`: a task's
  start is its `start`, else the latest end of its `after` tasks, else the previous task's
  end (Mermaid's rule); its end is its `end`, or its start plus a `{duration, unit}`
  (seconds for `:second` to `:hour`, **calendar days in UTC** for `:day` and `:week`; a
  `Date` start adds days, a number start adds the duration's seconds), or its start for a
  milestone (spec/08 decision 12).

  **Layout** (§14.3): sections in order of first appearance (the unnamed `nil` section
  first), tasks in input order within their section, each row `row_height` tall with
  `section_header` before each section's first; bars inset by `row_pad`, a milestone a
  diamond at its start; one orthogonal arrow per `after` edge from the predecessor's end to
  the successor's start, routed around a successor that starts too early; one grid line
  per tick, one shade per `excludes` span clipped to the range, and the `now` line when
  given and in range.

  Options (§14.2), checked by `new/1`:

  | Option | Default |
  |---|---|
  | `row_height` | `24` |
  | `row_pad` | `4` |
  | `section_header` | `0` |
  | `milestone_size` | `0.6` |
  | `elbow` | `8` |
  | `now` | `nil`, an instant or number; never the clock |
  | `excludes` | `[]`, `[{from, to}]` spans already expanded by the caller |
  | `ticks` | `nil` (10), the tick count passed to the scale's ticks |
  """

  alias Macaw.Draw.Layout
  alias Macaw.Draw.Layout.Gantt.Result
  alias Macaw.Draw.Scale
  alias Macaw.Draw.Scale.{Linear, Time}
  alias Macaw.Layers.Fault

  @units [:second, :minute, :hour, :day, :week]
  @seconds %{second: 1, minute: 60, hour: 3600, day: 86_400, week: 604_800}

  defstruct row_height: 24,
            row_pad: 4,
            section_header: 0,
            milestone_size: 0.6,
            elbow: 8,
            now: nil,
            excludes: [],
            ticks: nil

  @type t :: %__MODULE__{
          row_height: number(),
          row_pad: number(),
          section_header: number(),
          milestone_size: number(),
          elbow: number(),
          now: term(),
          excludes: [{term(), term()}],
          ticks: number() | nil
        }

  @doc "The duration units: `[:second, :minute, :hour, :day, :week]`."
  @spec units() :: [atom()]
  def units, do: @units

  @doc "`new/1` with every option at its default."
  @spec new() :: {:ok, t()}
  def new, do: new([])

  @doc """
  The layout of `opts` (§14.2): `{:ok, gantt}` or `{:error, faults}`. A `now` that is no
  instant or number is `{[:now], {:type, :instant}}`, an `excludes` entry that is no pair of
  them `{[:excludes, i], {:type, :span}}`.
  """
  @spec new(keyword() | map()) :: {:ok, t()} | Layout.error()
  def new(opts) do
    schema = [
      {:row_height, 24, :positive_number},
      {:row_pad, 4, :non_negative_number},
      {:section_header, 0, :non_negative_number},
      {:milestone_size, 0.6, :non_negative_number},
      {:elbow, 8, :non_negative_number},
      {:now, nil, {:nil_or, {:check, &instant/1}}},
      {:excludes, [], {:check, &excludes/1}},
      {:ticks, nil, {:nil_or, :positive_number}}
    ]

    with {:ok, values} <- Layout.check(opts, schema), do: {:ok, struct(__MODULE__, values)}
  end

  defp instant(v), do: if(time?(v), do: {:ok, v}, else: {:error, {:type, :instant}})

  defp excludes(list) when is_list(list) do
    faults = for {span, i} <- Enum.with_index(list), not span?(span), do: {[i], {:type, :span}}

    if faults == [], do: {:ok, list}, else: {:error, faults}
  end

  defp excludes(_other), do: {:error, {:type, :list}}

  defp span?({a, b}), do: time?(a) and time?(b)
  defp span?(_other), do: false

  defp time?(%DateTime{}), do: true
  defp time?(%NaiveDateTime{}), do: true
  defp time?(%Date{}), do: true
  defp time?(v), do: is_number(v)

  @doc """
  The Gantt layout of `tasks` against `scale` (§14.1, §14.3). Each task is a map with `id`
  and the optional `row`, `section`, `start`, `end`, `after`, `milestone` and `progress`.

  Answers `{:ok, %Gantt.Result{}}` or `{:error, faults}`: the first task with no start is
  `{[:tasks, 0, :start], :required}`; an `after` naming no task
  `{[:tasks, i, :after], {:unknown_task, id}}`; a cycle of `after`
  `{[:tasks, i, :after], {:cycle, ids}}`; an end before its start
  `{[:tasks, i, :end], :before_start}`; a task that is no map with an `id`
  `{[:tasks, i], {:type, :task}}`, an id given twice `{[:tasks, i, :id], {:duplicate, id}}`,
  and a field of the wrong kind a type fault at it.
  """
  @spec generate(t(), [map()], Time.t() | Linear.t()) :: {:ok, Result.t()} | Layout.error()
  def generate(%__MODULE__{} = gantt, tasks, %scale_module{} = scale)
      when is_list(tasks) and scale_module in [Time, Linear] do
    with {:ok, tasks} <- read_tasks(tasks),
         {:ok, times} <- resolve(tasks),
         :ok <- placed(tasks, times, scale) do
      {:ok, lay(gantt, tasks, times, scale)}
    end
  end

  def generate(gantt, tasks, scale),
    do:
      Layout.types([
        {gantt, {:layout, __MODULE__}},
        {tasks, :list},
        {scale, {:scale, if(is_struct(scale, Time), do: Time, else: Linear)}}
      ])

  # -- reading ------------------------------------------------------------------------------

  defp read_tasks(tasks) do
    {read, faults, _seen} =
      tasks
      |> Enum.with_index()
      |> Enum.reduce({[], [], MapSet.new()}, fn {task, i}, {read, faults, seen} ->
        case task do
          %{id: id} ->
            more = field_faults(task, i)

            dup =
              if MapSet.member?(seen, id), do: [{[:tasks, i, :id], {:duplicate, id}}], else: []

            entry = %{
              i: i,
              id: id,
              row: Map.get(task, :row),
              section: Map.get(task, :section),
              start: Map.get(task, :start),
              end: Map.get(task, :end),
              after: Map.get(task, :after) || [],
              milestone: Map.get(task, :milestone) == true,
              progress: Map.get(task, :progress)
            }

            {[entry | read], faults ++ more ++ dup, MapSet.put(seen, id)}

          _other ->
            {read, faults ++ [{[:tasks, i], {:type, :task}}], seen}
        end
      end)

    read = Enum.reverse(read)
    ids = MapSet.new(read, & &1.id)

    unknown =
      for t <- read,
          is_list(t.after),
          id <- t.after,
          not MapSet.member?(ids, id),
          do: {[:tasks, t.i, :after], {:unknown_task, id}}

    case faults ++ unknown do
      [] -> {:ok, read}
      faults -> {:error, Fault.sort(Enum.uniq(faults))}
    end
  end

  defp field_faults(task, i) do
    path = fn key -> [:tasks, i, key] end
    start = Map.get(task, :start)
    finish = Map.get(task, :end)
    after_ = Map.get(task, :after)
    progress = Map.get(task, :progress)
    section = Map.get(task, :section)
    row = Map.get(task, :row)

    List.flatten([
      if(start == nil or time?(start), do: [], else: {path.(:start), {:type, :instant}}),
      end_faults(finish, path.(:end)),
      if(after_ == nil or is_list(after_), do: [], else: {path.(:after), {:type, :list}}),
      if(progress == nil or (is_number(progress) and progress >= 0 and progress <= 1),
        do: [],
        else: {path.(:progress), {:type, :unit_interval}}
      ),
      if(section == nil or is_binary(section), do: [], else: {path.(:section), {:type, :string}}),
      if(row == nil or (is_integer(row) and row >= 0),
        do: [],
        else: {path.(:row), {:type, :row}}
      ),
      if(Map.get(task, :milestone) in [nil, true, false],
        do: [],
        else: {path.(:milestone), {:type, :boolean}}
      )
    ])
  end

  defp end_faults(nil, _path), do: []

  defp end_faults({d, unit}, path) when is_number(d) and d >= 0 do
    case Layout.spell(unit, @units) do
      {:ok, _} -> []
      _ -> [{path, {:unknown, :unit, unit}}]
    end
  end

  defp end_faults(v, path), do: if(time?(v), do: [], else: [{path, {:type, :end}}])

  # -- resolving times (§14.1) ----------------------------------------------------------------

  # Each task's {start, end}, resolved by a depth-first walk of its dependencies: its
  # `after` tasks, or the previous task when it has neither a start nor an `after`.
  defp resolve(tasks) do
    by_id = Map.new(tasks, &{&1.id, &1})
    t = List.to_tuple(tasks)

    {times, faults} =
      Enum.reduce(tasks, {%{}, []}, fn task, {times, faults} ->
        case walk(task, t, by_id, times, []) do
          {:ok, times} -> {times, faults}
          {:error, nil, times} -> {times, faults}
          {:error, fault, times} -> {times, faults ++ [fault]}
        end
      end)

    inverted =
      for task <- tasks,
          {s, e} = Map.get(times, task.i, {nil, nil}),
          s != nil and e != nil and key(e) < key(s),
          do: {[:tasks, task.i, :end], :before_start}

    case Enum.uniq(faults) ++ inverted do
      [] -> {:ok, times}
      faults -> {:error, Fault.sort(faults)}
    end
  end

  defp deps(task, t, by_id) do
    cond do
      task.start != nil -> []
      task.after != [] -> Enum.map(task.after, &Map.fetch!(by_id, &1))
      task.i > 0 -> [elem(t, task.i - 1)]
      true -> []
    end
  end

  defp walk(task, t, by_id, times, stack) do
    cond do
      Map.has_key?(times, task.i) and elem(times[task.i], 0) != :failed ->
        {:ok, times}

      Map.has_key?(times, task.i) ->
        {:error, nil, times}

      task.i in stack ->
        cycle = stack |> Enum.reverse() |> Enum.drop_while(&(&1 != task.i))
        ids = Enum.map(cycle, &elem(t, &1).id)
        first = Enum.min(cycle)
        {:error, {[:tasks, first, :after], {:cycle, ids}}, times}

      true ->
        result =
          Enum.reduce_while(deps(task, t, by_id), {:ok, times}, fn dep, {:ok, times} ->
            case walk(dep, t, by_id, times, [task.i | stack]) do
              {:ok, times} -> {:cont, {:ok, times}}
              error -> {:halt, error}
            end
          end)

        case result do
          {:ok, times} ->
            case start_of(task, t, by_id, times) do
              {:ok, start} ->
                {:ok, Map.put(times, task.i, {start, end_of(task, start)})}

              :required ->
                {:error, {[:tasks, task.i, :start], :required},
                 Map.put(times, task.i, {:failed, nil})}
            end

          {:error, fault, times} ->
            {:error, fault, Map.put(times, task.i, {:failed, nil})}
        end
    end
  end

  defp start_of(task, t, by_id, times) do
    cond do
      task.start != nil ->
        {:ok, task.start}

      task.after != [] ->
        {:ok,
         task.after |> Enum.map(&elem(times[Map.fetch!(by_id, &1).i], 1)) |> Enum.max_by(&key/1)}

      task.i > 0 ->
        {:ok, elem(times[elem(t, task.i - 1).i], 1)}

      true ->
        :required
    end
  end

  defp end_of(%{milestone: true}, start), do: start
  defp end_of(%{end: nil}, start), do: start
  defp end_of(%{end: {d, unit}}, start), do: add(start, d, elem(Layout.spell(unit, @units), 1))
  defp end_of(%{end: finish}, _start), do: finish

  defp add(%Date{} = date, d, unit) when unit in [:day, :week],
    do: Date.add(date, round(d * div(@seconds[unit], 86_400)))

  defp add(%Date{} = date, d, unit),
    do: add(DateTime.new!(date, ~T[00:00:00], "Etc/UTC"), d, unit)

  defp add(%DateTime{} = dt, d, unit) when is_integer(d),
    do: DateTime.add(dt, d * @seconds[unit], :second)

  defp add(%DateTime{} = dt, d, unit),
    do: DateTime.add(dt, round(d * @seconds[unit] * 1_000_000), :microsecond)

  defp add(%NaiveDateTime{} = dt, d, unit) when is_integer(d),
    do: NaiveDateTime.add(dt, d * @seconds[unit], :second)

  defp add(%NaiveDateTime{} = dt, d, unit),
    do: NaiveDateTime.add(dt, round(d * @seconds[unit] * 1_000_000), :microsecond)

  defp add(n, d, unit) when is_number(n), do: n + d * @seconds[unit]

  # A comparable reading of a time: Unix microseconds, or the number itself.
  defp key(%DateTime{} = dt), do: DateTime.to_unix(dt, :microsecond)

  defp key(%NaiveDateTime{} = dt),
    do: NaiveDateTime.diff(dt, ~N[1970-01-01 00:00:00], :microsecond)

  defp key(%Date{} = d), do: Date.diff(d, ~D[1970-01-01]) * 86_400_000_000
  defp key(n), do: n

  # Every start and end has a place on the scale: a scale with no domain, or a time of
  # another kind than its domain's, places nothing, a fault at the task.
  defp placed(tasks, times, scale) do
    faults =
      for task <- tasks,
          {key, v} <- Enum.zip([:start, :end], Tuple.to_list(times[task.i])),
          not is_number(Scale.apply(scale, v)),
          do: {[:tasks, task.i, key], :unplaced}

    if faults == [], do: :ok, else: {:error, Enum.uniq_by(faults, &hd(tl(elem(&1, 0))))}
  end

  # -- layout (§14.3) -------------------------------------------------------------------------

  defp lay(o, tasks, times, scale) do
    sections =
      tasks
      |> Enum.map(& &1.section)
      |> Enum.uniq()
      |> Enum.sort_by(&(&1 != nil))

    by_section = Enum.group_by(tasks, & &1.section)

    {placed, section_boxes, bottom} =
      Enum.reduce(sections, {[], [], 0}, fn name, {placed, boxes, cursor} ->
        y0 = cursor
        cursor = cursor + o.section_header

        {placed, cursor} =
          Enum.reduce(Map.fetch!(by_section, name), {placed, cursor}, fn task, {placed, top} ->
            {[{task, top} | placed], top + o.row_height}
          end)

        {placed, [%{name: name, y0: y0, y1: cursor} | boxes], cursor}
      end)

    placed = Enum.reverse(placed)
    x = fn v -> number(Scale.apply(scale, v)) end
    inner = o.row_height - 2 * o.row_pad
    half = o.milestone_size * inner / 2

    tops = Map.new(placed, fn {task, top} -> {task.i, top} end)

    rows =
      for {task, top} <- placed,
          do: %{
            id: task.id,
            row: task.row,
            section: task.section,
            top: top,
            bottom: top + o.row_height
          }

    bars =
      for {task, top} <- placed, not task.milestone do
        {s, e} = times[task.i]
        {x0, x1} = {x.(s), x.(e)}

        %{
          id: task.id,
          row: task.row,
          x0: x0,
          y0: top + o.row_pad,
          x1: x1,
          y1: top + o.row_height - o.row_pad,
          progress: task.progress && x0 + task.progress * (x1 - x0),
          start: s,
          end: e
        }
      end

    milestones =
      for {task, top} <- placed, task.milestone do
        {s, _} = times[task.i]
        cx = x.(s)
        cy = top + o.row_height / 2

        %{
          id: task.id,
          row: task.row,
          x: cx,
          y: cy,
          size: half,
          path:
            Layout.path([
              {:M, cx, cy - half},
              {:L, cx + half, cy},
              {:L, cx, cy + half},
              {:L, cx - half, cy},
              :Z
            ]),
          start: s
        }
      end

    ends = edges(tasks, times, tops, x, o, half)
    by_id = Map.new(tasks, &{&1.id, &1})

    dependencies =
      for task <- tasks, pred_id <- task.after do
        pred = Map.fetch!(by_id, pred_id)
        {xp, yp} = Map.fetch!(ends, {:end, pred.i})
        {xs, ys} = Map.fetch!(ends, {:start, task.i})
        points = dependency(xp, yp, xs, ys, tops[task.i], o.elbow)

        %{
          from: pred.id,
          to: task.id,
          row: task.row,
          points: points,
          path: Layout.path(line(points))
        }
      end

    {r0, r1} = range(scale)
    count = o.ticks || 10

    grid =
      for tick <- ticks(scale, count),
          gx = number(Scale.apply(scale, tick)),
          gx != nil,
          do: %{x: gx, tick: tick, y0: 0, y1: bottom}

    shades =
      for {from, to} <- o.excludes,
          a = x.(from),
          b = x.(to),
          a != nil and b != nil,
          lo = max(min(a, b), r0),
          hi = min(max(a, b), r1),
          hi > lo,
          do: %{x0: lo, x1: hi, y0: 0, y1: bottom, from: from, to: to}

    now =
      case o.now && x.(o.now) do
        nil -> nil
        nx when nx >= r0 and nx <= r1 -> %{x: nx, y0: 0, y1: bottom}
        _outside -> nil
      end

    %Result{
      rows: rows,
      bars: bars,
      milestones: milestones,
      dependencies: dependencies,
      grid: grid,
      shades: shades,
      now: now,
      sections: Enum.reverse(section_boxes),
      height: bottom
    }
  end

  defp number(v) when is_number(v), do: v * 1.0
  defp number(_v), do: nil

  defp range(%{range: [a, b]}), do: {min(a, b) * 1.0, max(a, b) * 1.0}

  defp ticks(scale, count) do
    case Scale.ticks(scale, count) do
      list when is_list(list) -> list
      _error -> []
    end
  end

  # Where each task's dependency arrows leave (its end, a milestone's right tip) and enter
  # (its start, a milestone's left tip), at its row's middle.
  defp edges(tasks, times, tops, x, o, half) do
    Enum.reduce(tasks, %{}, fn task, acc ->
      {s, e} = times[task.i]
      mid = tops[task.i] + o.row_height / 2

      {xs, xe} =
        if task.milestone, do: {x.(s) - half, x.(s) + half}, else: {x.(s), x.(e)}

      acc |> Map.put({:start, task.i}, {xs, mid}) |> Map.put({:end, task.i}, {xe, mid})
    end)
  end

  # Right from the predecessor's end by `elbow`, along the row axis to the successor's
  # middle, right into its start; around when the successor starts before `xp + 2 elbow`:
  # to the row boundary above the successor, left to `xs - elbow`, down, right in.
  defp dependency(xp, yp, xs, ys, top, elbow) do
    xe = xp + elbow

    if xs < xp + 2 * elbow,
      do: [{xp, yp}, {xe, yp}, {xe, top}, {xs - elbow, top}, {xs - elbow, ys}, {xs, ys}],
      else: [{xp, yp}, {xe, yp}, {xe, ys}, {xs, ys}]
  end

  defp line([{x, y} | rest]), do: [{:M, x, y} | Enum.map(rest, fn {a, b} -> {:L, a, b} end)]

  @doc """
  The columns of a Gantt layout (§14.3), `"row"` the task's input row (`nil` for the grid,
  shades, sections and the now line):

  - `:rows`: `"row"`, `"id"`, `"section"`, `"y0"`, `"y1"`;
  - `:bars`: `"row"`, `"id"`, `"x0"`, `"y0"`, `"x1"`, `"y1"`, `"progress_x1"` (`nil`
    without progress);
  - `:milestones`: `"row"`, `"id"`, `"x"`, `"y"`, `"size"`, `"path"`;
  - `:dependencies`: `"row"` (the successor's), `"source"`, `"target"`, `"path"`;
  - `:grid`: `"row"`, `"x"`, `"tick"`, `"y0"`, `"y1"`;
  - `:shades`: `"row"`, `"x0"`, `"x1"`, `"y0"`, `"y1"`;
  - `:sections`: `"row"`, `"name"`, `"y0"`, `"y1"`, `"band"` (0 and 1 alternating);
  - `:now`: no row or one, `"row"`, `"x"`, `"y0"`, `"y1"`.
  """
  @spec columns(Result.t(), atom() | String.t()) :: %{String.t() => [term()]} | Layout.error()
  def columns(%Result{} = r, output) when is_atom(output) or is_binary(output) do
    outputs = [:rows, :bars, :milestones, :dependencies, :grid, :shades, :sections, :now]

    case Layout.spell(output, outputs) do
      {:ok, :rows} ->
        Map.merge(fields(r.rows, ~w(row id section)a), %{
          "y0" => Enum.map(r.rows, & &1.top),
          "y1" => Enum.map(r.rows, & &1.bottom)
        })

      {:ok, :bars} ->
        fields(r.bars, ~w(row id x0 y0 x1 y1)a)
        |> Map.put("progress_x1", Enum.map(r.bars, & &1.progress))

      {:ok, :milestones} ->
        fields(r.milestones, ~w(row id x y size path)a)

      {:ok, :dependencies} ->
        fields(r.dependencies, ~w(row path)a)
        |> Map.put("source", Enum.map(r.dependencies, & &1.from))
        |> Map.put("target", Enum.map(r.dependencies, & &1.to))

      {:ok, :grid} ->
        r.grid |> fields(~w(x tick y0 y1)a) |> no_rows(r.grid)

      {:ok, :shades} ->
        r.shades |> fields(~w(x0 x1 y0 y1)a) |> no_rows(r.shades)

      {:ok, :sections} ->
        r.sections
        |> fields(~w(name y0 y1)a)
        |> Map.put("band", Enum.map(Enum.with_index(r.sections), &rem(elem(&1, 1), 2)))
        |> no_rows(r.sections)

      {:ok, :now} ->
        now = List.wrap(r.now)
        now |> fields(~w(x y0 y1)a) |> no_rows(now)

      :error ->
        {:error, [{[:output], {:unknown, :output, output}}]}
    end
  end

  def columns(result, output),
    do: Layout.types([{result, {:result, Result}}, {output, :spelling}])

  defp fields(records, keys),
    do: Map.new(keys, fn k -> {Atom.to_string(k), Enum.map(records, &Map.fetch!(&1, k))} end)

  defp no_rows(columns, records), do: Map.put(columns, "row", Enum.map(records, fn _ -> nil end))
end
