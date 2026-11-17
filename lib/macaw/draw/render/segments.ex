defmodule Macaw.Draw.Render.Segments do
  @moduledoc """
  A drawing as keyed segments (spec/10 §6), copied from visualize's
  `Visualize.Render.Segments`: a change sends only what it touched (visualize spec/09
  §1.4, D-203).

  **What a segment is.** A group and the root are their start, their children's segments
  and their end; any other node, and a group that names its identity, is clipped or moves
  (its motion wraps it), is one segment, its text what the target writes for it in the
  style its groups give it. A segment with no text is left out.

  **The texts are the output.** `svg/2`'s texts joined are the SVG renderer's output byte
  for byte; `json/2`'s joined by commas and bracketed are the `:json` canvas commands;
  `binary/2`'s concatenated are the binary stream, its head (the version and paint
  records) first, keyed `"head"`. Each target cuts its own output
  (`Macaw.Draw.Render.SVG`, `Canvas` and `Binary`'s `segment` steps), so a segment is
  never a second serializer.

  **The binary pieces are raw bytes** (macaw_frame#63): a live update carries them as
  binary frames, never as text. Only where the target is markup (a first render, a page
  with no stream) are they written as Base64, by `base64/1` and `to_base64/1` here, the
  one place a stream becomes text.

  **The keys.** A node with an identity (`"data-mw-id"`) is `"id:" <> identity`; a
  group's start and end are its path from the root (each node's index among its parent's
  children, `"r/2/1"`) then `<` or `>`; any other node is its group's path, `~` and a hash
  of the node and its inherited style, so a node keeps its key when one before it comes or
  goes. A repeated key gains `#2`, `#3`.

  **The cache** holds the last drawing's nodes. A node whose key, node and inherited
  style are equal to the last drawing's, compared whole, never by the hash, reuses the
  text written then. It is an economy only: the segments are the same with `%{}`. A cache
  of another target, or of a binary stream of other paints, is not read.

      iex> tree = Macaw.Draw.IR.Element.group([Macaw.Draw.IR.Element.rect(0, 0, 10, 10, %{fill: "red"})])
      iex> {segments, _cache} = Macaw.Draw.Render.Segments.svg(tree, %{})
      iex> Enum.map(segments, &elem(&1, 1))
      ["<g>", ~s(<rect fill="red" height="10" width="10" x="0" y="0"/>), "</g>"]
      iex> Macaw.Draw.Render.Segments.text(segments, :svg) == elem(Macaw.Draw.Render.to_string(tree, :svg, []), 1)
      true
  """

  alias Macaw.Draw.IR.Element
  alias Macaw.Draw.Render.{Binary, Canvas, SVG}
  alias Macaw.Draw.Scale.Check

  @typedoc "A segment's key: an identity's, or a path's."
  @type key :: String.t()

  @typedoc "The segments of a drawing, in drawing order."
  @type t :: [{key(), String.t()}]

  @typedoc "What the last call wrote, by key: opaque."
  @type cache :: map()

  @typedoc "A refusal: faults with their paths."
  @type error :: {:error, [Macaw.Layers.Fault.t()]}

  @doc """
  The node's SVG markup as segments: their texts concatenated are
  `Macaw.Draw.Render.to_string(node, :svg, [])`. A node the renderer refuses is its
  faults.
  """
  @spec svg(Element.t(), cache()) :: {t(), cache()} | error()
  def svg(%Element{} = node, cache) when is_map(cache) do
    with :ok <- checked(node), do: run(node, :svg, &SVG.segment/2, &IO.iodata_to_binary/1, cache)
  end

  def svg(node, cache), do: Check.types([{node, {:struct, Element, :element}}, {cache, :map}])

  @doc """
  The node's `:json` canvas commands as segments, each its nodes' commands as JSON
  objects joined by commas, a segment of no commands left out: joined by commas and put
  in brackets they are `Macaw.Draw.Render.render(node, :canvas, format: :json)`.
  """
  @spec json(Element.t(), cache()) :: {t(), cache()} | error()
  def json(%Element{} = node, cache) when is_map(cache) do
    with :ok <- checked(node), do: run(node, :json, &Canvas.segment/2, &json_items/1, cache)
  end

  def json(node, cache), do: Check.types([{node, {:struct, Element, :element}}, {cache, :map}])

  @doc """
  The node's binary canvas stream as segments, each a piece of the stream as raw bytes,
  the stream's head (its version and paint records) first under `"head"`, a segment of
  no records left out: concatenated they are `Macaw.Draw.Render.Binary.encode(node, [])`'s
  stream. Markup writes them through `base64/1`.
  """
  @spec binary(Element.t(), cache()) :: {t(), cache()} | error()
  def binary(%Element{} = node, cache) when is_map(cache) do
    with :ok <- checked(node) do
      {head, ctx} = Binary.head(node, :f32)
      step = fn child, inherited -> Binary.segment(child, ctx, inherited) end
      cache = if Map.get(cache, :context) == ctx, do: cache, else: %{}
      {segments, next} = run(node, :binary, step, &IO.iodata_to_binary/1, cache)
      head = if head == <<>>, do: [], else: [{"head", head}]
      {head ++ segments, Map.put(next, :context, ctx)}
    end
  end

  def binary(node, cache), do: Check.types([{node, {:struct, Element, :element}}, {cache, :map}])

  @doc """
  The output the segments are of: the SVG markup, the `:json` commands, or the binary
  stream's bytes. A binary segment that is no binary is
  `{:error, [{[i], {:type, :binary}}]}`.
  """
  @spec text(t(), :svg | :json | :binary) :: String.t() | binary() | error()
  def text(segments, :svg) when is_list(segments), do: Enum.map_join(segments, &elem(&1, 1))

  def text(segments, :json) when is_list(segments),
    do: "[" <> Enum.map_join(segments, ",", &elem(&1, 1)) <> "]"

  def text(segments, :binary) when is_list(segments) do
    case bad_piece(segments, 0) do
      nil -> segments |> Enum.map(&elem(&1, 1)) |> IO.iodata_to_binary()
      i -> {:error, [{[i], {:type, :binary}}]}
    end
  end

  def text(segments, target) when is_list(segments),
    do: {:error, [{[1], {:bad_option, :target, target}}]}

  def text(segments, _target), do: Check.types([{segments, :list}])

  @doc """
  Binary segments as markup carries them: each piece as padded standard Base64
  (`to_base64/1`), keys and order kept. The one step that writes a stream's segments as
  text, taken only where the target is markup (spec/10 §6): a live update carries the raw
  pieces. A segment that is no `{key, binary}` is `{:error, [{[i], {:type, :segment}}]}`.

      iex> Macaw.Draw.Render.Segments.base64([{"head", <<0, 4>>}, {"r~a", <<0x30>>}])
      [{"head", "AAQ="}, {"r~a", "MA=="}]
  """
  @spec base64(t()) :: [{key(), String.t()}] | error()
  def base64(segments) when is_list(segments) do
    case bad_piece(segments, 0) do
      nil -> for {key, bytes} <- segments, do: {key, to_base64(bytes)}
      i -> {:error, [{[i], {:type, :segment}}]}
    end
  end

  def base64(segments), do: Check.types([{segments, :list}])

  @doc """
  A stream as padded standard Base64, what markup carries (spec/10 §4.2, §6): the one
  place a stream is written as text, the binary canvas's segments (`base64/1`) and the
  incremental canvas's records alike.

      iex> Macaw.Draw.Render.Segments.to_base64(<<0x30, 0x31>>)
      "MDE="
  """
  @spec to_base64(binary()) :: String.t() | error()
  def to_base64(binary) when is_binary(binary), do: Base.encode64(binary)
  def to_base64(_binary), do: Check.bad(:binary)

  defp bad_piece([], _i), do: nil

  defp bad_piece([{key, bytes} | rest], i) when is_binary(key) and is_binary(bytes),
    do: bad_piece(rest, i + 1)

  defp bad_piece([_other | _rest], i), do: i

  defp checked(node) do
    case SVG.faults(node) do
      [] -> :ok
      faults -> {:error, faults}
    end
  end

  defp json_items(commands) do
    case Canvas.json(commands) do
      {:ok, json} ->
        json = IO.iodata_to_binary(json)
        binary_part(json, 1, byte_size(json) - 2)

      {:error, _faults} ->
        ""
    end
  end

  defp entries(%{output: output, entries: entries}, output), do: entries
  defp entries(_cache, _output), do: %{}

  defp run(node, output, step, encode, cache) do
    state = %{out: [], seen: %{}, cached: entries(cache, output), next: %{}}
    state = walk(node, "", "r", %{}, step, encode, state)
    {Enum.reverse(state.out), %{output: output, entries: state.next}}
  end

  defp walk(
         %Element{type: type, clip: nil, attrs: attrs} = node,
         _parent,
         path,
         inherited,
         step,
         encode,
         state
       )
       when type in [:group, :root] and not is_map_key(attrs, "data-mw-id") do
    case step.(node, inherited) do
      {:node, open, close, children, within} ->
        state = emit(state, path <> "<", encode.(open))

        state =
          children
          |> Enum.with_index()
          |> Enum.reduce(state, fn {child, i}, acc ->
            walk(child, path, path <> "/" <> Integer.to_string(i), within, step, encode, acc)
          end)

        emit(state, path <> ">", encode.(close))

      {:leaf, written} ->
        {key, state} = key(node, path, inherited, state)
        emit(state, key, encode.(written))
    end
  end

  defp walk(node, parent, _path, inherited, step, encode, state) do
    {key, state} = key(node, parent, inherited, state)

    case state.cached do
      %{^key => {^node, ^inherited, text} = entry} ->
        emit(%{state | next: Map.put(state.next, key, entry)}, key, text)

      _other ->
        {:leaf, written} = step.(node, inherited)
        text = encode.(written)
        emit(%{state | next: Map.put(state.next, key, {node, inherited, text})}, key, text)
    end
  end

  defp key(%Element{attrs: %{"data-mw-id" => id}}, _parent, _inherited, state),
    do: unique("id:" <> id, state)

  defp key(node, parent, inherited, state),
    do: unique(parent <> "~" <> Element.hash({node, inherited}), state)

  defp unique(key, %{seen: seen} = state) do
    case seen do
      %{^key => n} -> unique_from(key, n + 1, %{state | seen: Map.put(seen, key, n + 1)})
      _new -> {key, %{state | seen: Map.put(seen, key, 1)}}
    end
  end

  defp unique_from(key, n, %{seen: seen} = state) do
    candidate = key <> "#" <> Integer.to_string(n)

    if Map.has_key?(seen, candidate),
      do: unique_from(key, n + 1, state),
      else: {candidate, %{state | seen: Map.put(seen, candidate, 1)}}
  end

  defp emit(state, _key, ""), do: state
  defp emit(state, key, text), do: %{state | out: [{key, text} | state.out]}
end
