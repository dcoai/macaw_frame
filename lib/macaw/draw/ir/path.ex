defmodule Macaw.Draw.IR.Path do
  @moduledoc """
  A path as data: drawing commands and their SVG path string (spec/10 §1.2), copied from
  visualize's `Visualize.IR.Path`.

  A path is `%Macaw.Draw.IR.Path{commands, metadata}`. A command is a tuple tagged with
  its SVG letter, absolute upper-case and relative lower-case: `{:M|:m, x, y}`,
  `{:L|:l, x, y}`, `{:H|:h, x}`, `{:V|:v, y}`, `{:C|:c, x1, y1, x2, y2, x, y}`,
  `{:S|:s, x2, y2, x, y}`, `{:Q|:q, x1, y1, x, y}`, `{:T|:t, x, y}`,
  `{:A|:a, rx, ry, rotation, large_arc, sweep, x, y}` (`large_arc` and `sweep` `0` or
  `1`) and `:Z`. `metadata` is the producer's and is never written.

      iex> alias Macaw.Draw.IR.Path
      iex> Path.new() |> Path.move_to(10, 20) |> Path.line_to(100, 200.5) |> Path.close() |> Path.to_string()
      "M10,20L100,200.5Z"

  The builders append one command each, at the cost of the list; **a path drawn per datum
  is built in time linear in its commands** by collecting them in order and calling
  `from_commands/1` once (visualize spec/02 §2.2, #414). `expand_smooth/1` and
  `absolute/1` rewrite a path into the same figure; `transform/2` maps it under an affine
  matrix, arcs exactly. A builder's coordinate that is no number is the fault
  `{[n], {:type, :number}}` at its position.
  """

  alias Macaw.Draw.IR.Transform
  alias Macaw.Draw.Scale.Check

  defstruct commands: [], metadata: %{}

  @typedoc "One drawing command (spec/10 §1.2)."
  @type command ::
          {:M | :m | :L | :l | :T | :t, number(), number()}
          | {:H | :h | :V | :v, number()}
          | {:C | :c, number(), number(), number(), number(), number(), number()}
          | {:S | :s | :Q | :q, number(), number(), number(), number()}
          | {:A | :a, number(), number(), number(), 0 | 1, 0 | 1, number(), number()}
          | :Z

  @type t :: %__MODULE__{commands: [command()], metadata: map()}
  @typedoc "A refusal: faults with their paths."
  @type error :: {:error, [Macaw.Layers.Fault.t()]}

  @path {:struct, __MODULE__, :path}

  @doc "An empty path."
  @spec new() :: t()
  def new, do: %__MODULE__{}

  @doc """
  A path of the commands given, in the order given (spec/10 §1.2; visualize #414): a
  producer drawing one command per datum collects its commands and makes the path once.

      iex> Macaw.Draw.IR.Path.from_commands([{:M, 0, 0}, {:L, 10, 5}]).commands
      [{:M, 0, 0}, {:L, 10, 5}]
  """
  @spec from_commands([command()]) :: t() | error
  def from_commands(commands) when is_list(commands), do: %__MODULE__{commands: commands}
  def from_commands(_commands), do: Check.bad(:list)

  # -- builders ----------------------------------------------------------------------------

  for {fun, letter, args, doc} <- [
        {:move_to, :M, [:x, :y], "Moves the pen to `(x, y)`."},
        {:move_to_rel, :m, [:dx, :dy], "Moves the pen by `(dx, dy)`."},
        {:line_to, :L, [:x, :y], "A line to `(x, y)`."},
        {:line_to_rel, :l, [:dx, :dy], "A line by `(dx, dy)`."},
        {:horizontal_to, :H, [:x], "A horizontal line to `x`."},
        {:horizontal_to_rel, :h, [:dx], "A horizontal line by `dx`."},
        {:vertical_to, :V, [:y], "A vertical line to `y`."},
        {:vertical_to_rel, :v, [:dy], "A vertical line by `dy`."},
        {:curve_to, :C, [:x1, :y1, :x2, :y2, :x, :y],
         "A cubic Bézier curve through the controls `(x1, y1)` and `(x2, y2)` to `(x, y)`."},
        {:curve_to_rel, :c, [:dx1, :dy1, :dx2, :dy2, :dx, :dy],
         "A cubic Bézier curve with every point relative to the current one."},
        {:smooth_curve_to, :S, [:x2, :y2, :x, :y],
         "A smooth cubic curve: its first control the reflection of the previous one."},
        {:smooth_curve_to_rel, :s, [:dx2, :dy2, :dx, :dy],
         "A smooth cubic curve with every point relative to the current one."},
        {:quad_to, :Q, [:x1, :y1, :x, :y],
         "A quadratic Bézier curve through the control `(x1, y1)` to `(x, y)`."},
        {:quad_to_rel, :q, [:dx1, :dy1, :dx, :dy],
         "A quadratic Bézier curve with every point relative to the current one."},
        {:smooth_quad_to, :T, [:x, :y],
         "A smooth quadratic curve: its control the reflection of the previous one."},
        {:smooth_quad_to_rel, :t, [:dx, :dy],
         "A smooth quadratic curve to a point relative to the current one."}
      ] do
    vars = Enum.map(args, &Macro.var(&1, nil))
    guards = Enum.reduce(vars, true, &quote(do: is_number(unquote(&1)) and unquote(&2)))
    arity = length(args)

    @doc doc
    @spec unquote(fun)(t(), unquote_splicing(List.duplicate(quote(do: number()), arity))) ::
            t() | error
    def unquote(fun)(%__MODULE__{} = path, unquote_splicing(vars)) when unquote(guards),
      do: push(path, {unquote(letter), unquote_splicing(vars)})

    def unquote(fun)(path, unquote_splicing(vars)),
      do: Check.types([{path, @path} | Enum.map([unquote_splicing(vars)], &{&1, :number})])
  end

  @doc """
  An elliptical arc to `(x, y)`: radii `rx`, `ry`, the ellipse's rotation in degrees, and
  the `large_arc` and `sweep` flags, each `0` or `1`.
  """
  @spec arc_to(t(), number(), number(), number(), 0 | 1, 0 | 1, number(), number()) ::
          t() | error
  def arc_to(path, rx, ry, rotation, large_arc, sweep, x, y),
    do: arc(path, :A, [rx, ry, rotation, large_arc, sweep, x, y])

  @doc "An elliptical arc to a point relative to the current one."
  @spec arc_to_rel(t(), number(), number(), number(), 0 | 1, 0 | 1, number(), number()) ::
          t() | error
  def arc_to_rel(path, rx, ry, rotation, large_arc, sweep, dx, dy),
    do: arc(path, :a, [rx, ry, rotation, large_arc, sweep, dx, dy])

  defp arc(%__MODULE__{} = path, letter, [rx, ry, rot, large, sweep, x, y] = args)
       when is_number(rx) and is_number(ry) and is_number(rot) and large in [0, 1] and
              sweep in [0, 1] and is_number(x) and is_number(y),
       do: push(path, List.to_tuple([letter | args]))

  defp arc(path, _letter, [rx, ry, rot, large, sweep, x, y]),
    do:
      Check.types([
        {path, @path},
        {rx, :number},
        {ry, :number},
        {rot, :number},
        {large, :flag},
        {sweep, :flag},
        {x, :number},
        {y, :number}
      ])

  @doc "Closes the current subpath."
  @spec close(t()) :: t() | error
  def close(%__MODULE__{} = path), do: push(path, :Z)
  def close(_path), do: Check.bad(:path)

  @doc "Whether the path has no command."
  @spec empty?(t()) :: boolean() | error
  def empty?(%__MODULE__{commands: []}), do: true
  def empty?(%__MODULE__{}), do: false
  def empty?(_path), do: Check.bad(:path)

  @doc "The number of commands in the path."
  @spec command_count(t()) :: non_neg_integer() | error
  def command_count(%__MODULE__{commands: commands}) when is_list(commands), do: length(commands)
  def command_count(_path), do: Check.bad(:path)

  @doc "One path of the commands of several, in order."
  @spec concat([t()]) :: t() | error
  def concat(paths) when is_list(paths) do
    case Enum.find_index(paths, &(not is_struct(&1, __MODULE__))) do
      nil -> %__MODULE__{commands: Enum.flat_map(paths, &List.wrap(&1.commands))}
      i -> {:error, [{[i], {:type, :path}}]}
    end
  end

  def concat(_paths), do: Check.bad(:list)

  @doc "The commands of `first` then those of `second`."
  @spec append(t(), t()) :: t() | error
  def append(%__MODULE__{commands: c1}, %__MODULE__{commands: c2})
      when is_list(c1) and is_list(c2),
      do: %__MODULE__{commands: c1 ++ c2}

  def append(first, second), do: Check.types([{first, @path}, {second, @path}])

  # -- transforms --------------------------------------------------------------------------

  @doc """
  The path under an affine transform, a matrix `{a, b, c, d, e, f}` or a
  `Macaw.Draw.IR.Transform` (spec/10 §1.2; visualize spec/02 §2.2, D-35).

  Absolute points get the full map, relative deltas its linear part. `H`/`V` (and
  `h`/`v`) stay single-axis when the transform keeps that axis, else become `L` (`l`). An
  arc's end point is mapped, its radii and rotation are those of the exact image ellipse,
  and its sweep flips under a reflection. `:Z` is untouched.

      iex> alias Macaw.Draw.IR.Path
      iex> Path.new() |> Path.move_to(1, 2) |> Path.line_to_rel(3, 4) |> Path.horizontal_to(9)
      ...> |> Path.transform({1, 0, 0, 1, 10, 20}) |> Map.fetch!(:commands)
      [{:M, 11, 22}, {:l, 3, 4}, {:H, 19}]
  """
  @spec transform(t(), Transform.matrix() | Transform.t()) :: t() | error
  def transform(%__MODULE__{} = path, %Transform{} = t) do
    case Transform.to_matrix(t) do
      {:error, faults} -> {:error, Enum.map(faults, fn {p, r} -> {[1 | p], r} end)}
      m -> transform(path, m)
    end
  end

  def transform(%__MODULE__{commands: commands} = path, {a, b, c, d, e, f} = m)
      when is_list(commands) and is_number(a) and is_number(b) and is_number(c) and
             is_number(d) and is_number(e) and is_number(f) do
    case bad_commands(commands) do
      [] ->
        {transformed, _} =
          Enum.map_reduce(commands, {:first, {0, 0}, {0, 0}}, &transform_command(&1, m, &2))

        %{path | commands: transformed}

      faults ->
        {:error, faults}
    end
  end

  def transform(path, m) do
    path_faults = if is_struct(path, __MODULE__), do: [], else: [{[], {:type, :path}}]
    {:error, path_faults ++ if(is_struct(m, Transform), do: [], else: [{[1], {:type, :matrix}}])}
  end

  # The state is `{position, current_point, subpath_start}`; `position` is `:first` for the
  # leading command, where SVG reads a relative `m` as absolute.
  defp transform_command({:M, x, y}, m, _state) do
    {nx, ny} = point(m, {x, y})
    {{:M, nx, ny}, {:rest, {x, y}, {x, y}}}
  end

  defp transform_command({:m, dx, dy}, m, {:first, _, _}) do
    {nx, ny} = point(m, {dx, dy})
    {{:m, nx, ny}, {:rest, {dx, dy}, {dx, dy}}}
  end

  defp transform_command({:m, dx, dy}, m, {_, {cx, cy}, _}) do
    {ndx, ndy} = delta(m, {dx, dy})
    {{:m, ndx, ndy}, {:rest, {cx + dx, cy + dy}, {cx + dx, cy + dy}}}
  end

  defp transform_command({:L, x, y}, m, {_, _, start}) do
    {nx, ny} = point(m, {x, y})
    {{:L, nx, ny}, {:rest, {x, y}, start}}
  end

  defp transform_command({:l, dx, dy}, m, {_, {cx, cy}, start}) do
    {ndx, ndy} = delta(m, {dx, dy})
    {{:l, ndx, ndy}, {:rest, {cx + dx, cy + dy}, start}}
  end

  defp transform_command({:H, x}, {_, b, _, _, _, _} = m, {_, {_, cy}, start}) do
    {nx, ny} = point(m, {x, cy})
    {if(b == 0, do: {:H, nx}, else: {:L, nx, ny}), {:rest, {x, cy}, start}}
  end

  defp transform_command({:h, dx}, {_, b, _, _, _, _} = m, {_, {cx, cy}, start}) do
    {ndx, ndy} = delta(m, {dx, 0})
    {if(b == 0, do: {:h, ndx}, else: {:l, ndx, ndy}), {:rest, {cx + dx, cy}, start}}
  end

  defp transform_command({:V, y}, {_, _, c, _, _, _} = m, {_, {cx, _}, start}) do
    {nx, ny} = point(m, {cx, y})
    {if(c == 0, do: {:V, ny}, else: {:L, nx, ny}), {:rest, {cx, y}, start}}
  end

  defp transform_command({:v, dy}, {_, _, c, _, _, _} = m, {_, {cx, cy}, start}) do
    {ndx, ndy} = delta(m, {0, dy})
    {if(c == 0, do: {:v, ndy}, else: {:l, ndx, ndy}), {:rest, {cx, cy + dy}, start}}
  end

  defp transform_command({:C, x1, y1, x2, y2, x, y}, m, {_, _, start}) do
    {nx1, ny1} = point(m, {x1, y1})
    {nx2, ny2} = point(m, {x2, y2})
    {nx, ny} = point(m, {x, y})
    {{:C, nx1, ny1, nx2, ny2, nx, ny}, {:rest, {x, y}, start}}
  end

  defp transform_command({:c, dx1, dy1, dx2, dy2, dx, dy}, m, {_, {cx, cy}, start}) do
    {ndx1, ndy1} = delta(m, {dx1, dy1})
    {ndx2, ndy2} = delta(m, {dx2, dy2})
    {ndx, ndy} = delta(m, {dx, dy})
    {{:c, ndx1, ndy1, ndx2, ndy2, ndx, ndy}, {:rest, {cx + dx, cy + dy}, start}}
  end

  defp transform_command({:S, x2, y2, x, y}, m, {_, _, start}) do
    {nx2, ny2} = point(m, {x2, y2})
    {nx, ny} = point(m, {x, y})
    {{:S, nx2, ny2, nx, ny}, {:rest, {x, y}, start}}
  end

  defp transform_command({:s, dx2, dy2, dx, dy}, m, {_, {cx, cy}, start}) do
    {ndx2, ndy2} = delta(m, {dx2, dy2})
    {ndx, ndy} = delta(m, {dx, dy})
    {{:s, ndx2, ndy2, ndx, ndy}, {:rest, {cx + dx, cy + dy}, start}}
  end

  defp transform_command({:Q, x1, y1, x, y}, m, {_, _, start}) do
    {nx1, ny1} = point(m, {x1, y1})
    {nx, ny} = point(m, {x, y})
    {{:Q, nx1, ny1, nx, ny}, {:rest, {x, y}, start}}
  end

  defp transform_command({:q, dx1, dy1, dx, dy}, m, {_, {cx, cy}, start}) do
    {ndx1, ndy1} = delta(m, {dx1, dy1})
    {ndx, ndy} = delta(m, {dx, dy})
    {{:q, ndx1, ndy1, ndx, ndy}, {:rest, {cx + dx, cy + dy}, start}}
  end

  defp transform_command({:T, x, y}, m, {_, _, start}) do
    {nx, ny} = point(m, {x, y})
    {{:T, nx, ny}, {:rest, {x, y}, start}}
  end

  defp transform_command({:t, dx, dy}, m, {_, {cx, cy}, start}) do
    {ndx, ndy} = delta(m, {dx, dy})
    {{:t, ndx, ndy}, {:rest, {cx + dx, cy + dy}, start}}
  end

  defp transform_command({:A, rx, ry, rot, large, sweep, x, y}, m, {_, _, start}) do
    {nrx, nry, nrot, nsweep} = ellipse(m, rx, ry, rot, sweep)
    {nx, ny} = point(m, {x, y})
    {{:A, nrx, nry, nrot, large, nsweep, nx, ny}, {:rest, {x, y}, start}}
  end

  defp transform_command({:a, rx, ry, rot, large, sweep, dx, dy}, m, {_, {cx, cy}, start}) do
    {nrx, nry, nrot, nsweep} = ellipse(m, rx, ry, rot, sweep)
    {ndx, ndy} = delta(m, {dx, dy})
    {{:a, nrx, nry, nrot, large, nsweep, ndx, ndy}, {:rest, {cx + dx, cy + dy}, start}}
  end

  defp transform_command(:Z, _m, {_, _, start}), do: {:Z, {:rest, start, start}}

  defp point({a, b, c, d, e, f}, {x, y}), do: {a * x + c * y + e, b * x + d * y + f}
  defp delta({a, b, c, d, _, _}, {x, y}), do: {a * x + c * y, b * x + d * y}

  # The image of the ellipse `rotate(rot) scale(rx, ry)` under the linear part of `m`, read
  # off the closed-form SVD of the 2×2 product: the singular values are the new radii and
  # the left rotation the new axis angle. A negative determinant is a reflection, which
  # reverses the arc's direction.
  defp ellipse({a, b, c, d, _, _}, rx, ry, rot, sweep) do
    rad = rot * :math.pi() / 180
    {cos, sin} = {:math.cos(rad), :math.sin(rad)}
    p = rx * (a * cos + c * sin)
    q = ry * (c * cos - a * sin)
    r = rx * (b * cos + d * sin)
    s = ry * (d * cos - b * sin)
    {e, f, g, h} = {(p + s) / 2, (p - s) / 2, (r + q) / 2, (r - q) / 2}
    big_q = :math.sqrt(e * e + h * h)
    big_r = :math.sqrt(f * f + g * g)
    new_sweep = if a * d - b * c < 0, do: 1 - sweep, else: sweep

    # A circle has no axis: its rotation is kept as given rather than read off the SVD.
    angle =
      if big_r == 0,
        do: rot,
        else: normalize_degrees((:math.atan2(h, e) + :math.atan2(g, f)) / 2 * 180 / :math.pi())

    {big_q + big_r, abs(big_q - big_r), angle, new_sweep}
  end

  # An ellipse's axis angle is defined modulo a half turn; its canonical form is `[0, 180)`.
  defp normalize_degrees(deg) do
    r = :math.fmod(deg, 180.0)
    if r < 0, do: r + 180.0, else: r
  end

  # -- normalization -----------------------------------------------------------------------

  @doc """
  The smooth commands `S`/`s`/`T`/`t` rewritten as `C`/`c`/`Q`/`q` (spec/10 §1.2, D-36):
  the first control point the reflection of the previous cubic's (for `S`) or quadratic's
  (for `T`) last control point about the current point, else the current point itself.
  Every other command is kept, so relative commands stay relative.

      iex> alias Macaw.Draw.IR.Path
      iex> Path.new() |> Path.move_to(0, 0) |> Path.curve_to(1, 1, 2, 1, 3, 0)
      ...> |> Path.smooth_curve_to(5, -1, 6, 0) |> Path.expand_smooth() |> Map.fetch!(:commands)
      [{:M, 0, 0}, {:C, 1, 1, 2, 1, 3, 0}, {:C, 4, -1, 5, -1, 6, 0}]
  """
  @spec expand_smooth(t()) :: t() | error
  def expand_smooth(%__MODULE__{commands: commands} = path) when is_list(commands) do
    case bad_commands(commands) do
      [] ->
        {expanded, _} = Enum.map_reduce(commands, initial_state(), &expand_smooth_command/2)
        %{path | commands: expanded}

      faults ->
        {:error, faults}
    end
  end

  def expand_smooth(_path), do: Check.bad(:path)

  @doc """
  Every command rewritten as an absolute `M`, `L`, `C`, `Q`, `A` or `Z` drawing the same
  figure (spec/10 §1.2): relative commands resolved against the current point (a leading
  `m` is absolute, as SVG reads it), `H`/`V` as `L`, the smooth commands expanded as
  `expand_smooth/1` does. What a target without relative commands replays.

      iex> alias Macaw.Draw.IR.Path
      iex> Path.new() |> Path.move_to(1, 1) |> Path.line_to_rel(2, 0) |> Path.vertical_to(5)
      ...> |> Path.close() |> Path.absolute() |> Map.fetch!(:commands)
      [{:M, 1, 1}, {:L, 3, 1}, {:L, 3, 5}, :Z]
  """
  @spec absolute(t()) :: t() | error
  def absolute(%__MODULE__{commands: commands} = path) when is_list(commands) do
    case bad_commands(commands) do
      [] ->
        {absolute, _} = Enum.map_reduce(commands, initial_state(), &absolute_command/2)
        %{path | commands: absolute}

      faults ->
        {:error, faults}
    end
  end

  def absolute(_path), do: Check.bad(:path)

  # The walker's state: the current point, the subpath start, the last cubic and quadratic
  # control points (absolute; `nil` when the previous command was not of that kind) and
  # whether the next command is the path's first.
  defp initial_state, do: %{cur: {0, 0}, start: {0, 0}, cubic: nil, quad: nil, first?: true}

  defp expand_smooth_command({:S, x2, y2, x, y}, state) do
    {x1, y1} = reflect(state.cubic, state.cur)
    cmd = {:C, x1, y1, x2, y2, x, y}
    {cmd, step(cmd, state)}
  end

  defp expand_smooth_command({:s, dx2, dy2, dx, dy}, %{cur: {cx, cy}} = state) do
    {x1, y1} = reflect(state.cubic, state.cur)
    cmd = {:c, x1 - cx, y1 - cy, dx2, dy2, dx, dy}
    {cmd, step(cmd, state)}
  end

  defp expand_smooth_command({:T, x, y}, state) do
    {x1, y1} = reflect(state.quad, state.cur)
    cmd = {:Q, x1, y1, x, y}
    {cmd, step(cmd, state)}
  end

  defp expand_smooth_command({:t, dx, dy}, %{cur: {cx, cy}} = state) do
    {x1, y1} = reflect(state.quad, state.cur)
    cmd = {:q, x1 - cx, y1 - cy, dx, dy}
    {cmd, step(cmd, state)}
  end

  defp expand_smooth_command(cmd, state), do: {cmd, step(cmd, state)}

  defp absolute_command(cmd, state) do
    {expanded, _} = expand_smooth_command(cmd, state)
    {absolutize(expanded, state), step(expanded, state)}
  end

  defp absolutize({:M, x, y}, _), do: {:M, x, y}
  defp absolutize({:m, dx, dy}, %{first?: true}), do: {:M, dx, dy}
  defp absolutize({:m, dx, dy}, %{cur: {cx, cy}}), do: {:M, cx + dx, cy + dy}
  defp absolutize({:L, x, y}, _), do: {:L, x, y}
  defp absolutize({:l, dx, dy}, %{cur: {cx, cy}}), do: {:L, cx + dx, cy + dy}
  defp absolutize({:H, x}, %{cur: {_, cy}}), do: {:L, x, cy}
  defp absolutize({:h, dx}, %{cur: {cx, cy}}), do: {:L, cx + dx, cy}
  defp absolutize({:V, y}, %{cur: {cx, _}}), do: {:L, cx, y}
  defp absolutize({:v, dy}, %{cur: {cx, cy}}), do: {:L, cx, cy + dy}
  defp absolutize({:C, _, _, _, _, _, _} = cmd, _), do: cmd

  defp absolutize({:c, dx1, dy1, dx2, dy2, dx, dy}, %{cur: {cx, cy}}),
    do: {:C, cx + dx1, cy + dy1, cx + dx2, cy + dy2, cx + dx, cy + dy}

  defp absolutize({:Q, _, _, _, _} = cmd, _), do: cmd

  defp absolutize({:q, dx1, dy1, dx, dy}, %{cur: {cx, cy}}),
    do: {:Q, cx + dx1, cy + dy1, cx + dx, cy + dy}

  defp absolutize({:A, _, _, _, _, _, _, _} = cmd, _), do: cmd

  defp absolutize({:a, rx, ry, rot, large, sweep, dx, dy}, %{cur: {cx, cy}}),
    do: {:A, rx, ry, rot, large, sweep, cx + dx, cy + dy}

  defp absolutize(:Z, _), do: :Z

  defp reflect(nil, cur), do: cur
  defp reflect({px, py}, {cx, cy}), do: {2 * cx - px, 2 * cy - py}

  defp step({:M, x, y}, state),
    do: %{state | cur: {x, y}, start: {x, y}, cubic: nil, quad: nil, first?: false}

  defp step({:m, dx, dy}, %{first?: true} = state), do: step({:M, dx, dy}, state)
  defp step({:m, dx, dy}, %{cur: {cx, cy}} = state), do: step({:M, cx + dx, cy + dy}, state)
  defp step({:L, x, y}, state), do: %{state | cur: {x, y}, cubic: nil, quad: nil, first?: false}
  defp step({:l, dx, dy}, %{cur: {cx, cy}} = state), do: step({:L, cx + dx, cy + dy}, state)
  defp step({:H, x}, %{cur: {_, cy}} = state), do: step({:L, x, cy}, state)
  defp step({:h, dx}, %{cur: {cx, cy}} = state), do: step({:L, cx + dx, cy}, state)
  defp step({:V, y}, %{cur: {cx, _}} = state), do: step({:L, cx, y}, state)
  defp step({:v, dy}, %{cur: {cx, cy}} = state), do: step({:L, cx, cy + dy}, state)

  defp step({:C, _, _, x2, y2, x, y}, state),
    do: %{state | cur: {x, y}, cubic: {x2, y2}, quad: nil, first?: false}

  defp step({:c, _, _, dx2, dy2, dx, dy}, %{cur: {cx, cy}} = state),
    do: %{state | cur: {cx + dx, cy + dy}, cubic: {cx + dx2, cy + dy2}, quad: nil, first?: false}

  defp step({:Q, x1, y1, x, y}, state),
    do: %{state | cur: {x, y}, cubic: nil, quad: {x1, y1}, first?: false}

  defp step({:q, dx1, dy1, dx, dy}, %{cur: {cx, cy}} = state),
    do: %{state | cur: {cx + dx, cy + dy}, cubic: nil, quad: {cx + dx1, cy + dy1}, first?: false}

  defp step({:A, _, _, _, _, _, x, y}, state), do: step({:L, x, y}, state)

  defp step({:a, _, _, _, _, _, dx, dy}, %{cur: {cx, cy}} = state),
    do: step({:L, cx + dx, cy + dy}, state)

  defp step(:Z, %{start: start} = state),
    do: %{state | cur: start, cubic: nil, quad: nil, first?: false}

  @doc false
  # The faults of a path's commands, each `{[:commands, i], {:bad_command, command}}`
  # (spec/10 §2.5): a command of no shape in spec/10 §1.2.
  @spec bad_commands(list()) :: [Macaw.Layers.Fault.t()]
  def bad_commands(commands) do
    for {command, i} <- Enum.with_index(commands),
        not command?(command),
        do: {[:commands, i], {:bad_command, command}}
  end

  defp command?(:Z), do: true
  defp command?({l, x, y}) when l in [:M, :m, :L, :l, :T, :t], do: numbers?([x, y])
  defp command?({l, v}) when l in [:H, :h, :V, :v], do: is_number(v)
  defp command?({l, _, _, _, _} = c) when l in [:S, :s, :Q, :q], do: numbers?(rest(c))
  defp command?({l, _, _, _, _, _, _} = c) when l in [:C, :c], do: numbers?(rest(c))

  defp command?({l, rx, ry, rot, large, sweep, x, y}) when l in [:A, :a],
    do: numbers?([rx, ry, rot, x, y]) and large in [0, 1] and sweep in [0, 1]

  defp command?(_command), do: false

  defp rest(tuple), do: tuple |> Tuple.to_list() |> tl()
  defp numbers?(values), do: Enum.all?(values, &is_number/1)

  # -- serialization -----------------------------------------------------------------------

  @doc """
  The SVG path data (spec/10 §1.2): commands with no separator, arguments comma-separated,
  every number through `format_number/1`, in work linear in the commands. A command of no
  shape in a path built by hand is written as nothing here; the renderer refuses it as a
  fault (spec/10 §2.5).
  """
  @spec to_string(t()) :: String.t() | error
  def to_string(%__MODULE__{commands: commands}) when is_list(commands),
    do: commands |> Enum.map(&command/1) |> IO.iodata_to_binary()

  def to_string(_path), do: Check.bad(:path)

  defp command({:M, x, y}), do: ["M", format_number(x), ",", format_number(y)]
  defp command({:L, x, y}), do: ["L", format_number(x), ",", format_number(y)]
  defp command({:H, x}), do: ["H", format_number(x)]
  defp command({:V, y}), do: ["V", format_number(y)]

  defp command({letter, x1, y1, x2, y2, x, y}) when letter in [:C, :c],
    do: [Atom.to_string(letter) | numbers([x1, y1, x2, y2, x, y])]

  defp command({letter, x2, y2, x, y}) when letter in [:S, :s, :Q, :q],
    do: [Atom.to_string(letter) | numbers([x2, y2, x, y])]

  defp command({letter, rx, ry, rot, large, sweep, x, y}) when letter in [:A, :a],
    do: [Atom.to_string(letter) | numbers([rx, ry, rot, large, sweep, x, y])]

  defp command({letter, x, y}) when letter in [:m, :l, :T, :t],
    do: [Atom.to_string(letter) | numbers([x, y])]

  defp command({letter, v}) when letter in [:h, :v],
    do: [Atom.to_string(letter), format_number(v)]

  defp command(:Z), do: "Z"
  defp command(_other), do: []

  @doc """
  The one number formatter every serializer shares (spec/10 §1.2; visualize D-12, D-32,
  #812): an integer as-is; a float with at most four decimals, trailing zeros and point
  trimmed, never in exponent notation and never `-0`; a float that rounds to a whole
  number as that integer's digits at any magnitude. A term that is no number is written by
  `Kernel.to_string/1` where it can be, else inspected.

      iex> Enum.map([1.5, 1.0e20, -0.00001, 2.0, 0.1 + 0.2], &Macaw.Draw.IR.Path.format_number/1)
      ["1.5", "100000000000000000000", "0", "2", "0.3"]
  """
  @spec format_number(term()) :: String.t()
  def format_number(n) when is_integer(n), do: Integer.to_string(n)

  def format_number(n) when is_float(n) do
    rounded = Float.round(n, 4)
    whole = trunc(rounded)

    if rounded == whole,
      do: Integer.to_string(whole),
      else: rounded |> :erlang.float_to_binary(decimals: 4) |> trim_zeros()
  end

  def format_number(other) when is_binary(other), do: other
  def format_number(other) when is_atom(other), do: Atom.to_string(other)
  def format_number(other), do: inspect(other)

  defp numbers(values), do: values |> Enum.map(&format_number/1) |> Enum.intersperse(",")

  defp trim_zeros(text) do
    case byte_size(text) - 1 do
      last when binary_part(text, last, 1) == "0" -> trim_zeros(binary_part(text, 0, last))
      _last -> text
    end
  end

  defp push(%__MODULE__{commands: commands} = path, command) when is_list(commands),
    do: %{path | commands: commands ++ [command]}

  defp push(path, command), do: %{path | commands: [command]}
end
