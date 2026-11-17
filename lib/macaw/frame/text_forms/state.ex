defmodule Macaw.Frame.TextForms.State do
  @moduledoc """
  The `stateDiagram` text form (spec/02 §11.3, spec/13 §7.3): a state diagram written as
  mermaid writes one, read into a layered diagram's design (`Macaw.Frame.TextForms`).

      stateDiagram
        [*] --> Idle
        Idle --> Running : start
        state "Waiting for work" as Waiting
        Running --> Waiting
        state Running {
          [*] --> Busy
          Busy --> [*]
        }
        Waiting --> [*]

  - **A state** is an id (letters, digits, `_`), a `round` node labeled by its id;
    `state "label" as Id` and `Id : label` label it.
  - **A transition** is `A --> B`, with `: label` after it. `[*]` is the start
    pseudo-state as a source and the end as a target: `circle` nodes with an empty label,
    `[*]start` and `[*]end`, prefixed with their composite state's id inside one
    (`Running/[*]start`).
  - **A composite state** `state Id {` … `}` is a state and a group of the states first
    named inside it: a row of the `groups` slot (`id`, `label`, `parent`).

  Rows: `nodes` (`id`, `label`, `shape`, `group`) with the start pseudo-states first, then
  the states in order of first appearance, then the end pseudo-states; `edges` in order,
  each an `arrow` head on a `solid` line. Faults, every one at once:
  `{:expected, :state}`, `{:expected, :transition}`, `{:unclosed, "state"}`,
  `{:unexpected, "}"}`. `print/1` writes the states, then the transitions.
  """

  @behaviour Macaw.Frame.TextForm

  alias Macaw.Frame.TextForms, as: Forms

  @id "[A-Za-z0-9_]+"
  @end_ref "(?:#{@id}|\\[\\*\\])"

  @impl true
  def name, do: "stateDiagram"

  @impl true
  def vocabulary, do: %{keywords: ~w(stateDiagram state as [*])}

  @impl true
  def parse(text, _opts) when is_binary(text) do
    {header, lines} = Forms.lines(text)

    with {:ok, words} <- Forms.header(header, name()) do
      faults =
        for word <- Enum.take(words, 1),
            do: Forms.fault(header.n, Forms.column(header.text, word), {:unexpected, word})

      state = %{
        nodes: {[], %{}},
        edges: [],
        groups: {[], %{}},
        stack: [],
        faults: faults,
        at: %{nodes: %{}, edges: [], groups: %{}}
      }

      lines |> Enum.reduce(state, &statement/2) |> finish(header)
    end
  end

  def parse(_text, _opts), do: {:error, [Forms.fault(1, 1, {:type, :string})]}

  defp statement(%{n: n, text: text}, state) do
    {indent, rest} = Forms.indented(text)
    at = fn len -> Forms.at(n, text, indent, len) end

    cond do
      rest == "}" ->
        case state.stack do
          [_open | outer] -> %{state | stack: outer}
          [] -> fault(state, n, Forms.col(text, indent), {:unexpected, "}"})
        end

      match = Regex.run(~r/^state\s+"([^"]*)"\s+as\s+(#{@id})$/, rest) ->
        [_all, label, id] = match
        put(state, id, %{"label" => Forms.label(label)}, at.(byte_size(rest)))

      match = Regex.run(~r/^state\s+(#{@id})\s*\{$/, rest) ->
        [_all, id] = match
        state = put(state, id, %{}, at.(byte_size(rest)))
        parent = parent(state)

        groups =
          Forms.put_node(state.groups, id, %{"id" => id, "label" => id, "parent" => parent})

        %{
          state
          | groups: groups,
            stack: [{id, n, Forms.col(text, indent)} | state.stack],
            at: Map.update!(state.at, :groups, &Map.put_new(&1, id, at.(byte_size(rest))))
        }

      match = Regex.run(~r/^(#{@end_ref})\s*-->\s*(#{@end_ref})\s*(?::\s*(.*))?$/, rest) ->
        [_all, source, target | label] = match
        transition(state, source, target, label, at.(byte_size(rest)))

      match = Regex.run(~r/^(#{@id})\s*:\s*(.+)$/, rest) ->
        [_all, id, label] = match
        put(state, id, %{"label" => Forms.label(label)}, at.(byte_size(rest)))

      match = Regex.run(~r/^(#{@id})$/, rest) ->
        [_all, id] = match
        put(state, id, %{}, at.(byte_size(rest)))

      String.contains?(rest, "-->") ->
        fault(state, n, Forms.col(text, indent), {:expected, :transition})

      true ->
        fault(state, n, Forms.col(text, indent), {:expected, :state})
    end
  end

  defp parent(%{stack: [{id, _n, _c} | _]}), do: id
  defp parent(_state), do: nil

  defp transition(state, source, target, label, at) do
    {source, state} = pseudo(state, source, "start", at)
    {target, state} = pseudo(state, target, "end", at)
    label = if label in [[], [""]], do: nil, else: Forms.label(hd(label))

    edge = %{
      "source" => source,
      "target" => target,
      "label" => label,
      "head" => "arrow",
      "tail" => "none",
      "line" => "solid"
    }

    %{state | edges: [edge | state.edges], at: Map.update!(state.at, :edges, &[at | &1])}
  end

  # `[*]` is the start or the end of the innermost composite state; any other id a state.
  defp pseudo(state, "[*]", which, at) do
    id = if(parent(state), do: parent(state) <> "/", else: "") <> "[*]" <> which
    row = %{"label" => "", "shape" => "circle"}
    {id, put(state, id, row, at)}
  end

  defp pseudo(state, id, _which, at), do: {id, put(state, id, %{}, at)}

  defp put(state, id, row, at) do
    known? = Map.has_key?(elem(state.nodes, 1), id)

    row =
      if known?,
        do: row,
        else:
          Map.merge(
            %{"id" => id, "label" => id, "shape" => "round", "group" => parent(state)},
            row
          )

    %{
      state
      | nodes: Forms.put_node(state.nodes, id, row),
        at: Map.update!(state.at, :nodes, &Map.put_new(&1, id, at))
    }
  end

  defp fault(state, n, column, reason),
    do: %{state | faults: [Forms.fault(n, column, reason) | state.faults]}

  # The start pseudo-states first, then the states, then the end pseudo-states, each
  # pseudo-state the top level's before a composite state's (composites in the order they
  # open) and the states in order of first appearance, a composite's own after it: the
  # order the printed text reads back in, as `placed/2` orders the transitions.
  defp order(nodes, groups) do
    {starts, rest} = Enum.split_with(nodes, &String.ends_with?(&1["id"], "[*]start"))
    {ends, states} = Enum.split_with(rest, &String.ends_with?(&1["id"], "[*]end"))
    by_group = &Map.get(groups, &1["group"], -1)
    within = Enum.group_by(states, & &1["group"])
    Enum.sort_by(starts, by_group) ++ nested(nil, within) ++ Enum.sort_by(ends, by_group)
  end

  # A group's states in order of first appearance, each composite one followed by its own.
  defp nested(group, within) do
    within
    |> Map.get(group, [])
    |> Enum.flat_map(fn row ->
      [row | if(row["id"] == group, do: [], else: nested(row["id"], within))]
    end)
  end

  # A composite's transitions to or from its own start and end first, as its block holds
  # them, composites in the order they open, then the others, each in the order written.
  defp placed(pairs, groups) do
    {homed, others} = Enum.split_with(pairs, &(home(elem(&1, 0)) != nil))
    sorted = Enum.sort_by(homed, &Map.get(groups, home(elem(&1, 0)), 0)) ++ others
    {Enum.map(sorted, &elem(&1, 0)), Enum.map(sorted, &elem(&1, 1))}
  end

  defp finish(state, header) do
    unclosed = for {_id, n, c} <- state.stack, do: Forms.fault(n, c, {:unclosed, "state"})

    case Enum.reverse(state.faults) ++ Enum.reverse(unclosed) do
      [] ->
        groups = Forms.ordered(state.groups)
        index = groups |> Enum.with_index() |> Map.new(fn {row, i} -> {row["id"], i} end)
        nodes = state.nodes |> Forms.ordered() |> order(index)

        {edges, edge_at} =
          state.edges |> Enum.reverse() |> Enum.zip(Enum.reverse(state.at.edges)) |> placed(index)

        fragment =
          Forms.graph(nodes, edges, %{"direction" => "tb", "diagram" => "state"}, %{
            "groups" =>
              Forms.slot(
                ~w(id label parent),
                %{"id" => :category, "label" => :text, "parent" => :category},
                groups,
                identity: "id",
                optional: ["parent"]
              )
          })

        {:ok, fragment,
         source_map(
           %{state | at: %{state.at | edges: Enum.reverse(edge_at)}},
           header,
           nodes,
           groups
         )}

      faults ->
        {:error, Enum.sort_by(faults, fn {[:text, n, c], _} -> {n, c} end)}
    end
  end

  defp source_map(state, %{n: n, text: text}, nodes, groups) do
    head = {n, 1, String.length(text)}
    edges = Enum.reverse(state.at.edges)

    Map.new(
      [{[:frames, "main"], head}, {[:layers, 0], head}, {[:layers, 1], head}] ++
        for(
          {row, i} <- Enum.with_index(nodes),
          do: {[:slots, "nodes", :rows, i], state.at.nodes[row["id"]]}
        ) ++
        for(
          {row, i} <- Enum.with_index(groups),
          do: {[:slots, "groups", :rows, i], state.at.groups[row["id"]]}
        ) ++
        for({at, i} <- Enum.with_index(edges), do: {[:slots, "edges", :rows, i], at})
    )
  end

  # -- printing --------------------------------------------------------------------------------

  @impl true
  def print(fragment) when is_map(fragment) do
    nodes = Forms.rows(fragment, "nodes")
    groups = Forms.rows(fragment, "groups")
    edges = Enum.group_by(Forms.rows(fragment, "edges"), &home/1)
    composite = MapSet.new(groups, & &1["id"])
    children = Enum.group_by(nodes, & &1["group"])
    context = %{children: children, composite: composite, edges: edges}

    lines =
      ["stateDiagram"] ++
        block(nil, context, "") ++ Enum.map(Map.get(edges, nil, []), &edge(&1, ""))

    if Enum.member?(lines, :error),
      do: :error,
      else: Forms.checked(__MODULE__, fragment, Enum.intersperse(lines, "\n"))
  end

  def print(_fragment), do: :error

  # The composite state whose block an edge is written in: the one its pseudo-state
  # belongs to, else none.
  defp home(%{"source" => source, "target" => target}) do
    Enum.find_value([source, target], fn id ->
      case String.split(id || "", "/[*]") do
        [group, _which] -> group
        _other -> nil
      end
    end)
  end

  # The states of a group, each composite one opening a block of its own holding its
  # states and the transitions of its own start and end; the pseudo-states are written
  # by their transitions.
  defp block(group, context, indent) do
    context.children
    |> Map.get(group, [])
    |> Enum.reject(&String.contains?(&1["id"], "[*]"))
    |> Enum.flat_map(fn %{"id" => id, "label" => label} ->
      declared =
        cond do
          not Regex.match?(~r/^[A-Za-z0-9_]+$/, id) -> [:error]
          label == id -> [indent <> id]
          String.contains?(label, "\"") -> [:error]
          true -> [indent <> "state \"#{Forms.written(label)}\" as #{id}"]
        end

      inner =
        if MapSet.member?(context.composite, id),
          do:
            [indent <> "state #{id} {"] ++
              block(id, context, indent <> "  ") ++
              Enum.map(Map.get(context.edges, id, []), &edge(&1, indent <> "  ")) ++
              [indent <> "}"],
          else: []

      declared ++ inner
    end)
  end

  defp edge(%{"source" => source, "target" => target, "label" => label}, indent) do
    line = "#{indent}#{ref(source)} --> #{ref(target)}"
    if label in [nil, ""], do: line, else: line <> " : " <> Forms.written(label)
  end

  defp ref(id), do: if(String.contains?(id, "[*]"), do: "[*]", else: id)
end
