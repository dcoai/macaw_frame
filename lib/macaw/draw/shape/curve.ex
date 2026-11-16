defmodule Macaw.Draw.Shape.Curve do
  @moduledoc """
  The curve interpolators of lines and areas (spec/07 §5), copied from visualize's
  `Visualize.Shape.Curve`: how a run of points is joined into a path.

  `generate(type, points, opts)` answers a `Macaw.Draw.IR.Path`. A type is an atom or its
  string, read by spelling (spec/06 §1.3); `types/0` lists the twelve. Options are read
  only by the curves that take one: `tension` (`:cardinal`, `:cardinal_closed`, default
  `0`) and `alpha` (`:catmull_rom`, default `0.5`).

      iex> alias Macaw.Draw.Shape.Curve
      iex> Curve.generate(:step_after, [{0, 0}, {10, 5}, {20, 2}]) |> Macaw.Draw.IR.Path.to_string()
      "M0,0H10V5H20V2"

  - `[]` or one point is the empty path, for every type, and so is an unknown type: the
    setters that store a type refuse one as `{:unknown, :curve, spelling}` (§5.1).
  - `:basis`, `:cardinal`, `:catmull_rom`, `:monotone_x`, `:monotone_y` and `:natural`
    fall back to `:linear` for two points; the closed loops close a line with `Z`.
  - **Every type is built in work linear in its points** (visualize #414, #462): a curve
    that reads points by position reads a tuple made once, never `Enum.at/2`.

  Points are `{x, y}` tuples of numbers; a list holding anything else is
  `{[1, i], {:type, :point}}` at the first such point's index.
  """

  alias Macaw.Draw.IR.Path
  alias Macaw.Draw.Scale.Check

  @type point :: {number(), number()}
  @type curve_type ::
          :linear
          | :step
          | :step_before
          | :step_after
          | :basis
          | :cardinal
          | :catmull_rom
          | :monotone_x
          | :monotone_y
          | :natural
          | :cardinal_closed
          | :basis_closed
  @typedoc "A refusal: faults with their paths."
  @type error :: {:error, [Macaw.Layers.Fault.t()]}

  @types [
    :linear,
    :step,
    :step_before,
    :step_after,
    :basis,
    :cardinal,
    :catmull_rom,
    :monotone_x,
    :monotone_y,
    :natural,
    :cardinal_closed,
    :basis_closed
  ]
  @names Map.new(@types, &{Atom.to_string(&1), &1})

  # The options each type reads, with their defaults.
  @options %{cardinal: [tension: 0], cardinal_closed: [tension: 0], catmull_rom: [alpha: 0.5]}

  @doc "The twelve curve types, in spec/07 §5.1's order."
  @spec types() :: [curve_type()]
  def types, do: @types

  @doc "`generate(type, points, [])`."
  @spec generate(term(), [point()]) :: Path.t() | error
  def generate(type, points), do: generate(type, points, [])

  @doc """
  The path of `points` through the curve `type` (§5.1): the empty path for fewer than two
  points or an unknown type; an option of the wrong type is `{[key], {:type, :number}}`.
  """
  @spec generate(term(), [point()], keyword()) :: Path.t() | error
  def generate(type, points, opts) when is_list(points) and is_list(opts) do
    with :ok <- check_points(points),
         {:ok, type, opts} <- read(type, opts) do
      path(type, points, opts)
    else
      {:unknown, _spelling} -> Path.new()
      {:error, _faults} = error -> error
    end
  end

  def generate(_type, points, opts) do
    {:error,
     for({value, i} <- [{points, 1}, {opts, 2}], not is_list(value), do: {[i], {:type, :list}})}
  end

  @doc false
  # A type and its options as a setter stores them (§5.1): `{:ok, type, opts}`, or
  # `{:error, faults}` for an unknown type, `{[], {:unknown, :curve, spelling}}`, or an
  # option of the wrong type.
  @spec check(term(), term()) :: {:ok, curve_type(), keyword()} | error
  def check(type, opts) when is_list(opts) do
    case read(type, opts) do
      {:ok, type, opts} -> {:ok, type, opts}
      {:unknown, spelling} -> {:error, [{[], {:unknown, :curve, spelling}}]}
      {:error, _faults} = error -> error
    end
  end

  def check(_type, _opts), do: {:error, [{[:opts], {:type, :list}}]}

  @doc false
  # The path of points already known to be numeric pairs: what `Line` and `Area` call for
  # each defined run, so a run is read once.
  @spec path(curve_type(), [point()], keyword()) :: Path.t()
  def path(_type, [], _opts), do: Path.new()
  def path(_type, [_], _opts), do: Path.new()
  def path(:linear, points, _opts), do: do_linear(points)
  def path(:step, points, _opts), do: do_step(points, 0.5)
  def path(:step_before, points, _opts), do: do_step(points, 0)
  def path(:step_after, points, _opts), do: do_step(points, 1)
  def path(:basis, points, _opts), do: do_basis(points)
  def path(:cardinal, points, opts), do: do_cardinal(points, Keyword.get(opts, :tension, 0))
  def path(:catmull_rom, points, opts), do: do_catmull_rom(points, Keyword.get(opts, :alpha, 0.5))
  def path(:basis_closed, points, _opts), do: do_basis_closed(points)

  def path(:cardinal_closed, points, opts),
    do: do_cardinal_closed(points, Keyword.get(opts, :tension, 0))

  def path(:monotone_x, points, _opts), do: do_monotone_x(points)
  def path(:monotone_y, points, _opts), do: do_monotone_y(points)
  def path(:natural, points, _opts), do: do_natural(points)

  defp read(type, opts) do
    case name(type) do
      {:ok, type} ->
        case option_faults(type, opts) do
          [] -> {:ok, type, opts}
          faults -> {:error, faults}
        end

      :unknown ->
        {:unknown, spelling(type)}
    end
  end

  defp name(type) when type in @types, do: {:ok, type}

  defp name(type) when is_binary(type) do
    case Map.fetch(@names, type) do
      {:ok, type} -> {:ok, type}
      :error -> :unknown
    end
  end

  defp name(_type), do: :unknown

  defp spelling(type) when is_atom(type), do: Atom.to_string(type)
  defp spelling(type) when is_binary(type), do: type
  defp spelling(type), do: inspect(type)

  defp option_faults(type, opts) do
    if Keyword.keyword?(opts) do
      for {key, _default} <- Map.get(@options, type, []),
          Keyword.has_key?(opts, key),
          not is_number(Keyword.fetch!(opts, key)),
          do: {[key], {:type, :number}}
    else
      [{[:opts], {:type, :keyword}}]
    end
  end

  defp check_points(points), do: check_points(points, 0)
  defp check_points([], _i), do: :ok

  defp check_points([{x, y} | rest], i) when is_number(x) and is_number(y),
    do: check_points(rest, i + 1)

  defp check_points([_bad | _rest], i), do: {:error, [{[1, i], {:type, :point}}]}

  defp checked(points, fun) when is_list(points) do
    case check_points(points) do
      :ok -> fun.()
      {:error, [{[1, i], reason}]} -> {:error, [{[i], reason}]}
    end
  end

  defp checked(_points, _fun), do: Check.bad(:list)

  @doc "Straight lines between the points: `M`, then `L` per point."
  @spec linear([point()]) :: Path.t() | error
  def linear(points), do: checked(points, fn -> path(:linear, points, []) end)

  @doc """
  Steps at `t` of the way to each next point (§5.2): `0.5` is `:step`, `0` `:step_before`
  and `1` `:step_after`. Consecutive horizontals merge; a vertical is drawn per point.
  """
  @spec step([point()], number()) :: Path.t() | error
  def step(points, t) when is_number(t), do: checked(points, fn -> step_path(points, t) end)
  def step(points, t), do: Check.types([{points, :list}, {t, :number}])

  defp step_path(points, _t) when length(points) < 2, do: Path.new()
  defp step_path(points, t), do: do_step(points, t)

  @doc "The uniform cubic B-spline, its ends pulled to the data (§5.3, d3-shape's `curveBasis`)."
  @spec basis([point()]) :: Path.t() | error
  def basis(points), do: checked(points, fn -> path(:basis, points, []) end)

  @doc "The B-spline as a closed loop (§5.3, `curveBasisClosed`)."
  @spec basis_closed([point()]) :: Path.t() | error
  def basis_closed(points), do: checked(points, fn -> path(:basis_closed, points, []) end)

  @doc "The cardinal spline of `tension` (§5.4); `1` is linear."
  @spec cardinal([point()], number()) :: Path.t() | error
  def cardinal(points, tension) when is_number(tension),
    do: checked(points, fn -> path(:cardinal, points, tension: tension) end)

  def cardinal(points, tension), do: Check.types([{points, :list}, {tension, :number}])

  @doc "The cardinal spline as a closed loop (§5.3, `curveCardinalClosed`)."
  @spec cardinal_closed([point()], number()) :: Path.t() | error
  def cardinal_closed(points, tension) when is_number(tension),
    do: checked(points, fn -> path(:cardinal_closed, points, tension: tension) end)

  def cardinal_closed(points, tension), do: Check.types([{points, :list}, {tension, :number}])

  @doc "The Catmull-Rom spline of parameter `alpha` (§5.4): `0` uniform, `0.5` centripetal, `1` chordal."
  @spec catmull_rom([point()], number()) :: Path.t() | error
  def catmull_rom(points, alpha) when is_number(alpha),
    do: checked(points, fn -> path(:catmull_rom, points, alpha: alpha) end)

  def catmull_rom(points, alpha), do: Check.types([{points, :list}, {alpha, :number}])

  @doc "The Fritsch-Carlson monotone cubic in x (§5.5)."
  @spec monotone_x([point()]) :: Path.t() | error
  def monotone_x(points), do: checked(points, fn -> path(:monotone_x, points, []) end)

  @doc "The monotone cubic in y: `:monotone_x` with the axes swapped (§5.5)."
  @spec monotone_y([point()]) :: Path.t() | error
  def monotone_y(points), do: checked(points, fn -> path(:monotone_y, points, []) end)

  @doc "The natural cubic spline, C² with zero second derivative at both ends (§5.6)."
  @spec natural([point()]) :: Path.t() | error
  def natural(points), do: checked(points, fn -> path(:natural, points, []) end)

  # -- the curves, over checked points of at least two -------------------------------

  defp do_linear([{x0, y0} | rest]),
    do: Path.from_commands([{:M, x0, y0} | for({x, y} <- rest, do: {:L, x, y})])

  # `x_pen` is where the pen sits horizontally; `x_prev` the previous datum's x.
  # Consecutive horizontals merge, so a step path never carries a zero-length segment (as
  # d3 draws it). The commands are collected in reverse and the path made once (#414).
  defp do_step([{x0, y0} | rest], t) do
    {commands, x_pen, x_last} =
      Enum.reduce(rest, {[{:M, x0, y0}], x0, x0}, fn {x1, y1}, {acc, x_pen, x_prev} ->
        x_mid = x_prev + (x1 - x_prev) * t
        {[{:V, y1} | horizontal_unless_same(acc, x_pen, x_mid)], x_mid, x1}
      end)

    Path.from_commands(Enum.reverse(horizontal_unless_same(commands, x_pen, x_last)))
  end

  defp horizontal_unless_same(commands, from, to) when from == to, do: commands
  defp horizontal_unless_same(commands, _from, to), do: [{:H, to} | commands]

  defp do_basis(points) when length(points) < 3, do: do_linear(points)

  # d3-shape's curveBasis: `M p0`, `L (5p0 + p1)/6`, one `C` per point from the third on,
  # a closing `C` to `(p[n-2] + 5p[n-1])/6`, then `L p[n-1]`: n − 1 curves (D-33).
  defp do_basis([{x0, y0}, {x1, y1} | _] = points) do
    commands = [{:L, (5 * x0 + x1) / 6, (5 * y0 + y1) / 6}, {:M, x0, y0}]

    commands =
      points
      |> Enum.chunk_every(3, 1, :discard)
      |> Enum.reduce(commands, fn [{ax, ay}, {bx, by}, {cx, cy}], acc ->
        [
          {:C, (2 * ax + bx) / 3, (2 * ay + by) / 3, (ax + 2 * bx) / 3, (ay + 2 * by) / 3,
           (ax + 4 * bx + cx) / 6, (ay + 4 * by + cy) / 6}
          | acc
        ]
      end)

    [{px, py}, {qx, qy}] = Enum.take(points, -2)

    Path.from_commands(
      Enum.reverse([
        {:L, qx, qy},
        {:C, (2 * px + qx) / 3, (2 * py + qy) / 3, (px + 2 * qx) / 3, (py + 2 * qy) / 3,
         (px + 5 * qx) / 6, (py + 5 * qy) / 6}
        | commands
      ])
    )
  end

  defp do_basis_closed(points) when length(points) < 3,
    do: Path.from_commands(do_linear(points).commands ++ [:Z])

  defp do_basis_closed(points) do
    n = length(points)
    # Read by position from a tuple made once: `Enum.at/2` walks the list per read, which
    # made the loop quadratic in its points (#462).
    cyclic = List.to_tuple(points)
    at = fn i -> elem(cyclic, Integer.mod(i, n)) end
    {sx, sy} = knot(at.(n - 2), at.(n - 1), at.(0))

    0..(n - 1)
    |> Enum.reduce([{:M, sx, sy}], fn i, acc ->
      {ax, ay} = at.(i - 1)
      {bx, by} = at.(i)
      {kx, ky} = knot(at.(i - 1), at.(i), at.(i + 1))

      [
        {:C, (2 * ax + bx) / 3, (2 * ay + by) / 3, (ax + 2 * bx) / 3, (ay + 2 * by) / 3, kx, ky}
        | acc
      ]
    end)
    |> then(&Path.from_commands(Enum.reverse([:Z | &1])))
  end

  # The B-spline's knot between three control points.
  defp knot({ax, ay}, {bx, by}, {cx, cy}), do: {(ax + 4 * bx + cx) / 6, (ay + 4 * by + cy) / 6}

  defp do_cardinal_closed(points, _tension) when length(points) < 3,
    do: Path.from_commands(do_linear(points).commands ++ [:Z])

  defp do_cardinal_closed([{x0, y0} | _] = points, tension) do
    k = (1 - tension) / 6
    n = length(points)
    cyclic = List.to_tuple(points)
    at = fn i -> elem(cyclic, Integer.mod(i, n)) end

    0..(n - 1)
    |> Enum.reduce([{:M, x0, y0}], fn i, acc ->
      {x0, y0} = at.(i - 1)
      {x1, y1} = at.(i)
      {x2, y2} = at.(i + 1)
      {x3, y3} = at.(i + 2)

      [
        {:C, x1 + k * (x2 - x0), y1 + k * (y2 - y0), x2 + k * (x1 - x3), y2 + k * (y1 - y3), x2,
         y2}
        | acc
      ]
    end)
    |> then(&Path.from_commands(Enum.reverse([:Z | &1])))
  end

  defp do_cardinal(points, _tension) when length(points) < 3, do: do_linear(points)

  defp do_cardinal([{x0, y0} | _] = points, tension) do
    k = (1 - tension) / 6

    points
    |> add_phantom_points()
    |> Enum.chunk_every(4, 1, :discard)
    |> Enum.reduce([{:M, x0, y0}], fn [{x0, y0}, {x1, y1}, {x2, y2}, {x3, y3}], acc ->
      [
        {:C, x1 + k * (x2 - x0), y1 + k * (y2 - y0), x2 + k * (x1 - x3), y2 + k * (y1 - y3), x2,
         y2}
        | acc
      ]
    end)
    |> then(&Path.from_commands(Enum.reverse(&1)))
  end

  defp do_catmull_rom(points, _alpha) when length(points) < 3, do: do_linear(points)

  defp do_catmull_rom([{x0, y0} | _] = points, alpha) do
    points
    |> add_phantom_points()
    |> Enum.chunk_every(4, 1, :discard)
    |> Enum.reduce([{:M, x0, y0}], fn [{x0, y0}, {x1, y1}, {x2, y2}, {x3, y3}], acc ->
      # The segment lengths, floored so a repeated point divides by no zero.
      d1 = max(:math.sqrt(:math.pow(x1 - x0, 2) + :math.pow(y1 - y0, 2)), 0.0001)
      d2 = max(:math.sqrt(:math.pow(x2 - x1, 2) + :math.pow(y2 - y1, 2)), 0.0001)
      d3 = max(:math.sqrt(:math.pow(x3 - x2, 2) + :math.pow(y3 - y2, 2)), 0.0001)

      t1 = :math.pow(d1, alpha)
      t2 = :math.pow(d2, alpha)
      t3 = :math.pow(d3, alpha)

      cp1x =
        (t1 * t1 * x2 - t2 * t2 * x0 + (2 * t1 * t1 + 3 * t1 * t2 + t2 * t2) * x1) /
          (3 * t1 * (t1 + t2))

      cp1y =
        (t1 * t1 * y2 - t2 * t2 * y0 + (2 * t1 * t1 + 3 * t1 * t2 + t2 * t2) * y1) /
          (3 * t1 * (t1 + t2))

      cp2x =
        (t3 * t3 * x1 - t2 * t2 * x3 + (2 * t3 * t3 + 3 * t3 * t2 + t2 * t2) * x2) /
          (3 * t3 * (t3 + t2))

      cp2y =
        (t3 * t3 * y1 - t2 * t2 * y3 + (2 * t3 * t3 + 3 * t3 * t2 + t2 * t2) * y2) /
          (3 * t3 * (t3 + t2))

      [{:C, cp1x, cp1y, cp2x, cp2y, x2, y2} | acc]
    end)
    |> then(&Path.from_commands(Enum.reverse(&1)))
  end

  defp do_monotone_x(points) when length(points) < 3, do: do_linear(points)

  defp do_monotone_x([{x0, y0} | _] = points) do
    points
    |> Enum.zip(monotone_tangents(points))
    |> Enum.chunk_every(2, 1, :discard)
    |> Enum.reduce([{:M, x0, y0}], fn [{{x0, y0}, t0}, {{x1, y1}, t1}], acc ->
      dx = x1 - x0
      [{:C, x0 + dx / 3, y0 + t0 * dx / 3, x1 - dx / 3, y1 - t1 * dx / 3, x1, y1} | acc]
    end)
    |> then(&Path.from_commands(Enum.reverse(&1)))
  end

  defp do_monotone_y(points) when length(points) < 3, do: do_linear(points)

  # The monotone cubic of the swapped points, swapped back in the commands.
  defp do_monotone_y(points) do
    [{x0, y0} | _] = swapped = Enum.map(points, fn {x, y} -> {y, x} end)

    swapped
    |> Enum.zip(monotone_tangents(swapped))
    |> Enum.chunk_every(2, 1, :discard)
    |> Enum.reduce([{:M, y0, x0}], fn [{{x0, y0}, t0}, {{x1, y1}, t1}], acc ->
      dx = x1 - x0
      [{:C, y0 + t0 * dx / 3, x0 + dx / 3, y1 - t1 * dx / 3, x1 - dx / 3, y1, x1} | acc]
    end)
    |> then(&Path.from_commands(Enum.reverse(&1)))
  end

  # The natural spline's Bézier controls come from the tridiagonal system `control_points/1`
  # solves, once for the x coordinates and once for the y (D-19).
  defp do_natural(points) when length(points) < 3, do: do_linear(points)

  defp do_natural([{x0, y0} | rest] = points) do
    {ax, bx} = points |> Enum.map(&elem(&1, 0)) |> control_points()
    {ay, by} = points |> Enum.map(&elem(&1, 1)) |> control_points()

    [rest, ax, ay, bx, by]
    |> Enum.zip()
    |> Enum.reduce([{:M, x0, y0}], fn {{x, y}, cx1, cy1, cx2, cy2}, acc ->
      [{:C, cx1, cy1, cx2, cy2, x, y} | acc]
    end)
    |> then(&Path.from_commands(Enum.reverse(&1)))
  end

  # The Fritsch-Carlson tangents (§5.5): secant slopes, harmonic-mean interior tangents
  # (zero where the slopes differ in sign or either is zero), the end tangents the adjacent
  # secants, each limited to `min(3, τ/m)·m`; the last, paired with a padding slope of 0,
  # is 0.
  defp monotone_tangents(points) do
    n = length(points)

    slopes =
      points
      |> Enum.chunk_every(2, 1, :discard)
      |> Enum.map(fn [{x0, y0}, {x1, y1}] ->
        dx = x1 - x0
        if dx == 0, do: 0, else: (y1 - y0) / dx
      end)

    tangents =
      [hd(slopes)] ++
        (slopes
         |> Enum.chunk_every(2, 1, :discard)
         |> Enum.map(fn [m0, m1] -> if m0 * m1 <= 0, do: 0, else: 2 * m0 * m1 / (m0 + m1) end)) ++
        [List.last(slopes)]

    Enum.zip([slopes ++ [0], tangents])
    |> Enum.map(fn
      {s, _t} when s == 0 ->
        0

      {s, t} ->
        alpha = t / s
        if alpha < 0, do: 0, else: min(3, alpha) * s
    end)
    |> Enum.take(n)
  end

  # d3-shape's `controlPoints` (§5.6): the first and second Bézier control coordinates of
  # every segment of the natural spline through `values`, from the tridiagonal system
  # solved by the Thomas algorithm (forward elimination, back substitution).
  defp control_points(values) do
    n = length(values) - 1
    v = List.to_tuple(values)

    {sub, diag, rhs} =
      Enum.reduce(0..(n - 1)//1, {[], [], []}, fn i, {a, b, r} ->
        {ai, bi, ri} =
          cond do
            i == 0 -> {0, 2, elem(v, 0) + 2 * elem(v, 1)}
            i == n - 1 -> {2, 7, 8 * elem(v, n - 1) + elem(v, n)}
            true -> {1, 4, 4 * elem(v, i) + 2 * elem(v, i + 1)}
          end

        {[ai | a], [bi | b], [ri | r]}
      end)

    sub = Enum.reverse(sub)
    diag = Enum.reverse(diag)
    rhs = Enum.reverse(rhs)

    # Forward elimination: each row absorbs a multiple of the one above it.
    {diag, rhs} =
      Enum.zip([tl(sub), tl(diag), tl(rhs)])
      |> Enum.reduce({[hd(diag)], [hd(rhs)]}, fn {ai, bi, ri},
                                                 {[b_prev | _] = bs, [r_prev | _] = rs} ->
        m = ai / b_prev
        {[bi - m | bs], [ri - m * r_prev | rs]}
      end)

    # Back substitution, walking the reversed (last-row-first) lists.
    [b_last | diag_rest] = diag
    [r_last | rhs_rest] = rhs

    first =
      Enum.zip(diag_rest, rhs_rest)
      |> Enum.reduce([r_last / b_last], fn {bi, ri}, [p_next | _] = ps ->
        [(ri - p_next) / bi | ps]
      end)

    # The next segment's first control coordinate by position, from a tuple (#462).
    firsts = List.to_tuple(first)

    second =
      first
      |> Enum.with_index()
      |> Enum.map(fn
        {p, i} when i == n - 1 -> (elem(v, n) + p) / 2
        {_p, i} -> 2 * elem(v, i + 1) - elem(firsts, i + 1)
      end)

    {first, second}
  end

  # The phantom points the splines read: a copy of the first point before and of the last
  # after.
  defp add_phantom_points([first | _] = points), do: [first] ++ points ++ [List.last(points)]
end
