defmodule Macaw.Draw.Layout.Links do
  @moduledoc """
  A parent-child link's path (spec/08 §3.4): a curve, an elbow or a line from the parent's
  position to the child's, vertical or horizontal.

  The positions are the layout's own in either orientation; only the path is oriented, so
  `size: {height, width}` with `:horizontal` is a left-to-right tree:

  | `shape` | `:vertical` | `:horizontal` |
  |---|---|---|
  | `:curve` | `M x0,y0 C x0,ym x1,ym x1,y1`, `ym` the mid-height | `M y0,x0 C ym,x0 ym,x1 y1,x1` |
  | `:elbow` | `M x0,y0 H x1 V y1` | `M y0,x0 V x1 H y1` |
  | `:line` | `M x0,y0 L x1,y1` | `M y0,x0 L y1,x1` |

      iex> path = Macaw.Draw.Layout.Links.path(:elbow, :vertical, {0, 0}, {10, 20})
      iex> path.commands
      [{:M, 0, 0}, {:H, 10}, {:V, 20}]

  A pack's links are always the straight line between the centers. This is visualize's
  `Visualize.Chart.Transform.Layout` `link_path/7` (#127, D-70), answering an IR path.

  `radial/4` is a radial tree's link (spec/08 §15.3), in polar positions about a center.
  """

  alias Macaw.Draw.IR.Path
  alias Macaw.Draw.Layout

  @shapes [:curve, :elbow, :line]
  @orientations [:vertical, :horizontal]

  @typedoc "A link's shape."
  @type shape :: :curve | :elbow | :line
  @typedoc "A link's orientation."
  @type orientation :: :vertical | :horizontal

  @doc "The link shapes: `[:curve, :elbow, :line]`."
  @spec shapes() :: [shape()]
  def shapes, do: @shapes

  @doc "The link orientations: `[:vertical, :horizontal]`."
  @spec orientations() :: [orientation()]
  def orientations, do: @orientations

  @doc """
  The path from `{x0, y0}`, the parent's position, to `{x1, y1}`, the child's, in `shape`
  and `orientation`, each an atom or the string of its spelling (§3.4). An unknown shape
  is `{[], {:unknown, :shape, shape}}`, an unknown orientation
  `{[1], {:unknown, :orientation, orientation}}`, a position that is not two numbers
  `{[n], {:type, :point}}`.
  """
  @spec path(
          shape() | String.t(),
          orientation() | String.t(),
          {number(), number()},
          {number(), number()}
        ) ::
          Path.t() | Layout.error()
  def path(shape, orientation, {x0, y0} = from, {x1, y1} = to)
      when is_number(x0) and is_number(y0) and is_number(x1) and is_number(y1) do
    case {Layout.spell(shape, @shapes), Layout.spell(orientation, @orientations)} do
      {{:ok, s}, {:ok, o}} ->
        Layout.path(commands(s, o, from, to))

      {s, o} ->
        {:error,
         if(s == :error, do: [{[], {:unknown, :shape, shape}}], else: []) ++
           if(o == :error, do: [{[1], {:unknown, :orientation, orientation}}], else: [])}
    end
  end

  def path(shape, orientation, from, to) do
    faults =
      if(is_atom(shape) or is_binary(shape), do: [], else: [{[], {:type, :spelling}}]) ++
        if(is_atom(orientation) or is_binary(orientation),
          do: [],
          else: [{[1], {:type, :spelling}}]
        ) ++
        if(point?(from), do: [], else: [{[2], {:type, :point}}]) ++
        if point?(to), do: [], else: [{[3], {:type, :point}}]

    {:error, faults}
  end

  defp point?({x, y}), do: is_number(x) and is_number(y)
  defp point?(_other), do: false

  @doc false
  # The commands of a checked shape and orientation.
  @spec commands(shape(), orientation(), {number(), number()}, {number(), number()}) :: [tuple()]
  def commands(:curve, :vertical, {x0, y0}, {x1, y1}) do
    ym = (y0 + y1) / 2
    [{:M, x0, y0}, {:C, x0, ym, x1, ym, x1, y1}]
  end

  def commands(:curve, :horizontal, {x0, y0}, {x1, y1}) do
    ym = (y0 + y1) / 2
    [{:M, y0, x0}, {:C, ym, x0, ym, x1, y1, x1}]
  end

  def commands(:elbow, :vertical, {x0, y0}, {x1, y1}), do: [{:M, x0, y0}, {:H, x1}, {:V, y1}]
  def commands(:elbow, :horizontal, {x0, y0}, {x1, y1}), do: [{:M, y0, x0}, {:V, x1}, {:H, y1}]
  def commands(:line, :vertical, {x0, y0}, {x1, y1}), do: [{:M, x0, y0}, {:L, x1, y1}]
  def commands(:line, :horizontal, {x0, y0}, {x1, y1}), do: [{:M, y0, x0}, {:L, y1, x1}]

  @doc """
  A radial link from the parent at `{a0, r0}` to the child at `{a1, r1}`, angles in radians
  clockwise from 12 o'clock about `center` (spec/08 §15.3):

  - `:curve`: d3's `linkRadial`, a cubic with control points at the mid radius
    `(r0 + r1) / 2`, at the parent's angle and at the child's;
  - `:elbow`: an arc at the parent's radius from its angle to the child's, the shorter way,
    then the radial line out to the child;
  - `:line`: the straight segment.

  An unknown shape is `{[], {:unknown, :shape, shape}}`, a position or center that is not
  two numbers `{[n], {:type, :point}}`.

      iex> path = Macaw.Draw.Layout.Links.radial(:line, {0, 0}, {0, 10}, {5, 5})
      iex> path.commands
      [{:M, 5.0, 5.0}, {:L, 5.0, -5.0}]
  """
  @spec radial(
          shape() | String.t(),
          {number(), number()},
          {number(), number()},
          {number(), number()}
        ) :: Path.t() | Layout.error()
  def radial(shape, {a0, r0} = from, {a1, r1} = to, {cx, cy} = center)
      when is_number(a0) and is_number(r0) and is_number(a1) and is_number(r1) and
             is_number(cx) and is_number(cy) do
    case Layout.spell(shape, @shapes) do
      {:ok, s} -> Layout.path(radial_commands(s, from, to, center))
      :error -> {:error, [{[], {:unknown, :shape, shape}}]}
    end
  end

  def radial(shape, from, to, center) do
    faults =
      if(is_atom(shape) or is_binary(shape), do: [], else: [{[], {:type, :spelling}}]) ++
        for {p, i} <- [{from, 1}, {to, 2}, {center, 3}], not point?(p), do: {[i], {:type, :point}}

    {:error, faults}
  end

  @doc false
  # The commands of a checked radial shape.
  @spec radial_commands(shape(), {number(), number()}, {number(), number()}, {number(), number()}) ::
          [tuple()]
  def radial_commands(:curve, {a0, r0}, {a1, r1}, center) do
    rm = (r0 + r1) / 2
    {x0, y0} = polar(a0, r0, center)
    {x1, y1} = polar(a0, rm, center)
    {x2, y2} = polar(a1, rm, center)
    {x3, y3} = polar(a1, r1, center)
    [{:M, x0, y0}, {:C, x1, y1, x2, y2, x3, y3}]
  end

  def radial_commands(:elbow, {a0, r0}, {a1, r1}, center) do
    {x0, y0} = polar(a0, r0, center)
    {xa, ya} = polar(a1, r0, center)
    {x1, y1} = polar(a1, r1, center)
    delta = :math.atan2(:math.sin(a1 - a0), :math.cos(a1 - a0))

    if r0 == 0 or delta == 0,
      do: [{:M, x0, y0}, {:L, x1, y1}],
      else: [
        {:M, x0, y0},
        {:A, r0, r0, 0, 0, if(delta > 0, do: 1, else: 0), xa, ya},
        {:L, x1, y1}
      ]
  end

  def radial_commands(:line, {a0, r0}, {a1, r1}, center) do
    {x0, y0} = polar(a0, r0, center)
    {x1, y1} = polar(a1, r1, center)
    [{:M, x0, y0}, {:L, x1, y1}]
  end

  @doc false
  # The point at angle `a`, clockwise from 12 o'clock, and radius `r` about `center`.
  @spec polar(number(), number(), {number(), number()}) :: {float(), float()}
  def polar(a, r, {cx, cy}), do: {cx + r * :math.sin(a), cy - r * :math.cos(a)}

  @doc false
  # The straight segment between two points: a pack's, a force layout's link.
  @spec line({number(), number()}, {number(), number()}) :: Path.t()
  def line({x0, y0}, {x1, y1}), do: Layout.path([{:M, x0, y0}, {:L, x1, y1}])
end
