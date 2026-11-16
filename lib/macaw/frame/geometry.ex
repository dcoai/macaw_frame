defmodule Macaw.Frame.Geometry do
  @moduledoc false
  # The geometry the frame's clip, cull, hit index and bend read of scene elements: a
  # path's commands made absolute, an element's box, and a node's transform as a matrix.
  # The scene's own (`Macaw.Draw.IR.Path.absolute/1`, a paint's bounds) joins the IR with
  # proposal #7; until then these read the IR core as it is.

  alias Macaw.Draw.IR.{Element, Path, Transform}

  @typedoc "A box: `{x, y, width, height}`."
  @type box :: {number(), number(), number(), number()}
  @typedoc "An affine matrix `{a, b, c, d, e, f}`, as SVG's."
  @type matrix :: {number(), number(), number(), number(), number(), number()}

  @identity {1, 0, 0, 1, 0, 0}

  @doc false
  @spec identity() :: matrix()
  def identity, do: @identity

  @doc false
  # Every command absolute and explicit: `M`, `L`, `C`, `Q`, `A` and `Z`.
  @spec absolute([Path.command()]) :: [tuple() | :Z]
  def absolute(commands) do
    {out, _state} =
      Enum.flat_map_reduce(commands, {{0, 0}, {0, 0}, nil}, fn command,
                                                               {current, start, control} ->
        step(command, current, start, control)
      end)

    out
  end

  defp step({:M, x, y}, _c, _s, _k), do: {[{:M, x, y}], {{x, y}, {x, y}, nil}}
  defp step({:m, dx, dy}, {cx, cy}, _s, _k), do: step({:M, cx + dx, cy + dy}, nil, nil, nil)
  defp step({:L, x, y}, _c, s, _k), do: {[{:L, x, y}], {{x, y}, s, nil}}
  defp step({:l, dx, dy}, {cx, cy}, s, k), do: step({:L, cx + dx, cy + dy}, {cx, cy}, s, k)
  defp step({:H, x}, {_cx, cy} = c, s, k), do: step({:L, x, cy}, c, s, k)
  defp step({:h, dx}, {cx, cy} = c, s, k), do: step({:L, cx + dx, cy}, c, s, k)
  defp step({:V, y}, {cx, _cy} = c, s, k), do: step({:L, cx, y}, c, s, k)
  defp step({:v, dy}, {cx, cy} = c, s, k), do: step({:L, cx, cy + dy}, c, s, k)

  defp step({:C, x1, y1, x2, y2, x, y}, _c, s, _k),
    do: {[{:C, x1, y1, x2, y2, x, y}], {{x, y}, s, {x2, y2}}}

  defp step({:c, x1, y1, x2, y2, x, y}, {cx, cy} = c, s, k),
    do: step({:C, cx + x1, cy + y1, cx + x2, cy + y2, cx + x, cy + y}, c, s, k)

  defp step({:S, x2, y2, x, y}, c, s, k) do
    {x1, y1} = reflect(k, c)
    step({:C, x1, y1, x2, y2, x, y}, c, s, k)
  end

  defp step({:s, x2, y2, x, y}, {cx, cy} = c, s, k),
    do: step({:S, cx + x2, cy + y2, cx + x, cy + y}, c, s, k)

  defp step({:Q, x1, y1, x, y}, _c, s, _k), do: {[{:Q, x1, y1, x, y}], {{x, y}, s, {x1, y1}}}

  defp step({:q, x1, y1, x, y}, {cx, cy} = c, s, k),
    do: step({:Q, cx + x1, cy + y1, cx + x, cy + y}, c, s, k)

  defp step({:T, x, y}, c, s, k) do
    {x1, y1} = reflect(k, c)
    step({:Q, x1, y1, x, y}, c, s, k)
  end

  defp step({:t, x, y}, {cx, cy} = c, s, k), do: step({:T, cx + x, cy + y}, c, s, k)

  defp step({:A, rx, ry, r, l, w, x, y}, _c, s, _k),
    do: {[{:A, rx, ry, r, l, w, x, y}], {{x, y}, s, nil}}

  defp step({:a, rx, ry, r, l, w, dx, dy}, {cx, cy} = c, s, k),
    do: step({:A, rx, ry, r, l, w, cx + dx, cy + dy}, c, s, k)

  defp step(:Z, _c, s, _k), do: {[:Z], {s, s, nil}}
  defp step(_other, c, s, k), do: {[], {c, s, k}}

  defp reflect(nil, current), do: current
  defp reflect({px, py}, {cx, cy}), do: {2 * cx - px, 2 * cy - py}

  @doc false
  # The points a path's box is taken over: every end and control point, and an arc's ends
  # widened by its radii (a box that holds the arc).
  @spec points([tuple() | :Z]) :: [{number(), number()}]
  def points(commands) do
    {points, _current} =
      Enum.flat_map_reduce(absolute(commands), nil, fn
        {:M, x, y}, _c -> {[{x, y}], {x, y}}
        {:L, x, y}, _c -> {[{x, y}], {x, y}}
        {:C, x1, y1, x2, y2, x, y}, _c -> {[{x1, y1}, {x2, y2}, {x, y}], {x, y}}
        {:Q, x1, y1, x, y}, _c -> {[{x1, y1}, {x, y}], {x, y}}
        {:A, rx, ry, _r, _l, _w, x, y}, c -> {arc_box(c, {x, y}, max(abs(rx), abs(ry))), {x, y}}
        :Z, c -> {[], c}
      end)

    Enum.filter(points, fn {x, y} -> is_number(x) and is_number(y) end)
  end

  defp arc_box(nil, {x, y}, r), do: [{x - r, y - r}, {x + r, y + r}]

  defp arc_box({x0, y0}, {x, y}, r),
    do: [{min(x0, x) - r, min(y0, y) - r}, {max(x0, x) + r, max(y0, y) + r}]

  @doc false
  # An element's box in its own units, `nil` for one with no bounded geometry.
  @spec bounds(Element.t()) :: box() | nil
  def bounds(%Element{type: :rect, attrs: %{x: x, y: y, width: w, height: h}})
      when is_number(x) and is_number(y) and is_number(w) and is_number(h),
      do: {min(x, x + w), min(y, y + h), abs(w), abs(h)}

  def bounds(%Element{type: :circle, attrs: %{cx: cx, cy: cy, r: r}})
      when is_number(cx) and is_number(cy) and is_number(r),
      do: {cx - r, cy - r, 2 * r, 2 * r}

  def bounds(%Element{type: :line, attrs: %{x1: x1, y1: y1, x2: x2, y2: y2}})
      when is_number(x1) and is_number(y1) and is_number(x2) and is_number(y2),
      do: bounding([{x1, y1}, {x2, y2}])

  def bounds(%Element{type: :path, path: %Path{commands: commands}}) do
    case points(commands) do
      [] -> nil
      points -> bounding(points)
    end
  end

  def bounds(_element), do: nil

  @doc false
  @spec bounding([{number(), number()}]) :: box()
  def bounding(points) do
    {xs, ys} = Enum.unzip(points)
    {x0, x1} = Enum.min_max(xs)
    {y0, y1} = Enum.min_max(ys)
    {x0, y0, x1 - x0, y1 - y0}
  end

  @doc false
  @spec corners(box()) :: [{number(), number()}]
  def corners({x, y, w, h}), do: [{x, y}, {x + w, y}, {x, y + h}, {x + w, y + h}]

  @doc false
  # A node's transform composed onto `m`: `:error` for one this reads no matrix of.
  @spec compose(matrix(), term()) :: {:ok, matrix()} | :error
  def compose(m, nil), do: {:ok, m}

  def compose(m, %Transform{} = transform) do
    case Transform.to_matrix(transform) do
      {:error, _faults} -> :error
      t -> {:ok, Transform.multiply(m, t)}
    end
  end

  def compose(_m, _transform), do: :error

  @doc false
  @spec apply_point(matrix(), {number(), number()}) :: {number(), number()}
  def apply_point(m, point), do: Transform.apply_matrix(m, point)

  @doc false
  # A box carried through a matrix: the box of its corners.
  @spec transform_box(box(), matrix()) :: box()
  def transform_box(box, m), do: box |> corners() |> Enum.map(&apply_point(m, &1)) |> bounding()
end
