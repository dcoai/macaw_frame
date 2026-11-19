defmodule Macaw.Frame.TextForms do
  @moduledoc """
  The second cut's text forms (spec/02 §11.3, spec/13 §7.3): one `Macaw.Frame.TextForm`
  per diagram, each mermaid-like, read into a design of a layout frame whose `node`,
  `edge`, `lane` and `grid` layers draw the diagram's slots, the slots filled with
  **static rows** (a slot's `rows`), so the same design bound to sources draws a live
  diagram instead.

  | Form | First word | Slots | Layout step |
  |---|---|---|---|
  | `Flowchart` | `flowchart` | `nodes`, `edges`, `groups` | `layered` |
  | `State` | `stateDiagram` | `nodes`, `edges`, `groups` | `layered` |
  | `Class` | `classDiagram` | `nodes`, `edges`, `members` | `layered` |
  | `Er` | `erDiagram` | `nodes`, `edges`, `attributes` | `layered` |
  | `Sequence` | `sequenceDiagram` | `nodes` (participants), `messages` | `sequence` |
  | `Gantt` | `gantt` | `tasks` | `gantt` |
  | `Timeline` | `timeline` | `events` | `gantt` (each event a milestone) |
  | `PageFlow` | `pageFlow` | `nodes`, `edges` | `layered` (spec/13 §7.5) |

  Each answers every fault of a text at once, a syntax fault as
  `{[:text, line, column], {:parse, reason}}` (columns in grapheme clusters, from 1), and
  makes no atom of the text: names, labels and spellings stay strings. Each prints a
  design back canonically where it can (`print/1`), and `parse(print(f))` reads `f` back.

      iex> {:ok, registry} = Macaw.Frame.TextForms.registry()
      iex> Map.keys(registry) |> Enum.sort()
      ["classDiagram", "erDiagram", "flowchart", "gantt", "pageFlow", "sequenceDiagram", "stateDiagram", "timeline"]
  """

  alias Macaw.Frame.TextForm

  @doc "Every diagram text form, in spec/13 §7.3's order, then §7.5's page flow."
  @spec all() :: [module()]
  def all do
    [
      __MODULE__.Flowchart,
      __MODULE__.Sequence,
      __MODULE__.State,
      __MODULE__.Class,
      __MODULE__.Er,
      __MODULE__.Gantt,
      __MODULE__.Timeline,
      __MODULE__.PageFlow
    ]
  end

  @doc "The registry of every diagram text form (`Macaw.Frame.TextForm.registry/1`)."
  @spec registry() :: {:ok, TextForm.registry()} | {:error, list()}
  def registry, do: TextForm.registry(all())

  # -- for the forms -------------------------------------------------------------------------

  @typedoc false
  @type line :: %{n: pos_integer(), text: String.t()}

  @doc false
  # A text's header and its statement lines: `{header, lines}`, the header the first line
  # that is not blank or a comment (`%%`), each line `%{n, text}` with its trailing blanks
  # and a trailing `;` dropped; `{nil, []}` for a text of no statement.
  @spec lines(String.t()) :: {line() | nil, [line()]}
  def lines(text) do
    numbered =
      text
      |> String.split(["\r\n", "\n"])
      |> Enum.with_index(1)
      |> Enum.map(fn {line, n} ->
        %{n: n, text: line |> String.trim_trailing() |> trim_semi()}
      end)
      |> Enum.reject(
        &(String.trim(&1.text) == "" or String.starts_with?(String.trim(&1.text), "%%"))
      )

    case numbered do
      [] -> {nil, []}
      [header | rest] -> {header, rest}
    end
  end

  defp trim_semi(line) do
    if String.ends_with?(line, ";"),
      do: String.trim_trailing(String.slice(line, 0..-2//1)),
      else: line
  end

  @doc false
  # The header's words after the form's name, or the fault of a header of another name.
  @spec header(line() | nil, String.t()) :: {:ok, [String.t()]} | {:error, [tuple()]}
  def header(nil, name), do: {:error, [fault(1, 1, {:expected, name})]}

  def header(%{n: n, text: text}, name) do
    case String.split(text) do
      [^name | words] -> {:ok, words}
      [word | _] -> {:error, [fault(n, column(text, word), {:expected, name})]}
    end
  end

  @doc false
  # The column (graphemes, from 1) a byte offset of a line starts at.
  @spec col(String.t(), non_neg_integer()) :: pos_integer()
  def col(text, byte), do: String.length(binary_part(text, 0, min(byte, byte_size(text)))) + 1

  @doc false
  # The column of the first occurrence of `word` in a line.
  @spec column(String.t(), String.t()) :: pos_integer()
  def column(text, word) do
    case :binary.match(text, word) do
      {byte, _len} -> col(text, byte)
      :nomatch -> 1
    end
  end

  @doc false
  # A source position of `len` bytes from `byte` on line `n`.
  @spec at(pos_integer(), String.t(), non_neg_integer(), non_neg_integer()) ::
          TextForm.position()
  def at(n, text, byte, len),
    do:
      {n, col(text, byte),
       String.length(binary_part(text, byte, min(len, byte_size(text) - byte)))}

  @doc false
  # A syntax fault at a position.
  @spec fault(pos_integer(), pos_integer(), term()) :: TextForm.positioned_fault()
  def fault(n, column, reason), do: {[:text, n, column], {:parse, reason}}

  @doc false
  # The column of a line's first character that is not a blank, and the line from there.
  @spec indented(String.t()) :: {non_neg_integer(), String.t()}
  def indented(text) do
    trimmed = String.trim_leading(text)
    {byte_size(text) - byte_size(trimmed), trimmed}
  end

  @doc false
  # A label as written: `<br>` a line break, quotes around it dropped.
  @spec label(String.t()) :: String.t()
  def label(text) do
    text = String.trim(text)

    text =
      if String.length(text) >= 2 and String.starts_with?(text, "\"") and
           String.ends_with?(text, "\""),
         do: String.slice(text, 1..-2//1),
         else: text

    String.replace(text, ~r{<br\s*/?>}, "\n")
  end

  @doc false
  # A label written back: a line break as `<br>`.
  @spec written(String.t()) :: String.t()
  def written(label), do: String.replace(label, "\n", "<br>")

  @doc false
  # A slot node: its fields, their types, the identity's requirement, the optional ones
  # and its static rows, each a map of every field.
  @spec slot([String.t()], map(), [map()], keyword()) :: map()
  def slot(fields, types, rows, opts \\ []) do
    identity = Keyword.get(opts, :identity)

    %{
      fields: fields,
      types: types,
      requires: if(identity, do: %{identity => [:identity]}, else: %{}),
      optional: Keyword.get(opts, :optional, []),
      rows: Enum.map(rows, fn row -> Map.new(fields, &{&1, Map.get(row, &1)}) end)
    }
  end

  @doc false
  # A design of one layout frame drawing `layers` over `slots`, a pick on an element
  # writing its row's identity (a node's id).
  @spec design(map(), [map()], map()) :: map()
  def design(slots, layers, meta \\ %{}) do
    base = %{
      slots: slots,
      interaction: %{pick: true},
      frames: %{"main" => %{kind: "layout"}},
      layers: layers
    }

    if meta == %{}, do: base, else: Map.put(base, :meta, meta)
  end

  @doc false
  # The `nodes` and `edges` slots and the edge and node layers of a layered diagram, the
  # step's options `step`, with `extra` slots beside them.
  @spec graph([map()], [map()], map(), map(), keyword()) :: map()
  def graph(nodes, edges, step, extra, opts \\ []) do
    node_fields = ~w(id label shape group)
    edge_fields = ~w(source target label head tail line)

    slots =
      Map.merge(
        %{
          "nodes" =>
            slot(
              node_fields,
              %{"id" => :category, "label" => :text, "shape" => :category, "group" => :category},
              nodes,
              identity: "id",
              optional: ~w(shape group)
            ),
          "edges" =>
            slot(
              edge_fields,
              %{
                "source" => :category,
                "target" => :category,
                "label" => :text,
                "head" => :category,
                "tail" => :category,
                "line" => :category
              },
              edges,
              optional: ~w(label head tail line)
            )
        },
        extra
      )

    laid = fn other, output ->
      %{
        slot: if(output == "nodes", do: "nodes", else: "edges"),
        steps: [Map.merge(step, %{"op" => "layered", other => other, "output" => output})]
      }
    end

    layers = [
      %{
        kind: "edge",
        data: laid.("nodes", "edges"),
        channels: %{
          "path" => "path",
          "label" => "label",
          "head" => "head",
          "tail" => "tail",
          "line" => "line"
        }
      },
      %{
        kind: "node",
        data: laid.("edges", "nodes"),
        channels: %{
          "x" => "x",
          "y" => "y",
          "width" => "width",
          "height" => "height",
          "label" => "label",
          "shape" => "shape"
        },
        options: Keyword.get(opts, :node_options, %{})
      }
    ]

    design(slots, layers)
  end

  @doc false
  # A fragment's static rows of a slot, `[]` without them.
  @spec rows(map(), String.t()) :: [map()]
  def rows(fragment, slot) do
    case fragment do
      %{slots: %{^slot => %{rows: rows}}} when is_list(rows) -> rows
      _none -> []
    end
  end

  @doc false
  # A printed text checked against the fragment it was printed from: the text when it
  # reads back to the fragment, else `:error` (spec/02 §11.3: a round trip where it can be).
  @spec checked(module(), map(), iodata()) :: {:ok, String.t()} | :error
  def checked(form, fragment, iodata) do
    text = IO.iodata_to_binary(iodata)

    case form.parse(text, []) do
      {:ok, ^fragment, _map} -> {:ok, text}
      _other -> :error
    end
  end

  @doc false
  # An ordered set of rows by id, the order newest first: what a parser accumulates its
  # nodes in. `ordered/1` answers the rows oldest first.
  @spec put_node({[term()], map()}, term(), map()) :: {[term()], map()}
  def put_node({order, rows}, id, row) do
    if Map.has_key?(rows, id),
      do: {order, Map.update!(rows, id, &Map.merge(&1, row))},
      else: {[id | order], Map.put(rows, id, row)}
  end

  @doc false
  @spec ordered({[term()], map()}) :: [map()]
  def ordered({order, rows}), do: order |> Enum.reverse() |> Enum.map(&Map.fetch!(rows, &1))
end
