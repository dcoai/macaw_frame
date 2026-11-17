defmodule Macaw.Frame.TextForms.Sequence do
  @moduledoc """
  The `sequenceDiagram` text form (spec/02 §11.3, spec/13 §7.3): a sequence diagram
  written as mermaid writes one, read into a design whose `sequence` step lays its
  participants across and its events down (`Macaw.Frame.TextForms`).

      sequenceDiagram
        participant C as Client
        actor U
        C->>+API: GET /orders
        API-->>-C: 200
        C-)U: notify
        Note over C,API: cached

  - **A participant** is `participant Id` or `actor Id`, with `as Label`; one named only
    by a message is a participant labeled by its id. They are lanes in order of first
    appearance.
  - **A message** is `From<arrow>To: text`, the arrow `->>` (`sync`), `-->>` (`reply`) or
    `-)` (`async`); a `+` before `To` opens an activation on it, a `-` closes the
    sender's.
  - **A note** is `Note left of Id: text`, `Note right of Id: text` or
    `Note over Id[,Id]: text`.

  Rows: `nodes` (`id`, `label`, `shape` `actor` or `rect`); `messages` (`from`, `to`,
  `label`, `kind` (`sync`, `reply`, `async`, `note`, `note_left`, `note_right`),
  `activate`, `deactivate`) in order, one an event. Faults, every one at once:
  `{:expected, :message}`, `{:expected, :participant}`. `print/1` writes the participants,
  then the events.
  """

  @behaviour Macaw.Frame.TextForm

  alias Macaw.Frame.TextForms, as: Forms

  @id "[A-Za-z0-9_]+"
  @arrows %{"->>" => "sync", "-->>" => "reply", "-)" => "async"}
  @message ~r/^(#{@id})\s*(-->>|->>|-\))\s*([+-]?)\s*(#{@id})\s*:\s?(.*)$/
  @note ~r/^[Nn]ote\s+(left of|right of|over)\s+(#{@id})(?:\s*,\s*(#{@id}))?\s*:\s?(.*)$/
  @notes %{"left of" => "note_left", "right of" => "note_right", "over" => "note"}

  @impl true
  def name, do: "sequenceDiagram"

  @impl true
  def vocabulary,
    do: %{keywords: ~w(sequenceDiagram participant actor as Note left right of over)}

  @impl true
  def parse(text, _opts) when is_binary(text) do
    {header, lines} = Forms.lines(text)

    with {:ok, words} <- Forms.header(header, name()) do
      faults =
        for word <- Enum.take(words, 1),
            do: Forms.fault(header.n, Forms.column(header.text, word), {:unexpected, word})

      state = %{nodes: {[], %{}}, events: [], faults: faults, at: %{nodes: %{}, events: []}}
      lines |> Enum.reduce(state, &statement/2) |> finish(header)
    end
  end

  def parse(_text, _opts), do: {:error, [Forms.fault(1, 1, {:type, :string})]}

  defp statement(%{n: n, text: text}, state) do
    {indent, rest} = Forms.indented(text)
    at = Forms.at(n, text, indent, byte_size(rest))

    cond do
      match = Regex.run(~r/^(participant|actor)\s+(#{@id})(?:\s+as\s+(.+))?$/, rest) ->
        [_all, word, id | label] = match
        label = if label == [], do: id, else: Forms.label(hd(label))
        shape = if word == "actor", do: "actor", else: "rect"
        put(state, id, %{"label" => label, "shape" => shape}, at)

      match = Regex.run(@message, rest) ->
        [_all, from, arrow, sign, to, label] = match
        state = state |> put(from, %{}, at) |> put(to, %{}, at)

        event(
          state,
          %{
            "from" => from,
            "to" => to,
            "label" => Forms.label(label),
            "kind" => Map.fetch!(@arrows, arrow),
            "activate" => if(sign == "+", do: "target"),
            "deactivate" => if(sign == "-", do: "source")
          },
          at
        )

      match = Regex.run(@note, rest) ->
        [_all, place, from, to, label] = match
        to = if to == "", do: nil, else: to
        state = state |> put(from, %{}, at) |> then(&if(to, do: put(&1, to, %{}, at), else: &1))

        event(
          state,
          %{
            "from" => from,
            "to" => to,
            "label" => Forms.label(label),
            "kind" => Map.fetch!(@notes, place),
            "activate" => nil,
            "deactivate" => nil
          },
          at
        )

      String.starts_with?(rest, ["participant", "actor"]) ->
        fault(state, n, Forms.col(text, indent), {:expected, :participant})

      true ->
        fault(state, n, Forms.col(text, indent), {:expected, :message})
    end
  end

  defp event(state, row, at),
    do: %{state | events: [row | state.events], at: Map.update!(state.at, :events, &[at | &1])}

  defp put(state, id, row, at) do
    known? = Map.has_key?(elem(state.nodes, 1), id)

    row =
      if known?, do: row, else: Map.merge(%{"id" => id, "label" => id, "shape" => "rect"}, row)

    %{
      state
      | nodes: Forms.put_node(state.nodes, id, row),
        at: Map.update!(state.at, :nodes, &Map.put_new(&1, id, at))
    }
  end

  defp fault(state, n, column, reason),
    do: %{state | faults: [Forms.fault(n, column, reason) | state.faults]}

  defp finish(state, header) do
    case Enum.reverse(state.faults) do
      [] ->
        nodes = Forms.ordered(state.nodes)
        events = Enum.reverse(state.events)
        %{n: n, text: text} = header
        head = {n, 1, String.length(text)}

        map =
          Map.new(
            [{[:frames, "main"], head}] ++
              for({_l, i} <- Enum.with_index(layers()), do: {[:layers, i], head}) ++
              for(
                {row, i} <- Enum.with_index(nodes),
                do: {[:slots, "nodes", :rows, i], state.at.nodes[row["id"]]}
              ) ++
              for(
                {at, i} <- Enum.with_index(Enum.reverse(state.at.events)),
                do: {[:slots, "messages", :rows, i], at}
              )
          )

        {:ok, design(nodes, events), map}

      faults ->
        {:error, Enum.sort_by(faults, fn {[:text, n, c], _} -> {n, c} end)}
    end
  end

  defp design(nodes, events) do
    Forms.design(
      %{
        "nodes" =>
          Forms.slot(
            ~w(id label shape),
            %{"id" => :category, "label" => :text, "shape" => :category},
            nodes,
            identity: "id",
            optional: ["shape"]
          ),
        "messages" =>
          Forms.slot(
            ~w(from to label kind activate deactivate),
            %{
              "from" => :category,
              "to" => :category,
              "label" => :text,
              "kind" => :category,
              "activate" => :category,
              "deactivate" => :category
            },
            events,
            optional: ~w(to label activate deactivate)
          )
      },
      layers()
    )
  end

  defp layers do
    step = fn output ->
      %{slot: "messages", steps: [%{"op" => "sequence", "nodes" => "nodes", "output" => output}]}
    end

    box = %{"x" => "x", "y" => "y", "width" => "width", "height" => "height", "label" => "label"}

    [
      %{
        kind: "lane",
        data: step.("participants"),
        channels: %{"x0" => "x0", "x1" => "x1", "y0" => "y0", "y1" => "y1", "label" => "label"},
        options: %{"header" => 32}
      },
      %{kind: "node", data: step.("activations"), channels: box},
      %{
        kind: "edge",
        data: step.("messages"),
        channels: %{"path" => "path", "label" => "label", "head" => "head", "line" => "line"}
      },
      %{kind: "node", data: step.("notes"), channels: Map.put(box, "shape", "shape")}
    ]
  end

  # -- printing --------------------------------------------------------------------------------

  @impl true
  def print(fragment) when is_map(fragment) do
    participants =
      for %{"id" => id, "label" => label, "shape" => shape} <- Forms.rows(fragment, "nodes") do
        word = if shape == "actor", do: "actor", else: "participant"
        if label == id, do: "#{word} #{id}", else: "#{word} #{id} as #{Forms.written(label)}"
      end

    events = Enum.map(Forms.rows(fragment, "messages"), &event_text/1)

    if Enum.member?(events, :error),
      do: :error,
      else:
        Forms.checked(
          __MODULE__,
          fragment,
          Enum.intersperse(["sequenceDiagram" | participants ++ events], "\n")
        )
  end

  def print(_fragment), do: :error

  defp event_text(%{"kind" => kind} = row) do
    label = Forms.written(row["label"] || "")

    case {Enum.find_value(@arrows, fn {arrow, k} -> if k == kind, do: arrow end),
          Enum.find_value(@notes, fn {place, k} -> if k == kind, do: place end)} do
      {arrow, nil} when arrow != nil ->
        sign =
          cond do
            row["activate"] == "target" and row["deactivate"] == nil -> "+"
            row["deactivate"] == "source" and row["activate"] == nil -> "-"
            row["activate"] == nil and row["deactivate"] == nil -> ""
            true -> :error
          end

        if sign == :error, do: :error, else: "#{row["from"]}#{arrow}#{sign}#{row["to"]}: #{label}"

      {nil, place} when place != nil ->
        over = if row["to"], do: "#{row["from"]},#{row["to"]}", else: row["from"]
        "Note #{place} #{over}: #{label}"

      _unknown ->
        :error
    end
  end

  defp event_text(_row), do: :error
end
