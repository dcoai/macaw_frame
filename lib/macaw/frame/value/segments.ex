defmodule Macaw.Frame.Value.Segments do
  @moduledoc false
  # The drawing's binary segments as the value hands them to the runtime (spec/10 §6,
  # macaw_live spec/05 §9.1, macaw_frame#63): every binary canvas's keyed pieces and every
  # incremental canvas's chain of records, raw, each `{key, token, bytes}`.
  #
  # **The keys** are the canvas's prefix, `"c<i>/"` (`i` its place among the drawing's
  # canvases, which its element names in `data-mw-segments`), then the segment's own key:
  # a binary piece's (`Macaw.Draw.Render.Segments`), an incremental record's sequence. A
  # key over 255 bytes, which an identity can make, is its prefix, `#` and the SHA-256 of
  # the whole key in hex, so every key is a name of 1 to 255 bytes and unique.
  #
  # **The tokens.** A segment's token is the drawing token of the drawing it last changed
  # in: one whose key and bytes the held drawing's canvas of the same plot and target
  # carried keeps that segment's token, so the runtime sends nothing for it; any other
  # takes this drawing's token. A key's bytes under one token are therefore always the
  # same bytes.

  @binary [:binary, :incremental]
  @max 255

  @doc false
  # The drawing's canvases with `segments` set, each binary canvas's `{key, token,
  # bytes}` in drawing order, tokens kept from `held` (the drawing before) where the
  # bytes are the same; a commands canvas has none.
  @spec tokened(map(), map() | nil, String.t() | nil) :: map()
  def tokened(%{canvases: canvases} = drawing, held, token) when is_list(canvases) do
    before =
      for %{frame: f, target: t, segments: [_ | _] = s} <- canvases_of(held),
          into: %{},
          do: {{f, t}, Map.new(s, fn {key, token, bytes} -> {key, {bytes, token}} end)}

    canvases =
      canvases
      |> Enum.with_index()
      |> Enum.map(fn {canvas, i} -> tokened(canvas, i, before, token) end)

    %{drawing | canvases: canvases}
  end

  def tokened(drawing, _held, _token), do: drawing

  defp tokened(%{target: target, stream: stream} = canvas, i, before, token)
       when target in @binary do
    prefix = prefix(i)
    kept = Map.get(before, {canvas.frame, target}, %{})

    segments =
      for {key, bytes} <- stream do
        key = key(prefix, key)

        case kept do
          %{^key => {^bytes, held}} -> {key, held, bytes}
          _changed -> {key, token, bytes}
        end
      end

    Map.merge(canvas, %{segments: segments, prefix: prefix})
  end

  defp tokened(canvas, _i, _before, _token), do: Map.merge(canvas, %{segments: [], prefix: nil})

  defp canvases_of(%{canvases: canvases}) when is_list(canvases), do: canvases
  defp canvases_of(_held), do: []

  @doc false
  # A canvas's prefix, `"c<i>/"`.
  @spec prefix(non_neg_integer()) :: String.t()
  def prefix(i), do: "c" <> Integer.to_string(i) <> "/"

  defp key(prefix, key) do
    whole = prefix <> key

    if byte_size(whole) <= @max,
      do: whole,
      else: prefix <> "#" <> Base.encode16(:crypto.hash(:sha256, whole), case: :lower)
  end

  @doc false
  # The value's drawing for the runtime: `{token, [{key, token, bytes}]}`, every binary
  # canvas's segments in canvas order. A value with no drawing yet answers the token
  # `"none"` and no segment, a drawing of nothing.
  @spec of(map()) :: {String.t(), [{String.t(), String.t(), binary()}]}
  def of(%{drawing: %{canvases: canvases}, token: token}) when is_binary(token) do
    {token, Enum.flat_map(canvases, &Map.get(&1, :segments, []))}
  end

  def of(_value), do: {"none", []}
end
