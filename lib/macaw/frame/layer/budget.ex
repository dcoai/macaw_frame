defmodule Macaw.Frame.Layer.Budget do
  @moduledoc """
  The budget hint and the slot's reducer (spec/04 §1.10).

  A kind's `budget/2` is the rows it needs at a plot width `w` in whole pixels, by its
  class (`hint/2`):

  | Class | Kinds | Rows at width `w` |
  |---|---|---|
  | `:continuous` | `line`, `area`, `percentile_band`, `violin` | `4 × w`: M4's lossless bound |
  | `:bars` | `rect`, `band`, `rose`, `box` | `ceil(w / 2)`: a bar per two pixels |
  | `:candles` | `candle` | `ceil(w / 3)`: a candle per three pixels, its body and the gap beside it |
  | `:row` | every other kind that reads rows | `w` |
  | `:none` | `tiles` | `nil`: reads no rows |

  A hint is monotone non-decreasing in `w` and at least 1 for every `w ≥ 1`.

  From its layers' hints the Frame answers macaw_component's `budget/3` for each slot
  (`slot/3`): the largest need of the layers reading the slot, or the document's own
  `budget` where it declares one, a layer through a `delaunay` or `voronoi` step asking
  at most **2,000** rows (`triangulation_cap/0`); and the slot's **reducer**: whole when
  any reader passes its rows through a step that needs every row, `"m4"` when any reader
  is a continuous kind, the host's default `"lttb"` otherwise.
  """

  @cap 2000
  @continuous ["line", "area", "percentile_band"]
  @passing ["filter", "sort", "window", "lttb", "m4", "projection"]
  @triangulating ["delaunay", "voronoi"]

  @type class :: :continuous | :bars | :candles | :row | :none

  @doc """
  The rows a kind of `class` needs at width `w` (§1.10).

      iex> alias Macaw.Frame.Layer.Budget
      iex> {Budget.hint(:continuous, 640), Budget.hint(:bars, 641), Budget.hint(:candles, 640), Budget.hint(:row, 640)}
      {2560, 321, 214, 640}
      iex> Budget.hint(:none, 640)
      nil
  """
  @spec hint(class(), term()) :: pos_integer() | nil
  def hint(:none, _w), do: nil
  def hint(class, w) when is_number(w) and w >= 0, do: max(rows(class, ceil(w)), 1)
  def hint(class, _w) when class in [:continuous, :bars, :candles, :row], do: 1

  defp rows(:continuous, w), do: 4 * w
  defp rows(:bars, w), do: div(w + 1, 2)
  defp rows(:candles, w), do: div(w + 2, 3)
  defp rows(:row, w), do: w

  @doc "The rows a layer through a triangulating step asks for at most: 2,000."
  @spec triangulation_cap() :: 2000
  def triangulation_cap, do: @cap

  @doc """
  A slot's budget and reducer from the checked layers reading it (§1.10): `%{budget:
  rows | nil, reducer: :whole | "m4" | "lttb"}` at plot width `w`. Options: `budget:` the
  document's own budget for the slot, which wins over the layers' needs.
  """
  @spec slot([map()], number(), keyword()) :: %{budget: pos_integer() | nil, reducer: term()}
  def slot(layers, w, opts \\ []) when is_list(layers) do
    needs =
      for %{"kind" => kind} = layer <- layers,
          need = need(kind, layer, w),
          need != nil,
          do: need

    budget =
      case Keyword.get(opts, :budget) do
        n when is_integer(n) and n > 0 -> n
        _none -> if needs == [], do: nil, else: Enum.max(needs)
      end

    %{budget: budget, reducer: reducer(layers)}
  end

  defp need(kind, layer, w) do
    case kind.budget(layer, w) do
      nil -> nil
      n -> if triangulates?(layer), do: min(n, @cap), else: n
    end
  end

  @doc "Whether a layer's steps include a triangulating one (`delaunay`, `voronoi`)."
  @spec triangulates?(map()) :: boolean()
  def triangulates?(layer), do: Enum.any?(ops(layer), &(&1 in @triangulating))

  @doc """
  A delivery for a triangulating layer kept to the cap (§1.10): `{table, capped?}`, the
  first 2,000 rows in the slot's order when there are more.
  """
  @spec capped(map(), Macaw.Data.Table.t()) :: {Macaw.Data.Table.t(), boolean()}
  def capped(layer, %Macaw.Data.Table{} = table) do
    if triangulates?(layer) and Macaw.Data.Table.size(table) > @cap,
      do: {Macaw.Data.Table.slice(table, 0, @cap), true},
      else: {table, false}
  end

  defp reducer(layers) do
    cond do
      Enum.any?(layers, fn layer -> Enum.any?(ops(layer), &(&1 not in @passing)) end) -> :whole
      Enum.any?(layers, &(Map.get(&1, "name") in @continuous)) -> "m4"
      true -> "lttb"
    end
  end

  defp ops(layer) do
    case Map.get(layer, "data") do
      %{} = data ->
        (Map.get(data, :steps) || Map.get(data, "steps") || [])
        |> Enum.map(fn step ->
          op = if is_map(step), do: Map.get(step, "op") || Map.get(step, :op)
          if is_atom(op) and op != nil, do: Atom.to_string(op), else: op
        end)

      _slot ->
        []
    end
  end
end
