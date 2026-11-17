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
