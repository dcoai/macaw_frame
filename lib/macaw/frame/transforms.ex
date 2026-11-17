defmodule Macaw.Frame.Transforms do
  @moduledoc """
  The frame's spatial steps (spec/04 §7.2, spec/05 §5.3): `Macaw.Data.Transform` members
  of `Macaw.Frame.Package` that read the plot, the projection or a layout, so each
  declares what it needs (`needs/0`) and is unreachable from a derived source, which has
  no frame (spec/04 §7.1).

  | Step | Module | Needs |
  |---|---|---|
  | `tree`, `cluster`, `pack`, `partition`, `treemap` | `Tree`, `Cluster`, `Pack`, `Partition`, `Treemap` | `[:frame]` |
  | `chord`, `sankey`, `force` | `Chord`, `Sankey`, `Force` (with `prepare/3`) | `[:frame]` |
  | `contour`, `density_2d`, `hexbin`, `delaunay`, `voronoi` | `Contour`, `Density`, `Hexbin`, `Delaunay`, `Voronoi` | `[:frame]` |
  | `projection` | `Projection` | `[:projection]` |
  | `parallel`, `funnel` (the second cut's charts, §5.1) | `Parallel`, `Funnel` | `[:frame]` |
  | `point_cluster` (the second cut's marker clustering, §5.3) | `PointCluster` | `[:frame, :projection]` |
  | `layered`, `swimlanes`, `sequence`, `gantt`, `radial` (the second cut's diagram layouts, §5.2) | `Layered`, `Swimlanes`, `Sequence`, `Gantt`, `Radial` | `[:frame]` |

  Every step reads and answers a `Macaw.Data.Table`; its options are declared `Option`s;
  the columns it adds are strings; a `path` column is `:term` holding
  `Macaw.Draw.IR.Path`s; its `outputs/2` names the columns `run/3` answers, in order and
  of their types. It calls the layouts and geo algorithms of `Macaw.Draw` and computes no
  statistic of its own.

  **Faults are values.** What a node's declaration can refuse is refused by
  `Macaw.Data.Operations.validate/3`. What only the data can show (a cycle in a
  hierarchy, a flow naming a node the nodes table lacks) `run/3` answers as
  `{:error, {key, reason}}`, which `Macaw.Data.Operations.apply/4` places at the step's
  index: `{[i, "by"], {:hierarchy, reason}}`, `{[i, "fields"], {:unknown_node, id}}`. A
  step never raises.

  This module holds what the steps share: `all/0` and the column helpers.
  """

  alias Macaw.Data.Table
  alias Macaw.Layers.Names

  @doc "Every spatial step's module, in spec/04 §7.1's order."
  @spec all() :: [module()]
  def all do
    [
      __MODULE__.Tree,
      __MODULE__.Cluster,
      __MODULE__.Pack,
      __MODULE__.Partition,
      __MODULE__.Treemap,
      __MODULE__.Chord,
      __MODULE__.Sankey,
      __MODULE__.Force,
      __MODULE__.Contour,
      __MODULE__.Density,
      __MODULE__.Hexbin,
      __MODULE__.Delaunay,
      __MODULE__.Voronoi,
      __MODULE__.Projection,
      __MODULE__.Parallel,
      __MODULE__.Funnel,
      __MODULE__.Ridge,
      __MODULE__.MonthOutline,
      __MODULE__.PointCluster,
      __MODULE__.Layered,
      __MODULE__.Swimlanes,
      __MODULE__.Sequence,
      __MODULE__.Gantt,
      __MODULE__.Radial
    ]
  end

  # -- for members -------------------------------------------------------------------------

  @doc false
  # The name of `field` among `names` by spelling, or nil.
  @spec name_in([Table.name()], term()) :: Table.name() | nil
  def name_in(names, field), do: Enum.find(names, &Names.same?(&1, field))

  @doc false
  # The values of `field` in `table` by spelling, every one `nil` for a column it lacks.
  @spec values(Table.t(), term()) :: [term()]
  def values(%Table{} = table, field) do
    case name_in(Table.names(table), field) do
      nil -> List.duplicate(nil, Table.size(table))
      name -> Macaw.Frame.Columns.read(table, name)
    end
  end

  @doc false
  # The type of `field` among `columns` by spelling, `default` for a column they lack.
  @spec type_of([{Table.name(), Table.type()}], term(), Table.type()) :: Table.type()
  def type_of(columns, field, default \\ :term) do
    case Enum.find(columns, fn {name, _type} -> Names.same?(name, field) end) do
      {_name, type} -> type
      nil -> default
    end
  end

  @doc false
  # The type ids drawn from two fields take: theirs when they agree, else `:term`.
  @spec ids_type([{Table.name(), Table.type()}], [term()]) :: Table.type()
  def ids_type(columns, fields) do
    case Enum.uniq(Enum.map(fields, &type_of(columns, &1))) do
      [type] -> type
      _mixed -> :term
    end
  end

  @doc false
  # The input columns with the added ones after them, an input column an added one
  # spells replaced by it.
  @spec merged([{Table.name(), Table.type()}], [{String.t(), Table.type()}]) ::
          [{Table.name(), Table.type()}]
  def merged(columns, added) do
    kept =
      Enum.reject(columns, fn {name, _type} ->
        Enum.any?(added, &Names.same?(elem(&1, 0), name))
      end)

    kept ++ added
  end

  @doc false
  # The plot's size a step lays out in: the node's `size` when given, else the frame's;
  # `{:error, {"op", {:needs, :frame}}}` without either.
  @spec size(map(), map()) :: {:ok, {number(), number()}} | {:error, {String.t(), term()}}
  def size(%{"size" => [w, h]}, _context) when is_number(w) and is_number(h), do: {:ok, {w, h}}

  def size(_node, %{frame: %{width: w, height: h}}) when is_number(w) and is_number(h),
    do: {:ok, {w, h}}

  def size(_node, _context), do: {:error, {"op", {:needs, :frame}}}

  @doc false
  # The frame's center, `{cx, cy}`: the context's, else the middle of its plot.
  @spec center(map()) :: {:ok, {number(), number()}} | {:error, {String.t(), term()}}
  def center(%{frame: %{center: [cx, cy]}}) when is_number(cx) and is_number(cy),
    do: {:ok, {cx, cy}}

  def center(%{frame: %{center: {cx, cy}}}) when is_number(cx) and is_number(cy),
    do: {:ok, {cx, cy}}

  def center(%{frame: %{width: w, height: h}}) when is_number(w) and is_number(h),
    do: {:ok, {w / 2, h / 2}}

  def center(_context), do: {:error, {"op", {:needs, :frame}}}

  @doc false
  # The table of `columns`, `[{name, type}]`, its values from `values` (a map by name):
  # the table `outputs/2` names. A value its type does not hold is the step's fault.
  @spec table([{Table.name(), Table.type()}], %{Table.name() => [term()]}) ::
          Table.t() | {:error, {String.t(), term()}}
  def table(columns, values) do
    case Table.new(for {name, type} <- columns, do: {name, type, Map.fetch!(values, name)}) do
      {:ok, table} -> table
      {:error, faults} -> {:error, {"op", {:table, faults}}}
    end
  end

  @doc false
  # The input's columns at `rows` (input row indexes, a `nil` an absent row), by name.
  @spec picked(Table.t(), [non_neg_integer() | nil]) :: %{Table.name() => [term()]}
  def picked(%Table{} = table, rows) do
    Map.new(Table.names(table), fn name ->
      column = table |> Macaw.Frame.Columns.read(name) |> List.to_tuple()
      {name, Enum.map(rows, &if(is_integer(&1), do: elem(column, &1)))}
    end)
  end

  @doc false
  # A table of the input's columns at `rows` and the layout's `added` columns: the output
  # of a step whose rows are input rows (a hierarchy's nodes, a projection's points).
  @spec joined(Table.t(), [{String.t(), Table.type()}], [non_neg_integer() | nil], map()) ::
          Table.t() | {:error, {String.t(), term()}}
  def joined(%Table{} = input, added, rows, layout) do
    columns = input |> Macaw.Data.Operations.columns() |> merged(added)
    values = Map.merge(picked(input, rows), Map.take(layout, Enum.map(added, &elem(&1, 0))))
    table(columns, values)
  end

  @doc false
  # A `Macaw.Draw` fault as the step's: the option it names (`fields` for an option the
  # step does not spell, `op` for none), its reason kept.
  @spec fault([{list(), term()}], %{atom() => String.t()}) :: {:error, {String.t(), term()}}
  def fault([{[key | _rest], reason} | _faults], keys) when is_atom(key),
    do: {:error, {Map.get(keys, key, "op"), reason}}

  def fault([{_path, reason} | _faults], _keys), do: {:error, {"op", reason}}

  @doc false
  # `{x, y}` points of two columns, a point with a coordinate that is no number `nil`.
  @spec points([term()], [term()]) :: [{number(), number()} | nil]
  def points(xs, ys) do
    Enum.zip_with(xs, ys, fn
      x, y when is_number(x) and is_number(y) -> {x, y}
      _x, _y -> nil
    end)
  end
end
