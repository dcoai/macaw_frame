defmodule Macaw.Frame.Transforms.Chord do
  @moduledoc """
  The `chord` step (spec/04 §7.2): a chord diagram of the flows, laid out by
  `Macaw.Draw.Layout.Chord` (`needs: [:frame]`).

  `fields: [source, target]` and `field` (required) the flow's value; the nodes are the
  distinct ids in order of first appearance, or the `nodes` table's rows keyed by `id`.
  `padding` is the pad angle in radians. The radius is half the shorter side of `size`
  (the plot by default); the center is always the frame's (visualize #488), so the ring
  meets an `arc` layer however either is sized. `output: "groups"` answers one row per
  node, `index`, `id`, `start_angle`, `end_angle`, `value` and its sector's `path`;
  `"chords"` one row per chord, `source`, `target`, `source_value`, `target_value` and the
  ribbon's `path`. A flow naming a node the nodes table lacks is
  `{"fields", {:unknown_node, id}}`.
  """
  @behaviour Macaw.Data.Transform

  alias Macaw.Data.Operations
  alias Macaw.Data.Operations.Option
  alias Macaw.Draw.Layout.Chord
  alias Macaw.Frame.Transforms
  alias Macaw.Frame.Transforms.Graphs

  @impl true
  def name, do: "chord"

  @doc "What the frame is called when a data layer's rows are laid out by this step (spec/11 §2.2)."
  @spec phrase() :: String.t()
  def phrase, do: "chord diagram"

  @impl true
  def options do
    Graphs.options(:required) ++
      [
        {"padding", %Option{type: :number, default: 0, doc: "the pad angle between groups"}},
        {"output",
         %Option{type: {:enum, [:groups, :chords]}, default: :groups, doc: "the rows answered"}}
      ]
  end

  @impl true
  def needs, do: [:frame]

  # A graph reads its nodes table from the context's sources.
  @impl true
  def reads, do: [:sources]

  @impl true
  def outputs(%{"output" => :chords} = node, columns) do
    t = Graphs.ids(columns, node)

    [
      {"source", t},
      {"target", t},
      {"source_value", :number},
      {"target_value", :number},
      {"path", :term}
    ]
  end

  def outputs(node, columns) do
    [{"index", :number}, {"id", Graphs.ids(columns, node)}] ++
      Enum.map(~w(start_angle end_angle value), &{&1, :number}) ++ [{"path", :term}]
  end

  @impl true
  def run(node, table, context) do
    columns = outputs(node, Operations.columns(table))

    with {:ok, {w, h}} <- Transforms.size(node, context),
         {:ok, center} <- Transforms.center(context),
         {:ok, graph, _nodes} <- Graphs.graph(node, table, context, 0),
         {:ok, chord} <- layout(node),
         {:ok, result} <- generate(chord, graph) do
      opts = [radius: min(w, h) / 2, center: center, graph: graph]
      Graphs.answer(columns, Chord.columns(result, node["output"], opts))
    end
  end

  defp layout(node) do
    case Chord.new(pad_angle: node["padding"]) do
      {:ok, chord} -> {:ok, chord}
      {:error, faults} -> Transforms.fault(faults, %{pad_angle: "padding"})
    end
  end

  defp generate(chord, graph) do
    case Chord.generate(chord, Chord.matrix(graph)) do
      {:ok, result} -> {:ok, result}
      {:error, [{_path, reason} | _faults]} -> {:error, {"field", reason}}
    end
  end
end
