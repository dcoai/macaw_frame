defmodule Macaw.Frame.Test.PNG do
  @moduledoc """
  Decodes the PNGs the raster target writes, 8-bit RGBA and not interlaced, to their
  pixels (spec/14 §3), copied from visualize's `Visualize.PNGPixels`: the `IDAT` data
  inflated and each scanline's filter undone (PNG §9). Test support only.

  **Decode once** (visualize #732): `pixel/3` takes the decoded `{width, height, pixels}`,
  never the PNG, so a test that samples many pixels decodes once.
  """

  @signature <<137, 80, 78, 71, 13, 10, 26, 10>>

  @typedoc "A decoded image: its width, its height and its pixels, four bytes each, rows top to bottom."
  @type image :: {pos_integer(), pos_integer(), binary()}

  @doc "The width and height in a PNG's `IHDR` chunk, which follows the signature."
  @spec size(binary()) :: {pos_integer(), pos_integer()} | {:error, :not_a_png}
  def size(<<@signature, _len::32, "IHDR", w::32, h::32, _::binary>>), do: {w, h}
  def size(_png), do: {:error, :not_a_png}

  @doc "`{width, height, pixels}` of an 8-bit RGBA PNG; `{:error, reason}` for any other."
  @spec decode(binary()) :: image() | {:error, atom()}
  def decode(<<@signature, _len::32, "IHDR", w::32, h::32, 8, 6, 0, 0, 0, _::binary>> = png) do
    <<@signature, rest::binary>> = png
    data = :zlib.uncompress(for {"IDAT", chunk} <- chunks(rest), into: "", do: chunk)
    stride = w * 4
    rows = unfilter_rows(data, stride, :binary.copy(<<0>>, stride), [])
    {w, h, IO.iodata_to_binary(rows)}
  end

  def decode(<<@signature, _::binary>>), do: {:error, :not_rgba8}
  def decode(_png), do: {:error, :not_a_png}

  @doc "One `{r, g, b, a}` pixel of a decoded image; `{:error, :off_image}` off it."
  @spec pixel(image(), non_neg_integer(), non_neg_integer()) ::
          {byte(), byte(), byte(), byte()} | {:error, :off_image}
  def pixel({w, h, pixels}, x, y)
      when is_binary(pixels) and is_integer(x) and is_integer(y) and x >= 0 and y >= 0 and
             x < w and y < h do
    <<r, g, b, a>> = binary_part(pixels, (y * w + x) * 4, 4)
    {r, g, b, a}
  end

  def pixel({_w, _h, pixels}, _x, _y) when is_binary(pixels), do: {:error, :off_image}

  @doc "The count of pixels of two equal-sized images with a channel further apart than `tolerance`."
  @spec differing(binary(), binary(), non_neg_integer()) :: non_neg_integer()
  def differing(a, b, tolerance) when byte_size(a) == byte_size(b),
    do: differing(a, b, tolerance, 0)

  defp differing(<<>>, <<>>, _tolerance, count), do: count

  defp differing(<<r1, g1, b1, a1, ra::binary>>, <<r2, g2, b2, a2, rb::binary>>, t, count) do
    far = abs(r1 - r2) > t or abs(g1 - g2) > t or abs(b1 - b2) > t or abs(a1 - a2) > t
    differing(ra, rb, t, if(far, do: count + 1, else: count))
  end

  @doc """
  The share of `image`'s inked pixels with no inked pixel of `other` within one pixel; a
  pixel is inked when a channel is more than 16 from `background`.
  """
  @spec ink_beyond(image(), image(), {byte(), byte(), byte(), byte()}) :: float()
  def ink_beyond({w, h, _} = image, {w, h, _} = other, background) do
    inked = ink(image, background)
    near = ink(other, background)
    beyond = Enum.count(inked, &(not near?(&1, near)))
    if MapSet.size(inked) == 0, do: 0.0, else: beyond / MapSet.size(inked)
  end

  @doc "The inked pixels of an image against a background, as `{x, y}`."
  @spec ink(image(), {byte(), byte(), byte(), byte()}) :: MapSet.t()
  def ink({w, _h, pixels}, {br, bg, bb, ba}) do
    for <<r, g, b, a <- pixels>>, reduce: {0, MapSet.new()} do
      {i, set} ->
        far = abs(r - br) > 16 or abs(g - bg) > 16 or abs(b - bb) > 16 or abs(a - ba) > 16
        {i + 1, if(far, do: MapSet.put(set, {rem(i, w), div(i, w)}), else: set)}
    end
    |> elem(1)
  end

  defp near?({x, y}, set) do
    Enum.any?(-1..1, fn dx -> Enum.any?(-1..1, &MapSet.member?(set, {x + dx, y + &1})) end)
  end

  defp chunks(<<>>), do: []

  defp chunks(<<len::32, type::binary-4, data::binary-size(len), _crc::32, rest::binary>>),
    do: [{type, data} | chunks(rest)]

  defp unfilter_rows(<<>>, _stride, _prior, rows), do: Enum.reverse(rows)

  defp unfilter_rows(data, stride, prior, rows) do
    <<filter, line::binary-size(^stride), rest::binary>> = data
    row = unfilter(filter, line, prior, 0, <<>>)
    unfilter_rows(rest, stride, row, [row | rows])
  end

  # `out` is the row decoded so far; `a` its byte four back, `b` the row above's byte and
  # `c` the row above's byte four back.
  defp unfilter(_filter, <<>>, _prior, _i, out), do: out

  defp unfilter(filter, <<byte, rest::binary>>, prior, i, out) do
    a = if i >= 4, do: :binary.at(out, i - 4), else: 0
    b = :binary.at(prior, i)
    c = if i >= 4, do: :binary.at(prior, i - 4), else: 0
    value = rem(byte + predict(filter, a, b, c), 256)
    unfilter(filter, rest, prior, i + 1, <<out::binary, value>>)
  end

  defp predict(0, _a, _b, _c), do: 0
  defp predict(1, a, _b, _c), do: a
  defp predict(2, _a, b, _c), do: b
  defp predict(3, a, b, _c), do: div(a + b, 2)

  defp predict(4, a, b, c) do
    p = a + b - c
    {pa, pb, pc} = {abs(p - a), abs(p - b), abs(p - c)}

    cond do
      pa <= pb and pa <= pc -> a
      pb <= pc -> b
      true -> c
    end
  end
end
