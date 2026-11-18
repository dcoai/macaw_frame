# 08 — Drawing: layouts {#frame-draw-layouts}

`Macaw.Draw.Layout.*` assigns positions to things that have no position of their own: the nodes of a hierarchy, the nodes and links of a network, the cells of a hexagonal binning, and, for the second cut's diagrams, the nodes and routed edges of a layered graph, the lanes of a sequence diagram, swimlanes, a Gantt chart's time grid and a radial tree. It is visualize's spec/06 (D-14, D-41 to D-44, D-132) with the layout half of its chart pipeline (`Visualize.Chart.Transform.Layout`, spec/14 §5.4.2 and §5.4.3, D-62, D-70, D-110), adapted to Macaw:

- **Every layout is a pure function** of its options and its input. `Macaw.Draw` holds no processes and no state, and depends on `macaw_layers` and `macaw_data` alone, never on `macaw_component` ([00-overview.md](00-overview.md)). The force simulation, which visualize also ran as a GenServer, is a **pure value stepped by its owner** (§9): under Macaw that owner is the Frame's contained value ([01-components.md](01-components.md)), held in `macaw_live`'s generic contained cell.
- **Graph data is tables bound to slots with roles, never a new data type** (§1.3). A hierarchy is one slot whose rows carry `id` and `parent` roles; a network is a `links` slot with `source`, `target` and `value` roles and an optional `nodes` slot with an `id` role. `Macaw.Draw` never sees a `Macaw.Data.Table`: the Frame reads the slot's packed columns ([05-data-and-state.md](05-data-and-state.md)) and passes plain lists, and a layout answers **columns**, never rows (§1.4).
- **Errors are values.** A layout's options are checked once, by its `new/1`, which answers `{:ok, layout}` or `{:error, faults}`, every fault at once, each a `Macaw.Layers.Fault` `{path, reason}`. Input drawn from data (an unknown parent, a cycle, a missing node, a zero value) is a fault or a defined result, never a raise. Nothing here uses or needs try/catch/rescue.
- **A library's own vocabularies stay atoms;** a document names them as strings, matched by spelling against the layout's list of them (§1.2).

Coordinates are in user units, pixels unless stated otherwise, with the y axis pointing down, as in SVG. Angles are in radians, measured clockwise from 12 o'clock (a point at angle `a` and radius `r` is at `{r · sin a, −r · cos a}`), the convention of chord, pack-in-polar and the radial tree alike.

| Module | What it is | From visualize |
|---|---|---|
| `Macaw.Draw.Layout` | the shared conventions: option checking, vocabularies by spelling, output columns (§1) | new |
| `Macaw.Draw.Layout.Graph` | a network from a links slot and an optional nodes slot: node order, the flows, faults (§1.3) | `Visualize.Chart.Transform.Layout` (`flows/3`, `nodes/3`, `with_node/2`) |
| `Macaw.Draw.Layout.Hierarchy` | the node structure every hierarchical layout reads; stratify from id and parent columns (§2) | `Visualize.Layout.Hierarchy` |
| `Macaw.Draw.Layout.Tree` | the tidy tree (§3) | `Visualize.Layout.Tree` |
| `Macaw.Draw.Layout.Cluster` | the dendrogram (§3) | `Visualize.Layout.Cluster` |
| `Macaw.Draw.Layout.Links` | a parent-child link's path: curve, elbow or line, vertical or horizontal; radial links (§3.4, §15.3) | `Visualize.Chart.Transform.Layout` (`link_path/7`) |
| `Macaw.Draw.Layout.Pack` | circle packing (§4) | `Visualize.Layout.Pack` |
| `Macaw.Draw.Layout.Partition` | icicles and sunbursts (§5) | `Visualize.Layout.Partition` |
| `Macaw.Draw.Layout.Treemap` | treemaps, five tilings (§6) | `Visualize.Layout.Treemap` |
| `Macaw.Draw.Layout.Chord` | chord groups and ribbons (§7) | `Visualize.Layout.Chord`, `Visualize.Chart.Transform.Layout` (`chord/3`, `ribbon_path/2`) |
| `Macaw.Draw.Layout.Sankey` | flow diagrams (§8) | `Visualize.Layout.Sankey`, `Visualize.Chart.Transform.Layout` (`sankey/3`, `sankey_link/1`) |
| `Macaw.Draw.Layout.Force` | the force simulation as a pure value: new, step, warm start, pins (§9) | `Visualize.Layout.Force`, `Visualize.Layout.Force.Simulation` (its tick, not its process), `Visualize.Chart.Transform.Force` (warm start) |
| `Macaw.Draw.Layout.Force.Forces` | the seven force functions (§9.2) | `Visualize.Layout.Force.Forces` |
| `Macaw.Draw.Layout.Hexbin` | hexagonal binning of pixel points (§10) | `Visualize.Layout.Hexbin`, `Visualize.Chart.Transform.Geo` (`hexbin/2`) |
| `Macaw.Draw.Layout.Layered` | the layered DAG: cycle breaking, ranking, crossing reduction, coordinates, routing (§11) | new |
| `Macaw.Draw.Layout.Sequence` | sequence lanes: participants, messages, activations, notes, fragments (§12) | new |
| `Macaw.Draw.Layout.Swimlanes` | a layered graph banded into lanes (§13) | new |
| `Macaw.Draw.Layout.Gantt` | the Gantt time grid: rows, bars, milestones, dependencies, grid lines (§14) | new |
| `Macaw.Draw.Layout.Radial` | the radial tree and radial dendrogram (§15) | new (over `Visualize.Layout.Tree` and `Visualize.Layout.Cluster`) |

## 1. Conventions {#layouts-conventions}

### 1.1 Options and faults {#layouts-options}

Every layout with options is built by one function:

```elixir
@spec new(keyword() | map()) :: {:ok, t()} | {:error, [Macaw.Layers.Fault.t()]}
```

`new/1` reads every option the layout's table lists, fills the defaults, and checks each one. Faults name the option as the path: `{[:padding], {:type, :non_negative_number}}`, `{[:tile], {:unknown, :tile, "spiral"}}`, `{[:wat], :unknown_key}`. Every fault is reported at once and ordered by `Macaw.Layers.Fault.sort/1`. An option given as a string key is read by spelling, as an atom key of the same spelling, so a frame document's map reaches `new/1` unchanged (no atom is made from a key that names no option). `new/0` is `new([])`.

visualize built a layout by a pipeline of setters (`Tree.new() |> Tree.size(...)`), each guarded, so a bad value was a `FunctionClauseError` and an unknown tile atom an `ArgumentError`. Here the setters are not carried over: `new/1` is the one door, so a document's bad option is a fault with a path, never a raise (decision 1).

The layout functions (`generate/2`, `compute/3`, `bin/2`, …) take a checked layout and input of the declared Elixir shapes. **Input drawn from data never raises**: a missing parent, an unknown node, a cycle, a zero or `nil` value, an empty input each has a defined result or a fault in the answer. An argument of the wrong Elixir shape (a layout struct of another module, a binary where a list is declared) is `{:error, [{path, {:type, expected}}]}` at its position, never a clause error (06 §1.2); the Frame never passes one, since it builds every argument from checked columns.

```test:layouts-options-faults
for every layout, new/1 with every option bad answers every fault at once with its option path, an unknown key is :unknown_key, a string key is read by spelling, and no input reaches a raise
```

### 1.2 Vocabularies by spelling {#layouts-vocabularies}

A layout's enumerated options are atoms (`:squarify`, `:justify`, `:orthogonal`), the library's own vocabulary. Each layout module exports the list of them (`Treemap.tiles/0`, `Sankey.alignments/0`, `Layered.routings/0`, …), and `new/1` given a string reads it against that list by spelling (`"slice_dice"` is `:slice_dice`). A string that spells no member is `{[key], {:unknown, key, string}}`. No atom is ever made from document text (visualize D-195).

```test:layouts-vocabulary-spelling
each enumerated option takes its atom or the string of its spelling, answers the same layout for both, and an unknown spelling is a fault naming the option, with no atom created
```

### 1.3 Graph-shaped data: slots and roles {#layouts-graph-data}

**A graph is tables bound to slots, never a new data type** (macaw#334 §12). The layer kind declares the slots and their roles ([04-layer-kinds.md](04-layer-kinds.md)); the slot's schema identity relates them; the Frame reads each role's column and hands `Macaw.Draw` lists:

| Shape | Slot | Roles | What `Macaw.Draw` receives |
|---|---|---|---|
| hierarchy | one slot | `id` (required), `parent` (required), `value` (optional) | `ids`, `parents`, optionally `values`: three lists of one length, position *i* the slot's row *i* |
| network | `links` | `source`, `target` (required), `value` (optional) | `sources`, `targets`, `values`: lists of one length |
| network | `nodes` (optional) | `id` (required); any other column is the node's | `node_ids`: one list |

`Macaw.Draw.Layout.Graph` turns a network's lists into the one graph every network layout (chord, sankey, force, layered, swimlanes) reads:

```elixir
@spec Graph.new(sources :: [term()], targets :: [term()], values :: [number() | nil] | nil,
                node_ids :: [term()] | nil, default_value :: number()) ::
        {:ok, Graph.t()} | {:error, [Macaw.Layers.Fault.t()]}
```

- **Nodes.** Without `node_ids`, the nodes are the distinct ids over every source and then every target, in order of first appearance. With `node_ids` (visualize D-110), they are those ids in the nodes slot's order, each `node_index` the row of the nodes slot it came from, so the node's other columns (a name, a group) stay with it; a node no link mentions is an isolated node. A node id given twice in `node_ids` is `{[:nodes, i], {:duplicate, id}}`.
- **Links.** Link *i* is `{source, target, value}`, `value` the value column's reading, or `default_value` where there is no value column or the reading is `nil` (`1` for force, layered and swimlanes; `0` for chord and sankey, which require a value role). A link whose source or target the nodes slot lacks is `{[:links, i, :source], {:unknown_node, id}}` (or `:target`); visualize raised `ArgumentError` there. A value that is not a number is `{[:links, i, :value], {:type, :number}}`.
- **The graph** is `%Graph{ids, index, links, node_rows, link_rows}`: `ids` in node order, `index` an id's position, `links` as `{source_position, target_position, value}`, `node_rows` the nodes slot's row of each node (or `nil` without a nodes slot), `link_rows` the links slot's row of each link. Every output column a network layout answers carries these rows (§1.4), so the Frame joins a node's own columns back by row index rather than by matching ids, as visualize's `with_node/2` did.

```test:layouts-graph-from-slots
without a nodes slot the nodes are the distinct ids in order of first appearance over sources then targets; with one they are its ids in its order with their rows and an unmentioned id isolated; a duplicate node id, an unknown endpoint and a non-numeric value are faults at their paths
```

### 1.4 Output columns {#layouts-columns}

A layout answers its full structure (a laid-out `Hierarchy`, a `%Sankey{}`, a `%Layered.Result{}`) for host code, and each layout has a **columns function** that answers what a layer reads: a map from column name (a string) to a list, every list of one length, in the layout's output order:

```elixir
@spec columns(result, output :: atom(), opts :: keyword()) :: %{String.t() => [term()]}
```

- Every output names its rows: `"row"` is the input slot's row each output row came from (a node's row for node outputs, a link's row for link outputs), or `nil` for a row with no input row (a dummy, a group, a lane). The Frame gathers the slot's other columns by it ([05-data-and-state.md](05-data-and-state.md)), so a mark styles a treemap cell by its `"group"` column without the layout carrying it.
- A shape is a `Macaw.Draw.IR.Path` under `"path"` ([10-rendering.md](10-rendering.md)), never path text, as visualize's D-62 has it.
- Column names are the layout's own, listed per output in each section; they are strings, so a layer reads `"x0"` by spelling.

```test:layouts-columns-shape
every columns function answers string-named lists of one length in output order, a "row" column of input rows or nil, and shapes as IR paths
```

### 1.5 When a layout runs {#layouts-when}

A layout is spatial work, so it stays inside the Frame (macaw#334 §7); data work (binning, aggregating, KDE of values) is `macaw_data`'s operations. In the Frame's contained value ([01-components.md](01-components.md)):

| Transition | What it reruns |
|---|---|
| `init` | nothing here: options are checked when the frame document compiles ([02-document.md](02-document.md)), once per document change |
| `delivery` of a slot a layout reads | that layout, over the new columns |
| `size` | every layout sized to the plot (all but the force simulation's own coordinates, which are rescaled, §9.5) |
| `bound` of an option a design binds | that layout |
| `render` | nothing: it reads the last columns |

A layout is never recomputed per tick when its inputs have not changed: the Frame keys each layout's result by its options, its plot size and its input columns' chunk identities and versions, and reuses it when they are equal.

```test:layouts-run-once
a frame whose delivery changes one slot reruns only the layouts reading that slot; a size reruns sized layouts; an unchanged input reuses the result by key
```

## 2. Hierarchy {#layouts-hierarchy}

`Macaw.Draw.Layout.Hierarchy` is the tree every hierarchical layout reads: `Tree`, `Cluster`, `Pack`, `Partition`, `Treemap` and `Radial` (visualize spec/06 §1). A hierarchy is an immutable tree of `%Hierarchy{}` structs; every operation answers a new root.

### 2.1 Node structure {#layouts-hierarchy-node}

| Field | Type | Meaning |
|---|---|---|
| `data` | `term()` | what the node was built from: for `stratify/3`, the input row (a non-negative integer); for `new/2`, the nested datum |
| `id` | `term()` | the node's id: the `ids` entry for `stratify/3`; for `new/2`, the datum's `"id"`, else `"name"`, else `:id`, else `:name`, else `nil` |
| `parent` | `t() \| nil` | the parent node as it was when this node was built (§2.1.1); `nil` for the root |
| `children` | `[t()] \| nil` | child nodes in input order; `nil` for a leaf; an empty list is treated as a leaf wherever it occurs |
| `depth` | `non_neg_integer()` | distance from the root; the root has depth 0 |
| `height` | `non_neg_integer()` | greatest distance to a descendant leaf; a leaf has height 0 |
| `value` | `number() \| nil` | the aggregate set by `sum/2` or `count/1`; `nil` until then |
| `x`, `y` | `number() \| nil` | position set by `Tree`, `Cluster`, `Pack` and `Radial` |
| `x0`, `y0`, `x1`, `y1` | `number() \| nil` | rectangle set by `Partition` and `Treemap` |
| `r` | `number() \| nil` | radius set by `Pack` |
| `angle`, `radius` | `number() \| nil` | polar position set by `Radial` (§15) |

#### 2.1.1 Parent references

`parent` holds the parent struct as it existed at construction time: its `children` is `nil`, its `height` 0, and its `value` and layout fields unset. Layouts and aggregations do not rewrite `parent` links. So `ancestors/1` and `path/2` answer construction-time snapshots, and two siblings always have structurally equal `parent` values, which the default separations of `Tree` and `Cluster` rely on (visualize spec/06 §1.1.1).

```test:layouts-hierarchy-parent-snapshot
a node's parent is the construction-time snapshot, siblings' parents are equal, and no layout or aggregation rewrites it
```

### 2.2 Construction {#layouts-hierarchy-construction}

**From rows with roles.** `stratify/3` builds a hierarchy from the `id` and `parent` columns of one slot:

```elixir
@spec stratify(ids :: [term()], parents :: [term()], opts :: keyword()) ::
        {:ok, t(), unreached :: [non_neg_integer()]} | {:error, [Macaw.Layers.Fault.t()]}
```

- Row *i* is the node with id `ids[i]` whose parent id is `parents[i]`; its `data` is *i*.
- **The root** is the first row, in row order, whose parent is `nil` or `""`. With none, the answer is `{:error, [{[:parent], :no_root}]}` (visualize raised `ArgumentError`).
- **Parent links are resolved over the whole list first,** as d3's `stratify` does, and the tree is then built from the root down, so every row reachable from the root is attached regardless of the order in which parents and children appear (visualize D-41): `[root, c1, c2, gc(parent: c2)]` gives four nodes and height 2. Children are attached in row order.
- **Rows the root does not reach** are not in the tree and are answered as `unreached`, their row indexes ascending: a row whose parent id names no row, a second row with a `nil` or `""` parent, and every row on a cycle. visualize dropped them silently; here the Frame reports them in the layer's text summary as rows not drawn ([11-accessibility.md](11-accessibility.md)) (decision 2).
- **An id given twice** is `{[:ids, i], {:duplicate, id}}` for its second and later rows, every one reported: two rows of one id make every child of it ambiguous (decision 2).
- The two lists must have one length: otherwise `{[:parents], {:length, length(ids)}}`.

`opts` is `[]` today; it is kept so the Frame passes the role mapping's future options without a new arity.

**From nested data.** `new/2` builds a hierarchy from one nested map (a host's literal tree, a JSON document's tree), with option `children:`, a function of one datum answering its child data, `nil` or `[]` for a leaf; by default it reads `"children"`, else `:children`. It answers `{:ok, t}`, or `{:error, [{[], {:type, :map}}]}` when the datum is not a map; a child that is not a map is `{path, {:type, :map}}` at its path of child positions. An empty child list makes the node a leaf (`children: nil`).

```test:layouts-hierarchy-stratify
stratify attaches every row reachable from the first root whatever the row order, answers unreached rows ascending (an unknown parent, a second root, a cycle), refuses no root and duplicate ids as faults with paths, and new/2 builds from nested maps with string or atom children
```

### 2.3 Aggregation {#layouts-hierarchy-aggregation}

- `sum(node, value_fn)` sets every node's `value` to `value_fn.(node)` plus the sum of its children's values (post-order); `value_fn` is evaluated for internal nodes as well as leaves. A `nil` or non-numeric reading counts as 0. The Frame passes `fn node -> reading of the value column at node.data end`; with no value role it calls `count/1` instead.
- `count(node)` sets every leaf's `value` to 1 and every internal node's to its number of leaves.
- `sort(node, comparator)` sorts the children of every node stably with `comparator.(a, b)` (true when `a` sorts before `b`); leaves are unchanged.
- `copy(node, transform \\ nil)` rebuilds the tree with fresh parent links, copying every field; given `transform`, each node's `data` becomes `transform.(data)`.

visualize passed `value_fn` the datum; here it is passed the node, so a function reading a column by `node.data` and one reading a nested datum by `node.data["size"]` are both one argument (decision 3).

```test:layouts-hierarchy-aggregate
sum adds each node's own reading to its children's, nil and non-numbers as 0; count counts leaves; sort is stable at every level; copy rebuilds parent links and transforms data
```

### 2.4 Traversal and queries {#layouts-hierarchy-queries}

- `each(node, fun)` visits nodes pre-order (parent before children) and answers `:ok`; `each_after(node, fun)` post-order.
- `descendants(node)` is the node and every descendant, pre-order.
- `ancestors(node)` is the parent, grandparent and so on to the root; `[]` for the root.
- `leaves(node)` is the descendants whose `children` is `nil` or `[]`, pre-order.
- `links(node)` is `{parent, child}` for every pair, in pre-order of the parent.
- `path(source, target)` is the shortest path `[source, …, lca, …, target]` through their lowest common ancestor, each endpoint once, as d3's `node.path` (visualize D-41): for cousins `A1` and `B2` under `root`, `[A1, A, root, B, B2]`; `path(n, n)` is `[n]`. Nodes are matched by the `data` of their ancestor chain from the root, so a node equals the snapshot of itself a descendant's `parent` holds; two siblings of equal `data` are indistinguishable (with `stratify/3`, `data` is the row, so they never are).

```test:layouts-hierarchy-traversal
each and each_after visit pre- and post-order, descendants and leaves are pre-order, ancestors stop at the root, links are parent-child pairs, path goes through the lowest common ancestor with path(n, n) == [n]
```

### 2.5 Functions {#layouts-hierarchy-functions}

| Function | Contract |
|---|---|
| `Hierarchy.stratify/3` | a hierarchy from id and parent columns, with the unreached rows (§2.2) |
| `Hierarchy.new/1`, `new/2` | a hierarchy from nested map data (§2.2) |
| `Hierarchy.sum/2`, `count/1`, `sort/2`, `copy/1`, `copy/2` | §2.3 |
| `Hierarchy.each/2`, `each_after/2`, `descendants/1`, `ancestors/1`, `leaves/1`, `links/1`, `path/2` | §2.4 |

## 3. Tree and cluster {#layouts-tree}

`Macaw.Draw.Layout.Tree` draws node-link diagrams; `Macaw.Draw.Layout.Cluster` draws dendrograms whose leaves all sit at one depth (visualize spec/06 §2). Both take one option shape.

### 3.1 Options {#layouts-tree-options}

| Option | Type | Default | Meaning |
|---|---|---|---|
| `size` | `{w, h}` or `[w, h]` of non-negative numbers | `nil` | scale the finished layout into this extent |
| `node_size` | `{dx, dy}` or `[dx, dy]` of positive numbers | `nil` | fixed spacing per separation unit and per depth level |
| `separation` | function of two nodes answering a non-negative number | siblings 1, otherwise 2 | the gap between adjacent nodes `a` and `b` |

`size` and `node_size` are exclusive: giving both is `{[:node_size], {:exclusive, :size}}` (visualize's last-setter-wins has no meaning for one options list). A separation that is not an arity-2 function is `{[:separation], {:type, :function2}}`.

**Scaling.** With neither, coordinates are raw: `x` in separation units with the root at 0 (so `x` may be negative), `y` in depth levels. With `size {w, h}`, `x` is normalized so the leftmost node is at 0 and the rightmost at `w`, and `y` so the root is at 0 and the deepest level at `h`; a zero extent maps to 0. With `node_size {dx, dy}`, `x` and `y` are multiplied by `dx` and `dy`, not normalized.

```test:layouts-tree-options-rule
size and node_size scale as stated and together are a fault; raw coordinates put the root at 0 with negative x allowed; a zero extent maps to 0
```

### 3.2 Tree {#layouts-tree-tidy}

`Tree.generate(tree, root) :: Hierarchy.t()` sets `x` and `y` on every node. `y` is the depth, before scaling. `x` is assigned by the Reingold–Tilford tidy-tree algorithm in the linear-time form of Buchheim, Jünger and Leipert, ported from d3-hierarchy's `tree` (visualize D-41): a post-order walk computes preliminary positions and modifiers, comparing the contours of each subtree with those to its left through threads and pushing the subtree right by the greatest violation of `separation`, the shift spread evenly over the intermediate siblings; a pre-order walk then accumulates the modifiers. Children of one parent are placed left to right with the gap `separation` gives, each parent centered over its first and last child, and no two nodes at one depth closer than `separation` allows: for `root -> [A -> [A1, A2], B -> [B1, B2]]` the leaves are at `-2, -1, 1, 2`.

```test:layouts-tree-tidy-rule
the tidy tree matches the golden of two fixed trees in raw, size and node_size modes (visualize's tree_golden), places the four-leaf example's leaves at -2, -1, 1, 2, centers parents over their children and keeps every depth's nodes at least their separation apart
```

### 3.3 Cluster {#layouts-tree-cluster}

`Cluster.generate(cluster, root) :: Hierarchy.t()` places every leaf first, left to right in pre-order, at `x = 0, s1, s1 + s2, …`, each `s` being `separation.(leaf, previous_leaf)`. Every internal node is placed at the midpoint of its first and last child. `y` is `root.height` for every leaf and `depth` for every internal node, so the leaves share the bottom row. Scaling then applies as §3.1 says. Leaves are matched to their positions by `{data, depth}`; with `stratify/3`'s rows as data, no two leaves share one.

```test:layouts-tree-cluster-rule
cluster leaves share the deepest row in pre-order spaced by separation, internal nodes sit at the midpoint of their first and last child, and scaling applies as for the tree
```

### 3.4 Links {#layouts-tree-links}

`Macaw.Draw.Layout.Links.path(shape, orientation, {x0, y0}, {x1, y1}) :: IR.Path.t()` is a parent-child link from the parent's position to the child's (visualize spec/14 §5.4.2, #127, D-70). The positions are the layout's own in either orientation; only the path is oriented:

| `shape` | `:vertical` | `:horizontal` |
|---|---|---|
| `:curve` (default) | `M x0,y0 C x0,ym x1,ym x1,y1`, `ym` the mid-height | `M y0,x0 C ym,x0 ym,x1 y1,x1` |
| `:elbow` | `M x0,y0 H x1 V y1`: across at the parent's depth, then down, so the branches of one parent leave it as one line | `M y0,x0 V x1 H y1` |
| `:line` | `M x0,y0 L x1,y1` | `M y0,x0 L y1,x1` |

So `size: {height, width}` with `:horizontal` is a left-to-right tree. `Links.shapes/0` is `[:curve, :elbow, :line]` and `Links.orientations/0` `[:vertical, :horizontal]`. A pack's links are always the straight line between the centers.

```test:layouts-tree-link-paths
each shape and orientation answers the path of its row exactly, horizontal swaps the axes of the path only, and a pack link is the straight segment
```

### 3.5 Columns {#layouts-tree-columns}

`Tree.columns(root, :nodes, opts)` and `Cluster.columns(root, :nodes, opts)` answer one row per node in pre-order: `"row"`, `"id"`, `"depth"`, `"height"`, `"value"`, `"x"`, `"y"`. `columns(root, :links, shape: s, orientation: o)` answers one row per parent-child pair in `links/1` order: `"row"` (the child's input row), `"source"` and `"target"` (the ids), `"x0"`, `"y0"` (the parent's position), `"x1"`, `"y1"` (the child's) and `"path"` (§3.4). The same functions exist for `Pack` (`"r"` beside `"x"`, `"y"`; its link the straight line), `Partition` and `Treemap` (`"x0"`, `"y0"`, `"x1"`, `"y1"`, and no `:links` output: asking for one is `{:error, {[:output], {:unknown, :output, :links}}}`, where visualize raised).

```test:layouts-tree-columns-output
node columns are pre-order with the layout's own fields; link columns follow links/1 with the parent's and child's positions and an oriented path; a links output of partition or treemap is a fault, never a raise
```

## 4. Pack {#layouts-pack}

`Macaw.Draw.Layout.Pack` places every node as a circle: leaves sized by value, internal nodes enclosing their children (visualize spec/06 §3).

### 4.1 Options {#layouts-pack-options}

| Option | Type | Default | Meaning |
|---|---|---|---|
| `size` | `{w, h}` of non-negative numbers | `{1, 1}` | the target area |
| `padding` | non-negative number, or function of an internal node answering one | `0` | the gap kept around each node's children |
| `radius` | function of a leaf answering a number, or `nil` | `nil` | a leaf's radius; `nil` takes `sqrt(value)`, or 1 when `value` is `nil` |

### 4.2 Algorithm {#layouts-pack-algorithm}

`Pack.generate(pack, root)` expects `value` set by `sum/2` or `count/1` unless `radius` is given; a leaf radius below 0 is clamped to 0. Siblings are packed bottom-up by d3-hierarchy's `packSiblings` (visualize D-42), in child order with no sorting: the first circle sits at the origin, the second tangent to its right, the third tangent to both, and every further circle is placed tangent to the current pair `(a, b)` of the **front chain** (the circular list of circles still exposed on the outside), then tested against the chain, walking forward from `b` and backward from `a` along whichever side has accumulated the smaller radius so far; when the candidate intersects a chain circle, the chain is shortened to that circle and the placement retried. After a placement, the pair whose weighted midpoint is nearest the origin becomes the next `(a, b)`. Every tie is broken by order, and nothing is drawn from `:rand`.

The enclosing circle of a set of siblings is the minimal enclosing circle of the front chain by Welzl's algorithm (d3's `packEnclose`), over a Fisher–Yates shuffle of the chain driven by d3's linear congruential generator (`a = 1664525`, `c = 1013904223`, `m = 2^32`, seed 1), so the result is fixed. `Pack.enclose(circles) :: {x, y, r}` exposes it (`{0, 0, 0}` for `[]`). The siblings are translated so this circle is centered on the origin, and children are stored relative to the parent's center until the final pass.

**Padding** is in output units and applied as d3 applies it: a first, unpadded pass finds the root radius `r0`; a second pass inflates every child of a node by `padding(node) · r0 / min(w, h)` before packing, deflates it afterwards, and adds the inflation to the parent's radius, so the parent's boundary keeps that distance from its children too. With `r1` the padded root radius, the gap between tangent siblings after scaling is `padding · r0 / r1` output units.

**Scaling.** The root is scaled by `k = min(w, h) / (2 · r1)` and centered at `{w / 2, h / 2}`; every `x`, `y` and `r` is multiplied by `k` and positions made absolute. A root of radius 0 or `nil` is answered without scaling and with leaf positions unset.

```test:layouts-pack-golden
pack matches visualize's five-leaf golden with and without padding, is the same on every run, clamps negative radii to 0, keeps padding as stated, and answers a zero root unscaled
```

## 5. Partition {#layouts-partition}

`Macaw.Draw.Layout.Partition` produces adjacency diagrams: icicles, and sunbursts when `size` is `{2π, radius}` and `x0`/`x1` are read as angles in radians (visualize spec/06 §4).

| Option | Type | Default | Meaning |
|---|---|---|---|
| `size` | `{w, h}` | `{1, 1}` | each depth level receives `h / (root.height + 1)` |
| `padding` | non-negative number | `0` | horizontal gap between adjacent siblings, in the units of `w` |
| `round` | boolean | `false` | round `x0`, `y0`, `x1`, `y1` with `Kernel.round/1` |

`Partition.generate(partition, root)`: the root occupies `x0 = 0`, `x1 = w`, `y0 = 0`, `y1 = dy`. Each child receives a share of the parent's horizontal extent, less `padding · (n − 1)` for its `n` children, proportional to `weight(child) / Σ weights`, laid left to right in child order one level lower, `weight` being the child's `value` when that is a number above 0 and 0 otherwise. **Every child is retained** (visualize D-41): a child of weight 0 receives a zero-width rectangle at the position it would occupy (`x0 = x1` at the running offset, so the zero-width children of a weightless parent sit `padding` apart), and its own children are laid out below it the same way.

```test:layouts-partition-rule
partition splits each parent by weight with padding between siblings, keeps zero-weight children as zero-width rectangles at their running offset, rounds when asked, and reads {2π, r} as a sunburst's angles
```

## 6. Treemap {#layouts-treemap}

`Macaw.Draw.Layout.Treemap` nests rectangles whose areas are proportional to `value` (visualize spec/06 §5).

### 6.1 Options {#layouts-treemap-options}

| Option | Type | Default | Meaning |
|---|---|---|---|
| `size` | `{w, h}` | `{1, 1}` | the root rectangle |
| `tile` | one of `Treemap.tiles/0`: `:squarify`, `:binary`, `:slice`, `:dice`, `:slice_dice` | `:squarify` | the tiling |
| `padding` | non-negative number | `0` | outer padding on all four sides of every node before tiling its children |
| `padding_top`, `padding_right`, `padding_bottom`, `padding_left` | non-negative number or `nil` | `nil` | per-side overrides of `padding` |
| `padding_inner` | non-negative number or `nil` | `nil` (0) | gap between sibling tiles: each tile inset by `padding_inner / 2` on every side |
| `round` | boolean | `false` | round the rectangles with `Kernel.round/1` |

### 6.2 Algorithm {#layouts-treemap-algorithm}

`Treemap.generate(treemap, root)`: the root receives `{0, 0, w, h}`. For every node with children, the inner rectangle is the node's shrunk by the four paddings; a side the paddings have inverted collapses to its midpoint, as d3's `positionNode` does. Every child is tiled into the inner rectangle and then laid out recursively (visualize D-41). A child's weight is its `value` when that is a number above 0, else 0; a child of weight 0 receives a zero-area rectangle at the position it would occupy, joining the row, prefix or slice its neighbors form and taking no extent along the direction the tiling shares out. When the children have no weight at all, or the inner rectangle no area, every child sits at the inner rectangle's top-left corner with a zero-area rectangle. After tiling, any rectangle `padding_inner` has inverted collapses to its midpoint on that axis. Every descendant of the root therefore carries `x0`, `y0`, `x1`, `y1`.

Tilings, children in input order, areas scaled so their total is the inner rectangle's area:

- **`:squarify`**: rows are filled greedily along the shorter side of the remaining rectangle (a row across the top when it is taller than wide, otherwise down the left); a child joins the current row while the worst aspect ratio in the row does not increase.
- **`:binary`**: children split into a prefix and suffix whose value sums are as close to equal as possible (cumulative, in order); the split is along x when the rectangle is wider than tall, otherwise along y, positioned by the prefix's share; each part tiled recursively.
- **`:slice`**: stacked top to bottom, each the full width and a height proportional to its value.
- **`:dice`**: placed left to right, each the full height and a width proportional to its value.
- **`:slice_dice`**: `:slice` when the children's depth is even, `:dice` when odd.

```test:layouts-treemap-golden
every tiling and the partition over visualize's six-node hierarchy with a zero-valued child match the treemap golden; inverted paddings collapse to midpoints; every descendant has a rectangle; an unknown tile spelling is a fault
```

## 7. Chord {#layouts-chord}

`Macaw.Draw.Layout.Chord` lays a square flow matrix out as arcs on a circle with ribbons between them (visualize spec/06 §6, spec/14 §5.4.3, #488).

### 7.1 Options {#layouts-chord-options}

| Option | Type | Default | Meaning |
|---|---|---|---|
| `pad_angle` | non-negative number | `0` | gap between consecutive groups, radians |
| `sort_groups` | function of two `%{value: v}` maps answering a boolean, or `nil` | `nil` | group order around the circle; each map holds only `:value`, the group's row sum plus column sum |
| `sort_subgroups` | function of two numbers, or `nil` | `nil` | the order of entries within a group's arc |
| `sort_chords` | function of two chords, or `nil` | `nil` | the order of the answered chords |
| `ring` | number in `(0, 1]` | `0.9` | the inner radius of the group ring as a share of the outer, where the ribbons end |

### 7.2 Input and output {#layouts-chord-generate}

`Chord.generate(chord, matrix)` takes `n` rows of `n` numbers, `matrix[i][j]` the flow from group `i` to `j`, and answers `{:ok, %{groups: [group], chords: [chord]}}`; an empty matrix answers empty lists; a ragged matrix is `{:error, [{[:matrix, i], {:length, n}}]}` and a negative or non-numeric entry `{[:matrix, i, j], {:type, :non_negative_number}}`. `Chord.matrix(graph)` builds the matrix from a `Graph` (§1.3), a repeated pair adding up.

With `total` the sum of every entry, each unit of value spans `k = (2π − n · pad_angle) / total` radians (0 when `total` is 0). Groups are laid out consecutively in sorted order (input order without `sort_groups`), each spanning `row_sum · k` followed by `pad_angle`. A group is `%{index, start_angle, end_angle, value}`, `value` the row sum. Within group `i`, entry `j` occupies a subgroup arc of `matrix[i][j] · k`, in column order or `sort_subgroups` order. One chord is produced for every pair `i ≤ j` with `matrix[i][j] > 0` or `matrix[j][i] > 0`, in row-major order: `%{source: %{index: i, start_angle, end_angle, value: matrix[i][j]}, target: %{index: j, start_angle, end_angle, value: matrix[j][i]}}`, each end's angles the subgroup arc of the other index within its group; `i == j` is a self-loop.

```test:layouts-chord-generate-rule
groups span their row sums at k radians per unit with pad angles between, subgroups follow column or sort order, one chord per pair with any flow in row-major order, a self-loop when i == j, and a ragged or negative matrix is a fault
```

### 7.3 Shapes and placement {#layouts-chord-shapes}

Both shapes are about the origin: where the circle sits is the caller's.

- `Chord.arc_path(group, inner_radius, outer_radius) :: IR.Path.t()`: the annulus sector, an inner arc from start to end angle (sweep 1), a line to the outer end, the outer arc back (sweep 0), then close; the large-arc flag set when the span exceeds π.
- `Chord.ribbon_path(chord, radius) :: IR.Path.t()`: the source arc, a quadratic curve through the origin to the target arc's start, the target arc, a quadratic curve through the origin back to the source start, close. A self-loop draws the source arc and a single quadratic return.

**Columns.** `Chord.columns(result, output, radius: r, center: {cx, cy})`, with `r` the outer radius and the center the point the layout's coordinate model is about ([03-coordinates.md](03-coordinates.md)): **the radius sets the size, never the center** (visualize #488), so a ring and ribbons sized differently share one center. `:groups` (the default) answers one row per group in index order: `"row"` (the group node's nodes-slot row, or `nil`), `"index"`, `"id"`, `"start_angle"`, `"end_angle"`, `"value"`, `"path"` (the sector between `ring · r` and `r`, translated to the center). `:chords` answers one row per chord: `"source"`, `"target"` (the ids), `"source_value"`, `"target_value"`, `"path"` (the ribbon at `ring · r`, translated).

```test:layouts-chord-shapes-rule
arc and ribbon paths match visualize's for every group and chord including a self-loop and a span over π; a ribbon's ends at ring times r lie on the group sector's inner arc at the group's angles whatever radius the columns are given, about one center
```

## 8. Sankey {#layouts-sankey}

`Macaw.Draw.Layout.Sankey` positions the nodes and links of a directed weighted graph as a flow diagram, a port of d3-sankey (visualize spec/06 §7, D-42).

### 8.1 Options {#layouts-sankey-options}

| Option | Type | Default | Meaning |
|---|---|---|---|
| `size` | `{w, h}` | `{400, 300}` | the diagram's extent |
| `node_width` | non-negative number | `24` | every node's horizontal extent |
| `node_padding` | non-negative number | `8` | vertical gap between nodes of one column |
| `iterations` | non-negative integer | `6` | vertical relaxation passes |
| `node_align` | one of `Sankey.alignments/0`: `:left`, `:right`, `:center`, `:justify` | `:justify` | the column assignment |
| `link_sort` | function of two links answering a boolean, or `nil` | `nil` | the order of links within every node; `nil` orders them by the vertical position of the node at their other end |

### 8.2 Algorithm {#layouts-sankey-algorithm}

`Sankey.compute(sankey, graph) :: %Sankey{nodes, links}` over a `Graph` (§1.3); visualize's `compute/3` over node and link maps is this with the graph built first.

- **Values and depths.** Every node's `value` is the greater of its total outgoing and total incoming link value. A node's `depth` is the length of the longest path to it from a node with no incoming link, its `height` the length of the longest path from it to a node with no outgoing link (d3's `computeNodeDepths` and `computeNodeHeights`: repeated frontier walks in which a node keeps the round it was last reached in). A cycle never settles; the walk stops after as many rounds as there are nodes, so the nodes of a cycle keep that count as their depth, and `Sankey.cyclic?/1` answers whether the walk stopped that way, so the Frame can say so in the summary.
- **Columns.** With `L` the greatest depth and `xs = (w − node_width) / L` (0 when `L` is 0), each node is assigned a column in `0..L` by the alignment, clamped, and `layer` is that column; `x0 = layer · xs`, `x1 = x0 + node_width`. The alignments are d3-sankey's: `:left` is `depth`; `:right` is `L − height`, so every sink shares the last column; `:justify` is `L` for a node without outgoing links and `depth` otherwise; `:center` is `depth` for a node with incoming links, one less than the least `depth` among its targets for a node with only outgoing links, and 0 for an isolated node.
- **Vertical position.** With `n` the size of the largest column, the effective padding is `py = min(node_padding, h / (n − 1))` (`node_padding` when `n` is 1), and one scale `ky`, the least over the columns of `(h − (count − 1) · py) / column_total` (columns of total 0 ignored), sizes nodes and links alike: a node's height is `value · ky`, a link's `width` is `value · ky`, so the links leaving a node tile its height exactly. Each column is stacked in input order from the top and centered by spreading the remaining height evenly above, between and below its nodes. Then `iterations` relaxation passes, `i` from 0, with `alpha = 0.99^i` and `beta = max(1 − alpha, (i + 1) / iterations)`, sweep the columns right to left then left to right; each sweep moves every node by `alpha` times the distance from its `y0` to the value-weighted mean of the `y0` each of its links would want for a straight ribbon (weights `value · (target.layer − source.layer)`), re-sorts the column by `y0`, and resolves collisions with strength `beta`: outward from the middle node, then back in from the bottom and the top. Without `link_sort`, the links of every node are ordered by the `y0` of the node at their other end (ties by input index) and re-ordered whenever a neighbor moves; with it, they are sorted once and kept.
- **Links.** `y0` is the running offset from the top of the source node and `y1` from the top of the target node, in the settled link order, so a link's ribbon occupies `[y0, y0 + width]` at the source and `[y1, y1 + width]` at the target. Each link carries `source_node`, `target_node` (position snapshots), `source_index`, `target_index`, `y0`, `y1`, `width`, in input order.

Output nodes carry `index`, `id`, `row`, `depth`, `height`, `layer`, `value`, `source_links`, `target_links` (in the settled order), `x0`, `x1`, `y0`, `y1`.

```test:layouts-sankey-golden
a five-node graph under every alignment matches visualize's sankey golden; link widths tile each node exactly; a cyclic graph terminates with its nodes at depth n and cyclic? true; link_sort is applied once and kept
```

### 8.3 Paths and columns {#layouts-sankey-paths}

`Sankey.link_path(link) :: IR.Path.t()`: move to `{source.x1, y0}`, cubic to `{target.x0, y1}` with both control points at the midpoint x, line down by `width`, cubic back, close. `Sankey.nodes_by_layer(sankey)` groups the nodes by ascending layer.

`Sankey.columns(sankey, :nodes)` answers one row per node in node order: `"row"`, `"id"`, `"index"`, `"depth"`, `"height"`, `"layer"`, `"value"`, `"x0"`, `"x1"`, `"y0"`, `"y1"`. `columns(sankey, :links)` one row per link in input order: `"row"`, `"source"`, `"target"`, `"value"`, `"width"`, `"x0"` (the source's right edge), `"y0"`, `"x1"` (the target's left edge), `"y1"`, `"path"`.

```test:layouts-sankey-paths-rule
the link path is the two cubics and two verticals of the ribbon, node and link columns follow node and input order with their rows
```

## 9. Force {#layouts-force}

The force simulation positions a network's nodes by simulated physics (visualize spec/06 §8, D-14, D-44, D-132). It is a **warm layout**: each step continues from the last. visualize ran it two ways, `Force.run/1` synchronously and `Force.Simulation` as a GenServer advancing on a 16 ms timer. **Here it is one pure value, `%Force{}`, stepped by whoever holds it.** No process, timer or subscriber is part of it: under Macaw the Frame's contained value holds it and `macaw_live`'s generic contained cell drives it ([01-components.md](01-components.md)), so `Board.Server` and the Simulation GenServer are both replaced by the contained cell, with no case for charts.

### 9.1 Nodes, links and integration {#layouts-force-nodes}

A node carries `id`, `x`, `y`, `vx`, `vy`, `fx`, `fy`. Initialization fills, without overwriting a given key: `x`, `y` from a phyllotaxis spiral (`radius = sqrt(0.5 + i) · 10`, `angle = i · π · (3 − sqrt 5)`, `i` the node's position), `vx = vy = 0`, `fx = fy = nil`. A non-`nil` `fx` (`fy`) pins the node's x (y) and zeroes that velocity at integration. A link is `{source, target}` of node positions, with optional per-link `distance` and `strength` overriding the link force's.

Integration: after every force has been applied, each free coordinate is updated `v = v · velocity_decay; p = p + v`. `velocity_decay` is the fraction of velocity **kept** per tick (0.4 by default), not the fraction removed.

### 9.2 Forces {#layouts-force-forces}

`forces` is a list of `{type, opts}` applied in order every tick. `Forces.apply(type, nodes, links, alpha, opts)` dispatches on `type` among `Forces.types/0`; `new/1` checks every force's type and options, so an unknown type is `{[:forces, i], {:unknown, :force, type}}`, where visualize raised `CaseClauseError`. `alpha` is the temperature.

| Type | Option | Default | Effect |
|---|---|---|---|
| `:center` | `x`, `y` | `0`, `0` | translates every node's position (not velocity) so the mean position moves toward `{x, y}` by `strength`; ignores `alpha` |
| `:center` | `strength` | `1` | |
| `:many_body` | `strength` | `-30` | every pair evaluated directly, O(n²) per tick, no Barnes–Hut: for each other node at distance `d`, `v += (other − node) · strength · alpha / d²`; negative repels |
| `:many_body` | `distance_min` | `1` | `d` clamped to at least this |
| `:many_body` | `distance_max` | `:infinity` | pairs at `d ≥ distance_max` skipped |
| `:link` | `distance` | `30` | target length |
| `:link` | `strength` | `1` | stiffness |
| `:link` | `iterations` | `1` | passes per tick: per link, with `d` the distance between `pos + vel` of the ends, `k = (d − distance) / d · alpha · strength`; `delta · k` added to the source velocity and subtracted from the target's |
| `:collision` | `radius` | `10` | number or function of a node |
| `:collision` | `strength`, `iterations` | `1`, `1` | for each overlapping pair (`d` below the sum of radii `r`, `d` floored at 0.001) each node is pushed apart along the pair's axis by half of `(r − d) / d · strength · alpha` (visualize D-44); displacements are summed over every pair before any velocity changes, so the result is independent of node order and imparts zero total momentum; unlike d3 the split is equal, not weighted by squared radii |
| `:x` | `x`, `strength` | `0`, `0.1` | `vx += (target − x) · strength · alpha`; `x` a number or function |
| `:y` | `y`, `strength` | `0`, `0.1` | `vy += (target − y) · strength · alpha` |
| `:radial` | `radius`, `x`, `y`, `strength` | `100`, `0`, `0`, `0.1` | `v += (node − center) · (radius − d) / d · strength · alpha` |

The default force list is `[{:center, x: 0, y: 0}, {:many_body, strength: -30}, {:link, distance: 30}]`. The Frame's force layer builds `[{:center, x: w / 2, y: h / 2}, {:many_body, strength: s}, {:link, distance: d}]` from its `strength` (`-30`) and `distance` (`30`) options and the plot size (visualize spec/14 §5.4.3).

```test:layouts-force-forces-rule
each force moves velocities or positions exactly as its row says on fixed fixtures; collision is order-independent with zero net momentum; an unknown force type or option is a fault from new/1
```

### 9.3 The value and its transitions {#layouts-force-value}

| Function | Contract |
|---|---|
| `Force.new(opts) :: {:ok, t} \| {:error, faults}` | a simulation over `nodes` (a `Graph`, or a list of node maps with `id`) and `links`, with `forces`, `alpha` (`1.0`), `alpha_min` (`0.001`), `alpha_decay` (`1 − alpha_min^(1/300)`, about 0.0228), `alpha_target` (`0`), `velocity_decay` (`0.4`); every option checked; nodes initialized (§9.1) |
| `Force.step(sim, n) :: t` | `n` ticks: each sets `alpha = alpha + (alpha_target − alpha) · alpha_decay`, applies the forces, integrates; `n` of 0 is the value unchanged |
| `Force.run(sim, max_ticks \\ 300) :: t` | ticks until `alpha < alpha_min` before a tick, or `max_ticks` ticks: visualize's `run/1` |
| `Force.running?(sim) :: boolean()` | `alpha ≥ alpha_min`, or `alpha_target ≥ alpha_min`: whether a holder that steps it would see it move |
| `Force.reheat(sim, alpha) :: t` | `alpha` set, clamped into `[0, 1]`: d3's `alpha(a).restart()` |
| `Force.target(sim, alpha_target) :: t` | `alpha_target` set, clamped into `[0, 1]` |
| `Force.pin(sim, id, x, y) :: {:ok, t} \| {:error, {:unknown_node, id}}` | sets `fx`, `fy` on the node |
| `Force.unpin(sim, id)` | clears them, same answers |
| `Force.nodes(sim) :: [node]` | the nodes with their `x`, `y`, `vx`, `vy`, in node order |
| `Force.columns(sim, :nodes \| :links)` | `:nodes`: `"row"`, `"id"`, `"x"`, `"y"`; `:links`: `"row"`, `"source"`, `"target"`, `"x0"`, `"y0"`, `"x1"`, `"y1"`, `"path"` (the straight line) |

**The value is pure and deterministic.** Equal options give equal values, and `step/2` reads no clock and no randomness, so a design renders the same graph twice. With every option at its default, `Force.new(...) |> Force.run()` is visualize's cold layout: from the spiral, at `alpha` 1, over at most 300 ticks.

visualize's GenServer invariants (spec/06 §8.5) become properties of the value: `alpha` and `alpha_target` stay in `[0, 1]` and setting them clamps rather than raises (its invariant 3); `running?/1` is true while a step would change `alpha` toward a target at or above `alpha_min`, so a target at or above `alpha_min` keeps it running (its invariant 4). Its invariants 1, 2, 5 and 6 and its tagged tick messages are about a timer, which this value does not have: whatever holds it owns the clock, and `macaw_live` drives the Frame's value through its contained cell.

```test:layouts-force-value-rule
new then run with defaults matches visualize's cold run node for node; step(sim, 0) is identity; step is deterministic; alpha and its target clamp to [0, 1]; running? follows alpha and the target; pin and unpin an unknown id answer an error
```

### 9.4 Warm start {#layouts-force-warm}

`Force.warm(previous, graph, opts) :: {:ok, t} | {:error, faults}` is the next layout of a graph whose data has changed, from the last one (visualize #527, D-132, spec/14 §5.4.3):

- **A known node** (an id `previous` has) starts where it was, moving as it was: its `x`, `y`, `vx`, `vy` carried.
- **A seeded node** (the nodes slot's row has numeric `x` and `y` columns, passed as `seeds: %{id => {x, y}}`) starts at its seed, as d3 honors a given position, when it is not known.
- **Any other new node** starts at the mean position of its laid-out linked neighbors, or of every laid-out node when it has none, offset by its spiral position (§9.1), so it neither lands on a neighbor nor pulls the center force across the graph.
- **A node that has gone is forgotten.**
- The simulation is **reheated** to `alpha` (`0.3`), with d3's own `alpha_decay`, `1 − 0.001^(1/300)`, whatever the frame's ticks.
- A graph none of whose nodes `previous` knows has nothing to be warm from, and is cold (§9.3).

**How the Frame steps it** ([01-components.md](01-components.md)): on a `delivery` of the links or nodes slot, or a `bound` change of a force option, the Frame's value replaces its simulation with `warm/3` and steps it `ticks` (`3`) times, visualize's per-tick rule, so a changed `distance` moves the graph from where it stood toward the new equilibrium. Three ticks at twenty deliveries a second is d3's own pace of one tick per animation frame; thirty a tick moved a gallery node up to 78 px between ticks while a graph first swelled. While `running?/1` holds, the Frame's value declares a tick interval and the page ticks it, one `step/2` a tick, until the simulation settles (01 §3.6, macaw_live 02 §2.1): the pace is the value's (`tick_interval/1`), the timer and the monotonic milliseconds the page's. `alpha` and `ticks` are design options with defaults: set wrong, the graph is sluggish or jumpy, never wrong.

**One simulation per graph per frame** (visualize D-132): two layers reading the same links and nodes slots with equal force options share one `%Force{}`, so a link's ends are its nodes' positions in every frame. The Frame keys simulations by the slots read and the options other than `output`.

```test:layouts-force-warm-rule
warm keeps known nodes' motion, seeds unknown seeded nodes, places other new nodes about their laid-out neighbors offset by their spiral, forgets gone nodes, reheats to alpha with d3's decay, and is cold when nothing is known; two layers over one graph share one simulation
```

### 9.5 Resizing {#layouts-force-resize}

A force layout's coordinates are the plot's pixels. On a `size` transition, the Frame rescales every node's `x` and `vx` by `w' / w` and `y` and `vy` by `h' / h`, moves the center force to the new plot center, and does not reheat: a resize does not set the graph moving. `Force.rescale(sim, {w, h}, {w2, h2}) :: t` is that map.

```test:layouts-force-rescale
rescale maps positions and velocities by the size ratio, moves the center force, and leaves alpha unchanged
```

## 10. Hexbin {#layouts-hexbin}

`Macaw.Draw.Layout.Hexbin` bins points of the plane into a lattice of hexagons, d3-hexbin's (visualize spec/06 §9, #348). It is pixel binning: the Frame bins positions after projection or scaling, never data values (macaw#334 §7). For a circumradius `r`, columns are `dx = 2r · sin(π/3)` apart and rows `dy = 1.5r`, every odd row offset by half a column. A point `{x, y}` belongs to the cell whose center is nearest: `row = round(y / dy)`, `col = round(x / dx − offset)`, `offset` 0.5 for an odd row and 0 otherwise; the center is `{(col + offset) · dx, row · dy}`.

| Function | Contract |
|---|---|
| `Hexbin.bin(points, radius) :: {:ok, [cell]} \| {:error, fault}` | `points` a list of `{x, y}` (a `nil` coordinate's point is skipped, its position kept in `points` of no cell); one cell per non-empty lattice cell, `%{x, y, count, points}` (`points` the input positions, ascending), in lattice order, row then column; `radius` not a positive number is `{[:radius], {:type, :positive_number}}` |
| `Hexbin.hexagon(cx, cy, radius) :: IR.Path.t()` | the closed hexagon at the center, vertices at the angles `π/3 · i − π/6` for `i` in `0..5` measured clockwise on screen from +x: the first at −30° (upper right), pointy-topped as d3-hexbin's |
| `Hexbin.columns(cells, :cells, radius)` | one row per cell: `"x"`, `"y"`, `"count"`, `"path"` |
| `Hexbin.columns(cells, :points, radius)` | one row per binned input point in input order: `"row"`, `"cx"`, `"cy"`, `"count"` |

`points` holds input positions rather than the points themselves, so `:points` output is a gather by row, and two equal points in different rows stay two rows (visualize's map from point to cell merged them).

```test:layouts-hexbin-rule
points bin to the nearest lattice center in row-then-column order, the hexagon has the stated vertices, a non-positive radius is a fault, nil points are skipped, and two equal points in different rows stay two rows of the points output
```

## 11. Layered DAG {#layouts-layered}

`Macaw.Draw.Layout.Layered` lays out a directed graph in ranks with routed edges, Sugiyama-style: cycle breaking, rank assignment, crossing reduction, coordinate assignment and edge routing. It is the layout of the second cut's flowcharts, state, class and ER diagrams ([13-catalogs.md](13-catalogs.md)); it is new work, specified in full so the contracts anticipate it. Its algorithms are those of Graphviz's `dot` and of dagre (Gansner, Koutsofios, North and Vo 1993; Brandes and Köpf 2001; Barth, Jünger and Mutzel 2002), chosen deterministic at every tie.

### 11.1 Input {#layouts-layered-input}

`Layered.generate(layered, graph, sizes, opts) :: {:ok, Result.t()} | {:error, faults}`:

- `graph`, a `Graph` (§1.3): its links are the edges, each with its `value` as the edge's **weight** (`1` by default).
- `sizes`, one `{width, height}` per node in node order, the node's box as the layer kind measured it (text measured on the Frame's resolved measurer, which the step's context carries as `measurer`, the estimate without one, [07-draw-shapes.md](07-draw-shapes.md) §20); a negative or non-numeric size is `{[:sizes, i], {:type, :size}}`.
- `opts`: per-edge `labels: [{w, h} | nil]` (a label's box, in edge order) and `min_lengths: [pos_integer()]` (the fewest ranks an edge spans, `1` each by default).

### 11.2 Options {#layouts-layered-options}

| Option | Type | Default | Meaning |
|---|---|---|---|
| `direction` | `:tb`, `:bt`, `:lr`, `:rl` | `:tb` | the rank axis: top to bottom, bottom to top, left to right, right to left |
| `rank_sep` | non-negative number | `50` | gap between adjacent ranks |
| `node_sep` | non-negative number | `20` | gap between adjacent nodes of one rank |
| `edge_sep` | non-negative number | `10` | gap between adjacent edge routes, and between a route and a node |
| `ranker` | `:network_simplex`, `:longest_path` | `:network_simplex` | rank assignment (§11.4) |
| `crossing_passes` | positive integer | `24` | the most sweeps of crossing reduction (§11.5) |
| `align` | `:balanced`, `:ul`, `:ur`, `:dl`, `:dr` | `:balanced` | Brandes–Köpf alignment (§11.6) |
| `rank_align` | `:center`, `:start`, `:end` | `:center` | where a node sits across its rank's thickness |
| `routing` | `:orthogonal`, `:spline`, `:polyline` | `:spline` | edge routing (§11.7) |
| `margin` | non-negative number | `0` | space around the drawing |
| `simplex_pivots` | positive integer | `max(1000, 10 · edges)` | the most pivots network simplex makes (§11.4) |

### 11.3 Normalizing the graph {#layouts-layered-normalize}

The layout is computed for `:tb`; `:lr` and `:rl` swap each node's width and height first and the coordinates last, and `:bt` and `:rl` flip the rank axis last.

1. **Self-loops** (`source == target`) take no part in ranking or ordering; each is routed last as a loop (§11.7).
2. **Parallel edges** between one ordered pair are merged for ranking into one edge of the summed weight and the greatest `min_length`, and routed separately, side by side.
3. **Cycle breaking.** A depth-first search over the nodes in node order, following each node's out-edges in edge order, reverses every edge to a node on the current search stack. Reversed edges are laid out as their reverse and drawn in their own direction: the result marks them `reversed: true` and their route runs from the original source to the original target. The set reversed is a function of node and edge order alone.
4. **Edge labels.** When any edge has a label, every `min_length` is doubled and `rank_sep` halved, so every edge spans at least two ranks and a labeled edge's middle rank exists; the label is placed on the dummy node at rank `rank(source) + floor(span / 2)` of its edge, sized to the label's box (dagre's approach).

```test:layouts-layered-normalize-rule
self-loops and parallel edges are set aside and merged for ranking; DFS cycle breaking reverses exactly the back edges in node and edge order and marks them reversed; labels double min lengths and halve rank_sep
```

### 11.4 Rank assignment {#layouts-layered-rank}

Each connected component is ranked on its own, its least rank normalized to 0.

- **`:longest_path`**: each node's rank is the greatest over its in-edges of `rank(source) + min_length`, sources at 0: every edge at least its minimum length, edges pointing down.
- **`:network_simplex`** (default): ranks minimizing `Σ weight · (rank(target) − rank(source))` subject to `rank(target) − rank(source) ≥ min_length`, by Gansner et al.'s network simplex: a feasible tree grown from the longest-path ranking by tight edges, the tree's cut values computed, and while a tree edge has a negative cut value it is exchanged for the non-tree edge of least slack that reconnects the tree. **Every tie is broken by order**: the leaving edge is the first tree edge, in edge order, with a negative cut value; the entering edge the least-slack candidate first in edge order. **Pivots are bounded** by `simplex_pivots`: past the bound the current feasible ranking is kept (it is valid, only less compact) and the result says `bounded: true`, so no graph makes the layout run without limit.

**Components** are placed side by side across the rank axis in the order of their first node, `node_sep` apart.

```test:layouts-layered-rank-rule
every edge spans at least its min length; network simplex reaches the known optimum on fixtures and never exceeds the longest-path cost; ties follow order; a pivot bound keeps a feasible ranking and reports bounded; components sit side by side in first-node order
```

### 11.5 Crossing reduction {#layouts-layered-order}

An edge spanning `k > 1` ranks is split into `k − 1` **dummy nodes** of width `edge_sep` (or of its label's box at the label rank), so every edge joins adjacent ranks.

- **Initial order**: a breadth-first walk from the rank-0 nodes in node order, each rank's nodes in the order first reached; nodes no walk reaches follow in node order.
- **Sweeps**: alternately down (each rank ordered by its nodes' **barycenter**, the mean position of their neighbors in the rank above) and up (by the rank below). A node with no neighbor in the fixed rank keeps its position, and nodes of equal barycenter keep their relative order (a stable sort).
- **Transpose**: after each sweep, adjacent pairs in every rank are swapped while a swap lowers the crossings between that rank and its two neighbors.
- **Counting**: crossings between two adjacent ranks are counted by Barth, Jünger and Mutzel's accumulator tree, O(E log V), weighted by edge weight.
- **Stopping**: after `crossing_passes` sweeps, or four consecutive sweeps without improvement. The best order seen, by total weighted crossings, is kept; of equal ones, the first.

```test:layouts-layered-order-rule
long edges become dummies; a graph with a crossing-free drawing gets one on fixtures; the kept order is the best seen and the first of equals; the result is the same on every run and independent of map ordering
```

### 11.6 Coordinate assignment {#layouts-layered-coordinates}

- **Across ranks** (x in `:tb`): Brandes and Köpf's four alignments (up-left, up-right, down-left, down-right), each aligning every node with a median neighbor in the adjacent rank where no type-1 conflict (an inner segment between two dummies crossing a non-inner segment) forbids it, and compacting its blocks with separation `(width_a + width_b) / 2 + gap`, the gap being `node_sep` between two real nodes, `edge_sep` where either is a dummy. `:balanced` takes the alignment of least width, shifts the other three to align with it, and places each node at the average of its two median candidates; `:ul` … `:dr` take one alignment as it is.
- **Along ranks** (y in `:tb`): rank `r` is a band whose thickness is its tallest node; band `r + 1` begins `rank_sep` after band `r` ends. A node sits at its band's center (`rank_align: :center`), start or end.
- **Normalization**: the drawing is translated so its least x and y are `margin`; `width` and `height` are the extent plus `margin` on each side.

```test:layouts-layered-coordinates-rule
no two nodes of a rank overlap or come closer than their gap; balanced places a node at the average of its median candidates; ranks are rank_sep apart by their tallest node; the drawing starts at the margin; lr and bt are the tb drawing swapped and flipped
```

### 11.7 Edge routing {#layouts-layered-routing}

Every route starts and ends on its node's boundary: the point where the segment from the node's center toward the next waypoint crosses the node's box.

- **`:polyline`**: the boundary point at the source, each dummy's center, the boundary point at the target.
- **`:spline`** (default): the polyline's points through the uniform cubic B-spline of `Macaw.Draw.Shape`'s `:basis` curve ([07-draw-shapes.md](07-draw-shapes.md)), its ends clamped to the two boundary points, so a route bends through the dummies' channel and meets each node where the polyline does.
- **`:orthogonal`**: axis-parallel segments only.
  - **Ports**: the edges leaving a node's rank-facing side get distinct ports spread evenly across that side, `edge_sep` apart at least, ordered by the cross-axis position of their next waypoint so routes leaving one node do not cross at it; entering edges likewise on the opposite side.
  - **Channels**: between ranks `r` and `r + 1`, each route that must move across the rank axis runs a horizontal segment (in `:tb`) on a **track** of that channel. Overlapping horizontal spans never share a track: tracks are assigned by sorting the spans by their left end, ties by edge order, and giving each the first free track (interval-graph coloring). Tracks are `edge_sep` apart, centered in the channel; when they do not fit, the channel is widened to `(tracks + 1) · edge_sep` before the ranks' positions are fixed, so routes never overlap.
  - A route goes from its port straight along the rank axis to its track, across to the cross-axis position of its next waypoint (a dummy's center or the target's port), and on along the rank axis, repeating per channel.
- **Self-loops** leave the node's trailing side (right in `:tb`) at a third of its height and re-enter at two thirds, extending `node_sep / 2` beyond it, as a rectangle-cornered path under `:orthogonal` and a cubic under the other routings.
- **Parallel edges** between one pair are routed side by side, `edge_sep` apart across their common course, in edge order.
- **Labels** sit at their label dummy's position.

### 11.8 Result and columns {#layouts-layered-result}

`%Layered.Result{}` holds `nodes` (`%{id, row, x, y, width, height, rank, order}`, `x`, `y` the center), `edges` (`%{index, row, source, target, points, path, reversed, label}`: `points` the route's waypoints, `path` its `IR.Path`, `label` the label's center or `nil`), `width`, `height`, `crossings` (the kept order's weighted count) and `bounded`.

`Layered.columns(result, :nodes)` answers `"row"`, `"id"`, `"x"`, `"y"`, `"x0"`, `"y0"`, `"x1"`, `"y1"`, `"rank"`, `"order"`; `:edges` answers `"row"`, `"source"`, `"target"`, `"path"`, `"reversed"`, `"label_x"`, `"label_y"`, and the arrowhead's place and bearing at the target end, `"end_x"`, `"end_y"`, `"end_angle"`, so an edge kind draws its marker without reading the path.

```test:layouts-layered-routing-rule
every route starts and ends on its nodes' boxes; orthogonal routes have axis-parallel segments only, distinct ports and never share a track over an overlapping span; spline routes pass through the clamped ends; a reversed edge is drawn source to target; labels sit at their dummy; columns carry arrowhead place and bearing
```

```test:layouts-layered-faults
a size that is no box, a min length below 1, a label that is no box and an unknown option spelling are faults with paths; an empty graph answers an empty result of size 2 * margin
```

## 12. Sequence lanes {#layouts-sequence}

`Macaw.Draw.Layout.Sequence` lays out a sequence diagram: participants as lanes across, events down. New work for the second cut ([13-catalogs.md](13-catalogs.md)); the text form that produces its input is [02-document.md](02-document.md)'s.

### 12.1 Input {#layouts-sequence-input}

`Sequence.generate(sequence, participants, events) :: {:ok, Result.t()} | {:error, faults}`:

- `participants`: ordered `%{id, width, height}`, the header box of each, in lane order.
- `events`: ordered, each one of:

| Event | Fields | Meaning |
|---|---|---|
| `{:message, m}` | `from`, `to`, `kind` (`:sync`, `:async`, `:reply`), `label` (`{w, h}` or `nil`), `activate` (`:target`, `:source`, or `nil`), `deactivate` (`:target`, `:source`, or `nil`) | an arrow between two lanes, or a self-message when `from == to` |
| `{:create, m}` | as a message, `to` the participant created | the target's header is placed at this event, not at the top |
| `{:destroy, id}` | | the lane ends here, with a cross |
| `{:note, n}` | `over` (one or two participant ids), or `left_of` / `right_of` one id; `size` `{w, h}` | a note box |
| `{:open, f}` | `kind` (a string the catalog names: `"loop"`, `"alt"`, `"opt"`, `"par"`, …), `label` `{w, h}` | a fragment begins |
| `{:section, s}` | `label` `{w, h}` | a new section of the open fragment (an `else`) |
| `{:close, nil}` | | the innermost fragment ends |
| `{:gap, h}` | | vertical space |

A participant named by an event and not listed is `{[:events, i, field], {:unknown_participant, id}}`; a `:close` or `:section` with no open fragment, a fragment left open at the end, a `deactivate` of a lane with no open activation, and a message from or to a destroyed lane are each a fault at their event's path.

### 12.2 Options {#layouts-sequence-options}

| Option | Default | Meaning |
|---|---|---|
| `participant_sep` | `40` | least gap between adjacent participants' boxes |
| `message_sep` | `16` | vertical space between consecutive events |
| `label_pad` | `8` | space around a message label |
| `self_width`, `self_height` | `30`, `24` | a self-message loop's extent |
| `activation_width` | `10` | an activation bar's width |
| `activation_offset` | `5` | the shift of each nested activation |
| `fragment_pad` | `10` | a fragment's inset around its contents, and per nesting level |
| `note_pad` | `10` | the space around a note beside a lane |
| `mirror` | `false` | repeat the participant boxes at the bottom |
| `margin` | `0` | space around the drawing |

### 12.3 Lanes across {#layouts-sequence-lanes}

Lane centers are placed left to right. Lane 0's center is `margin + width_0 / 2`, and each next gap starts at `(width_i + width_{i+1}) / 2 + participant_sep`. Then every requirement widens the gaps:

- a message between lanes `a < b` needs `x_b − x_a ≥ label_w + 2 · label_pad`;
- a self-message on lane `a`, or a note `right_of` it, needs the gap after `a` to hold `self_width + label_w + label_pad` (or the note's width plus `note_pad`); a note `left_of` it, the gap before;
- a note `over` lanes `a ≤ b` needs `x_b − x_a + 2 · note_pad ≥ note_w` (over one lane, centered on it).

Requirements are applied in order of their span, narrowest first, then event order; a deficit is added to the **last** gap the requirement spans, so a long label widens the gap nearest its target, as Mermaid's sequence layout does. The result is a pure function of the participants and events.

### 12.4 Events down {#layouts-sequence-events}

Headers occupy `[margin, margin + H]`, `H` the tallest header (a created participant's header is placed at its create event instead, and its lifeline starts below it). A cursor `y` starts at `margin + H + message_sep` and each event advances it:

- a message: its label sits above the arrow; the arrow's `y` is `cursor + label_h + label_pad`; the cursor advances past it by `message_sep`. A self-message's arrow leaves at `y`, runs `self_width` right and returns at `y + self_height`;
- a note: its box's top at the cursor, the cursor past its bottom by `message_sep`;
- `:open`: a fragment's top at the cursor; the cursor advances by its label's height plus `fragment_pad`. `:section` draws a divider at the cursor and advances by its label's height plus `fragment_pad`. `:close` sets the fragment's bottom at `cursor + fragment_pad` and advances past it;
- `:gap`: the cursor advances by its height.

**Activations** are stacks per lane: a message's `activate` opens a bar on that lane at the arrow's `y`, nested at depth `d` (1 for the first) with its center at `x_lane + (d − 1) · activation_offset`; a `deactivate` closes the innermost at the arrow's `y`; a bar still open at the end closes at the last event's `y`. An arrow ends at the edge of the target lane's innermost open bar, not at its center.

**Fragments** span, across, the lanes their events touch and the participants their notes cover, each side padded by `fragment_pad` times its nesting depth beyond the outermost bar or note edge, so a nested fragment sits inside its parent.

Lifelines run from each header's bottom to the last event plus `message_sep` (or to its destroy event). With `mirror`, the headers repeat below them.

### 12.5 Result and columns {#layouts-sequence-result}

`%Sequence.Result{}` holds `participants` (`%{id, x, header: {x0, y0, x1, y1}, footer, lifeline: {y0, y1}}`), `messages` (`%{index, from, to, kind, x0, x1, y, path, label}`: `path` the arrow's `IR.Path`, a three-segment loop for a self-message), `activations` (`%{lane, depth, x0, y0, x1, y1}`), `notes`, `fragments` (`%{kind, depth, x0, y0, x1, y1, sections: [y], label}`), `destroys` (`%{lane, x, y}`), `width` and `height`. `Sequence.columns(result, output)` answers each as columns with `"row"` the event's index (an event-list row of the frame's text form, [02-document.md](02-document.md)).

```test:layouts-sequence-across
lane gaps are wide enough for every label, self-message and note, deficits go to the last spanned gap narrowest first, and the result is a pure function of input
```

```test:layouts-sequence-down
events advance the cursor as stated; activations nest with offset and arrows end at the innermost bar; fragments enclose their events and nest inside their parents; creates place headers at the event and destroys end lifelines; unbalanced activations and fragments and unknown participants are faults with event paths
```

## 13. Swimlanes {#layouts-swimlanes}

`Macaw.Draw.Layout.Swimlanes` is a layered graph (§11) banded into lanes: an activity diagram or a process map whose nodes each belong to one lane (a team, a system). New work for the second cut.

### 13.1 Input and options {#layouts-swimlanes-input}

`Swimlanes.generate(swimlanes, graph, sizes, lanes, opts) :: {:ok, Result.t()} | {:error, faults}`: `graph` and `sizes` as §11.1; `lanes`, ordered `%{id, label: {w, h}}`; and `opts[:lane_of]`, the lane id of each node in node order. A node of no listed lane is `{[:lane_of, i], {:unknown_lane, id}}`. Every option of §11.2 applies, with `direction` limited to `:lr` (lanes stacked top to bottom, flow left to right, the default) and `:tb` (lanes side by side, flow downward), plus:

| Option | Default | Meaning |
|---|---|---|
| `lane_sep` | `0` | gap between lanes |
| `lane_pad` | `16` | space inside a lane around its nodes |
| `lane_min` | `60` | a lane's least thickness |
| `header` | `30` | the lane header's thickness, along the flow axis, holding its label |

### 13.2 Algorithm {#layouts-swimlanes-algorithm}

1. **Ranks** along the flow axis are §11.3 and §11.4 over the whole graph, so a flow's order is the graph's whatever lanes its steps are in.
2. **Order within a rank is grouped by lane**: every rank's nodes are ordered first by their lane's index, then by §11.5's crossing reduction restricted to permutations within one lane's group. A dummy at rank `r` of an edge from lane `a` to lane `b` belongs to `a` while `r` is at most the middle rank of the edge's span and to `b` after it, so a cross-lane edge changes lanes once.
3. **Coordinates across the flow**: each lane's nodes are placed by §11.6 over that lane's nodes alone (alignment with neighbors in other lanes ignored), offset into the lane's band. A lane's band is `max(lane_min, extent of its nodes + 2 · lane_pad)` thick, and lanes are stacked in order, `lane_sep` apart. The flow axis starts after `header`.
4. **Routing** is §11.7, `:orthogonal` by default here; a route crossing a lane boundary crosses it perpendicularly.

### 13.3 Result and columns {#layouts-swimlanes-result}

`%Swimlanes.Result{}` is §11.8's with `lanes`: `%{id, x0, y0, x1, y1, label_x, label_y}`, the band and its label's center in the header. `Swimlanes.columns(result, :lanes | :nodes | :edges)`.

```test:layouts-swimlanes-rule
every node lies inside its lane's band with lane_pad around it; lanes are at least lane_min and stacked in order; ranks are the whole graph's; a cross-lane edge's dummies change lane once; an unknown lane is a fault
```

## 14. Gantt time grid {#layouts-gantt}

`Macaw.Draw.Layout.Gantt` lays out tasks as bars against a time axis, in rows grouped by section, with dependency arrows and the grid behind them. New work for the second cut. Times are mapped through a time scale of [06-draw-scales.md](06-draw-scales.md), and its ticks are the grid.

### 14.1 Input {#layouts-gantt-input}

`Gantt.generate(gantt, tasks, scale) :: {:ok, Result.t()} | {:error, faults}`, `scale` a `Macaw.Draw.Scale.Time` (or `Linear`, for a grid of numbers) whose range is the plot's width. Each task is `%{id, row, section, start, end, milestone, progress, after}`:

| Field | Type | Meaning |
|---|---|---|
| `id` | term | the task's id |
| `row` | integer or `nil` | the input row it came from |
| `section` | string or `nil` | its group; `nil` is the unnamed first section |
| `start` | an instant (a `DateTime`, `NaiveDateTime` or `Date`) or number, or `nil` | its start |
| `end` | instant or number, `{duration, unit}`, or `nil` | its end, or its length from the start, `unit` one of `:second`, `:minute`, `:hour`, `:day`, `:week` |
| `after` | list of ids | it starts at the latest end among these, when `start` is `nil` |
| `milestone` | boolean | a point in time rather than a span |
| `progress` | number in `[0, 1]` or `nil` | the done share |

**Resolving times**, in task order, as a topological walk of `after`: a task's start is `start`, else the latest end of its `after` tasks, else the previous task's end (Mermaid's rule), else `{:error, [{[:tasks, i, :start], :required}]}` for the first task. Its end is `end`, or `start` plus the duration, adding seconds for `:second` to `:hour` and **calendar days in UTC** for `:day` and `:week` (a `Date` start adds days), or its start for a milestone. An `after` naming no task is `{[:tasks, i, :after], {:unknown_task, id}}`; a cycle of `after` is `{[:tasks, i, :after], {:cycle, ids}}`; an end before its start is `{[:tasks, i, :end], :before_start}`.

### 14.2 Options {#layouts-gantt-options}

| Option | Default | Meaning |
|---|---|---|
| `row_height` | `24` | a row's height |
| `row_pad` | `4` | space above and below a bar within its row |
| `section_header` | `0` | extra space before each section's first row (a heading); `0` puts section names beside the rows |
| `milestone_size` | `0.6` | a milestone diamond's size as a share of the bar height |
| `elbow` | `8` | how far a dependency arrow leaves the end before turning |
| `now` | `nil` | an instant to mark with a line; never the clock: the Frame passes the render's `now` ([05-data-and-state.md](05-data-and-state.md)) |
| `excludes` | `[]` | `[{from, to}]` spans to shade (weekends, holidays), already expanded by the caller |
| `ticks` | `nil` | the tick count or interval passed to the scale's ticks |

### 14.3 Layout {#layouts-gantt-layout}

- **Rows**: sections in order of first appearance, tasks in input order within their section; row `k` occupies `[top_k, top_k + row_height]`, rows stacked from 0 with `section_header` before each section's first.
- **Bars**: `x0 = scale(start)`, `x1 = scale(end)`, `y0 = top + row_pad`, `y1 = top + row_height − row_pad`; with `progress`, a progress bar from `x0` to `x0 + progress · (x1 − x0)`. A milestone is a diamond centered at `{scale(start), row middle}` of half-diagonal `milestone_size · (row_height − 2 · row_pad) / 2`.
- **Dependencies**: one arrow per `after` edge, from the predecessor's end to the successor's start, orthogonal: right from `{x1_p, mid_p}` by `elbow`, then along the row axis to the successor's row middle, then right into `{x0_s, mid_s}`. When `x0_s < x1_p + 2 · elbow`, it routes around: right by `elbow`, along the row axis to the row boundary just above the successor's row, left to `x0_s − elbow`, down to its middle and right into the start.
- **Grid**: one vertical line per tick of the scale's `ticks/2` at its x, spanning every row; one shaded rectangle per `excludes` span clipped to the range; the `now` line at `scale(now)` when inside the range; section bands alternating for the layer kind's styles.

`%Gantt.Result{}` holds `rows`, `bars`, `milestones`, `dependencies` (with `path`), `grid` (`%{x, tick}`), `shades`, `now`, `sections` (`%{name, y0, y1}`) and `height`. `Gantt.columns/2` answers each as columns, `"row"` the task's input row.

```test:layouts-gantt-rule
starts resolve from start, after or the previous end, days add in UTC, milestones are diamonds at their start, dependency arrows leave ends and enter starts and route around a backward start, grid lines are the scale's ticks, now is drawn only when given and in range, and unknown, cyclic or inverted tasks are faults at their paths
```

## 15. Radial tree {#layouts-radial}

`Macaw.Draw.Layout.Radial` draws a tree or a dendrogram in polar coordinates: the root at the center, depth outward, siblings around. New work for the second cut, over `Tree` (§3.2) and `Cluster` (§3.3).

### 15.1 Options {#layouts-radial-options}

| Option | Type | Default | Meaning |
|---|---|---|---|
| `layout` | `:tree`, `:cluster` | `:tree` | the tidy tree or the dendrogram |
| `radius` | positive number | `1` | the deepest level's radius |
| `inner_radius` | non-negative number below `radius` | `0` | the root's level; depth 1 starts beyond it |
| `start_angle` | number | `0` | the angle of the first leaf, radians clockwise from 12 o'clock |
| `extent` | number in `(0, 2π]` | `2π` | the angular span |
| `center` | `{cx, cy}` | `{0, 0}` | where the root sits |
| `separation` | function of two nodes | `(siblings ? 1 : 2) / a.depth` | d3's radial separation, which narrows gaps toward the center |

### 15.2 Algorithm {#layouts-radial-algorithm}

The chosen layout runs in raw mode (no `size`), with the separation above (a depth of 0 read as 1). With `left` and `right` its least and greatest `x` and `s = separation(left, right)`:

- **A full circle** (`extent == 2π`): `angle = start_angle + extent · (x − left.x + s / 2) / (right.x − left.x + s)`, so the first and last leaves are as far apart across the start as any neighbors, never on top of each other.
- **A partial span**: `angle = start_angle + extent · (x − left.x) / (right.x − left.x)` (`start_angle` when `right.x == left.x`).
- **Radius**: `inner_radius + (radius − inner_radius) · y / max_y`, `y` the layout's depth (all leaves at `max_y` under `:cluster`); the root, at depth 0, at `inner_radius`, drawn at the center when it is 0.
- **Position**: `x = cx + r · sin(angle)`, `y = cy − r · cos(angle)`.

Every node gains `angle`, `radius`, `x` and `y`.

### 15.3 Links and columns {#layouts-radial-links}

`Links.radial(shape, {a0, r0}, {a1, r1}, center) :: IR.Path.t()`, parent to child:

- `:curve` (default): d3's `linkRadial`, a cubic from the parent to the child with control points at the mid radius `rm = (r0 + r1) / 2`, at the parent's angle and at the child's.
- `:elbow`: an arc at the parent's radius from the parent's angle to the child's (the shorter way, sweep by sign), then the radial line out to the child.
- `:line`: the straight segment.

`Radial.columns(root, :nodes)` answers `"row"`, `"id"`, `"depth"`, `"value"`, `"angle"`, `"radius"`, `"x"`, `"y"`, and a label's suggested `"anchor"`: `"start"` for an angle in `[0, π)`, `"end"` otherwise, so labels read outward; `:links` answers `"row"`, `"source"`, `"target"`, `"path"`.

```test:layouts-radial-rule
a full circle leaves one separation between the last and first leaves; a partial span reaches both ends; the root sits at the center at inner radius 0; radial curve, elbow and line links match their definitions; anchors flip at pi
```

## 16. Performance {#layouts-performance}

Bounds are in **reductions**, with milliseconds reported beside them by the benchmark harness ([12-performance.md](12-performance.md)), which pins each constant at the first commit; these are the shapes the gates hold:

| Layout | Bound |
|---|---|
| stratify, tree, cluster, partition, treemap (`:slice`, `:dice`, `:slice_dice`, `:binary`) | linear in nodes: ten times the nodes costs under eleven times the reductions |
| treemap `:squarify`, pack | under `n log n` shape: ten times the nodes under fourteen times |
| sankey | `iterations · (nodes + links · log links)`: ten times the links under fourteen times at fixed iterations |
| chord | `n²` in groups, `n` the matrix side |
| force, one tick | `n²` in nodes plus linear in links; the Frame's `budget` for a force layer caps its nodes so one delivery's `ticks` stay inside the frame budget of [12-performance.md](12-performance.md) |
| hexbin | linear in points plus `cells · log cells` |
| layered | crossing reduction `passes · E log V`; network simplex bounded by `simplex_pivots`; routing linear in route segments plus `tracks · log tracks` per channel |
| sequence, gantt | linear in events or tasks (plus `log` for the gap requirements' sort) |

**Layers read columns, never rows.** No function here takes `Macaw.Data.Table` rows; the Frame reads a slot's role columns once per delivery and passes lists (macaw_data#294, [05-data-and-state.md](05-data-and-state.md)).

```test:layouts-cost-shapes
for each layout, the reductions of a tenfold input stay within the ratio its row states, measured by the harness, with ms reported beside
```

## 17. What is not carried over {#layouts-not-carried}

- **`Visualize.Layout.Force.Simulation`, the GenServer**, its timer, its tagged ticks, its subscribers, and the `Force` facade's delegating functions. The pure value of §9 replaces it; the process around it is `macaw_live`'s generic contained cell, as for every `:contained` component, and visualize's `Board.Server` is not carried over either.
- **The examples' force demo and heat input** (visualize spec/06 §8.4): the examples app is out of scope (macaw#334 §14).
- **Setters** (`Tree.size/2`, `Treemap.tile/2`, `Sankey.node_align/2`, …), replaced by `new/1` (§1.1).
- **`stratify/2`'s accessors over row maps through `Visualize.Data.Table.get/2`**: the Frame passes the role columns (§1.3).
- **Atom names in documents**: a document names an option value as a string, read by spelling (§1.2).
- **Raising on data**: no root, an unknown node, an unknown output, a bad option are values here.

## Decisions made in this file {#layouts-decisions}

1. **One door for options.** Each layout is built by `new/1`, which checks every option and answers every fault at once; visualize's guarded setters are dropped, since a pipeline of setters cannot report several faults or avoid a `FunctionClauseError` on a document's value. An argument of the wrong Elixir shape is a type fault, as every `Macaw.Draw` function answers it (06 §1.2), though the Frame never builds one.
2. **stratify reports what it drops.** Rows the root does not reach are answered as `unreached`, and a duplicate id is a fault; visualize dropped the first silently and let the second resolve arbitrarily. A summary that says "3 rows not drawn" is better than a tree that silently lacks them.
3. **`sum/2`'s function takes the node**, not its datum, so a column read by row index and a nested datum read by key are both one-argument functions.
4. **Network layouts share `Graph`.** The node order, the `nodes` slot and the faults for unknown endpoints, which visualize kept in its chart transform, move into `Macaw.Draw` so chord, sankey, force, layered and swimlanes read one structure, and output rows join back to slot rows by index instead of by id.
5. **The chord ring ratio (0.9) is an option** of the layout rather than a constant of the chart step.
6. **The force simulation is a pure value** with `step/2`, `warm/3`, `reheat/2`, `pin/4` and `rescale/3`; the Frame steps it `ticks` times on a delivery or a bound change, and while `running?/1` holds the Frame's value declares a tick interval and is stepped on the page's ticks ([01-components.md](01-components.md) §3.6, macaw_live 02-contained-cells.md §2.1). The pace is the value's, the clock the page's.
7. **A resize rescales a force layout without reheating it.** visualize re-ran a cold layout at a new size; rescaling keeps the user's mental map.
8. **Hexbin keeps input positions in a cell**, not the points themselves, so equal points in different rows stay distinct. visualize's spec called the hexagons flat-topped; its code, d3-hexbin's, draws them pointy-topped, and this file states what the code does.
9. **The layered layout** is DFS cycle breaking in input order, network simplex with a pivot bound and order tie-breaks, barycenter sweeps with transpose and Barth–Jünger–Mutzel counting, Brandes–Köpf balanced coordinates, and three routings; labels by dagre's doubled ranks. Every tie is broken by input order so goldens are stable.
10. **Swimlanes rank the whole graph and order within lanes**, and place each lane's nodes by Brandes–Köpf over the lane alone; a cross-lane edge's dummies change lane once, at the middle of its span.
11. **Sequence gap deficits go to the last spanned gap**, narrowest requirement first, as Mermaid's sequence layout does.
12. **Gantt durations of days and weeks are UTC calendar days**, and an unstarted task follows the previous task's end, Mermaid's rule; `now` is always passed, never read.
13. **The radial tree leaves one separation across the start of a full circle**, so its first and last leaves never coincide (visualize's `size` normalization puts them at 0 and the full width, which on a circle is one point).
