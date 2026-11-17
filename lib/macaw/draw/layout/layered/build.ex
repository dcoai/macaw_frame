defmodule Macaw.Draw.Layout.Layered.Build do
  @moduledoc false
  # The layered pipeline (spec/08 §11, §13.2) over checked input: the graph normalized and
  # ranked per component, long edges split into dummies, ranks ordered, coordinates
  # assigned, edges routed, all in the top-to-bottom frame; then the frame turned to the
  # direction asked and the drawing translated to its margin.
  #
  # With `lanes` (swimlanes, §13), ordering runs over the whole graph grouped by lane, and
  # each lane's nodes are placed by Brandes–Köpf over that lane alone, offset into the
  # lane's band; without them each component is ordered and placed on its own and the
  # components sit side by side in the order of their first node.

  alias Macaw.Draw.Layout
  alias Macaw.Draw.Layout.Layered.{Order, Place, Rank, Route}
  alias Macaw.Draw.Shape.Curve

  @doc false
  # The drawing: `%{nodes, edges, lanes, width, height, crossings, bounded}`.
  #
  # `o` the checked options, `graph` a `Graph`, `sizes` the node boxes `{w, h}` in node
  # order, `labels` the edge label boxes or `nil` in edge order, `minlens` the edges' least
  # spans, `lanes` `nil` or `%{lanes: [%{id, label}], lane_of: [lane index]}`.
  @spec run(
          map(),
          Layout.Graph.t(),
          [{number(), number()}],
          [term()],
          [pos_integer()],
          map() | nil
        ) ::
          map()
  def run(o, graph, sizes, labels, minlens, lanes) do
    n = length(graph.ids)
    swap? = o.direction in [:lr, :rl]
    turn = fn {w, h} -> if swap?, do: {h, w}, else: {w, h} end

    labels =
      for {box, e} <- Enum.with_index(labels), box != nil, into: %{}, do: {e, turn.(box)}

    labeled? = map_size(labels) > 0
    minlens = if labeled?, do: Enum.map(minlens, &(&1 * 2)), else: minlens
    rank_sep = if labeled?, do: o.rank_sep / 2, else: o.rank_sep
    edges = graph.links
    norm = Rank.normalize(n, edges, minlens)
    components = Rank.components(n, norm.groups)
    pivots = o.simplex_pivots || max(1000, 10 * length(edges))
    {rank, bounded} = rank_all(components, norm.groups, o.ranker, pivots)

    sizes = Enum.map(sizes, turn)
    real = sizes |> Enum.with_index() |> Map.new(fn {{w, h}, v} -> {v, {w, h}} end)

    ctx =
      %{
        n: n,
        rank: rank,
        size: real,
        labels: labels,
        edge_sep: o.edge_sep,
        node_sep: o.node_sep,
        routing: o.routing,
        loops: Enum.map(norm.loops, fn e -> {e, elem(elem(List.to_tuple(edges), e), 0)} end)
      }
      |> dummies(norm.groups)

    lane_of = lanes && List.to_tuple(lanes.lane_of)
    group = groups(ctx, norm.groups, lane_of)

    {layers, crossings} = order(ctx, components, group, lanes, o.crossing_passes)
    {x, bands} = place(ctx, layers, group, lanes, o)
    ctx = Map.put(ctx, :x, x)
    xs = Route.xs(ctx)
    tracks = if o.routing == :orthogonal, do: Route.tracks(ctx, xs), else: {%{}, %{}}
    start = if lanes, do: o.header + o.lane_pad, else: 0
    {y, mid, bottom} = ranks_y(ctx, layers, rank_sep, tracks, start, o)
    ctx = Map.merge(ctx, %{y: y, mid: mid})
    routes = Route.routes(ctx, xs, tracks)

    bands =
      Enum.map(bands, fn band ->
        Map.merge(band, %{y0: 0, y1: bottom + if(lanes, do: o.lane_pad, else: 0)})
      end)

    assemble(ctx, graph, norm, layers, routes, bands, lanes, o)
    |> Map.merge(%{crossings: crossings, bounded: bounded})
  end

  defp rank_all(components, groups, ranker, pivots) do
    comp_of =
      for {nodes, c} <- Enum.with_index(components), v <- nodes, into: %{}, do: {v, c}

    by_comp = Enum.group_by(groups, &comp_of[&1.s])

    Enum.reduce(Enum.with_index(components), {%{}, false}, fn {nodes, c}, {rank, bounded} ->
      {r, b} = Rank.rank(nodes, Map.get(by_comp, c, []), ranker, pivots)
      {Map.merge(rank, r), bounded or b}
    end)
  end

  # Long edges split into dummies: each group of span k > 1 gets k − 1 dummies, one slot per
  # edge it holds, `edge_sep` wide, or the edge's label box at the label rank.
  defp dummies(ctx, groups) do
    init = %{
      chains: %{},
      dummies: %{},
      label_at: %{},
      slot: %{},
      next: ctx.n,
      rank: ctx.rank,
      size: ctx.size,
      segs: []
    }

    acc =
      groups
      |> Enum.with_index()
      |> Enum.reduce(init, fn {g, gi}, acc ->
        rs = acc.rank[g.s]
        span = acc.rank[g.t] - rs
        label_rank = if Enum.any?(g.edges, &Map.has_key?(ctx.labels, &1)), do: rs + div(span, 2)
        ids = Enum.to_list(acc.next..(acc.next + span - 2)//1)
        k = length(g.edges)

        {dummies, rank, size} =
          ids
          |> Enum.with_index(rs + 1)
          |> Enum.reduce({acc.dummies, acc.rank, acc.size}, fn {d, r}, {dummies, rank, size} ->
            at_label = r == label_rank

            slots =
              Enum.map(g.edges, fn e ->
                case {at_label, Map.get(ctx.labels, e)} do
                  {true, {lw, _}} -> {e, max(ctx.edge_sep, lw)}
                  _ -> {e, ctx.edge_sep}
                end
              end)

            h =
              if at_label,
                do: g.edges |> Enum.map(&elem(Map.get(ctx.labels, &1, {0, 0}), 1)) |> Enum.max(),
                else: 0

            w = slots |> Enum.map(&elem(&1, 1)) |> Enum.sum()

            {Map.put(dummies, d, %{group: gi, rank: r, slots: slots}), Map.put(rank, d, r),
             Map.put(size, d, {w, h})}
          end)

        chain = [g.s | ids] ++ [g.t]

        label_at =
          for e <- g.edges, Map.has_key?(ctx.labels, e), into: acc.label_at do
            {e, Enum.at(ids, label_rank - rs - 1)}
          end

        slot =
          g.edges
          |> Enum.with_index()
          |> Enum.reduce(acc.slot, fn {e, j}, s -> Map.put(s, e, {j, k}) end)

        segs =
          chain
          |> Enum.chunk_every(2, 1, :discard)
          |> Enum.reduce(acc.segs, fn [u, v], segs -> [{u, v, g.weight} | segs] end)

        %{
          acc
          | chains: Enum.reduce(g.edges, acc.chains, &Map.put(&2, &1, chain)),
            dummies: dummies,
            label_at: label_at,
            slot: slot,
            next: acc.next + max(span - 1, 0),
            rank: rank,
            size: size,
            segs: segs
        }
      end)

    segs = Enum.reverse(acc.segs)

    succs =
      segs
      |> Enum.reverse()
      |> Enum.reduce(%{}, fn {u, v, w}, m -> Map.update(m, u, [{v, w}], &[{v, w} | &1]) end)

    preds =
      segs
      |> Enum.reverse()
      |> Enum.reduce(%{}, fn {u, v, w}, m -> Map.update(m, v, [{u, w}], &[{u, w} | &1]) end)

    width = Map.new(acc.size, fn {v, {w, _}} -> {v, w} end)
    height = Map.new(acc.size, fn {v, {_, h}} -> {v, h} end)

    Map.merge(ctx, %{
      chains: acc.chains,
      dummies: acc.dummies,
      label_at: acc.label_at,
      slot: acc.slot,
      count: acc.next,
      rank: acc.rank,
      width: width,
      height: height,
      preds: preds,
      succs: succs,
      groups: List.to_tuple(groups)
    })
  end

  # Each node's lane group (§13.2): a real node's lane; a dummy at rank r of a group from
  # lane a to lane b is a's while r is at most the middle of the span, b's after.
  defp groups(_ctx, _groups, nil), do: %{}

  defp groups(ctx, _groups, lane_of) do
    groups = ctx.groups
    real = for v <- 0..(ctx.n - 1)//1, into: %{}, do: {v, elem(lane_of, v)}

    for {d, %{group: gi, rank: r}} <- ctx.dummies, into: real do
      g = elem(groups, gi)
      rs = ctx.rank[g.s]
      rt = ctx.rank[g.t]
      {d, if(r <= rs + (rt - rs) / 2, do: elem(lane_of, g.s), else: elem(lane_of, g.t))}
    end
  end

  defp dummy?(ctx), do: fn v -> v >= ctx.n end

  defp nodes_of(ctx, reals) do
    set = MapSet.new(reals)

    dummies =
      for {d, %{group: gi}} <- ctx.dummies,
          MapSet.member?(set, elem(ctx.groups, gi).s),
          do: d

    reals ++ Enum.sort(dummies)
  end

  defp order(ctx, components, _group, nil, passes) do
    {layers, crossings} =
      Enum.map_reduce(components, 0, fn comp, total ->
        g = %{
          nodes: nodes_of(ctx, comp),
          rank: ctx.rank,
          preds: ctx.preds,
          succs: ctx.succs,
          group: %{}
        }

        {layers, c} = Order.order(g, passes)
        {layers, total + c}
      end)

    {layers, crossings}
  end

  defp order(ctx, _components, group, _lanes, passes) do
    nodes = Enum.to_list(0..(ctx.n - 1)//1) ++ Enum.to_list(ctx.n..(ctx.count - 1)//1)
    g = %{nodes: nodes, rank: ctx.rank, preds: ctx.preds, succs: ctx.succs, group: group}
    {layers, c} = Order.order(g, passes)
    {[layers], c}
  end

  # x by Brandes–Köpf: per component side by side `node_sep` apart, or per lane in its band.
  defp place(ctx, components, _group, nil, o) do
    {x, _cursor} =
      Enum.reduce(components, {%{}, nil}, fn layers, {x, cursor} ->
        xs = Place.x(input(ctx, layers, ctx.preds, ctx.succs), o.align)
        {lo, hi} = extent(ctx, xs)
        shift = if cursor, do: cursor - lo, else: -lo
        {Map.merge(x, Map.new(xs, fn {v, xv} -> {v, xv + shift} end)), hi + shift + o.node_sep}
      end)

    {x, []}
  end

  defp place(ctx, [layers], group, lanes, o) do
    {x, bands, _cursor} =
      lanes.lanes
      |> Enum.with_index()
      |> Enum.reduce({%{}, [], 0}, fn {lane, li}, {x, bands, cursor} ->
        lane_layers = Enum.map(layers, fn layer -> Enum.filter(layer, &(group[&1] == li)) end)

        within = fn m ->
          Map.new(m, fn {v, ns} -> {v, Enum.filter(ns, &(group[elem(&1, 0)] == li))} end)
        end

        xs = Place.x(input(ctx, lane_layers, within.(ctx.preds), within.(ctx.succs)), o.align)

        {lo, hi} = if map_size(xs) == 0, do: {0, 0}, else: extent(ctx, xs)
        thick = max(o.lane_min, hi - lo + 2 * o.lane_pad)
        shift = cursor + (thick - (hi - lo)) / 2 - lo
        x = Map.merge(x, Map.new(xs, fn {v, xv} -> {v, xv + shift} end))
        band = %{id: lane.id, label: lane.label, x0: cursor, x1: cursor + thick}
        {x, [band | bands], cursor + thick + o.lane_sep}
      end)

    {x, Enum.reverse(bands)}
  end

  defp input(ctx, layers, preds, succs) do
    %{
      layers: layers,
      preds: preds,
      succs: succs,
      width: ctx.width,
      dummy?: dummy?(ctx),
      node_sep: ctx.node_sep,
      edge_sep: ctx.edge_sep
    }
  end

  defp extent(ctx, xs) do
    xs
    |> Enum.map(fn {v, x} -> {x - ctx.width[v] / 2, x + ctx.width[v] / 2} end)
    |> Enum.reduce(fn {a, b}, {lo, hi} -> {min(a, lo), max(b, hi)} end)
  end

  # y by rank bands: each band its tallest node thick, `rank_sep` (or the tracks' need)
  # between bands, a node at its band's center, start or end. Answers each node's y, each
  # channel's middle and the last band's end.
  defp ranks_y(ctx, layers, rank_sep, {_tracks, count}, start, o) do
    max_rank = ctx.rank |> Map.values() |> Enum.max(fn -> -1 end)
    nodes = layers |> List.flatten() |> List.flatten()
    by_rank = Enum.group_by(nodes, &ctx.rank[&1])

    thick =
      for r <- 0..max_rank//1, into: %{} do
        {r, by_rank |> Map.get(r, []) |> Enum.map(&ctx.height[&1]) |> Enum.max(fn -> 0 end)}
      end

    {tops, mid, bottom} =
      Enum.reduce(0..max_rank//1, {%{}, %{}, start}, fn r, {tops, mid, cursor} ->
        tops = Map.put(tops, r, cursor)
        band_end = cursor + thick[r]

        if r < max_rank do
          tracks = Map.get(count, r, 0)
          gap = max(rank_sep, if(tracks > 0, do: (tracks + 1) * ctx.edge_sep, else: 0))
          {tops, Map.put(mid, r, band_end + gap / 2), band_end + gap}
        else
          {tops, mid, band_end}
        end
      end)

    y =
      Map.new(nodes, fn v ->
        r = ctx.rank[v]
        h = ctx.height[v]

        {v,
         case o.rank_align do
           :center -> tops[r] + thick[r] / 2
           :start -> tops[r] + h / 2
           :end -> tops[r] + thick[r] - h / 2
         end}
      end)

    {y, mid, bottom}
  end

  # -- the drawing in the direction asked ---------------------------------------------------

  defp turn(:tb), do: fn {x, y} -> {x, y} end
  defp turn(:bt), do: fn {x, y} -> {x, -y} end
  defp turn(:lr), do: fn {x, y} -> {y, x} end
  defp turn(:rl), do: fn {x, y} -> {-y, x} end

  defp assemble(ctx, graph, norm, layers, routes, bands, lanes, o) do
    tf = turn(o.direction)
    swap? = o.direction in [:lr, :rl]
    ids = List.to_tuple(graph.ids)
    rows = graph.node_rows && List.to_tuple(graph.node_rows)
    links = List.to_tuple(graph.links)
    link_rows = List.to_tuple(graph.link_rows)

    orders =
      layers
      |> List.flatten()
      |> Enum.reject(dummy?(ctx))
      |> Enum.group_by(&ctx.rank[&1])
      |> Enum.flat_map(fn {_r, vs} ->
        vs |> Enum.sort_by(&{ctx.x[&1], &1}) |> Enum.with_index()
      end)
      |> Map.new()

    nodes =
      for v <- 0..(ctx.n - 1)//1 do
        {w, h} = ctx.size[v]
        {w, h} = if swap?, do: {h, w}, else: {w, h}
        {x, y} = tf.({ctx.x[v], ctx.y[v]})

        %{
          id: elem(ids, v),
          row: rows && elem(rows, v),
          x: x,
          y: y,
          width: w,
          height: h,
          rank: ctx.rank[v],
          order: orders[v]
        }
      end

    by_edge = Map.new(routes, &{&1.edge, &1})

    edges =
      for e <- 0..(tuple_size(links) - 1)//1 do
        {s, t, _w} = elem(links, e)
        route = Map.fetch!(by_edge, e)
        reversed = MapSet.member?(norm.reversed, e)
        points = Enum.map(route.points, tf)

        shape =
          case route.shape do
            {:cubic, ps} -> {:cubic, Enum.map(ps, tf)}
            other -> other
          end

        {points, shape} =
          if reversed, do: {Enum.reverse(points), flip(shape)}, else: {points, shape}

        label = route.label && tf.(route.label)
        label_box = Map.get(ctx.labels, e)

        label_box =
          label_box && if(swap?, do: {elem(label_box, 1), elem(label_box, 0)}, else: label_box)

        %{
          index: e,
          row: elem(link_rows, e),
          source: elem(ids, s),
          target: elem(ids, t),
          points: points,
          shape: shape,
          reversed: reversed,
          label: label,
          label_box: label_box
        }
      end

    lane_boxes =
      Enum.map(bands, fn band ->
        {ax, ay} = tf.({band.x0, band.y0})
        {bx, by} = tf.({band.x1, band.y1})
        {lx, ly} = tf.({(band.x0 + band.x1) / 2, o.header / 2})

        %{
          id: band.id,
          x0: min(ax, bx),
          y0: min(ay, by),
          x1: max(ax, bx),
          y1: max(ay, by),
          label_x: lx,
          label_y: ly
        }
      end)

    finish(nodes, edges, if(lanes, do: lane_boxes, else: []), o.margin)
  end

  defp flip({:cubic, ps}), do: {:cubic, Enum.reverse(ps)}
  defp flip(shape), do: shape

  # The drawing translated so its least x and y are the margin, the paths built.
  defp finish(nodes, edges, lanes, margin) do
    boxes =
      Enum.map(
        nodes,
        &{&1.x - &1.width / 2, &1.y - &1.height / 2, &1.x + &1.width / 2, &1.y + &1.height / 2}
      ) ++
        Enum.flat_map(edges, fn e -> Enum.map(e.points, fn {x, y} -> {x, y, x, y} end) end) ++
        Enum.flat_map(edges, fn
          %{label: {x, y}, label_box: {w, h}} -> [{x - w / 2, y - h / 2, x + w / 2, y + h / 2}]
          _ -> []
        end) ++
        Enum.map(lanes, &{&1.x0, &1.y0, &1.x1, &1.y1})

    {x0, y0, x1, y1} =
      case boxes do
        [] ->
          {0, 0, 0, 0}

        [first | rest] ->
          Enum.reduce(rest, first, fn {a, b, c, d}, {p, q, r, s} ->
            {min(a, p), min(b, q), max(c, r), max(d, s)}
          end)
      end

    dx = margin - x0
    dy = margin - y0
    move = fn {x, y} -> {x + dx, y + dy} end

    nodes = Enum.map(nodes, &%{&1 | x: &1.x + dx, y: &1.y + dy})

    edges =
      Enum.map(edges, fn e ->
        points = Enum.map(e.points, move)

        shape =
          case e.shape do
            {:cubic, ps} -> {:cubic, Enum.map(ps, move)}
            other -> other
          end

        e
        |> Map.merge(%{
          points: points,
          path: path(shape, points),
          label: e.label && move.(e.label)
        })
        |> Map.put(:end_angle, end_angle(points))
        |> Map.drop([:shape, :label_box])
      end)

    lanes =
      Enum.map(lanes, fn l ->
        %{
          l
          | x0: l.x0 + dx,
            x1: l.x1 + dx,
            y0: l.y0 + dy,
            y1: l.y1 + dy,
            label_x: l.label_x + dx,
            label_y: l.label_y + dy
        }
      end)

    %{
      nodes: nodes,
      edges: edges,
      lanes: lanes,
      width: x1 - x0 + 2 * margin,
      height: y1 - y0 + 2 * margin
    }
  end

  defp path(:basis, points), do: Curve.path(:basis, points, [])

  defp path({:cubic, [{ax, ay}, {bx, by}, {cx, cy}, {dx, dy}]}, _points),
    do: Layout.path([{:M, ax, ay}, {:C, bx, by, cx, cy, dx, dy}])

  defp path(:line, [{x, y} | rest]),
    do: Layout.path([{:M, x, y} | Enum.map(rest, fn {px, py} -> {:L, px, py} end)])

  defp path(:line, []), do: Layout.path([])

  # The bearing at the route's end, radians as SVG's rotate reads them (0 along +x, y down).
  defp end_angle(points) do
    case points |> Enum.reverse() |> Enum.dedup() do
      [{x1, y1}, {x0, y0} | _] -> :math.atan2(y1 - y0, x1 - x0)
      _ -> 0.0
    end
  end
end
