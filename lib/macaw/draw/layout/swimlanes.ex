defmodule Macaw.Draw.Layout.Swimlanes do
  @moduledoc """
  Swimlanes (spec/08 §13): a layered graph (`Macaw.Draw.Layout.Layered`) banded into lanes,
  an activity diagram or a process map whose nodes each belong to one lane.

      iex> alias Macaw.Draw.Layout.{Graph, Swimlanes}
      iex> {:ok, graph} = Graph.new(["a"], ["b"], nil, nil, 1)
      iex> {:ok, lanes} = Swimlanes.new()
      iex> {:ok, result} =
      ...>   Swimlanes.generate(lanes, graph, [{40, 20}, {40, 20}],
      ...>     [%{id: "ops", label: {30, 10}}, %{id: "dev", label: {30, 10}}], lane_of: ["ops", "dev"])
      iex> Enum.map(result.lanes, & &1.id)
      ["ops", "dev"]

  The algorithm (§13.2, spec/08 decision 10):

  1. **Ranks** along the flow axis are the layered layout's over the whole graph, so a
     flow's order is the graph's whatever lanes its steps are in.
  2. **Order within a rank is grouped by lane**: each rank's nodes are ordered first by
     their lane, then by crossing reduction within one lane's group. A dummy of an edge from
     lane `a` to lane `b` is `a`'s up to the middle of the edge's span and `b`'s after it, so
     a cross-lane edge changes lanes once.
  3. **Across the flow**, each lane's nodes are placed by Brandes–Köpf over that lane alone,
     offset into the lane's band; a band is `max(lane_min, extent + 2 · lane_pad)` thick,
     the lanes stacked in order `lane_sep` apart, and the flow starts after `header`.
  4. **Routing** is the layered layout's, `:orthogonal` by default, so a route crosses a
     lane boundary perpendicularly.

  Options (§13.1): every option of `Layered` with `direction` one of `directions/0`
  (`:lr`, lanes stacked top to bottom and flow left to right, the default; or `:tb`) and
  `routing` defaulting to `:orthogonal`, plus `lane_sep` (`0`), `lane_pad` (`16`),
  `lane_min` (`60`) and `header` (`30`), each a non-negative number.
  """

  alias Macaw.Draw.Layout
  alias Macaw.Draw.Layout.{Graph, Layered}
  alias Macaw.Draw.Layout.Layered.Build
  alias Macaw.Draw.Layout.Swimlanes.Result

  @directions [:lr, :tb]

  defstruct direction: :lr,
            rank_sep: 50,
            node_sep: 20,
            edge_sep: 10,
            ranker: :network_simplex,
            crossing_passes: 24,
            align: :balanced,
            rank_align: :center,
            routing: :orthogonal,
            margin: 0,
            simplex_pivots: nil,
            lane_sep: 0,
            lane_pad: 16,
            lane_min: 60,
            header: 30

  @type t :: %__MODULE__{
          direction: :lr | :tb,
          rank_sep: number(),
          node_sep: number(),
          edge_sep: number(),
          ranker: :network_simplex | :longest_path,
          crossing_passes: pos_integer(),
          align: :balanced | :ul | :ur | :dl | :dr,
          rank_align: :center | :start | :end,
          routing: :orthogonal | :spline | :polyline,
          margin: number(),
          simplex_pivots: pos_integer() | nil,
          lane_sep: number(),
          lane_pad: number(),
          lane_min: number(),
          header: number()
        }

  @doc "The swimlanes' directions: `[:lr, :tb]`."
  @spec directions() :: [atom()]
  def directions, do: @directions

  @doc "`new/1` with every option at its default."
  @spec new() :: {:ok, t()}
  def new, do: new([])

  @doc "The layout of `opts` (§13.1): `{:ok, swimlanes}` or `{:error, faults}`."
  @spec new(keyword() | map()) :: {:ok, t()} | Layout.error()
  def new(opts) do
    schema =
      Layered.schema(@directions, :lr, :orthogonal) ++
        [
          {:lane_sep, 0, :non_negative_number},
          {:lane_pad, 16, :non_negative_number},
          {:lane_min, 60, :non_negative_number},
          {:header, 30, :non_negative_number}
        ]

    with {:ok, values} <- Layout.check(opts, schema), do: {:ok, struct(__MODULE__, values)}
  end

  @doc """
  The swimlane drawing of `graph` (§13.1): `sizes` as `Layered.generate/4`'s, `lanes` the
  ordered `%{id, label: {w, h}}`, and `opts` `Layered`'s `labels:` and `min_lengths:` with
  `lane_of:`, the lane id of each node in node order (required).

  A node of no listed lane is `{[:lane_of, i], {:unknown_lane, id}}`, a lane that is no
  `%{id, label}` `{[:lanes, i], {:type, :lane}}`, a lane id given twice
  `{[:lanes, i], {:duplicate, id}}`; the sizes and edge options fault as the layered
  layout's.
  """
  @spec generate(t(), Graph.t(), [{number(), number()}], [map()], keyword() | map()) ::
          {:ok, Result.t()} | Layout.error()
  def generate(%__MODULE__{} = swimlanes, %Graph{} = graph, sizes, lanes, opts)
      when is_list(sizes) and is_list(lanes) and (is_list(opts) or is_map(opts)) do
    {lanes, lane_faults} = check_lanes(lanes)
    index = lanes |> Enum.with_index() |> Map.new(fn {lane, i} -> {lane.id, i} end)
    n = length(graph.ids)
    extra = [{:lane_of, nil, {:check, &lane_of(&1, n, index)}}]

    case {Layered.input(graph, sizes, opts, extra), lane_faults} do
      {{:ok, %{lane_of: nil}}, faults} ->
        {:error, Macaw.Layers.Fault.sort([{[:lane_of], :required} | faults])}

      {{:ok, input}, []} ->
        drawing =
          Build.run(
            Map.from_struct(swimlanes),
            graph,
            input.sizes,
            input.labels,
            input.min_lengths,
            %{lanes: lanes, lane_of: input.lane_of}
          )

        {:ok, struct(Result, drawing)}

      {{:ok, _input}, faults} ->
        {:error, Macaw.Layers.Fault.sort(faults)}

      {{:error, faults}, more} ->
        {:error, Macaw.Layers.Fault.sort(faults ++ more)}
    end
  end

  def generate(swimlanes, graph, sizes, lanes, opts),
    do:
      Layout.types([
        {swimlanes, {:layout, __MODULE__}},
        {graph, :graph},
        {sizes, :list},
        {lanes, :list},
        {opts, :options}
      ])

  defp check_lanes(lanes) do
    {kept, faults, _seen} =
      lanes
      |> Enum.with_index()
      |> Enum.reduce({[], [], MapSet.new()}, fn {lane, i}, {kept, faults, seen} ->
        case lane do
          %{id: id} = lane ->
            label = Map.get(lane, :label)

            cond do
              MapSet.member?(seen, id) ->
                {kept, [{[:lanes, i], {:duplicate, id}} | faults], seen}

              not (is_nil(label) or box?(label)) ->
                {kept, [{[:lanes, i, :label], {:type, :size}} | faults], MapSet.put(seen, id)}

              true ->
                {[%{id: id, label: box(label)} | kept], faults, MapSet.put(seen, id)}
            end

          _other ->
            {kept, [{[:lanes, i], {:type, :lane}} | faults], seen}
        end
      end)

    {Enum.reverse(kept), Enum.reverse(faults)}
  end

  defp box?({w, h}), do: is_number(w) and is_number(h) and w >= 0 and h >= 0
  defp box?([w, h]), do: box?({w, h})
  defp box?(_other), do: false

  defp box([w, h]), do: {w, h}
  defp box(box), do: box

  # The lane index of each node: `{:ok, indices}` or the faults at their nodes.
  defp lane_of(ids, n, index) when is_list(ids) do
    cond do
      length(ids) != n ->
        {:error, {:length, n}}

      true ->
        {indices, faults} =
          ids
          |> Enum.with_index()
          |> Enum.reduce({[], []}, fn {id, i}, {indices, faults} ->
            case Map.fetch(index, id) do
              {:ok, li} -> {[li | indices], faults}
              :error -> {indices, [{[i], {:unknown_lane, id}} | faults]}
            end
          end)

        if faults == [], do: {:ok, Enum.reverse(indices)}, else: {:error, Enum.reverse(faults)}
    end
  end

  defp lane_of(_ids, _n, _index), do: {:error, {:type, :list}}

  @doc """
  The columns of a swimlane drawing (§13.3): `:nodes` and `:edges` as `Layered.columns/2`'s,
  and `:lanes`, one row per lane in order: `"row"` (`nil`), `"id"`, `"x0"`, `"y0"`, `"x1"`,
  `"y1"` (the band), `"label_x"`, `"label_y"` (its label's center in the header).
  """
  @spec columns(Result.t(), atom() | String.t()) :: %{String.t() => [term()]} | Layout.error()
  def columns(%Result{} = result, output) when is_atom(output) or is_binary(output) do
    case Layout.spell(output, [:lanes, :nodes, :edges]) do
      {:ok, :nodes} ->
        Layered.node_columns(result.nodes)

      {:ok, :edges} ->
        Layered.edge_columns(result.edges)

      {:ok, :lanes} ->
        fields = ~w(id x0 y0 x1 y1 label_x label_y)a

        fields
        |> Map.new(fn f -> {Atom.to_string(f), Enum.map(result.lanes, &Map.fetch!(&1, f))} end)
        |> Map.put("row", Enum.map(result.lanes, fn _ -> nil end))

      :error ->
        {:error, [{[:output], {:unknown, :output, output}}]}
    end
  end

  def columns(result, output),
    do: Layout.types([{result, {:result, Result}}, {output, :spelling}])
end
