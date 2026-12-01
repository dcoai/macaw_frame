defmodule Macaw.Frame.Transforms.Radial do
  @moduledoc """
  The `radial` step (spec/04 §5.2, §7.2): a radial tree or dendrogram of a hierarchy, laid
  out by `Macaw.Draw.Layout.Radial` (macaw_draw spec/08 §15) around the plot's center
  (`needs: [:frame]`), for the `node` and `edge` kinds of a mind map.

  `id` and `by` (the parent, `nil` or `""` for the root) stratify the rows; `layout` is
  `tree` (default) or `cluster`; the radius is half the plot's shorter side less `margin`
  (`40`), the root at `inner_radius` (`0`). Each node's box is sized from its `label` (its
  id without one) by the text estimate at `font_size` with `padding`.

  `output: "nodes"` answers one row per node in pre-order: the input's columns with
  `depth`, `angle`, `radius`, `x`, `y` (the center), `width`, `height` and `anchor`
  (`start` or `end`, so a label reads outward). `output: "links"` one row per
  parent–child pair: `source`, `target` and the radial link's `path` of `link` (`curve`,
  `elbow`, `line`), with its ends' places and bearings. A cycle, a second root or a parent
  that is no node is `{"by", {:hierarchy, reason}}`.
  """
  @behaviour Macaw.Data.Transform

  alias Macaw.Data.Operations
  alias Macaw.Data.Operations.Option
  alias Macaw.Data.Table
  alias Macaw.Draw.Layout.{Hierarchy, Links}
  alias Macaw.Draw.Layout.Radial
  alias Macaw.Frame.Transforms
  alias Macaw.Frame.Transforms.Diagrams

  @node_added ~w(depth angle radius x y width height)
  @ends ~w(start_x start_y start_angle end_x end_y end_angle)

  @impl true
  def name, do: "radial"

  @doc "What the frame is called when a data layer's rows are laid out by this step (spec/11 §2.2)."
  @spec phrase() :: String.t()
  def phrase, do: "radial tree"

  @impl true
  def options do
    [
      {"id", %Option{type: :name, default: "id", doc: "the column naming each node"}},
      {"by", %Option{type: :name, default: "parent", doc: "the column naming each parent"}},
      {"label", %Option{type: :name, default: "label", doc: "the nodes' label column"}},
      {"layout",
       %Option{type: {:enum, Radial.layouts()}, default: :tree, doc: "the tree or dendrogram"}},
      {"margin", %Option{type: :number, default: 40, doc: "the space left around the rim"}},
      {"inner_radius", %Option{type: :number, default: 0, doc: "the root's radius"}},
      {"link", %Option{type: {:enum, Links.shapes()}, default: :curve, doc: "the links' shape"}}
    ] ++
      Diagrams.text_options() ++
      [{"output", %Option{type: {:enum, [:nodes, :links]}, default: :nodes, doc: "the rows"}}]
  end

  @impl true
  def needs, do: [:frame]

  @impl true
  def outputs(%{"output" => :links}, _columns),
    do:
      [{"source", :term}, {"target", :term}, {"path", :term}] ++
        Enum.map(@ends, &{&1, :number})

  def outputs(_node, columns),
    do:
      Transforms.merged(
        columns,
        Enum.map(@node_added, &{&1, :number}) ++ [{"anchor", :term}]
      )

  @impl true
  def run(node, %Table{} = table, context) do
    columns = outputs(node, Operations.columns(table))

    with {:ok, {w, h}} <- Transforms.size(node, context),
         {:ok, center} <- Transforms.center(context),
         {:ok, root} <- stratified(node, table),
         {:ok, radial} <- layout(node, {w, h}, center) do
      case Radial.generate(radial, root) do
        %Hierarchy{} = laid -> answer(node, table, laid, columns, Diagrams.measure(context))
        {:error, faults} -> Transforms.fault(faults, %{})
      end
    end
  end

  def run(_node, _table, _context), do: {:error, {"op", {:type, :table}}}

  defp stratified(node, table) do
    if Table.size(table) == 0 do
      {:error, {"by", {:hierarchy, :no_root}}}
    else
      case Hierarchy.stratify(
             Transforms.values(table, node["id"]),
             Transforms.values(table, node["by"]),
             []
           ) do
        {:ok, root, []} -> {:ok, Hierarchy.count(root)}
        {:ok, _root, [row | _rows]} -> {:error, {"by", {:hierarchy, {:unreached, row}}}}
        {:error, [{_path, reason} | _faults]} -> {:error, {"by", {:hierarchy, reason}}}
      end
    end
  end

  defp layout(node, {w, h}, center) do
    radius = max(min(w, h) / 2 - node["margin"], 1)
    inner = min(node["inner_radius"], radius / 2)

    case Radial.new(layout: node["layout"], radius: radius, inner_radius: inner, center: center) do
      {:ok, radial} ->
        {:ok, radial}

      {:error, faults} ->
        Transforms.fault(faults, %{layout: "layout", inner_radius: "inner_radius"})
    end
  end

  defp answer(%{"output" => :links} = node, _table, laid, columns, _measure) do
    case Radial.columns(laid, :links, shape: node["link"]) do
      %{"path" => paths} = links ->
        starts = Enum.map(paths, &Diagrams.start/1)
        ends = Enum.map(paths, &Diagrams.finish/1)

        Transforms.table(
          columns,
          Map.merge(Map.take(links, ~w(source target path)), %{
            "start_x" => Enum.map(starts, &elem(&1, 0)),
            "start_y" => Enum.map(starts, &elem(&1, 1)),
            "start_angle" => Enum.map(starts, &elem(&1, 2)),
            "end_x" => Enum.map(ends, &elem(&1, 0)),
            "end_y" => Enum.map(ends, &elem(&1, 1)),
            "end_angle" => Enum.map(ends, &elem(&1, 2))
          })
        )

      {:error, faults} ->
        Transforms.fault(faults, %{shape: "link"})
    end
  end

  defp answer(node, table, laid, _columns, measure) do
    case Radial.columns(laid, :nodes) do
      %{"row" => rows, "id" => ids} = nodes ->
        labels = Transforms.values(table, node["label"]) |> List.to_tuple()

        sizes =
          Enum.zip_with(rows, ids, fn row, id ->
            label = if is_integer(row), do: elem(labels, row)
            Diagrams.box(label || id, nil, node["font_size"], node["padding"], measure)
          end)

        added =
          nodes
          |> Map.take(~w(depth angle radius x y anchor))
          |> Map.put("width", Enum.map(sizes, &elem(&1, 0)))
          |> Map.put("height", Enum.map(sizes, &elem(&1, 1)))

        added_columns = Enum.map(@node_added, &{&1, :number}) ++ [{"anchor", :term}]
        Transforms.joined(table, added_columns, rows, added)

      {:error, faults} ->
        Transforms.fault(faults, %{})
    end
  end
end
