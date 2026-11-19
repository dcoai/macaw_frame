defmodule Macaw.Frame.Diagrams.PageFlow do
  @moduledoc """
  `diagrams.page_flow` (spec/13 §7.5): how data flows through a Macaw page, from its
  sources through the state its controls change to the cells that show it, drawn as a
  layered flowchart over the `layered` step in a layout frame, as SVG with no script.

  Its data is the shape macaw's `Macaw.Page.Graph.describe/1` answers (macaw#451),
  `%{nodes, edges}`, each list a slot's rows: `nodes` (`id`, `kind`, `label`) and `edges`
  (`source`, `target`, `label`), the shape's other fields read by nothing. `rows/1` turns
  the shape into those rows, judged. Each kind is drawn by its own shape and named in
  words on its left, never by color alone: a `source` is a cylinder, a `derived` source
  a hexagon, a `state` a stadium, an `export` a parallelogram and a `cell` a rectangle.

  Like every diagram it is its text form's design: `Macaw.Frame.TextForms.PageFlow`
  walks the flow as a nested list, source by source, so the same flow is authored as
  text, read as text by a person who can't see the drawing, or bound to sources.
  `text/2` writes a described flow in that form.

      iex> Macaw.Frame.Diagrams.PageFlow.id()
      "diagrams.page_flow"
  """

  use Macaw.Frame.Catalog.Build,
    id: "diagrams.page_flow",
    doc:
      "A page's data flow: its sources, derived sources, states, exports and cells in ranks, joined by their bindings."

  alias Macaw.Frame.Diagrams.Build
  alias Macaw.Frame.TextForms.PageFlow, as: Form
  alias Macaw.Layers.Fault

  @kinds Form.kinds()
  @shapes Map.new(Form.shapes(), fn [kind, shape] -> {kind, shape} end)
  # Room on the left for the kind word beside the leftmost boxes.
  @margin %{top: 8, right: 8, bottom: 8, left: 64}
  @directions %{"TB" => "tb", "LR" => "lr", "BT" => "bt", "RL" => "rl"}

  @description "Sources are drawn as cylinders, derived sources as hexagons, states as " <>
                 "stadiums, exports as parallelograms and cells as rectangles, each " <>
                 "named by its kind on its left."

  @doc "The kinds of a page's nodes (spec/13 §7.5), in flow order."
  @spec kinds() :: [String.t(), ...]
  def kinds, do: @kinds

  @doc "The shape each kind is drawn by (spec/13 §7.5)."
  @spec shapes() :: %{String.t() => String.t()}
  def shapes, do: @shapes

  @doc """
  Its parameters (spec/13 §3, §7.5): the conventions, its description naming each kind's
  shape, its margin leaving room on the left for the kind word beside a box, and
  `direction`, `TB` by default.
  """
  @impl Macaw.Frame.Catalog
  @spec parameters() :: [{String.t(), map()}]
  def parameters do
    "Page data flow"
    |> Build.parameters(
      [param("direction", {:enum, ["TB", "LR", "BT", "RL"]}, "TB", "the rank direction")],
      @margin
    )
    |> Enum.map(fn
      {"description", p} -> {"description", Map.put(p, :default, @description)}
      other -> other
    end)
  end

  @doc "Its slots: the text form's `nodes` (`id`, `kind`, `label`) and `edges` (`source`, `target`, `label`)."
  @impl Macaw.Frame.Catalog
  @spec slots() :: %{String.t() => map()}
  def slots do
    Build.slots(Build.form_design(Form, "pageFlow"), %{
      "nodes" => "one row per node of the page's data flow",
      "edges" => "one row per binding of the page's data flow"
    })
  end

  @doc "The fragment: the text form's design, its direction a parameter."
  @impl Macaw.Frame.Catalog
  @spec fragment() :: map()
  def fragment do
    Form
    |> Build.form_design("pageFlow")
    |> Build.fragment(parameters(), fn layers ->
      Build.steps(layers, "layered", &Map.put(&1, "direction", choose("direction", @directions)))
    end)
  end

  @doc "Its text form (spec/13 §7.5): the flow walked as a nested list."
  @impl Macaw.Frame.Catalog
  @spec text_form() :: module()
  def text_form, do: Form

  @doc "The parameters a read text sets: its header's direction."
  @impl Macaw.Frame.Catalog
  @spec text_bind(map()) :: %{String.t() => term()}
  def text_bind(%{layers: [%{data: %{steps: [%{"direction" => d} | _]}} | _]}) do
    case Enum.find(@directions, fn {_word, step} -> step == d end) do
      {word, _step} -> %{"direction" => word}
      nil -> %{}
    end
  end

  def text_bind(_design), do: %{}

  @doc """
  A described flow written in the text form (spec/13 §7.5), under a header of
  `direction` (`"TB"` by default): `{:ok, text}`, the described flow's faults as
  `rows/1` gives them, or `{:error, [{[], {:type, :text}}]}` for a flow the form can't
  write (a name or a label holding a line break or an arrow).
  """
  @spec text(term(), String.t()) :: {:ok, String.t()} | {:error, [Fault.t(), ...]}
  def text(described, direction \\ "TB") do
    with {:ok, rows} <- rows(described) do
      case Form.text(rows["nodes"], rows["edges"], direction) do
        {:ok, text} -> {:ok, text}
        :error -> {:error, [{[], {:type, :text}}]}
      end
    end
  end

  @doc """
  The slots' rows of a page's described data flow (spec/13 §7.5): of `%{nodes, edges}` as
  `Macaw.Page.Graph.describe/1` answers it (keys and kinds by atom or by spelling),
  `{:ok, %{"nodes" => rows, "edges" => rows}}`, each row string-keyed with the fields the
  slots read and each kind by its spelling; or every fault at once by path: a shape that
  is no such map `{[], {:type, :described}}`, a node or an edge that is no map
  `{[:nodes, i], {:type, :map}}`, an id, a label or an end that is no text
  `{[:nodes, i, :id], {:type, :text}}`, a kind of none of `kinds/0` `{[:nodes, i, :kind],
  {:kind, spelling}}`, an id given twice `{[:nodes, i, :id], {:duplicate, id}}` and an
  end naming no node `{[:edges, i, :source], {:unknown_node, id}}`.
  """
  @spec rows(term()) ::
          {:ok, %{String.t() => [%{String.t() => term()}]}} | {:error, [Fault.t(), ...]}
  def rows(described) do
    with {:ok, nodes, edges} <- lists(described) do
      {node_rows, node_faults} = node_rows(nodes)
      ids = MapSet.new(for row <- node_rows, do: row["id"])
      {edge_rows, edge_faults} = edge_rows(edges, ids)

      case Fault.sort(node_faults ++ edge_faults) do
        [] -> {:ok, %{"nodes" => node_rows, "edges" => edge_rows}}
        faults -> {:error, faults}
      end
    end
  end

  defp lists(%{} = described) when not is_struct(described) do
    case {field(described, :nodes), field(described, :edges)} do
      {nodes, edges} when is_list(nodes) and is_list(edges) -> {:ok, nodes, edges}
      _other -> {:error, [{[], {:type, :described}}]}
    end
  end

  defp lists(_other), do: {:error, [{[], {:type, :described}}]}

  # A field of a map by its atom or by its spelling.
  defp field(map, key), do: Map.get(map, key, Map.get(map, Atom.to_string(key)))

  defp node_rows(nodes) do
    {rows, faults, _seen} =
      nodes
      |> Enum.with_index()
      |> Enum.reduce({[], [], MapSet.new()}, fn {node, i}, {rows, faults, seen} ->
        case node_row(node, i) do
          {:ok, row} ->
            if MapSet.member?(seen, row["id"]),
              do: {rows, [{[:nodes, i, :id], {:duplicate, row["id"]}} | faults], seen},
              else: {[row | rows], faults, MapSet.put(seen, row["id"])}

          {:error, more} ->
            {rows, more ++ faults, seen}
        end
      end)

    {Enum.reverse(rows), faults}
  end

  defp node_row(%{} = node, i) when not is_struct(node) do
    kind = spelled(field(node, :kind))

    faults =
      texts(node, [:id, :label], [:nodes, i]) ++
        if kind in @kinds, do: [], else: [{[:nodes, i, :kind], {:kind, kind}}]

    if faults == [],
      do: {:ok, %{"id" => field(node, :id), "kind" => kind, "label" => field(node, :label)}},
      else: {:error, faults}
  end

  defp node_row(_other, i), do: {:error, [{[:nodes, i], {:type, :map}}]}

  defp edge_rows(edges, ids) do
    {rows, faults} =
      edges
      |> Enum.with_index()
      |> Enum.reduce({[], []}, fn {edge, i}, {rows, faults} ->
        case edge_row(edge, i, ids) do
          {:ok, row} -> {[row | rows], faults}
          {:error, more} -> {rows, more ++ faults}
        end
      end)

    {Enum.reverse(rows), faults}
  end

  defp edge_row(%{} = edge, i, ids) when not is_struct(edge) do
    label = field(edge, :label)

    faults =
      texts(edge, [:source, :target], [:edges, i]) ++
        if(label == nil or is_binary(label),
          do: [],
          else: [{[:edges, i, :label], {:type, :text}}]
        )

    unknown =
      for side <- [:source, :target],
          id = field(edge, side),
          is_binary(id) and not MapSet.member?(ids, id),
          do: {[:edges, i, side], {:unknown_node, id}}

    case faults ++ unknown do
      [] ->
        {:ok,
         %{"source" => field(edge, :source), "target" => field(edge, :target), "label" => label}}

      faults ->
        {:error, faults}
    end
  end

  defp edge_row(_other, i, _ids), do: {:error, [{[:edges, i], {:type, :map}}]}

  defp texts(map, keys, at) do
    for key <- keys, not is_binary(field(map, key)), do: {at ++ [key], {:type, :text}}
  end

  defp spelled(kind) when is_atom(kind) and kind not in [nil, true, false],
    do: Atom.to_string(kind)

  defp spelled(kind) when is_binary(kind), do: kind
  defp spelled(_other), do: nil

  @doc """
  Its fixtures (spec/14 §1): a small page's data flow as `describe/1` answers it
  (`example/0`), written in the text form, a feed and a derived source over an export, a
  mirror, and three cells.
  """
  @impl Macaw.Frame.Catalog
  @spec fixtures() :: [map()]
  def fixtures do
    {:ok, text} = text(example())
    [Build.fixture("diagrams.page_flow", Form, text, %{"title" => "Service health data flow"})]
  end

  @doc """
  A small page's data flow exactly as `Macaw.Page.Graph.describe/1` answers it (spec/13
  §7.5), copied from macaw's answer (2026-11-19): a `services` feed shown by two `stat`
  cells and read, with the `health.service` export of the `health.filter` state, by the
  `busy` derived source; the `notes` surface mirrors the export into a state its
  `latency` cell's request reads.
  """
  @spec example() :: %{nodes: [map()], edges: [map()]}
  def example do
    node = fn kind, label, surface, rank ->
      %{id: "#{kind}:#{label}", kind: kind, label: label, surface: surface, rank: rank}
    end

    edge = fn source, target, kind, label ->
      %{source: source, target: target, kind: kind, label: label}
    end

    %{
      nodes: [
        node.(:source, "services", nil, 0),
        node.(:state, "health.filter", "health", 0),
        node.(:cell, "health.load", "health", 1),
        node.(:export, "health.service", "health", 1),
        node.(:derived, "busy", nil, 2),
        node.(:state, "notes.service", "notes", 2),
        node.(:cell, "notes.busy", "notes", 3),
        node.(:cell, "notes.latency", "notes", 3)
      ],
      edges: [
        edge.("derived:busy", "cell:notes.busy", :slot, "slot rows"),
        edge.("source:services", "derived:busy", :input, "input 1"),
        edge.("source:services", "cell:health.load", :slot, "slot rows"),
        edge.("source:services", "cell:notes.latency", :slot, "slot rows"),
        edge.("export:health.service", "derived:busy", :input, "input 0"),
        edge.("export:health.service", "state:notes.service", :mirror, "mirror"),
        edge.("state:health.filter", "export:health.service", :export, "export"),
        edge.("state:notes.service", "cell:notes.latency", :request, "request rows.service")
      ]
    }
  end
end
