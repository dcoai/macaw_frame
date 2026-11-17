defmodule Macaw.Draw.Render.Canvas do
  @moduledoc """
  The canvas commands (spec/10 §4.1), copied from visualize's `Visualize.Backend.Canvas`,
  `Visualize.Backend.Canvas.Arc` and `Visualize.Backend.Canvas.Output`: a scene written as
  Canvas 2D commands.

  | Function | Option | Default | Meaning |
  |---|---|---|---|
  | every function | `:format` | `:json` | `:commands`, a list of `{name, args}` terms; `:json`, an iolist of a JSON array of `{"cmd": name, "args": [...]}` with no whitespace |
  | `render_path/2` | `:style` | `%{}` | the style the path is drawn in |
  | every function | `:resolve` | `:literal` | the theme resolution the scene was drawn in; a canvas takes literal colors |

  **Every command names a Canvas 2D method or property** (visualize D-37), a `set_<name>`
  command the property `<name>`, but the seven the replay runs itself (§7.9):
  `nonScalingLineWidth`, `linearGradient`, `radialGradient`, `hatchPattern`,
  `rotate_around`, `motion` and `motionEnd` (`replayed/0`). visualize's `:js` script output
  and its root wrapper with an inline `<script>` are not carried over: a page evaluates no
  script (macaw spec/10 §1).

  **Commands per node** (§4.1): a leaf's setup (its transform's commands, then its style's
  setup) is its own, inside `save`/`restore` when it is not empty (visualize D-179);
  `:path` → `beginPath`, the path's commands, the apply; `:rect` → `rect`; `:circle` →
  `arc(cx, cy, r, 0, 2π)`; `:ellipse` → `ellipse`; `:line` → `moveTo`, `lineTo` and only a
  stroke; `:polyline`, `:polygon` → `moveTo` then `lineTo`s, a polygon closed; `:text` →
  its text style, `strokeText` first where `stroke_first?/2`, then `fillText` where it
  `fills?/2`, one per `tspan` line; `:group` → `save`, transform, style setup, children,
  `restore`; `:root` → its children; `:image` → `drawImage`; a clipped node → `save`, its
  transform, `beginPath`, the shape's geometry, `clip` (inside) or the ±100,000
  rectangle and `clip("evenodd")` (outside), its own commands without its transform,
  `restore`; definitions, `:title` and `:desc` → nothing.

  **The style** (§4.1.1): `set_fillStyle`, `set_strokeStyle`, `set_lineWidth` or
  `nonScalingLineWidth`, `set_globalCompositeOperation`, an effect's shadow or filter,
  `set_lineCap`, `set_lineJoin`, `setLineDash`, `set_lineDashOffset` and
  `set_globalAlpha`, each for a key present. **The apply** is `fill` where the node
  `fills?/2`, then `stroke` where it `strokes?/2`, each at its paint's own opacity. **A
  node's opacity composes** (§2.3, visualize D-304): a child's `opacity` is written as the
  product of its own and every group's above it. **A paint is drawn, not set** (D-175): a
  gradient over the node's tight box, a hatch from the user-space origin, inside
  `save`/`restore`. **Motion spans** (D-176): a node with `"data-mw-id"` is drawn between
  `motion(id, box, transitions [, animation [, enter, exit]])` and `motionEnd`.

  **Faults** (§2.5): a scene is checked as the SVG renderer checks it before a command is
  written, so a node no target can write is the same fault on each; the JSON serializer
  refuses a command of no known shape with `{:bad_command, command}`.
  """

  @behaviour Macaw.Draw.Render.Target

  alias Macaw.Draw.IR.{Arc, Element, Motion, Path, Transform}
  alias Macaw.Draw.IR.Paint, as: IRPaint
  alias Macaw.Draw.Render.Paint
  alias Macaw.Draw.Render.SVG
  alias Macaw.Draw.Scale.Check

  @typedoc "A canvas command: a method or property name and its arguments."
  @type command :: {atom(), list()}

  @typedoc "A refusal: faults with their paths."
  @type error :: {:error, [Macaw.Layers.Fault.t()]}

  @replayed [
    :nonScalingLineWidth,
    :linearGradient,
    :radialGradient,
    :hatchPattern,
    :rotate_around,
    :motion,
    :motionEnd
  ]

  # The Canvas 2D methods the commands call, and the properties a `set_` command sets.
  @methods [
    :arc,
    :beginPath,
    :bezierCurveTo,
    :clip,
    :closePath,
    :drawImage,
    :ellipse,
    :fill,
    :fillText,
    :lineTo,
    :moveTo,
    :quadraticCurveTo,
    :rect,
    :restore,
    :rotate,
    :save,
    :scale,
    :setLineDash,
    :stroke,
    :strokeText,
    :transform,
    :translate
  ]

  @properties [
    :set_fillStyle,
    :set_strokeStyle,
    :set_lineWidth,
    :set_lineCap,
    :set_lineJoin,
    :set_lineDashOffset,
    :set_globalAlpha,
    :set_globalCompositeOperation,
    :set_shadowColor,
    :set_shadowBlur,
    :set_shadowOffsetX,
    :set_shadowOffsetY,
    :set_filter,
    :set_font,
    :set_textAlign
  ]

  @options [:format, :style, :resolve]

  @doc """
  The seven commands that name no Canvas 2D method or property, which the replay runs
  itself (§4.1, §7.9).
  """
  @spec replayed() :: [atom()]
  def replayed, do: @replayed

  @doc "The Canvas 2D methods the commands call, and the `set_` commands of its properties."
  @spec canvas_names() :: %{methods: [atom()], properties: [atom()]}
  def canvas_names, do: %{methods: @methods, properties: @properties}

  # -- the target --------------------------------------------------------------------------

  @doc """
  A path alone: the `:style` option's setup, `beginPath`, the path's commands and its
  draws.

      iex> path = Macaw.Draw.IR.Path.from_commands([{:M, 0, 0}, {:L, 4, 0}])
      iex> Macaw.Draw.Render.Canvas.render_path(path, format: :commands, style: %{stroke: "#000", fill: :none})
      {:ok, [{:set_strokeStyle, ["#000"]}, {:beginPath, []}, {:moveTo, [0, 0]}, {:lineTo, [4, 0]}, {:stroke, []}]}
  """
  @impl true
  @spec render_path(Path.t(), keyword()) :: {:ok, [command()] | iodata()} | error
  def render_path(%Path{commands: commands} = path, opts) when is_list(opts) do
    style = Keyword.get(opts, :style, %{})

    faults =
      option_faults(opts) ++
        if(is_map(style), do: [], else: [{[], {:bad_option, :style, style}}]) ++
        if(is_list(commands),
          do: Path.bad_commands(commands),
          else: [{[], {:missing_attr, :commands}}]
        )

    case faults do
      [] ->
        node = %Element{type: :path, path: path, style: style}

        output(
          style_setup(style) ++ [{:beginPath, []}] ++ path_data(path) ++ paint_draws(node, %{}),
          opts
        )

      faults ->
        {:error, faults}
    end
  end

  def render_path(path, opts),
    do: Check.types([{path, {:struct, Path, :path}}, {opts, :list}])

  @doc """
  A node and everything under it, as commands or JSON.

      iex> Macaw.Draw.Render.Canvas.render_node(Macaw.Draw.IR.Element.circle(1, 2, 3, %{fill: "#f00"}), format: :commands)
      {:ok, [{:save, []}, {:set_fillStyle, ["#f00"]}, {:beginPath, []}, {:arc, [1, 2, 3, 0, 6.283185307179586]}, {:fill, []}, {:restore, []}]}
  """
  @impl true
  @spec render_node(Element.t(), keyword()) :: {:ok, [command()] | iodata()} | error
  def render_node(%Element{} = node, opts) when is_list(opts) do
    case option_faults(opts) ++ SVG.faults(node) do
      [] -> output(commands(node, %{}), opts)
      faults -> {:error, faults}
    end
  end

  def render_node(node, opts),
    do: Check.types([{node, {:struct, Element, :element}}, {opts, :list}])

  @doc "A list of nodes, their commands in order."
  @impl true
  @spec render_scene([Element.t()], keyword()) :: {:ok, [command()] | iodata()} | error
  def render_scene(nodes, opts) when is_list(nodes) and is_list(opts) do
    faults =
      option_faults(opts) ++
        (nodes |> Enum.with_index() |> Enum.flat_map(fn {node, i} -> SVG.faults(node, [i]) end))

    case faults do
      [] -> output(Enum.flat_map(nodes, &commands(&1, %{})), opts)
      faults -> {:error, faults}
    end
  end

  def render_scene(nodes, opts), do: Check.types([{nodes, :list}, {opts, :list}])

  defp option_faults(opts) do
    for item <- opts, fault = option_fault(item), do: fault
  end

  defp option_fault({:format, format}) when format in [:commands, :json], do: nil
  defp option_fault({:resolve, resolve}) when resolve in [:literal, :css], do: nil

  defp option_fault({key, _value}) when key in @options and key not in [:format, :resolve],
    do: nil

  defp option_fault({key, value}), do: {[], {:bad_option, key, value}}
  defp option_fault(other), do: {[], {:bad_option, :option, other}}

  defp output(commands, opts) do
    case Keyword.get(opts, :format, :json) do
      :commands -> {:ok, commands}
      :json -> json(commands)
    end
  end

  @doc """
  Commands as a JSON array of `{"cmd": name, "args": [...]}`, with no whitespace: strings
  escaped, numbers formatted as path data is (`Macaw.Draw.IR.Path.format_number/1`), a
  `set_` command named as it is. A command of no known shape is `{[i], {:bad_command,
  command}}`, `i` its index, where visualize raised.

      iex> {:ok, json} = Macaw.Draw.Render.Canvas.json([{:moveTo, [0, 1.5]}, {:set_fillStyle, ["#f00"]}])
      iex> IO.iodata_to_binary(json)
      ~s([{"cmd":"moveTo","args":[0,1.5]},{"cmd":"set_fillStyle","args":["#f00"]}])
  """
  @spec json([command()]) :: {:ok, iodata()} | error
  def json(commands) when is_list(commands) do
    {items, faults} =
      commands
      |> Enum.with_index()
      |> Enum.map_reduce([], fn {command, i}, faults ->
        case json_item(command) do
          {:ok, item} -> {item, faults}
          :error -> {[], [{[i], {:bad_command, command}} | faults]}
        end
      end)

    case faults do
      [] -> {:ok, ["[", Enum.intersperse(items, ","), "]"]}
      faults -> {:error, Enum.reverse(faults)}
    end
  end

  def json(_commands), do: Check.bad(:list)

  @doc false
  # One command's JSON object, or `:error` for one of no known shape.
  @spec json_item(term()) :: {:ok, iodata()} | :error
  def json_item({:motion, args}) when is_list(args),
    do: {:ok, [~s({"cmd":"motion","args":), Motion.json(args), "}"]}

  def json_item({cmd, args}) when is_atom(cmd) and is_list(args) do
    if known?(cmd) do
      case json_values(args, []) do
        {:ok, values} ->
          {:ok, [~s({"cmd":"), Atom.to_string(cmd), ~s(","args":[), values, "]}"]}

        :error ->
          :error
      end
    else
      :error
    end
  end

  def json_item(_other), do: :error

  defp known?(cmd), do: cmd in @methods or cmd in @properties or cmd in @replayed

  defp json_values([], acc), do: {:ok, acc |> Enum.reverse() |> Enum.intersperse(",")}

  defp json_values([value | rest], acc) do
    case json_value(value) do
      :error -> :error
      json -> json_values(rest, [json | acc])
    end
  end

  defp json_value(nil), do: "null"
  defp json_value(v) when is_boolean(v), do: Atom.to_string(v)
  defp json_value(v) when is_number(v), do: Path.format_number(v)
  defp json_value(v) when is_binary(v), do: ["\"", escape(v), "\""]
  defp json_value(v) when is_atom(v), do: ["\"", Atom.to_string(v), "\""]

  defp json_value(v) when is_list(v) do
    case json_values(v, []) do
      {:ok, values} -> ["[", values, "]"]
      :error -> :error
    end
  end

  defp json_value(_other), do: :error

  # A string with nothing to escape, nearly every one a stream carries, is written as it is.
  defp escape(string) do
    if plain?(string), do: string, else: escaped(string)
  end

  defp plain?(<<c, _rest::binary>>) when c in [?", ?\\] or c < 0x20, do: false
  defp plain?(<<_c, rest::binary>>), do: plain?(rest)
  defp plain?(<<>>), do: true

  defp escaped(string) do
    for <<c::utf8 <- string>>, into: "" do
      case c do
        ?" -> ~S(\")
        ?\\ -> ~S(\\)
        ?\n -> ~S(\n)
        ?\r -> ~S(\r)
        ?\t -> ~S(\t)
        c when c < 0x20 -> "\\u" <> String.pad_leading(Integer.to_string(c, 16), 4, "0")
        c -> <<c::utf8>>
      end
    end
  end

  @doc """
  A path's commands, absolute: `moveTo`, `lineTo`, `bezierCurveTo`, `quadraticCurveTo`,
  `closePath`, and an arc as `ellipse` by the endpoint-to-center conversion (a zero radius
  a `lineTo`, nothing when its end is the current point).

  A path opens at the origin, as `Macaw.Draw.IR.Path.absolute/1` walks it, so one whose
  first command that draws is no move begins with `moveTo(0, 0)`. A canvas has no such
  point: its first `lineTo` would open the subpath where it ends, and a `closePath` would
  return there, not to the origin this walk returns to, so an arc after it would be drawn
  from a point the canvas is not at (macaw_frame#85).

      iex> Macaw.Draw.Render.Canvas.path_data(Macaw.Draw.IR.Path.from_commands([{:M, 1, 2}, {:l, 3, 0}, :Z]))
      [{:moveTo, [1, 2]}, {:lineTo, [4, 2]}, {:closePath, []}]
  """
  @spec path_data(Path.t()) :: [command()] | error
  def path_data(%Path{} = path) do
    case Path.absolute(path) do
      %Path{commands: commands} ->
        {canvas, _} =
          Enum.flat_map_reduce(commands, {{0, 0}, {0, 0}}, fn cmd, {cur, start} ->
            command(cmd, cur, start)
          end)

        opened(commands, canvas)

      {:error, faults} ->
        {:error, faults}
    end
  end

  def path_data(_path), do: Check.bad(:path)

  defp command({:M, x, y}, _cur, _start), do: {[{:moveTo, [x, y]}], {{x, y}, {x, y}}}
  defp command({:L, x, y}, _cur, start), do: {[{:lineTo, [x, y]}], {{x, y}, start}}

  defp command({:C, x1, y1, x2, y2, x, y}, _cur, start),
    do: {[{:bezierCurveTo, [x1, y1, x2, y2, x, y]}], {{x, y}, start}}

  defp command({:Q, x1, y1, x, y}, _cur, start),
    do: {[{:quadraticCurveTo, [x1, y1, x, y]}], {{x, y}, start}}

  defp command({:A, rx, ry, rot, large, sweep, x, y}, cur, start),
    do: {Arc.to_command(cur, {x, y}, rx, ry, rot, large, sweep), {{x, y}, start}}

  defp command(:Z, _cur, start), do: {[{:closePath, []}], {start, start}}

  # The canvas's subpath opened at the origin the walk starts from, unless a move is the
  # first command that draws: a `closePath` before any is a canvas no-op, as a `Z` at the
  # origin is to the walk.
  defp opened(commands, canvas) do
    case Enum.drop_while(commands, &(&1 == :Z)) do
      [] -> canvas
      [{:M, _, _} | _] -> canvas
      _drawn -> [{:moveTo, [0, 0]} | canvas]
    end
  end

  # -- a node's commands -----------------------------------------------------------------

  @doc false
  # The commands of a checked node in the style `inherited` its groups give it.
  @spec commands(Element.t(), map()) :: [command()]
  def commands(%Element{attrs: %{"data-mw-id" => id} = attrs} = node, inherited) do
    bare = %{node | attrs: Map.delete(attrs, "data-mw-id")}
    [{:motion, span(id, node, inherited)}] ++ commands(bare, inherited) ++ [{:motionEnd, []}]
  end

  def commands(%Element{clip: %{shape: shape, keep: keep}} = node, inherited) do
    region =
      case keep do
        :inside ->
          geometry(shape) ++ [{:clip, []}]

        :outside ->
          [{:rect, [-100_000, -100_000, 200_000, 200_000]}] ++
            geometry(shape) ++ [{:clip, ["evenodd"]}]
      end

    [{:save, []}] ++
      transform(node.transform) ++
      [{:beginPath, []}] ++
      region ++ commands(%{node | clip: nil, transform: nil}, inherited) ++ [{:restore, []}]
  end

  def commands(%Element{type: :path, path: path} = node, inherited) do
    scoped(
      setup(node),
      [{:beginPath, []}] ++ path_data(path) ++ paint_draws(node, inherited)
    )
  end

  def commands(
        %Element{type: :rect, attrs: %{x: x, y: y, width: w, height: h}} = node,
        inherited
      ),
      do:
        scoped(
          setup(node),
          [{:beginPath, []}, {:rect, [x, y, w, h]}] ++ paint_draws(node, inherited)
        )

  def commands(%Element{type: :circle, attrs: %{cx: cx, cy: cy, r: r}} = node, inherited) do
    scoped(
      setup(node),
      [{:beginPath, []}, {:arc, [cx, cy, r, 0, 2 * :math.pi()]}] ++ paint_draws(node, inherited)
    )
  end

  def commands(
        %Element{type: :ellipse, attrs: %{cx: cx, cy: cy, rx: rx, ry: ry}} = node,
        inherited
      ) do
    scoped(
      setup(node),
      [{:beginPath, []}, {:ellipse, [cx, cy, rx, ry, 0, 0, 2 * :math.pi()]}] ++
        paint_draws(node, inherited)
    )
  end

  def commands(%Element{type: :line, attrs: %{x1: x1, y1: y1, x2: x2, y2: y2}} = node, inherited) do
    scoped(
      setup(node),
      [{:beginPath, []}, {:moveTo, [x1, y1]}, {:lineTo, [x2, y2]}] ++ paint_draws(node, inherited)
    )
  end

  def commands(%Element{type: type, attrs: attrs} = node, inherited)
      when type in [:polyline, :polygon] do
    scoped(
      setup(node),
      [{:beginPath, []}] ++ points(attrs[:points], type) ++ paint_draws(node, inherited)
    )
  end

  # A text of several lines is one draw per `tspan`, each its `dy` below the last; the
  # first line's `dy` is its tspan's, else the text's own, as SVG takes a character's `dy`
  # from the nearest element giving one (visualize #933, D-321).
  def commands(
        %Element{type: :text, attrs: attrs, content: nil, children: [_ | _]} = text,
        inherited
      ) do
    setup = transform(text.transform) ++ text_style(text, inherited)
    x = attrs[:x] || 0
    y = attrs[:y] || 0
    size = Element.font_size(text, inherited)

    {at, _y} =
      text.children
      |> Enum.filter(&match?(%Element{type: :tspan}, &1))
      |> Enum.with_index()
      |> Enum.map_reduce(y, fn {%Element{attrs: line, content: content}, i}, at ->
        dy = if i == 0, do: Map.get(line, :dy, attrs[:dy]), else: line[:dy]
        at = at + em(dy, size)
        {[content || "", line[:x] || x, at], at}
      end)

    scoped(setup, text_draws(text, at, inherited))
  end

  def commands(%Element{type: :text, attrs: attrs, content: content} = text, inherited) do
    setup = transform(text.transform) ++ text_style(text, inherited)
    y = (attrs[:y] || 0) + em(attrs[:dy], Element.font_size(text, inherited))
    scoped(setup, text_draws(text, [[content || "", attrs[:x] || 0, y]], inherited))
  end

  # A group's style is set after its transform, inside its save/restore pair, so children
  # without a style of their own inherit it through the canvas's state (D-37).
  def commands(%Element{type: :group, children: children, style: style} = group, inherited) do
    passed = Map.merge(inherited, style)

    [{:save, []}] ++
      transform(group.transform) ++
      style_setup(style) ++
      Enum.flat_map(composed(children, passed), &commands(&1, passed)) ++ [{:restore, []}]
  end

  def commands(%Element{type: :root, children: children}, inherited),
    do: Enum.flat_map(children, &commands(&1, inherited))

  def commands(
        %Element{type: :image, attrs: %{href: href, x: x, y: y, width: w, height: h}} = node,
        _inherited
      ),
      do: scoped(transform(node.transform), [{:drawImage, [href, x, y, w, h]}])

  def commands(%Element{}, _inherited), do: []

  @doc false
  # A group's children with their `opacity` composed with the group's effective one (§2.3,
  # visualize #1112, D-304): SVG multiplies a child's opacity into its group's alpha, and a
  # canvas's `globalAlpha` is replaced when set, so a child sets the product.
  @spec composed([Element.t()], map()) :: [Element.t()]
  def composed(children, %{opacity: group}) when is_number(group) and group != 1 do
    Enum.map(children, fn
      %Element{style: %{opacity: own} = style} = child when is_number(own) ->
        %{child | style: %{style | opacity: own * group}}

      child ->
        child
    end)
  end

  def composed(children, _inherited), do: children

  @doc false
  # One step of keyed segments (§6), in the style a node's groups give it: a group as its
  # setup and its restore around its children, which inherit its style; the root as its
  # children; any other node, and a group that names its identity or is clipped, as its
  # commands. The parts concatenate to the node's commands.
  @spec segment(Element.t(), map()) ::
          {:leaf, [command()]} | {:node, [command()], [command()], [Element.t()], map()}
  def segment(%Element{attrs: %{"data-mw-id" => _}} = node, inherited),
    do: {:leaf, commands(node, inherited)}

  def segment(%Element{clip: %{}} = node, inherited), do: {:leaf, commands(node, inherited)}

  def segment(%Element{type: :group, children: children, style: style} = group, inherited) do
    setup = [{:save, []}] ++ transform(group.transform) ++ style_setup(style)
    passed = Map.merge(inherited, style)
    {:node, setup, [{:restore, []}], composed(children, passed), passed}
  end

  def segment(%Element{type: :root, children: children}, inherited),
    do: {:node, [], [], children, inherited}

  def segment(%Element{} = node, inherited), do: {:leaf, commands(node, inherited)}

  # A span's arguments (§4.1.1, D-176): a node whose motion style does not read moves
  # nothing, its span written anyway.
  defp span(id, node, inherited) do
    case Motion.span(id, node, Map.merge(inherited, node.style)) do
      [_ | _] = span -> span
      {:error, _faults} -> [id, box(node), []]
    end
  end

  defp box(node) do
    case IRPaint.bounds(node) do
      {x, y, w, h} -> [x, y, w, h]
      _none -> nil
    end
  end

  # A leaf's transform and style are its own (D-179): a leaf whose setup sets either is
  # drawn inside a save/restore pair, so its next sibling draws in its parent's state; a
  # leaf that sets neither pays nothing.
  defp scoped([], body), do: body
  defp scoped(setup, body), do: [{:save, []}] ++ setup ++ body ++ [{:restore, []}]

  defp setup(%Element{transform: t, style: style}), do: transform(t) ++ style_setup(style)

  defp points([{x, y} | rest], type) do
    [{:moveTo, [x, y]}] ++
      Enum.map(rest, fn {px, py} -> {:lineTo, [px, py]} end) ++
      if(type == :polygon, do: [{:closePath, []}], else: [])
  end

  defp points(text, type) when is_binary(text) do
    numbers =
      text
      |> String.split(~r/[\s,]+/, trim: true)
      |> Enum.map(&Float.parse/1)

    if Enum.all?(numbers, &match?({_n, ""}, &1)) do
      numbers
      |> Enum.map(&elem(&1, 0))
      |> Enum.chunk_every(2, 2, :discard)
      |> Enum.map(&List.to_tuple/1)
      |> points(type)
    else
      []
    end
  end

  defp points(_none, _type), do: []

  # A `dy`: a number as it is, an `em` measure at the font size.
  defp em(nil, _size), do: 0
  defp em(n, _size) when is_number(n), do: n

  defp em(text, size) when is_binary(text) do
    case Float.parse(String.trim_trailing(text, "em")) do
      {n, ""} -> if String.ends_with?(text, "em"), do: n * size, else: n
      _other -> 0
    end
  end

  defp em(_other, _size), do: 0

  # A shape's geometry alone, for a clip region: no style, no transform.
  defp geometry(%Element{type: :path, path: path}), do: path_data(path)

  defp geometry(%Element{type: :rect, attrs: %{x: x, y: y, width: w, height: h}}),
    do: [{:rect, [x, y, w, h]}]

  defp geometry(%Element{type: :circle, attrs: %{cx: cx, cy: cy, r: r}}),
    do: [{:arc, [cx, cy, r, 0, 2 * :math.pi()]}]

  defp geometry(%Element{type: :ellipse, attrs: %{cx: cx, cy: cy, rx: rx, ry: ry}}),
    do: [{:ellipse, [cx, cy, rx, ry, 0, 0, 2 * :math.pi()]}]

  defp geometry(%Element{type: type, attrs: attrs}) when type in [:polygon, :polyline],
    do: points(attrs[:points], :polygon)

  defp geometry(_other), do: []

  # -- transforms and style ------------------------------------------------------------------

  defp transform(nil), do: []
  defp transform(%Transform{operations: []}), do: []

  defp transform(%Transform{operations: ops}) do
    Enum.map(ops, fn
      {:translate, x, y} -> {:translate, [x, y]}
      {:rotate, angle} -> {:rotate, [angle * :math.pi() / 180]}
      {:rotate, angle, cx, cy} -> {:rotate_around, [angle * :math.pi() / 180, cx, cy]}
      {:scale, sx, sy} -> {:scale, [sx, sy]}
      {:skew_x, angle} -> {:transform, [1, 0, :math.tan(angle * :math.pi() / 180), 1, 0, 0]}
      {:skew_y, angle} -> {:transform, [1, :math.tan(angle * :math.pi() / 180), 0, 1, 0, 0]}
      {:matrix, a, b, c, d, e, f} -> {:transform, [a, b, c, d, e, f]}
    end)
  end

  @doc false
  # A style's setup commands, for the keys it sets.
  @spec style_setup(map()) :: [command()]
  def style_setup(style) when map_size(style) == 0, do: []

  def style_setup(style) do
    color(:set_fillStyle, style[:fill]) ++
      color(:set_strokeStyle, style[:stroke]) ++
      line_width(style) ++
      blend(style[:blend]) ++
      effect(style) ++
      line_shape(style) ++
      if(is_number(style[:opacity]), do: [{:set_globalAlpha, [style[:opacity]]}], else: [])
  end

  defp color(_property, nil), do: []
  defp color(_property, :none), do: []
  defp color(property, :current_color), do: [{property, ["currentColor"]}]
  defp color(_property, %IRPaint{}), do: []
  defp color(property, color), do: [{property, [Paint.css(color)]}]

  defp blend(blend) when blend in [nil, :normal, "normal"], do: []
  defp blend(blend), do: [{:set_globalCompositeOperation, [Paint.blend_word(blend)]}]

  # An effect is the context's shadow or its filter: a shadow's offset and color, else half
  # the radius and black at 0.35 (visualize #674).
  defp effect(style) do
    radius = style[:effect_radius] || 3

    case style[:effect] do
      :shadow ->
        [dx, dy] =
          case style[:effect_offset] do
            [dx, dy] when is_number(dx) and is_number(dy) -> [dx, dy]
            _none -> [radius / 2, radius / 2]
          end

        color =
          if c = style[:effect_color], do: Paint.canvas_color(c), else: "rgba(0,0,0,0.35)"

        [
          {:set_shadowColor, [color]},
          {:set_shadowBlur, [radius]},
          {:set_shadowOffsetX, [dx]},
          {:set_shadowOffsetY, [dy]}
        ]

      :blur ->
        [{:set_filter, ["blur(#{Path.format_number(radius)}px)"]}]

      _none ->
        []
    end
  end

  # A stroke that keeps its width on screen divides it by the transform's scale when it is
  # set, which only the context knows (visualize #651).
  defp line_width(style) do
    case {style[:stroke_width], style[:vector_effect]} do
      {w, :non_scaling_stroke} when is_number(w) -> [{:nonScalingLineWidth, [w]}]
      {w, _effect} when is_number(w) -> [{:set_lineWidth, [w]}]
      _none -> []
    end
  end

  # A line's cap, join, dash and the dash's offset, each where the style sets it.
  defp line_shape(style) do
    cap = if cap = style[:stroke_linecap], do: [{:set_lineCap, [to_string(cap)]}], else: []
    join = if join = style[:stroke_linejoin], do: [{:set_lineJoin, [to_string(join)]}], else: []

    dash =
      if pattern = Paint.dash(style[:stroke_dasharray]),
        do: [{:setLineDash, [pattern]}],
        else: []

    offset =
      if o = Paint.dash_offset(style[:stroke_dashoffset]),
        do: [{:set_lineDashOffset, [o]}],
        else: []

    cap ++ join ++ dash ++ offset
  end

  # A text's draws, each line `[content, x, y]`: filled at its fill's opacity where it
  # `fills?`, stroked at its stroke's where it strokes; a text that does both strokes each
  # line first, a halo under its fill (visualize D-235).
  defp text_draws(text, lines, inherited) do
    style = Map.merge(inherited, text.style)

    case {Element.stroke_first?(text, inherited), Element.fills?(text, inherited)} do
      {true, true} ->
        Enum.flat_map(lines, fn line ->
          alpha([{:strokeText, line}], style, :stroke_opacity) ++
            alpha([{:fillText, line}], style, :fill_opacity)
        end)

      {true, false} ->
        alpha(Enum.map(lines, &{:strokeText, &1}), style, :stroke_opacity)

      {false, true} ->
        alpha(Enum.map(lines, &{:fillText, &1}), style, :fill_opacity)

      {false, false} ->
        []
    end
  end

  # A shape's draws under its effective style: its fill where it `fills?` and its stroke
  # where it `strokes?`, each at its paint's opacity (D-320). A line is never filled.
  defp paint_draws(node, inherited) do
    style = Map.merge(inherited, node.style)

    fill = if Element.fills?(node, inherited), do: draw(style[:fill], :fill, node), else: []

    stroke =
      if Element.strokes?(node, inherited), do: draw(style[:stroke], :stroke, node), else: []

    alpha(fill, style, :fill_opacity) ++ alpha(stroke, style, :stroke_opacity)
  end

  # A paint's own opacity (D-180): its draw at the node's alpha times the paint's, then
  # the node's alpha back for the draw after it.
  defp alpha([], _style, _key), do: []

  defp alpha(draw, style, key) do
    case Map.get(style, key) do
      a when is_number(a) and a != 1 ->
        o = if is_number(style[:opacity]), do: style[:opacity], else: 1
        [{:set_globalAlpha, [o * a]}] ++ draw ++ [{:set_globalAlpha, [o]}]

      _opaque ->
        draw
    end
  end

  defp draw(%IRPaint{} = paint, op, node), do: paint(paint, op, node)
  defp draw(_color, op, _node), do: [{op, []}]

  # A hatch is laid from the user-space origin, as SVG's `userSpaceOnUse` pattern is, so it
  # needs no box (visualize #673); a gradient is drawn over the node's box, and a box
  # without area draws nothing, as SVG draws no bounding-box paint on one (D-175).
  defp paint(%IRPaint{type: :hatch, geometry: g} = paint, op, _node) do
    args = [
      Atom.to_string(op),
      to_string(g.pattern),
      g.angle,
      g.spacing,
      g.width,
      Paint.canvas_color(paint.color),
      paint.background && Paint.canvas_color(paint.background)
    ]

    [{:save, []}, {:hatchPattern, args}, {op, []}, {:restore, []}]
  end

  defp paint(paint, op, node) do
    case Paint.area_box(node) do
      nil -> []
      box -> [{:save, []}] ++ gradient(paint, op, box) ++ [{op, []}, {:restore, []}]
    end
  end

  # A linear gradient maps exactly into user units; a radial fill is drawn under the box
  # transform, which only the paint sees, and a radial stroke, which that transform would
  # widen unevenly, is the circle of the same area.
  defp gradient(%IRPaint{type: :linear} = paint, op, box) do
    {x0, y0, x1, y1} = Paint.linear_line(paint, box)
    [{:linearGradient, [Atom.to_string(op), x0, y0, x1, y1, Paint.canvas_stops(paint)]}]
  end

  defp gradient(%IRPaint{type: :radial, geometry: g} = paint, :fill, {x, y, w, h}) do
    [
      {:transform, [w, 0, 0, h, x, y]},
      {:radialGradient, ["fill", g.cx, g.cy, g.r, Paint.canvas_stops(paint)]}
    ]
  end

  defp gradient(%IRPaint{type: :radial, geometry: g} = paint, :stroke, {x, y, w, h}) do
    r = g.r * :math.sqrt(w * h)
    [{:radialGradient, ["stroke", x + g.cx * w, y + g.cy * h, r, Paint.canvas_stops(paint)]}]
  end

  # A text's style: its font and its alignment from its effective style (SVG inherits
  # both, and a group's setup sets neither, visualize #1150, D-322), then its own fill and
  # stroke, a group's being in the canvas's state already.
  defp text_style(%Element{style: style} = text, inherited) do
    font =
      case Element.font(text, inherited) do
        nil -> []
        font -> [{:set_font, [font]}]
      end

    align =
      case style[:text_anchor] || inherited[:text_anchor] do
        anchor when anchor in [:start, "start"] -> [{:set_textAlign, ["left"]}]
        anchor when anchor in [:middle, "middle"] -> [{:set_textAlign, ["center"]}]
        anchor when anchor in [:end, "end"] -> [{:set_textAlign, ["right"]}]
        _none -> []
      end

    fill =
      case style[:fill] do
        %IRPaint{} = paint -> [{:set_fillStyle, [Paint.css(Paint.first_color(paint))]}]
        other -> color(:set_fillStyle, other)
      end

    stroke =
      case style[:stroke] do
        %IRPaint{} = paint -> [{:set_strokeStyle, [Paint.css(Paint.first_color(paint))]}]
        other -> color(:set_strokeStyle, other)
      end

    opacity = if is_number(style[:opacity]), do: [{:set_globalAlpha, [style[:opacity]]}], else: []
    font ++ align ++ fill ++ stroke ++ line_width(style) ++ line_shape(style) ++ opacity
  end
end
