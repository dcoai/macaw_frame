defmodule Macaw.Frame.TextForms.Er do
  @moduledoc """
  The `erDiagram` text form (spec/02 §11.3, spec/13 §7.3): an entity–relationship diagram
  written as mermaid writes one, read into a layered diagram's design
  (`Macaw.Frame.TextForms`) whose edges end in crow's feet.

      erDiagram
        CUSTOMER ||--o{ ORDER : places
        ORDER ||--|{ LINE_ITEM : contains
        CUSTOMER {
          string name PK
          string email UK
        }

  - **A relationship** is `A <left><line><right> B : label`: the line `--` (identifying,
    `solid`) or `..` (`dashed`); the left cardinality at `A`, `||` (`one`), `|o`
    (`zero_or_one`), `}|` (`one_or_many`) or `}o` (`zero_or_many`); the right at `B`,
    `||`, `o|`, `|{` or `o{` alike. Its label is required, quoted or not.
  - **An entity** is named by a relationship, alone on a line, or by a block `NAME {` with
    an attribute a line, `type name [key]`, until `}`; a key is `PK`, `FK` or `UK`, or
    several joined by commas.

  Rows: `nodes` (`id`, `label` the name and its attributes a line each, `shape` `rect`)
  in order of first appearance; `edges` (`source`, `target`, `label`, `head` the right
  cardinality, `tail` the left, `line`) in order; `attributes` (`entity`, `name`, `type`,
  `key`) in entity order. Faults, every one at once: `{:expected, :relationship}`,
  `{:expected, :label}`, `{:expected, :attribute}`, `{:unclosed, "entity"}`,
  `{:unexpected, "}"}`. `print/1` writes the entities, then the relationships.
  """

  @behaviour Macaw.Frame.TextForm

  alias Macaw.Frame.TextForms, as: Forms

  @id "[A-Za-z0-9_]+"
  @ends "\\|\\||\\|o|o\\||\\}\\||\\|\\{|\\}o|o\\{"
  @cardinality %{
    "||" => "one",
    "|o" => "zero_or_one",
    "o|" => "zero_or_one",
    "}|" => "one_or_many",
    "|{" => "one_or_many",
    "}o" => "zero_or_many",
    "o{" => "zero_or_many"
  }
  @left %{"one" => "||", "zero_or_one" => "|o", "one_or_many" => "}|", "zero_or_many" => "}o"}
  @right %{"one" => "||", "zero_or_one" => "o|", "one_or_many" => "|{", "zero_or_many" => "o{"}
  @relationship ~r/^(#{@id})\s+(#{@ends})(--|\.\.)(#{@ends})\s+(#{@id})\s*(?::\s*(.*))?$/

  @impl true
  def name, do: "erDiagram"

  @impl true
  def vocabulary, do: %{keywords: ~w(erDiagram PK FK UK)}

  @impl true
  def parse(text, _opts) when is_binary(text) do
    {header, lines} = Forms.lines(text)

    with {:ok, words} <- Forms.header(header, name()) do
      faults =
        for word <- Enum.take(words, 1),
            do: Forms.fault(header.n, Forms.column(header.text, word), {:unexpected, word})

      state = %{
        nodes: {[], %{}},
        attributes: [],
        edges: [],
        open: nil,
        faults: faults,
        at: %{nodes: %{}, edges: [], attributes: []}
      }

      lines |> Enum.reduce(state, &statement/2) |> finish(header)
    end
  end

  def parse(_text, _opts), do: {:error, [Forms.fault(1, 1, {:type, :string})]}

  defp statement(%{n: n, text: text}, %{open: {entity, _n, _c}} = state) do
    {indent, rest} = Forms.indented(text)

    cond do
      rest == "}" ->
        %{state | open: nil}

      match = Regex.run(~r/^(\S+)\s+(\S+)(?:\s+((?:PK|FK|UK)(?:\s*,\s*(?:PK|FK|UK))*))?$/, rest) ->
        [_all, type, name | key] = match
        key = if key in [[], [""]], do: nil, else: String.replace(hd(key), " ", "")
        row = %{"entity" => entity, "name" => name, "type" => type, "key" => key}
        at = Forms.at(n, text, indent, byte_size(rest))

        %{
          state
          | attributes: [row | state.attributes],
            at: Map.update!(state.at, :attributes, &[at | &1])
        }

      true ->
        fault(state, n, Forms.col(text, indent), {:expected, :attribute})
    end
  end

  defp statement(%{n: n, text: text}, state) do
    {indent, rest} = Forms.indented(text)
    at = Forms.at(n, text, indent, byte_size(rest))

    cond do
      rest == "}" ->
        fault(state, n, Forms.col(text, indent), {:unexpected, "}"})

      match = Regex.run(~r/^(#{@id})\s*\{$/, rest) ->
        [_all, id] = match
        %{put(state, id, at) | open: {id, n, Forms.col(text, indent)}}

      match = Regex.run(@relationship, rest) ->
        [_all, source, left, line, right, target | label] = match

        case label do
          [label] when label != "" ->
            relationship(state, source, target, {left, line, right}, Forms.label(label), at)

          _none ->
            fault(state, n, Forms.col(text, indent + byte_size(rest)), {:expected, :label})
        end

      match = Regex.run(~r/^(#{@id})$/, rest) ->
        [_all, id] = match
        put(state, id, at)

      true ->
        fault(state, n, Forms.col(text, indent), {:expected, :relationship})
    end
  end

  defp relationship(state, source, target, {left, line, right}, label, at) do
    state = state |> put(source, at) |> put(target, at)

    edge = %{
      "source" => source,
      "target" => target,
      "label" => label,
      "head" => Map.fetch!(@cardinality, right),
      "tail" => Map.fetch!(@cardinality, left),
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
        {_id, n, c} -> [Forms.fault(n, c, {:unclosed, "entity"})]
        nil -> []
      end

    case Enum.reverse(state.faults) ++ unclosed do
      [] ->
        nodes = Forms.ordered(state.nodes)
        index = nodes |> Enum.with_index() |> Map.new(fn {row, i} -> {row["id"], i} end)

        attributes =
          Enum.zip(Enum.reverse(state.attributes), Enum.reverse(state.at.attributes))
          |> Enum.with_index()
          |> Enum.sort_by(fn {{row, _at}, i} -> {Map.fetch!(index, row["entity"]), i} end)
          |> Enum.map(&elem(&1, 0))

        lines =
          Enum.group_by(attributes, &elem(&1, 0)["entity"], fn {row, _at} ->
            Enum.join(Enum.reject([row["type"], row["name"], row["key"]], &is_nil/1), " ")
          end)

        nodes =
          Enum.map(nodes, fn row ->
            Map.put(row, "label", Enum.join([row["id"] | Map.get(lines, row["id"], [])], "\n"))
          end)

        fragment =
          Forms.graph(
            nodes,
            Enum.reverse(state.edges),
            %{"direction" => "tb", "diagram" => "er"},
            %{
              "attributes" =>
                Forms.slot(
                  ~w(entity name type key),
                  %{
                    "entity" => :category,
                    "name" => :text,
                    "type" => :category,
                    "key" => :category
                  },
                  Enum.map(attributes, &elem(&1, 0)),
                  optional: ["key"]
                )
            }
          )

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
                {{_row, at}, i} <- Enum.with_index(attributes),
                do: {[:slots, "attributes", :rows, i], at}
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
    attributes = Enum.group_by(Forms.rows(fragment, "attributes"), & &1["entity"])

    entities =
      Enum.flat_map(Forms.rows(fragment, "nodes"), fn %{"id" => id} ->
        case Map.get(attributes, id, []) do
          [] ->
            [id]

          rows ->
            lines =
              for row <- rows,
                  do:
                    "  " <>
                      Enum.join(
                        Enum.reject([row["type"], row["name"], row["key"]], &is_nil/1),
                        " "
                      )

            ["#{id} {"] ++ lines ++ ["}"]
        end
      end)

    relationships =
      for edge <- Forms.rows(fragment, "edges") do
        left = Map.get(@left, edge["tail"])
        right = Map.get(@right, edge["head"])
        line = %{"solid" => "--", "dashed" => ".."}[edge["line"]]

        if left == nil or right == nil or line == nil or edge["label"] in [nil, ""],
          do: :error,
          else:
            "#{edge["source"]} #{left}#{line}#{right} #{edge["target"]} : #{label(edge["label"])}"
      end

    if Enum.member?(relationships, :error),
      do: :error,
      else:
        Forms.checked(
          __MODULE__,
          fragment,
          Enum.intersperse(["erDiagram" | entities ++ relationships], "\n")
        )
  end

  def print(_fragment), do: :error

  defp label(label) do
    written = Forms.written(label)

    if String.trim(written) == written and not String.contains?(written, "\""),
      do: written,
      else: "\"#{written}\""
  end
end
