defmodule Macaw.Draw.Layout.Force do
  @moduledoc """
  The force simulation as one pure value, stepped by whoever holds it (spec/08 §9).

      iex> alias Macaw.Draw.Layout.{Force, Graph}
      iex> {:ok, graph} = Graph.new(["a"], ["b"], nil, nil, 1)
      iex> {:ok, sim} = Force.new(nodes: graph)
      iex> sim = Force.step(sim, 3)
      iex> {Force.running?(sim), length(Force.nodes(sim))}
      {true, 2}

  visualize ran it synchronously (`Force.run/1`) or as a GenServer on a 16 ms timer. Here
  it is `%Force{}`: no process, timer or subscriber. Under Macaw the Frame's contained
  value holds it and `macaw_live`'s contained cell drives it.

  - **Nodes** carry `id`, `x`, `y`, `vx`, `vy`, `fx`, `fy`; a node is placed on the
    phyllotaxis spiral (`radius = sqrt(0.5 + i) · 10`, `angle = i · π · (3 − sqrt 5)`)
    unless it is given a position, and a non-`nil` `fx` (`fy`) pins its x (y) (§9.1).
  - **A tick** sets `alpha = alpha + (alpha_target − alpha) · alpha_decay`, applies the
    forces in order (`Macaw.Draw.Layout.Force.Forces`), then integrates every free
    coordinate: `v = v · velocity_decay; p = p + v`. Nothing reads a clock or randomness,
    so equal options give equal values (§9.3).
  - **Warm start** (`warm/3`) continues a changed graph from the last layout, and
    `rescale/3` maps a layout to a new plot size without reheating it (§9.4, §9.5).

  This is visualize's `Visualize.Layout.Force` and the tick of its `Force.Simulation`, with
  the warm start of `Visualize.Chart.Transform.Force`; the GenServer, its timer, tagged
  ticks and subscribers are not carried over (spec/08 §17).
  """

  alias Macaw.Draw.Layout
  alias Macaw.Draw.Layout.{Graph, Links}
  alias Macaw.Draw.Layout.Force.Forces

  @alpha_min 0.001
  # d3's alphaDecay, 1 - 0.001^(1/300): a reheated graph cools as a d3 simulation does.
  @d3_decay 1 - :math.pow(0.001, 1 / 300)
  @default_forces [
    {:center, [x: 0, y: 0]},
    {:many_body, [strength: -30]},
    {:link, [distance: 30]}
  ]
  # The pace a holder steps a running simulation at, in milliseconds: visualize's
  # `Force.Simulation` ticked every 16 ms.
  @tick_interval 16

  defstruct nodes: [],
            links: [],
            forces: [],
            alpha: 1.0,
            alpha_min: @alpha_min,
            alpha_decay: @d3_decay,
            alpha_target: 0,
            velocity_decay: 0.4,
            node_rows: nil,
            link_rows: [],
            index: %{}

  @typedoc "A simulated node."
  @type sim_node :: %{
          required(:id) => term(),
          required(:x) => number(),
          required(:y) => number(),
          required(:vx) => number(),
          required(:vy) => number(),
          required(:fx) => number() | nil,
          required(:fy) => number() | nil,
          optional(atom()) => term()
        }

  @typedoc "A force and its checked options."
  @type force :: {Forces.type(), map()}

  @type t :: %__MODULE__{
          nodes: [sim_node()],
          links: [Forces.link()],
          forces: [force()],
          alpha: number(),
          alpha_min: number(),
          alpha_decay: number(),
          alpha_target: number(),
          velocity_decay: number(),
          node_rows: [non_neg_integer()] | nil,
          link_rows: [non_neg_integer()],
          index: %{term() => non_neg_integer()}
        }

  @doc "`new/1` with every option at its default: a simulation of no nodes."
  @spec new() :: {:ok, t()}
  def new, do: new([])

  @doc """
  A simulation (§9.3). Options, every one checked and every fault answered at once:

  | Option | Type | Default |
  |---|---|---|
  | `nodes` | a `Graph`, or a list of node maps each with `id` | `[]` |
  | `links` | a list of `{source, target}` node positions, or maps with `source`, `target` and optional `distance`, `strength`; `nil` takes a graph's | `nil` |
  | `forces` | a list of `{type, opts}` (`Forces`) | center, many-body −30, link 30 |
  | `alpha` | number, clamped into `[0, 1]` | `1.0` |
  | `alpha_min` | non-negative number | `0.001` |
  | `alpha_decay` | number in `[0, 1]` | `1 − alpha_min^(1/300)` |
  | `alpha_target` | number, clamped into `[0, 1]` | `0` |
  | `velocity_decay` | number in `[0, 1]`, the share of velocity kept per tick | `0.4` |
  """
  @spec new(keyword() | map()) :: {:ok, t()} | Layout.error()
  def new(opts) do
    schema = [
      {:nodes, [], {:check, &check_nodes/1}},
      {:links, nil, {:check, &check_links/1}},
      {:forces, nil, {:nil_or, {:check, &check_forces/1}}},
      {:alpha, 1.0, :number},
      {:alpha_min, @alpha_min, :non_negative_number},
      {:alpha_decay, nil, {:nil_or, {:check, &unit/1}}},
      {:alpha_target, 0, :number},
      {:velocity_decay, 0.4, {:check, &unit/1}}
    ]

    with {:ok, o} <- Layout.check(opts, schema),
         {:ok, {nodes, node_rows}, {links, link_rows}} <- graph(o.nodes, o.links) do
      decay = o.alpha_decay || 1 - :math.pow(o.alpha_min, 1 / 300)

      {:ok,
       %__MODULE__{
         nodes: initialize(nodes),
         links: links,
         forces: o.forces || default_forces(),
         alpha: clamp(o.alpha),
         alpha_min: o.alpha_min,
         alpha_decay: decay,
         alpha_target: clamp(o.alpha_target),
         velocity_decay: o.velocity_decay,
         node_rows: node_rows,
         link_rows: link_rows,
         index: nodes |> Enum.with_index() |> Map.new(fn {node, i} -> {node.id, i} end)
       }}
    end
  end

  defp default_forces do
    {:ok, forces} = check_forces(@default_forces)
    forces
  end

  defp unit(v) when is_number(v) and v >= 0 and v <= 1, do: {:ok, v}
  defp unit(_v), do: {:error, {:type, :unit_interval}}

  defp check_nodes(%Graph{} = graph), do: {:ok, graph}

  defp check_nodes(nodes) when is_list(nodes) do
    faults =
      for {node, i} <- Enum.with_index(nodes), not node?(node), do: {[i], {:type, :node}}

    {_seen, duplicates} =
      nodes
      |> Enum.with_index()
      |> Enum.reduce({MapSet.new(), []}, fn {node, i}, {seen, duplicates} ->
        id = is_map(node) && Map.get(node, :id)

        if MapSet.member?(seen, id),
          do: {seen, duplicates ++ [{[i], {:duplicate, id}}]},
          else: {MapSet.put(seen, id), duplicates}
      end)

    if faults ++ duplicates == [], do: {:ok, nodes}, else: {:error, faults ++ duplicates}
  end

  defp check_nodes(_nodes), do: {:error, {:type, :nodes}}

  defp node?(%{id: _} = node) do
    Enum.all?([:x, :y, :vx, :vy], &number_or_absent?(node, &1)) and
      Enum.all?([:fx, :fy], &(Map.get(node, &1) == nil or number_or_absent?(node, &1)))
  end

  defp node?(_node), do: false

  defp number_or_absent?(node, key),
    do: not Map.has_key?(node, key) or is_number(Map.get(node, key))

  defp check_links(nil), do: {:ok, nil}

  defp check_links(links) when is_list(links) do
    {read, faults} =
      links
      |> Enum.with_index()
      |> Enum.map_reduce([], fn
        {{s, t}, _i}, faults when is_integer(s) and is_integer(t) and s >= 0 and t >= 0 ->
          {%{source: s, target: t}, faults}

        {%{source: s, target: t} = link, i}, faults
        when is_integer(s) and is_integer(t) and s >= 0 and t >= 0 ->
          extra = Map.take(link, [:distance, :strength])

          if Enum.all?(Map.values(extra), &is_number/1),
            do: {Map.merge(%{source: s, target: t}, extra), faults},
            else: {nil, [{[i], {:type, :link}} | faults]}

        {_link, i}, faults ->
          {nil, [{[i], {:type, :link}} | faults]}
      end)

    if faults == [], do: {:ok, read}, else: {:error, Enum.reverse(faults)}
  end

  defp check_links(_links), do: {:error, {:type, :links}}

  defp check_forces(forces) when is_list(forces) do
    {read, faults} =
      forces
      |> Enum.with_index()
      |> Enum.map_reduce([], fn
        {{type, opts}, i}, faults ->
          case Forces.check(type, opts) do
            {:ok, type, values} -> {{type, values}, faults}
            {:error, more} -> {nil, faults ++ Enum.map(more, fn {path, r} -> {[i | path], r} end)}
          end

        {_force, i}, faults ->
          {nil, faults ++ [{[i], {:type, :force}}]}
      end)

    if faults == [], do: {:ok, read}, else: {:error, faults}
  end

  defp check_forces(_forces), do: {:error, {:type, :forces}}

  # Nodes and links with their rows, from a graph or from lists; a link whose end is no
  # node position is a fault.
  defp graph(%Graph{} = graph, links) do
    nodes = Enum.map(graph.ids, &%{id: &1})

    {links, link_rows} =
      if links == nil,
        do:
          {Enum.map(graph.links, fn {s, t, _v} -> %{source: s, target: t} end), graph.link_rows},
        else: {links, Enum.to_list(0..(length(links) - 1)//1)}

    ends(nodes, graph.node_rows, links, link_rows)
  end

  defp graph(nodes, links) do
    links = links || []
    ends(nodes, nil, links, Enum.to_list(0..(length(links) - 1)//1))
  end

  defp ends(nodes, node_rows, links, link_rows) do
    n = length(nodes)

    faults =
      for {link, i} <- Enum.with_index(links),
          {role, at} <- [source: link.source, target: link.target],
          at >= n,
          do: {[:links, i, role], {:unknown_node, at}}

    if faults == [],
      do: {:ok, {nodes, node_rows}, {links, link_rows}},
      else: {:error, faults}
  end

  # Each node filled without overwriting a given key: the spiral position, no velocity, no pin.
  defp initialize(nodes) do
    nodes
    |> Enum.with_index()
    |> Enum.map(fn {node, i} ->
      {x, y} = spiral(i)

      node
      |> Map.put_new(:x, x)
      |> Map.put_new(:y, y)
      |> Map.put_new(:vx, 0)
      |> Map.put_new(:vy, 0)
      |> Map.put_new(:fx, nil)
      |> Map.put_new(:fy, nil)
    end)
  end

  # The phyllotaxis spiral's i-th position about the origin (§9.1).
  defp spiral(i) do
    radius = :math.sqrt(0.5 + i) * 10
    angle = i * :math.pi() * (3 - :math.sqrt(5))
    {radius * :math.cos(angle), radius * :math.sin(angle)}
  end

  defp clamp(v), do: v |> max(0) |> min(1)

  @doc "`n` ticks of the simulation (§9.3); `step(sim, 0)` is `sim`."
  @spec step(t(), non_neg_integer()) :: t() | Layout.error()
  def step(%__MODULE__{} = sim, n) when is_integer(n) and n >= 0 do
    Enum.reduce(1..n//1, sim, fn _, sim -> tick(sim) end)
  end

  def step(sim, n),
    do: Layout.types([{sim, {:simulation, __MODULE__}}, {n, :non_negative_integer}])

  defp tick(sim) do
    alpha = sim.alpha + (sim.alpha_target - sim.alpha) * sim.alpha_decay

    nodes =
      Enum.reduce(sim.forces, sim.nodes, fn {type, opts}, nodes ->
        Forces.run(type, nodes, sim.links, alpha, opts)
      end)

    %{sim | nodes: integrate(nodes, sim.velocity_decay), alpha: alpha}
  end

  defp integrate(nodes, decay) do
    Enum.map(nodes, fn node ->
      {x, y, vx, vy} =
        case {node.fx, node.fy} do
          {nil, nil} ->
            vx = node.vx * decay
            vy = node.vy * decay
            {node.x + vx, node.y + vy, vx, vy}

          {fx, nil} ->
            vy = node.vy * decay
            {fx, node.y + vy, 0, vy}

          {nil, fy} ->
            vx = node.vx * decay
            {node.x + vx, fy, vx, 0}

          {fx, fy} ->
            {fx, fy, 0, 0}
        end

      %{node | x: x, y: y, vx: vx, vy: vy}
    end)
  end

  @doc "`run/2` for at most 300 ticks."
  @spec run(t()) :: t() | Layout.error()
  def run(sim), do: run(sim, 300)

  @doc """
  Ticks until `alpha < alpha_min` before a tick, or `max_ticks` ticks (§9.3): visualize's
  `run/1`, a cold layout from the spiral at `alpha` 1 with every option at its default.
  """
  @spec run(t(), non_neg_integer()) :: t() | Layout.error()
  def run(%__MODULE__{} = sim, max_ticks) when is_integer(max_ticks) and max_ticks >= 0 do
    Enum.reduce_while(1..max_ticks//1, sim, fn _, sim ->
      if sim.alpha < sim.alpha_min, do: {:halt, sim}, else: {:cont, tick(sim)}
    end)
  end

  def run(sim, max_ticks),
    do: Layout.types([{sim, {:simulation, __MODULE__}}, {max_ticks, :non_negative_integer}])

  @doc """
  Whether a holder that steps the simulation would see it move (§9.3): `alpha ≥ alpha_min`,
  or `alpha_target ≥ alpha_min`.
  """
  @spec running?(t()) :: boolean() | Layout.error()
  def running?(%__MODULE__{} = sim),
    do: sim.alpha >= sim.alpha_min or sim.alpha_target >= sim.alpha_min

  def running?(sim), do: Layout.types([{sim, {:simulation, __MODULE__}}])

  @doc """
  The milliseconds to the simulation's next step while it is `running?/1`, else `nil`
  (§9.4): the pace is the value's, the timer its holder's.
  """
  @spec tick_interval(t()) :: pos_integer() | nil | Layout.error()
  def tick_interval(%__MODULE__{} = sim), do: if(running?(sim), do: @tick_interval, else: nil)
  def tick_interval(sim), do: Layout.types([{sim, {:simulation, __MODULE__}}])

  @doc "`alpha` set, clamped into `[0, 1]`: d3's `alpha(a).restart()` (§9.3)."
  @spec reheat(t(), number()) :: t() | Layout.error()
  def reheat(%__MODULE__{} = sim, alpha) when is_number(alpha), do: %{sim | alpha: clamp(alpha)}

  def reheat(sim, alpha),
    do: Layout.types([{sim, {:simulation, __MODULE__}}, {alpha, :number}])

  @doc "`alpha_target` set, clamped into `[0, 1]` (§9.3)."
  @spec target(t(), number()) :: t() | Layout.error()
  def target(%__MODULE__{} = sim, target) when is_number(target),
    do: %{sim | alpha_target: clamp(target)}

  def target(sim, target),
    do: Layout.types([{sim, {:simulation, __MODULE__}}, {target, :number}])

  @doc "Pins the node `id` at `{x, y}` (§9.3): `{:ok, sim}`, or `{:error, {:unknown_node, id}}`."
  @spec pin(t(), term(), number(), number()) ::
          {:ok, t()} | {:error, {:unknown_node, term()}} | Layout.error()
  def pin(%__MODULE__{} = sim, id, x, y) when is_number(x) and is_number(y),
    do: update_node(sim, id, &%{&1 | fx: x, fy: y})

  def pin(sim, _id, x, y),
    do: Layout.types([{sim, {:simulation, __MODULE__}}, {:id, :any}, {x, :number}, {y, :number}])

  @doc "Unpins the node `id` (§9.3): `{:ok, sim}`, or `{:error, {:unknown_node, id}}`."
  @spec unpin(t(), term()) :: {:ok, t()} | {:error, {:unknown_node, term()}} | Layout.error()
  def unpin(%__MODULE__{} = sim, id), do: update_node(sim, id, &%{&1 | fx: nil, fy: nil})
  def unpin(sim, _id), do: Layout.types([{sim, {:simulation, __MODULE__}}])

  defp update_node(sim, id, fun) do
    case Map.fetch(sim.index, id) do
      {:ok, i} -> {:ok, %{sim | nodes: List.update_at(sim.nodes, i, fun)}}
      :error -> {:error, {:unknown_node, id}}
    end
  end

  @doc "The nodes with their `x`, `y`, `vx`, `vy`, in node order (§9.3)."
  @spec nodes(t()) :: [sim_node()] | Layout.error()
  def nodes(%__MODULE__{nodes: nodes}), do: nodes
  def nodes(sim), do: Layout.types([{sim, {:simulation, __MODULE__}}])

  @doc """
  The columns of the simulation (§9.3): `:nodes`, `"row"`, `"id"`, `"x"`, `"y"` in node
  order; `:links`, `"row"`, `"source"`, `"target"` (the ids), `"x0"`, `"y0"`, `"x1"`,
  `"y1"`, `"path"` (the straight line) in link order.
  """
  @spec columns(t(), atom() | String.t()) :: %{String.t() => [term()]} | Layout.error()
  def columns(%__MODULE__{} = sim, output) when is_atom(output) or is_binary(output) do
    case Layout.spell(output, [:nodes, :links]) do
      {:ok, :nodes} ->
        %{
          "row" => sim.node_rows || Enum.map(sim.nodes, fn _ -> nil end),
          "id" => Enum.map(sim.nodes, & &1.id),
          "x" => Enum.map(sim.nodes, & &1.x),
          "y" => Enum.map(sim.nodes, & &1.y)
        }

      {:ok, :links} ->
        at = List.to_tuple(sim.nodes)
        ends = Enum.map(sim.links, &{elem(at, &1.source), elem(at, &1.target)})

        %{
          "row" => sim.link_rows,
          "source" => Enum.map(ends, fn {s, _t} -> s.id end),
          "target" => Enum.map(ends, fn {_s, t} -> t.id end),
          "x0" => Enum.map(ends, fn {s, _t} -> s.x end),
          "y0" => Enum.map(ends, fn {s, _t} -> s.y end),
          "x1" => Enum.map(ends, fn {_s, t} -> t.x end),
          "y1" => Enum.map(ends, fn {_s, t} -> t.y end),
          "path" => Enum.map(ends, fn {s, t} -> Links.line({s.x, s.y}, {t.x, t.y}) end)
        }

      :error ->
        {:error, [{[:output], {:unknown, :output, output}}]}
    end
  end

  def columns(sim, output),
    do: Layout.types([{sim, {:simulation, __MODULE__}}, {output, :spelling}])

  @doc """
  The next layout of a graph whose data changed, from the last one (§9.4). `opts` are
  `new/1`'s but `nodes` and `links`, with `seeds:`, a map from id to `{x, y}` (a nodes
  slot's numeric `x` and `y`), and `alpha:` (`0.3`).

  A node `previous` knows starts where it was, moving as it was; an unknown seeded node at
  its seed; any other new node at the mean position of its laid-out linked neighbors, or
  of every laid-out node when it has none, offset by its spiral position. A node that has
  gone is forgotten. The simulation is reheated to `alpha` with d3's own decay. A graph
  none of whose nodes `previous` knows is cold, `new/1`'s at alpha 1.
  """
  @spec warm(t(), Graph.t(), keyword()) :: {:ok, t()} | Layout.error()
  def warm(%__MODULE__{} = previous, %Graph{} = graph, opts) when is_list(opts) do
    with {:ok, map} <- Layout.opts(opts, 2),
         {seeds, map} = Map.pop(map, :seeds, %{}),
         {alpha, map} = Map.pop(map, :alpha, 0.3),
         opts = Map.to_list(map),
         :ok <- check_seeds(seeds),
         :ok <- if(is_number(alpha), do: :ok, else: {:error, [{[:alpha], {:type, :number}}]}) do
      known =
        previous.nodes
        |> Enum.filter(&Map.has_key?(graph.index, &1.id))
        |> Map.new(&{&1.id, Map.take(&1, [:x, :y, :vx, :vy])})

      if map_size(known) == 0 do
        nodes = Enum.map(graph.ids, &seeded(&1, seeds))
        from_graph(graph, nodes, opts)
      else
        nodes = place(graph, known, seeds)
        from_graph(graph, nodes, [alpha: alpha, alpha_decay: @d3_decay] ++ opts)
      end
    end
  end

  def warm(previous, graph, opts),
    do: Layout.types([{previous, {:simulation, __MODULE__}}, {graph, :graph}, {opts, :list}])

  defp check_seeds(seeds) when is_map(seeds) do
    bad =
      for {id, seed} <- seeds,
          not match?({x, y} when is_number(x) and is_number(y), seed),
          do: {[:seeds, id], {:type, :point}}

    if bad == [], do: :ok, else: {:error, bad}
  end

  defp check_seeds(_seeds), do: {:error, [{[:seeds], {:type, :map}}]}

  defp seeded(id, seeds) do
    case Map.fetch(seeds, id) do
      {:ok, {x, y}} -> %{id: id, x: x, y: y}
      :error -> %{id: id}
    end
  end

  # The simulation of a graph's links over `nodes`, with the graph's rows.
  defp from_graph(graph, nodes, opts) do
    links = Enum.map(graph.links, fn {s, t, _v} -> %{source: s, target: t} end)

    with {:ok, sim} <- new([nodes: nodes, links: links] ++ opts) do
      {:ok, %{sim | node_rows: graph.node_rows, link_rows: graph.link_rows}}
    end
  end

  # Every node at its start: a known node where it was, moving as it was; a seeded one at
  # its seed; any other at its spiral offset about the mean of its laid-out neighbors, or
  # of every laid-out node when it has none (visualize spec/14 §5.4.3).
  defp place(graph, known, seeds) do
    center = mean(Map.values(known))
    ids = List.to_tuple(graph.ids)

    neighbors =
      Enum.reduce(graph.links, %{}, fn {s, t, _v}, acc ->
        acc
        |> Map.update(s, [t], &[t | &1])
        |> Map.update(t, [s], &[s | &1])
      end)

    graph.ids
    |> Enum.with_index()
    |> Enum.map(fn {id, i} ->
      case {Map.fetch(known, id), Map.fetch(seeds, id)} do
        {{:ok, motion}, _} ->
          Map.put(motion, :id, id)

        {:error, {:ok, {x, y}}} ->
          %{id: id, x: x, y: y}

        {:error, :error} ->
          laid =
            for j <- Enum.reverse(Map.get(neighbors, i, [])),
                motion = known[elem(ids, j)],
                motion != nil,
                do: motion

          {cx, cy} = if laid == [], do: center, else: mean(laid)
          {dx, dy} = spiral(i)
          %{id: id, x: cx + dx, y: cy + dy}
      end
    end)
  end

  defp mean(motions) do
    n = length(motions)
    {Enum.sum(Enum.map(motions, & &1.x)) / n, Enum.sum(Enum.map(motions, & &1.y)) / n}
  end

  @doc """
  The simulation rescaled from a plot of `{w, h}` to one of `{w2, h2}` (§9.5): every `x`
  and `vx` (and pin) by `w2 / w`, every `y` and `vy` by `h2 / h`, the center force moved to
  the new plot's center, `alpha` unchanged. A zero extent keeps its axis.
  """
  @spec rescale(t(), {number(), number()}, {number(), number()}) :: t() | Layout.error()
  def rescale(%__MODULE__{} = sim, {w, h}, {w2, h2})
      when is_number(w) and is_number(h) and is_number(w2) and is_number(h2) do
    kx = if w == 0, do: 1, else: w2 / w
    ky = if h == 0, do: 1, else: h2 / h

    nodes =
      Enum.map(sim.nodes, fn node ->
        %{
          node
          | x: node.x * kx,
            y: node.y * ky,
            vx: node.vx * kx,
            vy: node.vy * ky,
            fx: node.fx && node.fx * kx,
            fy: node.fy && node.fy * ky
        }
      end)

    forces =
      Enum.map(sim.forces, fn
        {:center, opts} -> {:center, %{opts | x: w2 / 2, y: h2 / 2}}
        force -> force
      end)

    %{sim | nodes: nodes, forces: forces}
  end

  def rescale(sim, from, to) do
    Layout.types([{sim, {:simulation, __MODULE__}}, {from, :size_pair}, {to, :size_pair}])
  end
end
