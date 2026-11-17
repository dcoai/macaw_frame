defmodule Macaw.Frame.Test.CanvasReplay do
  @moduledoc """
  A recording canvas in Elixir (spec/14 §5, spec/10 §2.3), from visualize's
  `Visualize.CanvasReplay` and the state its node stub records: the canvas commands
  (`Macaw.Draw.Render.Canvas`) and the binary stream's records
  (`Macaw.Draw.Render.Binary.Decoder`) replayed on one model of a Canvas 2D context, so
  the targets are compared by **what they draw and in what state**, not by their bytes.

  The context keeps what a browser keeps, scoped by `save` and `restore`: the transform,
  `globalAlpha`, the fill and stroke styles, the line width, cap, join, dash and dash
  offset, the composite operation, the shadow and filter, and the clips. Each `fill` and
  `stroke` (and `fillText`, `strokeText`, `drawImage` for the commands) is a **draw**:
  `%{op, paint, alpha, width, cap, join, dash, offset, composite, effect, transform, box,
  clips}`, `paint` an RGBA tuple or `{:paint, kind}`, `alpha` the alpha the draw is made
  at (the context's times a paint state's own), `box` the current path's bounds in its
  own user units, numbers rounded so encoders that write f32 and f64 agree. The JS run of
  the hooks over the node stub is macaw#355's; this is its model, executed here.
  """

  alias Macaw.Draw.IR.{Element, Path}
  alias Macaw.Draw.IR.Paint, as: IRPaint
  alias Macaw.Draw.Render.Paint

  @identity {1.0, 0.0, 0.0, 1.0, 0.0, 0.0}

  @initial %{
    transform: @identity,
    alpha: 1.0,
    fill: {0, 0, 0, 255},
    stroke: {0, 0, 0, 255},
    width: 1.0,
    cap: :butt,
    join: :miter,
    dash: [],
    offset: 0.0,
    composite: "source-over",
    effect: nil,
    clips: 0,
    fill_alpha: 1.0,
    stroke_alpha: 1.0
  }

  @doc "The draws of a canvas command list, in order."
  @spec commands([{atom(), list()}]) :: [map()]
  def commands(commands) do
    {draws, _} =
      Enum.reduce(commands, {[], {@initial, [], []}}, fn command, {acc, ctx} ->
        {drawn, ctx} = command(command, ctx)
        {drawn ++ acc, ctx}
      end)

    Enum.reverse(draws)
  end

  @doc "The draws of a decoded binary stream's records, in order; paints by their record."
  @spec records([term()]) :: [map()]
  def records(records) do
    paints = for {:paint, index, %{type: type}} <- records, into: %{}, do: {index, type}

    {draws, _} =
      Enum.reduce(records, {[], {@initial, [], []}}, fn record, {acc, ctx} ->
        {drawn, ctx} = record(record, ctx, paints)
        {drawn ++ acc, ctx}
      end)

    Enum.reverse(draws)
  end

  @doc "The draws a target writes for a scene: `:canvas`, `:binary`, or a binary stream."
  @spec draws(:canvas | :binary | binary(), Element.t()) :: [map()]
  def draws(:canvas, scene) do
    {:ok, commands} = Macaw.Draw.Render.render(scene, :canvas, format: :commands)
    commands(commands)
  end

  def draws(:binary, scene) do
    {:ok, bytes} = Macaw.Draw.Render.render(scene, :binary, [])
    stream(bytes)
  end

  @doc "The draws of a binary stream."
  @spec stream(binary()) :: [map()]
  def stream(bytes) do
    {:ok, records} = Macaw.Draw.Render.Binary.Decoder.decode(bytes)
    records(records)
  end

  @doc "Draws without text and images, which the binary stream never carries (§4.6)."
  @spec geometric([map()]) :: [map()]
  def geometric(draws), do: Enum.filter(draws, &(&1.op in [:fill, :stroke]))

  # -- the commands --------------------------------------------------------------------------

  defp command({:save, []}, {state, stack, path}), do: {[], {state, [state | stack], path}}
  defp command({:restore, []}, {_state, [top | stack], path}), do: {[], {top, stack, path}}
  defp command({:restore, []}, ctx), do: {[], ctx}
  defp command({:beginPath, []}, {state, stack, _path}), do: {[], {state, stack, []}}

  defp command({:set_fillStyle, [c]}, ctx), do: set(ctx, :fill, Paint.rgba(c))
  defp command({:set_strokeStyle, [c]}, ctx), do: set(ctx, :stroke, Paint.rgba(c))
  defp command({:set_lineWidth, [w]}, ctx), do: set(ctx, :width, w * 1.0)

  defp command({:nonScalingLineWidth, [w]}, {state, _, _} = ctx),
    do: set(ctx, :width, w / scale(state.transform))

  defp command({:set_lineCap, [cap]}, ctx), do: set(ctx, :cap, String.to_existing_atom(cap))
  defp command({:set_lineJoin, [j]}, ctx), do: set(ctx, :join, String.to_existing_atom(j))
  defp command({:setLineDash, [d]}, ctx), do: set(ctx, :dash, Enum.map(d, &(&1 * 1.0)))
  defp command({:set_lineDashOffset, [o]}, ctx), do: set(ctx, :offset, o * 1.0)
  defp command({:set_globalAlpha, [a]}, ctx), do: set(ctx, :alpha, a * 1.0)
  defp command({:set_globalCompositeOperation, [op]}, ctx), do: set(ctx, :composite, op)
  defp command({:set_shadowColor, [c]}, ctx), do: effect(ctx, :color, Paint.rgba(c))
  defp command({:set_shadowBlur, [r]}, ctx), do: effect(ctx, :radius, r * 1.0)
  defp command({:set_shadowOffsetX, [x]}, ctx), do: effect(ctx, :dx, x * 1.0)
  defp command({:set_shadowOffsetY, [y]}, ctx), do: effect(ctx, :dy, y * 1.0)

  defp command({:set_filter, ["blur(" <> rest]}, {state, s, p}) do
    {r, _} = Float.parse(rest)
    {[], {%{state | effect: {:blur, round4(r)}}, s, p}}
  end

  defp command({:set_font, _}, ctx), do: {[], ctx}
  defp command({:set_textAlign, _}, ctx), do: {[], ctx}

  defp command({:translate, [x, y]}, ctx), do: transform(ctx, {1, 0, 0, 1, x, y})
  defp command({:scale, [sx, sy]}, ctx), do: transform(ctx, {sx, 0, 0, sy, 0, 0})

  defp command({:rotate, [a]}, ctx),
    do: transform(ctx, {:math.cos(a), :math.sin(a), -:math.sin(a), :math.cos(a), 0, 0})

  defp command({:rotate_around, [a, cx, cy]}, ctx) do
    {_, ctx} = transform(ctx, {1, 0, 0, 1, cx, cy})
    {_, ctx} = command({:rotate, [a]}, ctx)
    transform(ctx, {1, 0, 0, 1, -cx, -cy})
  end

  defp command({:transform, [a, b, c, d, e, f]}, ctx), do: transform(ctx, {a, b, c, d, e, f})

  defp command({:moveTo, [x, y]}, ctx), do: add(ctx, [{:M, x, y}])
  defp command({:lineTo, [x, y]}, ctx), do: add(ctx, [{:L, x, y}])
  defp command({:bezierCurveTo, args}, ctx), do: add(ctx, [List.to_tuple([:C | args])])
  defp command({:quadraticCurveTo, args}, ctx), do: add(ctx, [List.to_tuple([:Q | args])])
  defp command({:closePath, []}, ctx), do: add(ctx, [:Z])
  defp command({:rect, [x, y, w, h]}, ctx), do: add(ctx, [{:rect, x, y, w, h}])
  defp command({:arc, [cx, cy, r, _s, _e]}, ctx), do: add(ctx, [{:circle, cx, cy, r}])

  defp command({:ellipse, [cx, cy, rx, ry, rot, t1, t2 | ccw]}, ctx),
    do: add(ctx, [{:ellipse, cx, cy, rx, ry, rot, t1, t2, ccw == [true]}])

  defp command({:clip, _}, {state, s, p}), do: {[], {%{state | clips: state.clips + 1}, s, p}}

  defp command({:linearGradient, [target | _]}, ctx), do: set(ctx, key(target), {:paint, :linear})
  defp command({:radialGradient, [target | _]}, ctx), do: set(ctx, key(target), {:paint, :radial})
  defp command({:hatchPattern, [target | _]}, ctx), do: set(ctx, key(target), {:paint, :hatch})

  defp command({:fill, []}, {state, _s, path} = ctx), do: {[draw(:fill, state, path, 1.0)], ctx}

  defp command({:stroke, []}, {state, _s, path} = ctx),
    do: {[draw(:stroke, state, path, 1.0)], ctx}

  defp command({op, [text, x, y]}, {state, _s, _p} = ctx) when op in [:fillText, :strokeText],
    do: {[%{op: op, text: text, at: {round4(x), round4(y)}, alpha: round4(state.alpha)}], ctx}

  defp command({:drawImage, [href | _]}, ctx), do: {[%{op: :image, href: href}], ctx}
  defp command({cmd, _args}, ctx) when cmd in [:motion, :motionEnd], do: {[], ctx}

  defp key("fill"), do: :fill
  defp key("stroke"), do: :stroke

  # -- the records ---------------------------------------------------------------------------

  defp record(:save, {state, stack, path}, _), do: {[], {state, [state | stack], path}}
  defp record(:restore, {_state, [top | stack], path}, _), do: {[], {top, stack, path}}
  defp record(:restore, ctx, _), do: {[], ctx}

  defp record(:fill, {state, _s, path} = ctx, _),
    do: {[draw(:fill, state, path, state.fill_alpha)], ctx}

  defp record(:stroke, {state, _s, path} = ctx, _),
    do: {[draw(:stroke, state, path, state.stroke_alpha)], ctx}

  defp record({:style, style}, {state, s, p}, paints) do
    state =
      state
      |> put(:fill, style.fill)
      |> put(:stroke, style.stroke)
      |> put(:alpha, style.opacity)
      |> put(:fill, paint(style[:fill_paint], paints))
      |> put(:stroke, paint(style[:stroke_paint], paints))

    state =
      case {style.stroke_width, style[:non_scaling]} do
        {nil, _} -> state
        {w, true} -> %{state | width: w / scale(state.transform)}
        {w, _} -> %{state | width: w}
      end

    {[], {state, s, p}}
  end

  defp record({:paint_state, ps}, {state, s, p}, _) do
    state =
      state
      |> put(:fill_alpha, ps.fill_alpha)
      |> put(:stroke_alpha, ps.stroke_alpha)
      |> put(:cap, ps.cap)
      |> put(:join, ps.join)
      |> put(:dash, ps.dash)
      |> put(:offset, ps.dash_offset)

    {[], {state, s, p}}
  end

  defp record({:effect, :shadow, r, {dx, dy}, color}, {state, s, p}, _),
    do: {[], {%{state | effect: {:shadow, round4(r), round4(dx), round4(dy), color}}, s, p}}

  defp record({:effect, :blur, r}, {state, s, p}, _),
    do: {[], {%{state | effect: {:blur, round4(r)}}, s, p}}

  defp record({:blend, word}, ctx, _), do: set(ctx, :composite, word)
  defp record({:clip, _}, {state, s, p}, _), do: {[], {%{state | clips: state.clips + 1}, s, p}}
  defp record({:transform, {:translate, x, y}}, ctx, _), do: transform(ctx, {1, 0, 0, 1, x, y})

  defp record({:transform, {:translate_scale, x, y, sx, sy}}, ctx, _) do
    {_, ctx} = transform(ctx, {1, 0, 0, 1, x, y})
    transform(ctx, {sx, 0, 0, sy, 0, 0})
  end

  defp record({:transform, {:matrix, a, b, c, d, e, f}}, ctx, _),
    do: transform(ctx, {a, b, c, d, e, f})

  defp record({:path, commands}, {state, s, _p}, _), do: {[], {state, s, commands}}

  defp record({:circles, circles}, {state, s, _p}, _),
    do: {[], {state, s, for({cx, cy, r} <- circles, do: {:circle, cx, cy, r})}}

  defp record({:rects, rects}, {state, s, _p}, _),
    do: {[], {state, s, for({x, y, w, h} <- rects, do: {:rect, x, y, w, h})}}

  defp record(_other, ctx, _), do: {[], ctx}

  defp paint(nil, _paints), do: nil
  defp paint(index, paints), do: {:paint, Map.fetch!(paints, index)}

  defp put(state, _key, nil), do: state
  defp put(state, key, value), do: Map.put(state, key, value)

  # -- the context ---------------------------------------------------------------------------

  defp set({state, s, p}, key, value), do: {[], {Map.put(state, key, value), s, p}}

  defp effect({state, s, p}, key, value) do
    {_, r, dx, dy, c} =
      case state.effect do
        {:shadow, r, dx, dy, c} -> {:shadow, r, dx, dy, c}
        _none -> {:shadow, 0.0, 0.0, 0.0, {0, 0, 0, 0}}
      end

    {r, dx, dy, c} =
      case key do
        :radius -> {round4(value), dx, dy, c}
        :dx -> {r, round4(value), dy, c}
        :dy -> {r, dx, round4(value), c}
        :color -> {r, dx, dy, value}
      end

    {[], {%{state | effect: {:shadow, r, dx, dy, c}}, s, p}}
  end

  defp transform({state, s, p}, m),
    do: {[], {%{state | transform: multiply(state.transform, m)}, s, p}}

  defp add({state, s, path}, commands), do: {[], {state, s, path ++ commands}}

  defp multiply({a, b, c, d, e, f}, {a2, b2, c2, d2, e2, f2}) do
    {a * a2 + c * b2, b * a2 + d * b2, a * c2 + c * d2, b * c2 + d * d2, a * e2 + c * f2 + e,
     b * e2 + d * f2 + f}
  end

  defp scale({a, b, c, d, _e, _f}), do: :math.sqrt(abs(a * d - b * c))

  defp draw(op, state, path, own) do
    stroke? = op == :stroke

    %{
      op: op,
      paint: if(stroke?, do: state.stroke, else: state.fill),
      alpha: round4(state.alpha * own),
      width: if(stroke?, do: round4(state.width)),
      cap: if(stroke?, do: state.cap),
      join: if(stroke?, do: state.join),
      dash: if(stroke?, do: Enum.map(state.dash, &round4/1)),
      offset: if(stroke?, do: round4(state.offset)),
      composite: state.composite,
      effect: state.effect,
      transform: state.transform |> Tuple.to_list() |> Enum.map(&round4/1),
      box: box(path),
      clips: state.clips
    }
  end

  # The path's bounds, each subpath's shapes read as a path; an ellipse by 64 samples.
  defp box(path) do
    commands =
      Enum.flat_map(path, fn
        {:rect, x, y, w, h} ->
          [{:M, x, y}, {:L, x + w, y}, {:L, x + w, y + h}, {:L, x, y + h}, :Z]

        {:circle, cx, cy, r} ->
          [{:M, cx - r, cy - r}, {:L, cx + r, cy + r}]

        {:ellipse, cx, cy, rx, ry, rot, t1, t2, ccw} ->
          ellipse(cx, cy, rx, ry, rot, t1, t2, ccw)

        other ->
          [other]
      end)

    # A canvas ellipse that opens a path opens it at its own first point; one after a
    # point is joined to it by a line, as its samples are. Any other path whose first
    # command is no move opens at the origin, as every canvas target opens it with
    # `moveTo(0, 0)` (macaw_frame#85).
    commands =
      case {path, commands} do
        {[{:ellipse, _, _, _, _, _, _, _, _} | _], [{:L, x, y} | rest]} -> [{:M, x, y} | rest]
        _ -> commands
      end

    commands =
      case Path.absolute(%Path{commands: commands}) do
        %Path{commands: absolute} -> absolute
        {:error, _} -> commands
      end

    case IRPaint.bounds(%Element{type: :path, path: %Path{commands: commands}}) do
      {x, y, w, h} -> Enum.map([x, y, w, h], &Float.round(&1 * 1.0, 1))
      _none -> nil
    end
  end

  defp ellipse(cx, cy, rx, ry, rot, t1, t2, ccw) do
    t2 = if ccw and t2 > t1, do: t2 - 2 * :math.pi(), else: t2
    t2 = if not ccw and t2 < t1, do: t2 + 2 * :math.pi(), else: t2

    for i <- 0..64 do
      t = t1 + (t2 - t1) * i / 64
      {x, y} = {rx * :math.cos(t), ry * :math.sin(t)}

      {:L, cx + x * :math.cos(rot) - y * :math.sin(rot),
       cy + x * :math.sin(rot) + y * :math.cos(rot)}
    end
  end

  defp round4(n) when is_number(n), do: Float.round(n * 1.0, 3)
end
