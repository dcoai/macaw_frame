defmodule Macaw.Draw.Layout.Sequence do
  @moduledoc """
  Sequence lanes (spec/08 §12): a sequence diagram's participants as lanes across and its
  events down, the second cut's sequence diagram layout.

      iex> alias Macaw.Draw.Layout.Sequence
      iex> {:ok, sequence} = Sequence.new(participant_sep: 20)
      iex> participants = [%{id: "a", width: 40, height: 20}, %{id: "b", width: 40, height: 20}]
      iex> {:ok, result} =
      ...>   Sequence.generate(sequence, participants, [{:message, %{from: "a", to: "b", label: {80, 10}}}])
      iex> Enum.map(result.participants, & &1.x)
      [20.0, 116.0]

  **Lanes across** (§12.3). Lane 0's center is `margin + width_0 / 2`, each next gap starts
  at `(width_i + width_{i+1}) / 2 + participant_sep`, and every requirement widens the gaps:
  a message's label between its lanes, a self-message's loop and label or a note beside a
  lane in the gap after it (before it for `left_of`), a note over lanes between them. The
  requirements are applied narrowest span first, then in event order, each deficit added
  to the **last** gap it spans, as Mermaid's sequence layout does (spec/08 decision 11).

  **Events down** (§12.4). Headers occupy `[margin, margin + H]`, `H` the tallest, and a
  cursor starting `message_sep` below them is advanced by each event: a message's arrow
  sits under its label, a note's box at the cursor, a fragment's label and sections, a
  gap. Activations nest per lane, each `activation_offset` right of the one it is inside,
  and an arrow ends at the edge of its target's innermost bar. Fragments enclose their
  events, padded by `fragment_pad` per level so a nested one sits inside its parent. A
  created participant's header is placed at its create event; a destroyed one's lifeline
  ends at the destroy event.

  Options (§12.2), checked by `new/1`, each a non-negative number but `mirror`:

  | Option | Default |
  |---|---|
  | `participant_sep` | `40` |
  | `message_sep` | `16` |
  | `label_pad` | `8` |
  | `self_width`, `self_height` | `30`, `24` |
  | `activation_width` | `10` |
  | `activation_offset` | `5` |
  | `fragment_pad` | `10` |
  | `note_pad` | `10` |
  | `mirror` | `false` |
  | `margin` | `0` |
  """

  alias Macaw.Draw.Layout
  alias Macaw.Draw.Layout.Sequence.{Down, Result}

  @kinds [:sync, :async, :reply]
  @sides [:target, :source]

  defstruct participant_sep: 40,
            message_sep: 16,
            label_pad: 8,
            self_width: 30,
            self_height: 24,
            activation_width: 10,
            activation_offset: 5,
            fragment_pad: 10,
            note_pad: 10,
            mirror: false,
            margin: 0

  @type t :: %__MODULE__{
          participant_sep: number(),
          message_sep: number(),
          label_pad: number(),
          self_width: number(),
          self_height: number(),
          activation_width: number(),
          activation_offset: number(),
          fragment_pad: number(),
          note_pad: number(),
          mirror: boolean(),
          margin: number()
        }

  @typedoc "One event (§12.1)."
  @type event ::
          {:message, map()}
          | {:create, map()}
          | {:destroy, term()}
          | {:note, map()}
          | {:open, map()}
          | {:section, map() | nil}
          | {:close, nil}
          | {:gap, number()}

  @doc "The message kinds: `[:sync, :async, :reply]`."
  @spec kinds() :: [atom()]
  def kinds, do: @kinds

  @doc "`new/1` with every option at its default."
  @spec new() :: {:ok, t()}
  def new, do: new([])

  @doc "The layout of `opts` (§12.2): `{:ok, sequence}` or `{:error, faults}`."
  @spec new(keyword() | map()) :: {:ok, t()} | Layout.error()
  def new(opts) do
    numbers =
      for {key, default} <- [
            participant_sep: 40,
            message_sep: 16,
            label_pad: 8,
            self_width: 30,
            self_height: 24,
            activation_width: 10,
            activation_offset: 5,
            fragment_pad: 10,
            note_pad: 10,
            margin: 0
          ],
          do: {key, default, :non_negative_number}

    with {:ok, values} <- Layout.check(opts, numbers ++ [{:mirror, false, :boolean}]),
         do: {:ok, struct(__MODULE__, values)}
  end

  @doc """
  The sequence diagram of `participants`, ordered `%{id, width, height}` header boxes in
  lane order, and `events`, ordered as §12.1's table lists them (§12.3, §12.4).

  A message is `%{from, to}` with optional `kind` (one of `kinds/0` or its spelling,
  `:sync` by default), `label` (`{w, h}` or `nil`), `activate` and `deactivate` (`:target`,
  `:source` or `nil`); a note `%{over: [id] | [id, id]}`, `%{left_of: id}` or
  `%{right_of: id}` with `size: {w, h}`; a fragment `%{kind, label}`.

  Answers `{:ok, %Sequence.Result{}}` or `{:error, faults}`, each at its event's path: a
  participant no list names `{[:events, i, field], {:unknown_participant, id}}`; a
  `:close` or `:section` with no open fragment `{[:events, i], :no_fragment}`; a fragment
  left open `{[:events, i], :unclosed}` at its `:open`; a `deactivate` with no open
  activation `{[:events, i, :deactivate], :no_activation}`; a message from or to a
  destroyed lane `{[:events, i, field], {:destroyed, id}}`; an event of no known shape
  `{[:events, i], {:type, :event}}`.
  """
  @spec generate(t(), [map()], [event()]) :: {:ok, Result.t()} | Layout.error()
  def generate(%__MODULE__{} = sequence, participants, events)
      when is_list(participants) and is_list(events) do
    {lanes, faults} = check_participants(participants)
    index = lanes |> Enum.with_index() |> Map.new(fn {p, i} -> {p.id, i} end)

    {read, faults} =
      events
      |> Enum.with_index()
      |> Enum.reduce({[], faults}, fn {event, i}, {read, faults} ->
        case read_event(event, i, index) do
          {:ok, e} -> {[e | read], faults}
          {:error, more} -> {read, faults ++ more}
        end
      end)

    case faults do
      [] -> Down.layout(sequence, lanes, Enum.reverse(read))
      faults -> {:error, Macaw.Layers.Fault.sort(faults)}
    end
  end

  def generate(sequence, participants, events),
    do:
      Layout.types([
        {sequence, {:layout, __MODULE__}},
        {participants, :list},
        {events, :list}
      ])

  defp check_participants(participants) do
    {lanes, faults, _seen} =
      participants
      |> Enum.with_index()
      |> Enum.reduce({[], [], MapSet.new()}, fn {p, i}, {lanes, faults, seen} ->
        case p do
          %{id: id, width: w, height: h}
          when is_number(w) and is_number(h) and w >= 0 and h >= 0 ->
            if MapSet.member?(seen, id),
              do: {lanes, [{[:participants, i], {:duplicate, id}} | faults], seen},
              else:
                {[%{id: id, width: w, height: h, row: i} | lanes], faults, MapSet.put(seen, id)}

          _other ->
            {lanes, [{[:participants, i], {:type, :participant}} | faults], seen}
        end
      end)

    {Enum.reverse(lanes), Enum.reverse(faults)}
  end

  # -- reading events -----------------------------------------------------------------------
  #
  # An event read is `{tag, i, fields}` with participants as lane indices.

  defp read_event({kind, m}, i, index) when kind in [:message, :create] and is_map(m) do
    path = [:events, i]

    reads = [
      lane(Map.get(m, :from), path ++ [:from], index),
      lane(Map.get(m, :to), path ++ [:to], index),
      member(Map.get(m, :kind, :sync), @kinds, path, :kind),
      label(Map.get(m, :label), path ++ [:label]),
      side(Map.get(m, :activate), path, :activate),
      side(Map.get(m, :deactivate), path, :deactivate)
    ]

    with {:ok, [from, to, k, label, activate, deactivate]} <- collect(reads) do
      {:ok,
       {:message, i,
        %{
          from: from,
          to: to,
          kind: k,
          label: label,
          activate: activate,
          deactivate: deactivate,
          create: kind == :create
        }}}
    end
  end

  defp read_event({:destroy, id}, i, index) do
    with {:ok, lane} <- lane(id, [:events, i], index), do: {:ok, {:destroy, i, lane}}
  end

  defp read_event({:note, n}, i, index) when is_map(n) do
    path = [:events, i]

    placement =
      cond do
        Map.has_key?(n, :over) -> {:over, List.wrap(n.over), :over}
        Map.has_key?(n, :left_of) -> {:left_of, [n.left_of], :left_of}
        Map.has_key?(n, :right_of) -> {:right_of, [n.right_of], :right_of}
        true -> nil
      end

    case placement do
      {where, ids, field} when length(ids) in [1, 2] ->
        reads =
          Enum.map(ids, &lane(&1, path ++ [field], index)) ++
            [box(Map.get(n, :size), path ++ [:size])]

        with {:ok, read} <- collect(reads) do
          {lanes, [size]} = Enum.split(read, -1)
          {:ok, {:note, i, %{placement: where, lanes: Enum.sort(lanes), size: size}}}
        end

      _other ->
        {:error, [{path, {:type, :note}}]}
    end
  end

  defp read_event({:open, f}, i, _index) when is_map(f) do
    path = [:events, i]
    kind = Map.get(f, :kind)

    kind_read =
      cond do
        is_binary(kind) -> {:ok, kind}
        is_atom(kind) and kind != nil -> {:ok, Atom.to_string(kind)}
        true -> {:error, [{path ++ [:kind], {:type, :string}}]}
      end

    with {:ok, [kind, label]} <- collect([kind_read, label(Map.get(f, :label), path ++ [:label])]),
         do: {:ok, {:open, i, %{kind: kind, label: label}}}
  end

  defp read_event({:section, s}, i, _index) when is_map(s) or is_nil(s) do
    with {:ok, label} <- label(s && Map.get(s, :label), [:events, i, :label]),
         do: {:ok, {:section, i, %{label: label}}}
  end

  defp read_event({:close, _}, i, _index), do: {:ok, {:close, i, nil}}
  defp read_event({:gap, h}, i, _index) when is_number(h) and h >= 0, do: {:ok, {:gap, i, h}}
  defp read_event(_event, i, _index), do: {:error, [{[:events, i], {:type, :event}}]}

  defp collect(reads) do
    case Enum.flat_map(reads, fn
           {:ok, _} -> []
           {:error, faults} -> faults
         end) do
      [] -> {:ok, Enum.map(reads, &elem(&1, 1))}
      faults -> {:error, faults}
    end
  end

  defp lane(id, path, index) do
    case Map.fetch(index, id) do
      {:ok, lane} -> {:ok, lane}
      :error -> {:error, [{path, {:unknown_participant, id}}]}
    end
  end

  defp member(value, members, path, key) do
    case Layout.spell(value, members) do
      {:ok, atom} -> {:ok, atom}
      _ -> {:error, [{path ++ [key], {:unknown, key, value}}]}
    end
  end

  defp side(nil, _path, _key), do: {:ok, nil}
  defp side(value, path, key), do: member(value, @sides, path, key)

  defp label(nil, _path), do: {:ok, nil}
  defp label(value, path), do: box(value, path)

  defp box({w, h}, _path) when is_number(w) and is_number(h) and w >= 0 and h >= 0,
    do: {:ok, {w, h}}

  defp box([w, h], path), do: box({w, h}, path)
  defp box(_value, path), do: {:error, [{path, {:type, :size}}]}

  @doc """
  The columns of a sequence diagram (§12.5), `"row"` the event's index (a participant's
  its position in the list):

  - `:participants`: `"row"`, `"id"`, `"x"`, `"x0"`, `"y0"`, `"x1"`, `"y1"` (the header),
    `"footer_y0"`, `"footer_y1"` (`nil` without a footer), `"lifeline_y0"`, `"lifeline_y1"`;
  - `:messages`: `"row"`, `"from"`, `"to"`, `"kind"` (its spelling), `"x0"`, `"x1"`, `"y"`,
    `"path"`, `"label_x"`, `"label_y"`, `"end_angle"`;
  - `:activations`: `"row"` (the opening event), `"lane"`, `"depth"`, `"x0"`, `"y0"`,
    `"x1"`, `"y1"`;
  - `:notes`: `"row"`, `"placement"`, `"x0"`, `"y0"`, `"x1"`, `"y1"`;
  - `:fragments`: `"row"` (the `:open`), `"kind"`, `"depth"`, `"x0"`, `"y0"`, `"x1"`,
    `"y1"`, `"label_x"`, `"label_y"`, `"sections"` (each row its dividers' y);
  - `:destroys`: `"row"`, `"lane"`, `"x"`, `"y"`, `"path"` (the cross).
  """
  @spec columns(Result.t(), atom() | String.t()) :: %{String.t() => [term()]} | Layout.error()
  def columns(%Result{} = result, output) when is_atom(output) or is_binary(output) do
    case Layout.spell(output, [
           :participants,
           :messages,
           :activations,
           :notes,
           :fragments,
           :destroys
         ]) do
      {:ok, :participants} ->
        ps = result.participants

        %{
          "row" => Enum.map(ps, & &1.row),
          "id" => Enum.map(ps, & &1.id),
          "x" => Enum.map(ps, & &1.x),
          "x0" => Enum.map(ps, &elem(&1.header, 0)),
          "y0" => Enum.map(ps, &elem(&1.header, 1)),
          "x1" => Enum.map(ps, &elem(&1.header, 2)),
          "y1" => Enum.map(ps, &elem(&1.header, 3)),
          "footer_y0" => Enum.map(ps, &(&1.footer && elem(&1.footer, 1))),
          "footer_y1" => Enum.map(ps, &(&1.footer && elem(&1.footer, 3))),
          "lifeline_y0" => Enum.map(ps, &elem(&1.lifeline, 0)),
          "lifeline_y1" => Enum.map(ps, &elem(&1.lifeline, 1))
        }

      {:ok, :messages} ->
        ms = result.messages

        Map.merge(fields(ms, ~w(from to x0 x1 y path end_angle)a), %{
          "row" => Enum.map(ms, & &1.index),
          "kind" => Enum.map(ms, &Atom.to_string(&1.kind)),
          "label_x" => Enum.map(ms, &(&1.label && elem(&1.label, 0))),
          "label_y" => Enum.map(ms, &(&1.label && elem(&1.label, 1)))
        })

      {:ok, :activations} ->
        fields(result.activations, ~w(row lane depth x0 y0 x1 y1)a)

      {:ok, :notes} ->
        notes = result.notes

        fields(notes, ~w(x0 y0 x1 y1)a)
        |> Map.put("row", Enum.map(notes, & &1.index))
        |> Map.put("placement", Enum.map(notes, &Atom.to_string(&1.placement)))

      {:ok, :fragments} ->
        fs = result.fragments

        fields(fs, ~w(kind depth x0 y0 x1 y1 sections)a)
        |> Map.put("row", Enum.map(fs, & &1.index))
        |> Map.put("label_x", Enum.map(fs, &elem(&1.label, 0)))
        |> Map.put("label_y", Enum.map(fs, &elem(&1.label, 1)))

      {:ok, :destroys} ->
        fields(result.destroys, ~w(lane x y path)a)
        |> Map.put("row", Enum.map(result.destroys, & &1.index))

      :error ->
        {:error, [{[:output], {:unknown, :output, output}}]}
    end
  end

  def columns(result, output),
    do: Layout.types([{result, {:result, Result}}, {output, :spelling}])

  defp fields(records, keys),
    do: Map.new(keys, fn k -> {Atom.to_string(k), Enum.map(records, &Map.fetch!(&1, k))} end)
end
