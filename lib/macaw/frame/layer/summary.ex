defmodule Macaw.Frame.Layer.Summary do
  @moduledoc """
  A layer's text-summary contribution (spec/04 §1.11): what `summary/3` of a layer kind
  answers, from which the frame's text summary is assembled (spec/11).

    * `kind` - the chart word the layer gives its frame when it is the first data layer,
      or `nil`;
    * `auxiliary` - `true` for a kind that annotates rather than draws data (`rule`,
      `band`, `x_band`, `text`, `tiles`): its rows are not counted and it names no kind;
    * `series` - its series values in order, by declared names where the schema has them;
    * `count` - the rows it drew (placed rows, not the delivery's);
    * `extremes` - per series, the label of what is measured and the rows holding the
      least and the greatest reading, by declared identity where there is one;
    * `reach` - the items keyboard reach visits for this layer, in order: per series, its
      rows by `x`, every row, unsampled;
    * `value` - the channel whose reading the extremes and the keyboard's readouts are of
      (`"y"` for a line, `"median"` for a percentile band), `nil` for a kind that draws no
      number;
    * `where` - the channel, or the channels, whose readings say where a row is (`"x"`
      for a line, `["x0", "y0"]` for a heatmap's cells), `[]` where a row is said by its
      name alone (spec/11 §2.3, §5.1).

  `extremes/4` computes the extremes from a pixel column and a value column with one pass
  over each, never per row through the table.
  """

  defstruct kind: nil,
            auxiliary: false,
            series: [],
            count: 0,
            extremes: [],
            reach: [],
            value: nil,
            where: []

  @type extreme :: %{
          series: term(),
          label: String.t() | nil,
          least: non_neg_integer() | nil,
          greatest: non_neg_integer() | nil
        }

  @type t :: %__MODULE__{
          kind: String.t() | nil,
          auxiliary: boolean(),
          series: [term()],
          count: non_neg_integer(),
          extremes: [extreme()],
          reach: [non_neg_integer()],
          value: String.t() | nil,
          where: String.t() | [String.t()]
        }

  @doc """
  A kind's contribution over its table (§1.11): `word` its chart word (or `nil`), its
  placed rows those whose `required` channels are all placed, its series by declared names,
  its extremes over the `value` channel's field per series, its reach per series by `x`.
  Options: `auxiliary: true` for a kind that annotates; `where:` the channel or channels
  that say where a row is (`"x"` by default, `[]` for a kind with no `value`); `count:
  :elements` to count differently is the kind's own.
  """
  @spec of(
          map(),
          Macaw.Data.Table.t(),
          Macaw.Frame.Coordinates.Model.t(),
          String.t() | nil,
          String.t() | nil,
          [String.t()],
          keyword()
        ) :: t()
  def of(layer, table, model, word, value, required, opts \\ []) do
    alias Macaw.Frame.Layer.Read

    read = Read.pixels(layer, table, model)

    case packed(layer, table, read, value, required) do
      {:ok, placed, extremes} ->
        auxiliary? = Keyword.get(opts, :auxiliary, false)
        series = if placed == [], do: [], else: [nil]

        %__MODULE__{
          kind: if(auxiliary?, do: nil, else: word),
          auxiliary: auxiliary?,
          series: series,
          count: length(placed),
          extremes:
            for(
              s <- series,
              do: Map.merge(%{series: s, label: measure_label(layer, value)}, extremes)
            ),
          reach: if(auxiliary?, do: [], else: placed),
          value: value,
          where: Keyword.get(opts, :where, if(value, do: "x", else: []))
        }

      :unpacked ->
        listed(layer, table, read, word, value, required, opts)
    end
  end

  # The packed path (macaw_frame#62): a layer of one series whose required channels are
  # all placed, from pixel binaries, with `x` already in order, and whose value is a
  # `:number` column read from its buffers. One pass over the pixel binaries checks both,
  # one over the value buffer finds its extremes, and the reach is the rows in order, so
  # no term is built a row but the reach's index.
  defp packed(layer, table, read, value, required) do
    alias Macaw.Frame.Layer.Read

    channels = Map.get(layer, "channels", %{})

    with false <- Read.has?(read, "series"),
         pixels when pixels != [] <- Enum.map(required, &Read.binary(read, &1)),
         true <- Enum.all?(pixels, &is_binary/1),
         xs = if("x" in required, do: Read.binary(read, "x")),
         true <- all_placed?(pixels, xs, read.count),
         {:ok, extremes} <- value_extremes(Map.get(channels, value), table) do
      {:ok, :lists.seq(0, read.count - 1), extremes}
    else
      _other -> :unpacked
    end
  end

  # Whether every row of every binary is placed and `xs` (when given) is non-decreasing,
  # each binary walked alone with its match context reused, so no row allocates but the
  # float it compares.
  defp all_placed?(pixels, xs, count) do
    Enum.all?(pixels, &(byte_size(&1) == count * 8 and every_float?(&1))) and
      (xs == nil or ascending?(xs, nil))
  end

  # A binary holding no NaN's bytes anywhere is placed everywhere, which one search
  # answers; one that does is walked a slot at a time.
  defp every_float?(pixels) when rem(byte_size(pixels), 8) == 0 do
    case :binary.match(pixels, <<0, 0, 0, 0, 0, 0, 0xF8, 0x7F>>) do
      :nomatch -> true
      _found -> slots_placed?(pixels)
    end
  end

  defp every_float?(_partial), do: false

  defp slots_placed?(<<0, 0, 0, 0, 0, 0, 0xF8, 0x7F, _rest::binary>>), do: false
  defp slots_placed?(<<_slot::binary-size(8), rest::binary>>), do: slots_placed?(rest)
  defp slots_placed?(_rest), do: true

  defp ascending?(<<x::float-little-64, rest::binary>>, was) when was == nil or x >= was,
    do: ascending?(rest, x)

  defp ascending?(<<>>, _was), do: true
  defp ascending?(_rest, _was), do: false

  defp value_extremes({:field, f}, table) do
    with name when name != nil <- Macaw.Frame.Layer.Read.name(table, f),
         :number <- Macaw.Frame.Columns.type(table, name),
         pieces when is_list(pieces) <- Macaw.Frame.Columns.numbers(table, name),
         true <- Macaw.Frame.Columns.count_valid(table, name) == Macaw.Data.Table.size(table) do
      {lo, hi, _at} =
        Enum.reduce(pieces, {nil, nil, 0}, fn {{form, data, _validity}, offset, count},
                                              {lo, hi, at} ->
          {lo, hi} = slot_extremes(form, binary_part(data, offset * 8, count * 8), at, lo, hi)
          {lo, hi, at + count}
        end)

      {:ok, %{least: lo && elem(lo, 1), greatest: hi && elem(hi, 1)}}
    else
      _other -> :unpacked
    end
  end

  defp value_extremes(_reading, _table), do: {:ok, %{least: nil, greatest: nil}}

  # The first least and the first greatest, `{value, index}` each, one step a slot, the
  # buffer first so its match context is reused.
  defp slot_extremes(_form, <<>>, _i, lo, hi), do: {lo, hi}

  defp slot_extremes(:int64, data, i, nil, nil) do
    <<v::signed-little-64, rest::binary>> = data
    ints(rest, i + 1, v, i, v, i)
  end

  defp slot_extremes(:float64, data, i, nil, nil) do
    <<v::float-little-64, rest::binary>> = data
    floats(rest, i + 1, v, i, v, i)
  end

  defp slot_extremes(:int64, data, i, {lo, li}, {hi, hi_i}), do: ints(data, i, lo, li, hi, hi_i)

  defp slot_extremes(:float64, data, i, {lo, li}, {hi, hi_i}),
    do: floats(data, i, lo, li, hi, hi_i)

  defp ints(<<v::signed-little-64, rest::binary>>, i, lo, li, hi, hi_i) do
    cond do
      v < lo -> ints(rest, i + 1, v, i, hi, hi_i)
      v > hi -> ints(rest, i + 1, lo, li, v, i)
      true -> ints(rest, i + 1, lo, li, hi, hi_i)
    end
  end

  defp ints(_rest, _i, lo, li, hi, hi_i), do: {{lo, li}, {hi, hi_i}}

  defp floats(<<v::float-little-64, rest::binary>>, i, lo, li, hi, hi_i) do
    cond do
      v < lo -> floats(rest, i + 1, v, i, hi, hi_i)
      v > hi -> floats(rest, i + 1, lo, li, v, i)
      true -> floats(rest, i + 1, lo, li, hi, hi_i)
    end
  end

  defp floats(_rest, _i, lo, li, hi, hi_i), do: {{lo, li}, {hi, hi_i}}

  defp listed(layer, table, read, word, value, required, opts) do
    alias Macaw.Frame.Layer.Read
    placed = Read.zip(read, required, required) |> Enum.map(&elem(&1, 0))

    series_column =
      if Read.has?(read, "series"),
        do: Read.get(read, "series"),
        else: List.duplicate(nil, read.count)

    kept = MapSet.new(placed)
    at = List.to_tuple(series_column)
    series = placed |> Enum.map(&elem(at, &1)) |> Enum.uniq()

    values =
      case layer |> Map.get("channels", %{}) |> Map.get(value) do
        {:field, f} ->
          table
          |> Read.field(f)
          |> Enum.with_index()
          |> Enum.map(fn {v, i} -> if MapSet.member?(kept, i) and is_number(v), do: v end)

        _none ->
          List.duplicate(nil, read.count)
      end

    label = measure_label(layer, value)
    xs = List.to_tuple(Read.get(read, "x"))
    by_series = Enum.group_by(placed, &elem(at, &1))

    reach =
      Enum.flat_map(series, fn s ->
        by_series
        |> Map.get(s, [])
        |> Enum.sort_by(fn i -> if i < tuple_size(xs), do: elem(xs, i) || 0, else: 0 end)
      end)

    %__MODULE__{
      kind: if(Keyword.get(opts, :auxiliary, false), do: nil, else: word),
      auxiliary: Keyword.get(opts, :auxiliary, false),
      series: Enum.map(series, &declared(&1, layer)) |> Enum.reject(&is_nil/1),
      count: length(placed),
      extremes: extremes(values, series_column, series, label),
      reach: if(Keyword.get(opts, :auxiliary, false), do: [], else: reach),
      value: value,
      where: Keyword.get(opts, :where, if(value, do: "x", else: []))
    }
  end

  defp measure_label(layer, value) do
    case layer |> Map.get("channels", %{}) |> Map.get(value) do
      {:field, f} ->
        with %Macaw.Data.Schema{} = schema <- layer |> Map.get("context", %{}) |> Map.get(:schema),
             {:ok, label} <- Macaw.Data.Schema.fetch(schema, f, :label) do
          label
        else
          _none -> f
        end

      _none ->
        nil
    end
  end

  defp declared(nil, _layer), do: nil

  defp declared(value, layer) do
    with {:field, f} <- layer |> Map.get("channels", %{}) |> Map.get("series"),
         %Macaw.Data.Schema{} = schema <- layer |> Map.get("context", %{}) |> Map.get(:schema),
         {:ok, name} <- Macaw.Layers.Names.fetch(Macaw.Data.Schema.value_names(schema, f), value) do
      name
    else
      _none -> value
    end
  end

  @doc """
  The frame's kind word decided across its layers' contributions and its model (§1.11): a
  geographic frame is a map; any needle makes a gauge; a layout names its layout;
  otherwise the first non-auxiliary layer's word.

      iex> alias Macaw.Frame.Layer.Summary
      iex> Summary.word([%Summary{auxiliary: true}, %Summary{kind: "line chart"}], :cartesian, [])
      "line chart"
      iex> Summary.word([%Summary{kind: "line chart"}], :cartesian, ["needle"])
      "gauge"
  """
  @spec word([t()], atom(), [String.t()]) :: String.t() | nil
  def word(summaries, model, kinds) when is_list(summaries) do
    cond do
      model == :geographic -> "map"
      "needle" in kinds -> "gauge"
      true -> Enum.find_value(summaries, fn s -> if not s.auxiliary, do: s.kind end)
    end
  end

  @doc """
  The extremes of a value column per series (§1.11): for each series value in `series`
  (in order), the indices of the rows holding its least and greatest reading among
  `values`, a number per row or `nil`, and `label` the measure's label. One pass over the
  columns.

      iex> Macaw.Frame.Layer.Summary.extremes([3, 1, 4, 2], [nil, nil, nil, nil], [nil], "v")
      [%{series: nil, label: "v", least: 1, greatest: 2}]
  """
  @spec extremes([number() | nil], list(), list(), String.t() | nil) :: [extreme()]
  def extremes(values, series_column, series, label) when is_list(values) do
    found =
      values
      |> Enum.zip(series_column)
      |> Enum.with_index()
      |> Enum.reduce(%{}, fn
        {{v, s}, i}, acc when is_number(v) ->
          Map.update(acc, s, {{v, i}, {v, i}}, fn {{lo, li}, {hi, hi_i}} ->
            {if(v < lo, do: {v, i}, else: {lo, li}), if(v > hi, do: {v, i}, else: {hi, hi_i})}
          end)

        _unplaced, acc ->
          acc
      end)

    for s <- series do
      case Map.fetch(found, s) do
        {:ok, {{_lo, li}, {_hi, hi}}} -> %{series: s, label: label, least: li, greatest: hi}
        :error -> %{series: s, label: label, least: nil, greatest: nil}
      end
    end
  end
end
