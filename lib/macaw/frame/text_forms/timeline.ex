defmodule Macaw.Frame.TextForms.Timeline do
  @moduledoc """
  The `timeline` text form (spec/02 §11.3, spec/13 §7.3): a timeline written as mermaid
  writes one, read into a design whose `gantt` step sets each event on a time grid as a
  milestone (a `symbol` diamond and a `text` label beside it), its sections banded as
  lanes (`Macaw.Frame.TextForms`).

      timeline
        title Releases
        section Early
          2024 : Prototype : First user
          2025-06 : Beta
        section Now
          2026-03-14 : Launch
                     : Press

  - `title` names the design (`meta.name`); `section Name` starts a period.
  - **An entry** is `time : event`, more events after further colons; a line `: event`
    adds an event at the entry before it. A time is a year (`2024`), a month (`2025-06`)
    or a date (`2026-03-14`), read as its first day.

  Rows: `events` (`t` a `Date`, `label`, `period` the section), one an event, in order.
  Faults, every one at once: `{:time, text}`, `{:expected, :entry}`, `{:expected, :event}`.
  `print/1` writes the title, the sections and an entry an event, a time as a year when it
  is a year's first day, a month when it is a month's.
  """

  @behaviour Macaw.Frame.TextForm

  alias Macaw.Frame.TextForms, as: Forms

  @impl true
  def name, do: "timeline"

  @impl true
  def vocabulary, do: %{keywords: ~w(timeline title section)}

  @impl true
  def parse(text, _opts) when is_binary(text) do
    {header, lines} = Forms.lines(text)

    with {:ok, words} <- Forms.header(header, name()) do
      faults =
        for word <- Enum.take(words, 1),
            do: Forms.fault(header.n, Forms.column(header.text, word), {:unexpected, word})

      state = %{
        title: nil,
        section: nil,
        last: nil,
        events: [],
        faults: faults,
        at: %{events: [], title: nil}
      }

      lines |> Enum.reduce(state, &statement/2) |> finish(header)
    end
  end

  def parse(_text, _opts), do: {:error, [Forms.fault(1, 1, {:type, :string})]}

  defp statement(%{n: n, text: text}, state) do
    {indent, rest} = Forms.indented(text)
    column = Forms.col(text, indent)
    at = Forms.at(n, text, indent, byte_size(rest))

    cond do
      match = Regex.run(~r/^title\s+(.+)$/, rest) ->
        %{state | title: String.trim(Enum.at(match, 1)), at: %{state.at | title: at}}

      match = Regex.run(~r/^section\s+(.+)$/, rest) ->
        %{state | section: String.trim(Enum.at(match, 1))}

      String.starts_with?(rest, ":") ->
        case state.last do
          nil -> fault(state, n, column, {:expected, :entry})
          t -> events(state, t, String.split(rest, ":") |> tl(), n, column, at)
        end

      String.contains?(rest, ":") ->
        [time | labels] = String.split(rest, ":")

        case time(String.trim(time)) do
          {:ok, t} -> events(%{state | last: t}, t, labels, n, column, at)
          :error -> fault(state, n, column, {:time, String.trim(time)})
        end

      true ->
        fault(state, n, column, {:expected, :entry})
    end
  end

  defp events(state, t, labels, n, column, at) do
    labels = Enum.map(labels, &String.trim/1)

    if Enum.any?(labels, &(&1 == "")) do
      fault(state, n, column, {:expected, :event})
    else
      rows = for label <- labels, do: %{"t" => t, "label" => label, "period" => state.section}

      %{
        state
        | events: Enum.reverse(rows) ++ state.events,
          at: Map.update!(state.at, :events, &(List.duplicate(at, length(rows)) ++ &1))
      }
    end
  end

  defp time(text) do
    case Regex.run(~r/^(\d{4})(?:-(\d{2})(?:-(\d{2}))?)?$/, text) do
      [_all, y] ->
        Date.new(String.to_integer(y), 1, 1) |> ok()

      [_all, y, m] ->
        Date.new(String.to_integer(y), String.to_integer(m), 1) |> ok()

      [_all, y, m, d] ->
        Date.new(String.to_integer(y), String.to_integer(m), String.to_integer(d)) |> ok()

      nil ->
        :error
    end
  end

  defp ok({:ok, date}), do: {:ok, date}
  defp ok(_invalid), do: :error

  defp fault(state, n, column, reason),
    do: %{state | faults: [Forms.fault(n, column, reason) | state.faults]}

  defp finish(state, header) do
    case Enum.reverse(state.faults) do
      [] ->
        %{n: n, text: text} = header
        head = {n, 1, String.length(text)}
        events = Enum.reverse(state.events)

        map =
          Map.new(
            [{[:frames, "main"], head}] ++
              for({_l, i} <- Enum.with_index(layers()), do: {[:layers, i], head}) ++
              if(state.at.title, do: [{[:meta], state.at.title}], else: []) ++
              for(
                {at, i} <- Enum.with_index(Enum.reverse(state.at.events)),
                do: {[:slots, "events", :rows, i], at}
              )
          )

        {:ok, design(events, state.title), map}

      faults ->
        {:error, Enum.sort_by(faults, fn {[:text, n, c], _} -> {n, c} end)}
    end
  end

  defp design(events, title) do
    slot =
      Forms.slot(
        ~w(t label period),
        %{"t" => :time, "label" => :text, "period" => :category},
        events,
        optional: ["period"]
      )

    meta = if title, do: %{name: title}, else: %{}
    Forms.design(%{"events" => slot}, layers(), meta)
  end

  defp layers do
    step = fn output ->
      %{
        slot: "events",
        steps: [
          %{
            "op" => "gantt",
            "from" => "t",
            "section" => "period",
            "milestone" => true,
            "left" => 120,
            "output" => output
          }
        ]
      }
    end

    [
      %{
        kind: "grid",
        data: step.("grid"),
        channels: %{"x0" => "x0", "x1" => "x1", "label" => "label"}
      },
      %{
        kind: "lane",
        data: step.("sections"),
        channels: %{"y0" => "y0", "y1" => "y1", "label" => "label"},
        options: %{"header" => 120}
      },
      %{
        kind: "symbol",
        data: step.("milestones"),
        channels: %{"x" => "x", "y" => "y"},
        style: %{marker: %{shape: :diamond, size: 100}}
      },
      %{
        kind: "text",
        data: step.("milestones"),
        channels: %{"x" => "x", "y" => "y", "value" => "label"},
        label: %{text: "\#{field(label)}", anchor: :right, dx: 10}
      }
    ]
  end

  # -- printing --------------------------------------------------------------------------------

  @impl true
  def print(fragment) when is_map(fragment) do
    title =
      case fragment do
        %{meta: %{name: name}} when is_binary(name) -> ["title " <> name]
        _none -> []
      end

    {lines, _period} =
      Enum.flat_map_reduce(Forms.rows(fragment, "events"), :none, fn event, period ->
        heading =
          if event["period"] != period and event["period"] != nil,
            do: ["section " <> event["period"]],
            else: []

        {heading ++ [entry(event)], event["period"]}
      end)

    if Enum.member?(lines, :error),
      do: :error,
      else:
        Forms.checked(__MODULE__, fragment, Enum.intersperse(["timeline" | title] ++ lines, "\n"))
  end

  def print(_fragment), do: :error

  defp entry(%{"t" => %Date{} = t, "label" => label}) when is_binary(label) do
    if String.contains?(label, [":", "\n"]) or String.trim(label) != label or label == "",
      do: :error,
      else: "  #{time_text(t)} : #{label}"
  end

  defp entry(_event), do: :error

  defp time_text(%Date{month: 1, day: 1, year: y}), do: pad(y)

  defp time_text(%Date{day: 1, year: y, month: m}),
    do: "#{pad(y)}-#{String.pad_leading("#{m}", 2, "0")}"

  defp time_text(date), do: Date.to_iso8601(date)

  defp pad(y), do: String.pad_leading("#{y}", 4, "0")
end
