defmodule Macaw.Frame.Selection do
  @moduledoc """
  The selection as a cell's fields hold it, and the view state each data layer draws it
  through (spec/05 §7.1), copied from visualize's `Visualize.Interaction`
  (`selection_fields/1`, `holds?/2`) and the selection drawing of `Visualize.Visual`. The
  interaction holder itself is not carried over: **a Frame draws the selection it is
  handed, never one it holds.**

      @type selection :: nil | [%{fields: [String.t()], value: term()}]

  - **One entry per field of the identity**, in field-name order, each with the fields of
    the cell's slots that link to it (links already applied by the host) and the value.
  - **A row holds the selection** when, for every entry, one of its fields has the
    entry's value (`holds?/2`), computed over a table's packed columns by `column/2`
    through `Macaw.Frame.Columns`, never row by row.
  - **A Frame showing it** (a row of a layer's table holds it) draws every data layer's
    rows in a view state, `"selected"` for a row that holds it and `"muted"` for every
    other (`states/2`), the names resolving as every palette name does (spec/02 §3.7), so a
    document or a theme restyles them; the state is a column beside the table, a list
    aligned to its rows, never a copy of them. **A Frame that does not show it draws
    exactly as before.**
  - **Until the core hands the selection in a cell's fields** (spec/01 §9,
    `Macaw.Frame.Contract`), what a host hands is the state's identity map, which is no
    selection of this shape: `entries/1` reads it as `nil`, and the Frame draws none.
  """

  alias Macaw.Data.Table
  alias Macaw.Frame.Columns

  @typedoc "A selection in a cell's fields (§7.1)."
  @type t :: nil | [%{fields: [String.t()], value: term()}]

  @doc """
  The selection's entries, sorted by their first field (visualize's
  `selection_fields/1`): a list of `%{fields, value}`, each `fields` a non-empty list of
  names, else `nil`: no selection, an empty one, or a term of another shape (the identity
  map a host hands before the core resolves it in fields).

      iex> Macaw.Frame.Selection.entries([%{fields: ["host", "node"], value: "h2"}])
      [%{fields: ["host", "node"], value: "h2"}]
      iex> Macaw.Frame.Selection.entries(%{"host" => "h2"})
      nil
  """
  @spec entries(term()) :: t()
  def entries([_ | _] = selection) do
    if Enum.all?(selection, &entry?/1),
      do: Enum.sort_by(selection, fn %{fields: [first | _]} -> first end),
      else: nil
  end

  def entries(_selection), do: nil

  defp entry?(%{fields: [_ | _] = fields, value: _value}), do: Enum.all?(fields, &is_binary/1)
  defp entry?(_entry), do: false

  @doc """
  Whether a row holds the selection (visualize's `holds?/2`): for every entry, one of its
  fields has the entry's value; `false` with no selection. A row's keys may be atoms or
  strings.

      iex> s = [%{fields: ["host"], value: "h2"}]
      iex> {Macaw.Frame.Selection.holds?(s, %{"host" => "h2"}), Macaw.Frame.Selection.holds?(s, %{host: "h1"})}
      {true, false}
  """
  @spec holds?(term(), term()) :: boolean()
  def holds?(selection, row) when is_map(row) do
    case entries(selection) do
      nil ->
        false

      entries ->
        named = Map.new(row, fn {key, value} -> {to_string(key), value} end)

        Enum.all?(entries, fn %{fields: linked, value: value} ->
          Enum.any?(linked, &(Map.fetch(named, &1) == {:ok, value}))
        end)
    end
  end

  def holds?(_selection, _row), do: false

  @doc """
  Which rows of `table` hold the selection (§7.1): a list of booleans aligned to the
  table's rows, read from the entries' fields' packed columns through
  `Macaw.Frame.Columns.read/3`, each field once; `nil` with no selection, or a table that
  has none of the fields an entry names.

      iex> {:ok, t} = Macaw.Data.Table.from([%{"host" => "h1"}, %{"host" => "h2"}])
      iex> Macaw.Frame.Selection.column(t, [%{fields: ["host"], value: "h2"}])
      [false, true]
  """
  @spec column(term(), term()) :: [boolean()] | nil
  def column(%Table{} = table, selection) do
    with [_ | _] = entries <- entries(selection),
         names = Table.names(table) |> Enum.map(&to_string/1) |> MapSet.new(),
         true <- Enum.all?(entries, fn e -> Enum.any?(e.fields, &MapSet.member?(names, &1)) end) do
      size = Table.size(table)

      entries
      |> Enum.map(fn %{fields: fields, value: value} ->
        fields
        |> Enum.filter(&MapSet.member?(names, &1))
        |> Enum.map(fn field -> Enum.map(Columns.read(table, field), &(&1 == value)) end)
        |> any_of(size)
      end)
      |> all_of(size)
    else
      _none -> nil
    end
  end

  def column(_table, _selection), do: nil

  defp any_of([first | rest], _size), do: Enum.reduce(rest, first, &zip_with(&1, &2, :or))
  defp any_of([], size), do: List.duplicate(false, size)

  defp all_of([first | rest], _size), do: Enum.reduce(rest, first, &zip_with(&1, &2, :and))

  defp zip_with(a, b, :or), do: Enum.zip_with(a, b, &(&1 or &2))
  defp zip_with(a, b, :and), do: Enum.zip_with(a, b, &(&1 and &2))

  @doc """
  Whether a held column shows the selection: some row holds it.

      iex> {Macaw.Frame.Selection.shown?([false, true]), Macaw.Frame.Selection.shown?(nil)}
      {true, false}
  """
  @spec shown?(term()) :: boolean()
  def shown?(column) when is_list(column), do: Enum.any?(column)
  def shown?(_column), do: false

  @doc """
  The view state of each row (§7.1): `"selected"` where the row holds the selection,
  `"muted"` elsewhere, as the style grammar names them.

      iex> Macaw.Frame.Selection.states([true, false])
      ["selected", "muted"]
  """
  @spec states(term()) :: [String.t()]
  def states(column) when is_list(column),
    do: Enum.map(column, &if(&1, do: "selected", else: "muted"))

  def states(_column), do: []
end
