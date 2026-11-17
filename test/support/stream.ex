defmodule Macaw.Frame.Test.Stream do
  @moduledoc """
  A model of macaw_live's binary stream as it carries a Frame's segments (macaw_live
  spec/05 §9.1–§9.3, spec/10 §6), so the Frame's half of the seam is tested without the
  runtime: the cell's stream element, rendered after the component's render, and the
  binary frames a live update sends.

  - **The stream element** is `<div data-mw-stream="<instance>" data-mw-token="<token>"
    hidden>` holding one `<i data-k="<key>" data-t="<token>">` per segment, in drawing
    order, with `data-c`, the segment's Base64, only where markup carries its bytes.
  - **The first drawing** carries every segment in markup (`first/2`).
  - **A later drawing with the channel joined** (`carry/3`) keeps the entry of a segment
    whose key and token the drawing before had, and carries every other by a frame, its
    entry only its key and token. Without the channel (`joined: false`) a changed segment
    is carried in markup.
  - **A frame** is `<<ilen::8, instance, tlen::8, token, klen::8, key, seq::32,
    length::32, bytes>>` (spec/05 §9.2), its bytes the segment's, unchanged.
  """

  alias Macaw.Draw.Render.Segments

  @typedoc "A value's drawing as `segments/1` answers it."
  @type drawing :: {String.t(), [{String.t(), String.t(), iodata()}]}

  @typedoc "The entries the stream element holds: `{key, token, base64 | nil}`."
  @type entries :: [{String.t(), String.t(), String.t() | nil}]

  @doc "The first drawing's entries, every segment in Base64 (`Segments.base64/1`)."
  @spec first(drawing()) :: entries()
  def first({_token, segments}) do
    raw = for {key, _token, bytes} <- segments, do: {key, IO.iodata_to_binary(bytes)}
    tokens = for {_key, token, _bytes} <- segments, do: token

    for {{key, c}, token} <- Enum.zip(Segments.base64(raw), tokens), do: {key, token, c}
  end

  @doc """
  A later drawing carried after `held` (the entries the page holds): `{entries, frames}`,
  each frame `{key, token, bytes}` in drawing order. `joined: false` carries a changed
  segment in markup instead.
  """
  @spec carry(entries(), drawing(), keyword()) ::
          {entries(), [{String.t(), String.t(), binary()}]}
  def carry(held, {_token, segments}, opts \\ []) do
    joined? = Keyword.get(opts, :joined, true)
    before = Map.new(held, fn {key, token, c} -> {{key, token}, c} end)

    {entries, frames} =
      Enum.map_reduce(segments, [], fn {key, token, bytes}, frames ->
        case before do
          %{{^key, ^token} => c} ->
            {{key, token, c}, frames}

          _changed when joined? ->
            {{key, token, nil}, [{key, token, IO.iodata_to_binary(bytes)} | frames]}

          _changed ->
            {{key, token, Segments.to_base64(IO.iodata_to_binary(bytes))}, frames}
        end
      end)

    {entries, Enum.reverse(frames)}
  end

  @doc "The stream element of `instance` holding `entries` under the drawing's `token`."
  @spec element(String.t(), String.t(), entries()) :: String.t()
  def element(instance, token, entries) do
    inner =
      for {key, t, c} <- entries do
        data = if c, do: [{"data-c", c}], else: []
        {:safe, attrs} = Phoenix.HTML.attributes_escape([{"data-k", key}, {"data-t", t}] ++ data)
        ["<i", attrs, "></i>"]
      end

    {:safe, attrs} =
      Phoenix.HTML.attributes_escape([{"data-mw-stream", instance}, {"data-mw-token", token}])

    IO.iodata_to_binary(["<div", attrs, " hidden>", inner, "</div>"])
  end

  @doc "The frames of `frames` for `instance`, numbered from `seq` (spec/05 §9.2)."
  @spec frames(String.t(), [{String.t(), String.t(), binary()}], pos_integer()) :: [binary()]
  def frames(instance, frames, seq \\ 1) do
    for {{key, token, bytes}, n} <- Enum.with_index(frames, seq) do
      <<byte_size(instance)::8, instance::binary, byte_size(token)::8, token::binary,
        byte_size(key)::8, key::binary, n::32, byte_size(bytes)::32, bytes::binary>>
    end
  end

  @doc """
  The bytes of each canvas prefix in `entries`, decoded from their Base64 and
  concatenated in order, what the runtime hands a hook from markup: `%{prefix => bytes}`.
  """
  @spec from_markup(entries()) :: %{String.t() => binary()}
  def from_markup(entries) do
    for {key, _token, c} <- entries, reduce: %{} do
      acc -> Map.update(acc, prefix(key), Base.decode64!(c), &(&1 <> Base.decode64!(c)))
    end
  end

  @doc "The bytes of each canvas prefix of a drawing, raw, as a live stream hands them over."
  @spec from_frames(drawing()) :: %{String.t() => binary()}
  def from_frames({_token, segments}) do
    for {key, _token, bytes} <- segments, reduce: %{} do
      acc ->
        bytes = IO.iodata_to_binary(bytes)
        Map.update(acc, prefix(key), bytes, &(&1 <> bytes))
    end
  end

  defp prefix(key), do: key |> String.split("/", parts: 2) |> hd() |> Kernel.<>("/")
end
