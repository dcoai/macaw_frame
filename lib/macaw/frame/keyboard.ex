defmodule Macaw.Frame.Keyboard do
  @moduledoc """
  The keyboard's request and answer (spec/11 §5.6), the server side of visualize's
  `Visualize.Hooks.Keyboard`, carried on macaw_component's request transition
  (`request/2`, macaw_component spec/02 §7.3): the Frame declares the requests `"arm"`,
  `"disarm"` and `"key"`, and its hook (`FrameKeyboard`, proposal #12) sends them on the
  runtime's request path.

  - **`"key"`** carries `{from, moves, seq}`: `from` the point the hook stands on
    (`[series, index]`) or `null`, `moves` the moves of `Macaw.Frame.Reach.move/3` as
    strings (`"next"`, `"previous"`, `"next_series"`, `"previous_series"`, `"first"`,
    `"last"`, `{"at": [x, y]}`, `{"key": item}`), `seq` a counting number. `request/1`
    reads it, each move matched from its string and never made an atom. The answer is
    `payload/1` of `answer/3`: `%{seq, at, point, series, points}`.
  - **`"arm"` and `"disarm"`**: the hook arms the keyboard on focus and disarms it on blur,
    and **the Frame indexes its reach only while armed** (`Macaw.Frame.Reach`), so a page
    of Frames pays nothing for points nobody reads. An armed reach follows each
    realization: the point stood on is found again (`Reach.find/2`), and the render writes
    the following answer (`data-mw-point`, numbered as the last request applied), which
    the hook marks and does not read.
  - A key request on an unarmed Frame is answered from a reach built for it alone and not
    held. A payload the Frame cannot read is answered `%{"error" => "bad_request"}`, a
    value, never a raise.

  `attrs/2` are the keyboard element's attributes in live mode: the one tab stop
  (`tabindex="0"`, `role="group"`, an `aria-label` of `<name>, chart: arrow keys move
  between points`) and the focus marker's look, the theme's `"focused"` style resolved
  over a 2-unit stroke in the theme's text color dashed `4 2` (`data-mw-focused`). The
  keyboard needs a socket: no other mode renders it (spec/11 §1).
  """

  alias Macaw.Frame.{Placements, Reach, Summary, Value}

  @requests ["arm", "disarm", "key"]
  @moves Map.new(Reach.moves(), &{Atom.to_string(&1), &1})

  @typedoc "A keyboard request read: where it stands, the moves since, and its number."
  @type request :: %{from: Reach.at() | nil, moves: [Reach.move()], seq: integer()}

  @typedoc "An answer: the request's number, where it landed, its point, and the counts."
  @type answer :: %{
          seq: integer(),
          at: Reach.at() | nil,
          point: map() | nil,
          series: non_neg_integer(),
          points: non_neg_integer()
        }

  @doc "The requests the Frame's keyboard hook may ask its value, in order."
  @spec requests() :: [String.t(), ...]
  def requests, do: @requests

  @doc """
  A `"key"` request's payload read (§5.6): `{:ok, %{from, moves, seq}}`, `from` `{series,
  index}` or `nil`, each move one of `Macaw.Frame.Reach.move/3`'s, matched from its string
  and never made an atom, `seq` the request's number; `:error` for a payload that is not
  one.
  """
  @spec request(term()) :: {:ok, request()} | :error
  def request(%{"moves" => moves, "seq" => seq} = payload)
      when is_list(moves) and is_integer(seq) do
    with {:ok, from} <- from(Map.get(payload, "from")),
         {:ok, moves} <- moves(moves, []) do
      {:ok, %{from: from, moves: moves, seq: seq}}
    end
  end

  def request(_payload), do: :error

  defp from(nil), do: {:ok, nil}

  defp from([s, i]) when is_integer(s) and s >= 0 and is_integer(i) and i >= 0,
    do: {:ok, {s, i}}

  defp from(_other), do: :error

  defp moves([], acc), do: {:ok, :lists.reverse(acc)}

  defp moves([move | rest], acc) when is_binary(move) do
    case @moves do
      %{^move => known} -> moves(rest, [known | acc])
      _unknown -> :error
    end
  end

  defp moves([%{"at" => [x, y]} | rest], acc) when is_number(x) and is_number(y),
    do: moves(rest, [{:at, {x, y}} | acc])

  defp moves([%{"key" => item} | rest], acc) when is_binary(item),
    do: moves(rest, [{:keyed, item} | acc])

  defp moves(_moves, _acc), do: :error

  @doc """
  The answer to a request numbered `seq` whose moves landed on `at` (§5.6): `%{seq, at,
  point, series, points}`, `point` `Macaw.Frame.Reach.point/2`'s without its row (its
  `series`, `index`, readout `text`, position `x` and `y`, `layer`, `key` and `cell`) or
  `nil`, and how many series and points the Frame has. A `nil` reach answers no point of
  none.
  """
  @spec answer(term(), term(), term()) :: answer()
  def answer(%Reach{} = reach, seq, at) when is_integer(seq) do
    point = Reach.point(reach, at)

    %{
      seq: seq,
      at: point && at,
      point: point && Map.take(point, [:series, :index, :text, :x, :y, :layer, :key, :cell]),
      series: length(Reach.series(reach)),
      points: Reach.count(reach)
    }
  end

  def answer(_reach, seq, _at),
    do: %{seq: if(is_integer(seq), do: seq, else: 0), at: nil, point: nil, series: 0, points: 0}

  @doc """
  An answer as the hook reads it (§5.6): string keys, pairs as lists, so JSON carries it
  as it is.
  """
  @spec payload(term()) :: map()
  def payload(%{seq: seq, at: at, point: point, series: series, points: points}) do
    %{
      "seq" => seq,
      "at" => pair(at),
      "point" => point && point(point),
      "series" => series,
      "points" => points
    }
  end

  def payload(_answer), do: %{"error" => "bad_answer"}

  defp point(point) do
    Map.new(point, fn
      {:cell, cell} -> {"cell", pair(cell)}
      {:key, nil} -> {"key", nil}
      {:key, key} -> {"key", Map.new(key, fn {k, v} -> {Atom.to_string(k), v} end)}
      {k, v} -> {Atom.to_string(k), v}
    end)
  end

  defp pair(nil), do: nil
  defp pair({a, b}), do: [a, b]

  # -- the Frame's request transition (macaw_component spec/02 §7.3) ------------------------

  @doc """
  A request of the Frame's hook answered by its value: `{answer, value}`. `"arm"` indexes
  the reach and holds it, `"disarm"` drops it, `"key"` answers the moves (and, armed,
  holds the point landed on so the next realization follows it). Any other request, or a
  payload the Frame cannot read, is answered `%{"error" => …}` with the value as it was.
  """
  @spec handle(Value.t(), term()) :: {map(), Value.t()}
  def handle(%Value{} = value, {"arm", _payload}) do
    keyboard = value.keyboard || %{reach: reach(value), at: nil, seq: 0}

    {%{
       "armed" => true,
       "series" => length(Reach.series(keyboard.reach)),
       "points" => Reach.count(keyboard.reach)
     }, %{value | keyboard: keyboard}}
  end

  def handle(%Value{} = value, {"disarm", _payload}),
    do: {%{"armed" => false}, %{value | keyboard: nil}}

  def handle(%Value{} = value, {"key", payload}) do
    case request(payload) do
      {:ok, %{from: from, moves: moves, seq: seq}} ->
        {reach, held?} =
          case value.keyboard do
            %{reach: reach} -> {reach, true}
            nil -> {reach(value), false}
          end

        at = Reach.move(reach, from, moves)
        answer = reach |> answer(seq, at) |> payload()

        value =
          if held?, do: %{value | keyboard: %{value.keyboard | at: at, seq: seq}}, else: value

        {answer, value}

      :error ->
        {%{"error" => "bad_request"}, value}
    end
  end

  def handle(%Value{} = value, _request), do: {%{"error" => "unknown_request"}, value}

  defp reach(%Value{} = value), do: Reach.new(value, Placements.new(value))

  @doc false
  # An armed value after a realization: its reach indexed again over the new drawing and
  # the point stood on found in it (§5.4, `Reach.find/2`); an unarmed value as it is.
  @spec follow(Value.t(), Value.t()) :: Value.t()
  def follow(%Value{keyboard: %{reach: old, at: at} = keyboard}, %Value{} = drawn) do
    reach = reach(drawn)
    at = if at, do: Reach.find(reach, Reach.identity(old, at))
    %{drawn | keyboard: %{keyboard | reach: reach, at: at}}
  end

  def follow(_before, drawn), do: drawn

  @doc """
  The keyboard element's attributes in live mode (§5.6): the tab stop, its name, the
  requests' focus marker look and, while armed on a point, the following answer.
  """
  @spec attrs(Value.t(), String.t()) :: [{String.t(), String.t()}]
  def attrs(%Value{} = value, name) when is_binary(name) do
    following =
      case value.keyboard do
        %{reach: reach, at: at, seq: seq} when at != nil ->
          [{"data-mw-point", reach |> answer(seq, at) |> payload() |> JSON.encode!()}]

        _none ->
          []
      end

    [
      {"tabindex", "0"},
      {"role", "group"},
      {"aria-label", "#{name}, chart: arrow keys move between points"},
      {"data-mw-name", name},
      {"data-mw-focused", JSON.encode!(focused(value))}
    ] ++ following
  end

  def attrs(value, _name), do: attrs(value, Summary.new(value).name)

  # The focus marker's look: a 2-unit stroke in the theme's text color, dashed `4 2`, with
  # the theme's `"focused"` style over it where the design or theme gives one, `:literal`.
  defp focused(%Value{compiled: %{theme: theme, design: design}}) do
    base = %{
      "fill" => "none",
      "stroke" => text_color(theme),
      "stroke-width" => "2",
      "stroke-dasharray" => "4 2"
    }

    styles = Map.get(design, :styles) || %{}

    case Macaw.Frame.Style.resolve(
           Macaw.Frame.Style.lookup(styles, "focused", theme),
           theme,
           :literal
         ) do
      {:ok, %{} = style} -> Map.merge(base, overlay(style))
      _none -> base
    end
  end

  defp focused(_value),
    do: %{
      "fill" => "none",
      "stroke" => "currentColor",
      "stroke-width" => "2",
      "stroke-dasharray" => "4 2"
    }

  @overlay [
    :fill,
    :fill_opacity,
    :stroke,
    :stroke_width,
    :stroke_opacity,
    :stroke_dasharray,
    :opacity
  ]

  defp overlay(style) do
    for {key, value} <- style,
        key in @overlay,
        written = written(value),
        written != nil,
        into: %{},
        do: {key |> Atom.to_string() |> String.replace("_", "-"), written}
  end

  defp written(%Macaw.Layers.Color{} = color), do: Macaw.Layers.Color.to_css(color)
  defp written(value) when is_binary(value), do: value
  defp written(value) when is_number(value), do: to_string(value)
  defp written(:none), do: "none"
  defp written(list) when is_list(list), do: Enum.map_join(list, " ", &to_string/1)
  defp written(_other), do: nil

  defp text_color(theme) do
    case Macaw.Layers.Theme.resolve(theme, "text", :literal) do
      {:ok, %Macaw.Layers.Color{} = color} -> Macaw.Layers.Color.to_css(color)
      {:ok, written} when is_binary(written) -> written
      _none -> "currentColor"
    end
  end
end
