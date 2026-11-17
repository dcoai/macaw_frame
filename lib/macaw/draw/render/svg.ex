defmodule Macaw.Draw.Render.SVG do
  @moduledoc """
  The SVG renderer (spec/10 §3), copied from visualize's `Visualize.Backend.SVG`: a scene
  written as SVG markup, iodata, through the one serializer of tags, attributes and text,
  `Macaw.Draw.SVG.Renderer` (spec/10 §3.2, visualize D-34).

  | Function | Option | Default | Meaning |
  |---|---|---|---|
  | `render_path/2` | `:style` | `%{}` | the style written on the `<path>` |
  | `render_scene/2` | `:wrap` | `true` | wrap the nodes with `wrap_root/2` |
  | `wrap_root/2` | `:width`, `:height` | `800`, `600` | the root's size |
  | `wrap_root/2` | `:view_box` | `"0 0 W H"` | the root's `viewBox` |
  | every function | `:resolve` | `:css` | the theme resolution the scene was drawn in |

  **Nodes to tags** (§3.1): `:path` → `path` (attrs, style over them, `d` from
  `Macaw.Draw.IR.Path.to_string/1`, transform); `:group` → `g` (style, attrs over it,
  transform, children); `:root` → `svg` with `xmlns`, its style and transform ignored;
  `:rect`, `:circle`, `:ellipse`, `:line`, `:image` → the same name; `:polyline`,
  `:polygon` → the same name with `points` and style; `:text` → `text` with its content
  escaped, then its `tspan`s; `:tspan`, `:title`, `:desc` → the same name with escaped
  content; the definitions → `defs`, `clipPath`, `linearGradient`, `radialGradient`,
  `pattern`, `stop`, `filter`, `feDropShadow`, `feGaussianBlur`. **A clipped node** is
  its definition followed by the node: a `<clipPath id="mw-clip-<h>">` or, outside, a
  `<mask id="mw-mask-<h>">` of a white rectangle of ±100,000 with the shape in black,
  `<h>` the base-36 `:erlang.phash2/1` of the shape, which is written without a transform
  in the node's own user space (visualize D-211).

  **Style** (§3.3) is `style_to_attrs/1`'s; **no render writes a `style` attribute or a
  `<style>` element** (macaw spec/10 §1): a blend is the class `mw-blend-<word>`, whose
  rule is in the Frame's static stylesheet, and the motion keys are never attributes.
  Transforms and points (§3.4) go through `Macaw.Draw.IR.Transform.to_string/1` and
  `Macaw.Draw.IR.Path.format_number/1`; every other number is written by `to_string/1`.

  **Faults** (§2.5): a node it cannot write is a fault `{path, reason}`, the path the
  child indexes from the node given (`[2, 0]`), every fault at once, the reasons
  `{:unknown_type, type}`, `{:missing_attr, name}`, `{:not_a_number, name}`,
  `{:bad_command, command}`, `{:bad_transform, op}` and `{:bad_option, key, value}`.
  `Macaw.Draw.IR.Element` implements `String.Chars` (and `Phoenix.HTML.Safe` when it is
  loaded) through `write/1`, which leaves a faulted node out, since a protocol cannot
  answer a fault (§3.5).
  """

  @behaviour Macaw.Draw.Render.Target

  alias Macaw.Draw.IR.{Element, Paint, Path, Transform}
  alias Macaw.Draw.Scale.Check
  alias Macaw.Draw.SVG.Element, as: Tag
  alias Macaw.Draw.SVG.Renderer
  alias Macaw.Layers.Color

  @typedoc "A refusal: faults with their paths."
  @type error :: {:error, [Macaw.Layers.Fault.t()]}

  @xmlns "http://www.w3.org/2000/svg"

  @tags %{
    group: :g,
    root: :svg,
    clip_path: :clipPath,
    linear_gradient: :linearGradient,
    radial_gradient: :radialGradient,
    fe_drop_shadow: :feDropShadow,
    fe_gaussian_blur: :feGaussianBlur
  }

  # The attributes each node type requires (spec/10 §1.1), and those of them that are
  # numbers.
  @required %{
    rect: {[:x, :y, :width, :height], [:x, :y, :width, :height]},
    circle: {[:cx, :cy, :r], [:cx, :cy, :r]},
    ellipse: {[:cx, :cy, :rx, :ry], [:cx, :cy, :rx, :ry]},
    line: {[:x1, :y1, :x2, :y2], [:x1, :y1, :x2, :y2]},
    polyline: {[:points], []},
    polygon: {[:points], []},
    text: {[], [:x, :y]},
    tspan: {[:x, :dy], [:x]},
    group: {[], []},
    root: {[:width, :height, :view_box], [:width, :height]},
    image: {[:href, :x, :y, :width, :height], [:x, :y, :width, :height]},
    defs: {[], []},
    clip_path: {[:id], []},
    linear_gradient: {[:id], []},
    radial_gradient: {[:id], []},
    pattern: {[:id, :pattern_units, :pattern_transform], []},
    stop: {[:offset], []},
    filter: {[:id], []},
    fe_drop_shadow: {[:std_deviation, :dx, :dy], [:std_deviation, :dx, :dy]},
    fe_gaussian_blur: {[:std_deviation], [:std_deviation]},
    title: {[], []},
    desc: {[], []},
    path: {[], []}
  }

  # The node types written with their style, and those written with their transform.
  @styled [:path, :rect, :circle, :ellipse, :line, :polyline, :polygon, :text, :image, :stop]
  @moved [:path, :rect, :circle, :ellipse, :line, :polyline, :polygon, :text, :image, :group]

  # Style keys that are never attributes: a line height is the layout's; the motion keys
  # are classes in `:css` resolution and nothing in `:literal` (spec/10 §3.3, §5); a blend
  # and an effect are written by `effects/2`.
  @not_attributes [
    :line_height,
    :transition,
    :animation,
    :enter,
    :exit,
    :blend,
    :effect,
    :effect_radius,
    :effect_offset,
    :effect_color
  ]

  # The fifteen blend words (spec/10 §4.3.19); any other draws nothing on a canvas, so it
  # writes nothing here.
  @blend_words ~w(multiply screen overlay darken lighten color-dodge color-burn hard-light
                  soft-light difference exclusion hue saturation color luminosity)

  @options [:style, :wrap, :width, :height, :view_box, :resolve]

  # -- the target --------------------------------------------------------------------------

  @doc "A path alone, as `<path d=\"…\"/>` with the `:style` option's attributes."
  @impl true
  @spec render_path(Path.t(), keyword()) :: {:ok, iodata()} | error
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
        attrs = style |> style_to_attrs() |> Map.put(:d, Path.to_string(path))
        {:ok, Renderer.render(%Tag{tag: :path, attrs: attrs})}

      faults ->
        {:error, faults}
    end
  end

  def render_path(path, opts),
    do: Check.types([{path, {:struct, Path, :path}}, {opts, :list}])

  @doc "A node and everything under it: `{:ok, iodata}` or every fault by its path."
  @impl true
  @spec render_node(Element.t(), keyword()) :: {:ok, iodata()} | error
  def render_node(%Element{} = node, opts) when is_list(opts) do
    case option_faults(opts) do
      [] -> answer(tree(node, [], %{}, context(opts)))
      faults -> {:error, faults}
    end
  end

  def render_node(node, opts),
    do: Check.types([{node, {:struct, Element, :element}}, {opts, :list}])

  @doc "A list of nodes, wrapped by `wrap_root/2` unless `wrap: false`."
  @impl true
  @spec render_scene([Element.t()], keyword()) :: {:ok, iodata()} | error
  def render_scene(nodes, opts) when is_list(nodes) and is_list(opts) do
    wrap = Keyword.get(opts, :wrap, true)

    faults =
      option_faults(opts) ++
        if(is_boolean(wrap), do: [], else: [{[], {:bad_option, :wrap, wrap}}])

    with [] <- faults,
         {:ok, written} <- nodes(nodes, context(opts)) do
      if wrap, do: wrap_root(written, Keyword.delete(opts, :wrap)), else: {:ok, written}
    else
      {:error, faults} -> {:error, faults}
      faults -> {:error, faults}
    end
  end

  def render_scene(nodes, opts), do: Check.types([{nodes, :list}, {opts, :list}])

  defp nodes(nodes, ctx) do
    {written, faults} =
      nodes
      |> Enum.with_index()
      |> Enum.map(fn {node, i} -> tree(node, [i], %{}, ctx) end)
      |> Enum.unzip()

    case List.flatten(faults) do
      [] -> {:ok, Enum.map(List.flatten(written), &Renderer.render/1)}
      faults -> {:error, faults}
    end
  end

  @doc """
  Written markup in an `<svg>` root: `xmlns`, `:width` and `:height` (`800` and `600` by
  default) and `:view_box` (`"0 0 W H"`).
  """
  @impl true
  @spec wrap_root(iodata(), keyword()) :: {:ok, iodata()} | error
  def wrap_root(content, opts) when is_list(opts) do
    width = Keyword.get(opts, :width, 800)
    height = Keyword.get(opts, :height, 600)

    view_box =
      Keyword.get(
        opts,
        :view_box,
        "0 0 #{Path.format_number(width)} #{Path.format_number(height)}"
      )

    faults =
      option_faults(opts) ++
        for {key, value, ok?} <- [
              {:width, width, is_number(width)},
              {:height, height, is_number(height)},
              {:view_box, view_box, is_binary(view_box)}
            ],
            not ok?,
            do: {[], {:bad_option, key, value}}

    case faults do
      [] ->
        attrs = %{xmlns: @xmlns, width: width, height: height, view_box: view_box}
        {:ok, ["<svg", Renderer.attributes(attrs), ">", content, "</svg>"]}

      faults ->
        {:error, faults}
    end
  end

  def wrap_root(_content, _opts), do: {:error, [{[1], {:type, :list}}]}

  defp option_faults(opts) do
    for item <- opts, fault = option_fault(item), do: fault
  end

  defp option_fault({key, _value}) when key in @options, do: nil
  defp option_fault({key, value}), do: {[], {:bad_option, key, value}}
  defp option_fault(other), do: {[], {:bad_option, :option, other}}

  defp context(opts) do
    resolve = Keyword.get(opts, :resolve, :css)
    %{resolve: if(resolve == :literal, do: :literal, else: :css)}
  end

  defp answer({tags, []}), do: {:ok, Enum.map(tags, &Renderer.render/1)}
  defp answer({_tags, faults}), do: {:error, faults}

  # -- writing a node ----------------------------------------------------------------------

  @doc false
  # The markup of a node with every faulted node left out: what `String.Chars` and
  # `Phoenix.HTML.Safe` write, since a protocol cannot answer a fault (spec/10 §3.5).
  @spec write(Element.t()) :: iodata()
  def write(node) do
    {tags, _faults} = tree(node, [], %{}, %{resolve: :css})
    Enum.map(tags, &Renderer.render/1)
  end

  @doc false
  # The builder's elements a node writes, faulted nodes left out, with its faults:
  # `Macaw.Draw.SVG.Element.from_ir/1` takes these, so the builder and the renderer write
  # one markup (spec/07 §24, spec/10 §3.2). A clipped node is two elements, its
  # definition and itself.
  @spec tree(term(), [term()], map(), map()) :: {[Tag.t()], [Macaw.Layers.Fault.t()]}
  def tree(%Element{clip: %{shape: %Element{} = shape, keep: keep}} = node, path, inherited, ctx)
      when keep in [:inside, :outside] do
    shape = %{shape | transform: nil, clip: nil}
    {tag, attrs, shapes, reference} = clip_definition(shape, keep)

    {written, shape_faults} =
      shapes |> Enum.map(&tree(&1, path ++ [:clip], inherited, ctx)) |> Enum.unzip()

    definition = %Tag{tag: tag, attrs: attrs, children: List.flatten(written)}
    {tags, faults} = tree(%{node | clip: nil}, path, inherited, Map.put(ctx, :clip, reference))
    {[definition | tags], List.flatten(shape_faults) ++ faults}
  end

  def tree(%Element{clip: clip}, path, _inherited, _ctx) when clip != nil,
    do: {[], [{path, {:missing_attr, :clip}}]}

  def tree(
        %Element{type: :group, style: %{vector_effect: effect} = style} = group,
        path,
        inherited,
        ctx
      )
      when is_list(group.children) do
    # `vector-effect` does not inherit: a group's is written on each child that does not
    # set its own, never on the group (spec/10 §3.3).
    children =
      Enum.map(group.children, fn
        %Element{style: s} = child when is_map(s) ->
          %{child | style: Map.put_new(s, :vector_effect, effect)}

        child ->
          child
      end)

    tree(
      %{group | style: Map.delete(style, :vector_effect), children: children},
      path,
      inherited,
      ctx
    )
  end

  def tree(%Element{type: type} = node, path, inherited, ctx) do
    case Map.fetch(@required, type) do
      {:ok, required} ->
        case shape_faults(node, path, required) do
          [] -> written(node, path, inherited, ctx)
          faults -> {[], faults}
        end

      :error ->
        {[], [{path, {:unknown_type, type}}]}
    end
  end

  def tree(other, path, _inherited, _ctx), do: {[], [{path, {:unknown_type, other}}]}

  @doc false
  # One step of keyed segments (spec/10 §6), in the style `inherited` its groups give a
  # checked node: a plain group as its start tag and its end tag around its children, the
  # root likewise; any other node, and a group that is clipped, names its identity, moves
  # (its motion wraps it) or passes a `vector-effect` on, as its markup. The parts
  # concatenate to `write/1`'s markup of the node.
  @spec segment(Element.t(), map()) ::
          {:leaf, iodata()} | {:node, iodata(), iodata(), [Element.t()], map()}
  def segment(%Element{type: type, clip: nil, attrs: attrs, style: style} = node, inherited)
      when type in [:group, :root] and not is_map_key(attrs, "data-mw-id") and
             not is_map_key(style, :transition) and not is_map_key(style, :animation) and
             not is_map_key(style, :enter) and not is_map_key(style, :exit) and
             not is_map_key(style, :vector_effect) do
    ctx = %{resolve: :css}

    {[%Tag{tag: tag, attrs: written}], _faults} =
      written(%{node | children: []}, [], inherited, ctx)

    name = Atom.to_string(Map.get(@tags, tag, tag))
    within = if type == :group, do: within(inherited, style), else: inherited

    {:node, ["<", name, Renderer.attributes(written), ">"], ["</", name, ">"], node.children,
     within}
  end

  def segment(%Element{} = node, inherited) do
    {tags, _faults} = tree(node, [], inherited, %{resolve: :css})
    {:leaf, Enum.map(tags, &Renderer.render/1)}
  end

  @doc false
  # Every fault of a node and everything under it, by path, writing nothing: the check the
  # canvas encoders run before they write, so every target refuses one scene alike
  # (spec/10 §2.5).
  @spec faults(term(), [term()]) :: [Macaw.Layers.Fault.t()]
  def faults(node, path \\ [])

  def faults(%Element{clip: %{shape: %Element{} = shape, keep: keep}} = node, path)
      when keep in [:inside, :outside],
      do:
        faults(%{shape | transform: nil, clip: nil}, path ++ [:clip]) ++
          faults(%{node | clip: nil}, path)

  def faults(%Element{clip: clip}, path) when clip != nil, do: [{path, {:missing_attr, :clip}}]

  def faults(%Element{type: type} = node, path) do
    case Map.fetch(@required, type) do
      {:ok, required} ->
        case shape_faults(node, path, required) do
          [] -> child_faults(node.children, path, 0, [])
          faults -> faults
        end

      :error ->
        [{path, {:unknown_type, type}}]
    end
  end

  def faults(other, path), do: [{path, {:unknown_type, other}}]

  defp child_faults([], _path, _i, acc), do: acc

  defp child_faults([child | rest], path, i, acc) do
    case faults(child, path ++ [i]) do
      [] -> child_faults(rest, path, i + 1, acc)
      found -> child_faults(rest, path, i + 1, acc ++ found)
    end
  end

  # The faults of a node's own fields: its required attributes, its numbers, its path's
  # commands and its transform's operations.
  # A well-formed node, the common case, is told by one walk of its required attributes;
  # only a node that fails it has its faults listed (spec/12 §5.1).
  defp shape_faults(%Element{} = node, path, {required, numbers} = shape) do
    if well_formed?(node, shape), do: [], else: listed_faults(node, path, required, numbers)
  end

  defp well_formed?(
         %Element{attrs: attrs, style: style, children: children, content: content} = node,
         {required, numbers}
       )
       when is_map(attrs) and is_map(style) and is_list(children) and
              (is_nil(content) or is_binary(content)) do
    required?(attrs, required) and numbers?(attrs, numbers) and node.type != :path and
      node.type not in [:polyline, :polygon] and
      (node.transform == nil or match?(%Transform{operations: []}, node.transform))
  end

  defp well_formed?(_node, _shape), do: false

  defp required?(_attrs, []), do: true
  defp required?(attrs, [key | rest]), do: Map.get(attrs, key) != nil and required?(attrs, rest)

  defp numbers?(_attrs, []), do: true

  defp numbers?(attrs, [key | rest]) do
    case attrs do
      %{^key => value} when not is_number(value) and value != nil -> false
      _number_or_absent -> numbers?(attrs, rest)
    end
  end

  defp listed_faults(%Element{} = node, path, required, numbers) do
    faults =
      field_faults(node) ++
        attr_faults(node, required, numbers) ++ path_faults(node) ++ transform_faults(node)

    Enum.map(faults, &{path, &1})
  end

  defp field_faults(node) do
    for {field, ok?} <- [
          attrs: is_map(node.attrs),
          style: is_map(node.style),
          children: is_list(node.children),
          content: is_nil(node.content) or is_binary(node.content)
        ],
        not ok?,
        do: {:missing_attr, field}
  end

  defp attr_faults(%Element{attrs: attrs} = node, required, numbers) when is_map(attrs) do
    missing = for key <- required, Map.get(attrs, key) == nil, do: {:missing_attr, key}

    numeric =
      for key <- numbers,
          Map.get(attrs, key) != nil,
          not is_number(Map.fetch!(attrs, key)),
          do: {:not_a_number, key}

    points =
      case {node.type, Map.get(attrs, :points)} do
        {type, points} when type in [:polyline, :polygon] and points != nil ->
          if points?(points), do: [], else: [{:not_a_number, :points}]

        _other ->
          []
      end

    missing ++ numeric ++ points
  end

  defp attr_faults(_node, _required, _numbers), do: []

  defp points?(points) when is_binary(points), do: true

  defp points?(points) when is_list(points),
    do: Enum.all?(points, &match?({x, y} when is_number(x) and is_number(y), &1))

  defp points?(_points), do: false

  defp path_faults(%Element{type: :path, path: %Path{commands: commands}}) when is_list(commands),
    do: for({_at, reason} <- Path.bad_commands(commands), do: reason)

  defp path_faults(%Element{type: :path}), do: [{:missing_attr, :path}]
  defp path_faults(_node), do: []

  defp transform_faults(%Element{transform: nil}), do: []

  defp transform_faults(%Element{transform: %Transform{operations: ops}}) when is_list(ops),
    do: for({_at, reason} <- Transform.bad_operations(ops), do: reason)

  defp transform_faults(%Element{transform: other}), do: [{:bad_transform, other}]

  defp written(%Element{type: type} = node, path, inherited, ctx) do
    {node, moved, wrappers, motion_faults} = motion(node, ctx)
    within = if type == :group, do: within(inherited, node.style), else: inherited
    below = ctx |> Map.delete(:clip) |> Map.delete(:moving)
    below = if moved == [], do: below, else: Map.put(below, :moving, moved)

    {children, faults} =
      case node.children do
        [] ->
          {[], []}

        children ->
          children
          |> Enum.with_index()
          |> Enum.map(fn {child, i} -> tree(child, path ++ [i], within, below) end)
          |> Enum.unzip()
      end

    tag = %Tag{
      tag: Map.get(@tags, type, type),
      attrs: attrs(node, inherited, ctx),
      children: List.flatten(children),
      content: node.content
    }

    wrapped = Enum.reduce(wrappers, tag, &%Tag{tag: :g, attrs: %{class: &1}, children: [&2]})
    {[wrapped], Enum.map(motion_faults, &{path, &1}) ++ List.flatten(faults)}
  end

  # A node's motion as SVG writes it (spec/10 §3.3, §5): in `:css` resolution its
  # transition's class on itself, its fill and stroke as `oklch()` where the nearest
  # transition moves them, its animation and its enter as wrapper groups (the enter
  # outermost), and `data-mw-exit` on a node that names its identity; in `:literal`
  # resolution nothing, the node drawn in its end state. Answers the node, the color keys
  # its children's transition moves, the wrapper classes innermost first, and its faults.
  defp motion(%Element{} = node, %{resolve: :literal}), do: {node, [], [], []}

  # The common case, a node that moves nothing under nothing that moves, costs one look.
  defp motion(%Element{style: style} = node, ctx)
       when not is_map_key(ctx, :moving) and not is_map_key(style, :transition) and
              not is_map_key(style, :animation) and not is_map_key(style, :enter) and
              not is_map_key(style, :exit),
       do: {node, [], [], []}

  defp motion(%Element{style: style} = node, ctx) do
    inherited = Map.get(ctx, :moving, [])
    transition = Map.get(style, :transition)

    {style, moving} =
      case transition do
        [_ | _] ->
          class = Macaw.Draw.Render.Motion.class({:transition, transition})
          moved = for {key, _d, _e} <- transition, key in [:fill, :stroke], do: key
          {add_class(style, class), moved}

        _none ->
          {style, inherited}
      end

    style =
      Enum.reduce(moving, style, fn key, acc ->
        if Map.has_key?(acc, key),
          do: Map.update!(acc, key, &Macaw.Draw.IR.Motion.oklch/1),
          else: acc
      end)

    {node, faults} = exiting(%{node | style: style}, Map.get(style, :exit))

    wrappers =
      for kind <- [:animation, :enter],
          value = Map.get(style, kind),
          value != nil,
          do: Macaw.Draw.Render.Motion.class({kind, value})

    {node, moving, wrappers, faults}
  end

  defp exiting(%Element{attrs: %{"data-mw-id" => _}} = node, %{} = exit) do
    case Macaw.Draw.IR.Motion.exit_attribute(exit, node) do
      text when is_binary(text) -> {Element.put_attr(node, "data-mw-exit", text), []}
      {:error, _faults} -> {node, [{:bad_option, :exit, exit}]}
    end
  end

  defp exiting(node, _exit), do: {node, []}

  defp add_class(style, class) do
    case Map.get(style, :class) do
      nil -> Map.put(style, :class, class)
      own when is_list(own) -> Map.put(style, :class, own ++ [class])
      own -> Map.put(style, :class, "#{own} #{class}")
    end
  end

  # A node's attributes as written: geometry, style and the derived attributes, by type.
  defp attrs(%Element{type: :root, attrs: attrs}, _inherited, _ctx),
    do: Map.put(attrs, :xmlns, @xmlns)

  defp attrs(%Element{type: :group} = node, _inherited, ctx) do
    node.style
    |> style_to_attrs()
    |> Map.merge(node.attrs)
    |> transform(node.transform)
    |> clipped(ctx)
  end

  defp attrs(%Element{type: type, attrs: attrs} = node, inherited, ctx)
       when type in [:polyline, :polygon] do
    data = Map.filter(attrs, fn {key, _} -> is_binary(key) end)

    data
    |> Map.put(:points, points(attrs.points))
    |> Map.merge(style_to_attrs(node.style))
    |> transform(node.transform)
    |> clipped(ctx)
    |> paint_order(node, inherited)
  end

  defp attrs(%Element{type: type, attrs: attrs} = node, inherited, ctx) do
    styled = if type in @styled, do: style_to_attrs(node.style), else: %{}

    attrs
    |> Map.merge(styled)
    |> then(&if(type == :path, do: Map.put(&1, :d, Path.to_string(node.path)), else: &1))
    |> then(&if(type in @moved, do: transform(&1, node.transform), else: &1))
    |> clipped(ctx)
    |> paint_order(node, inherited)
  end

  defp clipped(attrs, %{clip: reference}), do: Map.merge(attrs, reference)
  defp clipped(attrs, _ctx), do: attrs

  # A stroked text paints its stroke under its fill, on the `<text>` alone (spec/10 §3.3,
  # visualize D-235): `paint-order` inherits, and a group's other shapes paint their
  # outlines over their fills.
  defp paint_order(attrs, %Element{type: :text} = text, inherited) do
    if Element.stroke_first?(text, inherited),
      do: Map.put(attrs, :paint_order, "stroke"),
      else: attrs
  end

  defp paint_order(attrs, _node, _inherited), do: attrs

  # The style a group's children inherit, as far as the SVG writer reads it: the stroke.
  defp within(_inherited, %{stroke: stroke}) when not is_nil(stroke), do: %{stroke: stroke}
  defp within(inherited, _style), do: inherited

  defp transform(attrs, nil), do: attrs
  defp transform(attrs, %Transform{operations: []}), do: attrs
  defp transform(attrs, %Transform{} = t), do: Map.put(attrs, :transform, Transform.to_string(t))

  @doc """
  The `points` attribute (spec/10 §3.4): `x,y` pairs joined by spaces, each number through
  `Macaw.Draw.IR.Path.format_number/1`; a string as given.

      iex> Macaw.Draw.Render.SVG.points([{0, 0.5}, {10, 1 / 3}])
      "0,0.5 10,0.3333"
  """
  @spec points([{number(), number()}] | String.t()) :: String.t() | error
  def points(points) when is_binary(points), do: points

  def points(points) when is_list(points) do
    if points?(points),
      do:
        Enum.map_join(points, " ", fn {x, y} ->
          "#{Path.format_number(x)},#{Path.format_number(y)}"
        end),
      else: {:error, [{[], {:not_a_number, :points}}]}
  end

  def points(_points), do: Check.bad(:points)

  # -- style ------------------------------------------------------------------------------

  @doc """
  A style as SVG attributes (spec/10 §3.3): `nil` dropped; `:none` → `"none"`;
  `:current_color` → `"currentColor"`; a paint → `"url(#<id>)"`; the enumerated keys by
  their names; `:vector_effect` → `"non-scaling-stroke"`; `:effect` → a filter reference
  `url(#mw-effect-<effect>-<radius>)` (a shadow with an offset or a color
  `url(#mw-effect-shadow-<radius>-<h>)`); `:class` → the names joined by spaces; `:blend`
  → the class `mw-blend-<word>` after the node's own, for the fifteen blend words; the
  motion keys and `:line_height` → nothing; every other key passes through.

      iex> Macaw.Draw.Render.SVG.style_to_attrs(%{fill: :none, blend: :color_dodge, class: ["mark", "a"], transition: [{:fill, 200, :linear}]})
      %{class: "mark a mw-blend-color-dodge", fill: "none"}
  """
  @spec style_to_attrs(map()) :: map() | error
  def style_to_attrs(style) when map_size(style) == 0, do: %{}

  def style_to_attrs(style) when is_map(style) do
    attrs =
      for {key, value} <- style,
          value != nil and key not in @not_attributes,
          into: %{},
          do: attribute(key, value)

    effects(attrs, style)
  end

  def style_to_attrs(_style), do: Check.bad(:map)

  defp attribute(key, :none) when key in [:fill, :stroke], do: {key, "none"}
  defp attribute(key, :current_color) when key in [:fill, :stroke], do: {key, "currentColor"}
  defp attribute(key, %Paint{} = paint) when key in [:fill, :stroke], do: {key, Paint.url(paint)}
  defp attribute(:vector_effect, :non_scaling_stroke), do: {:vector_effect, "non-scaling-stroke"}
  defp attribute(:class, classes) when is_list(classes), do: {:class, class_names(classes)}

  defp attribute(key, value) when is_atom(value) and value not in [true, false],
    do: {key, Atom.to_string(value)}

  # A dash pattern given as its lengths is written as SVG lists them, space-separated.
  defp attribute(:stroke_dasharray, lengths) when is_list(lengths),
    do: {:stroke_dasharray, Enum.map_join(lengths, " ", &Macaw.Draw.IR.Path.format_number/1)}

  defp attribute(key, value), do: {key, value}

  defp class_names(classes), do: classes |> Enum.map(&to_class/1) |> Enum.join(" ")

  defp to_class(name) when is_binary(name), do: name
  defp to_class(name) when is_atom(name), do: Atom.to_string(name)
  defp to_class(name), do: inspect(name)

  # A blend is a class of the static sheet after the node's own (spec/10 §3.3, §3.6); an
  # effect a reference to the filter a frame declares for its kind and radius.
  defp effects(attrs, style) do
    attrs
    |> then(fn attrs ->
      case blend_class(Map.get(style, :blend)) do
        nil -> attrs
        class -> Map.put(attrs, :class, joined(Map.get(attrs, :class), class))
      end
    end)
    |> then(fn attrs ->
      case Map.get(style, :effect) do
        effect when effect in [:shadow, :blur] ->
          id =
            effect_id(effect, style[:effect_radius], style[:effect_offset], style[:effect_color])

          Map.put(attrs, :filter, "url(##{id})")

        _none ->
          attrs
      end
    end)
  end

  defp joined(nil, class), do: class
  defp joined(own, class), do: "#{own} #{class}"

  @doc """
  The class a blend writes (spec/10 §3.3): `mw-blend-<word>`, the atom's underscores as
  hyphens, for the fifteen words of spec/10 §4.3.19; `nil` for `:normal`, any other word
  and any other term.

      iex> {Macaw.Draw.Render.SVG.blend_class(:color_dodge), Macaw.Draw.Render.SVG.blend_class(:normal)}
      {"mw-blend-color-dodge", nil}
  """
  @spec blend_class(term()) :: String.t() | nil
  def blend_class(blend) when is_atom(blend) and blend not in [nil, :normal, true, false] do
    word = blend |> Atom.to_string() |> :binary.replace("_", "-", [:global])
    if word in @blend_words, do: "mw-blend-" <> word
  end

  def blend_class(_blend), do: nil

  @doc """
  The id of the filter an effect shares (spec/10 §3.3): `mw-effect-<effect>-<radius>`,
  the radius `3` when absent, and for a shadow with an offset or a color
  `mw-effect-shadow-<radius>-<h>`, `<h>` the base-36 hash of the two, a color term hashed
  as the text it writes.

      iex> Macaw.Draw.Render.SVG.effect_id(:blur, nil, nil, nil)
      "mw-effect-blur-3"
  """
  @spec effect_id(atom(), number() | nil, [number()] | nil, term()) :: String.t()
  def effect_id(:shadow, radius, offset, color) when offset != nil or color != nil do
    h = Element.hash({offset, color_text(color)})
    "mw-effect-shadow-#{Path.format_number(radius || 3)}-#{h}"
  end

  def effect_id(effect, radius, _offset, _color),
    do: "mw-effect-#{effect}-#{Path.format_number(radius || 3)}"

  defp color_text(%Color{} = color), do: Color.to_css(color)
  defp color_text(color), do: color

  @doc false
  # A clip's definition, as its tag, its attributes and the nodes it holds, and the
  # attribute that refers to it (spec/10 §3.1): `:inside` a clipPath holding the shape,
  # `:outside` a mask of everything but it, a white square of ±100,000 with the shape in
  # black; the id a hash of the shape, so equal shapes share a definition.
  @spec clip_definition(Element.t(), :inside | :outside) :: {atom(), map(), [Element.t()], map()}
  def clip_definition(shape, :inside) do
    id = "mw-clip-" <> Element.hash(shape)
    {:clipPath, %{id: id}, [%{shape | style: %{}}], %{clip_path: "url(##{id})"}}
  end

  def clip_definition(shape, :outside) do
    id = "mw-mask-" <> Element.hash(shape)
    extent = %{x: -100_000, y: -100_000, width: 200_000, height: 200_000}
    white = Element.rect(extent.x, extent.y, extent.width, extent.height, %{fill: "white"})

    {:mask, Map.merge(%{id: id, mask_units: "userSpaceOnUse"}, extent),
     [white, %{shape | style: %{fill: "black"}}], %{mask: "url(##{id})"}}
  end
end

defimpl String.Chars, for: Macaw.Draw.IR.Element do
  def to_string(node), do: node |> Macaw.Draw.Render.SVG.write() |> IO.iodata_to_binary()
end

# Into a template as SVG when Phoenix.HTML is loaded (spec/10 §3.5); Macaw.Draw takes no
# dependency on it.
if Code.ensure_loaded?(Phoenix.HTML.Safe) do
  defimpl Phoenix.HTML.Safe, for: Macaw.Draw.IR.Element do
    def to_iodata(node), do: Macaw.Draw.Render.SVG.write(node)
  end
end
