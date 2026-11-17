defmodule Macaw.Frame.TextForms.Gantt do
  @moduledoc """
  The `gantt` text form (spec/02 §11.3, spec/13 §7.3): a Gantt chart written as mermaid
  writes one, read into a design whose `gantt` step lays its tasks against a time grid
  (`Macaw.Frame.TextForms`).

      gantt
        title Release
        dateFormat YYYY-MM-DD
        section Plan
          Design :done, a1, 2026-01-05, 4d
          Review :a2, after a1, 2d
        section Build
          Build :crit, b1, after a2, 2026-01-20
          Ship :milestone, m1, after b1, 0d

  - `title` names the design (`meta.name`); `dateFormat` is `YYYY-MM-DD`, the one format
    read; `section Name` starts a section.
  - **A task** is `Label : items`, its items separated by commas: first its states
    (`done`, `active`, `crit`, `milestone`), then its id, its start and its end, of which
    the end is required. A start is a date or `after id…`; an end a date or a duration
    (`3d`, `2w`, `4h`, `30m`, `10s`). With one item it is the end, the start the previous
    task's end; with two the start (or the id, when the first is no start) and the end.

  Rows: `tasks` (`id`, `label`, `section`, `from` and `to` as `Date`s, `duration`,
  `after`, `state` its states a space between each), in order. Faults, every one at once:
  `{:expected, :task}`, `{:expected, :end}`, `{:date, text}`, `{:date_format, text}`,
  `{:unsupported, word}`. `print/1` writes the title, the sections and the tasks.
  """

  @behaviour Macaw.Frame.TextForm

  alias Macaw.Frame.TextForms, as: Forms

  @states ~w(done active crit milestone)
  @duration ~r/^\d+(?:\.\d+)?[smhdw]$/
  @date ~r/^\d{4}-\d{2}-\d{2}$/
  @left 120

  @impl true
  def name, do: "gantt"

  @impl true
  def vocabulary,
    do: %{keywords: ~w(gantt title dateFormat section after done active crit milestone)}

  @impl true
  def parse(text, _opts) when is_binary(text) do
    {header, lines} = Forms.lines(text)

    with {:ok, words} <- Forms.header(header, name()) do
      faults =
        for word <- Enum.take(words, 1),
            do: Forms.fault(header.n, Forms.column(header.text, word), {:unexpected, word})

      state = %{title: nil, section: nil, tasks: [], faults: faults, at: %{tasks: [], title: nil}}
      lines |> Enum.reduce(state, &statement/2) |> finish(header)
    end
  end

  def parse(_text, _opts), do: {:error, [Forms.fault(1, 1, {:type, :string})]}

  defp statement(%{n: n, text: text}, state) do
    {indent, rest} = Forms.indented(text)
    column = Forms.col(text, indent)
    at = Forms.at(n, text, indent, byte_size(rest))

    cond do
      match = Regex.run(~r/^title\s+(.+)$/, rest) ->
        %{state | title: String.trim(Enum.at(match, 1)), at: %{state.at | title: at}}

      match = Regex.run(~r/^dateFormat\s+(.+)$/, rest) ->
        format = String.trim(Enum.at(match, 1))

        if format == "YYYY-MM-DD",
          do: state,
          else: fault(state, n, column, {:date_format, format})

      match = Regex.run(~r/^section\s+(.+)$/, rest) ->
        %{state | section: String.trim(Enum.at(match, 1))}

      match = Regex.run(~r/^(axisFormat|excludes|todayMarker|tickInterval|weekday)\b/, rest) ->
        fault(state, n, column, {:unsupported, Enum.at(match, 1)})

      match = Regex.run(~r/^([^:]+?)\s*:\s*(.*)$/, rest) ->
        [_all, label, items] = match
        task(state, label, items, n, text, column, at)

      true ->
        fault(state, n, column, {:expected, :task})
    end
  end

  defp task(state, label, items, n, text, column, at) do
    items = items |> String.split(",") |> Enum.map(&String.trim/1) |> Enum.reject(&(&1 == ""))
    {states, rest} = Enum.split_while(items, &(&1 in @states))

    with {:ok, id, start, finish} <- arranged(rest),
         {:ok, from, after_} <- start(start),
         {:ok, to, duration} <- finish(finish) do
      row = %{
        "id" => id,
        "label" => String.trim(label),
        "section" => state.section,
        "from" => from,
        "to" => to,
        "duration" => duration,
        "after" => after_,
        "state" => if(states == [], do: nil, else: Enum.join(states, " "))
      }

      %{state | tasks: [row | state.tasks], at: Map.update!(state.at, :tasks, &[at | &1])}
    else
      {:error, reason} -> fault(state, n, item_column(text, reason, column), reason)
    end
  end

  defp item_column(text, {_kind, word}, column) when is_binary(word) do
    case :binary.match(text, word) do
      {byte, _len} -> Forms.col(text, byte)
      :nomatch -> column
    end
  end

  defp item_column(_text, _reason, column), do: column

  defp arranged([finish]), do: {:ok, nil, nil, finish}

  defp arranged([first, finish]) do
    if start?(first), do: {:ok, nil, first, finish}, else: {:ok, first, nil, finish}
  end

  defp arranged([id, start, finish]), do: {:ok, id, start, finish}
  defp arranged([]), do: {:error, {:expected, :end}}
  defp arranged([_id, _start, _finish, extra | _]), do: {:error, {:unexpected, extra}}

  defp start?(item), do: String.starts_with?(item, "after ") or Regex.match?(@date, item)

  defp start(nil), do: {:ok, nil, nil}

  defp start("after " <> ids) do
    case String.split(ids) do
      [] -> {:error, {:expected, :task}}
      ids -> {:ok, nil, Enum.join(ids, " ")}
    end
  end

  defp start(text) do
    with {:ok, date} <- date(text), do: {:ok, date, nil}
  end

  defp finish(text) do
    cond do
      Regex.match?(@duration, text) -> {:ok, nil, text}
      true -> with {:ok, date} <- date(text), do: {:ok, date, nil}
    end
  end

  defp date(text) do
    with true <- Regex.match?(@date, text),
         {:ok, date} <- Date.from_iso8601(text) do
      {:ok, date}
    else
      _bad -> {:error, {:date, text}}
    end
  end

  defp fault(state, n, column, reason),
    do: %{state | faults: [Forms.fault(n, column, reason) | state.faults]}

  defp finish(state, header) do
    case Enum.reverse(state.faults) do
      [] ->
        %{n: n, text: text} = header
        head = {n, 1, String.length(text)}
        tasks = Enum.reverse(state.tasks)

        map =
          Map.new(
            [{[:frames, "main"], head}] ++
              for({_l, i} <- Enum.with_index(layers()), do: {[:layers, i], head}) ++
              if(state.at.title, do: [{[:meta], state.at.title}], else: []) ++
              for(
                {at, i} <- Enum.with_index(Enum.reverse(state.at.tasks)),
                do: {[:slots, "tasks", :rows, i], at}
              )
          )

        {:ok, design(tasks, state.title), map}

      faults ->
        {:error, Enum.sort_by(faults, fn {[:text, n, c], _} -> {n, c} end)}
    end
  end

  @doc false
  # The tasks slot of a Gantt design.
  @spec tasks_slot([map()]) :: map()
  def tasks_slot(tasks) do
    Forms.slot(
      ~w(id label section from to duration after state),
      %{
        "id" => :category,
        "label" => :text,
        "section" => :category,
        "from" => :time,
        "to" => :time,
        "duration" => :text,
        "after" => :text,
        "state" => :text
      },
      tasks,
      optional: ~w(id section from to duration after state)
    )
  end

  defp design(tasks, title) do
    meta = if title, do: %{name: title}, else: %{}
    Forms.design(%{"tasks" => tasks_slot(tasks)}, layers(), meta)
  end

  defp layers do
    step = fn output ->
      %{slot: "tasks", steps: [%{"op" => "gantt", "left" => @left, "output" => output}]}
    end

    box = %{"x" => "x", "y" => "y", "width" => "width", "height" => "height", "label" => "label"}

    [
      %{
        kind: "grid",
        data: step.("grid"),
        channels: %{"x0" => "x0", "x1" => "x1", "label" => "label"}
      },
      %{
        kind: "lane",
        data: step.("sections"),
        channels: %{"y0" => "y0", "y1" => "y1", "label" => "label"},
        options: %{"header" => @left}
      },
      %{kind: "edge", data: step.("dependencies"), channels: %{"path" => "path"}},
      %{
        kind: "node",
        data: step.("bars"),
        channels: Map.put(box, "series", "state"),
        options: %{"padding" => 2}
      },
      %{kind: "node", data: step.("milestones"), channels: Map.put(box, "shape", "shape")}
    ]
  end

  # -- printing --------------------------------------------------------------------------------

  @impl true
  def print(fragment) when is_map(fragment) do
    title =
      case fragment do
        %{meta: %{name: name}} when is_binary(name) -> ["title " <> name]
        _none -> []
      end

    {lines, _section} =
      Enum.flat_map_reduce(Forms.rows(fragment, "tasks"), :none, fn task, section ->
        heading =
          if task["section"] != section and task["section"] != nil,
            do: ["section " <> task["section"]],
            else: []

        {heading ++ [task_text(task)], task["section"]}
      end)

    if Enum.member?(lines, :error),
      do: :error,
      else:
        Forms.checked(
          __MODULE__,
          fragment,
          Enum.intersperse(["gantt" | title] ++ ["dateFormat YYYY-MM-DD" | lines], "\n")
        )
  end

  def print(_fragment), do: :error

  defp task_text(task) do
    states = if task["state"], do: String.split(task["state"]), else: []

    start =
      cond do
        task["from"] -> date_text(task["from"])
        task["after"] -> "after " <> task["after"]
        true -> nil
      end

    finish = if task["to"], do: date_text(task["to"]), else: task["duration"]
    items = states ++ Enum.reject([task["id"], start, finish], &is_nil/1)

    if finish == nil or String.contains?(task["label"] || "", [":", "\n"]),
      do: :error,
      else: "  #{task["label"]} :#{Enum.join(items, ", ")}"
  end

  defp date_text(%Date{} = date), do: Date.to_iso8601(date)
  defp date_text(_other), do: :error
end
