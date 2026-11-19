defmodule Macaw.Frame.TextForms.PageFlow do
  @moduledoc """
  The `pageFlow` text form (spec/02 §11.3, spec/13 §7.5): a page's data flow walked as a
  nested list, source by source, read into the layered design `diagrams.page_flow` draws
  (`Macaw.Frame.TextForms`).

      pageFlow TB
        source services
          input 1 -> derived busy
            slot rows -> cell notes.busy
          slot rows -> cell health.load
        state health.filter
          export -> export health.service
            input 0 -> derived busy

  - **The header** is `pageFlow` and its direction, `TB` (or `TD`), `BT`, `LR` or `RL`,
    `TB` by default: the `layered` step's `direction`.
  - **A line** names a node by its kind and its name, `source services`; the kinds are
    `source`, `derived`, `state`, `export` and `cell`, and the node's id is
    `<kind>:<name>`. A line indented under another is a node the other's binding feeds,
    the binding's label before an arrow, `slot rows -> cell health.load` (`-> cell x`
    for a binding of no label). A line at the outermost indent is an entry and takes no
    arrow. A node named again is the same node; its first line carries what it feeds.

  Rows: `nodes` (`id`, `kind`, `label`) in order of first appearance, `edges` (`source`,
  `target`, `label`) in order. Faults, every one at once, at its line and column:
  `{:direction, word}`, `{:expected, :kind}` for a line whose first word is no kind,
  `{:expected, :name}` for a kind named alone, `{:unexpected, "->"}` for an arrow on an
  entry and `{:expected, "->"}` for an indented line of none.

  `print/1` walks the flow: each entry (a node no binding feeds, in node order, then any
  node no walk reached), and under each node, the first time it is written, every binding
  it feeds, in edge order, so each node and each edge is written once and a node fed twice
  is named again where its second binding reaches it. `text/3` writes rows the same way,
  in whatever order they come.
  """

  @behaviour Macaw.Frame.TextForm

  alias Macaw.Frame.TextForms, as: Forms

  @kinds ~w(source derived state export cell)
  @shapes [
    ["source", "cylinder"],
    ["derived", "hexagon"],
    ["state", "stadium"],
    ["export", "parallelogram"],
    ["cell", "rect"]
  ]
  @directions %{"TB" => "tb", "TD" => "tb", "BT" => "bt", "LR" => "lr", "RL" => "rl"}
  @written %{"tb" => "TB", "bt" => "BT", "lr" => "LR", "rl" => "RL"}

  @doc "The kinds of a page's nodes, in flow order."
  @spec kinds() :: [String.t(), ...]
  def kinds, do: @kinds

  @doc "Each kind's shape, as the `layered` step's `shapes` pairs."
  @spec shapes() :: [[String.t()]]
  def shapes, do: @shapes

  @impl true
  def name, do: "pageFlow"

  @impl true
  def vocabulary, do: %{keywords: ["pageFlow" | ~w(TB TD BT LR RL)] ++ @kinds}

  @impl true
  def parse(text, _opts) when is_binary(text) do
    {header, lines} = Forms.lines(text)

    with {:ok, words} <- Forms.header(header, name()) do
      {direction, faults} = direction(words, header)

      state = %{
        nodes: {[], %{}},
        edges: [],
        stack: [],
        faults: faults,
        at: %{nodes: %{}, edges: []}
      }

      lines
      |> Enum.reduce(state, &statement/2)
      |> finish(header, direction)
    end
  end

  def parse(_text, _opts), do: {:error, [Forms.fault(1, 1, {:type, :string})]}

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
    stack = Enum.drop_while(state.stack, fn {at, _id} -> at >= indent end)
    {label, node_byte} = arrow(rest, indent)

    with :ok <- entry_arrow(stack, label, n, text, indent),
         {:ok, kind, name} <- node(text, node_byte) do
      id = kind <> ":" <> name
      at = Forms.at(n, text, node_byte, byte_size(text) - node_byte)
      state = put(state, id, kind, name, at)

      state =
        case stack do
          [{_at, parent} | _] ->
            edge = %{"source" => parent, "target" => id, "label" => label}
            whole = Forms.at(n, text, indent, byte_size(rest))

            %{
              state
              | edges: [edge | state.edges],
                at: %{state.at | edges: [whole | state.at.edges]}
            }

          [] ->
            state
        end

      %{state | stack: [{indent, id} | stack]}
    else
      {:error, column, reason} ->
        %{state | faults: [Forms.fault(n, column, reason) | state.faults]}
    end
  end

  # A line's arrow and the byte its node starts at: `{{:arrow, label}, byte}`, the label
  # `nil` for an arrow of none, or `{nil, byte}` for a line of no arrow (an entry).
  defp arrow(rest, indent) do
    case {String.starts_with?(rest, "-> "), :binary.match(rest, " -> ")} do
      {true, _match} ->
        {{:arrow, nil}, indent + skip(rest, 3)}

      {false, {byte, _len}} ->
        label = String.trim(binary_part(rest, 0, byte))
        {{:arrow, if(label == "", do: nil, else: label)}, indent + skip(rest, byte + 4)}

      {false, :nomatch} ->
        {nil, indent}
    end
  end

  defp skip(rest, byte) do
    tail = binary_part(rest, byte, byte_size(rest) - byte)
    byte + byte_size(tail) - byte_size(String.trim_leading(tail))
  end

  defp entry_arrow([], {:arrow, _label}, _n, text, indent),
    do: {:error, Forms.col(text, indent), {:unexpected, "->"}}

  defp entry_arrow([], nil, _n, _text, _indent), do: :ok

  defp entry_arrow([_ | _], nil, _n, text, indent),
    do: {:error, Forms.col(text, indent), {:expected, "->"}}

  defp entry_arrow([_ | _], {:arrow, _label}, _n, _text, _indent), do: :ok

  # The kind and the name a line's node part writes.
  defp node(text, byte) do
    part = binary_part(text, byte, byte_size(text) - byte)

    case String.split(part, ~r/\s+/, parts: 2) do
      [kind, name] when kind in @kinds ->
        if String.trim(name) == "",
          do: {:error, Forms.col(text, byte), {:expected, :name}},
          else: {:ok, kind, String.trim(name)}

      [kind] when kind in @kinds ->
        {:error, Forms.col(text, byte), {:expected, :name}}

      _other ->
        {:error, Forms.col(text, byte), {:expected, :kind}}
    end
  end

  defp put(state, id, kind, name, at) do
    if Map.has_key?(elem(state.nodes, 1), id) do
      state
    else
      %{
        state
        | nodes: Forms.put_node(state.nodes, id, %{"id" => id, "kind" => kind, "label" => name}),
          at: %{state.at | nodes: Map.put(state.at.nodes, id, at)}
      }
    end
  end

  defp finish(state, header, direction) do
    case Enum.reverse(state.faults) do
      [] ->
        nodes = Forms.ordered(state.nodes)
        edges = for e <- Enum.reverse(state.edges), do: %{e | "label" => label_of(e["label"])}
        design = design(nodes, edges, direction)
        {:ok, design, source_map(state, header, nodes)}

      faults ->
        {:error, Enum.sort_by(faults, fn {[:text, n, c], _} -> {n, c} end)}
    end
  end

  defp label_of({:arrow, label}), do: label

  defp source_map(state, %{n: n, text: text}, nodes) do
    head = {n, 1, String.length(text)}
    edge_at = Enum.reverse(state.at.edges)

    %{[:frames, "main"] => head, [:layers, 0] => head, [:layers, 1] => head}
    |> Map.merge(
      for {row, i} <- Enum.with_index(nodes),
          into: %{},
          do: {[:slots, "nodes", :rows, i], Map.fetch!(state.at.nodes, row["id"])}
    )
    |> Map.merge(
      for {at, i} <- Enum.with_index(edge_at), into: %{}, do: {[:slots, "edges", :rows, i], at}
    )
  end

  # -- the design -------------------------------------------------------------------------------

  # The design of a page's flow: an edge and a node layer over one `layered` step, each
  # node sized and drawn by its kind's shape, and its kind written left of its box.
  defp design(nodes, edges, direction) do
    slots = %{
      "nodes" =>
        Forms.slot(
          ~w(id kind label),
          %{"id" => :category, "kind" => :category, "label" => :text},
          nodes,
          identity: "id"
        ),
      "edges" =>
        Forms.slot(
          ~w(source target label),
          %{"source" => :category, "target" => :category, "label" => :text},
          edges,
          optional: ["label"]
        )
    }

    step = fn other, output ->
      %{
        "op" => "layered",
        other => other,
        "output" => output,
        "direction" => direction,
        "shape" => "kind",
        "shapes" => @shapes,
        "node_sep" => 64,
        "diagram" => "page_flow"
      }
    end

    layers = [
      %{
        kind: "edge",
        data: %{slot: "edges", steps: [step.("nodes", "edges")]},
        channels: %{"path" => "path", "label" => "label"}
      },
      %{
        kind: "node",
        data: %{slot: "nodes", steps: [step.("edges", "nodes")]},
        channels: %{
          "x" => "x",
          "y" => "y",
          "width" => "width",
          "height" => "height",
          "label" => "label",
          "shape" => "shape"
        },
        label: %{text: "\#{field(kind)}", anchor: :x0, fit: :none}
      }
    ]

    Forms.design(slots, layers)
  end

  # -- printing --------------------------------------------------------------------------------

  @impl true
  def print(fragment) when is_map(fragment) do
    with {:ok, direction} <- written_direction(fragment),
         {:ok, text} <-
           written(Forms.rows(fragment, "nodes"), Forms.rows(fragment, "edges"), direction) do
      Forms.checked(__MODULE__, fragment, text)
    else
      _cannot -> :error
    end
  end

  def print(_fragment), do: :error

  @doc """
  The flow of `nodes` and `edges` rows (string-keyed, as the slots read them) written in
  this form under a header of `direction` (`"TB"`, `"LR"`, `"BT"` or `"RL"`): `{:ok, text}`,
  or `:error` for rows it can't write (a node of no kind, a name or label of a line break or
  an arrow).
  """
  @spec text([map()], [map()], String.t()) :: {:ok, String.t()} | :error
  def text(nodes, edges, direction \\ "TB") do
    case Map.fetch(@directions, direction) do
      {:ok, _} when is_list(nodes) and is_list(edges) -> written(nodes, edges, direction)
      _other -> :error
    end
  end

  defp written_direction(%{layers: [%{data: %{steps: [%{"direction" => d} | _]}} | _]}),
    do: Map.fetch(@written, d)

  defp written_direction(_fragment), do: :error

  defp written(nodes, edges, direction) do
    by_id = Map.new(nodes, &{&1["id"], &1})
    out = Enum.group_by(edges, & &1["source"])
    fed = MapSet.new(edges, & &1["target"])
    entries = for n <- nodes, not MapSet.member?(fed, n["id"]), do: n["id"]
    order = Enum.map(nodes, & &1["id"])

    {lines, _seen} =
      Enum.reduce(entries ++ order, {[], MapSet.new()}, fn id, {lines, seen} ->
        if MapSet.member?(seen, id),
          do: {lines, seen},
          else: walk(id, nil, 1, by_id, out, {lines, seen})
      end)

    lines = Enum.reverse(lines)

    if Enum.member?(lines, :error),
      do: :error,
      else: {:ok, Enum.join(["pageFlow " <> direction | lines], "\n")}
  end

  # A node's line at `depth`, then, the first time it is written, a line for each binding
  # it feeds, each one deeper.
  defp walk(id, edge, depth, by_id, out, {lines, seen}) do
    line = line(Map.get(by_id, id), edge, depth)

    if MapSet.member?(seen, id) do
      {[line | lines], seen}
    else
      Enum.reduce(Map.get(out, id, []), {[line | lines], MapSet.put(seen, id)}, fn e, acc ->
        walk(e["target"], e, depth + 1, by_id, out, acc)
      end)
    end
  end

  defp line(%{"kind" => kind, "label" => name}, edge, depth)
       when kind in @kinds and is_binary(name) do
    label = if edge, do: edge["label"]

    cond do
      not plain?(name) or (label != nil and not plain?(label)) or label == "" ->
        :error

      edge == nil ->
        indent(depth) <> kind <> " " <> name

      label == nil ->
        indent(depth) <> "-> " <> kind <> " " <> name

      true ->
        indent(depth) <> label <> " -> " <> kind <> " " <> name
    end
  end

  defp line(_node, _edge, _depth), do: :error

  defp plain?(text) when is_binary(text),
    do: String.trim(text) == text and text != "" and not String.contains?(text, ["\n", "->"])

  defp plain?(_text), do: false

  defp indent(depth), do: String.duplicate("  ", depth)
end
