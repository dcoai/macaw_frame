defmodule Macaw.Draw.Layout.Pack do
  @moduledoc """
  Circle packing (spec/08 §4): every node a circle, leaves sized by value and internal
  nodes enclosing their children.

      iex> alias Macaw.Draw.Layout.{Hierarchy, Pack}
      iex> {:ok, root, []} = Hierarchy.stratify(~w(r a b), [nil, "r", "r"], [])
      iex> {:ok, pack} = Pack.new(size: {100, 100})
      iex> laid = Pack.generate(pack, Hierarchy.count(root))
      iex> {laid.x, laid.y, laid.r}
      {50.0, 50.0, 50.0}

  Options (§4.1), checked by `new/1`:

  | Option | Type | Default |
  |---|---|---|
  | `size` | `{w, h}` of non-negative numbers | `{1, 1}` |
  | `padding` | non-negative number, or function of an internal node answering one | `0` |
  | `radius` | function of a leaf answering a number, or `nil` | `nil` |

  `generate/2` expects `value` set by `sum/2` or `count/1` unless `radius` is given; a leaf
  radius below 0 is clamped to 0. Siblings are packed by d3-hierarchy's `packSiblings`, in
  child order, against the front chain; the enclosing circle is Welzl's over a shuffle
  driven by d3's linear congruential generator from seed 1, so the result is fixed.
  Padding is d3's two passes; the root is scaled into the box and centered in it. This is
  visualize's `Visualize.Layout.Pack`, its setters replaced by `new/1`.
  """

  alias Macaw.Draw.Layout
  alias Macaw.Draw.Layout.{Hierarchy, Nodes}

  defstruct size: {1, 1}, padding: 0, radius: nil

  @type t :: %__MODULE__{
          size: {number(), number()},
          padding: number() | (Hierarchy.t() -> number()),
          radius: (Hierarchy.t() -> number()) | nil
        }

  @typedoc "A circle: center and radius."
  @type circle :: {number(), number(), number()}

  @doc "`new/1` with every option at its default."
  @spec new() :: {:ok, t()}
  def new, do: new([])

  @doc "The layout of `opts` (§4.1): `{:ok, pack}` or `{:error, faults}`."
  @spec new(keyword() | map()) :: {:ok, t()} | Layout.error()
  def new(opts) do
    schema = [
      {:size, {1, 1}, :size},
      {:padding, 0, {:either, [:non_negative_number, {:function, 1}], :padding}},
      {:radius, nil, {:nil_or, {:function, 1}}}
    ]

    with {:ok, values} <- Layout.check(opts, schema), do: {:ok, struct(__MODULE__, values)}
  end

  @doc """
  Every node of `root` placed as a circle, `x`, `y` and `r` (§4.2). A root of radius 0 or
  `nil` is answered without scaling and with leaf positions unset.
  """
  @spec generate(t(), Hierarchy.t()) :: Hierarchy.t() | Layout.error()
  def generate(%__MODULE__{size: {width, height}} = pack, %Hierarchy{} = root) do
    root = radii(root, pack)

    # Two passes, as d3 does when the radius comes from the value: the first, unpadded,
    # finds the root's radius; the second inflates every child by the padding in layout
    # units, so after scaling siblings keep the padding in output units.
    unpadded = pack_node(root, fn _ -> 0 end)

    if is_number(unpadded.r) and unpadded.r > 0 do
      k = unpadded.r / min(width, height)
      packed = pack_node(root, fn node -> padding(pack.padding, node) * k end)
      scale = min(width, height) / (2 * packed.r)
      place(packed, width / 2, height / 2, scale)
    else
      # Nothing to scale: the root as the unpadded pass sized it, its descendants with the
      # radii they were given and no position.
      %{root | x: unpadded.x, y: unpadded.y, r: unpadded.r}
    end
  end

  def generate(pack, root), do: Layout.types([{pack, {:layout, __MODULE__}}, {root, :node}])

  @doc """
  The columns of a packed hierarchy (§3.5): `:nodes` with `"x"`, `"y"`, `"r"`, or `:links`,
  each link the straight line between the centers whatever its `shape:`.
  """
  @spec columns(Hierarchy.t(), atom() | String.t(), keyword()) ::
          %{String.t() => [term()]} | Layout.error()
  def columns(root, output, opts), do: Nodes.columns(root, output, opts, [:x, :y, :r], :straight)

  defp padding(p, _node) when is_number(p), do: p
  defp padding(p, node), do: number(p.(node))

  defp number(v) when is_number(v), do: v
  defp number(_v), do: 0

  defp radii(%Hierarchy{children: [_ | _] = kids} = node, pack),
    do: %{node | children: Enum.map(kids, &radii(&1, pack))}

  defp radii(%Hierarchy{} = leaf, pack) do
    r =
      case pack.radius do
        nil -> if is_number(leaf.value), do: :math.sqrt(max(leaf.value, 0)), else: 1
        fun -> number(fun.(leaf))
      end

    %{leaf | r: max(0, r)}
  end

  # d3's packChildren: children packed with their radii inflated by the padding, the
  # enclosing circle found, then the inflation removed; the parent's radius keeps it.
  defp pack_node(%Hierarchy{children: [_ | _] = kids} = node, padding_fn) do
    packed = Enum.map(kids, &pack_node(&1, padding_fn))
    r = padding_fn.(node)
    circles = Enum.map(packed, fn c -> {c.x || 0, c.y || 0, c.r + r} end)
    {placed, enclosing} = siblings(circles)
    kids = Enum.zip_with(packed, placed, fn child, {x, y, _r} -> %{child | x: x, y: y} end)
    %{node | children: kids, x: 0, y: 0, r: enclosing + r}
  end

  defp pack_node(%Hierarchy{} = leaf, _padding_fn), do: leaf

  # packSiblings: circles are `{x, y, r}`; the front chain is a circular doubly linked list
  # over circle indices kept in two maps. Answers the placed circles, centered on the
  # enclosing circle, and the enclosing radius.
  defp siblings([]), do: {[], 0}
  defp siblings([{_, _, r}]), do: {[{0, 0, r}], r}
  defp siblings([{_, _, ra}, {_, _, rb}]), do: {[{-rb, 0, ra}, {ra, 0, rb}], ra + rb}

  defp siblings(circles) do
    n = length(circles)
    [{_, _, ra}, {_, _, rb}, {_, _, rc} | _] = circles
    a = {-rb, 0, ra}
    b = {ra, 0, rb}
    c = tangent(b, a, rc)

    store = %{0 => a, 1 => b, 2 => c}
    chain = %{next: %{0 => 1, 1 => 2, 2 => 0}, prev: %{1 => 0, 2 => 1, 0 => 2}}

    {store, chain, {_a, b}} =
      circles
      |> Enum.drop(3)
      |> Enum.with_index(3)
      |> Enum.reduce({store, chain, {0, 1}}, fn {{_, _, r}, i}, {store, chain, {a, b}} ->
        {store, chain, a, b} = insert(store, chain, a, b, i, r)
        {store, chain, {a, b}}
      end)

    front = Enum.map([b | walk(chain, b, b, [])], &store[&1])
    {ex, ey, er} = enclose_circles(front)

    placed =
      Enum.map(0..(n - 1)//1, fn i ->
        {x, y, r} = store[i]
        {x - ex, y - ey, r}
      end)

    {placed, er}
  end

  # Place circle i tangent to the chain's a and b; when it intersects the chain, shorten
  # the chain to the offending circle and try again.
  defp insert(store, chain, a, b, i, r) do
    c = tangent(store[a], store[b], r)

    case first_intersection(store, chain, a, b, c) do
      {:ahead, j} ->
        insert(store, link(chain, a, j), a, j, i, r)

      {:behind, k} ->
        insert(store, link(chain, k, b), k, b, i, r)

      :none ->
        store = Map.put(store, i, c)
        chain = chain |> link(a, i) |> link(i, b)

        # The chain pair whose weighted midpoint is nearest the origin becomes the next
        # (a, b); d3 starts from the old `a` and considers every chain node but the new one.
        {best, _} =
          walk(chain, i, i, [])
          |> Enum.reduce({a, score(store, chain, a)}, fn j, {best, best_score} ->
            s = score(store, chain, j)
            if s < best_score, do: {j, s}, else: {best, best_score}
          end)

        {store, chain, best, chain.next[best]}
    end
  end

  # d3's search along the front: forward from b and backward from a, whichever side has
  # the smaller run of radii so far, until the two walks meet.
  defp first_intersection(store, chain, a, b, c) do
    {_, _, ra} = store[a]
    {_, _, rb} = store[b]
    search(store, chain, chain.next[b], chain.prev[a], rb, ra, c)
  end

  defp search(store, chain, j, k, sj, sk, c) do
    if sj <= sk do
      if intersects?(store[j], c) do
        {:ahead, j}
      else
        {_, _, rj} = store[j]
        continue(store, chain, chain.next[j], k, sj + rj, sk, c)
      end
    else
      if intersects?(store[k], c) do
        {:behind, k}
      else
        {_, _, rk} = store[k]
        continue(store, chain, j, chain.prev[k], sj, sk + rk, c)
      end
    end
  end

  defp continue(store, chain, j, k, sj, sk, c) do
    if j == chain.next[k], do: :none, else: search(store, chain, j, k, sj, sk, c)
  end

  defp link(chain, a, b),
    do: %{chain | next: Map.put(chain.next, a, b), prev: Map.put(chain.prev, b, a)}

  defp walk(chain, start, current, acc) do
    next = chain.next[current]
    if next == start, do: Enum.reverse(acc), else: walk(chain, start, next, [next | acc])
  end

  # The squared distance from the origin of the weighted midpoint of a circle and its
  # successor.
  defp score(store, chain, i) do
    {ax, ay, ar} = store[i]
    {bx, by, br} = store[chain.next[i]]
    ab = ar + br

    if ab == 0 do
      ax * ax + ay * ay
    else
      dx = (ax * br + bx * ar) / ab
      dy = (ay * br + by * ar) / ab
      dx * dx + dy * dy
    end
  end

  # A circle of radius r tangent to b and a, on the outer side of b -> a.
  defp tangent({bx, by, br}, {ax, ay, ar}, r) do
    dx = bx - ax
    dy = by - ay
    d2 = dx * dx + dy * dy

    if d2 > 0 do
      a2 = (ar + r) * (ar + r)
      b2 = (br + r) * (br + r)

      if a2 > b2 do
        x = (d2 + b2 - a2) / (2 * d2)
        y = :math.sqrt(max(0, b2 / d2 - x * x))
        {bx - x * dx - y * dy, by - x * dy + y * dx, r}
      else
        x = (d2 + a2 - b2) / (2 * d2)
        y = :math.sqrt(max(0, a2 / d2 - x * x))
        {ax + x * dx - y * dy, ay + x * dy + y * dx, r}
      end
    else
      {ax + r, ay, r}
    end
  end

  defp intersects?({ax, ay, ar}, {bx, by, br}) do
    dr = ar + br - 1.0e-6
    dx = bx - ax
    dy = by - ay
    dr > 0 and dr * dr > dx * dx + dy * dy
  end

  # -- packEnclose: Welzl's algorithm over d3's seeded shuffle ------------------------------

  @doc """
  The minimal circle enclosing `circles`, each `{x, y, r}` (§4.2): Welzl's algorithm over a
  Fisher–Yates shuffle driven by d3's linear congruential generator (`a = 1664525`,
  `c = 1013904223`, `m = 2^32`, seed 1), so the answer is fixed. `{0, 0, 0}` for `[]`; a
  list holding a term that is no circle is `{[], {:type, :circles}}`.

      iex> Macaw.Draw.Layout.Pack.enclose([{0, 0, 1}, {4, 0, 1}])
      {2.0, 0.0, 3.0}
  """
  @spec enclose([circle()]) :: circle() | Layout.error()
  def enclose(circles) when is_list(circles) do
    if Enum.all?(circles, &circle?/1),
      do: enclose_circles(circles),
      else: {:error, [{[], {:type, :circles}}]}
  end

  def enclose(_circles), do: {:error, [{[], {:type, :circles}}]}

  defp circle?({x, y, r}), do: is_number(x) and is_number(y) and is_number(r)
  defp circle?(_other), do: false

  defp enclose_circles([]), do: {0, 0, 0}

  defp enclose_circles(circles) do
    circles = shuffle(circles)
    welzl(circles, circles, [], nil)
  end

  defp welzl(_all, [], _basis, e), do: e

  defp welzl(all, [p | rest], basis, e) do
    if e && encloses_weak?(e, p) do
      welzl(all, rest, basis, e)
    else
      basis = extend_basis(basis, p)
      welzl(all, all, basis, enclose_basis(basis))
    end
  end

  defp extend_basis(basis, p) do
    cond do
      encloses_weak_all?(p, basis) ->
        [p]

      pair =
          Enum.find(
            basis,
            &(encloses_not?(p, &1) and encloses_weak_all?(enclose_basis2(&1, p), basis))
          ) ->
        [pair, p]

      true ->
        triples =
          for {bi, i} <- Enum.with_index(basis),
              {bj, j} <- Enum.with_index(basis),
              i < j,
              encloses_not?(enclose_basis2(bi, bj), p),
              encloses_not?(enclose_basis2(bi, p), bj),
              encloses_not?(enclose_basis2(bj, p), bi),
              encloses_weak_all?(enclose_basis3(bi, bj, p), basis),
              do: [bi, bj, p]

        # d3 asserts a triple exists; a degenerate basis (coincident circles) keeps p
        # alone rather than failing.
        List.first(triples) || [p]
    end
  end

  defp encloses_not?({ax, ay, ar}, {bx, by, br}) do
    dr = ar - br
    dx = bx - ax
    dy = by - ay
    dr < 0 or dr * dr < dx * dx + dy * dy
  end

  defp encloses_weak?({ax, ay, ar}, {bx, by, br}) do
    dr = ar - br + max(max(ar, br), 1) * 1.0e-9
    dx = bx - ax
    dy = by - ay
    dr > 0 and dr * dr > dx * dx + dy * dy
  end

  defp encloses_weak_all?(a, basis), do: Enum.all?(basis, &encloses_weak?(a, &1))

  defp enclose_basis([a]), do: a
  defp enclose_basis([a, b]), do: enclose_basis2(a, b)
  defp enclose_basis([a, b, c]), do: enclose_basis3(a, b, c)

  defp enclose_basis2({x1, y1, r1}, {x2, y2, r2}) do
    x21 = x2 - x1
    y21 = y2 - y1
    r21 = r2 - r1
    l = :math.sqrt(x21 * x21 + y21 * y21)

    if l == 0 do
      {x1, y1, max(r1, r2)}
    else
      {(x1 + x2 + x21 / l * r21) / 2, (y1 + y2 + y21 / l * r21) / 2, (l + r1 + r2) / 2}
    end
  end

  defp enclose_basis3({x1, y1, r1} = a, {x2, y2, r2} = b, {x3, y3, r3} = c) do
    a2 = x1 - x2
    a3 = x1 - x3
    b2 = y1 - y2
    b3 = y1 - y3
    c2 = r2 - r1
    c3 = r3 - r1
    d1 = x1 * x1 + y1 * y1 - r1 * r1
    d2 = d1 - x2 * x2 - y2 * y2 + r2 * r2
    d3 = d1 - x3 * x3 - y3 * y3 + r3 * r3
    ab = a3 * b2 - a2 * b3

    if ab == 0 do
      # Collinear centers: the enclosing circle of the two farthest apart.
      [a, b, c]
      |> pairs()
      |> Enum.max_by(fn {p, q} -> elem(enclose_basis2(p, q), 2) end)
      |> then(fn {p, q} -> enclose_basis2(p, q) end)
    else
      xa = (b2 * d3 - b3 * d2) / (ab * 2) - x1
      xb = (b3 * c2 - b2 * c3) / ab
      ya = (a3 * d2 - a2 * d3) / (ab * 2) - y1
      yb = (a2 * c3 - a3 * c2) / ab
      aa = xb * xb + yb * yb - 1
      bb = 2 * (r1 + xa * xb + ya * yb)
      cc = xa * xa + ya * ya - r1 * r1

      r =
        cond do
          abs(aa) > 1.0e-6 -> -((bb + :math.sqrt(max(0, bb * bb - 4 * aa * cc))) / (2 * aa))
          bb != 0 -> -(cc / bb)
          true -> 0
        end

      {x1 + xa + xb * r, y1 + ya + yb * r, r}
    end
  end

  defp pairs([a, b, c]), do: [{a, b}, {a, c}, {b, c}]

  # d3's lcg (a = 1664525, c = 1013904223, m = 2^32, seed 1) driving a Fisher–Yates shuffle.
  defp shuffle(list) do
    {shuffled, _seed} =
      Enum.reduce(length(list)..1//-1, {List.to_tuple(list), 1}, fn m, {tuple, seed} ->
        seed = rem(1_664_525 * seed + 1_013_904_223, 4_294_967_296)
        i = trunc(seed / 4_294_967_296 * m)
        {swap(tuple, m - 1, i), seed}
      end)

    Tuple.to_list(shuffled)
  end

  defp swap(tuple, i, j) do
    a = elem(tuple, i)
    b = elem(tuple, j)
    tuple |> put_elem(i, b) |> put_elem(j, a)
  end

  # The root scaled by k and centered at {cx, cy}; children stored relative to their
  # parent's center made absolute.
  defp place(%Hierarchy{} = node, x, y, k) do
    kids =
      case node.children do
        [_ | _] = kids -> Enum.map(kids, &place(&1, x + (&1.x || 0) * k, y + (&1.y || 0) * k, k))
        other -> other
      end

    %{node | x: x, y: y, r: (node.r || 0) * k, children: kids}
  end
end
