defmodule Macaw.Draw.Layout.Cluster do
  @moduledoc """
  The dendrogram: a node-link diagram whose leaves all sit at one depth (spec/08 §3.3).

      iex> alias Macaw.Draw.Layout.{Cluster, Hierarchy}
      iex> {:ok, root, []} = Hierarchy.stratify(~w(r a b a1), [nil, "r", "r", "a"], [])
      iex> {:ok, cluster} = Cluster.new()
      iex> cluster |> Cluster.generate(root) |> Hierarchy.leaves() |> Enum.map(&{&1.x, &1.y})
      [{0, 2}, {2, 2}]

  `generate/2` places every leaf first, left to right in pre-order, at `x = 0, s1, s1 + s2,
  …`, each `s` being `separation.(leaf, previous_leaf)`; every internal node at the
  midpoint of its first and last child. `y` is `root.height` for every leaf and the depth
  for every internal node. The options and their scaling are the tree's
  (`Macaw.Draw.Layout.Tree`, §3.1). This is visualize's `Visualize.Layout.Cluster`, its
  setters replaced by `new/1`.
  """

  alias Macaw.Draw.Layout
  alias Macaw.Draw.Layout.{Hierarchy, Nodes}

  defstruct size: nil, node_size: nil, separation: &Nodes.separation/2

  @type t :: %__MODULE__{
          size: {number(), number()} | nil,
          node_size: {number(), number()} | nil,
          separation: (Hierarchy.t(), Hierarchy.t() -> number())
        }

  @doc "`new/1` with every option at its default."
  @spec new() :: {:ok, t()}
  def new, do: new([])

  @doc "The layout of `opts`, the tree's options (§3.1): `{:ok, cluster}` or `{:error, faults}`."
  @spec new(keyword() | map()) :: {:ok, t()} | Layout.error()
  def new(opts) do
    with {:ok, values} <- Nodes.tree_options(opts), do: {:ok, struct(__MODULE__, values)}
  end

  @doc """
  Every node of `root` positioned as a dendrogram, then scaled (§3.3). Leaves are matched to
  their positions by `{data, depth}`; with `stratify/3`'s rows as data no two share one.
  """
  @spec generate(t(), Hierarchy.t()) :: Hierarchy.t() | Layout.error()
  def generate(%__MODULE__{} = cluster, %Hierarchy{} = root) do
    positions =
      root
      |> Hierarchy.leaves()
      |> place_leaves(cluster.separation)
      |> Map.new()

    root
    |> position(positions, root.height)
    |> Nodes.scale(Map.from_struct(cluster))
  end

  def generate(cluster, root),
    do: Layout.types([{cluster, {:layout, __MODULE__}}, {root, :node}])

  @doc """
  The columns of a laid-out cluster, as the tree's (§3.5): `:nodes` with `"x"`, `"y"`, or
  `:links` with `shape:` and `orientation:`.
  """
  @spec columns(Hierarchy.t(), atom() | String.t(), keyword()) ::
          %{String.t() => [term()]} | Layout.error()
  def columns(root, output, opts), do: Nodes.columns(root, output, opts, [:x, :y], :oriented)

  defp place_leaves([], _separation), do: []

  defp place_leaves([first | rest], separation) do
    {placed, _} =
      Enum.map_reduce(rest, {first, 0}, fn leaf, {previous, x} ->
        x = x + separation.(leaf, previous)
        {{key(leaf), x}, {leaf, x}}
      end)

    [{key(first), 0} | placed]
  end

  defp key(leaf), do: {leaf.data, leaf.depth}

  defp position(%Hierarchy{children: kids} = node, positions, height) when kids in [nil, []],
    do: %{node | children: nil, x: Map.get(positions, key(node), 0), y: height}

  defp position(%Hierarchy{children: kids} = node, positions, height) do
    kids = Enum.map(kids, &position(&1, positions, height))
    %{node | children: kids, x: (hd(kids).x + List.last(kids).x) / 2, y: node.depth}
  end
end
