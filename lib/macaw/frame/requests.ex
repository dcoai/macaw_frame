defmodule Macaw.Frame.Requests do
  @moduledoc """
  What a slot asks of its request (spec/05 §3): its order, whether the window reaches it,
  and how its rows may be reduced. The host builds the request (macaw spec/06 §3.5): its
  params from the binding, its window from `window`, its budget from `budget/4` under the
  ceiling; the Frame says only these. Copied from visualize's
  `Visualize.Board.Budget.reducer/2`; its board-wide `feed_reducers/2` and the board's
  window resolution (`Visualize.Board.window/2`) are the host's here.

  - **Order** (`order/3`, §3.1): a slot whose layer's steps begin with a `sort` followed by
    a `take` asks for that order, its field as a role, `[{{:role, field}, direction}]`,
    so a delivery capped at the budget holds the rows the layer shows. A `take` of the
    first rows (`side: :start`) asks the sort's direction, a `take` of the last rows its
    reverse. Two layers on one slot asking different orders answer the first layer's in
    document order; any other slot answers `[]`, the source's own order.
  - **The window** (`windowed?/1`, §3.2) is state, never the Frame's: a slot whose
    source's schema has a `:time` window field carries the surface's `window` in its
    request, any other ignores it. The Frame reads the window only as its deliveries
    carry it (`served.window`).
  - **The reducer** (`reducer/4`, `reducer/5`, §3.3), the most demanding layer deciding:
    `:none` when any layer reads the slot whole, `{"m4", w}` when any layer is continuous
    (`w` the widest such layer's plot width in device pixel columns), else `nil`, the
    host's default (`"lttb"`).

  Each answers every input: settings whose document does not compile, and a slot no layer
  reads, answer `[]`, `false` or `nil`.
  """

  alias Macaw.Data.Schema
  alias Macaw.Frame.{Budget, Document, Slots}
  alias Macaw.Frame.Layer.Budget, as: Hint

  @continuous ["line", "area", "percentile_band"]

  @doc """
  The order a slot asks for (§3.1): `[{{:role, field}, :asc | :desc}]` for a layer whose
  steps begin with a `sort` then a `take`, the first such layer in document order; `[]`
  otherwise. Read from the document alone, at no size.
  """
  @spec order(term(), term(), map()) :: Macaw.Component.order()
  def order(slot, %{"design" => design}, registry)
      when is_binary(slot) and is_map(design) and not is_struct(design) and is_map(registry) do
    case Document.check(design, registry: registry) do
      {:ok, document} ->
        document
        |> Map.get(:layers, [])
        |> Enum.find_value([], fn layer -> leading(layer, slot) end)

      {:error, _faults} ->
        []
    end
  end

  def order(_slot, _settings, _registry), do: []

  defp leading(%{data: %{} = data}, slot) do
    with true <- data_slot(data) == slot,
         [first, second | _] <- Map.get(data, :steps) || [],
         "sort" <- op(first),
         "take" <- op(second),
         field when is_binary(field) <- spelled(option(first, "field")) do
      sort = if option(first, "order") in [:descending, "descending"], do: :desc, else: :asc
      side = option(second, "side")
      head? = side in [:start, "start"]
      [{{:role, field}, if(head?, do: sort, else: reverse(sort))}]
    else
      _other -> nil
    end
  end

  defp leading(_layer, _slot), do: nil

  defp data_slot(data), do: spelled(Map.get(data, :slot))

  defp reverse(:asc), do: :desc
  defp reverse(:desc), do: :asc

  defp op(step) when is_map(step), do: spelled(option(step, "op"))
  defp op(_step), do: nil

  defp option(step, key),
    do: Enum.find_value(step, fn {k, v} -> if spelled(k) == key, do: v end)

  defp spelled(name) when is_atom(name) and name not in [nil, true, false],
    do: Atom.to_string(name)

  defp spelled(name), do: name

  @doc """
  Whether the surface's `window` reaches a slot bound to a source of `schema` (§3.2): its
  window field is a `:time` field. A schema with a `:number` or `:point` window field, or
  none, ignores `window` until the standard window is widened (spec/01 §9).

      iex> schema = Macaw.Data.Schema.new!(%{t: %{type: :time, window: true}})
      iex> {Macaw.Frame.Requests.windowed?(schema), Macaw.Frame.Requests.windowed?(nil)}
      {true, false}
  """
  @spec windowed?(term()) :: boolean()
  def windowed?(%Schema{} = schema) do
    case Schema.window_field(schema) do
      nil ->
        false

      field ->
        match?({:ok, %{type: :time}}, Schema.fetch(schema, field))
    end
  end

  def windowed?(_schema), do: false

  @doc """
  How a slot's rows may be reduced at `size`, in CSS pixels (§3.3): `:none`, `{"m4",
  w}` or `nil`.
  """
  @spec reducer(term(), term(), term(), map()) :: Macaw.Component.reducer()
  def reducer(slot, settings, size, registry), do: reducer(slot, settings, size, 1, registry)

  @doc """
  How a slot's rows may be reduced at `size` in `context` (§3.3, §2.5): as `reducer/4`,
  `w` counted in device pixel columns by `context.ratio`. A number in place of the
  context is the ratio.
  """
  @spec reducer(term(), term(), term(), term(), map()) :: Macaw.Component.reducer()
  def reducer(slot, settings, size, context_or_ratio, registry) when is_binary(slot) do
    with {:ok, compiled} <- Budget.compiled(settings, size, registry),
         [_ | _] = readers <- Budget.readers(compiled, slot, Budget.ratio(context_or_ratio)) do
      checked = Enum.map(readers, &elem(&1, 0))

      cond do
        Hint.slot(checked, 1).reducer == :whole ->
          :none

        Enum.any?(checked, &continuous?/1) ->
          widest =
            for({layer, w} <- readers, continuous?(layer), do: w) |> Enum.max()

          {"m4", widest}

        true ->
          nil
      end
    else
      _other -> nil
    end
  end

  def reducer(_slot, _settings, _size, _context, _registry), do: nil

  defp continuous?(%{"kind" => module}) when is_atom(module) and module != nil,
    do: Atom.to_string(module.name()) in @continuous

  defp continuous?(_layer), do: false

  @doc """
  The slots a layer of the settings' document reads (§3), each once: what a host asks
  `order/2`, `budget/4` and `reducer/4` for.
  """
  @spec slots(term(), map()) :: [String.t()]
  def slots(%{} = settings, registry) do
    case Budget.compiled(settings, {600, 400}, registry) do
      {:ok, compiled} -> compiled.layers |> Enum.flat_map(&Slots.read_by/1) |> Enum.uniq()
      :error -> []
    end
  end

  def slots(_settings, _registry), do: []
end
