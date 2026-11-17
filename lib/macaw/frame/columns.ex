defmodule Macaw.Frame.Columns do
  @moduledoc """
  The one place the Frame and its layers read a table's columns (spec/05 §4.2, spec/12
  §3): data stays columnar along the whole path, a delivery's `Macaw.Data.Table` held as
  it arrived, and every read of its values goes through this module.

  - `read/3` answers a column's values, the whole column or, with `window: {first,
    count}`, only that run of rows, so a read that cannot be avoided decodes only what is
    visible;
  - `rows_at/2` answers the rows at some indices, the edge that names a row;
  - `type/2` a column's type, which decodes nothing;
  - `bound/2` a table read through a cell's binding of roles to fields.

  **The seam.** Today a read decodes a chunk's packed binary into a list
  (`Macaw.Data.Table.column/2`). When macaw_data's packed read lands, this module switches
  to reading the packed binaries directly and nothing calling it changes. `bound/2` is the
  one read that rebuilds a table (the roles' columns renamed), and only when a binding
  names a field other than its role: an identity binding answers the table as given.
  """

  alias Macaw.Data.Table

  @doc """
  A column's values by name (spec/05 §4.2): a list, `[]` for a name the table lacks or a
  table that is no table. `window: {first, count}` reads only that run of rows.

      iex> {:ok, t} = Macaw.Data.Table.from([%{"v" => 1}, %{"v" => 2}, %{"v" => 3}])
      iex> {Macaw.Frame.Columns.read(t, "v"), Macaw.Frame.Columns.read(t, "v", window: {1, 2})}
      {[1, 2, 3], [2, 3]}
  """
  @spec read(term(), term(), keyword()) :: list()
  def read(table, name, opts \\ [])

  def read(%Table{} = table, name, opts) when is_list(opts) do
    case Keyword.get(opts, :window) do
      {first, count} when is_integer(first) and is_integer(count) and first >= 0 and count >= 0 ->
        table |> Table.slice(first, count) |> column(name)

      _whole ->
        column(table, name)
    end
  end

  def read(_table, _name, _opts), do: []

  defp column(%Table{} = table, name), do: Table.column(table, name) || []
  defp column(_table, _name), do: []

  @doc "A table's column names, in its order, `[]` for a value that is no table; reads no value."
  @spec names(term()) :: [String.t()]
  def names(%Table{} = table), do: Table.names(table)
  def names(_table), do: []

  @doc "A column's type, `nil` for a name the table lacks; reads no value."
  @spec type(term(), term()) :: Table.type() | nil
  def type(%Table{} = table, name), do: Table.column_type(table, name)
  def type(_table, _name), do: nil

  @doc """
  The rows at `indices` as row maps, in one gather (spec/04 §1.2); an index the table lacks
  answers `%{}` in its place.
  """
  @spec rows_at(term(), [non_neg_integer()]) :: [map()]
  def rows_at(%Table{} = table, indices) when is_list(indices) do
    case Table.rows_at(table, indices) do
      {:ok, rows} -> Enum.map(rows, &(&1 || %{}))
      {:error, _faults} -> Enum.map(indices, fn _i -> %{} end)
    end
  end

  def rows_at(_table, indices) when is_list(indices), do: Enum.map(indices, fn _i -> %{} end)
  def rows_at(_table, _indices), do: []

  @doc """
  A table read through a binding of roles to fields (`%{role => field}`, spec/05 §1.3):
  each bound field's column under its role's name, every other column as it is. A binding
  whose every field is its role's name answers the table as given, with nothing read.
  """
  @spec bound(Table.t(), map()) :: Table.t()
  def bound(%Table{} = table, bindings) when is_map(bindings) do
    renames =
      for {role, field} <- bindings, is_binary(field), field != role, into: %{}, do: {field, role}

    if renames == %{} do
      table
    else
      columns =
        for name <- Table.names(table),
            do: {Map.get(renames, name, name), type(table, name), read(table, name)}

      case Table.new(columns) do
        {:ok, renamed} -> renamed
        {:error, _faults} -> table
      end
    end
  end

  def bound(table, _bindings), do: table
end
