defmodule Macaw.Frame.Coordinates.Layout do
  @moduledoc """
  The layout model (spec/03 §9): a layout assigns the positions, and **the frame runs its
  layout once** per realization; its layers read the layout's outputs.

  - **What it owns** (§9.1): the key `layout` (absent when the frame's layers lay
    themselves out by their spatial steps, as the catalog's hierarchies and graphs do,
    spec/13 §5), a node of `kind` (or `op`, a layout's
    name: `tree`, `cluster`, `pack`, `partition`, `treemap`, `sankey`, `chord`, `force`),
    its options, and its slots: `nodes` (a hierarchy's single slot, a graph's optional
    node slot) and `links` (a graph's flows). A hierarchy's rows carry `id` and `parent`
    (and `value`); a network's links `source`, `target` and `value`, its nodes `id`. An op
    the drawing library lacks is `{:unknown, :layout, name}` at the layout's `kind`. The
    default margin is zero.
  - **One run per realization** (§9.2): `realize/3` runs the layout over its slots'
    deliveries through `Macaw.Draw.Layout`'s modules and holds one table per output
    (`nodes`, `links`, `groups`, `chords`) as the model's `layout`; a layer reading
    `output: "links"` (the document's `data: %{"layout" => "links"}`) reads that table.
    The run repeats only on a delivery to a slot it reads and on `size`. **A warm force**
    starts from the carried simulation (`warm:`), reheated to `alpha` 0.3 and stepped at
    most 3 ticks; a cold one runs d3's 300 from alpha 1.
  - **Placement and furniture** (§9.3): every positional channel is pixels; `place/2` of
    `{id}` is the node's position; no axes on positions and no grid; `size` defaults to the
    plot, a ring's center is the plot's center.
  - **Hit-testing, writes and summary** (§9.4): a pick of a node emits its identity, of a
    link its `source` and `target` when the slot declares none; `invert/2` is `:none`; the
    summary names the layout's kind, its node and link counts, a hierarchy's depth.
  """

  @behaviour Macaw.Frame.Coordinates

  alias Macaw.Data.Operations.Option
  alias Macaw.Data.Table

  alias Macaw.Draw.Layout.{
    Chord,
    Cluster,
    Force,
    Graph,
    Hierarchy,
    Pack,
    Partition,
    Sankey,
    Tree,
    Treemap
  }

  alias Macaw.Frame.{Furniture, Labels, Scales, Writes}
  alias Macaw.Frame.Furniture.Legend
  alias Macaw.Frame.Coordinates.{Cartesian, Common, Model}
  alias Macaw.Layers.Names

  @margin %{top: 0, right: 0, bottom: 0, left: 0}
  @hierarchies %{
    "tree" => Tree,
    "cluster" => Cluster,
    "pack" => Pack,
    "partition" => Partition,
    "treemap" => Treemap
  }
  @graphs ["sankey", "chord", "force"]
  @positions ~w(x x0 x1 y y0 y1 median inner_lo inner_hi outer_lo outer_hi inner outer angle start end q1 q3 lo hi open high low close)
  @position_scales ~w(x y angle r)
  @kinds %{
    "tree" => "tree diagram",
    "cluster" => "dendrogram",
    "pack" => "circle packing",
    "partition" => "icicle",
    "treemap" => "treemap",
    "chord" => "chord diagram",
    "sankey" => "Sankey diagram",
    "force" => "network graph"
  }

  @impl true
  def name, do: :layout

  @impl true
  def keys,
    do: [
      {"layout",
       %Option{
         type: :term,
         required: false,
         doc: "the layout node: kind, options, slots; none when the layers lay out by steps"
       }}
    ]

  @doc "The layouts a layout frame may run."
  @spec ops() :: [String.t()]
  def ops, do: Enum.sort(Map.keys(@hierarchies) ++ @graphs)

  @impl true
  def validate(frame, context) when is_map(frame) and is_map(context) do
    path = Map.get(context, :path, [])

    op =
      case Map.get(frame, :layout) do
        %{} = node when not is_struct(node) ->
          name = op(node)
          if name in ops(), do: [], else: [{path ++ [:layout, :kind], {:unknown, :layout, name}}]

        _absent ->
          []
      end

    axes =
      for {node, i} <- frame |> Map.get(:axes, []) |> List.wrap() |> Enum.with_index(),
          is_map(node),
          Names.name(Map.get(node, :scale)) in @position_scales,
          do: {path ++ [:axes, i], {:axis, :model, "layout"}}

    Scales.check(frame, path) ++ op ++ axes
  end

  def validate(_frame, _context), do: []

  defp op(node) do
    case Map.get(node, :kind) || Map.get(node, :op) || Map.get(node, "op") do
      name when is_binary(name) -> name
      name when is_atom(name) and name not in [nil, true, false] -> Atom.to_string(name)
      other -> inspect(other)
    end
  end

  @doc """
  The slots a layout node reads (§9.1), each with the roles it reads from it:
  `%{"nodes" => {slot, roles}, "links" => {slot, roles}}`.
  """
  @spec slots(term()) :: %{String.t() => {String.t(), [String.t()]}}
  def slots(%{} = node) do
    hierarchy? = Map.has_key?(@hierarchies, op(node))

    for {key, roles} <- [
          nodes: if(hierarchy?, do: ~w(id parent value), else: ~w(id)),
          links: ~w(source target value)
        ],
        slot = Map.get(node, key),
        is_binary(slot) or is_atom(slot),
        into: %{},
        do: {Atom.to_string(key), {Names.name(slot), roles}}
  end

  def slots(_node), do: %{}

  # -- scales ------------------------------------------------------------------------------

  @impl true
  def channel_scale(channel, _kind, _frame) when channel in @positions, do: :pixels
  def channel_scale("value", kind, _frame) when kind in ["rose", :rose], do: :pixels
  def channel_scale(channel, kind, frame), do: Cartesian.table(channel, kind, frame)

  @impl true
  def auto_range(_name, _node, _plot), do: :none

  # -- one run per realization (§9.2) ------------------------------------------------------

  @impl true
  def realize(%{layout: %{}} = frame, inputs, opts) when is_map(inputs) and is_list(opts),
    do: Common.realize(__MODULE__, frame, inputs, opts, @margin, &prepare(frame, &1))

  def realize(frame, inputs, opts),
    do: Common.realize(__MODULE__, frame, inputs, opts, @margin, &{:ok, &1})

  defp prepare(frame, ctx) do
    node = Map.get(frame, :layout, %{})

    slots =
      ctx.inputs |> Map.get(:slots, %{}) |> then(&if(is_map(&1), do: Names.keys(&1), else: %{}))

    reads = for {_key, {slot, _roles}} <- slots(node), do: slot

    case run(node, slots, ctx.plot, Keyword.get(ctx.opts, :warm)) do
      {:ok, run} ->
        layers =
          for layer <- List.wrap(Map.get(ctx.inputs, :layers, [])),
              is_map(layer),
              do: reading(layer, run.outputs)

        {:ok,
         %{fields: %{layout: run}, reads: reads, inputs: Map.put(ctx.inputs, :layers, layers)}}

      {:error, faults} ->
        {:error, for({p, r} <- faults, do: {ctx.path ++ [:layout | p], r})}
    end
  end

  # A layer reading an output reads its table, keyed by the output's rows.
  defp reading(%{output: output} = layer, outputs) do
    case Map.fetch(outputs, Names.name(output)) do
      {:ok, table} -> Map.put(layer, :table, table)
      :error -> Map.put(layer, :table, nil)
    end
  end

  defp reading(layer, _outputs), do: layer

  @doc """
  The layout run over its slots (§9.2): `{:ok, %{op, outputs, simulation, depth}}`,
  `outputs` a `Macaw.Data.Table` per output, or the layout's faults. `slots` holds each
  slot's `%{table: ...}`; `warm` a force simulation carried from the last realization.
  """
  @spec run(term(), term(), term(), term()) :: {:ok, map()} | {:error, list()}
  def run(node, slots, plot, warm \\ nil)

  def run(%{} = node, slots, %{width: w, height: h}, warm) when is_map(slots) do
    op = op(node)

    tables =
      Map.new(slots(node), fn {key, {slot, _roles}} ->
        {key, slots |> Map.get(slot, %{}) |> Map.get(:table)}
      end)

    cond do
      Map.has_key?(@hierarchies, op) ->
        hierarchy(Map.fetch!(@hierarchies, op), op, node, Map.get(tables, "nodes"), {w, h})

      op in @graphs ->
        graph(op, node, tables, {w, h}, warm)

      true ->
        {:error, [{[:kind], {:unknown, :layout, op}}]}
    end
  end

  def run(_node, _slots, _plot, _warm), do: {:error, [{[], {:type, {:node, :layout}}}]}

  defp hierarchy(module, op, node, table, size) do
    ids = column(table, "id")

    if ids == [] do
      {:ok,
       %{op: op, outputs: %{"nodes" => empty(), "links" => empty()}, simulation: nil, depth: 0}}
    else
      values = column(table, "value")
      opts = node |> options() |> Keyword.put_new(:size, size)

      with {:ok, root, _unreached} <- Hierarchy.stratify(ids, column(table, "parent"), []),
           %Hierarchy{} = root <- valued(root, values),
           {:ok, layout} <- module.new(opts),
           %Hierarchy{} = laid <- module.generate(layout, root),
           %{} = nodes <- module.columns(laid, :nodes, []) do
        depth = nodes |> Map.get("depth", [0]) |> Enum.max(fn -> 0 end)

        # A layout without links (a partition, a treemap) yields its nodes alone.
        outputs =
          case module.columns(laid, :links, []) do
            %{} = links -> %{"nodes" => table(nodes), "links" => table(links)}
            {:error, _none} -> %{"nodes" => table(nodes)}
          end

        {:ok, %{op: op, outputs: outputs, simulation: nil, depth: depth}}
      end
    end
  end

  defp valued(root, []), do: Hierarchy.count(root)

  defp valued(root, values),
    do: Hierarchy.sum(root, fn node -> number(Enum.at(values, node.data)) end)

  defp number(n) when is_number(n), do: n
  defp number(_n), do: 0

  defp graph(op, node, tables, {w, h}, warm) do
    links = Map.get(tables, "links")

    ids =
      case column(Map.get(tables, "nodes"), "id"),
        do: (
          [] -> nil
          ids -> ids
        )

    values =
      case column(links, "value"),
        do: (
          [] -> nil
          values -> values
        )

    with {:ok, graph} <-
           Graph.new(column(links, "source"), column(links, "target"), values, ids, 1) do
      case op do
        "sankey" ->
          with {:ok, sankey} <- Sankey.new(node |> options() |> Keyword.put_new(:size, {w, h})),
               %Sankey{} = laid <- Sankey.compute(sankey, graph),
               do:
                 outputs(
                   op,
                   %{
                     "nodes" => Sankey.columns(laid, :nodes),
                     "links" => Sankey.columns(laid, :links)
                   },
                   nil
                 )

        "chord" ->
          center = {w / 2, h / 2}
          radius = min(w, h) / 2

          with {:ok, chord} <- Chord.new(options(node)),
               {:ok, result} <- Chord.generate(chord, Chord.matrix(graph)) do
            at = [radius: radius, center: center]

            outputs(
              op,
              %{
                "groups" => Chord.columns(result, :groups, at),
                "chords" => Chord.columns(result, :chords, at)
              },
              nil
            )
          end

        "force" ->
          with {:ok, sim} <- force(graph, warm, {w, h}) do
            outputs(
              op,
              %{"nodes" => Force.columns(sim, :nodes), "links" => Force.columns(sim, :links)},
              sim
            )
          end
      end
    end
  end

  # A warm force continues from the carried simulation for at most `ticks` (3) at `alpha`
  # 0.3; a cold one is d3's 300 from alpha 1, a pure function of the graph (§9.2).
  defp force(graph, %Force{} = previous, size) do
    with {:ok, sim} <- Force.warm(previous, graph, alpha: 0.3, forces: forces(size)),
         do: {:ok, Force.step(sim, 3)}
  end

  defp force(graph, _cold, size) do
    with {:ok, sim} <- Force.new(nodes: graph, forces: forces(size)), do: {:ok, Force.run(sim)}
  end

  # d3's defaults, centered on the plot (§9.3: a layout's sizing is the plot).
  defp forces({w, h}),
    do: [{:center, [x: w / 2, y: h / 2]}, {:many_body, [strength: -30]}, {:link, [distance: 30]}]

  defp outputs(op, columns, sim) do
    case Enum.find(columns, fn {_name, value} -> not is_map(value) end) do
      nil ->
        {:ok,
         %{
           op: op,
           outputs: Map.new(columns, fn {name, c} -> {name, table(c)} end),
           simulation: sim,
           depth: 0
         }}

      {_name, error} ->
        error
    end
  end

  # A layout node's own options, by the layout's spelling.
  defp options(node) do
    for {key, value} <- Map.drop(node, [:kind, :op, :nodes, :links, "op"]),
        is_atom(key),
        do: {key, value}
  end

  defp column(%Table{} = table, field) do
    case Enum.find(Table.names(table), &Names.same?(&1, field)) do
      nil -> []
      name -> Macaw.Frame.Columns.read(table, name)
    end
  end

  defp column(_table, _field), do: []

  defp empty, do: Table.new!([])

  # A layout's columns as a table: numbers as `:number`, ids and categories as
  # `:category`, everything else (paths, nested values) `:term`.
  defp table(columns) do
    columns
    |> Enum.sort()
    |> Enum.map(fn {name, values} -> {name, type(values), values} end)
    |> Table.new()
    |> case do
      {:ok, table} ->
        table

      {:error, _faults} ->
        Table.new!(Enum.map(columns, fn {name, values} -> {name, :term, values} end))
    end
  end

  defp type(values) do
    present = Enum.reject(values, &is_nil/1)

    cond do
      present != [] and Enum.all?(present, &is_number/1) -> :number
      present != [] and Enum.all?(present, &is_binary/1) -> :category
      true -> :term
    end
  end

  # -- placement (§9.3) --------------------------------------------------------------------

  @impl true
  def context(%Model{plot: plot, layout: layout}),
    do: %{
      frame: %{width: plot.width, height: plot.height, center: [plot.width / 2, plot.height / 2]},
      prepared: layout
    }

  @impl true
  def place(%Model{layout: %{outputs: %{"nodes" => %Table{} = nodes}}}, {id}) do
    ids = column(nodes, "id")

    case Enum.find_index(ids, &Names.same?(&1, id)) do
      nil ->
        nil

      i ->
        x = at(nodes, ["x"], ["x0", "x1"], i)
        y = at(nodes, ["y"], ["y0", "y1"], i)
        if is_number(x) and is_number(y), do: {x, y}, else: nil
    end
  end

  def place(_model, _point), do: nil

  # A node's center: its `x`, else the middle of its `x0`..`x1`.
  defp at(table, [one], [lo, hi], i) do
    case Enum.at(column(table, one), i) do
      v when is_number(v) ->
        v

      _none ->
        with a when is_number(a) <- Enum.at(column(table, lo), i),
             b when is_number(b) <- Enum.at(column(table, hi), i),
             do: (a + b) / 2,
             else: (_ -> nil)
    end
  end

  @impl true
  def bend(_model, element), do: element

  @impl true
  def furniture(%Model{} = model, opts) when is_list(opts) do
    axes =
      model
      |> Furniture.axis_nodes()
      |> Enum.reject(&(Names.name(Map.get(&1, :scale)) in @position_scales))

    with {:ok, parts} <- Furniture.cartesian(model, Keyword.merge(opts, axes: axes, parts: true)) do
      Furniture.finish(
        %{
          parts
          | grid: [],
            legend: Legend.generate(model, opts),
            labels: Labels.generate(model, opts)
        },
        opts
      )
    end
  end

  def furniture(_model, _opts), do: {:error, [{[:model], {:type, :model}}]}

  @impl true
  def clip(%Model{plot: plot}), do: {:rect, 0, 0, plot.width, plot.height}

  # -- hit-testing, writes and summary (§9.4) ----------------------------------------------

  @impl true
  def invert(_model, _pixel), do: :none

  @impl true
  def writes(%Model{} = model) do
    if Map.get(Map.get(model.writes_from, :interaction, %{}), :pick) == true,
      do: %{"selection" => :identity},
      else: %{}
  end

  @impl true
  def local(%Model{sync: group}), do: Writes.keys(group, [:item])

  @doc """
  A pick (§9.4): of a node, its declared identity (its slot's, else its `id`); of a link,
  its `source` and `target` pair when the links slot declares none.
  """
  @impl true
  def gesture(%Model{} = model, %{kind: :pick, row: %{} = row} = gesture) do
    case {Map.get(gesture, :schema), row} do
      {%Macaw.Data.Schema{} = schema, _row} ->
        if Macaw.Data.Schema.identity(schema) != [],
          do: Writes.pick(model, gesture),
          else: undeclared(model, gesture, row)

      _none ->
        undeclared(model, gesture, row)
    end
  end

  def gesture(%Model{} = model, %{kind: :pick} = gesture), do: Writes.pick(model, gesture)
  def gesture(_model, _gesture), do: :none

  defp undeclared(model, gesture, row) do
    value = row |> Enum.sort() |> Enum.map(fn {k, v} -> [k, v] end)

    identity =
      cond do
        Map.has_key?(row, "source") and Map.has_key?(row, "target") ->
          %{"source" => row["source"], "target" => row["target"]}

        Map.has_key?(row, "id") ->
          %{"id" => row["id"]}

        true ->
          nil
      end

    Writes.event(model, gesture, "pick", value, identity)
  end

  @doc """
  The layers to outline when a node is hovered (§9.4): each `{layer, row}` of the link
  outputs whose `source` or `target` is the node's identity, read by column.
  """
  @spec linked(Model.t(), term()) :: [non_neg_integer()]
  def linked(%Model{layout: %{outputs: outputs}}, id) do
    case Map.get(outputs, "links") || Map.get(outputs, "chords") do
      %Table{} = links ->
        sources = column(links, "source")
        targets = column(links, "target")

        for {{s, t}, i} <- Enum.with_index(Enum.zip(sources, targets)),
            Names.same?(s, id) or Names.same?(t, id),
            do: i

      _none ->
        []
    end
  end

  def linked(_model, _id), do: []

  @impl true
  def summary(%Model{layout: %{op: op, outputs: outputs} = run, layers: layers}) do
    kinds = Enum.map(layers, &Names.name(Map.get(&1, :kind)))
    kind = if op == "partition" and "arc" in kinds, do: "sunburst", else: Map.get(@kinds, op, op)

    count = fn name ->
      case Map.get(outputs, name),
        do: (
          %Table{} = t -> Table.size(t)
          _ -> 0
        )
    end

    summary = %{
      kind: kind,
      nodes: count.("nodes") + count.("groups"),
      links: count.("links") + count.("chords")
    }

    if Map.has_key?(@hierarchies, op), do: Map.put(summary, :depth, run.depth), else: summary
  end

  def summary(_model), do: %{kind: "layout", nodes: 0, links: 0}
end
