defmodule Macaw.Draw.Render.Incremental do
  @moduledoc """
  The incremental canvas (spec/10 §4.9), copied from visualize's
  `Visualize.Backend.CanvasIncremental` and the stale-column scroll of `Visualize.Incremental`
  (visualize spec/09 §5, §7, D-38, D-106, D-324): a scrolling plot sends what scrolled in,
  not the whole plot.

  - **`scroll_mode/2`**, in precedence: `:none` for `{0, 0}`; `:full_redraw` when `|dx| ≥
    0.5·width` or `|dy| ≥ 0.5·height`; `:scroll_x` when `dy = 0`; `:scroll_y` when `dx = 0`;
    else `:scroll_xy`.
  - **`exposed_regions/2`**: `[]` for no offset; one strip for a horizontal or vertical
    scroll; two strips forming an L for a diagonal one, the corner counted once; never
    more than two; strips without area removed.
  - **`filter_to_regions/2`** answers the rows whose pixel position (two packed columns,
    already scaled) lies inside a region, bounds inclusive, by index, never row by row.
  - **The record** `0x60` (`encode_incremental/4`): `mode:u8 dx:f32 dy:f32 vx vy vw vh:f32
    region_count:u8`, then per region `x y w h:f32 data_length:u32 data`, each region's
    data a whole binary stream (§4.2). `mode` is classified against the `viewport:` (the
    whole canvas by default). A zero offset is `{:error, :zero_offset}`, more than three
    regions `{:error, {:regions, n}}`, and an offset `scroll_mode/2` classifies
    `:full_redraw` `{:error, :full_redraw}`, a full redraw being `encode_full_redraw/2`'s.
  - **The full redraw** (`encode_full_redraw/2`) is the same 27-byte header, mode `0x00`,
    a zero offset, the viewport and region count `0`, then the whole stream.
  - **The clearing record** `0x61` (`clear: true`): `0x60`'s layout, mode `0x00` in place
    for a zero offset, an offset `scroll_mode/2` classifies `:full_redraw` `{:error,
    :full_redraw}`; the reader clears each region before it replays it.
  - **`stale_regions/3`**: a scroll whose copied pixels are right only left of a column.
  """

  alias Macaw.Draw.IR.Element
  alias Macaw.Draw.Render.Binary
  alias Macaw.Draw.Scale.Check

  @typedoc "A rectangle `{x, y, w, h}` of the canvas."
  @type region :: {number(), number(), number(), number()}

  @typedoc "A scroll's mode."
  @type mode :: :scroll_x | :scroll_y | :scroll_xy

  @max_regions 3
  @modes %{scroll_x: 0x01, scroll_y: 0x02, scroll_xy: 0x03}

  @doc """
  The mode of a scroll by `{dx, dy}` over a viewport `{width, height}`.

      iex> Macaw.Draw.Render.Incremental.scroll_mode({20, 0}, {800, 600})
      :scroll_x
      iex> Macaw.Draw.Render.Incremental.scroll_mode({400, 0}, {800, 600})
      :full_redraw
  """
  @spec scroll_mode({number(), number()}, {number(), number()}) ::
          :none | mode() | :full_redraw | {:error, [Macaw.Layers.Fault.t()]}
  def scroll_mode({dx, dy}, {width, height})
      when is_number(dx) and is_number(dy) and is_number(width) and is_number(height) do
    cond do
      dx == 0 and dy == 0 -> :none
      abs(dx) >= 0.5 * width or abs(dy) >= 0.5 * height -> :full_redraw
      dy == 0 -> :scroll_x
      dx == 0 -> :scroll_y
      true -> :scroll_xy
    end
  end

  def scroll_mode(offset, size), do: pairs(offset, size)

  @doc """
  The regions a scroll by `{dx, dy}` exposes on a canvas `{width, height}`.

      iex> Macaw.Draw.Render.Incremental.exposed_regions({20, 0}, {800, 600})
      [{780.0, 0.0, 20.0, 600.0}]
      iex> Macaw.Draw.Render.Incremental.exposed_regions({20, 30}, {800, 600})
      [{780.0, 0.0, 20.0, 600.0}, {0.0, 570.0, 780.0, 30.0}]
  """
  @spec exposed_regions({number(), number()}, {number(), number()}) ::
          [{float(), float(), float(), float()}] | {:error, [Macaw.Layers.Fault.t()]}
  def exposed_regions({dx, dy}, {width, height})
      when is_number(dx) and is_number(dy) and is_number(width) and is_number(height) do
    {dx, dy, w, h} = {dx * 1.0, dy * 1.0, width * 1.0, height * 1.0}

    cond do
      dx == 0 and dy == 0 -> []
      dy == 0 -> [horizontal(dx, w, h)]
      dx == 0 -> [vertical(dy, w, h)]
      true -> [horizontal(dx, w, h), corner(dx, dy, w, h)]
    end
    |> Enum.reject(fn {_x, _y, rw, rh} -> rw <= 0 or rh <= 0 end)
  end

  def exposed_regions(offset, size), do: pairs(offset, size)

  defp horizontal(dx, w, h) when dx > 0, do: {w - dx, 0.0, min(dx, w), h}
  defp horizontal(dx, w, h), do: {0.0, 0.0, min(-dx, w), h}

  defp vertical(dy, w, h) when dy > 0, do: {0.0, h - dy, w, min(dy, h)}
  defp vertical(dy, w, h), do: {0.0, 0.0, w, min(-dy, h)}

  defp corner(dx, dy, w, h) do
    {x, width} = if dx > 0, do: {0.0, w - dx}, else: {-dx, w + dx}
    y = if dy > 0, do: h - dy, else: 0.0
    {x, y, width, min(abs(dy), h)}
  end

  defp pairs(a, b) do
    pair? = &match?({x, y} when is_number(x) and is_number(y), &1)

    case {pair?.(a), pair?.(b)} do
      {false, _} -> {:error, [{[], {:type, :offset}}]}
      _other -> {:error, [{[1], {:type, :size}}]}
    end
  end

  @doc """
  The rows whose pixel position lies inside one of `regions`, bounds inclusive: the
  indexes, ascending, of the rows of two packed columns `{xs, ys}` (lists, or binaries of
  little-endian f64s, positions already scaled) that do. A position that is not two
  numbers is left out. `Macaw.Draw` reads columns, never a table (spec/06 §1.1), so the
  Frame keeps these rows of its table (`Macaw.Frame.Render.Strip.filter_to_regions/3`).

      iex> Macaw.Draw.Render.Incremental.filter_to_regions({[10, 790, 795], [20, 300, 700]}, [{780.0, 0.0, 20.0, 600.0}])
      [1]
  """
  @spec filter_to_regions({[term()] | binary(), [term()] | binary()}, [region()]) ::
          [non_neg_integer()] | {:error, [Macaw.Layers.Fault.t()]}
  def filter_to_regions({xs, ys}, regions)
      when (is_list(xs) or is_binary(xs)) and (is_list(ys) or is_binary(ys)) and is_list(regions) do
    if Enum.all?(regions, &region?/1) do
      for {{px, py}, i} <- Enum.with_index(Enum.zip(values(xs), values(ys))),
          is_number(px) and is_number(py),
          Enum.any?(regions, fn {rx, ry, rw, rh} ->
            px >= rx and px <= rx + rw and py >= ry and py <= ry + rh
          end),
          do: i
    else
      {:error, [{[1], {:type, :regions}}]}
    end
  end

  def filter_to_regions({xs, ys}, _regions)
      when (is_list(xs) or is_binary(xs)) and (is_list(ys) or is_binary(ys)),
      do: {:error, [{[1], {:type, :list}}]}

  def filter_to_regions(_columns, _regions), do: {:error, [{[], {:type, :columns}}]}

  defp values(list) when is_list(list), do: list
  defp values(bin) when is_binary(bin), do: for(<<v::binary-size(8) <- bin>>, do: f64(v))

  defp f64(<<v::little-float-64>>), do: v
  defp f64(_not_a_number), do: nil

  defp region?({x, y, w, h}), do: Enum.all?([x, y, w, h], &is_number/1)
  defp region?(_other), do: false

  @doc """
  The incremental record of a scroll by `{dx, dy}` on a canvas `{width, height}`, each
  `{region, node}` of `regions` the region's bounds and the scene drawn there:
  `viewport:` the rectangle that scrolls (the whole canvas by default), `clear: true` the
  clearing record `0x61`, `precision:` the streams'.
  """
  @spec encode_incremental(
          {number(), number()},
          {number(), number()},
          [{region(), Element.t()}],
          keyword()
        ) ::
          {:ok, binary()}
          | {:error,
             :zero_offset | :full_redraw | {:regions, pos_integer()} | [Macaw.Layers.Fault.t()]}
  def encode_incremental(offset, size, regions, opts \\ [])

  def encode_incremental({dx, dy}, {width, height}, regions, opts)
      when is_number(dx) and is_number(dy) and is_number(width) and is_number(height) and
             is_list(regions) and is_list(opts) do
    {vx, vy, vw, vh} = viewport = Keyword.get(opts, :viewport, {0, 0, width, height})
    clear? = Keyword.get(opts, :clear, false)

    with :ok <- viewport?(viewport),
         :ok <- count(regions),
         {:ok, opcode, mode} <- header(clear?, scroll_mode({dx, dy}, {vw, vh})),
         {:ok, data} <- regions(regions, Keyword.take(opts, [:precision])) do
      {:ok,
       IO.iodata_to_binary([
         <<opcode, mode>>,
         Binary.f32s([dx, dy, vx, vy, vw, vh]),
         <<length(regions)>>,
         data
       ])}
    end
  end

  def encode_incremental(offset, size, regions, opts) do
    pair? = &match?({a, b} when is_number(a) and is_number(b), &1)

    faults =
      for {ok?, at, type} <- [
            {pair?.(offset), [], :offset},
            {pair?.(size), [1], :size},
            {is_list(regions), [2], :list},
            {is_list(opts), [3], :list}
          ],
          not ok?,
          do: {at, {:type, type}}

    {:error, faults}
  end

  defp viewport?(viewport),
    do:
      if(region?(viewport), do: :ok, else: {:error, [{[3], {:bad_option, :viewport, viewport}}]})

  defp count(regions) when length(regions) > @max_regions,
    do: {:error, {:regions, length(regions)}}

  defp count(_regions), do: :ok

  defp header(false, :none), do: {:error, :zero_offset}
  defp header(false, :full_redraw), do: {:error, :full_redraw}
  defp header(false, mode), do: {:ok, Binary.op(:incremental), Map.fetch!(@modes, mode)}
  defp header(true, :full_redraw), do: {:error, :full_redraw}
  defp header(true, :none), do: {:ok, Binary.op(:clearing), 0x00}
  defp header(true, mode), do: {:ok, Binary.op(:clearing), Map.fetch!(@modes, mode)}

  defp regions(regions, opts) do
    Enum.reduce_while(Enum.with_index(regions), {:ok, []}, fn
      {{{x, y, w, h} = region, %Element{} = node}, _i}, {:ok, acc} ->
        if region?(region) do
          case Binary.encode(node, opts) do
            {:ok, stream} ->
              piece = [Binary.f32s([x, y, w, h]), <<byte_size(stream)::little-32>>, stream]
              {:cont, {:ok, [acc, piece]}}

            {:error, faults} ->
              {:halt, {:error, faults}}
          end
        else
          {:halt, {:error, [{[2], {:type, :region}}]}}
        end

      {_other, i}, _acc ->
        {:halt, {:error, [{[2, i], {:type, :region}}]}}
    end)
  end

  @doc """
  The full redraw of `node` on a canvas `{width, height}`: the 27-byte header of mode
  `0x00`, a zero offset, the canvas as the viewport, no region, then the whole stream.
  """
  @spec encode_full_redraw(Element.t(), {number(), number()}) ::
          {:ok, binary()} | {:error, [Macaw.Layers.Fault.t()]}
  def encode_full_redraw(%Element{} = node, {width, height})
      when is_number(width) and is_number(height) do
    with {:ok, stream} <- Binary.encode(node, []) do
      {:ok,
       IO.iodata_to_binary([
         <<Binary.op(:incremental), 0x00>>,
         Binary.f32s([0, 0, 0, 0, width, height]),
         <<0>>,
         stream
       ])}
    end
  end

  def encode_full_redraw(node, size),
    do: Check.types([{node, {:struct, Element, :element}}, {size, :size}])

  @doc """
  A scroll by `offset` on a canvas `size` whose copied pixels are right only left of the
  column `x` (`nil` for none): `:full_redraw` when every copied pixel is stale (`x ≤ 0`) or
  the offset is a full redraw anyway; `{:plain, mode, exposed_regions/2}` when none is
  (`x ≥ width` or `nil`); otherwise `{:clearing, mode, regions}`, the exposed regions cut
  at `x` and then the clearing region `{x, 0, width − x, height}`, or `{:clearing,
  :in_place, [that region]}` for no offset. The regions never overlap.

      iex> Macaw.Draw.Render.Incremental.stale_regions({20, 0}, {800, 600}, 700)
      {:clearing, :scroll_x, [{700, 0, 100, 600}]}
  """
  @spec stale_regions({number(), number()}, {number(), number()}, number() | nil) ::
          :full_redraw
          | {:plain, mode(), [region()]}
          | {:clearing, mode() | :in_place, [region()]}
          | {:error, [Macaw.Layers.Fault.t()]}
  def stale_regions({dx, dy} = offset, {width, height} = size, column)
      when is_number(dx) and is_number(dy) and is_number(width) and is_number(height) and
             (is_number(column) or is_nil(column)) do
    mode = scroll_mode(offset, size)
    x = if column, do: trunc(column)

    cond do
      mode == :full_redraw -> :full_redraw
      x != nil and x <= 0 -> :full_redraw
      (x == nil or x >= width) and mode == :none -> {:plain, :none, []}
      x == nil or x >= width -> {:plain, mode, exposed_regions(offset, size)}
      true -> {:clearing, if(mode == :none, do: :in_place, else: mode), cut(offset, size, x)}
    end
  end

  def stale_regions(offset, size, column) do
    if is_number(column) or is_nil(column),
      do: pairs(offset, size),
      else: {:error, [{[2], {:type, :column}}]}
  end

  defp cut(offset, {width, height} = size, x) do
    kept =
      for {rx, ry, rw, rh} <- exposed_regions(offset, size),
          w = min(rx + rw, x) - rx,
          w > 0,
          do: {rx, ry, w, rh}

    kept ++ [{x, 0, width - x, height}]
  end
end
