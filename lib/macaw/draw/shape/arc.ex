defmodule Macaw.Draw.Shape.Arc do
  @moduledoc """
  An annular sector, d3-shape's `arc` (spec/07 §6), copied from visualize's
  `Visualize.Shape.Arc`.

  Every parameter is an accessor evaluated against one datum (§1.1). Radii are user units;
  angles are radians clockwise from 12 o'clock. The path is about the origin; callers
  translate it. `pad_angle` narrows the sector at `pad_radius` (`√(r0² + r1²)` when
  `nil`), and `corner_radius` rounds its four corners with tangent arcs.

      iex> alias Macaw.Draw.Shape.Arc
      iex> Arc.new() |> Arc.inner_radius(50) |> Arc.generate(%{start_angle: 0, end_angle: :math.pi() / 2})
      "M0,-100A100,100,0,0,1,100,0L50,0A50,50,0,0,0,0,-50Z"

  `new/0` reads the datum's `:start_angle` (`0` when absent) and `:end_angle` (`2π` when
  absent), so a `Macaw.Draw.Shape.Pie` arc datum is consumed directly. A zero outer radius
  or extent, and a radius or angle that is not a number, is the empty path: nothing to
  draw.
  """

  alias Macaw.Draw.IR.Path
  alias Macaw.Draw.Scale.Check
  alias Macaw.Draw.Shape.Accessor

  defstruct inner_radius: 0,
            outer_radius: nil,
            corner_radius: 0,
            start_angle: nil,
            end_angle: nil,
            pad_angle: 0,
            pad_radius: nil

  @type accessor :: (term() -> term()) | atom() | String.t() | number()
  @type t :: %__MODULE__{
          inner_radius: (term() -> term()) | number(),
          outer_radius: (term() -> term()) | nil,
          corner_radius: (term() -> term()) | number(),
          start_angle: (term() -> term()) | nil,
          end_angle: (term() -> term()) | nil,
          pad_angle: (term() -> term()) | number(),
          pad_radius: (term() -> term()) | nil
        }
  @typedoc "A refusal: faults with their paths."
  @type error :: {:error, [Macaw.Layers.Fault.t()]}

  @pi :math.pi()
  @half_pi :math.pi() / 2
  @tau 2 * :math.pi()
  # d3-shape's tolerance for the sector geometry.
  @epsilon 1.0e-12
  # d3-path's tolerance for "the pen is already there" and "this arc is a full circle".
  @path_epsilon 1.0e-6

  @doc "An arc of outer radius 100, its angles read from the datum."
  @spec new() :: t()
  def new do
    %__MODULE__{
      inner_radius: fn _d -> 0 end,
      outer_radius: fn _d -> 100 end,
      corner_radius: fn _d -> 0 end,
      start_angle: &__MODULE__.start_of/1,
      end_angle: &__MODULE__.end_of/1,
      pad_angle: fn _d -> 0 end
    }
  end

  @doc false
  # The default angles: a datum's `:start_angle` and `:end_angle`, `0` and `2π` when absent.
  @spec start_of(term()) :: term()
  def start_of(%{start_angle: a}), do: a
  def start_of(_d), do: 0

  @doc false
  @spec end_of(term()) :: term()
  def end_of(%{end_angle: a}), do: a
  def end_of(_d), do: @tau

  for key <- [:inner_radius, :outer_radius, :corner_radius, :start_angle, :end_angle, :pad_angle] do
    @doc "Sets the `#{key}` accessor: a function, a field, or a number."
    @spec unquote(key)(t(), accessor()) :: t() | error
    def unquote(key)(%__MODULE__{} = arc, accessor), do: Accessor.put(arc, unquote(key), accessor)
    def unquote(key)(_arc, _accessor), do: Check.bad(:arc)
  end

  @doc """
  Sets the radius at which the pad angle is measured: the linear gap is
  `pad_radius · pad_angle` on both rings. `nil` restores `√(r0² + r1²)`.
  """
  @spec pad_radius(t(), accessor() | nil) :: t() | error
  def pad_radius(%__MODULE__{} = arc, radius), do: Accessor.put_or_clear(arc, :pad_radius, radius)
  def pad_radius(_arc, _radius), do: Check.bad(:arc)

  @doc "The SVG path data of a datum's arc."
  @spec generate(t(), term()) :: String.t() | error
  def generate(arc, datum) do
    with %Path{} = path <- generate_path(arc, datum), do: Path.to_string(path)
  end

  @doc "The `Macaw.Draw.IR.Path` of a datum's arc (§6.2)."
  @spec generate_path(t(), term()) :: Path.t() | error
  def generate_path(%__MODULE__{} = arc, datum) do
    case read(arc, datum) do
      {r0, r1, a0, a1} -> geometry(arc, datum, r0, r1, a0 - @half_pi, a1 - @half_pi)
      nil -> Path.new()
    end
  end

  def generate_path(_arc, _datum), do: Check.bad(:arc)

  @doc "The `{inner, outer}` radii the accessors give for a datum; `nil` where one is no number."
  @spec radii(t(), term()) :: {number() | nil, number() | nil} | error
  def radii(%__MODULE__{} = arc, datum),
    do: {Accessor.read(arc.inner_radius, datum), Accessor.read(arc.outer_radius, datum)}

  def radii(_arc, _datum), do: Check.bad(:arc)

  @doc "The `{start, end}` angles the accessors give for a datum; `nil` where one is no number."
  @spec angles(t(), term()) :: {number() | nil, number() | nil} | error
  def angles(%__MODULE__{} = arc, datum),
    do: {Accessor.read(arc.start_angle, datum), Accessor.read(arc.end_angle, datum)}

  def angles(_arc, _datum), do: Check.bad(:arc)

  @doc """
  `{x, y}` at mid-radius and mid-angle; padding and corners do not move it. `nil` when a
  radius or angle is no number.
  """
  @spec centroid(t(), term()) :: {float(), float()} | nil | error
  def centroid(%__MODULE__{} = arc, datum) do
    case read(arc, datum) do
      {r0, r1, a0, a1} ->
        r = (r0 + r1) / 2
        a = (a0 + a1) / 2 - @half_pi
        {r * :math.cos(a), r * :math.sin(a)}

      nil ->
        nil
    end
  end

  def centroid(_arc, _datum), do: Check.bad(:arc)

  defp read(arc, datum) do
    case {Accessor.read(arc.inner_radius, datum), Accessor.read(arc.outer_radius, datum),
          Accessor.read(arc.start_angle, datum), Accessor.read(arc.end_angle, datum)} do
      {r0, r1, a0, a1} = read
      when is_number(r0) and is_number(r1) and is_number(a0) and is_number(a1) ->
        read

      _undefined ->
        nil
    end
  end

  defp geometry(arc, datum, r0, r1, a0, a1) do
    da = abs(a1 - a0)
    cw = a1 > a0
    # The outer radius is the larger one whichever way the caller named them.
    {r0, r1} = if r1 < r0, do: {r1, r0}, else: {r0, r1}

    cond do
      r1 <= @epsilon or da <= @epsilon ->
        Path.new()

      da > @tau - @epsilon ->
        [{:M, r1 * :math.cos(a0), r1 * :math.sin(a0)}]
        |> arc(0, 0, r1, a0, a1, not cw)
        |> inner_ring(r0, a0, a1, cw)
        |> finish()

      true ->
        sector(arc, datum, r0, r1, a0, a1, da, cw)
    end
  end

  # The commands are collected in reverse, so the pen is the head, and turned once.
  defp finish(reversed), do: Path.from_commands(Enum.reverse([:Z | reversed]))

  defp inner_ring(commands, r0, a0, a1, cw) when r0 > @epsilon do
    [{:M, r0 * :math.cos(a1), r0 * :math.sin(a1)} | commands]
    |> arc(0, 0, r0, a1, a0, cw)
  end

  defp inner_ring(commands, _r0, _a0, _a1, _cw), do: commands

  # d3-shape's sector branch. `a01`/`a11` are the outer ring's start and end after padding,
  # `a00`/`a10` the inner ring's; `x01,y01` is the outer start, `x11,y11` the outer end,
  # `x10,y10` the inner end, `x00,y00` the inner start.
  defp sector(arc, datum, r0, r1, a0, a1, da, cw) do
    ap = number(arc.pad_angle, datum) / 2
    rp = pad_radius_for(arc, datum, ap, r0, r1)
    rc = min(abs(r1 - r0) / 2, number(arc.corner_radius, datum))

    {a00, a10, da0} = padded(a0, a1, da, rp, r0, ap, cw)
    {a01, a11, da1} = padded(a0, a1, da, rp, r1, ap, cw)

    p01 = polar(r1, a01)
    p11 = polar(r1, a11)
    p00 = polar(r0, a00)
    p10 = polar(r0, a10)

    {rc0, rc1} = restrict_corners(rc, da, r0, r1, p01, p00, p11, p10)

    []
    |> outer_edge(da1, rc, rc1, cw, r1, p00, p01, p11, p10, a01, a11)
    |> inner_edge(r0, da0, rc, rc0, cw, p00, p01, p11, p10, a00, a10)
    |> finish()
  end

  # A padding or corner accessor that answers no number reads as 0.
  defp number(accessor, datum), do: Accessor.read(accessor, datum) || 0

  defp pad_radius_for(_arc, _datum, ap, _r0, _r1) when ap <= @epsilon, do: 0
  defp pad_radius_for(%{pad_radius: nil}, _datum, _ap, r0, r1), do: :math.sqrt(r0 * r0 + r1 * r1)
  defp pad_radius_for(%{pad_radius: rp}, datum, _ap, _r0, _r1), do: number(rp, datum)

  # One ring's angles after padding: each end moves inward by `asin(rp / r · sin(ap))`, and
  # a ring the pad would swallow collapses to the sector's mid-angle. d3 reaches the
  # collapse through NaN (`rp / 0`, `asin(> 1)`); here those are explicit.
  defp padded(a0, a1, da, rp, _r, _ap, _cw) when rp <= @epsilon, do: {a0, a1, da}

  defp padded(a0, a1, da, rp, r, ap, cw) do
    s = if r > @epsilon, do: rp / r * :math.sin(ap), else: nil
    p = if s != nil and s >= -1 and s <= 1, do: :math.asin(s), else: nil

    if p != nil and da - p * 2 > @epsilon do
      p = if cw, do: p, else: -p
      {a0 + p, a1 - p, da - p * 2}
    else
      mid = (a0 + a1) / 2
      {mid, mid, 0}
    end
  end

  # d3 limits the corner radius by the sector's own geometry when it spans less than a
  # half-turn: the corners must not cross the line through the edges' intersection.
  defp restrict_corners(rc, _da, _r0, _r1, _p01, _p00, _p11, _p10) when rc <= @epsilon,
    do: {rc, rc}

  defp restrict_corners(rc, da, _r0, _r1, _p01, _p00, _p11, _p10) when da >= @pi, do: {rc, rc}

  defp restrict_corners(rc, _da, r0, r1, {x01, y01}, {x00, y00}, {x11, y11}, {x10, y10}) do
    with {ocx, ocy} <- intersect(x01, y01, x00, y00, x11, y11, x10, y10),
         ax = x01 - ocx,
         ay = y01 - ocy,
         bx = x11 - ocx,
         by = y11 - ocy,
         lengths when lengths > 0 <- :math.sqrt(ax * ax + ay * ay) * :math.sqrt(bx * bx + by * by),
         half = :math.sin(:math.acos(clamp_unit((ax * bx + ay * by) / lengths)) / 2),
         true <- half > 0 and half < 1 do
      kc = 1 / half
      lc = :math.sqrt(ocx * ocx + ocy * ocy)
      {min(rc, (r0 - lc) / (kc - 1)), min(rc, (r1 - lc) / (kc + 1))}
    else
      _parallel -> {0, 0}
    end
  end

  defp clamp_unit(v), do: v |> max(-1.0) |> min(1.0)

  # The sector collapsed to a line.
  defp outer_edge(commands, da1, _rc, _rc1, _cw, _r1, _p00, {x01, y01}, _p11, _p10, _a01, _a11)
       when da1 <= @epsilon,
       do: [{:M, x01, y01} | commands]

  defp outer_edge(
         commands,
         _da1,
         rc,
         rc1,
         cw,
         r1,
         {x00, y00},
         {x01, y01},
         {x11, y11},
         {x10, y10},
         _,
         _
       )
       when rc1 > @epsilon do
    t0 = corner_tangents(x00, y00, x01, y01, r1, rc1, cw)
    t1 = corner_tangents(x11, y11, x10, y10, r1, rc1, cw)
    commands = [{:M, t0.cx + t0.x01, t0.cy + t0.y01} | commands]

    if rc1 < rc do
      # The two corners have merged into one arc.
      arc(commands, t0.cx, t0.cy, rc1, atan2(t0.y01, t0.x01), atan2(t1.y01, t1.x01), not cw)
    else
      commands
      |> arc(t0.cx, t0.cy, rc1, atan2(t0.y01, t0.x01), atan2(t0.y11, t0.x11), not cw)
      |> arc(
        0,
        0,
        r1,
        atan2(t0.cy + t0.y11, t0.cx + t0.x11),
        atan2(t1.cy + t1.y11, t1.cx + t1.x11),
        not cw
      )
      |> arc(t1.cx, t1.cy, rc1, atan2(t1.y11, t1.x11), atan2(t1.y01, t1.x01), not cw)
    end
  end

  defp outer_edge(commands, _da1, _rc, _rc1, cw, r1, _p00, {x01, y01}, _p11, _p10, a01, a11),
    do: arc([{:M, x01, y01} | commands], 0, 0, r1, a01, a11, not cw)

  # No inner ring (a circular sector), or an annular sector collapsed by padding.
  defp inner_edge(commands, r0, da0, _rc, _rc0, _cw, _p00, _p01, _p11, {x10, y10}, _a00, _a10)
       when r0 <= @epsilon or da0 <= @epsilon,
       do: [{:L, x10, y10} | commands]

  defp inner_edge(
         commands,
         r0,
         _da0,
         rc,
         rc0,
         cw,
         {x00, y00},
         {x01, y01},
         {x11, y11},
         {x10, y10},
         _,
         _
       )
       when rc0 > @epsilon do
    t0 = corner_tangents(x10, y10, x11, y11, r0, -rc0, cw)
    t1 = corner_tangents(x01, y01, x00, y00, r0, -rc0, cw)
    commands = [{:L, t0.cx + t0.x01, t0.cy + t0.y01} | commands]

    if rc0 < rc do
      arc(commands, t0.cx, t0.cy, rc0, atan2(t0.y01, t0.x01), atan2(t1.y01, t1.x01), not cw)
    else
      commands
      |> arc(t0.cx, t0.cy, rc0, atan2(t0.y01, t0.x01), atan2(t0.y11, t0.x11), not cw)
      |> arc(
        0,
        0,
        r0,
        atan2(t0.cy + t0.y11, t0.cx + t0.x11),
        atan2(t1.cy + t1.y11, t1.cx + t1.x11),
        cw
      )
      |> arc(t1.cx, t1.cy, rc0, atan2(t1.y11, t1.x11), atan2(t1.y01, t1.x01), not cw)
    end
  end

  defp inner_edge(commands, r0, _da0, _rc, _rc0, cw, _p00, _p01, _p11, _p10, a00, a10),
    do: arc(commands, 0, 0, r0, a10, a00, cw)

  # d3-shape's `intersect`: where the lines (p0, p1) and (p2, p3) cross, or nil when
  # parallel.
  defp intersect(x0, y0, x1, y1, x2, y2, x3, y3) do
    x10 = x1 - x0
    y10 = y1 - y0
    x32 = x3 - x2
    y32 = y3 - y2
    t = y32 * x10 - x32 * y10

    if t * t < @epsilon do
      nil
    else
      t = (x32 * (y0 - y2) - y32 * (x0 - x2)) / t
      {x0 + t * x10, y0 + t * y10}
    end
  end

  # d3-shape's `cornerTangents`: the center of the corner circle of radius `rc` tangent to
  # the ring of radius `r1` and to the sector edge from (x0, y0) to (x1, y1), the tangent
  # points as offsets from that center (`x01,y01` on the edge, `x11,y11` on the ring).
  defp corner_tangents(x0, y0, x1, y1, r1, rc, cw) do
    x01 = x0 - x1
    y01 = y0 - y1
    lo = if(cw, do: rc, else: -rc) / :math.sqrt(x01 * x01 + y01 * y01)
    ox = lo * y01
    oy = -lo * x01
    x11 = x0 + ox
    y11 = y0 + oy
    x10 = x1 + ox
    y10 = y1 + oy
    x00 = (x11 + x10) / 2
    y00 = (y11 + y10) / 2
    dx = x10 - x11
    dy = y10 - y11
    d2 = dx * dx + dy * dy
    r = r1 - rc
    dd = x11 * y10 - x10 * y11
    d = if(dy < 0, do: -1, else: 1) * :math.sqrt(max(0, r * r * d2 - dd * dd))
    cx0 = (dd * dy - dx * d) / d2
    cy0 = (-dd * dx - dy * d) / d2
    cx1 = (dd * dy + dx * d) / d2
    cy1 = (-dd * dx + dy * d) / d2
    dx0 = cx0 - x00
    dy0 = cy0 - y00
    dx1 = cx1 - x00
    dy1 = cy1 - y00

    # The closer of the two intersection points.
    {cx, cy} =
      if dx0 * dx0 + dy0 * dy0 > dx1 * dx1 + dy1 * dy1, do: {cx1, cy1}, else: {cx0, cy0}

    %{cx: cx, cy: cy, x01: -ox, y01: -oy, x11: cx * (r1 / r - 1), y11: cy * (r1 / r - 1)}
  end

  # d3-path's `arc`: a line to the arc's start when the pen is elsewhere, then one `A` (two
  # for a full circle) to its end. `ccw?` is the drawing direction; the sweep flag is its
  # negation. `commands` is reversed, its head the pen.
  defp arc(commands, cx, cy, r, a0, a1, ccw?) do
    dx = r * :math.cos(a0)
    dy = r * :math.sin(a0)
    x0 = cx + dx
    y0 = cy + dy
    sweep = if ccw?, do: 0, else: 1
    da = if ccw?, do: a0 - a1, else: a1 - a0

    commands =
      case pen(commands) do
        nil ->
          [{:M, x0, y0} | commands]

        {px, py} when abs(px - x0) > @path_epsilon or abs(py - y0) > @path_epsilon ->
          [{:L, x0, y0} | commands]

        _there ->
          commands
      end

    da = if da < 0, do: :math.fmod(da, @tau) + @tau, else: da

    cond do
      r == 0 ->
        commands

      da > @tau - @path_epsilon ->
        [{:A, r, r, 0, 1, sweep, x0, y0}, {:A, r, r, 0, 1, sweep, cx - dx, cy - dy} | commands]

      da > @path_epsilon ->
        large = if da >= @pi, do: 1, else: 0
        [{:A, r, r, 0, large, sweep, cx + r * :math.cos(a1), cy + r * :math.sin(a1)} | commands]

      true ->
        commands
    end
  end

  defp pen([]), do: nil
  defp pen([{:M, x, y} | _]), do: {x, y}
  defp pen([{:L, x, y} | _]), do: {x, y}
  defp pen([{:A, _, _, _, _, _, x, y} | _]), do: {x, y}

  defp polar(r, a), do: {r * :math.cos(a), r * :math.sin(a)}

  defp atan2(y, x), do: :math.atan2(y, x)
end
