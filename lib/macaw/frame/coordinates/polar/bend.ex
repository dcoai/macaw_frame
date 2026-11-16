defmodule Macaw.Frame.Coordinates.Polar.Bend do
  @moduledoc false
  # The polar bend (spec/03 §7.4, visualize #391), copied from visualize's
  # `Visualize.Chart.Mark.Bend`: an element laid out in `(angle, r)`, every `x` an angle in
  # radians clockwise from 12 o'clock and every `y` a radius, bent about the center. A
  # point goes to `(r · sin a, −r · cos a)`; a straight segment is sampled at no more than
  # 2° of angle; a curve along its parameter; `Z` kept; over a categorical angle a straight
  # segment is one chord, while a horizontal run is still sampled into an arc; a `rect`
  # becomes an annular sector; a circle keeps its radius at its bent center, a text moves
  # to its bent point; a group's translate bends as a point.

  alias Macaw.Draw.IR.{Element, Path, Transform}

  @step :math.pi() / 90

  @doc false
  @spec point({number(), number()}) :: {float(), float()}
  def point({angle, r}), do: {crisp(r * :math.sin(angle)), crisp(-r * :math.cos(angle))}

  @doc false
  @spec bend(Element.t(), keyword()) :: Element.t()
  def bend(%Element{type: :group, children: children} = group, opts),
    do: %{group | children: Enum.map(children, &bend(&1, opts))} |> moved()

  def bend(%Element{type: :path, path: %Path{} = path} = element, opts),
    do: %{element | path: %{path | commands: commands(path.commands, opts)}} |> moved()

  def bend(%Element{type: :line, attrs: %{x1: x1, y1: y1, x2: x2, y2: y2}} = element, opts) do
    {mx, my} = point({x1, y1})

    %{
      element
      | type: :path,
        path: %Path{commands: [{:M, mx, my} | segment({x1, y1}, {x2, y2}, opts)]}
    }
    |> Map.update!(:attrs, &Map.drop(&1, [:x1, :y1, :x2, :y2]))
    |> moved()
  end

  def bend(%Element{type: :rect, attrs: %{x: x, y: y, width: w, height: h}} = element, _opts) do
    %{element | type: :path, path: %Path{commands: sector(x, x + w, y, y + h)}}
    |> Map.update!(:attrs, &Map.drop(&1, [:x, :y, :width, :height, :rx, :ry]))
    |> moved()
  end

  def bend(%Element{type: :circle, attrs: %{cx: cx, cy: cy} = attrs} = element, _opts) do
    {x, y} = point({cx, cy})
    %{element | attrs: %{attrs | cx: x, cy: y}} |> moved()
  end

  def bend(%Element{type: :text, attrs: %{x: x, y: y} = attrs} = element, _opts) do
    {bx, by} = point({x, y})
    %{element | attrs: %{attrs | x: bx, y: by}} |> moved()
  end

  def bend(%Element{} = element, _opts), do: moved(element)

  # A leading translate is a point of the layout: bent as one, the operations after it (a
  # symbol's glyph, its rotation or scale) kept about the bent point.
  defp moved(%Element{transform: %Transform{operations: [{:translate, x, y} | rest]}} = element)
       when is_number(x) and is_number(y) do
    {bx, by} = point({x, y})
    %{element | transform: %Transform{operations: [{:translate, bx, by} | rest]}}
  end

  defp moved(element), do: element

  defp commands(commands, opts) do
    {bent, _state} =
      Enum.flat_map_reduce(commands, {nil, nil, nil}, fn command, {current, start, control} ->
        command(command, current, start, control, opts)
      end)

    bent
  end

  defp command({:M, x, y}, _current, _start, _control, _opts) do
    {bx, by} = point({x, y})
    {[{:M, bx, by}], {{x, y}, {x, y}, nil}}
  end

  defp command({:m, dx, dy}, nil, start, control, opts),
    do: command({:M, dx, dy}, nil, start, control, opts)

  defp command({:m, dx, dy}, {cx, cy}, start, control, opts),
    do: command({:M, cx + dx, cy + dy}, {cx, cy}, start, control, opts)

  defp command({:L, x, y}, current, start, _control, opts),
    do: {segment(current || {x, y}, {x, y}, opts), {{x, y}, start, nil}}

  defp command({:l, dx, dy}, {cx, cy} = c, start, k, opts),
    do: command({:L, cx + dx, cy + dy}, c, start, k, opts)

  defp command({:H, x}, {_cx, cy} = c, start, k, opts),
    do: command({:L, x, cy}, c, start, k, Keyword.put(opts, :chords, false))

  defp command({:h, dx}, {cx, cy} = c, start, k, opts),
    do: command({:L, cx + dx, cy}, c, start, k, Keyword.put(opts, :chords, false))

  defp command({:V, y}, {cx, _cy} = c, start, k, opts),
    do: command({:L, cx, y}, c, start, k, opts)

  defp command({:v, dy}, {cx, cy} = c, start, k, opts),
    do: command({:L, cx, cy + dy}, c, start, k, opts)

  defp command({:C, x1, y1, x2, y2, x, y}, current, start, _k, _opts),
    do:
      {sampled(current, {x, y}, &cubic(current, {x1, y1}, {x2, y2}, {x, y}, &1)),
       {{x, y}, start, {x2, y2}}}

  defp command({:c, x1, y1, x2, y2, x, y}, {cx, cy} = c, start, k, opts),
    do: command({:C, cx + x1, cy + y1, cx + x2, cy + y2, cx + x, cy + y}, c, start, k, opts)

  defp command({:S, x2, y2, x, y}, c, start, k, opts) do
    {x1, y1} = reflect(k, c)
    command({:C, x1, y1, x2, y2, x, y}, c, start, k, opts)
  end

  defp command({:s, x2, y2, x, y}, {cx, cy} = c, start, k, opts),
    do: command({:S, cx + x2, cy + y2, cx + x, cy + y}, c, start, k, opts)

  defp command({:Q, x1, y1, x, y}, current, start, _k, _opts),
    do:
      {sampled(current, {x, y}, &quadratic(current, {x1, y1}, {x, y}, &1)),
       {{x, y}, start, {x1, y1}}}

  defp command({:q, x1, y1, x, y}, {cx, cy} = c, start, k, opts),
    do: command({:Q, cx + x1, cy + y1, cx + x, cy + y}, c, start, k, opts)

  defp command({:T, x, y}, c, start, k, opts) do
    {x1, y1} = reflect(k, c)
    command({:Q, x1, y1, x, y}, c, start, k, opts)
  end

  defp command({:t, x, y}, {cx, cy} = c, start, k, opts),
    do: command({:T, cx + x, cy + y}, c, start, k, opts)

  # An arc in (angle, r) is sampled as the segment it subtends.
  defp command({:A, _rx, _ry, _rot, _large, _sweep, x, y}, c, start, k, opts),
    do: command({:L, x, y}, c, start, k, opts)

  defp command({:a, rx, ry, rot, large, sweep, dx, dy}, {cx, cy} = c, start, k, opts),
    do: command({:A, rx, ry, rot, large, sweep, cx + dx, cy + dy}, c, start, k, opts)

  defp command(:Z, _current, start, _control, _opts), do: {[:Z], {start, start, nil}}
  defp command(_other, current, start, control, _opts), do: {[], {current, start, control}}

  defp segment({a0, r0}, {a1, r1}, opts) do
    n = if Keyword.get(opts, :chords, false), do: 1, else: max(1, ceil(abs(a1 - a0) / @step))

    for i <- 1..n//1 do
      t = i / n
      {x, y} = point({a0 + (a1 - a0) * t, r0 + (r1 - r0) * t})
      {:L, x, y}
    end
  end

  defp sampled({a0, _} = _current, {a1, _}, at) do
    n = max(8, ceil(abs(a1 - a0) / @step))

    for i <- 1..n//1 do
      {x, y} = point(at.(i / n))
      {:L, x, y}
    end
  end

  defp sampled(nil, end_point, _at) do
    {x, y} = point(end_point)
    [{:L, x, y}]
  end

  defp cubic({x0, y0}, {x1, y1}, {x2, y2}, {x3, y3}, t) do
    u = 1 - t

    {u * u * u * x0 + 3 * u * u * t * x1 + 3 * u * t * t * x2 + t * t * t * x3,
     u * u * u * y0 + 3 * u * u * t * y1 + 3 * u * t * t * y2 + t * t * t * y3}
  end

  defp quadratic({x0, y0}, {x1, y1}, {x2, y2}, t) do
    u = 1 - t
    {u * u * x0 + 2 * u * t * x1 + t * t * x2, u * u * y0 + 2 * u * t * y1 + t * t * y2}
  end

  defp reflect(nil, current), do: current
  defp reflect({px, py}, {cx, cy}), do: {2 * cx - px, 2 * cy - py}

  # An annular sector from the angles `a0..a1` between the radii `r0..r1`: the outer arc
  # forward, the inner arc back, closed; a wedge to the center when the inner radius is 0.
  @doc false
  @spec sector(number(), number(), number(), number()) :: [tuple() | :Z]
  def sector(a0, a1, r0, r1) do
    {inner, outer} = {min(r0, r1), max(r0, r1)}
    {from, to} = {min(a0, a1), max(a0, a1)}
    large = if to - from > :math.pi(), do: 1, else: 0
    {ox0, oy0} = point({from, outer})
    {ox1, oy1} = point({to, outer})
    outer_arc = [{:M, ox0, oy0}, {:A, outer, outer, 0, large, 1, ox1, oy1}]

    inner_arc =
      if inner == 0 do
        [{:L, 0, 0}]
      else
        {ix1, iy1} = point({to, inner})
        {ix0, iy0} = point({from, inner})
        [{:L, ix1, iy1}, {:A, inner, inner, 0, large, 0, ix0, iy0}]
      end

    outer_arc ++ inner_arc ++ [:Z]
  end

  @doc false
  # Six decimals, negative zero folded (visualize D-6).
  @spec crisp(number()) :: float()
  def crisp(x) do
    case Float.round(x * 1.0, 6) do
      r when r == 0 -> 0.0
      r -> r
    end
  end
end
