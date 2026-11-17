defmodule Macaw.Frame.Keyboard.Graph do
  @moduledoc """
  A diagram's stops and edges as the keyboard follows them (spec/11 §5.7): what the
  Frame writes on its keyboard element as `data-mw-graph`, so `FrameKeyboard` moves along
  a diagram's edges on the client, one diagram's few nodes rather than a series' rows.

  `new/1` reads a realized Frame's laid-out diagram tables, the same ones its summary
  walks (spec/13 §7.3, spec/11 §2), and answers `nil` for a Frame that lays out no
  diagram:

  - **a graph** (a flowchart, a state, class or ER diagram, the `layered` step): a stop
    per node, in data order, and its edges by the edge table's `source` and `target`;
  - **a sequence diagram** (`sequence`): a stop per message in time order, each message
    the edge to the next one;
  - **a Gantt chart or a timeline** (`gantt`): a stop per task or event, bars then
    milestones in data order, and its dependencies as edges.

  Each stop is `[item, x, y, name, text, out, in]`: the drawn item's key
  (`<frame>.<layer>.<row>`), its center in the drawing's pixels (`null` where unplaced),
  the `name` an edge move reads ("to Ship"), the `text` an in-order move reads, and its
  outgoing and incoming edges, each `[stop, direction, label, edge]`: the stop at the
  edge's other end, the bearing towards it in degrees in the drawing (clockwise from the
  right, `null` where either end is unplaced or both are at one place), the edge's label
  (`null` for none) and the edge's number. Everything is read from the tables' columns
  (`Macaw.Frame.Columns`): the texts as a column each, the positions folded from their
  packed buffers, and no row is made a map.
  """

  alias Macaw.Frame.{Columns, Value}
  alias Macaw.Frame.Summary.{Diagram, Layers}

  @ops ~w(layered sequence gantt)

  @typedoc "An edge from a stop: the stop at its other end, its bearing, label and number."
  @type edge :: {non_neg_integer(), float() | nil, String.t() | nil, non_neg_integer()}

  @typedoc "A stop: its item, position, name, readout, and outgoing and incoming edges."
  @type stop ::
          {String.t(), number() | nil, number() | nil, String.t(), String.t(), [edge()], [edge()]}

  @typedoc "A diagram's walk: its kind, its stops, how many edges, and its words."
  @type t :: %__MODULE__{
          walk: String.t(),
          stops: [stop()],
          edges: non_neg_integer(),
          nouns: {String.t(), String.t() | nil},
          none: {String.t(), String.t()}
        }

  defstruct walk: "graph", stops: [], edges: 0, nouns: {"nodes", "edges"}, none: {"", ""}

  @doc """
  The walk of a realized Frame's diagram, or `nil` for a Frame that lays out none (or a
  term that is no realized Frame).
  """
  @spec new(term()) :: t() | nil
  def new(%Value{} = value) do
    laid =
      for entry <- Layers.entries(value),
          step = Enum.find(entry.steps, &(Layers.op_of(&1) in @ops)),
          step != nil,
          do: {Layers.op_of(step), output(step), step, entry}

    case Enum.uniq_by(laid, fn {op, out, _step, _entry} -> {op, out} end) do
      [] -> nil
      [{"layered", _, _, _} | _] = laid -> graph(laid)
      [{"sequence", _, _, _} | _] = laid -> messages(laid)
      [{"gantt", _, step, _} | _] = laid -> tasks(laid, step)
    end
  end

  def new(_value), do: nil

  @doc """
  The walk as the hook reads it, under the Frame's `name`: `%{"walk", "intro", "out",
  "in", "stops"}`, `intro` what focusing the Frame reads, `out` and `in` what a move
  along no edge reads after the stop's text, `stops` each stop as a list. `nil` for no
  walk.
  """
  @spec payload(term(), term()) :: map() | nil
  def payload(%__MODULE__{} = graph, name) when is_binary(name) do
    {none_out, none_in} = graph.none

    %{
      "walk" => graph.walk,
      "intro" => intro(graph, name),
      "out" => none_out,
      "in" => none_in,
      "stops" =>
        Enum.map(graph.stops, fn {item, x, y, said, text, out, inn} ->
          [
            item,
            x,
            y,
            said,
            text,
            Enum.map(out, &Tuple.to_list/1),
            Enum.map(inn, &Tuple.to_list/1)
          ]
        end)
    }
  end

  def payload(_graph, _name), do: nil

  @doc """
  The keyboard element's attribute of the walk, `[{"data-mw-graph", json}]`, `[]` for
  no walk.
  """
  @spec attrs(term(), term()) :: [{String.t(), String.t()}]
  def attrs(graph, name) do
    case payload(graph, name) do
      nil -> []
      payload -> [{"data-mw-graph", JSON.encode!(payload)}]
    end
  end

  defp intro(%__MODULE__{stops: stops, edges: edges, nouns: {stop_noun, edge_noun}}, name) do
    counted = "#{length(stops)} #{stop_noun}"
    if edge_noun, do: "#{name}: #{counted}, #{edges} #{edge_noun}.", else: "#{name}: #{counted}."
  end

  defp output(step), do: to_string(Map.get(step, "output") || "")

  # -- a graph ----------------------------------------------------------------------------

  defp graph(laid) do
    nodes =
      for {"layered", "nodes", _step, entry} <- laid,
          {id, label, item, xy} <- rows(entry, "label", "x", "y") do
        name = Diagram.first_line(label, id)
        {id, {item, xy, name, name}}
      end

    links =
      for {"layered", "edges", _step, entry} <- laid,
          link <-
            Enum.zip([
              Columns.read(entry.table, "source"),
              Columns.read(entry.table, "target"),
              Columns.read(entry.table, "label")
            ]),
          do: link

    walk(
      %__MODULE__{
        walk: "graph",
        nouns: {"nodes", "edges"},
        none: {"no outgoing edges", "no incoming edges"}
      },
      nodes,
      links
    )
  end

  # -- a sequence -------------------------------------------------------------------------

  defp messages(laid) do
    participants =
      for {"sequence", "participants", _step, entry} <- laid,
          {id, label} <-
            Enum.zip(Columns.read(entry.table, "id"), Columns.read(entry.table, "label")),
          into: %{},
          do: {id, Diagram.first_line(label, id)}

    said = fn id -> Map.get(participants, id, to_string(id)) end

    stops =
      for {"sequence", "messages", _step, entry} <- laid,
          {from, to, label, xy, row} <-
            Enum.zip([
              Columns.read(entry.table, "from"),
              Columns.read(entry.table, "to"),
              Columns.read(entry.table, "label"),
              midpoints(entry),
              0..(Macaw.Data.Table.size(entry.table) - 1)//1
            ]) do
        base = "#{said.(from)} to #{said.(to)}"
        text = if blank?(label), do: base, else: "#{Diagram.first_line(label, "")}, #{base}"
        {item(entry, row), xy, said.(to), text, if(blank?(label), do: nil, else: label)}
      end

    # Each message is the edge to the next: its label the next message's.
    keyed = stops |> Enum.with_index() |> Enum.map(fn {stop, i} -> {i, stop} end)

    nodes =
      Enum.map(keyed, fn {i, {item, xy, name, text, _label}} -> {i, {item, xy, name, text}} end)

    links =
      keyed
      |> Enum.zip(Enum.drop(keyed, 1))
      |> Enum.map(fn {{i, _stop}, {j, {_item, _xy, _name, _text, label}}} -> {i, j, label} end)

    walk(
      %__MODULE__{
        walk: "messages",
        nouns: {"messages", nil},
        none: {"no later message", "no earlier message"}
      },
      nodes,
      links
    )
  end

  # -- a Gantt chart or a timeline --------------------------------------------------------

  defp tasks(laid, step) do
    label = to_string(Map.get(step, "label") || "label")
    milestone? = Map.get(step, "milestone") == true

    nodes =
      for {"gantt", output, _step, entry} <- laid,
          output in ["bars", "milestones"],
          n = Macaw.Data.Table.size(entry.table),
          {{id, title, item, xy}, start, finish} <-
            Enum.zip([
              rows(entry, label, "x", "y"),
              padded(Columns.read(entry.table, "start"), n),
              padded(Columns.read(entry.table, "end"), n)
            ]) do
        name = Diagram.first_line(title, id)

        text =
          if milestone? or Diagram.date(start) == Diagram.date(finish),
            do: "#{name}, #{Diagram.date(start)}",
            else: "#{name}, #{Diagram.date(start)} to #{Diagram.date(finish)}"

        {id, {item, xy, name, text}}
      end

    links =
      for {"gantt", "dependencies", _step, entry} <- laid,
          {source, target} <-
            Enum.zip(Columns.read(entry.table, "source"), Columns.read(entry.table, "target")),
          do: {source, target, nil}

    # A chart that draws no dependencies (a timeline) counts none.
    depends = if Enum.any?(laid, &match?({"gantt", "dependencies", _, _}, &1)), do: "dependencies"
    nouns = {if(milestone?, do: "events", else: "tasks"), depends}

    walk(
      %__MODULE__{
        walk: "dependencies",
        nouns: nouns,
        none: {"no dependent task", "no prerequisite"}
      },
      nodes,
      links
    )
  end

  # -- the walk ---------------------------------------------------------------------------

  # A table's rows as `{id, label, item, {x, y} | nil}`: its `id` (else its item), the
  # label column, its item key and its position.
  defp rows(entry, label, x, y) do
    n = Macaw.Data.Table.size(entry.table)
    ids = padded(Columns.read(entry.table, "id"), n)
    labels = padded(Columns.read(entry.table, label), n)
    {left, top} = origin(entry)

    [ids, labels, numbers(entry.table, x, n), numbers(entry.table, y, n), 0..(n - 1)//1]
    |> Enum.zip()
    |> Enum.map(fn {id, label, x, y, row} ->
      item = item(entry, row)
      {id || item, label, item, placed(x, y, left, top)}
    end)
  end

  # Each message's position: the middle of its route's ends.
  defp midpoints(entry) do
    n = Macaw.Data.Table.size(entry.table)
    {left, top} = origin(entry)
    read = &numbers(entry.table, &1, n)

    [read.("start_x"), read.("end_x"), read.("start_y"), read.("end_y")]
    |> Enum.zip()
    |> Enum.map(fn
      {sx, ex, sy, ey} when is_number(sx) and is_number(ex) and is_number(sy) and is_number(ey) ->
        {left + (sx + ex) / 2, top + (sy + ey) / 2}

      _unplaced ->
        nil
    end)
  end

  # Stops by id (`{id, {item, xy, name, text}}`) and links `{source, target, label}` by id:
  # each stop's outgoing and incoming edges, numbered in edge order; a link naming no stop
  # is dropped.
  defp walk(graph, nodes, links) do
    index = nodes |> Enum.with_index() |> Map.new(fn {{id, _stop}, i} -> {id, i} end)
    places = nodes |> Enum.map(fn {_id, {_item, xy, _name, _text}} -> xy end) |> List.to_tuple()

    edges =
      for {source, target, label} <- links,
          is_map_key(index, source) and is_map_key(index, target) do
        {Map.fetch!(index, source), Map.fetch!(index, target),
         if(blank?(label), do: nil, else: Diagram.first_line(label, ""))}
      end
      |> Enum.with_index()

    out = Enum.group_by(edges, fn {{s, _t, _l}, _e} -> s end)
    inn = Enum.group_by(edges, fn {{_s, t, _l}, _e} -> t end)

    stops =
      nodes
      |> Enum.with_index()
      |> Enum.map(fn {{_id, {item, xy, name, text}}, i} ->
        {x, y} = xy || {nil, nil}

        outgoing =
          for {{_s, t, label}, e} <- Map.get(out, i, []),
              do: {t, bearing(xy, elem(places, t)), label, e}

        incoming =
          for {{s, _t, label}, e} <- Map.get(inn, i, []),
              do: {s, bearing(xy, elem(places, s)), label, e}

        {item, rounded(x), rounded(y), name, text, outgoing, incoming}
      end)

    %{graph | stops: stops, edges: length(edges)}
  end

  # The bearing from one place to another, degrees clockwise from the right (the
  # drawing's y grows down), to a tenth; `nil` for an unplaced end or one place.
  defp bearing({x0, y0}, {x1, y1}) when x0 != x1 or y0 != y1,
    do: Float.round(:math.atan2(y1 - y0, x1 - x0) * 180 / :math.pi(), 1)

  defp bearing(_from, _to), do: nil

  defp item(entry, row), do: "#{entry.frame}.#{entry.index}.#{row}"

  defp origin(%{outer: %{box: [bx, by | _], margin: margin}}),
    do: {bx + margin.left, by + margin.top}

  defp origin(_entry), do: {0, 0}

  defp placed(x, y, left, top) when is_number(x) and is_number(y), do: {left + x, top + y}
  defp placed(_x, _y, _left, _top), do: nil

  # A number column folded from its packed buffers into a list of `n`, `nil`s for a
  # column the table lacks.
  defp numbers(table, name, n) do
    case table |> Columns.fold(name, [], &[&1 | &2]) |> :lists.reverse() do
      values when length(values) == n -> values
      _missing -> List.duplicate(nil, n)
    end
  end

  defp padded(values, n) when length(values) == n, do: values
  defp padded(_values, n), do: List.duplicate(nil, n)

  defp rounded(n) when is_number(n), do: Float.round(n * 1.0, 2)
  defp rounded(_n), do: nil

  defp blank?(text), do: text in [nil, ""]
end
