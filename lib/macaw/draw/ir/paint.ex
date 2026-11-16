defmodule Macaw.Draw.IR.Paint do
  @moduledoc """
  A paint that is not one color (spec/10 §1.4), copied from visualize's
  `Visualize.IR.Paint`: the value of a node's `:fill` or `:stroke` when it is a gradient
  or a hatch (visualize spec/02 §2.1, #652, D-175).

  `%Macaw.Draw.IR.Paint{id, type, geometry, stops, color, background}`: a `:linear`
  gradient (`%{x1, y1, x2, y2}` in box units, `0` to `1` across the node's bounding box),
  a `:radial` one (`%{cx, cy, r}`, focused at its center), or a `:hatch`
  (`%{pattern, angle, spacing, width}` in user units, `pattern` `:lines`, `:crosshatch` or
  `:dots`, drawn in `color` over `background`, `nil` for none). A gradient's `stops` are
  `{at, color, opacity}` in `at` order; every color is a `%Macaw.Layers.Color{}` or a
  string the theme resolved (macaw_layers 04), written by `Macaw.Layers.Color.to_css/1`
  where a target writes text.

      iex> paint = %Macaw.Draw.IR.Paint{id: "fade", type: :linear,
      ...>   geometry: %{x1: 0.5, y1: 0.0, x2: 0.5, y2: 1.0},
      ...>   stops: [{0.0, "#3b6fa8", 0.8}, {1.0, "#3b6fa8", 0.1}]}
      iex> Macaw.Draw.IR.Paint.url(paint)
      "url(#fade)"
  """

  alias Macaw.Draw.IR.{Arc, Element, Path}
  alias Macaw.Draw.Scale.Check
  alias Macaw.Layers.Color

  @enforce_keys [:id, :type, :geometry]
  defstruct [:id, :type, :geometry, stops: [], color: nil, background: nil]

  @typedoc "A gradient stop: where it is, `0` to `1`, its color and its opacity."
  @type stop :: {number(), Color.t() | String.t(), number()}

  @type t :: %__MODULE__{
          id: String.t(),
          type: :linear | :radial | :hatch,
          geometry: %{atom() => number() | atom()},
          stops: [stop()],
          color: Color.t() | String.t() | nil,
          background: Color.t() | String.t() | nil
        }

  @typedoc "A box `{x, y, width, height}` in a node's user units."
  @type box :: {number(), number(), number(), number()}

  @typedoc "A refusal: faults with their paths."
  @type error :: {:error, [Macaw.Layers.Fault.t()]}

  @doc "What SVG writes for the paint: `url(#<id>)`."
  @spec url(t()) :: String.t() | error
  def url(%__MODULE__{id: id}) when is_binary(id), do: "url(##{id})"
  def url(_paint), do: Check.bad(:paint)

  @doc """
  The definition the paint's id names (spec/10 §1.4): a `:linear_gradient` or
  `:radial_gradient` with `gradientUnits="objectBoundingBox"` and one `:stop` per stop,
  or, for a hatch, its `:pattern` tile in `userSpaceOnUse` units, its spacing square,
  turned by its angle, holding its background and, centered, its line, its two lines or
  its dot (visualize spec/14 §2.7, #673). A paint whose geometry lacks a key its type
  reads is `{[:geometry], {:missing, key}}`.

      iex> paint = %Macaw.Draw.IR.Paint{id: "h", type: :hatch, color: "#333",
      ...>   geometry: %{pattern: :lines, angle: 45, spacing: 6, width: 1}}
      iex> %{type: :pattern, attrs: attrs} = Macaw.Draw.IR.Paint.definition(paint)
      iex> {attrs.pattern_units, attrs.pattern_transform}
      {"userSpaceOnUse", "rotate(45)"}
  """
  @spec definition(t()) :: Element.t() | error
  def definition(%__MODULE__{id: id, type: :linear, geometry: g} = paint) when is_binary(id) do
    with :ok <- keys(g, [:x1, :y1, :x2, :y2]) do
      id
      |> Element.linear_gradient(x1: g.x1, y1: g.y1, x2: g.x2, y2: g.y2, stops: stops(paint))
      |> Element.set_attrs(%{gradient_units: "objectBoundingBox"})
    end
  end

  def definition(%__MODULE__{id: id, type: :radial, geometry: g} = paint) when is_binary(id) do
    with :ok <- keys(g, [:cx, :cy, :r]) do
      id
      |> Element.radial_gradient(
        cx: g.cx,
        cy: g.cy,
        r: g.r,
        fx: g.cx,
        fy: g.cy,
        stops: stops(paint)
      )
      |> Element.set_attrs(%{gradient_units: "objectBoundingBox"})
    end
  end

  def definition(%__MODULE__{id: id, type: :hatch, geometry: g} = paint) when is_binary(id) do
    with :ok <- keys(g, [:pattern, :angle, :spacing, :width]),
         :ok <- hatch_numbers(g) do
      hatch(id, g, paint)
    end
  end

  def definition(%__MODULE__{type: type, id: id}) when is_binary(id),
    do: {:error, [{[:type], {:unknown, :paint, inspect(type)}}]}

  def definition(_paint), do: Check.bad(:paint)

  defp hatch(id, g, paint) do
    s = g.spacing
    half = s / 2
    ink = %{stroke: paint.color, stroke_width: g.width, fill: :none}

    ground =
      if paint.background, do: [Element.rect(0, 0, s, s, %{fill: paint.background})], else: []

    across = Element.line(0, half, s, half, ink)
    down = Element.line(half, 0, half, s, ink)

    marks =
      case g.pattern do
        :crosshatch -> [across, down]
        :dots -> [Element.circle(half, half, g.width, %{fill: paint.color})]
        _lines -> [across]
      end

    Element.new(:pattern,
      attrs: %{
        id: id,
        pattern_units: "userSpaceOnUse",
        width: s,
        height: s,
        pattern_transform: "rotate(#{Path.format_number(g.angle)})"
      },
      children: ground ++ marks
    )
  end

  defp keys(g, keys) when is_map(g) do
    case Enum.find(keys, &(not Map.has_key?(g, &1))) do
      nil -> :ok
      key -> {:error, [{[:geometry], {:missing, key}}]}
    end
  end

  defp keys(_g, _keys), do: {:error, [{[:geometry], {:type, :map}}]}

  defp hatch_numbers(%{spacing: s, width: w, angle: a})
       when is_number(s) and is_number(w) and is_number(a),
       do: :ok

  defp hatch_numbers(_g), do: {:error, [{[:geometry], {:type, :number}}]}

  defp stops(%__MODULE__{stops: stops}) when is_list(stops) do
    for {at, color, opacity} <- stops,
        is_number(at),
        do: Element.stop("#{round(at * 100)}%", color, opacity: opacity)
  end

  defp stops(_paint), do: []

  # -- bounds -----------------------------------------------------------------------------

  @doc """
  The tight bounding box `{x, y, width, height}` of a geometric node in its own user units
  (spec/10 §1.4): a path's curves and arcs by their extremes, never their control points,
  what SVG's `objectBoundingBox` is measured over. `nil` for a node without geometry, a
  shape with no points, or one whose geometry is not numbers.

      iex> Macaw.Draw.IR.Paint.bounds(Macaw.Draw.IR.Element.circle(10, 20, 5))
      {5, 15, 10, 10}
  """
  @spec bounds(Element.t()) :: box() | nil | error
  def bounds(%Element{type: :rect, attrs: %{x: x, y: y, width: w, height: h}})
      when is_number(x) and is_number(y) and is_number(w) and is_number(h),
      do: {min(x, x + w), min(y, y + h), abs(w), abs(h)}

  def bounds(%Element{type: :circle, attrs: %{cx: cx, cy: cy, r: r}})
      when is_number(cx) and is_number(cy) and is_number(r),
      do: {cx - r, cy - r, 2 * r, 2 * r}

  def bounds(%Element{type: :ellipse, attrs: %{cx: cx, cy: cy, rx: rx, ry: ry}})
      when is_number(cx) and is_number(cy) and is_number(rx) and is_number(ry),
      do: {cx - rx, cy - ry, 2 * rx, 2 * ry}

  def bounds(%Element{type: :line, attrs: %{x1: x1, y1: y1, x2: x2, y2: y2}})
      when is_number(x1) and is_number(y1) and is_number(x2) and is_number(y2),
      do: box([{x1, y1}, {x2, y2}])

  def bounds(%Element{type: type, attrs: %{points: points}})
      when type in [:polyline, :polygon] and is_list(points) do
    if Enum.all?(points, &match?({x, y} when is_number(x) and is_number(y), &1)),
      do: box(points)
  end

  def bounds(%Element{type: :path, path: %Path{} = path}) do
    case Path.absolute(path) do
      %Path{commands: commands} -> commands |> points() |> box()
      {:error, _faults} -> nil
    end
  end

  def bounds(%Element{}), do: nil
  def bounds(_node), do: Check.bad(:element)

  defp box([]), do: nil

  defp box(points) do
    {xs, ys} = Enum.unzip(points)
    {x0, x1} = Enum.min_max(xs)
    {y0, y1} = Enum.min_max(ys)
    {x0, y0, x1 - x0, y1 - y0}
  end

  # The points that bound a path: every end point, and each curve's and arc's extremes.
  defp points(commands) do
    {points, _} =
      Enum.flat_map_reduce(commands, {{0, 0}, {0, 0}}, fn
        {:M, x, y}, _ ->
          {[{x, y}], {{x, y}, {x, y}}}

        {:L, x, y}, {cur, start} ->
          {[cur, {x, y}], {{x, y}, start}}

        {:C, x1, y1, x2, y2, x, y}, {cur, start} ->
          {cubic(cur, {x1, y1}, {x2, y2}, {x, y}), {{x, y}, start}}

        {:Q, x1, y1, x, y}, {cur, start} ->
          {quadratic(cur, {x1, y1}, {x, y}), {{x, y}, start}}

        {:A, rx, ry, rot, large, sweep, x, y}, {cur, start} ->
          {arc(cur, {x, y}, rx, ry, rot, large, sweep), {{x, y}, start}}

        :Z, {_cur, start} ->
          {[], {start, start}}
      end)

    points
  end

  # A cubic's end points and its points where either coordinate's derivative is zero.
  defp cubic(p0, p1, p2, p3) do
    ts =
      Enum.flat_map([&elem(&1, 0), &elem(&1, 1)], fn c ->
        {a, b, d, e} = {c.(p0), c.(p1), c.(p2), c.(p3)}
        roots(3 * (-a + 3 * b - 3 * d + e), 6 * (a - 2 * b + d), 3 * (b - a))
      end)

    [p0, p3 | for(t <- ts, t > 0 and t < 1, do: bezier3(p0, p1, p2, p3, t))]
  end

  defp quadratic({x0, y0} = p0, {x1, y1} = p1, {x2, y2} = p2) do
    ts =
      for {a, b, c} <- [{x0, x1, x2}, {y0, y1, y2}],
          a - 2 * b + c != 0,
          do: (a - b) / (a - 2 * b + c)

    [p0, p2 | for(t <- ts, t > 0 and t < 1, do: bezier2(p0, p1, p2, t))]
  end

  # The real roots of `a·t² + b·t + c` (a linear one when `a` is zero).
  defp roots(a, b, c) when a == 0, do: if(b == 0, do: [], else: [-c / b])

  defp roots(a, b, c) do
    disc = b * b - 4 * a * c

    if disc < 0,
      do: [],
      else: [(-b + :math.sqrt(disc)) / (2 * a), (-b - :math.sqrt(disc)) / (2 * a)]
  end

  defp bezier3({x0, y0}, {x1, y1}, {x2, y2}, {x3, y3}, t) do
    s = 1 - t
    {a, b, c, d} = {s * s * s, 3 * s * s * t, 3 * s * t * t, t * t * t}
    {a * x0 + b * x1 + c * x2 + d * x3, a * y0 + b * y1 + c * y2 + d * y3}
  end

  defp bezier2({x0, y0}, {x1, y1}, {x2, y2}, t) do
    s = 1 - t
    {s * s * x0 + 2 * s * t * x1 + t * t * x2, s * s * y0 + 2 * s * t * y1 + t * t * y2}
  end

  # An arc by the canvas ellipse it is (`Macaw.Draw.IR.Arc`): its end points and the
  # angles where x or y is extreme that its sweep passes.
  defp arc(from, to, rx, ry, rot, large, sweep) do
    case Arc.to_command(from, to, rx, ry, rot, large, sweep) do
      [{:ellipse, [cx, cy, erx, ery, phi, t1, t2, _ccw]}] ->
        {lo, hi} = {min(t1, t2), max(t1, t2)}
        {cos, sin} = {:math.cos(phi), :math.sin(phi)}
        tx = :math.atan2(-ery * sin, erx * cos)
        ty = :math.atan2(ery * cos, erx * sin)

        extremes =
          for base <- [tx, tx + :math.pi(), ty, ty + :math.pi()],
              k <- -2..2,
              t = base + 2 * k * :math.pi(),
              t > lo and t < hi,
              do:
                {cx + erx * cos * :math.cos(t) - ery * sin * :math.sin(t),
                 cy + erx * sin * :math.cos(t) + ery * cos * :math.sin(t)}

        [from, to | extremes]

      _line_or_nothing ->
        [from, to]
    end
  end
end
