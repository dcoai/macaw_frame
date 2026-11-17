defmodule Macaw.Draw.Layout.Radial do
  @moduledoc """
  The radial tree and radial dendrogram (spec/08 §15): a tree drawn in polar coordinates,
  the root at the center, depth outward, siblings around, over `Macaw.Draw.Layout.Tree`
  (§3.2) and `Macaw.Draw.Layout.Cluster` (§3.3).

      iex> alias Macaw.Draw.Layout.{Hierarchy, Radial}
      iex> {:ok, root, []} = Hierarchy.stratify(~w(r a b), [nil, "r", "r"], [])
      iex> {:ok, radial} = Radial.new(radius: 10)
      iex> radial |> Radial.generate(root) |> Hierarchy.descendants() |> Enum.map(&Float.round(&1.angle, 4))
      [3.1416, 1.5708, 4.7124]

  The chosen layout runs in raw mode with d3's radial separation, `(siblings ? 1 : 2) /
  a.depth` (a depth of 0 read as 1). With `left` and `right` its least and greatest `x`
  and `s = separation(left, right)`:

  - on a full circle (`extent == 2π`) the angle is
    `start_angle + extent · (x − left.x + s / 2) / (right.x − left.x + s)`, so the first and
    last leaves are one separation apart across the start (spec/08 decision 13);
  - on a partial span `start_angle + extent · (x − left.x) / (right.x − left.x)`;
  - the radius is `inner_radius + (radius − inner_radius) · y / max_y`, the root at
    `inner_radius`;
  - the position is `{cx + r · sin(angle), cy − r · cos(angle)}`.

  Every node gains `angle`, `radius`, `x` and `y`.

  Options (§15.1), checked by `new/1`:

  | Option | Type | Default |
  |---|---|---|
  | `layout` | one of `layouts/0` | `:tree` |
  | `radius` | positive number | `1` |
  | `inner_radius` | non-negative number below `radius` | `0` |
  | `start_angle` | number | `0` |
  | `extent` | number in `(0, 2π]` | `2π` |
  | `center` | `{cx, cy}` | `{0, 0}` |
  | `separation` | function of two nodes | d3's radial separation |
  """

  alias Macaw.Draw.Layout
  alias Macaw.Draw.Layout.{Cluster, Hierarchy, Links, Nodes, Tree}

  @layouts [:tree, :cluster]
  @tau 2 * :math.pi()

  defstruct layout: :tree,
            radius: 1,
            inner_radius: 0,
            start_angle: 0,
            extent: @tau,
            center: {0, 0},
            separation: nil

  @type t :: %__MODULE__{
          layout: :tree | :cluster,
          radius: number(),
          inner_radius: number(),
          start_angle: number(),
          extent: number(),
          center: {number(), number()},
          separation: (Hierarchy.t(), Hierarchy.t() -> number()) | nil
        }

  @doc "The layouts a radial tree runs over: `[:tree, :cluster]`."
  @spec layouts() :: [atom()]
  def layouts, do: @layouts

  @doc "`new/1` with every option at its default."
  @spec new() :: {:ok, t()}
  def new, do: new([])

  @doc """
  The layout of `opts` (§15.1): `{:ok, radial}` or `{:error, faults}`. An `inner_radius` not
  below `radius` is `{[:inner_radius], {:type, :below_radius}}`, an `extent` outside
  `(0, 2π]` `{[:extent], {:type, :extent}}`, a `center` that is not two numbers
  `{[:center], {:type, :point}}`.
  """
  @spec new(keyword() | map()) :: {:ok, t()} | Layout.error()
  def new(opts) do
    schema = [
      {:layout, :tree, {:member, @layouts}},
      {:radius, 1, :positive_number},
      {:inner_radius, 0, :non_negative_number},
      {:start_angle, 0, :number},
      {:extent, @tau, {:check, &extent/1}},
      {:center, {0, 0}, {:check, &center/1}},
      {:separation, nil, {:nil_or, {:function, 2}}}
    ]

    case Layout.check(opts, schema) do
      {:ok, %{inner_radius: inner, radius: radius}} when inner >= radius ->
        {:error, [{[:inner_radius], {:type, :below_radius}}]}

      {:ok, values} ->
        {:ok, struct(__MODULE__, values)}

      error ->
        error
    end
  end

  defp extent(e) when is_number(e) and e > 0 and e <= @tau + 1.0e-12, do: {:ok, e}
  defp extent(_e), do: {:error, {:type, :extent}}

  defp center({x, y}) when is_number(x) and is_number(y), do: {:ok, {x, y}}
  defp center([x, y]), do: center({x, y})
  defp center(_c), do: {:error, {:type, :point}}

  @doc "d3's radial separation: `(siblings ? 1 : 2) / a.depth`, a depth of 0 read as 1."
  @spec separation(Hierarchy.t(), Hierarchy.t()) :: float() | Layout.error()
  def separation(%Hierarchy{} = a, %Hierarchy{} = b), do: Nodes.separation(a, b) / max(a.depth, 1)
  def separation(a, b), do: Layout.types([{a, :node}, {b, :node}])

  @doc "Every node of `root` positioned on the radial tree or dendrogram (§15.2)."
  @spec generate(t(), Hierarchy.t()) :: Hierarchy.t() | Layout.error()
  def generate(%__MODULE__{} = radial, %Hierarchy{} = root) do
    separation = radial.separation || (&separation/2)

    laid =
      case radial.layout do
        :tree ->
          {:ok, tree} = Tree.new(separation: separation)
          Tree.generate(tree, root)

        :cluster ->
          {:ok, cluster} = Cluster.new(separation: separation)
          Cluster.generate(cluster, root)
      end

    nodes = Hierarchy.descendants(laid)
    left = Enum.min_by(nodes, & &1.x)
    right = Enum.max_by(nodes, & &1.x)
    s = separation.(left, right)
    max_y = nodes |> Enum.map(& &1.y) |> Enum.max()
    full? = abs(radial.extent - @tau) < 1.0e-12
    span = right.x - left.x

    angle = fn x ->
      cond do
        full? -> radial.start_angle + radial.extent * (x - left.x + s / 2) / (span + s)
        span == 0 -> radial.start_angle * 1.0
        true -> radial.start_angle + radial.extent * (x - left.x) / span
      end
    end

    Nodes.map(laid, fn node ->
      a = angle.(node.x)

      r =
        if max_y == 0,
          do: radial.inner_radius * 1.0,
          else: radial.inner_radius + (radial.radius - radial.inner_radius) * node.y / max_y

      {x, y} = Links.polar(a, r, radial.center)
      %{node | angle: a, radius: r, x: x, y: y}
    end)
  end

  def generate(radial, root), do: Layout.types([{radial, {:layout, __MODULE__}}, {root, :node}])

  @doc """
  The columns of a radial tree (§15.3). `:nodes`, one row per node in pre-order: `"row"`,
  `"id"`, `"depth"`, `"value"`, `"angle"`, `"radius"`, `"x"`, `"y"`, and the label's
  suggested `"anchor"`, `"start"` for an angle in `[0, π)` and `"end"` otherwise, so labels
  read outward. `:links`, one row per parent-child pair: `"row"` (the child's),
  `"source"`, `"target"`, `"path"` (`Links.radial/4` of the `shape:` option, `:curve` by
  default). A root `generate/2` did not lay out is `{[], :not_radial}`.
  """
  @spec columns(Hierarchy.t(), atom() | String.t(), keyword() | map()) ::
          %{String.t() => [term()]} | Layout.error()
  def columns(%Hierarchy{angle: a, radius: r} = root, output, opts)
      when is_number(a) and is_number(r) and (is_atom(output) or is_binary(output)) and
             (is_list(opts) or is_map(opts)) do
    case Layout.spell(output, [:nodes, :links]) do
      {:ok, :nodes} -> node_columns(root)
      {:ok, :links} -> link_columns(root, opts)
      :error -> {:error, [{[:output], {:unknown, :output, output}}]}
    end
  end

  def columns(%Hierarchy{} = root, output, opts)
      when (is_atom(output) or is_binary(output)) and (is_list(opts) or is_map(opts)),
      do: if(root.angle, do: Layout.types([{root, :node}]), else: {:error, [{[], :not_radial}]})

  def columns(root, output, opts),
    do: Layout.types([{root, :node}, {output, :spelling}, {opts, :options}])

  @doc "`columns/3` with no options."
  @spec columns(Hierarchy.t(), atom() | String.t()) :: %{String.t() => [term()]} | Layout.error()
  def columns(root, output), do: columns(root, output, [])

  defp node_columns(root) do
    nodes = Hierarchy.descendants(root)

    %{
      "row" => Enum.map(nodes, &Layout.row(&1.data)),
      "id" => Enum.map(nodes, & &1.id),
      "depth" => Enum.map(nodes, & &1.depth),
      "value" => Enum.map(nodes, & &1.value),
      "angle" => Enum.map(nodes, & &1.angle),
      "radius" => Enum.map(nodes, & &1.radius),
      "x" => Enum.map(nodes, & &1.x),
      "y" => Enum.map(nodes, & &1.y),
      "anchor" => Enum.map(nodes, &anchor(&1.angle))
    }
  end

  defp anchor(a) do
    t = a - @tau * Float.floor(a / @tau)
    if t < :math.pi(), do: "start", else: "end"
  end

  defp link_columns(root, opts) do
    with {:ok, %{shape: shape}} <-
           Layout.check(opts, [{:shape, :curve, {:member, Links.shapes()}}]) do
      center =
        {root.x - root.radius * :math.sin(root.angle),
         root.y + root.radius * :math.cos(root.angle)}

      pairs = Hierarchy.links(root)

      %{
        "row" => Enum.map(pairs, fn {_p, c} -> Layout.row(c.data) end),
        "source" => Enum.map(pairs, fn {p, _c} -> p.id end),
        "target" => Enum.map(pairs, fn {_p, c} -> c.id end),
        "path" =>
          Enum.map(pairs, fn {p, c} ->
            Layout.path(
              Links.radial_commands(shape, {p.angle, p.radius}, {c.angle, c.radius}, center)
            )
          end)
      }
    end
  end
end
