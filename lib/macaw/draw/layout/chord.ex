defmodule Macaw.Draw.Layout.Chord do
  @moduledoc """
  Chord diagrams: a square flow matrix laid out as arcs on a circle with ribbons between
  them (spec/08 §7).

      iex> alias Macaw.Draw.Layout.Chord
      iex> {:ok, chord} = Chord.new()
      iex> {:ok, %{groups: groups, chords: chords}} = Chord.generate(chord, [[0, 1], [1, 0]])
      iex> {Enum.map(groups, & &1.value), length(chords)}
      {[1, 1], 1}

  Options (§7.1), checked by `new/1`:

  | Option | Type | Default |
  |---|---|---|
  | `pad_angle` | non-negative number, radians | `0` |
  | `sort_groups` | function of two `%{value: v}` maps answering a boolean, or `nil` | `nil` |
  | `sort_subgroups` | function of two numbers, or `nil` | `nil` |
  | `sort_chords` | function of two chords, or `nil` | `nil` |
  | `ring` | number in `(0, 1]` | `0.9` |

  With `total` the sum of every entry, each unit spans `k = (2π − n · pad_angle) / total`
  radians; groups are laid out consecutively, each spanning its row sum, and within group
  `i` entry `j` spans `matrix[i][j] · k`. One chord for every pair `i ≤ j` with any flow, in
  row-major order. Angles run clockwise from 12 o'clock. The shapes, `arc_path/3` and
  `ribbon_path/2`, are about the origin; `columns/3` places them about a center, the radius
  setting only the size (visualize #488). This is visualize's `Visualize.Layout.Chord` with
  `Visualize.Chart.Transform.Layout` `chord/3` and `ribbon_path/2`, answering IR paths.
  """

  alias Macaw.Draw.IR.Path
  alias Macaw.Draw.Layout
  alias Macaw.Draw.Layout.Graph

  defstruct pad_angle: 0, sort_groups: nil, sort_subgroups: nil, sort_chords: nil, ring: 0.9

  @typedoc "A group: its arc on the circle."
  @type group :: %{
          index: non_neg_integer(),
          start_angle: number(),
          end_angle: number(),
          value: number()
        }

  @typedoc "One end of a chord: a subgroup arc."
  @type chord_end :: %{
          index: non_neg_integer(),
          start_angle: number(),
          end_angle: number(),
          value: number()
        }

  @typedoc "A chord between two groups, a self-loop when both ends are one group."
  @type chord :: %{source: chord_end(), target: chord_end()}

  @typedoc "A laid-out matrix."
  @type result :: %{groups: [group()], chords: [chord()]}

  @type t :: %__MODULE__{
          pad_angle: number(),
          sort_groups: (map(), map() -> boolean()) | nil,
          sort_subgroups: (number(), number() -> boolean()) | nil,
          sort_chords: (chord(), chord() -> boolean()) | nil,
          ring: number()
        }

  @doc "`new/1` with every option at its default."
  @spec new() :: {:ok, t()}
  def new, do: new([])

  @doc "The layout of `opts` (§7.1): `{:ok, chord}` or `{:error, faults}`."
  @spec new(keyword() | map()) :: {:ok, t()} | Layout.error()
  def new(opts) do
    sort = {:nil_or, {:function, 2}}

    schema = [
      {:pad_angle, 0, :non_negative_number},
      {:sort_groups, nil, sort},
      {:sort_subgroups, nil, sort},
      {:sort_chords, nil, sort},
      {:ring, 0.9, {:check, &ring/1}}
    ]

    with {:ok, values} <- Layout.check(opts, schema), do: {:ok, struct(__MODULE__, values)}
  end

  defp ring(r) when is_number(r) and r > 0 and r <= 1, do: {:ok, r}
  defp ring(_r), do: {:error, {:type, :ring}}

  @doc """
  The square flow matrix of a graph (§7.2): `matrix[i][j]` the sum of the values of the
  links from node `i` to node `j`, in node order.
  """
  @spec matrix(Graph.t()) :: [[number()]] | Layout.error()
  def matrix(%Graph{ids: ids, links: links}) do
    n = length(ids)

    cells =
      Enum.reduce(links, %{}, fn {s, t, v}, cells -> Map.update(cells, {s, t}, v, &(&1 + v)) end)

    for i <- 0..(n - 1)//1, do: for(j <- 0..(n - 1)//1, do: Map.get(cells, {i, j}, 0))
  end

  def matrix(graph), do: Layout.types([{graph, :graph}])

  @doc """
  The groups and chords of `matrix`, `n` rows of `n` non-negative numbers (§7.2):
  `{:ok, %{groups: groups, chords: chords}}`; an empty matrix answers empty lists. A ragged
  row is `{[:matrix, i], {:length, n}}`, a negative or non-numeric entry
  `{[:matrix, i, j], {:type, :non_negative_number}}`.
  """
  @spec generate(t(), [[number()]]) :: {:ok, result()} | Layout.error()
  def generate(%__MODULE__{} = chord, matrix) when is_list(matrix) do
    case matrix_faults(matrix) do
      [] -> {:ok, layout(chord, matrix)}
      faults -> {:error, faults}
    end
  end

  def generate(chord, matrix), do: Layout.types([{chord, {:layout, __MODULE__}}, {matrix, :list}])

  defp matrix_faults(matrix) do
    n = length(matrix)

    matrix
    |> Enum.with_index()
    |> Enum.flat_map(fn
      {row, i} when is_list(row) and length(row) == n ->
        for {v, j} <- Enum.with_index(row),
            not (is_number(v) and v >= 0),
            do: {[:matrix, i, j], {:type, :non_negative_number}}

      {_row, i} ->
        [{[:matrix, i], {:length, n}}]
    end)
  end

  defp layout(_chord, []), do: %{groups: [], chords: []}

  defp layout(chord, matrix) do
    n = length(matrix)
    rows = matrix |> Enum.map(&List.to_tuple/1) |> List.to_tuple()
    row_sums = Enum.map(matrix, &Enum.sum/1)
    column_sums = Enum.zip_with(matrix, &Enum.sum/1)

    order =
      if chord.sort_groups do
        row_sums
        |> Enum.zip(column_sums)
        |> Enum.with_index()
        |> Enum.sort(fn {{r1, c1}, _}, {{r2, c2}, _} ->
          chord.sort_groups.(%{value: r1 + c1}, %{value: r2 + c2})
        end)
        |> Enum.map(&elem(&1, 1))
      else
        Enum.to_list(0..(n - 1))
      end

    total = matrix |> List.flatten() |> Enum.sum()
    k = if total > 0, do: (2 * :math.pi() - chord.pad_angle * n) / total, else: 0
    sums = List.to_tuple(row_sums)

    {groups, angles, _} =
      Enum.reduce(order, {[], %{}, 0}, fn i, {groups, angles, angle} ->
        value = elem(sums, i)
        end_angle = angle + value * k
        group = %{index: i, start_angle: angle, end_angle: end_angle, value: value}
        subgroups = subgroups(elem(rows, i), angle, k, chord.sort_subgroups)
        {[group | groups], Map.put(angles, i, subgroups), end_angle + chord.pad_angle}
      end)

    chords =
      for i <- 0..(n - 1),
          j <- i..(n - 1),
          v_ij = elem(elem(rows, i), j),
          v_ji = elem(elem(rows, j), i),
          v_ij > 0 or v_ji > 0 do
        {s0, s1} = elem(angles[i], j)
        {t0, t1} = elem(angles[j], i)

        %{
          source: %{index: i, start_angle: s0, end_angle: s1, value: v_ij},
          target: %{index: j, start_angle: t0, end_angle: t1, value: v_ji}
        }
      end

    chords = if chord.sort_chords, do: Enum.sort(chords, chord.sort_chords), else: chords
    %{groups: Enum.reverse(groups), chords: chords}
  end

  # Each entry's arc within its group, as a tuple indexed by column.
  defp subgroups(row, start, k, sort) do
    entries = row |> Tuple.to_list() |> Enum.with_index()
    entries = if sort, do: Enum.sort(entries, fn {a, _}, {b, _} -> sort.(a, b) end), else: entries

    {arcs, _} =
      Enum.map_reduce(entries, start, fn {v, j}, angle ->
        end_angle = angle + v * k
        {{j, {angle, end_angle}}, end_angle}
      end)

    arcs |> Enum.sort() |> Enum.map(&elem(&1, 1)) |> List.to_tuple()
  end

  @doc """
  The annulus sector of `group` between `inner_radius` and `outer_radius`, about the
  origin (§7.3): an inner arc from the start to the end angle (sweep 1), a line to the
  outer end, the outer arc back (sweep 0), closed; large-arc set when the span exceeds π.
  """
  @spec arc_path(group(), number(), number()) :: Path.t() | Layout.error()
  def arc_path(%{start_angle: a0, end_angle: a1}, inner, outer)
      when is_number(a0) and is_number(a1) and is_number(inner) and is_number(outer),
      do: Layout.path(arc_commands(a0, a1, inner, outer))

  def arc_path(group, inner, outer),
    do: Layout.types([{group, :arc}, {inner, :number}, {outer, :number}])

  defp arc_commands(a0, a1, inner, outer) do
    {ix0, iy0} = point(a0, inner)
    {ix1, iy1} = point(a1, inner)
    {ox0, oy0} = point(a0, outer)
    {ox1, oy1} = point(a1, outer)
    large = large(a0, a1)

    [
      {:M, ix0, iy0},
      {:A, inner, inner, 0, large, 1, ix1, iy1},
      {:L, ox1, oy1},
      {:A, outer, outer, 0, large, 0, ox0, oy0},
      :Z
    ]
  end

  @doc """
  The ribbon of `chord` at `radius`, about the origin (§7.3): the source arc, a quadratic
  curve through the origin to the target arc's start, the target arc, a quadratic curve
  back to the source's start, closed. A self-loop is the source arc and one quadratic
  return.
  """
  @spec ribbon_path(chord(), number()) :: Path.t() | Layout.error()
  def ribbon_path(%{source: %{} = source, target: %{} = target} = chord, radius)
      when is_number(radius) do
    if ends?(source) and ends?(target),
      do: Layout.path(ribbon_commands(chord, radius)),
      else: Layout.types([{:bad, :chord}])
  end

  def ribbon_path(chord, radius), do: Layout.types([{chord, :chord}, {radius, :number}])

  defp ends?(%{index: _, start_angle: a0, end_angle: a1}), do: is_number(a0) and is_number(a1)
  defp ends?(_end), do: false

  defp ribbon_commands(%{source: source, target: target}, r) do
    {sx0, sy0} = point(source.start_angle, r)
    {sx1, sy1} = point(source.end_angle, r)

    arc = [
      {:M, sx0, sy0},
      {:A, r, r, 0, large(source.start_angle, source.end_angle), 1, sx1, sy1}
    ]

    if source.index == target.index do
      arc ++ [{:Q, 0, 0, sx0, sy0}, :Z]
    else
      {tx0, ty0} = point(target.start_angle, r)
      {tx1, ty1} = point(target.end_angle, r)

      arc ++
        [
          {:Q, 0, 0, tx0, ty0},
          {:A, r, r, 0, large(target.start_angle, target.end_angle), 1, tx1, ty1},
          {:Q, 0, 0, sx0, sy0},
          :Z
        ]
    end
  end

  defp point(angle, r), do: {r * :math.sin(angle), -r * :math.cos(angle)}
  defp large(a0, a1), do: if(a1 - a0 > :math.pi(), do: 1, else: 0)

  @doc """
  The columns of a laid-out matrix (§7.3), with options `radius:` (the outer radius, `1` by
  default), `center:` (`{0, 0}` by default) and `graph:` (the `Graph` the matrix came from,
  for ids and rows). The radius sets the size, never the center.

  - `:groups` (the default): one row per group in index order, `"row"` (the group node's
    nodes-slot row, or `nil`), `"index"`, `"id"`, `"start_angle"`, `"end_angle"`,
    `"value"`, `"path"` (the sector between `ring · radius` and `radius`, about the center).
  - `:chords`: one row per chord, `"row"` (`nil`: a chord is a pair of groups, not an input
    row), `"source"`, `"target"` (the ids), `"source_value"`, `"target_value"`, `"path"`
    (the ribbon at `ring · radius`, about the center).

  Without a graph, a group's id is its index.
  """
  @spec columns(result(), atom() | String.t(), keyword()) ::
          %{String.t() => [term()]} | Layout.error()
  def columns(%{groups: groups, chords: chords}, output, opts)
      when is_list(groups) and is_list(chords) and (is_atom(output) or is_binary(output)) and
             is_list(opts) do
    schema = [
      {:radius, 1, :non_negative_number},
      {:center, {0, 0}, {:check, &center/1}},
      {:graph, nil, {:check, &graph/1}},
      {:ring, 0.9, {:check, &ring/1}}
    ]

    with {:ok, %{radius: r, center: center, graph: graph, ring: ring}} <-
           Layout.check(opts, schema) do
      ids = if graph, do: List.to_tuple(graph.ids), else: nil
      rows = if graph && graph.node_rows, do: List.to_tuple(graph.node_rows), else: nil
      id = fn i -> if ids, do: elem(ids, i), else: i end
      row = fn i -> if rows, do: elem(rows, i), else: nil end

      case Layout.spell(output, [:groups, :chords]) do
        {:ok, :groups} ->
          %{
            "row" => Enum.map(groups, &row.(&1.index)),
            "index" => Enum.map(groups, & &1.index),
            "id" => Enum.map(groups, &id.(&1.index)),
            "start_angle" => Enum.map(groups, & &1.start_angle),
            "end_angle" => Enum.map(groups, & &1.end_angle),
            "value" => Enum.map(groups, & &1.value),
            "path" =>
              Enum.map(groups, fn g ->
                Layout.path(
                  translate(arc_commands(g.start_angle, g.end_angle, ring * r, r), center)
                )
              end)
          }

        {:ok, :chords} ->
          %{
            "row" => Enum.map(chords, fn _ -> nil end),
            "source" => Enum.map(chords, &id.(&1.source.index)),
            "target" => Enum.map(chords, &id.(&1.target.index)),
            "source_value" => Enum.map(chords, & &1.source.value),
            "target_value" => Enum.map(chords, & &1.target.value),
            "path" =>
              Enum.map(chords, &Layout.path(translate(ribbon_commands(&1, ring * r), center)))
          }

        :error ->
          {:error, [{[:output], {:unknown, :output, output}}]}
      end
    end
  end

  def columns(result, output, opts),
    do: Layout.types([{result, :result}, {output, :spelling}, {opts, :list}])

  defp center({x, y}) when is_number(x) and is_number(y), do: {:ok, {x, y}}
  defp center([x, y]), do: center({x, y})
  defp center(_center), do: {:error, {:type, :point}}

  defp graph(nil), do: {:ok, nil}
  defp graph(%Graph{} = graph), do: {:ok, graph}
  defp graph(_graph), do: {:error, {:type, :graph}}

  # The commands moved by the center: every point, and an arc's end point but not its radii.
  defp translate(commands, {cx, cy}) do
    Enum.map(commands, fn
      {:M, x, y} -> {:M, x + cx, y + cy}
      {:L, x, y} -> {:L, x + cx, y + cy}
      {:Q, x1, y1, x, y} -> {:Q, x1 + cx, y1 + cy, x + cx, y + cy}
      {:A, rx, ry, rot, large, sweep, x, y} -> {:A, rx, ry, rot, large, sweep, x + cx, y + cy}
      :Z -> :Z
    end)
  end
end
