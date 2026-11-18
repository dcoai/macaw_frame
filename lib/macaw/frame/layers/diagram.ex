defmodule Macaw.Frame.Layers.Diagram do
  @moduledoc false
  # What the diagram kinds share (spec/04 §5.2): the node shapes, the edge markers and
  # dashes, a label's lines fitted to a box by the text estimate, and the theme's
  # furniture colors they draw in. Every color is a theme role resolved in the layer's
  # mode, never a literal.

  alias Macaw.Draw.IR.{Element, Path}
  alias Macaw.Draw.Text
  alias Macaw.Frame.Transforms.Diagrams
  alias Macaw.Layers.Color

  @shapes ~w(rect round stadium circle diamond hexagon parallelogram cylinder actor note)
  @markers ~w(none arrow open diamond open_diamond circle cross one zero_or_one one_or_many zero_or_many)
  @lines ~w(solid dashed dotted thick)
  @leading 1.2
  # A marker's length along its edge.
  @marker 8

  @doc false
  @spec shapes() :: [String.t()]
  def shapes, do: @shapes

  @doc false
  @spec markers() :: [String.t()]
  def markers, do: @markers

  @doc false
  @spec lines() :: [String.t()]
  def lines, do: @lines

  @doc false
  # A theme furniture role's color in the layer's mode (`"text"`, `"background"`,
  # `"surface"`, `"grid"`).
  @spec role(map(), String.t()) :: term()
  def role(ctx, name) do
    case Color.resolve({:color, name}, ctx.theme, ctx.mode) do
      {:ok, %Color{} = literal} -> Color.to_css(literal)
      {:ok, written} -> written
      {:error, _faults} -> "currentColor"
    end
  end

  @doc false
  # The measuring options of a diagram layer's text: the Frame's measurer, the model's
  # (macaw_layers#59), and the font family of its style, else of its theme.
  @spec measure(map()) :: keyword()
  def measure(%{model: model, theme: theme} = ctx) do
    measure = Macaw.Frame.Text.measure(model, theme)

    case ctx |> Map.get(:static, %{}) |> Map.get(:font_family) do
      family when is_binary(family) -> Keyword.put(measure, :font, family)
      _theme_s -> measure
    end
  end

  @doc false
  # The font size of a layer's style, `12` without one.
  @spec font_size(map()) :: number()
  def font_size(%{static: static}) do
    case Map.get(static, :font_size) do
      n when is_number(n) and n > 0 -> n
      {n, :px} when is_number(n) and n > 0 -> n
      _none -> 12
    end
  end

  @doc false
  # A spelling read as one of `known`, else `default`; never an atom.
  @spec spelled(term(), [String.t()], String.t()) :: String.t()
  def spelled(value, known, default) do
    name = Diagrams.name(value)
    if name in known, do: name, else: default
  end

  # -- shapes --------------------------------------------------------------------------------

  @doc false
  # A node's shape at its box centered at `(x, y)`, `w` × `h`: one or more elements, the
  # outline first.
  @spec shape(String.t(), number(), number(), number(), number(), map()) :: [Element.t()]
  def shape("circle", x, y, w, h, style), do: [Element.circle(x, y, max(w, h) / 2, style)]

  def shape("actor", x, y, w, h, style) do
    {x0, y0, _x1, y1} = box(x, y, w, h)
    s = min(w, h) / 4
    head = y0 + s / 2
    neck = head + s / 2
    hip = neck + s * 1.2

    figure =
      Path.new()
      |> Path.move_to(x, neck)
      |> Path.line_to(x, hip)
      |> Path.move_to(x - s, neck + s / 2)
      |> Path.line_to(x + s, neck + s / 2)
      |> Path.move_to(x - s, hip + s)
      |> Path.line_to(x, hip)
      |> Path.line_to(x + s, hip + s)

    [
      Element.rect(x0, y0, w, y1 - y0, Map.merge(style, %{fill: "none", stroke: "none"})),
      Element.circle(x, head, s / 2, style),
      Element.path(figure, Map.put(style, :fill, "none"))
    ]
  end

  def shape("cylinder", x, y, w, h, style) do
    {x0, y0, x1, y1} = box(x, y, w, h)
    ry = min(h / 6, 8)
    rx = w / 2

    body =
      Path.new()
      |> Path.move_to(x0, y0 + ry)
      |> Path.arc_to(rx, ry, 0, 0, 1, x1, y0 + ry)
      |> Path.line_to(x1, y1 - ry)
      |> Path.arc_to(rx, ry, 0, 0, 1, x0, y1 - ry)
      |> Path.close()

    rim = Path.new() |> Path.move_to(x0, y0 + ry) |> Path.arc_to(rx, ry, 0, 0, 0, x1, y0 + ry)
    [Element.path(body, style), Element.path(rim, Map.put(style, :fill, "none"))]
  end

  def shape("note", x, y, w, h, style) do
    {x0, y0, x1, y1} = box(x, y, w, h)
    f = min(10, min(w, h) / 3)

    outline =
      polygon([{x0, y0}, {x1 - f, y0}, {x1, y0 + f}, {x1, y1}, {x0, y1}])

    fold =
      Path.new()
      |> Path.move_to(x1 - f, y0)
      |> Path.line_to(x1 - f, y0 + f)
      |> Path.line_to(x1, y0 + f)

    [Element.path(outline, style), Element.path(fold, Map.put(style, :fill, "none"))]
  end

  def shape(name, x, y, w, h, style), do: [Element.path(outline(name, x, y, w, h), style)]

  defp outline("round", x, y, w, h), do: rounded(x, y, w, h, min(8, min(w, h) / 4))
  defp outline("stadium", x, y, w, h), do: rounded(x, y, w, h, min(w, h) / 2)

  defp outline("diamond", x, y, w, h) do
    {x0, y0, x1, y1} = box(x, y, w, h)
    polygon([{x, y0}, {x1, y}, {x, y1}, {x0, y}])
  end

  defp outline("hexagon", x, y, w, h) do
    {x0, y0, x1, y1} = box(x, y, w, h)
    i = min(h / 4, w / 4)
    polygon([{x0 + i, y0}, {x1 - i, y0}, {x1, y}, {x1 - i, y1}, {x0 + i, y1}, {x0, y}])
  end

  defp outline("parallelogram", x, y, w, h) do
    {x0, y0, x1, y1} = box(x, y, w, h)
    s = min(h / 4, w / 4)
    polygon([{x0 + s, y0}, {x1, y0}, {x1 - s, y1}, {x0, y1}])
  end

  defp outline(_rect, x, y, w, h) do
    {x0, y0, x1, y1} = box(x, y, w, h)
    polygon([{x0, y0}, {x1, y0}, {x1, y1}, {x0, y1}])
  end

  defp box(x, y, w, h), do: {x - w / 2, y - h / 2, x + w / 2, y + h / 2}

  defp polygon([{x, y} | rest]) do
    rest
    |> Enum.reduce(Path.new() |> Path.move_to(x, y), fn {a, b}, path ->
      Path.line_to(path, a, b)
    end)
    |> Path.close()
  end

  defp rounded(x, y, w, h, r) do
    {x0, y0, x1, y1} = box(x, y, w, h)

    Path.new()
    |> Path.move_to(x0 + r, y0)
    |> Path.line_to(x1 - r, y0)
    |> Path.arc_to(r, r, 0, 0, 1, x1, y0 + r)
    |> Path.line_to(x1, y1 - r)
    |> Path.arc_to(r, r, 0, 0, 1, x1 - r, y1)
    |> Path.line_to(x0 + r, y1)
    |> Path.arc_to(r, r, 0, 0, 1, x0, y1 - r)
    |> Path.line_to(x0, y0 + r)
    |> Path.arc_to(r, r, 0, 0, 1, x0 + r, y0)
    |> Path.close()
  end

  # -- labels --------------------------------------------------------------------------------

  @doc false
  # A label's lines fitted to `width` by the Frame's measurer (`measure/1`, the estimate by
  # default): each line wrapped at its words, at most `max_lines`, the last of a cut cut
  # short with an ellipsis.
  @spec fit(term(), number(), number(), pos_integer(), keyword()) :: [String.t()]
  def fit(label, width, font_size, max_lines, measure) do
    lines =
      label
      |> Diagrams.lines()
      |> Enum.flat_map(&wrap(&1, width, font_size, measure))

    if length(lines) <= max_lines do
      lines
    else
      kept = Enum.take(lines, max(max_lines, 1))
      List.update_at(kept, -1, &(&1 <> "…"))
    end
  end

  defp wrap("", _width, _fs, _measure), do: [""]

  defp wrap(line, width, fs, measure) do
    if Text.width(line, fs, measure) <= width do
      [line]
    else
      line
      |> String.split(" ", trim: true)
      |> Enum.reduce([], fn word, acc ->
        case acc do
          [] ->
            [word]

          [current | done] ->
            joined = current <> " " <> word

            if Text.width(joined, fs, measure) <= width,
              do: [joined | done],
              else: [word, current | done]
        end
      end)
      |> Enum.reverse()
    end
  end

  @doc false
  # The text elements of `lines` stacked around `(x, y)`, each in `style`; a node's
  # compartments: lines after the first set apart by a rule when `rules` gives the box's
  # left and right edges.
  @spec texts([String.t()], number(), number(), number(), map()) :: [Element.t()]
  def texts(lines, x, y, font_size, style) do
    n = length(lines)
    step = font_size * @leading

    lines
    |> Enum.with_index()
    |> Enum.reject(fn {line, _i} -> line == "" end)
    |> Enum.map(fn {line, i} ->
      Element.text(line,
        x: x,
        y: y + (i - (n - 1) / 2) * step,
        dy: "0.35em",
        style: style
      )
    end)
  end

  @doc false
  # The `y` of the rule under a label's first line, of `n` lines centered at `y`.
  @spec rule_y(pos_integer(), number(), number()) :: number()
  def rule_y(n, y, font_size), do: y + (1 - (n - 1) / 2 - 0.5) * font_size * @leading

  # -- edges ---------------------------------------------------------------------------------

  @doc false
  # The dash and width a line kind draws with.
  @spec line_style(String.t()) :: map()
  def line_style("dashed"), do: %{stroke_dasharray: "6 4"}
  def line_style("dotted"), do: %{stroke_dasharray: "2 3"}
  def line_style("thick"), do: %{stroke_width: 3}
  def line_style(_solid), do: %{}

  @doc false
  # A marker at `(x, y)` pointing along `angle` (radians, 0 along +x, y down), filled with
  # `ink` or hollow over `paper`: none, one element, or several.
  @spec marker(String.t(), number(), number(), number() | nil, term(), term()) :: [Element.t()]
  def marker(_name, _x, _y, nil, _ink, _paper), do: []
  def marker("none", _x, _y, _angle, _ink, _paper), do: []

  def marker("arrow", x, y, a, ink, _paper),
    do: [Element.path(triangle(x, y, a), %{fill: ink, stroke: ink})]

  def marker("open", x, y, a, ink, paper),
    do: [Element.path(triangle(x, y, a), %{fill: paper, stroke: ink})]

  def marker("diamond", x, y, a, ink, _paper),
    do: [Element.path(rhomb(x, y, a), %{fill: ink, stroke: ink})]

  def marker("open_diamond", x, y, a, ink, paper),
    do: [Element.path(rhomb(x, y, a), %{fill: paper, stroke: ink})]

  def marker("circle", x, y, a, ink, paper) do
    {cx, cy} = at(x, y, a, @marker / 2, 0)
    [Element.circle(cx, cy, @marker / 2, %{fill: paper, stroke: ink})]
  end

  def marker("cross", x, y, a, ink, _paper) do
    {cx, cy} = at(x, y, a, @marker, 0)
    d = @marker / 2

    path =
      Path.new()
      |> Path.move_to(cx - d * c(a + 0.785), cy - d * s(a + 0.785))
      |> Path.line_to(cx + d * c(a + 0.785), cy + d * s(a + 0.785))
      |> Path.move_to(cx - d * c(a - 0.785), cy - d * s(a - 0.785))
      |> Path.line_to(cx + d * c(a - 0.785), cy + d * s(a - 0.785))

    [Element.path(path, %{fill: "none", stroke: ink})]
  end

  # Crow's-foot ends (an ER diagram's cardinalities, spec/13 §7.3): a bar for one, a ring
  # for zero, a foot for many, the nearer mark at the end.
  def marker("one", x, y, a, ink, _paper),
    do: [
      Element.path(Path.concat([bar(x, y, a, @marker), bar(x, y, a, 1.5 * @marker)]), %{
        fill: "none",
        stroke: ink
      })
    ]

  def marker("zero_or_one", x, y, a, ink, paper),
    do: [
      Element.path(bar(x, y, a, @marker), %{fill: "none", stroke: ink}),
      ring(x, y, a, 2 * @marker, ink, paper)
    ]

  def marker("one_or_many", x, y, a, ink, _paper),
    do: [
      Element.path(Path.concat([foot(x, y, a), bar(x, y, a, 1.5 * @marker)]), %{
        fill: "none",
        stroke: ink
      })
    ]

  def marker("zero_or_many", x, y, a, ink, paper),
    do: [
      Element.path(foot(x, y, a), %{fill: "none", stroke: ink}),
      ring(x, y, a, 2 * @marker, ink, paper)
    ]

  def marker(_unknown, _x, _y, _a, _ink, _paper), do: []

  defp rhomb(x, y, a),
    do:
      closed([
        {x, y},
        at(x, y, a, @marker, 0.4),
        at(x, y, a, 2 * @marker, 0),
        at(x, y, a, @marker, -0.4)
      ])

  defp triangle(x, y, a),
    do: closed([{x, y}, at(x, y, a, @marker, 0.4), at(x, y, a, @marker, -0.4)])

  defp bar(x, y, a, back) do
    {bx, by} = at(x, y, a, back, 0)
    d = @marker / 2

    Path.new()
    |> Path.move_to(bx - d * s(a), by + d * c(a))
    |> Path.line_to(bx + d * s(a), by - d * c(a))
  end

  defp foot(x, y, a) do
    root = at(x, y, a, @marker, 0)
    d = @marker / 2
    left = {x - d * s(a), y + d * c(a)}
    right = {x + d * s(a), y - d * c(a)}

    Enum.reduce([left, {x, y}, right], Path.new(), fn {ex, ey}, path ->
      path |> Path.move_to(elem(root, 0), elem(root, 1)) |> Path.line_to(ex, ey)
    end)
  end

  defp ring(x, y, a, back, ink, paper) do
    {cx, cy} = at(x, y, a, back, 0)
    Element.circle(cx, cy, @marker / 3, %{fill: paper, stroke: ink})
  end

  # The point `back` behind `(x, y)` along the bearing `a`, `side` of `back` across it.
  defp at(x, y, a, back, side),
    do: {x - back * c(a) - side * back * s(a), y - back * s(a) + side * back * c(a)}

  defp c(a), do: :math.cos(a)
  defp s(a), do: :math.sin(a)

  defp closed([{x, y} | rest]) do
    rest
    |> Enum.reduce(Path.new() |> Path.move_to(x, y), fn {a, b}, path ->
      Path.line_to(path, a, b)
    end)
    |> Path.close()
  end

  @doc false
  # The point halfway along a path by its length, `nil` for an empty one.
  @spec midpoint(term()) :: {number(), number()} | nil
  def midpoint(%Path{commands: commands}) when is_list(commands) do
    case Diagrams.points(commands, {0, 0}, []) do
      [] ->
        nil

      [only] ->
        only

      [first | _] = points ->
        segments = Enum.zip(points, tl(points))
        total = Enum.reduce(segments, 0, fn {p, q}, sum -> sum + dist(p, q) end)
        walk(segments, total / 2, first)
    end
  end

  def midpoint(_path), do: nil

  defp walk([], _left, last), do: last

  defp walk([{{x0, y0} = p, {x1, y1} = q} | rest], left, _last) do
    d = dist(p, q)

    if d >= left and d > 0 do
      t = left / d
      {x0 + t * (x1 - x0), y0 + t * (y1 - y0)}
    else
      walk(rest, left - d, q)
    end
  end

  defp dist({x0, y0}, {x1, y1}), do: :math.sqrt((x1 - x0) * (x1 - x0) + (y1 - y0) * (y1 - y0))
end
