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

  @doc false
  # The straight segment between two points: a pack's, a force layout's link.
  @spec line({number(), number()}, {number(), number()}) :: Path.t()
  def line({x0, y0}, {x1, y1}), do: Layout.path([{:M, x0, y0}, {:L, x1, y1}])
end
