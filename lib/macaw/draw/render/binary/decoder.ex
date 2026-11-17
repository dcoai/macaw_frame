defmodule Macaw.Draw.Render.Binary.Decoder do
  @moduledoc """
  The reference decoder of the binary canvas (spec/10 §4.8), copied from visualize's
  `Visualize.Backend.CanvasBinary.Decoder` and **written from spec/10 §4.2–§4.3 and §4.9,
  not from the encoder**, so `decode(encode(x))` is a round trip that tests both
  (visualize D-36). Where visualize raised on a bad byte, this answers it: a test or a
  host reading a stream it did not write gets a value.

  `decode/1` answers the records of a stream in order:

  - `{:path, commands}`, the commands of any path record (`path`, `path32`, `path_cubic`,
    `path_cubic32`, `cubic_run`) as `Macaw.Draw.IR.Path` commands; `{:circles, [{cx, cy,
    r}]}`, `{:rects, [{x, y, w, h}]}`;
  - `{:style, map}`, its `fill`, `stroke` (RGBA tuples), `stroke_width` and `opacity`,
    `nil` where absent, with `non_scaling: true`, `fill_paint:` and `stroke_paint:` under
    bits 4–6;
  - `{:transform, op}`, `op` `{:translate, tx, ty}`, `{:translate_scale, tx, ty, sx, sy}`
    or `{:matrix, a, b, c, d, e, f}`;
  - `{:version, v}`, `{:paint, index, paint}` (`%{type: :linear | :radial, geometry,
    stops: [{at, rgba}]}` or `%{type: :hatch, pattern, geometry, color, background}`),
    `{:box, {x, y, w, h}}`, `{:effect, :shadow, radius, {dx, dy}, rgba}` or `{:effect,
    :blur, radius}`, `{:motion, json}`, `:motion_end`;
  - `{:paint_state, map}`, its `fill_alpha`, `stroke_alpha`, `cap`, `join`, `dash` and,
    under bit `0x20`, `dash_offset`, `nil` where absent;
  - `{:clip, :inside | :outside}`, `{:blend, word}` (the CSS word);
  - `:save`, `:restore`, `:fill`, `:stroke`;
  - `{:incremental, mode, dx, dy, viewport, regions}`, `{:full_redraw, viewport,
    records}` and `{:clearing, mode, dx, dy, viewport, regions}`, each region `{{x, y, w,
    h}, records}` and `mode` `:in_place`, `:scroll_x`, `:scroll_y` or `:scroll_xy`.

  **Refusals** name the byte and its offset: `{:opcode, byte, offset}` for an unknown
  opcode, `{:sub_opcode, byte, offset}`, `{:kind, byte, offset}` for a transform, paint,
  effect or incremental mode of no known kind, `{:version, v, offset}` for a version above
  the decoder's own (`version:`, `5` by default), `{:value, byte, offset}` for a clip keep,
  blend mode, cap, join or hatch pattern of no known value, and `{:truncated, offset}` for
  a record cut short, the offset where its bytes ran out.
  """

  import Bitwise

  alias Macaw.Draw.IR.Path
  alias Macaw.Draw.Scale.Check

  @typedoc "A refusal: what was refused and where."
  @type refusal ::
          {:opcode | :sub_opcode | :kind | :version | :value, byte(), non_neg_integer()}
          | {:truncated, non_neg_integer()}

  @blends ~w(multiply screen overlay darken lighten color-dodge color-burn hard-light
             soft-light difference exclusion hue saturation color luminosity)

  @subs %{
    0x01 => {:M, 2},
    0x02 => {:L, 2},
    0x03 => {:C, 6},
    0x04 => {:Q, 4},
    0x08 => {:H, 1},
    0x09 => {:V, 1},
    0x0A => {:h, 1},
    0x0B => {:v, 1},
    0x0C => {:m, 2},
    0x0D => {:l, 2},
    0x0E => {:c, 6},
    0x0F => {:q, 4}
  }

  @doc """
  The records of a stream, in order, or the refusal of its first bad byte. `version:`
  is the highest version this decoder knows, `5` by default.

      iex> Macaw.Draw.Render.Binary.Decoder.decode(<<0x30, 0x40, 0x31>>)
      {:ok, [:save, :fill, :restore]}
      iex> Macaw.Draw.Render.Binary.Decoder.decode(<<0x30, 0x99>>)
      {:error, {:opcode, 0x99, 1}}
  """
  @spec decode(binary(), keyword()) :: {:ok, [term()]} | {:error, refusal()}
  def decode(binary, opts \\ [])

  def decode(binary, opts) when is_binary(binary) and is_list(opts) do
    max = Keyword.get(opts, :version, 5)

    if is_integer(max) and max >= 1,
      do: records(binary, 0, max, []),
      else: {:error, {:version, 0, 0}}
  end

  def decode(binary, opts), do: Check.types([{binary, :string}, {opts, :list}])

  @doc """
  The one path record of a stream as a `Macaw.Draw.IR.Path`; a stream of anything else is
  `{:error, :not_a_path}`.
  """
  @spec decode_path(binary()) :: {:ok, Path.t()} | {:error, term()}
  def decode_path(binary) when is_binary(binary) do
    case decode(binary) do
      {:ok, [{:path, commands}]} -> {:ok, %Path{commands: commands}}
      {:ok, _other} -> {:error, :not_a_path}
      {:error, refusal} -> {:error, refusal}
    end
  end

  def decode_path(_binary), do: Check.bad(:binary)

  # -- records -------------------------------------------------------------------------------

  defp records(<<>>, _at, _max, acc), do: {:ok, Enum.reverse(acc)}

  defp records(<<opcode, rest::binary>>, at, max, acc) do
    case record(opcode, rest, at + 1, max) do
      {:ok, record, rest, next} -> records(rest, next, max, [record | acc])
      {:last, record} -> {:ok, Enum.reverse([record | acc])}
      {:error, refusal} -> {:error, refusal}
    end
  end

  defp record(0x00, <<v, rest::binary>>, at, max) do
    if v in 1..max, do: {:ok, {:version, v}, rest, at + 1}, else: {:error, {:version, v, at}}
  end

  defp record(op, rest, at, _max) when op in [0x01, 0x05] do
    w = if op == 0x01, do: 64, else: 32

    with {:ok, count, rest, at} <- u32(rest, at),
         {:ok, values, rest, at} <- floats(rest, at, w, 2 * count) do
      {:ok, {:path, polyline(values)}, rest, at}
    end
  end

  defp record(op, rest, at, _max) when op in [0x02, 0x06] do
    w = if op == 0x02, do: 64, else: 32

    with {:ok, count, rest, at} <- u32(rest, at),
         {:ok, commands, rest, at} <- commands(rest, at, w, count, []) do
      {:ok, {:path, commands}, rest, at}
    end
  end

  defp record(0x07, rest, at, _max) do
    with {:ok, count, rest, at} <- u32(rest, at),
         {:ok, [x0, y0 | curves], rest, at} <- floats(rest, at, 32, 2 + 6 * count) do
      cubics =
        for [x1, y1, x2, y2, x, y] <- Enum.chunk_every(curves, 6),
            do: {:C, x1, y1, x2, y2, x, y}

      {:ok, {:path, [{:M, x0, y0} | cubics]}, rest, at}
    end
  end

  defp record(0x03, rest, at, _max) do
    with {:ok, count, rest, at} <- u32(rest, at),
         {:ok, values, rest, at} <- floats(rest, at, 64, 3 * count) do
      {:ok, {:circles, values |> Enum.chunk_every(3) |> Enum.map(&List.to_tuple/1)}, rest, at}
    end
  end

  defp record(0x04, rest, at, _max) do
    with {:ok, count, rest, at} <- u32(rest, at),
         {:ok, values, rest, at} <- floats(rest, at, 64, 4 * count) do
      {:ok, {:rects, values |> Enum.chunk_every(4) |> Enum.map(&List.to_tuple/1)}, rest, at}
    end
  end

  defp record(0x10, <<flags, rest::binary>>, at, _max) do
    at = at + 1

    with {:ok, fill, rest, at} <- optional(flags, 0x01, rest, at, &rgba/2),
         {:ok, stroke, rest, at} <- optional(flags, 0x02, rest, at, &rgba/2),
         {:ok, width, rest, at} <- optional(flags, 0x04, rest, at, &f32/2),
         {:ok, opacity, rest, at} <- optional(flags, 0x08, rest, at, &f32/2),
         {:ok, fill_paint, rest, at} <- optional(flags, 0x20, rest, at, &u16/2),
         {:ok, stroke_paint, rest, at} <- optional(flags, 0x40, rest, at, &u16/2) do
      style =
        %{fill: fill, stroke: stroke, stroke_width: width, opacity: opacity}
        |> put_if((flags &&& 0x10) != 0, :non_scaling, true)
        |> put_if(fill_paint != nil, :fill_paint, fill_paint)
        |> put_if(stroke_paint != nil, :stroke_paint, stroke_paint)

      {:ok, {:style, style}, rest, at}
    end
  end

  defp record(0x20, <<kind, rest::binary>>, at, _max) do
    {name, arity} =
      case kind do
        0x01 -> {:translate, 2}
        0x03 -> {:translate_scale, 4}
        0xFF -> {:matrix, 6}
        _other -> {nil, 0}
      end

    if name do
      with {:ok, values, rest, next} <- floats(rest, at + 1, 64, arity),
           do: {:ok, {:transform, List.to_tuple([name | values])}, rest, next}
    else
      {:error, {:kind, kind, at}}
    end
  end

  defp record(op, <<>>, at, _max) when op in [0x10, 0x20, 0x00, 0x52, 0x55, 0x56, 0x57],
    do: {:error, {:truncated, at}}

  defp record(0x30, rest, at, _max), do: {:ok, :save, rest, at}
  defp record(0x31, rest, at, _max), do: {:ok, :restore, rest, at}
  defp record(0x40, rest, at, _max), do: {:ok, :fill, rest, at}
  defp record(0x41, rest, at, _max), do: {:ok, :stroke, rest, at}
  defp record(0x54, rest, at, _max), do: {:ok, :motion_end, rest, at}

  defp record(0x50, <<index::little-16, 0x03, pattern, rest::binary>>, at, _max) do
    case Map.fetch(%{0x01 => :lines, 0x02 => :crosshatch, 0x03 => :dots}, pattern) do
      {:ok, name} ->
        with {:ok, geometry, rest, next} <- floats(rest, at + 4, 32, 3),
             {:ok, color, rest, next} <- rgba(rest, next),
             {:ok, background, rest, next} <- rgba(rest, next) do
          paint = %{
            type: :hatch,
            pattern: name,
            geometry: geometry,
            color: color,
            background: background
          }

          {:ok, {:paint, index, paint}, rest, next}
        end

      :error ->
        {:error, {:value, pattern, at + 3}}
    end
  end

  defp record(0x50, <<index::little-16, kind, rest::binary>>, at, _max)
       when kind in [0x01, 0x02] do
    {type, arity} = if kind == 0x01, do: {:linear, 4}, else: {:radial, 3}

    with {:ok, geometry, rest, next} <- floats(rest, at + 3, 32, arity),
         {:ok, count, rest, next} <- u8(rest, next),
         {:ok, stops, rest, next} <- stops(rest, next, count, []) do
      {:ok, {:paint, index, %{type: type, geometry: geometry, stops: stops}}, rest, next}
    end
  end

  defp record(0x50, <<_index::little-16, kind, _rest::binary>>, at, _max),
    do: {:error, {:kind, kind, at + 2}}

  defp record(0x50, _rest, at, _max), do: {:error, {:truncated, at}}

  defp record(0x51, rest, at, _max) do
    with {:ok, [x, y, w, h], rest, next} <- floats(rest, at, 32, 4),
         do: {:ok, {:box, {x, y, w, h}}, rest, next}
  end

  defp record(0x52, <<0x01, rest::binary>>, at, _max) do
    with {:ok, [r, dx, dy], rest, next} <- floats(rest, at + 1, 32, 3),
         {:ok, color, rest, next} <- rgba(rest, next),
         do: {:ok, {:effect, :shadow, r, {dx, dy}, color}, rest, next}
  end

  defp record(0x52, <<0x02, rest::binary>>, at, _max) do
    with {:ok, [r], rest, next} <- floats(rest, at + 1, 32, 1),
         do: {:ok, {:effect, :blur, r}, rest, next}
  end

  defp record(0x52, <<kind, _rest::binary>>, at, _max), do: {:error, {:kind, kind, at}}

  defp record(0x53, <<length::little-16, rest::binary>>, at, _max) do
    case rest do
      <<json::binary-size(^length), rest::binary>> ->
        {:ok, {:motion, json}, rest, at + 2 + length}

      _short ->
        {:error, {:truncated, at + 2 + byte_size(rest)}}
    end
  end

  defp record(0x53, rest, at, _max), do: {:error, {:truncated, at + byte_size(rest)}}

  defp record(0x55, <<flags, rest::binary>>, at, _max) do
    at = at + 1

    with {:ok, fill, rest, at} <- optional(flags, 0x01, rest, at, &f32/2),
         {:ok, stroke, rest, at} <- optional(flags, 0x02, rest, at, &f32/2),
         {:ok, cap, rest, at} <-
           optional(flags, 0x04, rest, at, &named(&1, &2, [:butt, :round, :square])),
         {:ok, join, rest, at} <-
           optional(flags, 0x08, rest, at, &named(&1, &2, [:miter, :round, :bevel])),
         {:ok, dash, rest, at} <- optional(flags, 0x10, rest, at, &lengths/2),
         {:ok, offset, rest, at} <- optional(flags, 0x20, rest, at, &f32/2) do
      state = %{
        fill_alpha: fill,
        stroke_alpha: stroke,
        cap: cap,
        join: join,
        dash: dash,
        dash_offset: offset
      }

      {:ok, {:paint_state, state}, rest, at}
    end
  end

  defp record(0x56, <<keep, rest::binary>>, at, _max) do
    case keep do
      0x01 -> {:ok, {:clip, :inside}, rest, at + 1}
      0x02 -> {:ok, {:clip, :outside}, rest, at + 1}
      other -> {:error, {:value, other, at}}
    end
  end

  defp record(0x57, <<mode, rest::binary>>, at, _max) do
    if mode in 1..15,
      do: {:ok, {:blend, Enum.at(@blends, mode - 1)}, rest, at + 1},
      else: {:error, {:value, mode, at}}
  end

  defp record(op, rest, at, max) when op in [0x60, 0x61] do
    case rest do
      <<mode, dx::little-float-32, dy::little-float-32, vx::little-float-32, vy::little-float-32,
        vw::little-float-32, vh::little-float-32, count, body::binary>> ->
        viewport = {vx, vy, vw, vh}
        incremental(op, mode, {dx, dy}, viewport, count, body, at, max)

      <<_partial::binary>> ->
        header_truncated(rest, at)
    end
  end

  defp record(op, _rest, at, _max), do: {:error, {:opcode, op, at - 1}}

  defp header_truncated(rest, at), do: {:error, {:truncated, at + byte_size(rest)}}

  # The incremental records (§4.9): a full redraw holds the whole stream to the record's
  # end; a scroll or a clearing record its regions.
  defp incremental(0x60, 0x00, _offset, viewport, 0, body, at, max) do
    case records(body, at + 26, max, []) do
      {:ok, records} -> {:last, {:full_redraw, viewport, records}}
      {:error, refusal} -> {:error, refusal}
    end
  end

  defp incremental(op, mode, {dx, dy}, viewport, count, body, at, max) do
    modes =
      if op == 0x60,
        do: %{0x01 => :scroll_x, 0x02 => :scroll_y, 0x03 => :scroll_xy},
        else: %{0x00 => :in_place, 0x01 => :scroll_x, 0x02 => :scroll_y, 0x03 => :scroll_xy}

    case Map.fetch(modes, mode) do
      {:ok, name} ->
        with {:ok, regions, rest, next} <- regions(body, at + 26, max, count, []) do
          tag = if op == 0x60, do: :incremental, else: :clearing
          {:ok, {tag, name, dx, dy, viewport, regions}, rest, next}
        end

      :error ->
        {:error, {:kind, mode, at}}
    end
  end

  defp regions(rest, at, _max, 0, acc), do: {:ok, Enum.reverse(acc), rest, at}

  defp regions(rest, at, max, n, acc) do
    case rest do
      <<x::little-float-32, y::little-float-32, w::little-float-32, h::little-float-32,
        length::little-32, more::binary>> ->
        case more do
          <<data::binary-size(^length), rest::binary>> ->
            case records(data, at + 20, max, []) do
              {:ok, records} ->
                regions(rest, at + 20 + length, max, n - 1, [{{x, y, w, h}, records} | acc])

              {:error, refusal} ->
                {:error, refusal}
            end

          _short ->
            {:error, {:truncated, at + 20 + byte_size(more)}}
        end

      _short ->
        {:error, {:truncated, at + byte_size(rest)}}
    end
  end

  # -- fields --------------------------------------------------------------------------------

  defp commands(rest, at, _w, 0, acc), do: {:ok, Enum.reverse(acc), rest, at}

  defp commands(<<0x05, rest::binary>>, at, w, n, acc),
    do: commands(rest, at + 1, w, n - 1, [:Z | acc])

  defp commands(<<arc, rest::binary>>, at, w, n, acc) when arc in [0x06, 0x07] do
    with {:ok, [rx, ry, rot], rest, next} <- floats(rest, at + 1, w, 3),
         {:ok, large, rest, next} <- u32(rest, next),
         {:ok, sweep, rest, next} <- u32(rest, next),
         {:ok, [x, y], rest, next} <- floats(rest, next, w, 2) do
      tag = if arc == 0x06, do: :A, else: :a
      commands(rest, next, w, n - 1, [{tag, rx, ry, rot, large, sweep, x, y} | acc])
    end
  end

  defp commands(<<sub, rest::binary>>, at, w, n, acc) do
    case Map.fetch(@subs, sub) do
      {:ok, {tag, arity}} ->
        with {:ok, args, rest, next} <- floats(rest, at + 1, w, arity),
             do: commands(rest, next, w, n - 1, [List.to_tuple([tag | args]) | acc])

      :error ->
        {:error, {:sub_opcode, sub, at}}
    end
  end

  defp commands(<<>>, at, _w, _n, _acc), do: {:error, {:truncated, at}}

  defp stops(rest, at, 0, acc), do: {:ok, Enum.reverse(acc), rest, at}

  defp stops(rest, at, n, acc) do
    with {:ok, [stop_at], rest, next} <- floats(rest, at, 32, 1),
         {:ok, color, rest, next} <- rgba(rest, next),
         do: stops(rest, next, n - 1, [{stop_at, color} | acc])
  end

  defp optional(flags, bit, rest, at, fun) do
    if (flags &&& bit) != 0, do: fun.(rest, at), else: {:ok, nil, rest, at}
  end

  defp put_if(map, true, key, value), do: Map.put(map, key, value)
  defp put_if(map, false, _key, _value), do: map

  defp polyline([]), do: []

  defp polyline([x, y | rest]),
    do: [{:M, x, y} | for([lx, ly] <- Enum.chunk_every(rest, 2), do: {:L, lx, ly})]

  defp floats(rest, at, w, count) do
    bytes = div(w, 8) * count

    case rest do
      <<values::binary-size(^bytes), rest::binary>> ->
        {:ok, read_floats(values, w), rest, at + bytes}

      _short ->
        {:error, {:truncated, at + byte_size(rest)}}
    end
  end

  # A float segment that is no number (an infinity or a NaN) does not match; it reads as 0.
  defp read_floats(values, 64), do: for(<<v::binary-size(8) <- values>>, do: float(v, 64))
  defp read_floats(values, 32), do: for(<<v::binary-size(4) <- values>>, do: float(v, 32))

  defp float(<<v::little-float-64>>, 64), do: v
  defp float(<<v::little-float-32>>, 32), do: v
  defp float(_not_a_number, _w), do: 0.0

  defp u8(<<v, rest::binary>>, at), do: {:ok, v, rest, at + 1}
  defp u8(<<>>, at), do: {:error, {:truncated, at}}

  defp u16(<<v::little-16, rest::binary>>, at), do: {:ok, v, rest, at + 2}
  defp u16(rest, at), do: {:error, {:truncated, at + byte_size(rest)}}

  defp u32(<<v::little-32, rest::binary>>, at), do: {:ok, v, rest, at + 4}
  defp u32(rest, at), do: {:error, {:truncated, at + byte_size(rest)}}

  defp f32(rest, at) do
    with {:ok, [v], rest, next} <- floats(rest, at, 32, 1), do: {:ok, v, rest, next}
  end

  defp rgba(<<r, g, b, a, rest::binary>>, at), do: {:ok, {r, g, b, a}, rest, at + 4}
  defp rgba(rest, at), do: {:error, {:truncated, at + byte_size(rest)}}

  defp named(<<i, rest::binary>>, at, names) do
    case Enum.fetch(names, i) do
      {:ok, name} -> {:ok, name, rest, at + 1}
      :error -> {:error, {:value, i, at}}
    end
  end

  defp named(<<>>, at, _names), do: {:error, {:truncated, at}}

  defp lengths(<<count, rest::binary>>, at) do
    with {:ok, values, rest, next} <- floats(rest, at + 1, 32, count),
         do: {:ok, values, rest, next}
  end

  defp lengths(<<>>, at), do: {:error, {:truncated, at}}
end
