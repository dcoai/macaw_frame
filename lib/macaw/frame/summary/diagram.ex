defmodule Macaw.Frame.Summary.Diagram do
  @moduledoc false
  # A diagram's walk (spec/13 §7.3, spec/11 §2): the sentences after a diagram's kind that
  # walk it, read from its layers' laid-out tables, never from a list of kinds:
  #
  # - a layered graph (a flowchart, a state, class or ER diagram) by its entry nodes, those
  #   no edge enters, and the paths from them: each node reached, in the order a walk
  #   from the entries reaches it, says where its edges lead, an edge's label beside its
  #   target;
  # - a sequence diagram by its messages in order, each from, to and label;
  # - a Gantt chart by its sections and their tasks with their dates, a timeline by its
  #   periods and their events, in the order the layout placed them.
  #
  # It says at most `@listed` steps of a walk, then how many more there are.

  alias Macaw.Frame.Columns
  alias Macaw.Frame.Summary.Layers

  @listed 10

  @doc false
  # The walk of a frame's entries, `%{text, rows, noun}` with what its rows are and how
  # many, or `nil` for a frame that lays out no diagram.
  @spec walk([map()]) :: %{text: String.t(), rows: non_neg_integer(), noun: String.t()} | nil
  def walk(entries) do
    laid =
      for entry <- entries,
          step = Enum.find(entry.steps, &(Layers.op_of(&1) in ~w(layered sequence gantt))),
          step != nil,
          do: {Layers.op_of(step), output(step), step, entry.table}

    # Two layers drawing one output (a timeline's milestones as a symbol and a text) are
    # one walk.
    laid = Enum.uniq_by(laid, fn {op, output, _, _} -> {op, output} end)

    case laid do
      [] -> nil
      [{"layered", _, _, _} | _] -> graph(laid)
      [{"sequence", _, _, _} | _] -> messages(laid)
      [{"gantt", _, step, _} | _] -> tasks(laid, step)
    end
  end

  defp output(step), do: to_string(Map.get(step, "output") || "")

  # The outputs that are a diagram's items, by the step answering them.
  @items %{
    "layered" => ~w(nodes edges),
    "sequence" => ~w(messages),
    "gantt" => ~w(bars milestones)
  }

  # The fields a diagram's table says of its items, those its table holds, in this order.
  @fields ~w(id source target from to label kind section period t start end)

  @doc false
  # Whether a layer draws a diagram's items (its nodes, edges, messages, tasks or events),
  # which its data table lists (spec/11 §4) whether or not it is a data layer.
  @spec items?(map()) :: boolean()
  def items?(%{steps: steps}) do
    Enum.any?(steps, fn step ->
      output(step) in Map.get(@items, Layers.op_of(step), [])
    end)
  end

  def items?(_entry), do: false

  @doc false
  # The fields a diagram layer's table lists: its items' own fields the table holds, never
  # the layout's positions.
  @spec fields(map()) :: [String.t()]
  def fields(%{table: table}) do
    names = Macaw.Data.Table.names(table)
    Enum.filter(@fields, &(&1 in names))
  end

  # -- a graph --------------------------------------------------------------------------------

  defp graph(laid) do
    nodes = for {"layered", "nodes", _, table} <- laid, do: table
    edges = for {"layered", "edges", _, table} <- laid, do: table

    ids = Enum.flat_map(nodes, &Columns.read(&1, "id"))
    labels = Enum.flat_map(nodes, &Columns.read(&1, "label"))
    named = ids |> Enum.zip(labels) |> Map.new(fn {id, label} -> {id, first_line(label, id)} end)

    links =
      Enum.flat_map(edges, fn table ->
        Enum.zip([
          Columns.read(table, "source"),
          Columns.read(table, "target"),
          Columns.read(table, "label")
        ])
      end)

    entered = MapSet.new(links, &elem(&1, 1))
    entries = Enum.reject(ids, &MapSet.member?(entered, &1))
    entries = if entries == [] and ids != [], do: [hd(ids)], else: entries
    out = Enum.group_by(links, &elem(&1, 0), fn {_s, t, label} -> {t, label} end)

    said = fn id -> Map.get(named, id, to_string(id)) end

    steps =
      entries
      |> reached(out)
      |> Enum.filter(&Map.has_key?(out, &1))
      |> Enum.map(fn id ->
        targets =
          for {t, label} <- Map.fetch!(out, id),
              do: if(blank?(label), do: said.(t), else: "#{said.(t)} (#{label})")

        "#{said.(id)} leads to #{words(targets)}"
      end)

    entry =
      "#{if length(entries) == 1, do: "Entry", else: "Entries"}: #{words(Enum.map(entries, said))}."

    text = if steps == [], do: entry, else: entry <> " " <> listed(steps, "steps")
    %{text: text, rows: length(ids), noun: "nodes"}
  end

  # Every node a walk from the entries reaches, breadth first, each once.
  defp reached(entries, out), do: reach(entries, out, MapSet.new(entries), entries)

  defp reach([], _out, _seen, order), do: order

  defp reach(frontier, out, seen, order) do
    {next, seen} =
      Enum.flat_map_reduce(frontier, seen, fn id, seen ->
        targets = for {t, _label} <- Map.get(out, id, []), not MapSet.member?(seen, t), do: t
        targets = Enum.uniq(targets)
        {targets, Enum.reduce(targets, seen, &MapSet.put(&2, &1))}
      end)

    reach(next, out, seen, order ++ next)
  end

  # -- a sequence -----------------------------------------------------------------------------

  defp messages(laid) do
    said =
      for {"sequence", "messages", _, table} <- laid,
          {from, to, label} <-
            Enum.zip([
              Columns.read(table, "from"),
              Columns.read(table, "to"),
              Columns.read(table, "label")
            ]) do
        base = "#{from} to #{to}"
        if blank?(label), do: base, else: "#{base}, #{first_line(label, "")}"
      end

    text =
      if said == [], do: "No messages.", else: "Messages in order: " <> listed(said, "messages")

    %{text: text, rows: length(said), noun: "messages"}
  end

  # -- a Gantt chart or a timeline --------------------------------------------------------------

  defp tasks(laid, step) do
    label = to_string(Map.get(step, "label") || "label")
    section = to_string(Map.get(step, "section") || "section")
    milestone? = Map.get(step, "milestone") == true

    tasks =
      for {"gantt", output, _, table} <- laid,
          output in ["bars", "milestones"],
          row <-
            Enum.zip([
              Columns.read(table, label),
              Columns.read(table, section),
              Columns.read(table, "start"),
              Columns.read(table, "end")
            ]),
          do: row

    sections =
      tasks
      |> Enum.sort_by(fn {_l, _s, start, _e} -> instant(start) end)
      |> Enum.group_by(&elem(&1, 1))

    order = tasks |> Enum.map(&elem(&1, 1)) |> Enum.uniq()

    said =
      for s <- order do
        items =
          for {l, _s, start, finish} <- Map.fetch!(sections, s) do
            if milestone? or instant(start) == instant(finish),
              do: "#{first_line(l, "")} #{date(start)}",
              else: "#{first_line(l, "")} #{date(start)} to #{date(finish)}"
          end

        if blank?(s), do: words(items), else: "#{s}: #{words(items)}"
      end

    noun = if milestone?, do: "events", else: "tasks"
    text = if said == [], do: "No #{noun}.", else: Enum.join(said, "; ") <> "."
    %{text: text, rows: length(tasks), noun: noun}
  end

  defp instant(%DateTime{} = t), do: DateTime.to_unix(t, :microsecond)

  defp instant(%NaiveDateTime{} = t),
    do: NaiveDateTime.diff(t, ~N[1970-01-01 00:00:00], :microsecond)

  defp instant(%Date{} = d), do: Date.diff(d, ~D[1970-01-01]) * 86_400_000_000
  defp instant(n) when is_number(n), do: n
  defp instant(_other), do: 0

  @doc false
  # A date as a reader reads it: a day at midnight as its day.
  @spec date(term()) :: String.t()
  def date(%Date{} = d), do: Date.to_iso8601(d)

  def date(%DateTime{hour: 0, minute: 0, second: 0} = t),
    do: t |> DateTime.to_date() |> Date.to_iso8601()

  def date(%DateTime{} = t), do: DateTime.to_iso8601(t)
  def date(%NaiveDateTime{} = t), do: NaiveDateTime.to_iso8601(t)
  def date(other), do: to_string(other)

  # -- words ------------------------------------------------------------------------------------

  @doc false
  # A label's first line, `fallback` written for a blank one.
  @spec first_line(term(), term()) :: String.t()
  def first_line(label, _fallback) when is_binary(label) and label != "",
    do: label |> String.split("\n", parts: 2) |> hd()

  def first_line(_label, fallback), do: to_string(fallback)

  defp blank?(text), do: text in [nil, ""]

  defp listed(items, noun) when length(items) > @listed,
    do:
      Enum.join(Enum.take(items, @listed), "; ") <>
        "; and #{length(items) - @listed} more #{noun}."

  defp listed(items, _noun), do: Enum.join(items, "; ") <> "."

  defp words([]), do: ""
  defp words([one]), do: one
  defp words([a, b]), do: "#{a} and #{b}"
  defp words(many), do: Enum.join(Enum.drop(many, -1), ", ") <> " and " <> List.last(many)
end
