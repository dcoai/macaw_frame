defmodule Macaw.Draw.Layout.Nodes do
  @moduledoc false
  # What the hierarchical layouts share (spec/08 §3.1, §3.5): the tree and cluster option
  # table and its scaling, the default separation, and the node and link columns of a
  # laid-out hierarchy.

  alias Macaw.Draw.Layout
  alias Macaw.Draw.Layout.{Hierarchy, Links}

  @outputs [:nodes, :links]

  # The tree and cluster options (§3.1): `size` and `node_size` exclusive.
  @spec tree_options(term()) :: {:ok, map()} | Layout.error()
  def tree_options(opts) do
    schema = [
      {:size, nil, {:nil_or, :size}},
      {:node_size, nil, {:nil_or, :positive_size}},
      {:separation, nil, {:nil_or, {:function, 2}}}
    ]

    case Layout.check(opts, schema) do
      {:ok, %{size: size, node_size: node_size}} when size != nil and node_size != nil ->
        {:error, [{[:node_size], {:exclusive, :size}}]}

      {:ok, values} ->
        {:ok, %{values | separation: values.separation || (&separation/2)}}

      error ->
        error
    end
  end

  # Siblings 1 apart, others 2: siblings' parents are equal snapshots (§2.1.1).
  @spec separation(Hierarchy.t(), Hierarchy.t()) :: 1 | 2
  def separation(a, b), do: if(a.parent == b.parent, do: 1, else: 2)

  # Scaling (§3.1): raw without either option; `size` normalizes the extent of x and y
  # into the box, a zero extent mapping to 0; `node_size` multiplies.
  @spec scale(Hierarchy.t(), map()) :: Hierarchy.t()
  def scale(root, %{size: nil, node_size: nil}), do: root

  def scale(root, %{size: {w, h}}) do
    nodes = Hierarchy.descendants(root)
    {min_x, max_x} = nodes |> Enum.map(& &1.x) |> Enum.min_max()
    {min_y, max_y} = nodes |> Enum.map(& &1.y) |> Enum.min_max()
    kx = if max_x == min_x, do: 1, else: w / (max_x - min_x)
    ky = if max_y == min_y, do: 1, else: h / (max_y - min_y)
    map(root, &%{&1 | x: (&1.x - min_x) * kx, y: (&1.y - min_y) * ky})
  end

  def scale(root, %{node_size: {dx, dy}}), do: map(root, &%{&1 | x: &1.x * dx, y: &1.y * dy})

  # `fun` over every node, children first rebuilt.
  @spec map(Hierarchy.t(), (Hierarchy.t() -> Hierarchy.t())) :: Hierarchy.t()
  def map(%Hierarchy{children: kids} = node, fun) when kids in [nil, []], do: fun.(node)

  def map(%Hierarchy{children: kids} = node, fun),
    do: fun.(%{node | children: Enum.map(kids, &map(&1, fun))})

  # The columns of a laid-out hierarchy (§3.5): `fields` the layout's own node fields, and
  # `links?` whether it has a links output, `link` the link's shape (`:oriented` or
  # `:straight`).
  @spec columns(term(), term(), term(), [atom()], :oriented | :straight | nil) ::
          %{String.t() => [term()]} | Layout.error()
  def columns(%Hierarchy{} = root, output, opts, fields, link)
      when (is_atom(output) or is_binary(output)) and (is_list(opts) or is_map(opts)) do
    case Layout.spell(output, @outputs) do
      {:ok, :nodes} -> node_columns(root, fields)
      {:ok, :links} when link != nil -> link_columns(root, opts, link)
      _other -> {:error, [{[:output], {:unknown, :output, output}}]}
    end
  end

  def columns(root, output, opts, _fields, _link),
    do: Layout.types([{root, :node}, {output, :spelling}, {opts, :options}])

  defp node_columns(root, fields) do
    nodes = Hierarchy.descendants(root)

    base = %{
      "row" => Enum.map(nodes, &Layout.row(&1.data)),
      "id" => Enum.map(nodes, & &1.id),
      "depth" => Enum.map(nodes, & &1.depth),
      "height" => Enum.map(nodes, & &1.height),
      "value" => Enum.map(nodes, & &1.value)
    }

    Enum.reduce(fields, base, fn f, acc ->
      Map.put(acc, Atom.to_string(f), Enum.map(nodes, &Map.get(&1, f)))
    end)
  end

  defp link_columns(root, opts, link) do
    schema = [
      {:shape, :curve, {:member, Links.shapes()}},
      {:orientation, :vertical, {:member, Links.orientations()}}
    ]

    with {:ok, %{shape: shape, orientation: orientation}} <- Layout.check(opts, schema) do
      pairs = Hierarchy.links(root)

      paths =
        Enum.map(pairs, fn {p, c} ->
          from = {p.x || 0, p.y || 0}
          to = {c.x || 0, c.y || 0}

          case link do
            :straight -> Links.line(from, to)
            :oriented -> Layout.path(Links.commands(shape, orientation, from, to))
          end
        end)

      %{
        "row" => Enum.map(pairs, fn {_p, c} -> Layout.row(c.data) end),
        "source" => Enum.map(pairs, fn {p, _c} -> p.id end),
        "target" => Enum.map(pairs, fn {_p, c} -> c.id end),
        "x0" => Enum.map(pairs, fn {p, _c} -> p.x end),
        "y0" => Enum.map(pairs, fn {p, _c} -> p.y end),
        "x1" => Enum.map(pairs, fn {_p, c} -> c.x end),
        "y1" => Enum.map(pairs, fn {_p, c} -> c.y end),
        "path" => paths
      }
    end
  end
end
