defmodule Macaw.Frame.Summary.Points do
  @moduledoc """
  A realized Frame's keyboard points indexed, none built (spec/11 §5.1–§5.4), copied from
  visualize's `Visualize.Chart.Summary.Points`.

  The points are, per series in the summary's order, the rows of the data layers that
  draw a value (the rows of one series reading or stacked key, or a layer's rows when it
  has neither) in data order, a layer that draws no number read by identity
  (`Macaw.Frame.Summary.Identities`); layers whose series share a name are one series.
  **Nothing is sampled.**

  `index/2` reads each layer's value and series columns once, through
  `Macaw.Frame.Columns`, and keeps them indexed with the pixels the drawing placed
  (`Macaw.Frame.Placements`): a series is its runs, each a layer's ordinals. `build/2`
  makes one point at a time, its value and position read by index and its place read for
  its row alone, so a point of a 50,000-row series costs what one point costs.
  `Macaw.Frame.Reach` answers the keyboard from it.
  """

  alias Macaw.Frame.{Columns, Events, Placements, Summary, Value}
  alias Macaw.Frame.Coordinates.Model
  alias Macaw.Frame.Layer.Read
  alias Macaw.Frame.Summary.{Identities, Layers}

  defstruct series: {}, layers: {}

  @typedoc """
  A Frame's points indexed: `series` a tuple of each series' `%{name, count, grid?, runs,
  grid}`, its runs `{offset, layer, ordinals, count}` in drawing order; `layers` a tuple of
  what each layer holds for its points.
  """
  @type t :: %__MODULE__{series: tuple(), layers: tuple()}

  @doc """
  The points of a realized Frame indexed, none built; `placements` the same
  realization's (`Macaw.Frame.Placements.new/1`), or `nil` to place what it reads.
  """
  @spec index(term(), Placements.t() | nil) :: t()
  def index(%Value{} = value, placements) do
    entries = value |> Layers.entries() |> Enum.filter(& &1.data?)
    formatters = Layers.formatters(entries, Layers.opts(value))
    compiled = value.compiled

    {runs, held} =
      entries
      |> Enum.with_index()
      |> Enum.flat_map_reduce([], fn {entry, id}, held ->
        key = key(compiled, entry)
        pixels = pixels(entry, placements)

        {runs, layer} =
          if entry.readings > 0,
            do: valued(entry, id, pixels, key, formatters),
            else: Identities.runs(entry, id, pixels, key)

        {runs, [layer | held]}
      end)

    layers = held |> Enum.reverse() |> List.to_tuple()
    grouped = Enum.group_by(runs, &elem(&1, 0), &elem(&1, 1))

    series =
      runs
      |> Enum.map(&elem(&1, 0))
      |> Enum.uniq()
      |> Enum.map(fn name ->
        parts = Map.fetch!(grouped, name)

        {offsets, count} =
          Enum.map_reduce(parts, 0, fn {id, ordinals, n}, at ->
            {{at, id, ordinals, n}, at + n}
          end)

        grid? = parts != [] and Enum.all?(parts, fn {id, _o, _n} -> elem(layers, id).grid? end)
        one = %{name: name, count: count, grid?: grid?, runs: offsets, grid: nil}
        if grid?, do: %{one | grid: grid(one, layers)}, else: one
      end)

    %__MODULE__{series: List.to_tuple(series), layers: layers}
  end

  def index(_value, _placements), do: %__MODULE__{}

  # -- a layer that draws a value ---------------------------------------------------------

  # Its rows whose value is a number, by series name in order of first appearance: one run
  # a name, `{name, {layer, ordinals, count}}`, and what the layer holds.
  defp valued(entry, id, pixels, key, formatters) do
    readings = Layers.column(entry, entry.value.field)
    label = entry.value.label

    groups =
      case entry.series do
        nil ->
          one(readings, label)

        f ->
          names = Layers.names(entry, f)
          named(readings, Layers.column(entry, f), names, label)
      end

    layer = %{
      kind: :value,
      entry: entry,
      readings: List.to_tuple(readings),
      at: at(entry, pixels, :value),
      key: key,
      grid?: false,
      formatters: formatters,
      format: Map.get(formatters, {entry.frame, entry.value.scale}, &Layers.plain/1)
    }

    {for({name, ordinals, n} <- groups, do: {name, {id, ordinals, n}}), layer}
  end

  # A layer of one series: every row whose value is a number. A layer whose every row
  # reads one holds no ordinals: its ordinals are its indices.
  defp one(readings, label) do
    case numbers(readings, 0, 0) do
      {0, _size} -> []
      {n, n} -> [{label, {:all, n}, n}]
      {n, _size} -> [{label, readings |> ordinals(0, []) |> List.to_tuple(), n}]
    end
  end

  # How many readings are numbers, and how many there are: one pass, nothing built.
  defp numbers([v | rest], n, size) when is_number(v), do: numbers(rest, n + 1, size + 1)
  defp numbers([_v | rest], n, size), do: numbers(rest, n, size + 1)
  defp numbers([], n, size), do: {n, size}

  defp ordinals([v | rest], i, acc) when is_number(v), do: ordinals(rest, i + 1, [i | acc])
  defp ordinals([_v | rest], i, acc), do: ordinals(rest, i + 1, acc)
  defp ordinals([], _i, acc), do: :lists.reverse(acc)

  # Each row whose value is a number by its series' name (its declared name), else the
  # value's label: `[{name, ordinals, count}]` in order of first appearance.
  defp named(readings, series, names, label) do
    {by, order} =
      readings
      |> Enum.zip(series)
      |> Enum.with_index()
      |> Enum.reduce({%{}, []}, fn
        {{v, s}, i}, {by, order} when is_number(v) ->
          name = if s == nil, do: label, else: Layers.named(names, s)

          case by do
            %{^name => {ordinals, n}} -> {%{by | name => {[i | ordinals], n + 1}}, order}
            _new -> {Map.put(by, name, {[i], 1}), [name | order]}
          end

        _none, acc ->
          acc
      end)

    for name <- :lists.reverse(order) do
      {ordinals, n} = Map.fetch!(by, name)
      {name, ordinals |> :lists.reverse() |> List.to_tuple(), n}
    end
  end

  # -- positions (§5.1) ---------------------------------------------------------------------

  # The pixels the drawing placed a layer's rows at: its placement, read rather than placed
  # again; `nil` for a layer that places nothing for the keyboard (a model that bends or
  # projects, a facet's panels).
  defp pixels(
         %{outer: %Model{name: :cartesian}, model: %Model{name: :cartesian}} = entry,
         placements
       ) do
    case Placements.fetch(placements, entry) do
      %Read{} = read -> read
      nil -> Read.pixels(entry.layer, entry.table, entry.model)
    end
  end

  defp pixels(_entry, _placements), do: nil

  @doc false
  # A row's position by its ordinal, its pixels held by index: the center of what it
  # draws, `x` else the middle of `x0` and `x1`, and `y` else `y1` for a value (a bar's
  # top) or the middle of `y0` and `y1` for an identity, moved by the frame's box and
  # margin. `nil` where nothing is placed.
  @spec at(map(), Read.t() | nil, :value | :identity) :: (non_neg_integer() ->
                                                            {number(), number()} | nil)
  def at(_entry, nil, _kind), do: fn _ordinal -> nil end

  def at(%{outer: outer}, %Read{columns: columns}, kind) do
    held = fn name -> columns |> Map.get(name) |> tupled() end

    {x, x0, x1, y, y0, y1} =
      {held.("x"), held.("x0"), held.("x1"), held.("y"), held.("y0"), held.("y1")}

    [bx, by | _] = outer.box
    left = bx + outer.margin.left
    top = by + outer.margin.top

    fn ordinal ->
      cy =
        case kind do
          :value -> center(read(y, ordinal), read(y1, ordinal), read(y1, ordinal))
          :identity -> center(read(y, ordinal), read(y0, ordinal), read(y1, ordinal))
        end

      with cx when is_number(cx) <- center(read(x, ordinal), read(x0, ordinal), read(x1, ordinal)),
           true <- is_number(cy) do
        {left + cx, top + cy}
      else
        _none -> nil
      end
    end
  end

  defp tupled(nil), do: nil
  defp tupled(pixels) when is_binary(pixels), do: pixels
  defp tupled(values), do: List.to_tuple(values)

  defp read(nil, _ordinal), do: nil
  defp read(pixels, ordinal) when is_binary(pixels), do: Read.slot(pixels, ordinal)
  defp read(values, ordinal) when ordinal < tuple_size(values), do: elem(values, ordinal)
  defp read(_values, _ordinal), do: nil

  defp center(v, _v0, _v1) when is_number(v), do: v
  defp center(_v, v0, v1) when is_number(v0) and is_number(v1), do: (v0 + v1) / 2
  defp center(_v, _v0, _v1), do: nil

  # -- keys (§5.3) ----------------------------------------------------------------------

  # The key of a point of a layer that declares an event: the event, the layer's position
  # and the item's key in the drawing (`<frame>.<layer>.<row>`, as `Events.write/3`
  # writes it), which the reach finds the element by and never sends as an ordinal.
  defp key(compiled, entry) do
    with %{layers: layers} <- compiled,
         %{} = layer <- Enum.find(layers, &(&1.index == entry.index)),
         name when is_binary(name) <- Events.event(compiled, layer) do
      context =
        case entry.layer |> Map.get("tooltip") do
          %{} = tooltip -> Map.get(tooltip, "context_event") || Map.get(tooltip, :context_event)
          _none -> nil
        end

      %{event: name, context: context, frame: entry.frame, layer: entry.index}
    else
      _none -> nil
    end
  end

  # -- grids (§5.3) ---------------------------------------------------------------------

  # A grid's points with their column and row: each position's place among the distinct x
  # and the distinct y of the series, left to right and top to bottom; `nil` for a point
  # with no position. `%{cells, at, columns, rows}`.
  defp grid(%{runs: runs}, layers) do
    positions =
      Enum.flat_map(runs, fn {_offset, id, ordinals, n} ->
        at = elem(layers, id).at
        for k <- 0..(n - 1)//1, do: at.(ordinal(ordinals, k))
      end)

    index = fn values ->
      values |> Enum.uniq() |> Enum.sort() |> Enum.with_index() |> Map.new()
    end

    placed = Enum.reject(positions, &is_nil/1)
    columns = index.(Enum.map(placed, &elem(&1, 0)))
    rows = index.(Enum.map(placed, &elem(&1, 1)))

    cells =
      Enum.map(positions, fn
        nil -> nil
        {x, y} -> {Map.fetch!(columns, x), Map.fetch!(rows, y)}
      end)

    at =
      for {cell, i} <- Enum.with_index(cells), cell != nil, reduce: %{} do
        at -> Map.put_new(at, cell, i)
      end

    %{cells: List.to_tuple(cells), at: at, columns: map_size(columns), rows: map_size(rows)}
  end

  # -- reading the index ----------------------------------------------------------------

  @doc false
  # The ordinal at place `k` of a run's ordinals.
  @spec ordinal({:all, non_neg_integer()} | tuple(), non_neg_integer()) :: non_neg_integer()
  def ordinal({:all, _n}, k), do: k
  def ordinal(ordinals, k), do: elem(ordinals, k)

  @doc false
  # The layer and the ordinal of the point at `{series, index}`: `{layer, ordinal}`, or
  # `nil` where there is none.
  @spec ref(t(), {integer(), integer()}) :: {non_neg_integer(), non_neg_integer()} | nil
  def ref(%__MODULE__{series: series}, {s, i})
      when is_integer(s) and is_integer(i) and s >= 0 and i >= 0 do
    if s < tuple_size(series) do
      %{runs: runs, count: n} = elem(series, s)
      if i < n, do: ref_at(runs, i)
    end
  end

  def ref(_points, _at), do: nil

  defp ref_at([{offset, id, ordinals, n} | rest], i) do
    if i < offset + n, do: {id, ordinal(ordinals, i - offset)}, else: ref_at(rest, i)
  end

  defp ref_at([], _i), do: nil

  @doc """
  The point at `{series, index}`, built alone: `%{series, index, text, x, y, row, layer,
  key, cell}`, or `nil` where there is none.
  """
  @spec build(t(), {integer(), integer()}) :: map() | nil
  def build(%__MODULE__{series: series, layers: layers} = points, {s, i} = at) do
    case ref(points, at) do
      nil ->
        nil

      {id, ordinal} ->
        %{name: name, count: n} = one = elem(series, s)
        layer = elem(layers, id)
        {x, y} = layer.at.(ordinal) || {nil, nil}

        %{
          series: s,
          index: i,
          text: "#{name}, #{i + 1} of #{n}: #{said(layer, ordinal)}",
          x: x,
          y: y,
          row: row(layer, ordinal),
          layer: layer.entry.index,
          key: layer.key && Map.put(layer.key, :item, item(layer, ordinal)),
          cell: cell(one, i)
        }
    end
  end

  def build(_points, _at), do: nil

  defp item(%{entry: entry}, ordinal), do: "#{entry.frame}.#{entry.index}.#{ordinal}"

  defp row(%{entry: entry}, ordinal) do
    case Columns.rows_at(entry.table, [ordinal]) do
      [row] -> row
      _none -> %{}
    end
  end

  defp cell(%{grid: nil}, _i), do: nil
  defp cell(%{grid: %{cells: cells}}, i), do: elem(cells, i)

  # What a point's readout says after its count (§5.1, §5.2): where it is and its value,
  # or its identity and its tooltip's text.
  defp said(%{kind: :identity} = layer, ordinal), do: Identities.said(layer, ordinal)

  defp said(%{kind: :value, entry: entry} = layer, ordinal) do
    reading = elem(layer.readings, ordinal)
    value = "#{entry.value.label} #{layer.format.(reading)}"

    case Summary.place(entry, ordinal, layer.formatters) do
      nil -> value
      place -> "#{place}, #{value}"
    end
  end

  @doc false
  # Each point's position of a series, in index order: what a click's nearest point is
  # found among.
  @spec positions(t(), non_neg_integer()) :: [{number(), number()} | nil]
  def positions(%__MODULE__{series: series, layers: layers}, s) do
    %{runs: runs} = elem(series, s)

    Enum.flat_map(runs, fn {_offset, id, ordinals, n} ->
      at = elem(layers, id).at
      for k <- 0..(n - 1)//1, do: at.(ordinal(ordinals, k))
    end)
  end

  @doc false
  # A point's position reading, what names its row across realizations: its first where
  # field read for its row alone, or `{:row, identity}` for a point read by identity.
  @spec reading(t(), {non_neg_integer(), non_neg_integer()}) :: term()
  def reading(%__MODULE__{layers: layers} = points, at) do
    case ref(points, at) do
      nil ->
        nil

      {id, ordinal} ->
        case elem(layers, id) do
          %{kind: :identity} = layer ->
            {:row, Identities.identity(layer, ordinal)}

          %{entry: %{where: [%{field: f} | _], table: table}} ->
            case Columns.read(table, f, window: {ordinal, 1}) do
              [reading] -> {:reading, reading}
              _none -> {:reading, nil}
            end

          _none ->
            {:reading, nil}
        end
    end
  end

  @doc false
  # The `{series, index}` of the point whose drawn item is `item` (`<frame>.<layer>.<row>`),
  # among keyed layers; `nil` where none is.
  @spec keyed(t(), String.t()) :: {non_neg_integer(), non_neg_integer()} | nil
  def keyed(%__MODULE__{series: series, layers: layers}, item) when is_binary(item) do
    with [frame, layer, row] <- String.split(item, "."),
         {layer, ""} <- Integer.parse(layer),
         {row, ""} <- Integer.parse(row) do
      series
      |> Tuple.to_list()
      |> Enum.with_index()
      |> Enum.find_value(fn {%{runs: runs}, s} ->
        Enum.find_value(runs, fn {offset, id, ordinals, n} ->
          held = elem(layers, id)

          if held.key != nil and held.entry.index == layer and held.entry.frame == frame do
            case located(ordinals, row, 0, n) do
              nil -> nil
              k -> {s, offset + k}
            end
          end
        end)
      end)
    else
      _none -> nil
    end
  end

  def keyed(_points, _item), do: nil

  # The place of `ordinal` among a run's ascending ordinals, by halving; `nil` if absent.
  defp located({:all, n}, ordinal, _lo, _hi), do: if(ordinal < n, do: ordinal)
  defp located(_ordinals, _ordinal, lo, hi) when lo >= hi, do: nil

  defp located(ordinals, ordinal, lo, hi) do
    mid = div(lo + hi, 2)

    case elem(ordinals, mid) do
      ^ordinal -> mid
      at when at < ordinal -> located(ordinals, ordinal, mid + 1, hi)
      _at -> located(ordinals, ordinal, lo, mid)
    end
  end
end
