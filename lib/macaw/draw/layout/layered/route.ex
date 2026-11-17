defmodule Macaw.Draw.Layout.Layered.Route do
  @moduledoc false
  # Edge routing (spec/08 §11.7), in the top-to-bottom frame the layout is computed in.
  # Every route starts and ends on its node's boundary.
  #
  # - `:polyline`: the boundary point at the source, each dummy's center, the boundary point
  #   at the target; `:spline` the same points through the clamped uniform B-spline.
  # - `:orthogonal`: distinct ports spread across a node's rank-facing sides, ordered by
  #   the cross-axis position of the next waypoint; between two ranks a route that must
  #   move across runs on a track of that channel, tracks given by interval-graph coloring
  #   (spans sorted by their left end, ties by edge order, each to the first free track).
  # - Self-loops leave the trailing side (right) at a third of the node's height and
  #   re-enter at two thirds, `node_sep / 2` beyond it, each further loop on the node an
  #   `edge_sep` further out.
  # - Parallel edges of one merged group run `edge_sep` apart, in edge order.
  #
  # A **route** is `%{edge, points, shape, label}`: `points` in the laid-out direction
  # (source rank to target rank), `shape` `:line` (the points joined), `:basis` (through
  # the B-spline) or `{:cubic, [p0, c1, c2, p3]}` (a self-loop's one cubic).

  @eps 1.0e-9

  @doc false
  # The out- and in-port x of every edge at its real endpoints under `:orthogonal`, and the
  # x of every waypoint along each edge: `%{edge => [x]}`, one x per rank the edge crosses.
  @spec xs(map()) :: %{integer() => [number()]}
  def xs(ctx) do
    ports = if ctx.routing == :orthogonal, do: ports(ctx), else: %{}

    Map.new(ctx.chains, fn {e, chain} ->
      [s | _] = chain
      t = List.last(chain)
      inner = chain |> Enum.drop(1) |> Enum.drop(-1)
      mids = Enum.map(inner, &(ctx.x[&1] + offset(ctx, e, &1)))

      first = Map.get(ports, {:out, e}, ctx.x[s] + end_offset(ctx, e, s))
      last = Map.get(ports, {:in, e}, ctx.x[t] + end_offset(ctx, e, t))
      {e, [first | mids] ++ [last]}
    end)
  end

  # Ports: on each real node, its leaving edges spread across its bottom and its entering
  # edges across its top, ordered by the next (or previous) waypoint's x, ties by edge.
  defp ports(ctx) do
    {outs, ins} =
      ctx.chains
      |> Enum.sort()
      |> Enum.reduce({%{}, %{}}, fn {e, chain}, {outs, ins} ->
        [s, next | _] = chain
        [t, prev | _] = Enum.reverse(chain)
        nx = ctx.x[next] + if(next == t, do: end_offset(ctx, e, t), else: offset(ctx, e, next))
        px = ctx.x[prev] + if(prev == s, do: end_offset(ctx, e, s), else: offset(ctx, e, prev))

        {Map.update(outs, s, [{nx, e}], &[{nx, e} | &1]),
         Map.update(ins, t, [{px, e}], &[{px, e} | &1])}
      end)

    spread(outs, :out, ctx) |> Map.merge(spread(ins, :in, ctx))
  end

  defp spread(by_node, side, ctx) do
    for {v, list} <- by_node,
        k = length(list),
        {{_x, e}, j} <- list |> Enum.sort() |> Enum.with_index(),
        into: %{} do
      w = ctx.width[v]
      {{side, e}, ctx.x[v] - w / 2 + (j + 1) * w / (k + 1)}
    end
  end

  # An edge's offset at a dummy: the center of its slot among its group's slots.
  defp offset(ctx, e, d) do
    %{slots: slots} = Map.fetch!(ctx.dummies, d)
    {before, [{^e, width} | _]} = Enum.split_while(slots, fn {f, _} -> f != e end)
    total = slots |> Enum.map(&elem(&1, 1)) |> Enum.sum()
    -total / 2 + Enum.sum(Enum.map(before, &elem(&1, 1))) + width / 2
  end

  # An edge's offset at a real endpoint: parallel edges `edge_sep` apart around the center,
  # within the node's width.
  defp end_offset(ctx, e, v) do
    {j, k} = Map.fetch!(ctx.slot, e)
    o = (j - (k - 1) / 2) * ctx.edge_sep
    half = ctx.width[v] / 2
    max(-half, min(half, o))
  end

  @doc false
  # The tracks of every channel under `:orthogonal`: `{tracks, count}`, `tracks` a map from
  # `{edge, channel}` to its track and `count` a map from channel to its number of tracks.
  @spec tracks(map(), %{integer() => [number()]}) :: {map(), %{integer() => pos_integer()}}
  def tracks(ctx, xs) do
    spans =
      for {e, chain} <- ctx.chains,
          {[xa, xb], i} <-
            xs |> Map.fetch!(e) |> Enum.chunk_every(2, 1, :discard) |> Enum.with_index(),
          abs(xa - xb) > @eps,
          do: {ctx.rank[hd(chain)] + i, {min(xa, xb), max(xa, xb), e}}

    spans
    |> Enum.group_by(&elem(&1, 0), &elem(&1, 1))
    |> Enum.reduce({%{}, %{}}, fn {channel, list}, {tracks, count} ->
      {assigned, n} = color(Enum.sort_by(list, fn {left, _right, e} -> {left, e} end))

      {Enum.reduce(assigned, tracks, fn {e, t}, acc -> Map.put(acc, {e, channel}, t) end),
       Map.put(count, channel, n)}
    end)
  end

  # Interval-graph coloring: each span to the first track whose last span ends before it.
  defp color(spans) do
    {assigned, ends} =
      Enum.reduce(spans, {[], []}, fn {left, right, e}, {assigned, ends} ->
        case Enum.find_index(ends, &(&1 < left - @eps)) do
          nil -> {[{e, length(ends)} | assigned], ends ++ [right]}
          t -> {[{e, t} | assigned], List.replace_at(ends, t, right)}
        end
      end)

    {assigned, length(ends)}
  end

  @doc false
  # The route of every proper edge and every self-loop, given the waypoints' x, the tracks,
  # and each node's `y`, `height` and the channels' middle `mid`.
  @spec routes(map(), %{integer() => [number()]}, {map(), map()}) :: [map()]
  def routes(ctx, xs, {tracks, count}) do
    proper =
      for {e, chain} <- Enum.sort(ctx.chains) do
        points =
          case ctx.routing do
            :orthogonal -> orthogonal(ctx, e, chain, Map.fetch!(xs, e), tracks, count)
            _other -> polyline(ctx, e, chain, Map.fetch!(xs, e))
          end

        shape = if ctx.routing == :spline, do: :basis, else: :line
        %{edge: e, points: points, shape: shape, label: label(ctx, e)}
      end

    proper ++ loops(ctx)
  end

  defp label(ctx, e) do
    case Map.fetch(ctx.label_at, e) do
      {:ok, d} -> {ctx.x[d] + offset(ctx, e, d), ctx.y[d]}
      :error -> nil
    end
  end

  defp polyline(ctx, _e, chain, xs) do
    [s | _] = chain
    t = List.last(chain)
    pts = Enum.zip(xs, Enum.map(chain, &ctx.y[&1]))
    [{sx, sy} | _] = pts
    [{tx, ty} | _] = Enum.reverse(pts)
    [next | _] = tl(pts)
    [prev | _] = tl(Enum.reverse(pts))
    inner = pts |> Enum.drop(1) |> Enum.drop(-1)
    [boundary(ctx, s, {sx, sy}, next) | inner] ++ [boundary(ctx, t, {tx, ty}, prev)]
  end

  # Where the ray from `origin`, inside the node's box, toward `toward` leaves the box.
  defp boundary(ctx, v, {ox, oy} = origin, {px, py}) do
    {dx, dy} = {px - ox, py - oy}
    hw = ctx.width[v] / 2
    hh = ctx.height[v] / 2
    {cx, cy} = {ctx.x[v], ctx.y[v]}

    ts =
      [
        if(dx > @eps, do: (cx + hw - ox) / dx),
        if(dx < -@eps, do: (cx - hw - ox) / dx),
        if(dy > @eps, do: (cy + hh - oy) / dy),
        if(dy < -@eps, do: (cy - hh - oy) / dy)
      ]
      |> Enum.reject(&is_nil/1)

    case ts do
      [] -> origin
      ts -> {ox + Enum.min(ts) * dx, oy + Enum.min(ts) * dy}
    end
  end

  defp orthogonal(ctx, e, chain, xs, tracks, count) do
    [s | _] = chain
    t = List.last(chain)
    r0 = ctx.rank[s]
    start = {hd(xs), ctx.y[s] + ctx.height[s] / 2}
    finish = {List.last(xs), ctx.y[t] - ctx.height[t] / 2}

    middle =
      xs
      |> Enum.chunk_every(2, 1, :discard)
      |> Enum.with_index()
      |> Enum.flat_map(fn {[xa, xb], i} ->
        channel = r0 + i

        if abs(xa - xb) > @eps do
          n = Map.fetch!(count, channel)
          track = Map.fetch!(tracks, {e, channel})
          ty = ctx.mid[channel] + (track - (n - 1) / 2) * ctx.edge_sep
          [{xa, ty}, {xb, ty}]
        else
          []
        end
      end)

    simplify([start | middle] ++ [finish])
  end

  # Consecutive duplicates and collinear middle points removed.
  defp simplify(points) do
    points
    |> Enum.dedup_by(fn {x, y} -> {Float.round(x * 1.0, 9), Float.round(y * 1.0, 9)} end)
    |> drop_collinear()
  end

  defp drop_collinear([a, b, c | rest]) do
    if collinear?(a, b, c),
      do: drop_collinear([a, c | rest]),
      else: [a | drop_collinear([b, c | rest])]
  end

  defp drop_collinear(short), do: short

  defp collinear?({ax, ay}, {bx, by}, {cx, cy}) do
    (abs(ax - bx) < @eps and abs(bx - cx) < @eps) or (abs(ay - by) < @eps and abs(by - cy) < @eps)
  end

  # Self-loops on the trailing side, stacked outward in edge order per node.
  defp loops(ctx) do
    {routes, _count} =
      Enum.map_reduce(ctx.loops, %{}, fn {e, v}, seen ->
        k = Map.get(seen, v, 0)
        ext = ctx.node_sep / 2 + k * ctx.edge_sep
        right = ctx.x[v] + ctx.width[v] / 2
        top = ctx.y[v] - ctx.height[v] / 2
        y0 = top + ctx.height[v] / 3
        y1 = top + 2 * ctx.height[v] / 3
        points = [{right, y0}, {right + ext, y0}, {right + ext, y1}, {right, y1}]
        c = right + 4 * ext / 3

        shape =
          if ctx.routing == :orthogonal,
            do: :line,
            else: {:cubic, [{right, y0}, {c, y0}, {c, y1}, {right, y1}]}

        label =
          case Map.get(ctx.labels, e) do
            nil -> nil
            {lw, _lh} -> {right + ext + lw / 2, (y0 + y1) / 2}
          end

        {%{edge: e, points: points, shape: shape, label: label}, Map.put(seen, v, k + 1)}
      end)

    routes
  end
end
