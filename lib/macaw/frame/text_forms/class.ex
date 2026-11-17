defmodule Macaw.Frame.TextForms.Class do
  @moduledoc """
  The `classDiagram` text form (spec/02 §11.3, spec/13 §7.3): a class diagram written as
  mermaid writes one, read into a layered diagram's design (`Macaw.Frame.TextForms`) whose
  nodes are compartmented: a class's name over its members.

      classDiagram
        class Animal {
          +String name
          +move(int) void
        }
        Animal <|-- Duck : is a
        Duck : +swim()
        Pond *-- Duck
        Pond o.. Frog

  - **A class** is `class Name`, or `class Name {` with a member a line until `}`;
    `Name : member` adds a member; a class named only by a relation has none.
  - **A relation** is `A <end><line><end> B`, with `: label` after it: the line `--`
    (`solid`) or `..` (`dashed`), each end `<|`/`|>` (`open`, a generalization's hollow
    triangle), `*` (`diamond`, a composition), `o` (`open_diamond`, an aggregation),
    `<`/`>` (`arrow`), or none. The left end is the edge's tail at `A`, the right its head
    at `B`.

  Rows: `nodes` (`id`, `label` the name and its members a line each, `shape` `rect`,
  `group` none) in order of first appearance; `edges` in order; `members` (`node`, `text`,
  `visibility` its leading `+`, `-`, `#` or `~`, `kind` `method` when it holds a `(`, else
  `attribute`) in class order, each class's in the order written. Faults, every one at
  once: `{:expected, :class}`, `{:expected, :relation}`, `{:unclosed, "class"}`,
  `{:unexpected, "}"}`. `print/1` writes each class with its members, then the relations.
  """

  @behaviour Macaw.Frame.TextForm

  alias Macaw.Frame.TextForms, as: Forms

  @id "[A-Za-z0-9_]+"
  @left %{"<|" => "open", "*" => "diamond", "o" => "open_diamond", "<" => "arrow", "" => "none"}
  @right %{"|>" => "open", "*" => "diamond", "o" => "open_diamond", ">" => "arrow", "" => "none"}
  @relation ~r/^(#{@id})\s*(<\||\*|o|<)?(--|\.\.)(\|>|\*|o|>)?\s*(#{@id})\s*(?::\s*(.*))?$/

  @impl true
  def name, do: "classDiagram"

  @impl true
  def vocabulary, do: %{keywords: ~w(classDiagram class)}

  @impl true
  def parse(text, _opts) when is_binary(text) do
    {header, lines} = Forms.lines(text)

    with {:ok, words} <- Forms.header(header, name()) do
      faults =
        for word <- Enum.take(words, 1),
            do: Forms.fault(header.n, Forms.column(header.text, word), {:unexpected, word})

      state = %{
        nodes: {[], %{}},
        members: [],
        edges: [],
        open: nil,
        faults: faults,
        at: %{nodes: %{}, edges: [], members: []}
      }

      lines |> Enum.reduce(state, &statement/2) |> finish(header)
    end
  end

  def parse(_text, _opts), do: {:error, [Forms.fault(1, 1, {:type, :string})]}

  defp statement(%{n: n, text: text}, %{open: {class, _n, _c}} = state) do
    {indent, rest} = Forms.indented(text)

    if rest == "}",
      do: %{state | open: nil},
      else: member(state, class, rest, Forms.at(n, text, indent, byte_size(rest)))
  end

  defp statement(%{n: n, text: text}, state) do
    {indent, rest} = Forms.indented(text)
    at = Forms.at(n, text, indent, byte_size(rest))

    cond do
      rest == "}" ->
        fault(state, n, Forms.col(text, indent), {:unexpected, "}"})

      match = Regex.run(~r/^class\s+(#{@id})\s*\{$/, rest) ->
        [_all, id] = match
        %{put(state, id, at) | open: {id, n, Forms.col(text, indent)}}

      match = Regex.run(~r/^class\s+(#{@id})$/, rest) ->
        [_all, id] = match
        put(state, id, at)

      match = Regex.run(@relation, rest) ->
        [_all, source, left, line, right, target | label] = match
        relation(state, source, target, {left, line, right}, label, at)

      match = Regex.run(~r/^(#{@id})\s*:\s*(.+)$/, rest) ->
        [_all, id, text] = match
        state |> put(id, at) |> member(id, text, at)

      String.contains?(rest, ["--", ".."]) ->
        fault(state, n, Forms.col(text, indent), {:expected, :relation})

      true ->
        fault(state, n, Forms.col(text, indent), {:expected, :class})
    end
  end

  defp member(state, class, text, at) do
    text = String.trim(text)
    visibility = if String.first(text) in ~w(+ - # ~), do: String.first(text)
    kind = if String.contains?(text, "("), do: "method", else: "attribute"
    row = %{"node" => class, "text" => text, "visibility" => visibility, "kind" => kind}
    %{state | members: [row | state.members], at: Map.update!(state.at, :members, &[at | &1])}
  end

  defp relation(state, source, target, {left, line, right}, label, at) do
    state = state |> put(source, at) |> put(target, at)
    label = if label in [[], [""]], do: nil, else: Forms.label(hd(label))

    edge = %{
      "source" => source,
      "target" => target,
      "label" => label,
      "head" => Map.fetch!(@right, right),
      "tail" => Map.fetch!(@left, left),
      "line" => if(line == "..", do: "dashed", else: "solid")
    }

    %{state | edges: [edge | state.edges], at: Map.update!(state.at, :edges, &[at | &1])}
  end

  defp put(state, id, at) do
    row = %{"id" => id, "label" => id, "shape" => "rect", "group" => nil}

    if Map.has_key?(elem(state.nodes, 1), id),
      do: state,
      else: %{
        state
        | nodes: Forms.put_node(state.nodes, id, row),
          at: Map.update!(state.at, :nodes, &Map.put(&1, id, at))
      }
  end

  defp fault(state, n, column, reason),
    do: %{state | faults: [Forms.fault(n, column, reason) | state.faults]}

  defp finish(state, header) do
    unclosed =
      case state.open do
        {_id, n, c} -> [Forms.fault(n, c, {:unclosed, "class"})]
        nil -> []
      end

    case Enum.reverse(state.faults) ++ unclosed do
      [] ->
        nodes = Forms.ordered(state.nodes)
        index = nodes |> Enum.with_index() |> Map.new(fn {row, i} -> {row["id"], i} end)

        # Each class's members in the order written, the classes in node order.
        members =
          Enum.zip(Enum.reverse(state.members), Enum.reverse(state.at.members))
          |> Enum.with_index()
          |> Enum.sort_by(fn {{row, _at}, i} -> {Map.fetch!(index, row["node"]), i} end)
          |> Enum.map(&elem(&1, 0))

        by_node = Enum.group_by(members, &elem(&1, 0)["node"], &elem(&1, 0)["text"])

        nodes =
          Enum.map(nodes, fn row ->
            Map.put(row, "label", Enum.join([row["id"] | Map.get(by_node, row["id"], [])], "\n"))
          end)

        edges = Enum.reverse(state.edges)

        fragment =
          Forms.graph(nodes, edges, %{"direction" => "tb", "diagram" => "class"}, %{
            "members" =>
              Forms.slot(
                ~w(node text visibility kind),
                %{
                  "node" => :category,
                  "text" => :text,
                  "visibility" => :category,
                  "kind" => :category
                },
                Enum.map(members, &elem(&1, 0)),
                optional: ["visibility", "kind"]
              )
          })

        %{n: n, text: text} = header
        head = {n, 1, String.length(text)}

        map =
          Map.new(
            [{[:frames, "main"], head}, {[:layers, 0], head}, {[:layers, 1], head}] ++
              for(
                {row, i} <- Enum.with_index(nodes),
                do: {[:slots, "nodes", :rows, i], state.at.nodes[row["id"]]}
              ) ++
              for(
                {{_row, at}, i} <- Enum.with_index(members),
                do: {[:slots, "members", :rows, i], at}
              ) ++
              for(
                {at, i} <- Enum.with_index(Enum.reverse(state.at.edges)),
                do: {[:slots, "edges", :rows, i], at}
              )
          )

        {:ok, fragment, map}

      faults ->
        {:error, Enum.sort_by(faults, fn {[:text, n, c], _} -> {n, c} end)}
    end
  end

  # -- printing --------------------------------------------------------------------------------

  @impl true
  def print(fragment) when is_map(fragment) do
    members = Enum.group_by(Forms.rows(fragment, "members"), & &1["node"], & &1["text"])

    classes =
      Enum.flat_map(Forms.rows(fragment, "nodes"), fn %{"id" => id} ->
        case Map.get(members, id, []) do
          [] -> ["class " <> id]
          texts -> ["class #{id} {"] ++ Enum.map(texts, &("  " <> &1)) ++ ["}"]
        end
      end)

    relations = Enum.map(Forms.rows(fragment, "edges"), &relation_text/1)

    if Enum.member?(relations, :error),
      do: :error,
      else:
        Forms.checked(
          __MODULE__,
          fragment,
          Enum.intersperse(["classDiagram" | classes ++ relations], "\n")
        )
  end

  def print(_fragment), do: :error

  defp relation_text(%{"source" => s, "target" => t, "label" => label} = edge) do
    left = key_of(@left, edge["tail"])
    right = key_of(@right, edge["head"])
    line = %{"solid" => "--", "dashed" => ".."}[edge["line"]]

    if left == nil or right == nil or line == nil do
      :error
    else
      text = "#{s} #{left}#{line}#{right} #{t}"
      if label in [nil, ""], do: text, else: text <> " : " <> Forms.written(label)
    end
  end

  defp key_of(map, value), do: Enum.find_value(map, fn {k, v} -> if v == value, do: k end)
end
