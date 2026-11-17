defmodule Macaw.Frame.Test.TextForms do
  @moduledoc """
  A test text form (spec/02 §11.3), `kv`, until the second cut's diagram forms register
  real ones (proposal #14): a line a statement, its words separated by spaces.

      kv
      slot s t v
      frame main cartesian
      layer line s x=t y=v

  `slot NAME FIELD…` declares a slot, `frame NAME MODEL` a frame and `layer KIND SLOT
  CHANNEL=FIELD…` a layer. Any other first word is the syntax fault `{:statement, word}`
  at its line and column; a channel without `=` is `{:channel, word}`. Every name stays a
  string, so reading a text makes no atom. The source map gives each written path its
  line, column (in grapheme clusters) and length.
  """

  @behaviour Macaw.Frame.TextForm

  @impl true
  def name, do: "kv"

  @impl true
  def vocabulary, do: %{keywords: ~w(slot frame layer)}

  @impl true
  def parse(text, _opts) when is_binary(text) do
    [_header | lines] = String.split(text, "\n")

    {fragment, map, faults} =
      lines
      |> Enum.with_index(2)
      |> Enum.reduce({%{}, %{}, []}, fn {line, n}, acc -> statement(words(line), n, acc) end)

    case faults do
      [] -> {:ok, fragment, map}
      faults -> {:error, Enum.reverse(faults)}
    end
  end

  # Each word with the column it starts at, counted in grapheme clusters from 1.
  defp words(line) do
    {words, _column} =
      line
      |> String.graphemes()
      |> Enum.chunk_by(&(&1 == " "))
      |> Enum.reduce({[], 1}, fn chunk, {words, column} ->
        next = column + length(chunk)
        if hd(chunk) == " ", do: {words, next}, else: {[{Enum.join(chunk), column} | words], next}
      end)

    Enum.reverse(words)
  end

  defp statement([], _n, acc), do: acc

  defp statement([{"slot", _} | [{name, c} | fields]], n, {fragment, map, faults}) do
    slot = %{fields: Enum.map(fields, &elem(&1, 0))}
    fragment = Map.update(fragment, :slots, %{name => slot}, &Map.put(&1, name, slot))
    {fragment, Map.put(map, [:slots, name], {n, c, String.length(name)}), faults}
  end

  defp statement([{"frame", _}, {name, c}, {model, mc}], n, {fragment, map, faults}) do
    frame = %{kind: model}
    fragment = Map.update(fragment, :frames, %{name => frame}, &Map.put(&1, name, frame))

    map =
      map
      |> Map.put([:frames, name], {n, c, String.length(name)})
      |> Map.put([:frames, name, :kind], {n, mc, String.length(model)})

    {fragment, map, faults}
  end

  defp statement([{"layer", _}, {kind, kc}, {slot, sc} | channels], n, {fragment, map, faults}) do
    i = length(Map.get(fragment, :layers, []))

    {pairs, faults} =
      Enum.reduce(channels, {[], faults}, fn {word, c}, {pairs, faults} ->
        case String.split(word, "=", parts: 2) do
          [channel, field] when channel != "" and field != "" ->
            {[{channel, field, c} | pairs], faults}

          _other ->
            {pairs, [{[:text, n, c], {:channel, word}} | faults]}
        end
      end)

    layer = %{
      kind: kind,
      data: slot,
      channels: Map.new(pairs, fn {channel, field, _c} -> {channel, field} end)
    }

    map =
      Enum.reduce(
        pairs,
        map
        |> Map.put([:layers, i], {n, kc, String.length(kind)})
        |> Map.put([:layers, i, :kind], {n, kc, String.length(kind)})
        |> Map.put([:layers, i, :data], {n, sc, String.length(slot)}),
        fn {channel, field, c}, map ->
          Map.put(
            map,
            [:layers, i, :channels, channel],
            {n, c, String.length(channel <> field) + 1}
          )
        end
      )

    {Map.update(fragment, :layers, [layer], &(&1 ++ [layer])), map, faults}
  end

  defp statement([{word, c} | _rest], n, {fragment, map, faults}),
    do: {fragment, map, [{[:text, n, c], {:statement, word}} | faults]}
end
