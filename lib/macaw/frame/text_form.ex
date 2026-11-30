defmodule Macaw.Frame.TextForm do
  @moduledoc """
  A text form of the frame document (spec/02 §11.3): a notation a person types, read into
  a fragment of the frame document type and judged as any value is. A text form never
  defines a second document type.

  A text form is a module implementing this behavior: `name/0`, the first word of a
  document written in it; `parse/2`, the text read into a fragment and its **source map**
  (`%{path => {line, column, length}}`, lines and columns from 1, columns in grapheme
  clusters), or positioned faults; and optionally `print/1` and `vocabulary/0`.

  **The registry is explicit and default closed** (`registry/1`), built from the modules a
  host lists; a name two forms claim is a fault of the registry. `read/3` reads a text: the
  form named by its first word, the kernel's `bytes` limit first, `parse/2`, then
  `Macaw.Frame.Document.check/2` of the fragment, every fault re-rooted at its position as
  `{[:text, line, column], {:at, path, reason}}`. **Never a raise, never an atom.** The
  second cut's diagram forms are `Macaw.Frame.TextForms`' (flowchart, sequence, state,
  class, ER, Gantt and timeline); a host lists the ones it reads.

      iex> Macaw.Frame.TextForm.registry([])
      {:ok, %{}}
      iex> Macaw.Frame.TextForm.read("flowchart\\nA --> B", %{})
      {:error, [{[:text, 1, 1], {:unknown, :text_form, "flowchart"}}]}
  """

  alias Macaw.Frame.Document
  alias Macaw.Base.Fault

  @typedoc "Where a path of the fragment was written: line, column and length, from 1."
  @type position :: {pos_integer(), pos_integer(), non_neg_integer()}

  @typedoc "A fragment's source map: each path the parser wrote, and where."
  @type source_map :: %{[term()] => position()}

  @typedoc "A positioned fault: a kernel fault whose path names the position."
  @type positioned_fault :: {[:text | pos_integer()], term()}

  @typedoc "A registry of text forms by name."
  @type registry :: %{String.t() => module()}

  @doc "The form's name, unique in a registry, the first word of a document written in it."
  @callback name() :: String.t()

  @doc "The text read into a fragment and its source map, or every positioned fault."
  @callback parse(text :: String.t(), opts :: keyword()) ::
              {:ok, map(), source_map()} | {:error, [positioned_fault()]}

  @doc "The fragment written back in the form, where it can be."
  @callback print(fragment :: map()) :: {:ok, String.t()} | :error

  @doc "The words the form reserves, for an editor's completion."
  @callback vocabulary() :: %{keywords: [String.t()]}

  @optional_callbacks print: 1, vocabulary: 0

  @bytes Macaw.Layers.Limits.defaults().bytes

  @doc """
  The registry of the forms `modules` lists (§11.3): `{:ok, %{name => module}}`, or every
  fault: a module that is no text form `{[:text_forms, i], {:type, :text_form}}`, a name
  two forms claim `{[:text_forms, name], {:named_twice, module, other}}`.
  """
  @spec registry(term()) :: {:ok, registry()} | {:error, [Fault.t(), ...]}
  def registry(modules) when is_list(modules) do
    {named, faults} =
      modules
      |> Enum.with_index()
      |> Enum.reduce({%{}, []}, fn {module, i}, {named, faults} ->
        cond do
          not form?(module) ->
            {named, faults ++ [{[:text_forms, i], {:type, :text_form}}]}

          Map.has_key?(named, module.name()) ->
            other = Map.fetch!(named, module.name())
            {named, faults ++ [{[:text_forms, module.name()], {:named_twice, module, other}}]}

          true ->
            {Map.put(named, module.name(), module), faults}
        end
      end)

    if faults == [], do: {:ok, named}, else: {:error, faults}
  end

  def registry(_modules), do: {:error, [{[:text_forms], {:type, :list}}]}

  defp form?(module) when is_atom(module) do
    Code.ensure_loaded?(module) and function_exported?(module, :name, 0) and
      function_exported?(module, :parse, 2) and is_binary(module.name())
  end

  defp form?(_module), do: false

  @doc """
  A text read into a fragment and judged (§11.3): `{:ok, fragment}`, or every fault
  ordered by position. `opts` are `Macaw.Frame.Document.check/2`'s, and `limits:` whose
  `bytes` bounds the text.
  """
  @spec read(term(), term(), term()) :: {:ok, map()} | {:error, [Fault.t(), ...]}
  def read(text, registry, opts \\ [])

  def read(text, registry, opts) when is_binary(text) and is_map(registry) and is_list(opts) do
    limit = limits(opts)

    with :ok <- bytes(text, limit),
         {:ok, module} <- form(text, registry),
         {:ok, fragment, source_map} <- parsed(module, text, opts) do
      case Document.check(fragment, Keyword.drop(opts, [:limits])) do
        {:ok, value} -> {:ok, value}
        {:error, faults} -> {:error, faults |> Enum.map(&placed(&1, source_map)) |> by_position()}
      end
    end
  end

  def read(text, registry, opts) do
    faults =
      if(is_binary(text), do: [], else: [{[:text], {:type, :string}}]) ++
        if(is_map(registry), do: [], else: [{[:registry], {:type, :registry}}]) ++
        if is_list(opts), do: [], else: [{[:opts], {:type, :keyword}}]

    {:error, faults}
  end

  defp limits(opts) do
    case Keyword.get(opts, :limits, []) do
      limits when is_list(limits) ->
        case Keyword.get(limits, :bytes) do
          n when is_integer(n) and n > 0 and n <= @bytes -> n
          {:raise, n} when is_integer(n) and n > @bytes -> n
          _default -> @bytes
        end

      _other ->
        @bytes
    end
  end

  defp bytes(text, limit) do
    if byte_size(text) <= limit,
      do: :ok,
      else: {:error, [{[:text, 1, 1], {:limit, :bytes, limit, byte_size(text)}}]}
  end

  # The form named by the text's first word.
  defp form(text, registry) do
    word = text |> String.trim_leading() |> String.split(~r/\s/, parts: 2) |> hd()

    case Map.fetch(registry, word) do
      {:ok, module} -> {:ok, module}
      :error -> {:error, [{[:text, 1, 1], {:unknown, :text_form, word}}]}
    end
  end

  defp parsed(module, text, opts) do
    case module.parse(text, opts) do
      {:ok, fragment, source_map} when is_map(fragment) and is_map(source_map) ->
        {:ok, fragment, source_map}

      {:error, [_ | _] = faults} ->
        {:error, by_position(faults)}

      _other ->
        {:error, [{[:text, 1, 1], {:type, :parse}}]}
    end
  end

  # A validator fault at the position its path, or its nearest ancestor, was written at;
  # the document's first line where none is mapped.
  defp placed({path, reason}, source_map) do
    {line, column} = position(path, source_map)
    {[:text, line, column], {:at, path, reason}}
  end

  defp position(path, source_map) do
    case Map.fetch(source_map, path) do
      {:ok, {line, column, _length}} -> {line, column}
      :error when path == [] -> {1, 1}
      :error -> position(Enum.drop(path, -1), source_map)
    end
  end

  defp by_position(faults), do: Enum.sort_by(faults, &elem(&1, 0))

  @doc """
  A positioned fault in words: `line 3, column 5: …`; any other fault as
  `Macaw.Frame.Document.format/1` words it.

      iex> Macaw.Frame.TextForm.format({[:text, 3, 5], {:unknown, :text_form, "x"}})
      "line 3, column 5: no registered text form is named \\"x\\""
  """
  @spec format(term()) :: String.t()
  def format({[:text, line, column], reason}) when is_integer(line) and is_integer(column),
    do: "line #{line}, column #{column}: #{Macaw.Frame.Document.Validator.Words.sentence(reason)}"

  def format(fault), do: Document.format(fault)
end
