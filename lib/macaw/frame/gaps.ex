defmodule Macaw.Frame.Gaps do
  @moduledoc """
  Gap breaking over packed columns (spec/04 §6), copied from visualize's
  `Visualize.Board.Rows` without the board's state and named for the frame.

  A series is **placed by its window field and broken at every gap longer than the
  source's continuity, or the delivery's resolution if that is larger**. This is a property
  of the `line`, `area` and `percentile_band` kinds, read from the delivery and the slot's
  schema:

  1. **The axis**: the field the layer's `x` reads, when it is the slot's window field. A
     layer whose `x` is not the window field is not gap-broken.
  2. **Order**: rows in window-field order; a delivery whose window column is already
     non-decreasing is used as it is, otherwise a stable sort permutation of the column.
     The delivery is never rewritten.
  3. **Series**: gaps are measured within a series: the layer's `series` field, else the
     slot's declared identity, else the whole delivery.
  4. **The threshold**, per value field: `max(continuity, resolution)`, the field's schema
     `continuity` and the delivery's `served.resolution` (a number as it is, a name as its
     seconds, an unknown name or `nil` as `0`). A field with no `continuity` never breaks.
  5. **The measure**: an instant in seconds, a number as itself (`Macaw.Frame.Layer.Device
     .measure/1`).
  6. **The break** is a mask (`gap`): `true` at a row a gap precedes in its series, where
     its window reading and the previous placed row's differ by more than any of its value
     fields' thresholds. No row is inserted.

  `of/3` is one pass over the window column per series, linear in the rows; the Frame keeps
  its answer per delivery.
  """

  alias Macaw.Data.{Schema, Table}
  alias Macaw.Frame.Layer.{Device, Read}

  defstruct order: nil, gap: nil, window: nil

  @type t :: %__MODULE__{
          order: [non_neg_integer()] | nil,
          gap: tuple() | nil,
          window: String.t() | nil
        }

  @resolutions %{
    "second" => 1,
    "minute" => 60,
    "hour" => 3600,
    "day" => 86_400,
    "week" => 604_800
  }

  @doc """
  A layer's window order and gaps over its table (§6). `values` are the value channels the
  layer reads (`["y"]` for a line). `order` is the rows' indices in window order, `nil` when
  the layer is not placed by a window field (its rows as they are); `gap` a tuple with one
  boolean per row, `true` where a gap precedes it, `nil` where nothing breaks.

      iex> {:ok, schema} = Macaw.Data.Schema.new(%{"t" => %{type: :number, window: true},
      ...>   "v" => %{type: :number, continuity: 5}})
      iex> {:ok, table} = Macaw.Data.Table.from([%{"t" => 12, "v" => 3}, %{"t" => 0, "v" => 1}, %{"t" => 2, "v" => 2}])
      iex> layer = %{"channels" => %{"x" => {:field, "t"}, "y" => {:field, "v"}}, "context" => %{schema: schema}}
      iex> gaps = Macaw.Frame.Gaps.of(layer, table, ["y"])
      iex> {gaps.order, gaps.gap}
      {[1, 2, 0], {true, false, false}}
  """
  @spec of(map(), Table.t(), [String.t()]) :: t()
  def of(layer, %Table{} = table, values) when is_map(layer) and is_list(values) do
    context = Map.get(layer, "context", %{})
    schema = Map.get(context, :schema)
    channels = Map.get(layer, "channels", %{})

    with %Schema{} <- schema,
         {:field, field} <- Map.get(channels, "x"),
         window when window != nil <- Schema.window_field(schema),
         true <- window == field do
      readings = table |> Read.field(field) |> Enum.map(&Device.measure/1)
      order = order(readings)
      resolution = resolution(context |> Map.get(:served, %{}) |> Map.get(:resolution))

      thresholds =
        for channel <- values,
            {:field, f} <- [Map.get(channels, channel)],
            {:ok, c} when is_number(c) <- [Schema.fetch(schema, f, :continuity)],
            do: max(c, resolution)

      gap =
        case thresholds do
          [] -> nil
          _some -> breaks(readings, order, series(layer, table, schema), Enum.min(thresholds))
        end

      %__MODULE__{order: order, gap: gap, window: field}
    else
      _not_placed -> %__MODULE__{}
    end
  end

  def of(_layer, _table, _values), do: %__MODULE__{}

  @doc """
  A delivery's resolution in the window field's units (§6.4): a number as it is, a name as
  its seconds, an unknown name or `nil` as `0`.

      iex> {Macaw.Frame.Gaps.resolution("hour"), Macaw.Frame.Gaps.resolution(15), Macaw.Frame.Gaps.resolution(nil)}
      {3600, 15, 0}
  """
  @spec resolution(term()) :: number()
  def resolution(n) when is_number(n), do: n
  def resolution(name) when is_binary(name), do: Map.get(@resolutions, name, 0)
  def resolution(name) when is_atom(name) and name != nil, do: resolution(Atom.to_string(name))
  def resolution(_other), do: 0

  @doc "Whether a row's gap mask says a gap precedes it."
  @spec gap?(t(), non_neg_integer()) :: boolean()
  def gap?(%__MODULE__{gap: nil}, _i), do: false
  def gap?(%__MODULE__{gap: gap}, i) when i < tuple_size(gap), do: elem(gap, i)
  def gap?(_gaps, _i), do: false

  @doc "The rows' indices in drawing order: the window order, else the delivery's."
  @spec order(t(), non_neg_integer()) :: [non_neg_integer()]
  def order(%__MODULE__{order: nil}, count), do: Enum.to_list(0..(count - 1)//1)
  def order(%__MODULE__{order: order}, _count), do: order

  # The stable window order, `nil` readings last; the identity order when the column is
  # already non-decreasing (one pass).
  defp order(readings) do
    if sorted?(readings) do
      Enum.to_list(0..(length(readings) - 1)//1)
    else
      readings
      |> Enum.with_index()
      |> Enum.sort_by(fn {r, _i} -> if r == nil, do: {1, 0}, else: {0, r} end)
      |> Enum.map(&elem(&1, 1))
    end
  end

  defp sorted?([a | [b | _] = rest]) when is_number(a) and is_number(b),
    do: a <= b and sorted?(rest)

  defp sorted?([_a]), do: true
  defp sorted?([]), do: true
  defp sorted?(_unplaced), do: false

  # Each row's series key: the layer's series field, else the declared identity, else one.
  defp series(layer, table, schema) do
    case layer |> Map.get("channels", %{}) |> Map.get("series") do
      {:field, f} ->
        Read.field(table, f)

      _none ->
        case Schema.identity(schema) do
          [] -> List.duplicate(:all, Table.size(table))
          fields -> fields |> Enum.map(&Read.field(table, &1)) |> Enum.zip_with(& &1)
        end
    end
  end

  defp breaks(readings, order, series, threshold) do
    at = List.to_tuple(readings)
    key = List.to_tuple(series)

    {marks, _last} =
      Enum.reduce(order, {%{}, %{}}, fn i, {marks, last} ->
        reading = elem(at, i)
        s = elem(key, i)

        gap? =
          case Map.fetch(last, s) do
            {:ok, was} when is_number(reading) and is_number(was) -> reading - was > threshold
            _first -> false
          end

        last = if is_number(reading), do: Map.put(last, s, reading), else: last
        {if(gap?, do: Map.put(marks, i, true), else: marks), last}
      end)

    0..(length(readings) - 1)//1 |> Enum.map(&Map.has_key?(marks, &1)) |> List.to_tuple()
  end
end
