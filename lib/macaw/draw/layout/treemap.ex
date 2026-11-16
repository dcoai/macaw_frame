defmodule Macaw.Draw.Layout.Treemap do
  @moduledoc """
  Treemaps: nested rectangles whose areas are proportional to `value` (spec/08 §6).

      iex> alias Macaw.Draw.Layout.{Hierarchy, Treemap}
      iex> {:ok, root, []} = Hierarchy.stratify(~w(r a b), [nil, "r", "r"], [])
      iex> {:ok, treemap} = Treemap.new(size: {10, 4}, tile: "dice")
      iex> laid = Treemap.generate(treemap, Hierarchy.count(root))
      iex> Enum.map(laid.children, &{&1.x0, &1.y0, &1.x1, &1.y1})
      [{0.0, 0.0, 5.0, 4.0}, {5.0, 0.0, 10.0, 4.0}]

  Options (§6.1), checked by `new/1`:

  | Option | Type | Default |
  |---|---|---|
  | `size` | `{w, h}` | `{1, 1}` |
  | `tile` | one of `tiles/0`, an atom or its spelling | `:squarify` |
  | `padding` | non-negative number | `0` |
  | `padding_top`, `padding_right`, `padding_bottom`, `padding_left` | non-negative number or `nil` | `nil` |
  | `padding_inner` | non-negative number or `nil` | `nil` (0) |
  | `round` | boolean | `false` |

  `generate/2` gives the root `{0, 0, w, h}`; every node with children has its rectangle
  shrunk by the four paddings (a side they invert collapsing to its midpoint, as d3's
  `positionNode` does) and its children tiled into it, then laid out in turn. A child's
  weight is its `value` when that is a number above 0, else 0; a child of weight 0 gets a
  zero-area rectangle where it would sit. With no weight or no area, every child sits at
  the inner rectangle's top-left corner. Each tile is inset by `padding_inner / 2`; a
  rectangle that inverts collapses to its midpoint. This is visualize's
  `Visualize.Layout.Treemap`, its tiling read by spelling.
  """

  alias Macaw.Draw.Layout
  alias Macaw.Draw.Layout.{Hierarchy, Nodes}

  @tiles [:squarify, :binary, :slice, :dice, :slice_dice]

  defstruct size: {1, 1},
            tile: :squarify,
            padding: 0,
            padding_top: nil,
            padding_right: nil,
            padding_bottom: nil,
            padding_left: nil,
            padding_inner: nil,
            round: false

  @typedoc "A tiling."
  @type tile :: :squarify | :binary | :slice | :dice | :slice_dice

  @type t :: %__MODULE__{
          size: {number(), number()},
          tile: tile(),
          padding: number(),
          padding_top: number() | nil,
          padding_right: number() | nil,
          padding_bottom: number() | nil,
          padding_left: number() | nil,
          padding_inner: number() | nil,
          round: boolean()
        }

  @doc "The tilings: `[:squarify, :binary, :slice, :dice, :slice_dice]`."
  @spec tiles() :: [tile()]
  def tiles, do: @tiles

  @doc "`new/1` with every option at its default."
  @spec new() :: {:ok, t()}
  def new, do: new([])

  @doc "The layout of `opts` (§6.1): `{:ok, treemap}` or `{:error, faults}`."
  @spec new(keyword() | map()) :: {:ok, t()} | Layout.error()
  def new(opts) do
    side = {:nil_or, :non_negative_number}

    schema = [
      {:size, {1, 1}, :size},
      {:tile, :squarify, {:member, @tiles}},
      {:padding, 0, :non_negative_number},
      {:padding_top, nil, side},
      {:padding_right, nil, side},
      {:padding_bottom, nil, side},
      {:padding_left, nil, side},
      {:padding_inner, nil, side},
      {:round, false, :boolean}
    ]

    with {:ok, values} <- Layout.check(opts, schema), do: {:ok, struct(__MODULE__, values)}
  end

  @doc "Every node of `root` given its rectangle, `x0`, `y0`, `x1`, `y1` (§6.2)."
  @spec generate(t(), Hierarchy.t()) :: Hierarchy.t() | Layout.error()
  def generate(%__MODULE__{size: {width, height}} = treemap, %Hierarchy{} = root) do
    laid = layout(%{root | x0: 0, y0: 0, x1: width, y1: height}, treemap)
    if treemap.round, do: Nodes.map(laid, &round_node/1), else: laid
  end

  def generate(treemap, root), do: Layout.types([{treemap, {:layout, __MODULE__}}, {root, :node}])

  @doc """
  The columns of a treemap (§3.5): `:nodes` with `"x0"`, `"y0"`, `"x1"`, `"y1"`; a treemap
  has no `:links` output, and asking for one is a fault.
  """
  @spec columns(Hierarchy.t(), atom() | String.t(), keyword()) ::
          %{String.t() => [term()]} | Layout.error()
  def columns(root, output, opts),
    do: Nodes.columns(root, output, opts, [:x0, :y0, :x1, :y1], nil)

  defp layout(%Hierarchy{children: [_ | _] = kids} = node, treemap) do
    p = treemap.padding
    pt = treemap.padding_top || p
    pr = treemap.padding_right || p
    pb = treemap.padding_bottom || p
    pl = treemap.padding_left || p

    {x0, y0, x1, y1} = collapse({node.x0 + pl, node.y0 + pt, node.x1 - pr, node.y1 - pb})

    kids =
      kids
      |> tile(x0, y0, x1, y1, treemap)
      |> Enum.map(fn kid ->
        {cx0, cy0, cx1, cy1} = collapse({kid.x0, kid.y0, kid.x1, kid.y1})
        layout(%{kid | x0: cx0, y0: cy0, x1: cx1, y1: cy1}, treemap)
      end)

    %{node | children: kids}
  end

  defp layout(%Hierarchy{} = leaf, _treemap), do: leaf

  defp collapse({x0, y0, x1, y1}) do
    {x0, x1} = if x1 < x0, do: {(x0 + x1) / 2, (x0 + x1) / 2}, else: {x0, x1}
    {y0, y1} = if y1 < y0, do: {(y0 + y1) / 2, (y0 + y1) / 2}, else: {y0, y1}
    {x0, y0, x1, y1}
  end

  defp weight(%Hierarchy{value: v}) when is_number(v) and v > 0, do: v
  defp weight(_node), do: 0

  defp total(kids), do: Enum.reduce(kids, 0, &(weight(&1) + &2))

  defp at_corner(kids, x0, y0), do: Enum.map(kids, &%{&1 | x0: x0, y0: y0, x1: x0, y1: y0})

  defp tile(kids, x0, y0, x1, y1, %__MODULE__{tile: tile} = treemap) do
    pad = treemap.padding_inner || 0

    cond do
      total(kids) == 0 or (x1 - x0) * (y1 - y0) <= 0 -> at_corner(kids, x0, y0)
      tile == :squarify -> squarify(kids, x0, y0, x1, y1, pad)
      tile == :binary -> binary(kids, x0, y0, x1, y1, pad)
      tile == :slice -> slice(kids, x0, y0, x1, y1, pad)
      tile == :dice -> dice(kids, x0, y0, x1, y1, pad)
      rem(hd(kids).depth, 2) == 0 -> slice(kids, x0, y0, x1, y1, pad)
      true -> dice(kids, x0, y0, x1, y1, pad)
    end
  end

  # -- squarify ---------------------------------------------------------------------------

  defp squarify(kids, x0, y0, x1, y1, pad) do
    total = total(kids)
    area = (x1 - x0) * (y1 - y0)
    scaled = Enum.map(kids, &{&1, weight(&1) / total * area})
    scaled |> squarify_rows(x0, y0, x1, y1, pad, []) |> Enum.reverse() |> Enum.concat()
  end

  defp squarify_rows([], _x0, _y0, _x1, _y1, _pad, rows), do: rows

  defp squarify_rows(kids, x0, y0, x1, y1, pad, rows) do
    width = x1 - x0
    height = y1 - y0

    if width <= 0 or height <= 0 do
      [at_corner(Enum.map(kids, &elem(&1, 0)), x0, y0) | rows]
    else
      horizontal = width < height
      side = if horizontal, do: width, else: height
      {row, rest} = row(kids, side, [], 0, nil, :infinity)
      {placed, x0, y0, x1, y1} = lay_row(row, x0, y0, x1, y1, horizontal, pad)
      squarify_rows(rest, x0, y0, x1, y1, pad, [placed | rows])
    end
  end

  # A child joins the open row while the row's worst aspect ratio does not increase; a
  # zero-area child joins it without bearing on the ratio. `range` is the least and the
  # greatest non-zero area in the row, the two the worst ratio is reached at.
  defp row([], _side, row, _sum, _range, _best), do: {Enum.reverse(row), []}

  defp row([{_kid, area} = entry | rest], side, row, sum, range, best) when area == 0,
    do: row(rest, side, [entry | row], sum, range, best)

  defp row([{_kid, area} = entry | rest], side, row, sum, range, best) do
    new_sum = sum + area

    new_range =
      if range, do: {min(elem(range, 0), area), max(elem(range, 1), area)}, else: {area, area}

    worst = worst(new_range, new_sum, side)

    if worst > best and row != [],
      do: {Enum.reverse(row), [entry | rest]},
      else: row(rest, side, [entry | row], new_sum, new_range, worst)
  end

  # The worst aspect ratio of a row, reached at its least or its greatest area: each child
  # spans `area / row_side` along the row, `row_side = sum / side` across it.
  defp worst({least, greatest}, sum, side) do
    row_side = sum / side
    max(ratio(least, row_side), ratio(greatest, row_side))
  end

  defp ratio(area, row_side) do
    child_side = area / row_side
    max(child_side / row_side, row_side / child_side)
  end

  defp lay_row(row, x0, y0, x1, y1, true = _horizontal, pad) do
    row_height = Enum.reduce(row, 0, fn {_, a}, s -> s + a end) / (x1 - x0)

    {placed, _} =
      Enum.map_reduce(row, x0, fn {kid, area}, x ->
        w = if row_height == 0, do: 0, else: area / row_height
        {inset(kid, x, y0, x + w, y0 + row_height, pad), x + w}
      end)

    {placed, x0, y0 + row_height, x1, y1}
  end

  defp lay_row(row, x0, y0, x1, y1, false, pad) do
    row_width = Enum.reduce(row, 0, fn {_, a}, s -> s + a end) / (y1 - y0)

    {placed, _} =
      Enum.map_reduce(row, y0, fn {kid, area}, y ->
        h = if row_width == 0, do: 0, else: area / row_width
        {inset(kid, x0, y, x0 + row_width, y + h, pad), y + h}
      end)

    {placed, x0 + row_width, y0, x1, y1}
  end

  defp inset(kid, x0, y0, x1, y1, pad),
    do: %{kid | x0: x0 + pad / 2, y0: y0 + pad / 2, x1: x1 - pad / 2, y1: y1 - pad / 2}

  # -- binary -----------------------------------------------------------------------------

  defp binary([kid], x0, y0, x1, y1, pad), do: [inset(kid, x0, y0, x1, y1, pad)]

  defp binary(kids, x0, y0, x1, y1, pad) do
    total = total(kids)

    if total == 0 do
      at_corner(kids, x0, y0)
    else
      # The prefix is never empty: a first child heavier than the rest is a part alone.
      {left, right} =
        case split(kids, total / 2, 0, []) do
          {[], [first | rest]} -> {[first], rest}
          split -> split
        end

      ratio = total(left) / total

      if x1 - x0 > y1 - y0 do
        mid = x0 + (x1 - x0) * ratio
        binary(left, x0, y0, mid, y1, pad) ++ binary(right, mid, y0, x1, y1, pad)
      else
        mid = y0 + (y1 - y0) * ratio
        binary(left, x0, y0, x1, mid, pad) ++ binary(right, x0, mid, x1, y1, pad)
      end
    end
  end

  # The prefix whose cumulative weight is nearest half the total.
  defp split([], _target, _sum, left), do: {Enum.reverse(left), []}

  defp split([kid | rest], target, sum, left) do
    new_sum = sum + weight(kid)

    cond do
      new_sum <= target -> split(rest, target, new_sum, [kid | left])
      abs(new_sum - target) < abs(sum - target) -> {Enum.reverse([kid | left]), rest}
      true -> {Enum.reverse(left), [kid | rest]}
    end
  end

  # -- slice and dice ---------------------------------------------------------------------

  defp slice(kids, x0, y0, x1, y1, pad) do
    total = total(kids)

    {placed, _} =
      Enum.map_reduce(kids, y0, fn kid, y ->
        h = weight(kid) / total * (y1 - y0)
        {inset(kid, x0, y, x1, y + h, pad), y + h}
      end)

    placed
  end

  defp dice(kids, x0, y0, x1, y1, pad) do
    total = total(kids)

    {placed, _} =
      Enum.map_reduce(kids, x0, fn kid, x ->
        w = weight(kid) / total * (x1 - x0)
        {inset(kid, x, y0, x + w, y1, pad), x + w}
      end)

    placed
  end

  defp round_node(node) do
    %{node | x0: round(node.x0), y0: round(node.y0), x1: round(node.x1), y1: round(node.y1)}
  end
end
