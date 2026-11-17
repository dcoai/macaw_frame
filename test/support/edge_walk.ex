defmodule Macaw.Frame.Test.EdgeWalk do
  @moduledoc """
  A model of `FrameKeyboard`'s move along a diagram's edges (spec/11 §5.7): the hook's
  `diagramStep`, `chooseEdge` and `turn` in `priv/static/macaw_frame/keyboard.js`, executed
  here over the walk the Frame writes as `data-mw-graph`, decoded from its JSON as the hook
  parses it. The JS run of the hooks is macaw#355's; this is its model, as
  `Macaw.Frame.Test.CanvasReplay` is the canvas hooks'.

  A state is `%{stop: index | nil, via: {edge, :out | :in} | nil}`. A key is its
  `KeyboardEvent.key` spelling, `{key, :shift}` for one pressed with Shift, or `:focus`.
  """

  @arrows %{"ArrowRight" => 0, "ArrowDown" => 90, "ArrowLeft" => 180, "ArrowUp" => -90}
  @order %{"PageDown" => :next, "PageUp" => :previous, "Home" => :first, "End" => :last}

  @doc "The walk a rendered Frame writes: its `data-mw-graph` decoded, `nil` for none."
  @spec graph(String.t()) :: map() | nil
  def graph(html) do
    case Regex.run(~r/data-mw-graph="([^"]*)"/, html) do
      [_, escaped] -> escaped |> unescape() |> JSON.decode!()
      nil -> nil
    end
  end

  defp unescape(text) do
    text
    |> String.replace("&quot;", "\"")
    |> String.replace("&#39;", "'")
    |> String.replace("&lt;", "<")
    |> String.replace("&gt;", ">")
    |> String.replace("&amp;", "&")
  end

  @doc "The initial state: no stop."
  @spec start() :: map()
  def start, do: %{stop: nil, via: nil}

  @doc "Each key pressed in turn from no stop: what each announces (`nil` for nothing)."
  @spec run(map(), [term()]) :: [String.t() | nil]
  def run(graph, keys) do
    {said, _state} =
      Enum.map_reduce(keys, start(), fn key, state ->
        {state, said} = press(graph, state, key)
        {said, state}
      end)

    said
  end

  @doc "One key at a state: `{state, said}`, as `diagramStep` answers it."
  @spec press(map(), map(), term()) :: {map(), String.t() | nil}
  def press(graph, state, :focus), do: {state, graph["intro"]}
  def press(graph, state, {key, :shift}), do: step(graph, state, key, true)
  def press(graph, state, key), do: step(graph, state, key, false)

  defp step(%{"stops" => []}, state, _key, _shift), do: {state, nil}

  defp step(%{"stops" => stops} = graph, state, key, shift) do
    n = length(stops)
    stop = fn i -> Enum.at(stops, i) end
    readout = fn i -> "#{Enum.at(stop.(i), 4)}, #{i + 1} of #{n}" end

    cond do
      Map.has_key?(@order, key) ->
        i =
          case {Map.fetch!(@order, key), state.stop} do
            {:first, _at} -> 0
            {:last, _at} -> n - 1
            {_move, nil} -> 0
            {:next, at} -> min(at + 1, n - 1)
            {:previous, at} -> max(at - 1, 0)
          end

        {%{stop: i, via: nil}, readout.(i)}

      not Map.has_key?(@arrows, key) ->
        {state, nil}

      state.stop == nil ->
        {%{stop: 0, via: nil}, readout.(0)}

      true ->
        way = if shift, do: :in, else: :out
        [_item, _x, _y, _name, text, out, inn] = stop.(state.stop)
        edges = if way == :out, do: out, else: inn

        if edges == [] do
          {state, "#{text}: #{graph[Atom.to_string(way)]}"}
        else
          again =
            case {way, state.via} do
              {:out, {edge, :in}} -> edge
              _other -> nil
            end

          [target, _direction, label, edge] = choose(edges, Map.fetch!(@arrows, key), again)
          label = if label in [nil, ""], do: "", else: "#{label}, "
          said = "#{label}#{if way == :out, do: "to", else: "from"} #{Enum.at(stop.(target), 3)}"
          {%{stop: target, via: {edge, way}}, said}
        end
    end
  end

  @doc "The edge an arrow at `angle` takes of `edges`, as `chooseEdge` answers it."
  @spec choose([list()], number(), non_neg_integer() | nil) :: list()
  def choose(edges, angle, again) do
    within =
      edges
      |> Enum.with_index()
      |> Enum.flat_map(fn
        {[_t, nil, _l, _e], _i} -> []
        {[_t, d, _l, _e] = e, i} -> [{e, i, turn(d, angle)}]
      end)
      |> Enum.filter(fn {_e, _i, d} -> d < 90 end)
      |> Enum.sort_by(fn {_e, i, d} -> {d, i} end)
      |> Enum.map(&elem(&1, 0))

    candidates = if within == [], do: edges, else: within
    k = if again == nil, do: nil, else: Enum.find_index(candidates, &(Enum.at(&1, 3) == again))
    Enum.at(candidates, if(k == nil, do: 0, else: rem(k + 1, length(candidates))))
  end

  @doc "How far a bearing turns from a direction, 0 to 180 to a tenth, as `turn` answers it."
  @spec turn(number(), number()) :: float()
  def turn(bearing, angle) do
    turned = abs(js_mod(js_mod(bearing - angle, 360) + 540, 360) - 180)
    round(turned * 10) / 10
  end

  # JavaScript's `%`: the remainder with the dividend's sign.
  defp js_mod(a, b), do: :math.fmod(a * 1.0, b * 1.0)
end
