defmodule Macaw.Draw.Layout.Partition do
  @moduledoc """
  Adjacency diagrams (spec/08 §5): icicles, and sunbursts when `size` is `{2π, radius}` and
  `x0`/`x1` are read as angles in radians.

      iex> alias Macaw.Draw.Layout.{Hierarchy, Partition}
      iex> {:ok, root, []} = Hierarchy.stratify(~w(r a b), [nil, "r", "r"], [])
      iex> {:ok, partition} = Partition.new(size: {10, 4})
      iex> laid = Partition.generate(partition, Hierarchy.count(root))
      iex> Enum.map(laid.children, &{&1.x0, &1.y0, &1.x1, &1.y1})
      [{0, 2.0, 5.0, 4.0}, {5.0, 2.0, 10.0, 4.0}]

  | Option | Type | Default |
  |---|---|---|
  | `size` | `{w, h}` | `{1, 1}` |
  | `padding` | non-negative number | `0` |
  | `round` | boolean | `false` |

  The root occupies `x0 = 0`, `x1 = w`, `y0 = 0`, `y1 = h / (root.height + 1)`. Each child
  receives a share of its parent's extent, less `padding` between siblings, proportional to
  its weight (its `value` when that is a number above 0, else 0), one level lower. Every
  child is retained: a child of weight 0 receives a zero-width rectangle at its running
  offset. This is visualize's `Visualize.Layout.Partition`.
  """

  alias Macaw.Draw.Layout
  alias Macaw.Draw.Layout.{Hierarchy, Nodes}

  defstruct size: {1, 1}, padding: 0, round: false

  @type t :: %__MODULE__{size: {number(), number()}, padding: number(), round: boolean()}

  @doc "`new/1` with every option at its default."
  @spec new() :: {:ok, t()}
  def new, do: new([])

  @doc "The layout of `opts` (§5): `{:ok, partition}` or `{:error, faults}`."
  @spec new(keyword() | map()) :: {:ok, t()} | Layout.error()
  def new(opts) do
    schema = [
      {:size, {1, 1}, :size},
      {:padding, 0, :non_negative_number},
      {:round, false, :boolean}
    ]

    with {:ok, values} <- Layout.check(opts, schema), do: {:ok, struct(__MODULE__, values)}
  end

  @doc "Every node of `root` given its rectangle, `x0`, `y0`, `x1`, `y1` (§5)."
  @spec generate(t(), Hierarchy.t()) :: Hierarchy.t() | Layout.error()
  def generate(%__MODULE__{size: {width, height}} = partition, %Hierarchy{} = root) do
    dy = height / (root.height + 1)
    laid = layout(root, 0, width, 0, dy, partition.padding)
    if partition.round, do: Nodes.map(laid, &round_node/1), else: laid
  end

  def generate(partition, root),
    do: Layout.types([{partition, {:layout, __MODULE__}}, {root, :node}])

  @doc """
  The columns of a partition (§3.5): `:nodes` with `"x0"`, `"y0"`, `"x1"`, `"y1"`; a
  partition has no `:links` output, and asking for one is a fault.
  """
  @spec columns(Hierarchy.t(), atom() | String.t(), keyword()) ::
          %{String.t() => [term()]} | Layout.error()
  def columns(root, output, opts),
    do: Nodes.columns(root, output, opts, [:x0, :y0, :x1, :y1], nil)

  defp layout(%Hierarchy{} = node, x0, x1, y0, dy, pad) do
    y1 = y0 + dy
    node = %{node | x0: x0, x1: x1, y0: y0, y1: y1}

    case node.children do
      [_ | _] = kids ->
        total = Enum.reduce(kids, 0, &(weight(&1) + &2))
        available = x1 - x0 - pad * (length(kids) - 1)

        {kids, _} =
          Enum.map_reduce(kids, x0, fn kid, x ->
            w = if total == 0, do: 0, else: weight(kid) / total * available
            {layout(kid, x, x + w, y1, dy, pad), x + w + pad}
          end)

        %{node | children: kids}

      _leaf ->
        node
    end
  end

  defp weight(%Hierarchy{value: v}) when is_number(v) and v > 0, do: v
  defp weight(_node), do: 0

  defp round_node(node) do
    %{node | x0: round(node.x0), y0: round(node.y0), x1: round(node.x1), y1: round(node.y1)}
  end
end
