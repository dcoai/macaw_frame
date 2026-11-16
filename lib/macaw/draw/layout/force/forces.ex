defmodule Macaw.Draw.Layout.Force.Forces do
  @moduledoc """
  The seven forces of the force simulation (spec/08 §9.2), each a function of the nodes,
  the links, the temperature `alpha` and the force's options.

  | Type | Options (defaults) | Effect |
  |---|---|---|
  | `:center` | `x` (0), `y` (0), `strength` (1) | translates every position so the mean moves toward `{x, y}` by `strength`; ignores `alpha` |
  | `:many_body` | `strength` (−30), `distance_min` (1), `distance_max` (`:infinity`) | every pair directly: `v += (other − node) · strength · alpha / d²`, `d` at least `distance_min`, pairs at `d ≥ distance_max` skipped |
  | `:link` | `distance` (30), `strength` (1), `iterations` (1) | per link, `k = (d − distance) / d · alpha · strength` over the ends' `pos + vel`, added to the source's velocity and taken from the target's |
  | `:collision` | `radius` (10, or a function of a node), `strength` (1), `iterations` (1) | each overlapping pair pushed apart equally, half of `(r − d) / d · strength · alpha` each, summed over every pair before any velocity changes |
  | `:x` | `x` (0, or a function), `strength` (0.1) | `vx += (target − x) · strength · alpha` |
  | `:y` | `y` (0, or a function), `strength` (0.1) | `vy += (target − y) · strength · alpha` |
  | `:radial` | `radius` (100, or a function), `x` (0), `y` (0), `strength` (0.1) | `v += (node − center) · (radius − d) / d · strength · alpha` |

  A node is a map with `x`, `y`, `vx`, `vy`; a link a map with `source` and `target`, the
  positions of its ends in the node list, and optional `distance` and `strength` that
  override the link force's. This is visualize's `Visualize.Layout.Force.Forces`, its
  links by position and an unknown force a fault where it raised `CaseClauseError`.
  """

  alias Macaw.Draw.Layout

  @types [:center, :many_body, :link, :collision, :x, :y, :radial]

  @typedoc "A force type."
  @type type :: :center | :many_body | :link | :collision | :x | :y | :radial

  @typedoc "A simulated node."
  @type sim_node :: %{
          required(:x) => number(),
          required(:y) => number(),
          required(:vx) => number(),
          required(:vy) => number(),
          optional(atom()) => term()
        }

  @typedoc "A link between two node positions."
  @type link :: %{
          required(:source) => non_neg_integer(),
          required(:target) => non_neg_integer(),
          optional(:distance) => number(),
          optional(:strength) => number()
        }

  @doc "The force types: `[:center, :many_body, :link, :collision, :x, :y, :radial]`."
  @spec types() :: [type()]
  def types, do: @types

  @doc false
  # A force's options checked against its table: `{:ok, type, values}` or the faults, an
  # unknown type `{[], {:unknown, :force, type}}`, a bad option at its key.
  @spec check(term(), term()) :: {:ok, type(), map()} | Layout.error()
  def check(type, opts) do
    case Layout.spell(type, @types) do
      {:ok, type} ->
        with {:ok, values} <- Layout.check(opts, schema(type)), do: {:ok, type, values}

      _error ->
        {:error, [{[], {:unknown, :force, type}}]}
    end
  end

  defp schema(:center), do: [{:x, 0, :number}, {:y, 0, :number}, {:strength, 1, :number}]

  defp schema(:many_body) do
    [
      {:strength, -30, :number},
      {:distance_min, 1, :non_negative_number},
      {:distance_max, :infinity, {:check, &distance_max/1}}
    ]
  end

  defp schema(:link),
    do: [
      {:distance, 30, :number},
      {:strength, 1, :number},
      {:iterations, 1, :non_negative_integer}
    ]

  defp schema(:collision) do
    [
      {:radius, 10, {:either, [:number, {:function, 1}], :radius}},
      {:strength, 1, :number},
      {:iterations, 1, :non_negative_integer}
    ]
  end

  defp schema(:x),
    do: [{:x, 0, {:either, [:number, {:function, 1}], :x}}, {:strength, 0.1, :number}]

  defp schema(:y),
    do: [{:y, 0, {:either, [:number, {:function, 1}], :y}}, {:strength, 0.1, :number}]

  defp schema(:radial) do
    [
      {:radius, 100, {:either, [:number, {:function, 1}], :radius}},
      {:x, 0, :number},
      {:y, 0, :number},
      {:strength, 0.1, :number}
    ]
  end

  defp distance_max(:infinity), do: {:ok, :infinity}
  defp distance_max(d) when is_number(d) and d > 0, do: {:ok, d}
  defp distance_max(_d), do: {:error, {:type, :distance_max}}

  @doc """
  The nodes after the force `type` with `opts` at temperature `alpha` (§9.2). An unknown
  type is `{[], {:unknown, :force, type}}`, a bad option a fault at `[4, key]`, and a link
  whose end is not a node position `{[2, i], {:type, :link}}`.
  """
  @spec apply(type(), [sim_node()], [link()], number(), keyword()) ::
          [sim_node()] | Layout.error()
  def apply(type, nodes, links, alpha, opts)
      when is_list(nodes) and is_list(links) and is_number(alpha) and
             (is_list(opts) or is_map(opts)) do
    with {:ok, type, values} <- at(check(type, opts), 4),
         :ok <- valid_nodes(nodes),
         :ok <- valid_links(links, length(nodes)) do
      run(type, nodes, links, alpha, values)
    end
  end

  def apply(type, nodes, links, alpha, opts) do
    Layout.types([
      {type, :spelling},
      {nodes, :list},
      {links, :list},
      {alpha, :number},
      {opts, :options}
    ])
  end

  defp at({:error, [{[], reason}]}, _position), do: {:error, [{[], reason}]}

  defp at({:error, faults}, position),
    do: {:error, Enum.map(faults, fn {path, r} -> {[position | path], r} end)}

  defp at(ok, _position), do: ok

  defp valid_nodes(nodes) do
    bad =
      for {node, i} <- Enum.with_index(nodes),
          not match?(
            %{x: x, y: y, vx: vx, vy: vy}
            when is_number(x) and is_number(y) and is_number(vx) and is_number(vy),
            node
          ),
          do: {[1, i], {:type, :node}}

    if bad == [], do: :ok, else: {:error, bad}
  end

  defp valid_links(links, n) do
    bad =
      for {link, i} <- Enum.with_index(links),
          not match?(
            %{source: s, target: t}
            when is_integer(s) and is_integer(t) and s >= 0 and t >= 0 and s < n and t < n,
            link
          ),
          do: {[2, i], {:type, :link}}

    if bad == [], do: :ok, else: {:error, bad}
  end

  @doc false
  # A checked force over checked nodes and links: the simulation's own step calls this.
  @spec run(type(), [sim_node()], [link()], number(), map()) :: [sim_node()]
  def run(:center, nodes, _links, _alpha, o), do: center(nodes, o.x, o.y, o.strength)
  def run(:many_body, nodes, _links, alpha, o), do: many_body(nodes, alpha, o)
  def run(:link, nodes, links, alpha, o), do: link(nodes, links, alpha, o)
  def run(:collision, nodes, _links, alpha, o), do: collision(nodes, alpha, o)
  def run(:x, nodes, _links, alpha, o), do: toward(nodes, :x, :vx, o.x, o.strength, alpha)
  def run(:y, nodes, _links, alpha, o), do: toward(nodes, :y, :vy, o.y, o.strength, alpha)
  def run(:radial, nodes, _links, alpha, o), do: radial(nodes, alpha, o)

  defp center([], _cx, _cy, _strength), do: []

  defp center(nodes, cx, cy, strength) do
    n = length(nodes)
    {sx, sy} = Enum.reduce(nodes, {0, 0}, fn node, {sx, sy} -> {sx + node.x, sy + node.y} end)
    dx = (sx / n - cx) * strength
    dy = (sy / n - cy) * strength
    Enum.map(nodes, &%{&1 | x: &1.x - dx, y: &1.y - dy})
  end

  # Every pair directly, O(n²) per tick; no Barnes–Hut approximation.
  defp many_body(nodes, _alpha, _o) when length(nodes) < 2, do: nodes

  defp many_body(nodes, alpha, %{strength: strength, distance_min: dmin, distance_max: dmax}) do
    indexed = Enum.with_index(nodes)

    Enum.map(indexed, fn {node, i} ->
      {dvx, dvy} =
        Enum.reduce(indexed, {0, 0}, fn
          {_other, ^i}, acc ->
            acc

          {other, _j}, {vx, vy} ->
            dx = other.x - node.x
            dy = other.y - node.y
            d2 = dx * dx + dy * dy

            if within?(d2, dmax) do
              d = max(:math.sqrt(d2), dmin)
              k = strength * alpha / (d * d)
              {vx + dx * k, vy + dy * k}
            else
              {vx, vy}
            end
        end)

      %{node | vx: node.vx + dvx, vy: node.vy + dvy}
    end)
  end

  defp within?(_d2, :infinity), do: true
  defp within?(d2, dmax), do: d2 < dmax * dmax

  defp link(nodes, [], _alpha, _o), do: nodes

  defp link(nodes, links, alpha, o) do
    Enum.reduce(1..o.iterations//1, nodes, fn _, nodes ->
      at = List.to_tuple(nodes)

      pushes =
        Enum.reduce(links, %{}, fn link, pushes ->
          source = elem(at, link.source)
          target = elem(at, link.target)
          distance = number(Map.get(link, :distance, o.distance), o.distance)
          strength = number(Map.get(link, :strength, o.strength), o.strength)
          dx = target.x + target.vx - source.x - source.vx
          dy = target.y + target.vy - source.y - source.vy
          d = max(:math.sqrt(dx * dx + dy * dy), 0.001)
          k = (d - distance) / d * alpha * strength
          fx = dx * k
          fy = dy * k

          pushes
          |> Map.update(link.source, {fx, fy}, fn {vx, vy} -> {vx + fx, vy + fy} end)
          |> Map.update(link.target, {-fx, -fy}, fn {vx, vy} -> {vx - fx, vy - fy} end)
        end)

      push(nodes, pushes)
    end)
  end

  # Velocities changed by the summed pushes of each node position.
  defp push(nodes, pushes) do
    nodes
    |> Enum.with_index()
    |> Enum.map(fn {node, i} ->
      case Map.fetch(pushes, i) do
        {:ok, {dvx, dvy}} -> %{node | vx: node.vx + dvx, vy: node.vy + dvy}
        :error -> node
      end
    end)
  end

  # Every overlapping pair pushed apart along its axis, each node by half the overlap
  # (D-44): displacements summed over all pairs before any velocity changes, so the result
  # does not depend on node order and imparts no net momentum.
  defp collision(nodes, alpha, o) do
    radius = by_node(o.radius)

    Enum.reduce(1..o.iterations//1, nodes, fn _, nodes ->
      indexed = Enum.with_index(nodes)

      radii =
        indexed |> Enum.map(fn {node, _i} -> number(radius.(node), 0) end) |> List.to_tuple()

      pushes =
        for {a, i} <- indexed, {b, j} <- indexed, i < j, reduce: %{} do
          acc ->
            r = elem(radii, i) + elem(radii, j)
            dx = a.x - b.x
            dy = a.y - b.y
            d2 = dx * dx + dy * dy

            if d2 < r * r do
              d = max(:math.sqrt(d2), 0.001)
              k = (r - d) / d * o.strength * alpha * 0.5

              acc
              |> Map.update(i, {dx * k, dy * k}, fn {vx, vy} -> {vx + dx * k, vy + dy * k} end)
              |> Map.update(j, {-dx * k, -dy * k}, fn {vx, vy} -> {vx - dx * k, vy - dy * k} end)
            else
              acc
            end
        end

      push(nodes, pushes)
    end)
  end

  defp toward(nodes, axis, velocity, target, strength, alpha) do
    target = by_node(target)

    Enum.map(nodes, fn node ->
      k = (number(target.(node), 0) - Map.fetch!(node, axis)) * strength * alpha
      Map.put(node, velocity, Map.fetch!(node, velocity) + k)
    end)
  end

  defp radial(nodes, alpha, o) do
    radius = by_node(o.radius)

    Enum.map(nodes, fn node ->
      dx = node.x - o.x
      dy = node.y - o.y
      d = max(:math.sqrt(dx * dx + dy * dy), 0.001)
      k = (number(radius.(node), 0) - d) / d * o.strength * alpha
      %{node | vx: node.vx + dx * k, vy: node.vy + dy * k}
    end)
  end

  defp by_node(f) when is_function(f, 1), do: f
  defp by_node(n), do: fn _node -> n end

  defp number(v, _default) when is_number(v), do: v
  defp number(_v, default), do: default
end
