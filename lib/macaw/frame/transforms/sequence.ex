defmodule Macaw.Frame.Transforms.Sequence do
  @moduledoc """
  The `sequence` step (spec/04 §5.2, §7.2): a sequence diagram's participants as lanes
  across and its events down, laid out by `Macaw.Draw.Layout.Sequence` (macaw_draw spec/08 §12) in
  the plot (`needs: [:frame]`), for the `lane`, `edge` and `node` kinds.

  Its input is the **events**, one a row in order: `fields: [from, to]` (`["from", "to"]`),
  `label`, and `kind`: a message's `sync`, `async` or `reply`, or a note's `note`
  (over `from`, or over `from` and `to`), `note_left` or `note_right` (beside `from`).
  `activate` (`"target"` or `"source"`) opens an activation bar on that end of a message,
  `deactivate` closes one. The participants are the rows of the `nodes` slot (`id`,
  `label`), else the lanes the events name in order of first appearance; a header is
  `header` (`32`) tall and as wide as its label by the text estimate at `font_size` with
  `padding`. `participant_sep` (`40`) and `message_sep` (`16`) reach the layout.

  Outputs, each centered across the plot where it fits:

  - `"participants"`: `id`, `label`, `x` (the lifeline), the header box `x0`, `x1`, `y0`,
    `header_y1`, and `y1` the lifeline's end: what a vertical `lane` draws;
  - `"messages"`: the event rows that are messages, with `path`, `label_x`, `label_y`,
    each end's place and bearing, and the marker and line their kind draws (`head`:
    `arrow` for a call or a reply, `open` for an async one; `line`: `dashed` for a reply);
  - `"notes"`: the note rows with `x`, `y`, `width`, `height` and `shape` `note`;
  - `"activations"`: `lane`, `depth`, `x`, `y`, `width`, `height` and an empty `label`.

  A message naming no participant is `{"fields", {:unknown_participant, id}}`; a
  `deactivate` with no open bar `{"op", :no_activation}`.
  """
  @behaviour Macaw.Data.Transform

  alias Macaw.Data.Operations
  alias Macaw.Data.Operations.Option
  alias Macaw.Data.Table
  alias Macaw.Draw.Layout.Sequence
  alias Macaw.Frame.Transforms
  alias Macaw.Frame.Transforms.Diagrams

  @messages ~w(sync async reply)
  @notes %{"note" => :over, "note_left" => :left_of, "note_right" => :right_of}
  @looks %{
    "sync" => {"arrow", "solid"},
    "async" => {"open", "solid"},
    "reply" => {"arrow", "dashed"}
  }

  @impl true
  def name, do: "sequence"

  @doc "What the frame is called when a data layer's rows are laid out by this step (spec/11 §2.2)."
  @spec phrase() :: String.t()
  def phrase, do: "sequence diagram"

  @impl true
  def options do
    [
      {"fields",
       %Option{type: {:pair, :name}, default: ["from", "to"], doc: "the events' two lanes"}},
      {"kind", %Option{type: :name, default: "kind", doc: "the events' kind column"}},
      {"label", %Option{type: :name, default: "label", doc: "the label column"}},
      {"id", %Option{type: :name, default: "id", doc: "the participants' id column"}},
      {"nodes", %Option{type: :name, default: nil, doc: "the slot of the participants"}},
      {"header", %Option{type: :positive, default: 32, doc: "a participant's header height"}},
      {"participant_sep",
       %Option{type: :number, default: 40, doc: "the least gap between headers"}},
      {"message_sep", %Option{type: :number, default: 16, doc: "the gap between events"}}
    ] ++
      Diagrams.text_options() ++
      [
        {"output",
         %Option{
           type: {:enum, [:participants, :messages, :notes, :activations]},
           default: :messages,
           doc: "the rows answered"
         }}
      ]
  end

  @impl true
  def needs, do: [:frame]

  @impl true
  def reads, do: [:sources]

  @impl true
  def outputs(%{"output" => :participants}, _columns),
    do:
      [{"id", :term}, {"label", :term}] ++
        Enum.map(~w(x x0 x1 y0 header_y1 y1), &{&1, :number})

  def outputs(%{"output" => :activations}, _columns),
    do:
      [{"lane", :term}, {"label", :term}] ++
        Enum.map(~w(depth x y width height), &{&1, :number})

  def outputs(%{"output" => :notes}, columns),
    do:
      Transforms.merged(
        columns,
        Enum.map(~w(x y width height), &{&1, :number}) ++ [{"shape", :term}]
      )

  def outputs(_node, columns),
    do:
      Transforms.merged(
        columns,
        [{"path", :term}, {"head", :term}, {"line", :term}] ++
          Enum.map(
            ~w(label_x label_y start_x start_y start_angle end_x end_y end_angle),
            &{&1, :number}
          )
      )

  @impl true
  def run(node, %Table{} = table, context) do
    columns = outputs(node, Operations.columns(table))
    fs = node["font_size"]
    pad = node["padding"]
    measure = Diagrams.measure(context)

    with {:ok, size} <- Transforms.size(node, context),
         {:ok, participants} <- participants(node, table, context),
         {:ok, layout} <- layout(node),
         events = events(node, table, fs, pad, measure),
         {:ok, result} <- generate(layout, participants, events) do
      offset = Diagrams.centered(size, result.width, result.height)
      answer(node["output"], table, result, participants, offset, columns)
    end
  end

  def run(_node, _table, _context), do: {:error, {"op", {:type, :table}}}

  defp participants(node, table, context) do
    with {:ok, ids, labels} <- lanes(node, table, context) do
      fs = node["font_size"]
      pad = node["padding"]
      measure = Diagrams.measure(context)

      {:ok,
       Enum.zip_with(ids, labels, fn id, label ->
         {w, _h} = Diagrams.box(label, nil, fs, pad, measure)
         %{id: id, width: w, height: node["header"], label: label}
       end)}
    end
  end

  defp lanes(%{"nodes" => slot} = node, _table, context) when slot not in [nil, ""] do
    with {:ok, nodes} <- Diagrams.source("nodes", slot, context) do
      ids = Transforms.values(nodes, node["id"])

      labels =
        Enum.zip_with(ids, Transforms.values(nodes, node["label"]), &(Diagrams.name(&2) || &1))

      {:ok, ids, labels}
    end
  end

  defp lanes(%{"fields" => [from, to]}, table, _context) do
    ids =
      Enum.zip_with(Transforms.values(table, from), Transforms.values(table, to), &[&1, &2])
      |> List.flatten()
      |> Enum.reject(&is_nil/1)
      |> Enum.uniq()

    {:ok, ids, Enum.map(ids, &Diagrams.text/1)}
  end

  # Each row an event: a message, a note, or `{:gap, 0}` for a row of no known kind, so
  # every event's index is its row.
  defp events(%{"fields" => [from, to]} = node, table, fs, pad, measure) do
    [
      Transforms.values(table, from),
      Transforms.values(table, to),
      Transforms.values(table, node["kind"]),
      Transforms.values(table, node["label"]),
      Transforms.values(table, "activate"),
      Transforms.values(table, "deactivate")
    ]
    |> Enum.zip()
    |> Enum.map(fn {f, t, kind, label, activate, deactivate} ->
      event(
        Diagrams.name(kind),
        f,
        t,
        label,
        side(activate),
        side(deactivate),
        {fs, pad, measure}
      )
    end)
  end

  defp event(kind, f, t, label, activate, deactivate, {fs, pad, measure})
       when kind in @messages or kind == nil do
    {:message,
     %{
       from: f,
       to: t,
       kind: kind || "sync",
       label: Diagrams.label_box(label, fs, pad, measure),
       activate: activate,
       deactivate: deactivate
     }}
  end

  defp event(kind, f, t, label, _activate, _deactivate, {fs, pad, measure}) do
    size = Diagrams.box(label, "note", fs, pad, measure)

    case Map.get(@notes, kind) do
      :over -> {:note, %{over: Enum.uniq(Enum.reject([f, t], &is_nil/1)), size: size}}
      :left_of -> {:note, %{left_of: f, size: size}}
      :right_of -> {:note, %{right_of: f, size: size}}
      nil -> {:gap, 0}
    end
  end

  defp side(value) do
    case Diagrams.name(value) do
      "target" -> :target
      "source" -> :source
      _none -> nil
    end
  end

  defp layout(node) do
    case Sequence.new(
           participant_sep: node["participant_sep"],
           message_sep: node["message_sep"]
         ) do
      {:ok, layout} -> {:ok, layout}
      {:error, faults} -> fault(faults)
    end
  end

  defp generate(layout, participants, events) do
    case Sequence.generate(layout, participants, events) do
      {:ok, result} -> {:ok, result}
      {:error, faults} -> fault(faults)
    end
  end

  defp fault([{[:events, _i, side], {:unknown_participant, id}} | _]) when side in [:from, :to],
    do: {:error, {"fields", {:unknown_participant, id}}}

  defp fault([{_path, reason} | _]), do: {:error, {"op", reason}}

  defp answer(:participants, _table, result, participants, {dx, dy}, columns) do
    labels = Map.new(participants, &{&1.id, &1.label})
    ps = result.participants

    Transforms.table(columns, %{
      "id" => Enum.map(ps, & &1.id),
      "label" => Enum.map(ps, &Map.get(labels, &1.id)),
      "x" => Enum.map(ps, &(&1.x + dx)),
      "x0" => Enum.map(ps, &(elem(&1.header, 0) + dx)),
      "y0" => Enum.map(ps, &(elem(&1.header, 1) + dy)),
      "x1" => Enum.map(ps, &(elem(&1.header, 2) + dx)),
      "header_y1" => Enum.map(ps, &(elem(&1.header, 3) + dy)),
      "y1" => Enum.map(ps, &(elem(&1.lifeline, 1) + dy))
    })
  end

  defp answer(:activations, _table, result, _participants, {dx, dy}, columns) do
    bars = result.activations

    Transforms.table(columns, %{
      "lane" => Enum.map(bars, & &1.lane),
      "label" => Enum.map(bars, fn _bar -> "" end),
      "depth" => Enum.map(bars, & &1.depth),
      "x" => Enum.map(bars, &((&1.x0 + &1.x1) / 2 + dx)),
      "y" => Enum.map(bars, &((&1.y0 + &1.y1) / 2 + dy)),
      "width" => Enum.map(bars, &(&1.x1 - &1.x0)),
      "height" => Enum.map(bars, &(&1.y1 - &1.y0))
    })
  end

  defp answer(:notes, table, result, _participants, {dx, dy}, columns) do
    notes = result.notes

    added = %{
      "x" => Enum.map(notes, &((&1.x0 + &1.x1) / 2 + dx)),
      "y" => Enum.map(notes, &((&1.y0 + &1.y1) / 2 + dy)),
      "width" => Enum.map(notes, &(&1.x1 - &1.x0)),
      "height" => Enum.map(notes, &(&1.y1 - &1.y0)),
      "shape" => Enum.map(notes, fn _note -> "note" end)
    }

    Transforms.table(
      columns,
      Map.merge(Transforms.picked(table, Enum.map(notes, & &1.index)), added)
    )
  end

  defp answer(_messages, table, result, _participants, offset, columns) do
    {dx, dy} = offset
    ms = result.messages
    paths = Enum.map(ms, &Diagrams.moved(&1.path, offset))
    starts = Enum.map(paths, &Diagrams.start/1)
    ends = Enum.map(paths, &Diagrams.finish/1)
    looks = Enum.map(ms, &Map.fetch!(@looks, to_string(&1.kind)))

    added = %{
      "path" => paths,
      "head" => Enum.map(looks, &elem(&1, 0)),
      "line" => Enum.map(looks, &elem(&1, 1)),
      "label_x" => Enum.map(ms, &(&1.label && elem(&1.label, 0) + dx)),
      "label_y" => Enum.map(ms, &(&1.label && elem(&1.label, 1) + dy)),
      "start_x" => Enum.map(starts, &elem(&1, 0)),
      "start_y" => Enum.map(starts, &elem(&1, 1)),
      "start_angle" => Enum.map(starts, &elem(&1, 2)),
      "end_x" => Enum.map(ends, &elem(&1, 0)),
      "end_y" => Enum.map(ends, &elem(&1, 1)),
      "end_angle" => Enum.map(ms, & &1.end_angle)
    }

    Transforms.table(
      columns,
      Map.merge(Transforms.picked(table, Enum.map(ms, & &1.index)), added)
    )
  end
end
