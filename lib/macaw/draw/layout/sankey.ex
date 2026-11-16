defmodule Macaw.Draw.Layout.Sankey do
  @moduledoc """
  Flow diagrams: the nodes and links of a directed weighted graph positioned so a link's
  width is its value (spec/08 §8), a port of d3-sankey.

      iex> alias Macaw.Draw.Layout.{Graph, Sankey}
      iex> {:ok, graph} = Graph.new(["a", "a"], ["b", "c"], [3, 1], nil, 0)
      iex> {:ok, sankey} = Sankey.new(size: {100, 40}, node_padding: 0)
      iex> laid = Sankey.compute(sankey, graph)
      iex> Enum.map(laid.nodes, &{&1.id, &1.layer, &1.y1 - &1.y0})
      [{"a", 0, 40.0}, {"b", 1, 30.0}, {"c", 1, 10.0}]

  Options (§8.1), checked by `new/1`:

  | Option | Type | Default |
  |---|---|---|
  | `size` | `{w, h}` | `{400, 300}` |
  | `node_width` | non-negative number | `24` |
  | `node_padding` | non-negative number | `8` |
  | `iterations` | non-negative integer | `6` |
  | `node_align` | one of `alignments/0`, an atom or its spelling | `:justify` |
  | `link_sort` | function of two links answering a boolean, or `nil` | `nil` |

  `compute/2` gives every node its value (the greater of its outgoing and incoming
  totals), its depth and height (longest paths from a source and to a sink), its column
  by the alignment, and its rectangle; one scale sizes nodes and links alike, and
  `iterations` relaxation passes move nodes toward straight ribbons with collisions
  resolved. A cycle never settles: the walk stops after as many rounds as there are nodes,
  and `cyclic?/1` says it did. This is visualize's `Visualize.Layout.Sankey` over a `Graph`,
  with `Visualize.Chart.Transform.Layout` `sankey/3` and `sankey_link/1`, answering IR paths.
  """

  alias Macaw.Draw.IR.Path
  alias Macaw.Draw.Layout
  alias Macaw.Draw.Layout.Graph

  @alignments [:left, :right, :center, :justify]

  defstruct size: {400, 300},
            node_width: 24,
            node_padding: 8,
            iterations: 6,
            node_align: :justify,
            link_sort: nil,
            nodes: [],
            links: [],
            cyclic: false

  @typedoc "A node alignment."
  @type alignment :: :left | :right | :center | :justify

  @typedoc """
  A laid-out node: `source_links` and `target_links` are the positions of its links in
  `links`, in the settled order.
  """
  @type sankey_node :: %{
          index: non_neg_integer(),
          id: term(),
          row: non_neg_integer() | nil,
          depth: non_neg_integer(),
          height: non_neg_integer(),
          layer: non_neg_integer(),
          value: number(),
          source_links: [non_neg_integer()],
          target_links: [non_neg_integer()],
          x0: number(),
          x1: number(),
          y0: number(),
          y1: number()
        }

  @typedoc "A laid-out link, its node snapshots carrying their positions."
  @type sankey_link :: %{
          index: non_neg_integer(),
          row: non_neg_integer(),
          source: term(),
          target: term(),
          value: number(),
          source_index: non_neg_integer(),
          target_index: non_neg_integer(),
          source_node: map(),
          target_node: map(),
          y0: number(),
          y1: number(),
          width: number()
        }

  @type t :: %__MODULE__{
          size: {number(), number()},
          node_width: number(),
          node_padding: number(),
          iterations: non_neg_integer(),
          node_align: alignment(),
          link_sort: (map(), map() -> boolean()) | nil,
          nodes: [sankey_node()],
          links: [sankey_link()],
          cyclic: boolean()
        }

  @doc "The node alignments: `[:left, :right, :center, :justify]`."
  @spec alignments() :: [alignment()]
  def alignments, do: @alignments

  @doc "`new/1` with every option at its default."
  @spec new() :: {:ok, t()}
  def new, do: new([])

  @doc "The layout of `opts` (§8.1): `{:ok, sankey}` or `{:error, faults}`."
  @spec new(keyword() | map()) :: {:ok, t()} | Layout.error()
  def new(opts) do
    schema = [
      {:size, {400, 300}, :size},
      {:node_width, 24, :non_negative_number},
      {:node_padding, 8, :non_negative_number},
      {:iterations, 6, :non_negative_integer},
      {:node_align, :justify, {:member, @alignments}},
      {:link_sort, nil, {:nil_or, {:function, 2}}}
    ]

    with {:ok, values} <- Layout.check(opts, schema), do: {:ok, struct(__MODULE__, values)}
  end

  @doc """
  The flow diagram of `graph` (§8.2): the layout with `nodes` in node order and `links` in
  input order. `link_sort`, when given, is called with two links as
  `%{index, source, target, value}`, the ids of their ends.
  """
  @spec compute(t(), Graph.t()) :: t() | Layout.error()
  def compute(%__MODULE__{} = sankey, %Graph{} = graph) do
    g =
      sankey
      |> build(graph)
      |> depths()
      |> heights()
      |> columns()
      |> breadths()
      |> relax()
      |> link_breadths()

    %{sankey | nodes: output_nodes(g), links: output_links(g), cyclic: g.cyclic}
  end

  def compute(sankey, graph), do: Layout.types([{sankey, {:layout, __MODULE__}}, {graph, :graph}])

  @doc "Whether the depth walk of a computed layout stopped on a cycle (§8.2)."
  @spec cyclic?(t()) :: boolean() | Layout.error()
  def cyclic?(%__MODULE__{cyclic: cyclic}), do: cyclic
  def cyclic?(sankey), do: Layout.types([{sankey, {:layout, __MODULE__}}])

  @doc "The nodes of a computed layout grouped by ascending layer (§8.3)."
  @spec nodes_by_layer(t()) :: [[sankey_node()]] | Layout.error()
  def nodes_by_layer(%__MODULE__{nodes: nodes}) do
    nodes |> Enum.group_by(& &1.layer) |> Enum.sort() |> Enum.map(&elem(&1, 1))
  end

  def nodes_by_layer(sankey), do: Layout.types([{sankey, {:layout, __MODULE__}}])

  @doc """
  The ribbon of a laid-out link (§8.3): a move to `{source.x1, y0}`, a cubic to
  `{target.x0, y1}` with both control points at the midpoint x, a line down by `width`, a
  cubic back, closed.
  """
  @spec link_path(sankey_link()) :: Path.t() | Layout.error()
  def link_path(%{source_node: %{x1: x0}, target_node: %{x0: x1}, y0: y0, y1: y1, width: w})
      when is_number(x0) and is_number(x1) and is_number(y0) and is_number(y1) and is_number(w) do
    xi = (x0 + x1) / 2

    Layout.path([
      {:M, x0, y0},
      {:C, xi, y0, xi, y1, x1, y1},
      {:L, x1, y1 + w},
      {:C, xi, y1 + w, xi, y0 + w, x0, y0 + w},
      :Z
    ])
  end

  def link_path(link), do: Layout.types([{link, :link}])

  @doc """
  The columns of a computed layout (§8.3). `:nodes`: one row per node in node order,
  `"row"`, `"id"`, `"index"`, `"depth"`, `"height"`, `"layer"`, `"value"`, `"x0"`, `"x1"`,
  `"y0"`, `"y1"`. `:links`: one row per link in input order, `"row"`, `"source"`,
  `"target"`, `"value"`, `"width"`, `"x0"` (the source's right edge), `"y0"`, `"x1"` (the
  target's left edge), `"y1"`, `"path"`.
  """
  @spec columns(t(), atom() | String.t()) :: %{String.t() => [term()]} | Layout.error()
  def columns(%__MODULE__{nodes: nodes, links: links}, output)
      when is_atom(output) or is_binary(output) do
    case Layout.spell(output, [:nodes, :links]) do
      {:ok, :nodes} ->
        fields = ~w(row id index depth height layer value x0 x1 y0 y1)a
        Map.new(fields, fn f -> {Atom.to_string(f), Enum.map(nodes, &Map.fetch!(&1, f))} end)

      {:ok, :links} ->
        %{
          "row" => Enum.map(links, & &1.row),
          "source" => Enum.map(links, & &1.source),
          "target" => Enum.map(links, & &1.target),
          "value" => Enum.map(links, & &1.value),
          "width" => Enum.map(links, & &1.width),
          "x0" => Enum.map(links, & &1.source_node.x1),
          "y0" => Enum.map(links, & &1.y0),
          "x1" => Enum.map(links, & &1.target_node.x0),
          "y1" => Enum.map(links, & &1.y1),
          "path" => Enum.map(links, &link_path/1)
        }

      :error ->
        {:error, [{[:output], {:unknown, :output, output}}]}
    end
  end

  def columns(sankey, output),
    do: Layout.types([{sankey, {:layout, __MODULE__}}, {output, :spelling}])

  # -- the layout -------------------------------------------------------------------------
  #
  # The state `g` holds `nodes` and `links` as maps from their positions, `order` the node
  # positions in node order, `columns` the node positions of each column, and `py` the
  # effective padding. A node's `source_links` and `target_links` are link positions, in
  # the vertical order the layout settles on.

  defp build(sankey, graph) do
    links =
      graph.links
      |> Enum.with_index()
      |> Map.new(fn {{s, t, v}, i} ->
        {i, %{index: i, source: s, target: t, value: v, width: 0, y0: 0, y1: 0}}
      end)

    by_source = Enum.group_by(Map.values(links), & &1.source, & &1.index)
    by_target = Enum.group_by(Map.values(links), & &1.target, & &1.index)
    ids = List.to_tuple(graph.ids)
    rows = if graph.node_rows, do: List.to_tuple(graph.node_rows), else: nil
    n = tuple_size(ids)

    nodes =
      Map.new(0..(n - 1)//1, fn i ->
        outs = sort_links(Map.get(by_source, i, []), links, sankey.link_sort, ids)
        ins = sort_links(Map.get(by_target, i, []), links, sankey.link_sort, ids)

        {i,
         %{
           index: i,
           id: elem(ids, i),
           row: if(rows, do: elem(rows, i), else: nil),
           value: max(sum(outs, links), sum(ins, links)),
           source_links: outs,
           target_links: ins,
           depth: 0,
           height: 0,
           layer: 0,
           x0: 0,
           x1: 0,
           y0: 0,
           y1: 0
         }}
      end)

    %{
      sankey: sankey,
      order: Enum.to_list(0..(n - 1)//1),
      nodes: nodes,
      links: links,
      link_rows: graph.link_rows,
      columns: [],
      py: 0,
      cyclic: false
    }
  end

  defp sum(indices, links), do: Enum.reduce(indices, 0, &(links[&1].value + &2))

  defp sort_links(indices, _links, nil, _ids), do: Enum.sort(indices)

  defp sort_links(indices, links, sort_fn, ids) do
    as_link = fn i ->
      l = links[i]
      %{index: i, source: elem(ids, l.source), target: elem(ids, l.target), value: l.value}
    end

    Enum.sort(indices, fn a, b -> sort_fn.(as_link.(a), as_link.(b)) end)
  end

  # Longest paths (d3's computeNodeDepths and computeNodeHeights). d3 walks frontiers, a
  # node keeping the round it was last reached in, so its depth is the longest path to it;
  # a cycle never settles, and the walk stops after as many rounds as there are nodes,
  # every node a cycle reaches keeping that count. The same answer in work linear in the
  # graph: nodes taken in topological order (Kahn's), each one more than its deepest
  # predecessor; the nodes no order reaches are those a cycle reaches, at the count.
  defp depths(g) do
    {g, cyclic} = longest(g, :depth, :target_links, :source_links, & &1.target)
    %{g | cyclic: cyclic}
  end

  defp heights(g) do
    {g, _cyclic} = longest(g, :height, :source_links, :target_links, & &1.source)
    g
  end

  defp longest(g, field, in_field, out_field, next) do
    n = map_size(g.nodes)
    pending = Map.new(g.nodes, fn {i, node} -> {i, length(node[in_field])} end)
    ready = for i <- g.order, pending[i] == 0, do: i
    levels = Map.new(ready, &{&1, 0})
    {levels, pending, done} = kahn(ready, g, out_field, next, pending, levels, 0)

    nodes =
      Map.new(g.nodes, fn {i, node} ->
        {i, Map.put(node, field, if(pending[i] == 0, do: levels[i], else: n))}
      end)

    {%{g | nodes: nodes}, done < n}
  end

  defp kahn([], _g, _out_field, _next, pending, levels, done), do: {levels, pending, done}

  defp kahn([i | rest], g, out_field, next, pending, levels, done) do
    level = levels[i] + 1

    {ready, pending, levels} =
      Enum.reduce(g.nodes[i][out_field], {rest, pending, levels}, fn li,
                                                                     {ready, pending, levels} ->
        j = next.(g.links[li])
        levels = Map.update(levels, j, level, &max(&1, level))
        left = pending[j] - 1
        pending = Map.put(pending, j, left)
        if left == 0, do: {[j | ready], pending, levels}, else: {ready, pending, levels}
      end)

    kahn(ready, g, out_field, next, pending, levels, done + 1)
  end

  # d3's computeNodeLayers: the alignment picks a column in 0..L for every node.
  defp columns(%{sankey: sankey} = g) do
    {width, height} = sankey.size
    x = (g.nodes |> Map.values() |> Enum.map(& &1.depth) |> Enum.max(fn -> 0 end)) + 1
    kx = if x > 1, do: (width - sankey.node_width) / (x - 1), else: 0

    nodes =
      Map.new(g.nodes, fn {i, node} ->
        column = node |> align(sankey.node_align, x, g) |> floor() |> max(0) |> min(x - 1)
        x0 = column * kx
        {i, %{node | layer: column, x0: x0, x1: x0 + sankey.node_width}}
      end)

    columns =
      g.order
      |> Enum.group_by(&nodes[&1].layer)
      |> Enum.sort()
      |> Enum.map(&elem(&1, 1))

    largest = columns |> Enum.map(&length/1) |> Enum.max(fn -> 1 end)

    py =
      if largest > 1,
        do: min(sankey.node_padding, height / (largest - 1)),
        else: sankey.node_padding

    %{g | nodes: nodes, columns: columns, py: py}
  end

  defp align(node, :left, _x, _g), do: node.depth
  defp align(node, :right, x, _g), do: x - 1 - node.height
  defp align(%{source_links: []}, :justify, x, _g), do: x - 1
  defp align(node, :justify, _x, _g), do: node.depth
  defp align(%{target_links: [_ | _]} = node, :center, _x, _g), do: node.depth
  defp align(%{source_links: []}, :center, _x, _g), do: 0

  defp align(node, :center, _x, g) do
    (node.source_links |> Enum.map(&g.nodes[g.links[&1].target].depth) |> Enum.min()) - 1
  end

  # d3's initializeNodeBreadths: one scale `ky` for every column, so a link's width is its
  # share of its node; each column then centered vertically.
  defp breadths(%{sankey: sankey, py: py} = g) do
    {_width, height} = sankey.size

    ky =
      g.columns
      |> Enum.map(fn column ->
        total = Enum.reduce(column, 0, &(g.nodes[&1].value + &2))
        if total > 0, do: (height - (length(column) - 1) * py) / total, else: nil
      end)
      |> Enum.reject(&is_nil/1)
      |> Enum.min(fn -> 0 end)

    Enum.reduce(g.columns, g, fn column, g ->
      {g, y} =
        Enum.reduce(column, {g, 0}, fn i, {g, y} ->
          node = g.nodes[i]
          y1 = y + node.value * ky

          links =
            Enum.reduce(node.source_links, g.links, fn li, links ->
              put_in(links, [li, :width], links[li].value * ky)
            end)

          {%{g | nodes: Map.put(g.nodes, i, %{node | y0: y, y1: y1}), links: links}, y1 + py}
        end)

      gap = (height - y + py) / (length(column) + 1)

      column
      |> Enum.with_index(1)
      |> Enum.reduce(g, fn {i, k}, g -> shift(g, i, gap * k) end)
      |> reorder_links(column)
    end)
  end

  defp shift(g, i, dy), do: update_in(g, [:nodes, i], &%{&1 | y0: &1.y0 + dy, y1: &1.y1 + dy})

  # Without a link_sort, links leave and enter a node in the vertical order of the node at
  # their other end (ties by input index).
  defp reorder_links(%{sankey: %{link_sort: nil}} = g, nodes) do
    Enum.reduce(nodes, g, fn i, g ->
      update_in(g, [:nodes, i], fn node ->
        %{
          node
          | source_links: Enum.sort_by(node.source_links, &{g.nodes[g.links[&1].target].y0, &1}),
            target_links: Enum.sort_by(node.target_links, &{g.nodes[g.links[&1].source].y0, &1})
        }
      end)
    end)
  end

  defp reorder_links(g, _nodes), do: g

  # d3's reorderNodeLinks: after a node moves, the links of its neighbors are re-sorted.
  defp reorder_node_links(%{sankey: %{link_sort: nil}} = g, i) do
    node = g.nodes[i]
    sources = Enum.map(node.target_links, &g.links[&1].source)
    targets = Enum.map(node.source_links, &g.links[&1].target)
    reorder_links(g, Enum.uniq(sources ++ targets))
  end

  defp reorder_node_links(g, _i), do: g

  # The columns are held by index while they relax, so a column re-sorted by its
  # collisions is put back in constant time whatever the number of columns.
  defp relax(%{sankey: %{iterations: iterations}} = g) do
    count = length(g.columns)
    g = %{g | columns: g.columns |> Enum.with_index() |> Map.new(fn {c, i} -> {i, c} end)}

    g =
      Enum.reduce(0..(iterations - 1)//1, g, fn i, g ->
        alpha = :math.pow(0.99, i)
        beta = max(1 - alpha, (i + 1) / iterations)

        g
        |> sweep((count - 2)..0//-1, :source_links, &source_top/3, alpha, beta)
        |> sweep(1..(count - 1)//1, :target_links, &target_top/3, alpha, beta)
      end)

    %{g | columns: Enum.map(0..(count - 1)//1, &g.columns[&1])}
  end

  # One sweep over the columns at `indices`: every node of a column pulled along its
  # `links_field`, then the column's collisions resolved.
  defp sweep(g, indices, links_field, ideal, alpha, beta) do
    Enum.reduce(indices, g, fn ci, g ->
      column = g.columns[ci]

      column
      |> Enum.reduce(g, fn i, g -> pull(g, i, links_field, ideal, alpha) end)
      |> resolve_collisions(ci, column, beta)
    end)
  end

  # Moves a node toward the value-weighted mean of the y0 each of its links would want.
  defp pull(g, i, links_field, ideal, alpha) do
    node = g.nodes[i]

    {y, w} =
      Enum.reduce(node[links_field], {0, 0}, fn li, {y, w} ->
        link = g.links[li]
        {source, target} = {g.nodes[link.source], g.nodes[link.target]}
        v = link.value * (target.layer - source.layer)
        {y + ideal.(g, source, target) * v, w + v}
      end)

    if w > 0,
      do: g |> shift(i, (y / w - node.y0) * alpha) |> reorder_node_links(i),
      else: g
  end

  # The target y0 that would make the link from source to target straight (d3 targetTop).
  defp target_top(g, source, target) do
    y = source.y0 - (length(source.source_links) - 1) * g.py / 2

    y =
      source.source_links
      |> Enum.take_while(&(g.links[&1].target != target.index))
      |> Enum.reduce(y, &(&2 + g.links[&1].width + g.py))

    target.target_links
    |> Enum.take_while(&(g.links[&1].source != source.index))
    |> Enum.reduce(y, &(&2 - g.links[&1].width))
  end

  defp source_top(g, source, target) do
    y = target.y0 - (length(target.target_links) - 1) * g.py / 2

    y =
      target.target_links
      |> Enum.take_while(&(g.links[&1].source != source.index))
      |> Enum.reduce(y, &(&2 + g.links[&1].width + g.py))

    source.source_links
    |> Enum.take_while(&(g.links[&1].target != target.index))
    |> Enum.reduce(y, &(&2 - g.links[&1].width))
  end

  # d3's resolveCollisions: sort the column by y0, push apart outward from the middle node,
  # then back in from the bottom and the top of the diagram.
  defp resolve_collisions(%{sankey: sankey, py: py} = g, ci, column, beta) do
    {_width, height} = sankey.size
    sorted = Enum.sort_by(column, &{g.nodes[&1].y0, &1})
    middle = div(length(sorted), 2)
    subject = g.nodes[Enum.at(sorted, middle)]

    g
    |> push_up(Enum.take(sorted, middle), subject.y0 - py, beta)
    |> push_down(Enum.drop(sorted, middle + 1), subject.y1 + py, beta)
    |> push_up(sorted, height, beta)
    |> push_down(sorted, 0, beta)
    |> Map.update!(:columns, &Map.put(&1, ci, sorted))
  end

  defp push_down(g, column, y, beta) do
    {g, _} =
      Enum.reduce(column, {g, y}, fn i, {g, y} ->
        dy = (y - g.nodes[i].y0) * beta
        g = if dy > 1.0e-6, do: shift(g, i, dy), else: g
        {g, g.nodes[i].y1 + g.py}
      end)

    g
  end

  defp push_up(g, column, y, beta) do
    {g, _} =
      column
      |> Enum.reverse()
      |> Enum.reduce({g, y}, fn i, {g, y} ->
        dy = (g.nodes[i].y1 - y) * beta
        g = if dy > 1.0e-6, do: shift(g, i, -dy), else: g
        {g, g.nodes[i].y0 - g.py}
      end)

    g
  end

  # Link tops: the running offset from the top of the source node (y0) and of the target
  # node (y1), in the settled link order.
  defp link_breadths(g) do
    links =
      Enum.reduce(g.nodes, g.links, fn {_i, node}, links ->
        {links, _} =
          Enum.reduce(node.source_links, {links, node.y0}, fn li, {links, y} ->
            {put_in(links, [li, :y0], y), y + links[li].width}
          end)

        {links, _} =
          Enum.reduce(node.target_links, {links, node.y0}, fn li, {links, y} ->
            {put_in(links, [li, :y1], y), y + links[li].width}
          end)

        links
      end)

    %{g | links: links}
  end

  defp output_nodes(g), do: Enum.map(g.order, &g.nodes[&1])

  defp output_links(g) do
    snapshot = fn node -> Map.take(node, [:index, :id, :layer, :value, :x0, :x1, :y0, :y1]) end

    g.link_rows
    |> Enum.with_index()
    |> Enum.map(fn {row, i} ->
      link = g.links[i]
      source = g.nodes[link.source]
      target = g.nodes[link.target]

      %{
        index: i,
        row: row,
        source: source.id,
        target: target.id,
        value: link.value,
        source_index: source.index,
        target_index: target.index,
        source_node: snapshot.(source),
        target_node: snapshot.(target),
        y0: link.y0,
        y1: link.y1,
        width: link.width
      }
    end)
  end
end
