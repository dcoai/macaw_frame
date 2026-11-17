defmodule Macaw.Frame.Value.Chain do
  @moduledoc false
  # The incremental canvas's chain of records (spec/10 §4.9), copied from visualize's
  # compiled window scroll (`Visualize.Chart.Compiled.Window`, `.Stale`) and reduced to its
  # pure parts: the layer travels as a keyed list of records since the last full one,
  # `{seq, base64}`, the first always a full redraw (`0x60` mode `0x00`). A tick whose
  # window moved by a whole number of pixels appends one record: a `0x60` scroll whose
  # regions hold the strip, or a `0x61` clearing record where the strip must replace
  # copied pixels, its regions from `stale_regions/3`. After `chain` records, a resize, a
  # change of the plot's mapping, a fractional move or a full-redraw offset, the list
  # restarts with a full record.
  #
  # **The strip** is the scene's elements that reach into a region, placed by their tight
  # box under the plot's translation; a polyline is cut to its vertices in the region and
  # one neighbor each side, and a dashed one carries the length it dropped as its dash
  # offset, so its phase is the full redraw's. **The join reach** of the stroked paths
  # (half the width, five widths for a miter) moves the strip's left edge to the column a
  # join drawn at the old edge reaches, rounded down less one pixel: that strip is a
  # clearing region, so a join is never drawn over its own copy. Every other copied pixel
  # is the full redraw's, which is the scroll contract (§4.9): the Frame chooses an
  # incremental target only for a relative window over a linear or time x with every other
  # scale fixed (§2.7 rule 5).

  alias Macaw.Draw.IR.{Element, Path, Transform}
  alias Macaw.Draw.IR.Paint, as: IRPaint
  alias Macaw.Draw.Render.{Binary, Incremental}

  @chain 16

  @doc false
  # The chain of a plot's incremental canvas this draw: `%{chain: [{seq, base64}],
  # seq, mapping, size}` from the one `held` (`nil` for none).
  @spec next(map() | nil, Element.t(), map(), {number(), number()}, keyword()) :: map()
  def next(held, scene, mapping, size, opts \\ []) do
    limit = Keyword.get(opts, :chain, @chain)

    case scroll(held, mapping, size, limit) do
      {:scroll, dx} -> scrolled(held, scene, mapping, size, dx)
      :same -> if held.scene == scene, do: held, else: full(held, scene, mapping, size)
      :full -> full(held, scene, mapping, size)
    end
  end

  defp scroll(%{chain: chain, mapping: old, size: size}, mapping, size, limit)
       when length(chain) < limit and is_map(old) and is_map(mapping) do
    if old.k == mapping.k and old.viewport == mapping.viewport do
      dx = (mapping.d0 - old.d0) * mapping.k
      whole = Float.round(dx * 1.0)

      cond do
        abs(dx - whole) > 1.0e-6 -> :full
        whole == 0 -> :same
        true -> {:scroll, trunc(whole)}
      end
    else
      :full
    end
  end

  defp scroll(_held, _mapping, _size, _limit), do: :full

  defp full(held, scene, mapping, size) do
    seq = if held, do: held.seq + 1, else: 0

    case Incremental.encode_full_redraw(scene, size) do
      {:ok, record} ->
        %{
          chain: [{Integer.to_string(seq), Binary.to_base64(record)}],
          seq: seq,
          mapping: mapping,
          size: size,
          scene: scene
        }

      {:error, _faults} ->
        %{chain: [], seq: seq, mapping: mapping, size: size, scene: scene}
    end
  end

  defp scrolled(held, scene, mapping, size, dx) do
    {vx, vy, vw, vh} = mapping.viewport
    edge = vx + vw - dx
    reach = reach(scene)
    column = if reach > 0, do: floor(edge - reach) - 1 - vx

    case Incremental.stale_regions({dx, 0}, {vw, vh}, column) do
      :full_redraw ->
        full(held, scene, mapping, size)

      {kind, _mode, regions} ->
        placed = for {x, y, w, h} <- regions, do: {x + vx, y + vy, w, h}
        strips = for region <- placed, do: {region, strip(scene, region)}
        opts = [viewport: mapping.viewport, clear: kind == :clearing]

        case Incremental.encode_incremental({dx, 0}, size, strips, opts) do
          {:ok, record} ->
            seq = held.seq + 1
            entry = {Integer.to_string(seq), Binary.to_base64(record)}
            %{held | chain: held.chain ++ [entry], seq: seq, mapping: mapping, scene: scene}

          {:error, _reason} ->
            full(held, scene, mapping, size)
        end
    end
  end

  # -- the strip ---------------------------------------------------------------------------

  @doc false
  # The scene's elements that reach into `region`, in canvas pixels, each placed by its
  # groups' translations; a node under any other transform is kept whole.
  @spec strip(Element.t(), {number(), number(), number(), number()}) :: Element.t()
  def strip(scene, region), do: keep(scene, {0, 0}, region, %{}) || %{scene | children: []}

  defp keep(
         %Element{type: type, children: children, clip: clip} = node,
         offset,
         region,
         inherited
       )
       when type in [:group, :root] do
    within = Map.merge(inherited, node.style)

    case moved(offset, node.transform) do
      {:ok, inner} ->
        kept = for child <- children, k = keep(child, inner, region, within), do: k
        if kept == [] and clip == nil, do: nil, else: %{node | children: kept}

      :whole ->
        node
    end
  end

  defp keep(%Element{transform: t} = node, offset, region, _inherited) when t != nil do
    case moved(offset, t) do
      {:ok, _inner} -> if reaches?(node, offset, region), do: node
      :whole -> node
    end
  end

  defp keep(
         %Element{type: :path, path: %Path{commands: [{:M, _, _} | _] = commands}} = node,
         {ox, oy},
         {rx, _ry, rw, _rh} = region,
         inherited
       ) do
    if Enum.all?(tl(commands), &match?({:L, _, _}, &1)),
      do: cut(node, commands, ox, rx, rw, inherited),
      else: if(reaches?(node, {ox, oy}, region), do: node)
  end

  defp keep(%Element{} = node, offset, region, _inherited),
    do: if(reaches?(node, offset, region), do: node)

  defp moved({ox, oy}, nil), do: {:ok, {ox, oy}}
  defp moved(offset, %Transform{operations: []}), do: {:ok, offset}
  defp moved({ox, oy}, %Transform{operations: [{:translate, x, y}]}), do: {:ok, {ox + x, oy + y}}
  defp moved(_offset, _transform), do: :whole

  defp reaches?(node, {ox, oy}, {rx, ry, rw, rh}) do
    pad = width(node)

    case IRPaint.bounds(node) do
      {x, y, w, h} ->
        x + ox - pad <= rx + rw and x + ox + w + pad >= rx and y + oy - pad <= ry + rh and
          y + oy + h + pad >= ry

      _none ->
        false
    end
  end

  # A polyline cut to its vertices inside the region's columns and one neighbor each side;
  # a dashed one carries the length it dropped as its dash offset.
  defp cut(node, commands, ox, rx, rw, inherited) do
    points = for {_, x, y} <- commands, do: {x, y}
    pad = width(node)

    inside =
      for {{x, _y}, i} <- Enum.with_index(points),
          x + ox + pad >= rx and x + ox - pad <= rx + rw,
          do: i

    case inside do
      [] ->
        segment =
          Enum.chunk_every(points, 2, 1, :discard)
          |> Enum.find_index(fn [{a, _}, {b, _}] ->
            min(a, b) + ox <= rx + rw and max(a, b) + ox >= rx
          end)

        if segment, do: piece(node, points, segment, segment + 1, inherited)

      _ ->
        piece(
          node,
          points,
          max(hd(inside) - 1, 0),
          min(List.last(inside) + 1, length(points) - 1),
          inherited
        )
    end
  end

  defp piece(node, points, first, last, inherited) do
    kept = Enum.slice(points, first..last//1)
    [{x0, y0} | rest] = kept
    path = Path.from_commands([{:M, x0, y0} | for({x, y} <- rest, do: {:L, x, y})])
    %{node | path: path, style: dashed(node.style, inherited, Enum.take(points, first + 1))}
  end

  defp dashed(style, inherited, dropped) do
    effective = Map.merge(inherited, style)

    case Macaw.Draw.Render.Paint.dash(effective[:stroke_dasharray]) do
      [_ | _] ->
        length =
          dropped
          |> Enum.chunk_every(2, 1, :discard)
          |> Enum.map(fn [{a, b}, {c, d}] -> :math.sqrt((c - a) ** 2 + (d - b) ** 2) end)
          |> Enum.sum()

        own = Macaw.Draw.Render.Paint.dash_offset(effective[:stroke_dashoffset]) || 0
        Map.put(style, :stroke_dashoffset, own + length)

      _solid ->
        style
    end
  end

  defp width(%Element{style: style}) do
    case style[:stroke_width] do
      w when is_number(w) -> w / 2
      _none -> 0.5
    end
  end

  # The most any stroked path paints left of where it is placed: five widths for a miter
  # (the canvas's limit of 10), half a width for a round or bevel join.
  defp reach(node), do: reach(node, %{})

  defp reach(%Element{type: :path, style: own}, inherited) do
    style = Map.merge(inherited, own)
    w = if is_number(style[:stroke_width]), do: style[:stroke_width], else: 1
    if style[:stroke_linejoin] in [:round, :bevel, "round", "bevel"], do: w / 2, else: 5 * w
  end

  defp reach(%Element{children: children, style: style}, inherited),
    do: Enum.reduce(children, 0, &max(reach(&1, Map.merge(inherited, style)), &2))
end
