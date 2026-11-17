defmodule Macaw.Frame.TextForms.Flowchart do
  @moduledoc """
  The `flowchart` text form (spec/02 §11.3, spec/13 §7.3): a flowchart written as
  mermaid writes one, read into a layered diagram's design (`Macaw.Frame.TextForms`).

      flowchart LR
        A([Start]) --> B{Ready?}
        B -->|yes| C[Ship]
        B -.->|no| D[(Backlog)]
        subgraph ops [Operations]
          C --> E((Done))
        end

  - **The header** is `flowchart` and its direction, `TB` (or `TD`), `BT`, `LR` or `RL`,
    `TB` by default: the `layered` step's `direction`.
  - **A statement** is a chain of nodes joined by links. A node is an id (letters, digits,
    `_`) and its shape and label: `A[rect]`, `A(round)`, `A([stadium])`, `A((circle))`,
    `A{diamond}`, `A{{hexagon}}`, `A[/parallelogram/]`, `A[(cylinder)]`, `A>note]`; a
    label may be quoted (`A["a [b]"]`) and `<br>` breaks it. A node named alone is a
    `rect` labeled by its id until a statement gives it a shape.
  - **A link** is a line, `--` (`solid`), `-.-` (`dotted`) or `==` (`thick`), with a head
    and a tail of `>`/`<` (`arrow`), `o` (`circle`) or `x` (`cross`): `-->`, `---`,
    `-.->`, `==>`, `<-->`, `--o`, `x--x`; a label follows it as `|text|`.
  - **A subgraph** `subgraph id [title]` … `end` groups the nodes first named inside it:
    a row of the `groups` slot (`id`, `label`, `parent`) and each node's `group`.

  Rows: `nodes` (`id`, `label`, `shape`, `group`) in order of first appearance, `edges`
  (`source`, `target`, `label`, `head`, `tail`, `line`) in order. Faults, every one at
  once, at its line and column: `{:expected, :node}`, `{:expected, :link}`,
  `{:direction, word}`, `{:unclosed, :label}`, `{:unclosed, "subgraph"}` at the
  subgraph, `{:unexpected, "end"}`. `print/1` writes nodes first, each in its subgraph,
  then one link a line.
  """

  @behaviour Macaw.Frame.TextForm

  alias Macaw.Frame.TextForms, as: Forms

  @directions %{"TB" => "tb", "TD" => "tb", "BT" => "bt", "LR" => "lr", "RL" => "rl"}
  @written %{"tb" => "TB", "bt" => "BT", "lr" => "LR", "rl" => "RL"}
  # Openers longest first, so `([` is read before `(`.
  @shapes [
    {"([", "])", "stadium"},
    {"((", "))", "circle"},
    {"[(", ")]", "cylinder"},
    {"[/", "/]", "parallelogram"},
    {"{{", "}}", "hexagon"},
    {"[", "]", "rect"},
    {"(", ")", "round"},
    {"{", "}", "diamond"},
    {">", "]", "note"}
  ]
  @ends %{">" => "arrow", "<" => "arrow", "o" => "circle", "x" => "cross"}
  @id ~r/^[A-Za-z0-9_]+/
  @link ~r/^(<|o|x)?(-\.+-|-{2,}|={2,})(>|o|x)?/

  @impl true
  def name, do: "flowchart"

  @impl true
  def vocabulary, do: %{keywords: ~w(flowchart subgraph end TB TD BT LR RL)}

  @impl true
  def parse(text, _opts) when is_binary(text) do
    {header, lines} = Forms.lines(text)

    with {:ok, words} <- Forms.header(header, name()) do
      {direction, faults} = direction(words, header)

      state = %{
        nodes: {[], %{}},
        edges: [],
        groups: {[], %{}},
        stack: [],
        faults: faults,
        at: %{nodes: %{}, edges: [], groups: %{}}
      }

      lines
      |> Enum.reduce(state, &statement/2)
      |> finish(header, direction)
    end
  end

  def parse(_text, _opts), do: {:error, [Forms.fault(1, 1, {:type, :string})]}

  # The header's direction, and its fault (the default read in its place, so every
  # statement's faults are found beside it).
  defp direction([], _header), do: {"tb", []}

  defp direction([word], %{n: n, text: text}) do
    case Map.fetch(@directions, word) do
      {:ok, direction} -> {direction, []}
      :error -> {"tb", [Forms.fault(n, Forms.column(text, word), {:direction, word})]}
    end
  end

  defp direction([_word, extra | _], %{n: n, text: text}),
    do: {"tb", [Forms.fault(n, Forms.column(text, extra), {:unexpected, extra})]}

  # -- statements ------------------------------------------------------------------------------

  defp statement(%{n: n, text: text}, state) do
    {indent, rest} = Forms.indented(text)

    cond do
      rest == "end" ->
        case state.stack do
          [_open | outer] -> %{state | stack: outer}
          [] -> fault(state, n, Forms.col(text, indent), {:unexpected, "end"})
        end

      rest == "subgraph" or String.starts_with?(rest, "subgraph ") ->
        subgraph(state, n, text, indent, rest)

      true ->
        chain(state, n, text, indent)
    end
  end

  defp subgraph(state, n, text, indent, rest) do
    case Regex.run(~r/^subgraph\s+([A-Za-z0-9_]+)\s*(?:\[(.*)\])?\s*$/, rest) do
      [_all, id | title] ->
        label = if title in [[], [""]], do: id, else: Forms.label(hd(title))
        parent = List.first(state.stack)

        groups =
          Forms.put_node(state.groups, id, %{"id" => id, "label" => label, "parent" => parent})

        at = Forms.at(n, text, indent, byte_size(rest))

        %{
          state
          | groups: groups,
            stack: [{id, n, Forms.col(text, indent)} | state.stack],
            at: Map.update!(state.at, :groups, &Map.put_new(&1, id, at))
        }

      nil ->
        fault(state, n, Forms.col(text, indent + 9), {:expected, :subgraph})
    end
  end

  # A chain: a node, then links each followed by a node.
  defp chain(state, n, text, byte) do
    case node_at(text, byte) do
      {:ok, node, next} ->
        state = put(state, node, n, text)
        links(state, n, text, node, skip(text, next))

      {:error, at, reason} ->
        fault(state, n, Forms.col(text, at), reason)
    end
  end

  defp links(state, _n, text, _from, byte) when byte >= byte_size(text), do: state

  defp links(state, n, text, from, byte) do
    with {:ok, link, next} <- link_at(text, byte),
         {:ok, label, next} <- edge_label(text, skip(text, next)),
         to_byte = skip(text, next),
         {:ok, to, after_to} <- node_at(text, to_byte) do
      state = put(state, to, n, text)

      edge = %{
        "source" => from.id,
        "target" => to.id,
        "label" => label,
        "head" => link.head,
        "tail" => link.tail,
        "line" => link.line
      }

      at = Forms.at(n, text, from.byte, after_to - from.byte)

      state = %{
        state
        | edges: [edge | state.edges],
          at: Map.update!(state.at, :edges, &[at | &1])
      }

      links(state, n, text, to, skip(text, after_to))
    else
      {:error, at, reason} -> fault(state, n, Forms.col(text, at), reason)
    end
  end

  defp skip(text, byte) do
    rest = binary_part(text, byte, byte_size(text) - byte)
    byte + byte_size(rest) - byte_size(String.trim_leading(rest))
  end

  defp node_at(text, byte) do
    rest = binary_part(text, byte, byte_size(text) - byte)

    case Regex.run(@id, rest) do
      [id] ->
        after_id = byte + byte_size(id)
        shaped(text, id, byte, after_id)

      nil ->
        {:error, byte, {:expected, :node}}
    end
  end

  defp shaped(text, id, byte, after_id) do
    rest = binary_part(text, after_id, byte_size(text) - after_id)

    case Enum.find(@shapes, fn {open, _close, _shape} -> String.starts_with?(rest, open) end) do
      nil ->
        {:ok, %{id: id, label: nil, shape: nil, byte: byte}, after_id}

      {open, close, shape} ->
        inner = after_id + byte_size(open)

        case closing(text, inner, close) do
          {:ok, label, next} ->
            {:ok, %{id: id, label: Forms.label(label), shape: shape, byte: byte}, next}

          :error ->
            {:error, after_id, {:unclosed, :label}}
        end
    end
  end

  # The label from `byte` to `close` (past a quoted label's closing quote), and the byte
  # after `close`.
  defp closing(text, byte, close) do
    rest = binary_part(text, byte, byte_size(text) - byte)

    from =
      if String.starts_with?(rest, "\"") do
        case :binary.match(rest, "\"", scope: {1, byte_size(rest) - 1}) do
          {quote, 1} -> quote + 1
          :nomatch -> 0
        end
      else
        0
      end

    case :binary.match(rest, close, scope: {from, byte_size(rest) - from}) do
      {end_byte, _len} ->
        {:ok, binary_part(rest, 0, end_byte), byte + end_byte + byte_size(close)}

      :nomatch ->
        :error
    end
  end

  defp link_at(text, byte) do
    rest = binary_part(text, byte, byte_size(text) - byte)

    case Regex.run(@link, rest) do
      [all | parts] ->
        [tail, body, head] = parts ++ List.duplicate("", 3 - length(parts))

        line =
          cond do
            String.starts_with?(body, "=") -> "thick"
            String.contains?(body, ".") -> "dotted"
            true -> "solid"
          end

        {:ok,
         %{
           tail: Map.get(@ends, tail, "none"),
           head: Map.get(@ends, head, "none"),
           line: line
         }, byte + byte_size(all)}

      nil ->
        {:error, byte, {:expected, :link}}
    end
  end

  defp edge_label(text, byte) do
    rest = binary_part(text, byte, byte_size(text) - byte)

    if String.starts_with?(rest, "|") do
      case :binary.match(rest, "|", scope: {1, byte_size(rest) - 1}) do
        {close, 1} -> {:ok, Forms.label(binary_part(rest, 1, close - 1)), byte + close + 1}
        :nomatch -> {:error, byte, {:unclosed, :label}}
      end
    else
      {:ok, nil, byte}
    end
  end

  # A node named: added at its first appearance, in its subgraph; given its shape and
  # label by any statement that writes them.
  defp put(state, node, n, text) do
    group =
      case state.stack do
        [{id, _n, _c} | _] -> id
        [] -> nil
      end

    known? = Map.has_key?(elem(state.nodes, 1), node.id)

    row =
      cond do
        node.shape != nil -> %{"label" => node.label, "shape" => node.shape}
        known? -> %{}
        true -> %{"label" => node.id, "shape" => "rect"}
      end

    row = if known?, do: row, else: Map.merge(%{"id" => node.id, "group" => group}, row)
    at = Forms.at(n, text, node.byte, byte_size(node.id))

    %{
      state
      | nodes: Forms.put_node(state.nodes, node.id, row),
        at: Map.update!(state.at, :nodes, &Map.put_new(&1, node.id, at))
    }
  end

  defp fault(state, n, column, reason),
    do: %{state | faults: [Forms.fault(n, column, reason) | state.faults]}

  defp finish(state, header, direction) do
    unclosed = for {_id, n, c} <- state.stack, do: Forms.fault(n, c, {:unclosed, "subgraph"})

    case Enum.reverse(state.faults) ++ Enum.reverse(unclosed) do
      [] ->
        nodes = Forms.ordered(state.nodes)
        edges = Enum.reverse(state.edges)
        groups = Forms.ordered(state.groups)

        fragment =
          Forms.graph(nodes, edges, %{"direction" => direction}, %{
            "groups" =>
              Forms.slot(
                ~w(id label parent),
                %{"id" => :category, "label" => :text, "parent" => :category},
                groups,
                identity: "id",
                optional: ["parent"]
              )
          })

        {:ok, fragment, source_map(state, header, nodes, edges, groups)}

      faults ->
        {:error, Enum.sort_by(faults, fn {[:text, n, c], _} -> {n, c} end)}
    end
  end

  defp source_map(state, %{n: n, text: text}, nodes, _edges, groups) do
    head = {n, 1, String.length(text)}

    rows = fn slot, list, at ->
      for(
        {row, i} <- Enum.with_index(list),
        into: %{},
        do: {[:slots, slot, :rows, i], at.(row, i)}
      )
    end

    edge_at = state.at.edges |> Enum.reverse() |> List.to_tuple()

    %{[:frames, "main"] => head, [:layers, 0] => head, [:layers, 1] => head}
    |> Map.merge(rows.("nodes", nodes, fn row, _i -> Map.fetch!(state.at.nodes, row["id"]) end))
    |> Map.merge(
      rows.("groups", groups, fn row, _i -> Map.fetch!(state.at.groups, row["id"]) end)
    )
    |> Map.merge(
      for i <- 0..(tuple_size(edge_at) - 1)//1,
          into: %{},
          do: {[:slots, "edges", :rows, i], elem(edge_at, i)}
    )
  end

  # -- printing --------------------------------------------------------------------------------

  @impl true
  def print(fragment) when is_map(fragment) do
    with {:ok, direction} <- written_direction(fragment),
         nodes = Forms.rows(fragment, "nodes"),
         groups = Forms.rows(fragment, "groups"),
         {:ok, node_lines} <- node_lines(nodes, groups),
         {:ok, edge_lines} <- edge_lines(Forms.rows(fragment, "edges")) do
      lines = ["flowchart " <> direction | node_lines ++ edge_lines]
      Forms.checked(__MODULE__, fragment, Enum.intersperse(lines, "\n"))
    else
      _cannot -> :error
    end
  end

  def print(_fragment), do: :error

  defp written_direction(%{layers: [%{data: %{steps: [%{"direction" => d} | _]}} | _]}),
    do: Map.fetch(@written, d)

  defp written_direction(_fragment), do: :error

  defp node_lines(nodes, groups) do
    parents = Map.new(groups, &{&1["id"], &1})

    {lines, open} =
      Enum.reduce(nodes, {[], []}, fn node, {lines, open} ->
        target = chain_of(node["group"], parents, [])
        {lines, open} = moved(lines, open, target, parents)
        {[node_text(node) | lines], open}
      end)

    {lines, _open} = moved(lines, open, [], parents)
    lines = Enum.reverse(lines)
    if Enum.member?(lines, :error), do: :error, else: {:ok, lines}
  end

  # The groups from the outermost to `group`.
  defp chain_of(nil, _parents, acc), do: acc

  defp chain_of(group, parents, acc) do
    if group in acc,
      do: acc,
      else: chain_of(get_in(parents, [group, "parent"]), parents, [group | acc])
  end

  # The subgraph lines that close the open groups `target` does not share and open the
  # ones it adds.
  defp moved(lines, open, target, parents) do
    common = common(open, target)
    closes = List.duplicate("end", length(open) - length(common))

    opens =
      for id <- Enum.drop(target, length(common)) do
        label = get_in(parents, [id, "label"]) || id
        if label == id, do: "subgraph " <> id, else: "subgraph #{id} [#{Forms.written(label)}]"
      end

    {Enum.reverse(opens) ++ Enum.reverse(closes) ++ lines, target}
  end

  defp common([a | as], [a | bs]), do: [a | common(as, bs)]
  defp common(_as, _bs), do: []

  defp node_text(%{"id" => id, "label" => label, "shape" => shape}) do
    cond do
      label == id and shape in ["rect", nil] ->
        id

      true ->
        case Enum.find(@shapes, fn {_o, _c, s} -> s == shape end) do
          {open, close, _shape} -> id <> open <> quoted(label || "", close) <> close
          nil -> :error
        end
    end
  end

  defp quoted(label, close) do
    written = Forms.written(label)

    if String.contains?(written, [close, "\"", "|"]) or String.trim(written) != written or
         written == "",
       do: "\"" <> written <> "\"",
       else: written
  end

  defp edge_lines(edges) do
    lines =
      for edge <- edges do
        with {:ok, link} <- link(edge) do
          label =
            if edge["label"] == nil, do: "", else: "|" <> Forms.written(edge["label"]) <> "|"

          "#{edge["source"]} #{link}#{label} #{edge["target"]}"
        end
      end

    if Enum.member?(lines, :error), do: :error, else: {:ok, lines}
  end

  defp link(%{"head" => head, "tail" => tail, "line" => line}) do
    ends = %{"none" => "", "arrow" => nil, "circle" => "o", "cross" => "x"}

    with {:ok, h} <- Map.fetch(ends, head),
         {:ok, t} <- Map.fetch(ends, tail),
         {:ok, body} <- body(line, h, t) do
      {:ok, (t || "<") <> body <> (h || ">")}
    else
      _ -> :error
    end
  end

  defp link(_edge), do: :error

  defp body("solid", "", ""), do: {:ok, "---"}
  defp body("solid", _h, _t), do: {:ok, "--"}
  defp body("dotted", _h, _t), do: {:ok, "-.-"}
  defp body("thick", "", ""), do: {:ok, "==="}
  defp body("thick", _h, _t), do: {:ok, "=="}
  defp body(_line, _h, _t), do: :error
end
