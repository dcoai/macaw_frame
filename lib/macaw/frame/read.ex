defmodule Macaw.Frame.Read do
  @moduledoc """
  A delivery read into its slot's table (spec/05 §4), copied from visualize's
  `Visualize.Chart.Compiled.Sources` (the one function every place a delivery's data
  enters calls, a source its slot cannot read a fault, never a raise) and
  `Visualize.Data.Same` (two terms the same data when their tables are equal by content,
  never by chunking). Its five `rescue` sites are not carried over: every answer is a
  value.

  - **A delivery holding a `Macaw.Data.Table` is held as that very table** (§4.2): no copy,
    no repack, its chunks' identities kept, so the per-chunk cache reuses every unchanged
    chunk's part.
  - **Any other rows are packed once**, by `Macaw.Data.Delivery.table/2` with the slot's
    declared types; tuple rows are named by the slot's bound fields first (its declared
    fields in order, each read through the cell's binding). Rows that do not pack are
    `{:rows, reason}`, which the value holds at `["sources", slot]`.
  - **The roles are read by their bound fields** when the layers draw, through the one
    column accessor `Macaw.Frame.Columns.bound/2`, never by decoding the table here.
  - **What a delivery says beside its rows** (§4.3, `drawn/1`): `served.window`,
    `served.resolution`, `served.reduced_with` and `served.complete_until` change the
    picture (a continuous layer handed rows reduced by M4 at its width draws them without
    reducing again, `Macaw.Frame.Layer.Device.reduced?/2`); `served.stale`, `capped` and
    `reduced_by` are the host's drawn state and change no pixel, so two deliveries
    differing only in those draw the same.
  """

  alias Macaw.Data.{Delivery, Table}

  @drawn [:window, :resolution, :reduced_with, :complete_until]

  @doc """
  A delivery's rows as its slot's table (§4.2): `{:ok, table}`, the delivery's own table
  when it holds one, else its rows packed with the slot's declared `types` and, for rows
  without names, the slot's `fields` named through `bindings` (`%{role => field}`); or
  `{:error, {:rows, reason}}` for rows that do not pack.

      iex> {:ok, t} = Macaw.Data.Table.from([%{"v" => 1}])
      iex> {:ok, held} = Macaw.Frame.Read.table(Macaw.Data.Delivery.new!(t), %{fields: ["v"]}, %{})
      iex> held == t
      true
      iex> Macaw.Frame.Read.table(%Macaw.Data.Delivery{rows: [1, 2], served: %{}}, %{fields: ["v"]}, %{})
      {:error, {:rows, [{[], {:type, :rows}}]}}
  """
  @spec table(term(), term(), term()) :: {:ok, Table.t()} | {:error, {:rows, term()}}
  def table(%Delivery{rows: %Table{} = table}, _slot, _bindings), do: {:ok, table}

  def table(%Delivery{} = delivery, slot, bindings) do
    slot = if is_map(slot), do: slot, else: %{}
    bindings = if is_map(bindings), do: bindings, else: %{}

    opts =
      [types: declared_types(slot, bindings)] ++
        if delivery.names == nil and tuples?(delivery.rows),
          do: [names: names(slot, bindings)],
          else: []

    case Delivery.table(delivery, opts) do
      {:ok, table} -> {:ok, table}
      {:error, reason} -> {:error, {:rows, reason}}
    end
  end

  def table(_delivery, _slot, _bindings), do: {:error, {:rows, {:type, :delivery}}}

  # The slot's declared types by the bound fields they name.
  defp declared_types(slot, bindings) do
    for {role, type} <- Map.get(slot, :types) || %{},
        is_atom(type),
        into: %{},
        do: {field(bindings, to_string(role)), type}
  end

  defp names(slot, bindings),
    do: for(role <- Map.get(slot, :fields) || [], do: field(bindings, to_string(role)))

  defp field(bindings, role) do
    case Map.get(bindings, role) do
      field when is_binary(field) -> field
      _unbound -> role
    end
  end

  defp tuples?([first | _]), do: is_tuple(first)
  defp tuples?(_rows), do: false

  @doc """
  The served facts that change the picture (§4.3): `window`, `resolution`,
  `reduced_with` and `complete_until`; `stale`, `capped` and `reduced_by` are left out.

      iex> d = Macaw.Data.Delivery.new!([%{"v" => 1}], served: [stale: true, window: [0, 9]])
      iex> Macaw.Frame.Read.drawn(d)
      %{complete_until: nil, reduced_with: nil, resolution: nil, window: [0, 9]}
  """
  @spec drawn(term()) :: %{atom() => term()}
  def drawn(%Delivery{served: served}) when is_map(served), do: Map.take(served, @drawn)
  def drawn(_delivery), do: Map.new(@drawn, &{&1, nil})

  @doc """
  Whether two terms hold the same data (visualize's `Visualize.Data.Same.same?/2`): every
  `Macaw.Data.Table` in them compared by `Macaw.Data.Table.equal?/2`, by its contents and
  never its chunking, everything else by `==`.

      iex> Macaw.Frame.Read.same?(%{a: [1, 2]}, %{a: [1, 2]})
      true
      iex> Macaw.Frame.Read.same?([1], [2])
      false
  """
  @spec same?(term(), term()) :: boolean()
  def same?(a, b), do: a == b or different_terms_same?(a, b)

  defp different_terms_same?(%Table{} = a, %Table{} = b), do: Table.equal?(a, b)

  defp different_terms_same?(%module{} = a, %module{} = b),
    do: same_map?(Map.from_struct(a), Map.from_struct(b))

  defp different_terms_same?(a, b)
       when is_map(a) and is_map(b) and not is_struct(a) and not is_struct(b),
       do: same_map?(a, b)

  defp different_terms_same?([_ | _] = a, [_ | _] = b), do: same_list?(a, b)

  defp different_terms_same?(a, b)
       when is_tuple(a) and is_tuple(b) and tuple_size(a) == tuple_size(b),
       do: same_list?(Tuple.to_list(a), Tuple.to_list(b))

  defp different_terms_same?(_a, _b), do: false

  defp same_map?(a, b) when map_size(a) != map_size(b), do: false

  defp same_map?(a, b) do
    Enum.all?(a, fn {key, value} ->
      case b do
        %{^key => other} -> same?(value, other)
        _absent -> false
      end
    end)
  end

  defp same_list?([x | xs], [y | ys]), do: same?(x, y) and same_list?(xs, ys)
  defp same_list?(a, b), do: same?(a, b)
end
