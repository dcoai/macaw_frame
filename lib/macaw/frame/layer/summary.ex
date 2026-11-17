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
      rows by `x`, every row, unsampled.

  `extremes/4` computes the extremes from a pixel column and a value column with one pass
  over each, never per row through the table.
  """

  defstruct kind: nil, auxiliary: false, series: [], count: 0, extremes: [], reach: []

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
          reach: [non_neg_integer()]
        }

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
