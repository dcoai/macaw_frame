defmodule Macaw.Draw.Layout.Layered do
  @moduledoc """
  The layered DAG (spec/08 §11): a directed graph laid out in ranks with routed edges,
  Sugiyama-style, the layout of the second cut's flowcharts, state, class and ER diagrams.

      iex> alias Macaw.Draw.Layout.{Graph, Layered}
      iex> {:ok, graph} = Graph.new(["a", "a"], ["b", "c"], nil, nil, 1)
      iex> {:ok, layered} = Layered.new(routing: "polyline")
      iex> {:ok, result} = Layered.generate(layered, graph, [{40, 20}, {40, 20}, {40, 20}], [])
      iex> Enum.map(result.nodes, &{&1.id, &1.rank})
      [{"a", 0}, {"b", 1}, {"c", 1}]

  Its algorithms are Graphviz `dot`'s and dagre's (Gansner, Koutsofios, North and Vo 1993;
  Brandes and Köpf 2001; Barth, Jünger and Mutzel 2002), every tie broken by input order so
  a drawing is a function of its input alone (spec/08 decision 9):

  - **Normalizing** (§11.3): self-loops set aside, parallel edges merged for ranking, cycles
    broken by a depth-first search in node and edge order (a reversed edge is drawn in its
    own direction and marked `reversed`), and with any edge label every minimum length
    doubled and `rank_sep` halved, the label on its edge's middle dummy.
  - **Ranks** (§11.4): `:network_simplex` (default) or `:longest_path`, per connected
    component, the components side by side in the order of their first node. Network
    simplex makes at most `simplex_pivots` pivots, past which the feasible ranking is kept
    and the result says `bounded: true`.
  - **Order** (§11.5): dummies on long edges, a breadth-first initial order, barycenter
    sweeps down and up with a transpose after each, crossings counted by an accumulator
    tree, the best order kept.
  - **Coordinates** (§11.6): Brandes–Köpf's four alignments, balanced by default; ranks
    `rank_sep` apart by their tallest node; the drawing starts at `margin`.
  - **Routing** (§11.7): `:spline` (default), `:polyline` or `:orthogonal`.

  Options (§11.2), checked by `new/1`:

  | Option | Type | Default |
  |---|---|---|
  | `direction` | one of `directions/0` | `:tb` |
  | `rank_sep`, `node_sep`, `edge_sep` | non-negative numbers | `50`, `20`, `10` |
  | `ranker` | one of `rankers/0` | `:network_simplex` |
  | `crossing_passes` | positive integer | `24` |
  | `align` | one of `aligns/0` | `:balanced` |
  | `rank_align` | one of `rank_aligns/0` | `:center` |
  | `routing` | one of `routings/0` | `:spline` |
  | `margin` | non-negative number | `0` |
  | `simplex_pivots` | positive integer or `nil` | `nil`, read as `max(1000, 10 · edges)` |
  """

  alias Macaw.Draw.Layout
  alias Macaw.Draw.Layout.Graph
  alias Macaw.Draw.Layout.Layered.{Build, Result}

  @directions [:tb, :bt, :lr, :rl]
  @rankers [:network_simplex, :longest_path]
  @aligns [:balanced, :ul, :ur, :dl, :dr]
  @rank_aligns [:center, :start, :end]
  @routings [:orthogonal, :spline, :polyline]

  defstruct direction: :tb,
            rank_sep: 50,
            node_sep: 20,
            edge_sep: 10,
            ranker: :network_simplex,
            crossing_passes: 24,
            align: :balanced,
            rank_align: :center,
            routing: :spline,
            margin: 0,
            simplex_pivots: nil

  @type t :: %__MODULE__{
          direction: :tb | :bt | :lr | :rl,
          rank_sep: number(),
          node_sep: number(),
          edge_sep: number(),
          ranker: :network_simplex | :longest_path,
          crossing_passes: pos_integer(),
          align: :balanced | :ul | :ur | :dl | :dr,
          rank_align: :center | :start | :end,
          routing: :orthogonal | :spline | :polyline,
          margin: number(),
          simplex_pivots: pos_integer() | nil
        }

  @doc "The rank axes: `[:tb, :bt, :lr, :rl]`."
  @spec directions() :: [atom()]
  def directions, do: @directions

  @doc "The rank assignments: `[:network_simplex, :longest_path]`."
  @spec rankers() :: [atom()]
  def rankers, do: @rankers

  @doc "The Brandes–Köpf alignments: `[:balanced, :ul, :ur, :dl, :dr]`."
  @spec aligns() :: [atom()]
  def aligns, do: @aligns

  @doc "Where a node sits across its rank's thickness: `[:center, :start, :end]`."
  @spec rank_aligns() :: [atom()]
  def rank_aligns, do: @rank_aligns

  @doc "The edge routings: `[:orthogonal, :spline, :polyline]`."
  @spec routings() :: [atom()]
  def routings, do: @routings

  @doc "`new/1` with every option at its default."
  @spec new() :: {:ok, t()}
  def new, do: new([])

  @doc "The layout of `opts` (§11.2): `{:ok, layered}` or `{:error, faults}`."
  @spec new(keyword() | map()) :: {:ok, t()} | Layout.error()
  def new(opts) do
    with {:ok, values} <- Layout.check(opts, schema(@directions, :tb, :spline)),
         do: {:ok, struct(__MODULE__, values)}
  end

  @doc false
  # The option table, shared with the swimlanes (§13.1) under their own directions and
  # routing default.
  @spec schema([atom()], atom(), atom()) :: Layout.schema()
  def schema(directions, direction, routing) do
    [
      {:direction, direction, {:member, directions}},
      {:rank_sep, 50, :non_negative_number},
      {:node_sep, 20, :non_negative_number},
      {:edge_sep, 10, :non_negative_number},
      {:ranker, :network_simplex, {:member, @rankers}},
      {:crossing_passes, 24, :positive_integer},
      {:align, :balanced, {:member, @aligns}},
      {:rank_align, :center, {:member, @rank_aligns}},
      {:routing, routing, {:member, @routings}},
      {:margin, 0, :non_negative_number},
      {:simplex_pivots, nil, {:nil_or, :positive_integer}}
    ]
  end

  @doc """
  The layered drawing of `graph` (§11.1): `sizes` one `{width, height}` per node in node
  order; `opts` the per-edge `labels:` (a `{w, h}` box or `nil` per edge) and
  `min_lengths:` (positive integers, `1` each by default).

  Answers `{:ok, %Layered.Result{}}` or `{:error, faults}`: a size that is no box is
  `{[:sizes, i], {:type, :size}}`, a label that is no box `{[:labels, i], {:type, :size}}`,
  a minimum length below 1 `{[:min_lengths, i], {:type, :positive_integer}}`, a list of
  another length `{[key], {:length, n}}`. An empty graph is an empty result of size
  `2 · margin`.
  """
  @spec generate(t(), Graph.t(), [{number(), number()}], keyword() | map()) ::
          {:ok, Result.t()} | Layout.error()
  def generate(%__MODULE__{} = layered, %Graph{} = graph, sizes, opts)
      when is_list(sizes) and (is_list(opts) or is_map(opts)) do
    with {:ok, input} <- input(graph, sizes, opts, []) do
      drawing =
        Build.run(
          Map.from_struct(layered),
          graph,
          input.sizes,
          input.labels,
          input.min_lengths,
          nil
        )

      {:ok, struct(Result, drawing)}
    end
  end

  def generate(layered, graph, sizes, opts),
    do:
      Layout.types([
        {layered, {:layout, __MODULE__}},
        {graph, :graph},
        {sizes, :list},
        {opts, :options}
      ])

  @doc false
  # The checked node sizes and edge options of a layered input, `extra` further schema
  # rows (the swimlanes' `lane_of`): `{:ok, %{sizes, labels, min_lengths, …}}` or every
  # fault at once.
  @spec input(Graph.t(), list(), keyword() | map(), Layout.schema()) ::
          {:ok, map()} | Layout.error()
  def input(graph, sizes, opts, extra) do
    n = length(graph.ids)
    m = length(graph.links)

    schema =
      [
        {:labels, nil, {:check, &list(&1, m, fn v -> v == nil or box?(v) end, {:type, :size})}},
        {:min_lengths, nil,
         {:check, &list(&1, m, fn v -> is_integer(v) and v >= 1 end, {:type, :positive_integer})}}
      ] ++ extra

    size_faults =
      case list(sizes, n, &box?/1, {:type, :size}) do
        {:ok, _} -> []
        {:error, reason} when not is_list(reason) -> [{[:sizes], reason}]
        {:error, faults} -> Enum.map(faults, fn {path, r} -> {[:sizes | path], r} end)
      end

    case {Layout.check(opts, schema), size_faults} do
      {{:ok, values}, []} ->
        {:ok,
         Map.merge(values, %{
           sizes: Enum.map(sizes, &box/1),
           labels: Enum.map(values.labels || List.duplicate(nil, m), &(&1 && box(&1))),
           min_lengths: values.min_lengths || List.duplicate(1, m)
         })}

      {{:ok, _}, faults} ->
        {:error, Macaw.Layers.Fault.sort(faults)}

      {{:error, faults}, more} ->
        {:error, Macaw.Layers.Fault.sort(faults ++ more)}
    end
  end

  defp list(values, n, ok?, reason) when is_list(values) do
    if length(values) != n do
      {:error, {:length, n}}
    else
      case for({v, i} <- Enum.with_index(values), not ok?.(v), do: {[i], reason}) do
        [] -> {:ok, values}
        faults -> {:error, faults}
      end
    end
  end

  defp list(_values, _n, _ok?, _reason), do: {:error, {:type, :list}}

  defp box?({w, h}), do: is_number(w) and is_number(h) and w >= 0 and h >= 0
  defp box?([w, h]), do: box?({w, h})
  defp box?(_other), do: false

  defp box([w, h]), do: {w, h}
  defp box(box), do: box

  @doc """
  The columns of a layered drawing (§11.8). `:nodes`: `"row"`, `"id"`, `"x"`, `"y"` (the
  center), `"x0"`, `"y0"`, `"x1"`, `"y1"` (the box), `"rank"`, `"order"`, in node order.
  `:edges`: `"row"`, `"source"`, `"target"`, `"path"`, `"reversed"`, `"label_x"`,
  `"label_y"` (`nil` without a label), and the arrowhead's place and bearing at the target
  end, `"end_x"`, `"end_y"`, `"end_angle"` (radians, 0 along +x, y down), in edge order.
  """
  @spec columns(Result.t(), atom() | String.t()) :: %{String.t() => [term()]} | Layout.error()
  def columns(%Result{} = result, output) when is_atom(output) or is_binary(output) do
    case Layout.spell(output, [:nodes, :edges]) do
      {:ok, :nodes} -> node_columns(result.nodes)
      {:ok, :edges} -> edge_columns(result.edges)
      :error -> {:error, [{[:output], {:unknown, :output, output}}]}
    end
  end

  def columns(result, output),
    do: Layout.types([{result, {:result, Result}}, {output, :spelling}])

  @doc false
  # The node columns of a layered or swimlane drawing.
  @spec node_columns([map()]) :: %{String.t() => [term()]}
  def node_columns(nodes) do
    %{
      "row" => Enum.map(nodes, & &1.row),
      "id" => Enum.map(nodes, & &1.id),
      "x" => Enum.map(nodes, & &1.x),
      "y" => Enum.map(nodes, & &1.y),
      "x0" => Enum.map(nodes, &(&1.x - &1.width / 2)),
      "y0" => Enum.map(nodes, &(&1.y - &1.height / 2)),
      "x1" => Enum.map(nodes, &(&1.x + &1.width / 2)),
      "y1" => Enum.map(nodes, &(&1.y + &1.height / 2)),
      "rank" => Enum.map(nodes, & &1.rank),
      "order" => Enum.map(nodes, & &1.order)
    }
  end

  @doc false
  # The edge columns of a layered or swimlane drawing.
  @spec edge_columns([map()]) :: %{String.t() => [term()]}
  def edge_columns(edges) do
    ends = Enum.map(edges, &(List.last(&1.points) || {nil, nil}))

    %{
      "row" => Enum.map(edges, & &1.row),
      "source" => Enum.map(edges, & &1.source),
      "target" => Enum.map(edges, & &1.target),
      "path" => Enum.map(edges, & &1.path),
      "reversed" => Enum.map(edges, & &1.reversed),
      "label_x" => Enum.map(edges, &(&1.label && elem(&1.label, 0))),
      "label_y" => Enum.map(edges, &(&1.label && elem(&1.label, 1))),
      "end_x" => Enum.map(ends, &elem(&1, 0)),
      "end_y" => Enum.map(ends, &elem(&1, 1)),
      "end_angle" => Enum.map(edges, & &1.end_angle)
    }
  end
end
