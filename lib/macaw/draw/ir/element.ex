defmodule Macaw.Draw.IR.Element do
  @moduledoc """
  A scene node (spec/10 §1.1), copied from visualize's `Visualize.IR.Element`.

  A node is `%Macaw.Draw.IR.Element{type, attrs, style, transform, children, content,
  path, clip}`: its type, its geometric and data attributes (atom keys for the attributes
  the scene names, string keys such as `"data-mw-id"` for any other), its style keys, a
  `Macaw.Draw.IR.Transform` or `nil`, its child nodes, a text's content, a `:path`'s
  `Macaw.Draw.IR.Path` and its clip, `nil` or `%{shape: node, keep: :inside | :outside}`.

      iex> alias Macaw.Draw.IR.{Element, Path}
      iex> path = Path.new() |> Path.move_to(0, 0) |> Path.line_to(100, 100)
      iex> node = Element.path(path, %{stroke: "blue", fill: :none})
      iex> {node.type, node.style}
      {:path, %{fill: :none, stroke: "blue"}}

  **The node types** are `:path`, `:rect`, `:circle`, `:ellipse`, `:line`, `:polyline`,
  `:polygon`, `:text`, `:tspan`, `:group`, `:root`, `:image`, `:defs`, `:clip_path`,
  `:linear_gradient`, `:radial_gradient`, `:pattern`, `:stop`, `:filter`,
  `:fe_drop_shadow`, `:fe_gaussian_blur`, `:title` and `:desc` (`types/0`); visualize's
  `:style` node is not one, since a page holds no `<style>` (spec/10 §1.1).

  A constructor builds its node from arguments of the right type and answers a type fault,
  `{:error, [{path, {:type, expected}}]}`, for an argument of the wrong one (spec/06 §1.2);
  a node built by hand with values of the wrong shape is the renderer's to refuse, as a
  fault by its path (spec/10 §2.5), so building a scene never raises.

  The effective paint decides in one place what a canvas draws (spec/10 §1.1, visualize
  #934, D-320, D-322): `fills?/2`, `strokes?/2`, `stroke_first?/2`, `font/2` and
  `font_size/2` each read a node's own style over the `inherited` style its groups give
  it.
  """

  alias Macaw.Draw.IR.{Path, Transform}
  alias Macaw.Draw.Scale.Check

  defstruct [
    :type,
    attrs: %{},
    style: %{},
    transform: nil,
    children: [],
    content: nil,
    path: nil,
    clip: nil
  ]

  @types [
    :path,
    :rect,
    :circle,
    :ellipse,
    :line,
    :polyline,
    :polygon,
    :text,
    :tspan,
    :group,
    :root,
    :image,
    :defs,
    :clip_path,
    :linear_gradient,
    :radial_gradient,
    :pattern,
    :stop,
    :filter,
    :fe_drop_shadow,
    :fe_gaussian_blur,
    :title,
    :desc
  ]

  @typedoc "A node type (spec/10 §1.1)."
  @type type ::
          :path
          | :rect
          | :circle
          | :ellipse
          | :line
          | :polyline
          | :polygon
          | :text
          | :tspan
          | :group
          | :root
          | :image
          | :defs
          | :clip_path
          | :linear_gradient
          | :radial_gradient
          | :pattern
          | :stop
          | :filter
          | :fe_drop_shadow
          | :fe_gaussian_blur
          | :title
          | :desc

  @typedoc "Where a node is drawn: only where the shape is, or only where it is not."
  @type clip :: %{shape: t(), keep: :inside | :outside}

  @type t :: %__MODULE__{
          type: type(),
          attrs: map(),
          style: style(),
          transform: Transform.t() | nil,
          children: [t()],
          content: String.t() | nil,
          path: Path.t() | nil,
          clip: clip() | nil
        }
  @typedoc "A node's style: the keys of spec/10 §1.1."
  @type style :: map()
  @typedoc "A refusal: faults with their paths."
  @type error :: {:error, [Macaw.Layers.Fault.t()]}

  @element {:struct, __MODULE__, :element}

  @doc """
  The node types a target writes or knowingly drops (spec/10 §1.1).

      iex> :path in Macaw.Draw.IR.Element.types()
      true
  """
  @spec types() :: [type()]
  def types, do: @types

  @doc """
  A node of `type` with options `:attrs`, `:style`, `:transform`, `:children`, `:content`
  and `:path`.
  """
  @spec new(atom(), keyword()) :: t() | error
  def new(type, opts \\ [])

  def new(type, opts) when is_atom(type) and is_list(opts) do
    %__MODULE__{
      type: type,
      attrs: Keyword.get(opts, :attrs, %{}),
      style: Keyword.get(opts, :style, %{}),
      transform: Keyword.get(opts, :transform),
      children: Keyword.get(opts, :children, []),
      content: Keyword.get(opts, :content),
      path: Keyword.get(opts, :path)
    }
  end

  def new(type, opts), do: Check.types([{type, :atom}, {opts, :list}])

  # -- constructors ------------------------------------------------------------------------

  @doc "A `:path` node drawing a `Macaw.Draw.IR.Path`."
  @spec path(Path.t(), style()) :: t() | error
  def path(path, style \\ %{})
  def path(%Path{} = path, style) when is_map(style), do: new(:path, path: path, style: style)
  def path(path, style), do: Check.types([{path, {:struct, Path, :path}}, {style, :map}])

  @doc "A `:group` node with options `:style`, `:transform` and `:attrs`."
  @spec group([t()], keyword()) :: t() | error
  def group(children \\ [], opts \\ [])

  def group(children, opts) when is_list(children) and is_list(opts) do
    new(:group,
      children: children,
      style: Keyword.get(opts, :style, %{}),
      transform: Keyword.get(opts, :transform),
      attrs: Keyword.get(opts, :attrs, %{})
    )
  end

  def group(children, opts), do: Check.types([{children, :list}, {opts, :list}])

  @doc "A `:rect` node at `(x, y)`, `width` by `height`."
  @spec rect(number(), number(), number(), number(), style()) :: t() | error
  def rect(x, y, width, height, style \\ %{})

  def rect(x, y, width, height, style)
      when is_number(x) and is_number(y) and is_number(width) and is_number(height) and
             is_map(style),
      do: %__MODULE__{
        type: :rect,
        attrs: %{x: x, y: y, width: width, height: height},
        style: style
      }

  def rect(x, y, width, height, style),
    do: numbers_then([x, y, width, height], [{style, :map}])

  @doc "A `:circle` node at `(cx, cy)` of radius `r`."
  @spec circle(number(), number(), number(), style()) :: t() | error
  def circle(cx, cy, r, style \\ %{})

  def circle(cx, cy, r, style)
      when is_number(cx) and is_number(cy) and is_number(r) and is_map(style),
      do: %__MODULE__{type: :circle, attrs: %{cx: cx, cy: cy, r: r}, style: style}

  def circle(cx, cy, r, style), do: numbers_then([cx, cy, r], [{style, :map}])

  @doc "An `:ellipse` node at `(cx, cy)` of radii `rx` and `ry`."
  @spec ellipse(number(), number(), number(), number(), style()) :: t() | error
  def ellipse(cx, cy, rx, ry, style \\ %{})

  def ellipse(cx, cy, rx, ry, style)
      when is_number(cx) and is_number(cy) and is_number(rx) and is_number(ry) and
             is_map(style),
      do: new(:ellipse, attrs: %{cx: cx, cy: cy, rx: rx, ry: ry}, style: style)

  def ellipse(cx, cy, rx, ry, style), do: numbers_then([cx, cy, rx, ry], [{style, :map}])

  @doc "A `:line` node from `(x1, y1)` to `(x2, y2)`."
  @spec line(number(), number(), number(), number(), style()) :: t() | error
  def line(x1, y1, x2, y2, style \\ %{})

  def line(x1, y1, x2, y2, style)
      when is_number(x1) and is_number(y1) and is_number(x2) and is_number(y2) and is_map(style),
      do: new(:line, attrs: %{x1: x1, y1: y1, x2: x2, y2: y2}, style: style)

  def line(x1, y1, x2, y2, style), do: numbers_then([x1, y1, x2, y2], [{style, :map}])

  @doc "A `:polyline` node through a list of `{x, y}` points, or a `points` string."
  @spec polyline([{number(), number()}] | String.t(), style()) :: t() | error
  def polyline(points, style \\ %{})

  def polyline(points, style) when (is_list(points) or is_binary(points)) and is_map(style),
    do: new(:polyline, attrs: %{points: points}, style: style)

  def polyline(points, style), do: Check.types([{points, :list}, {style, :map}])

  @doc "A `:polygon` node, the closed form of `polyline/2`."
  @spec polygon([{number(), number()}] | String.t(), style()) :: t() | error
  def polygon(points, style \\ %{})

  def polygon(points, style) when (is_list(points) or is_binary(points)) and is_map(style),
    do: new(:polygon, attrs: %{points: points}, style: style)

  def polygon(points, style), do: Check.types([{points, :list}, {style, :map}])

  @doc "A `:text` node with options `:x`, `:y`, `:dx`, `:dy` and `:style`."
  @spec text(String.t(), keyword()) :: t() | error
  def text(content, opts) when is_binary(content) and is_list(opts) do
    attrs = opts |> Keyword.take([:x, :y, :dx, :dy]) |> Map.new()
    new(:text, attrs: attrs, style: Keyword.get(opts, :style, %{}), content: content)
  end

  def text(content, opts), do: Check.types([{content, :string}, {opts, :list}])

  @doc "A `:text` node at `(x, y)`."
  @spec text(String.t(), number(), number(), style()) :: t() | error
  def text(content, x, y, style \\ %{})

  def text(content, x, y, style)
      when is_binary(content) and is_number(x) and is_number(y) and is_map(style),
      do: new(:text, attrs: %{x: x, y: y}, style: style, content: content)

  def text(content, x, y, style),
    do: Check.types([{content, :string}, {x, :number}, {y, :number}, {style, :map}])

  @doc """
  One line of a `:text`: a `:tspan` with its content and attrs, `x` and `dy` among them. A
  `:text` whose children are tspans and whose content is `nil` is a text of several lines.
  """
  @spec tspan(String.t(), map()) :: t() | error
  def tspan(content, attrs) when is_binary(content) and is_map(attrs),
    do: new(:tspan, attrs: attrs, content: content)

  def tspan(content, attrs), do: Check.types([{content, :string}, {attrs, :map}])

  @doc "An `:image` node: a same-origin `href` (spec/10 §8) at `(x, y)`, `width` by `height`."
  @spec image(String.t(), number(), number(), number(), number(), style()) :: t() | error
  def image(href, x, y, width, height, style \\ %{})

  def image(href, x, y, width, height, style)
      when is_binary(href) and is_number(x) and is_number(y) and is_number(width) and
             is_number(height) and is_map(style),
      do:
        new(:image,
          attrs: %{href: href, x: x, y: y, width: width, height: height},
          style: style
        )

  def image(href, x, y, width, height, style),
    do:
      Check.types([
        {href, :string},
        {x, :number},
        {y, :number},
        {width, :number},
        {height, :number},
        {style, :map}
      ])

  @doc "A `:defs` node: definitions, drawn nowhere."
  @spec defs([t()]) :: t() | error
  def defs(children \\ [])
  def defs(children) when is_list(children), do: new(:defs, children: children)
  def defs(_children), do: Check.bad(:list)

  @doc "A `:clip_path` definition of `id` holding `children`."
  @spec clip_path(String.t(), [t()]) :: t() | error
  def clip_path(id, children) when is_binary(id) and is_list(children),
    do: new(:clip_path, attrs: %{id: id}, children: children)

  def clip_path(id, children), do: Check.types([{id, :string}, {children, :list}])

  @doc "A `:linear_gradient` of `id` with options `:x1`, `:y1`, `:x2`, `:y2` and `:stops`."
  @spec linear_gradient(String.t(), keyword()) :: t() | error
  def linear_gradient(id, opts \\ []),
    do: gradient(:linear_gradient, [:x1, :y1, :x2, :y2], id, opts)

  @doc "A `:radial_gradient` of `id` with options `:cx`, `:cy`, `:r`, `:fx`, `:fy` and `:stops`."
  @spec radial_gradient(String.t(), keyword()) :: t() | error
  def radial_gradient(id, opts \\ []),
    do: gradient(:radial_gradient, [:cx, :cy, :r, :fx, :fy], id, opts)

  defp gradient(type, keys, id, opts) when is_binary(id) and is_list(opts) do
    attrs = Map.merge(%{id: id}, Map.new(Keyword.take(opts, keys)))
    new(type, attrs: attrs, children: Keyword.get(opts, :stops, []))
  end

  defp gradient(_type, _keys, id, opts), do: Check.types([{id, :string}, {opts, :list}])

  @doc """
  A gradient's `:stop` at `offset` (a number from `0` to `1`, or a percentage string) of
  `color` (a color term or a string), with the option `:opacity`.
  """
  @spec stop(number() | String.t(), Macaw.Layers.Color.t() | String.t(), keyword()) ::
          t() | error
  def stop(offset, color, opts \\ [])

  def stop(offset, color, opts)
      when (is_number(offset) or is_binary(offset)) and is_list(opts) do
    style = %{stop_color: color}
    style = if opts[:opacity], do: Map.put(style, :stop_opacity, opts[:opacity]), else: style
    new(:stop, attrs: %{offset: offset}, style: style)
  end

  def stop(offset, _color, opts) do
    offset_faults =
      if is_number(offset) or is_binary(offset), do: [], else: [{[], {:type, :number}}]

    {:error, offset_faults ++ if(is_list(opts), do: [], else: [{[2], {:type, :list}}])}
  end

  @doc "A `:filter` of `id` holding its primitives, for a node's `:effect`."
  @spec filter(String.t(), [t()]) :: t() | error
  def filter(id, children) when is_binary(id) and is_list(children),
    do: new(:filter, attrs: %{id: id}, children: children)

  def filter(id, children), do: Check.types([{id, :string}, {children, :list}])

  @doc "A drop shadow primitive of the offset and the blur radius, at 0.35 opacity."
  @spec drop_shadow(number(), number(), number()) :: t() | error
  def drop_shadow(dx, dy, radius) when is_number(dx) and is_number(dy) and is_number(radius),
    do:
      new(:fe_drop_shadow,
        attrs: %{dx: dx, dy: dy, std_deviation: radius, flood_opacity: 0.35}
      )

  def drop_shadow(dx, dy, radius), do: Check.numbers([dx, dy, radius])

  @doc """
  A drop shadow primitive of the offset, the blur radius and a color: `flood-color` the
  color at `flood-opacity` 1, so the color's own alpha is the shadow's; a `nil` color is
  `drop_shadow/3`.
  """
  @spec drop_shadow(number(), number(), number(), String.t() | Macaw.Layers.Color.t() | nil) ::
          t() | error
  def drop_shadow(dx, dy, radius, nil), do: drop_shadow(dx, dy, radius)

  def drop_shadow(dx, dy, radius, color)
      when is_number(dx) and is_number(dy) and is_number(radius),
      do:
        new(:fe_drop_shadow,
          attrs: %{dx: dx, dy: dy, std_deviation: radius, flood_color: color, flood_opacity: 1}
        )

  def drop_shadow(dx, dy, radius, _color), do: Check.numbers([dx, dy, radius])

  @doc "A Gaussian blur primitive of the radius."
  @spec gaussian_blur(number()) :: t() | error
  def gaussian_blur(radius) when is_number(radius),
    do: new(:fe_gaussian_blur, attrs: %{std_deviation: radius})

  def gaussian_blur(_radius), do: Check.bad(:number)

  @doc "A `:title`: the accessible name of the node it is the first child of."
  @spec title(String.t()) :: t() | error
  def title(text) when is_binary(text), do: new(:title, content: text)
  def title(_text), do: Check.bad(:string)

  @doc "A `:desc`: the accessible description of its parent."
  @spec desc(String.t()) :: t() | error
  def desc(text) when is_binary(text), do: new(:desc, content: text)
  def desc(_text), do: Check.bad(:string)

  @doc """
  The whole drawing (spec/10 §1.1; visualize D-54, D-56, D-142, D-201): attrs `width`,
  `height`, `view_box` (`"0 0 W H"` by default) and `role: "img"`.

  Options:
    * `:view_box`, `:preserve_aspect_ratio` and `:children`;
    * `:title`, the root's `aria_label`, never a `<title>` child, which a browser shows as
      a tooltip under the pointer;
    * `:description`, a `desc/1` first child with the id `<id>-desc`, which
      `aria_describedby` names; a description with no title is named by
      `"aria-labelledby"` alone, a string key as the attribute is spelled;
    * `hidden: true`, `aria_hidden: "true"`: one layer of a picture another element names;
    * `:id`, the root's id and the description's prefix, by default `"mw-"` and the
      base-36 `:erlang.phash2/1` of the title and the description, set when either is;
    * `:class`, the root's own class, and `responsive: true`, which adds the class
      `mw-frame-responsive` after it (spec/10 §3.6) and `preserveAspectRatio="xMidYMid
      meet"` unless given, never an inline `style`.

      iex> root = Macaw.Draw.IR.Element.root(200, 100, title: "Sales", responsive: true)
      iex> Map.take(root.attrs, [:aria_label, :class, :view_box, :role])
      %{aria_label: "Sales", class: "mw-frame-responsive", role: "img", view_box: "0 0 200 100"}
  """
  @spec root(number(), number(), keyword()) :: t() | error
  def root(width, height, opts \\ [])

  def root(width, height, opts) when is_number(width) and is_number(height) and is_list(opts) do
    view_box =
      Keyword.get(
        opts,
        :view_box,
        "0 0 #{Path.format_number(width)} #{Path.format_number(height)}"
      )

    responsive = Keyword.get(opts, :responsive, false) == true
    ratio = Keyword.get(opts, :preserve_aspect_ratio, if(responsive, do: "xMidYMid meet"))
    title = Keyword.get(opts, :title)
    description = Keyword.get(opts, :description)
    ids = label_ids(Keyword.get(opts, :id), title, description)

    attrs =
      %{width: width, height: height, view_box: view_box, role: "img"}
      |> put_present(:preserve_aspect_ratio, ratio)
      |> put_present(:class, root_class(Keyword.get(opts, :class), responsive))
      |> put_present(:id, ids.root)
      |> put_present(:aria_label, title)
      |> put_present("aria-labelledby", if(title == nil, do: ids.named_by))
      |> put_present(:aria_describedby, ids.describedby)
      |> put_present(:aria_hidden, if(Keyword.get(opts, :hidden, false) == true, do: "true"))

    labels =
      if is_binary(description), do: [set_attrs(desc(description), %{id: ids.desc})], else: []

    new(:root, attrs: attrs, children: labels ++ Keyword.get(opts, :children, []))
  end

  def root(width, height, opts),
    do: Check.types([{width, :number}, {height, :number}, {opts, :list}])

  defp root_class(class, false), do: class
  defp root_class(nil, true), do: "mw-frame-responsive"
  defp root_class(class, true), do: "#{class} mw-frame-responsive"

  # The ids of a root's accessible name and description: `nil` throughout when neither text
  # nor an id is given. The prefix is the given id or `mw-` plus the base-36 hash of the
  # two texts, so equal drawings share ids and different ones do not (spec/10 §2.4).
  defp label_ids(nil, nil, nil),
    do: %{root: nil, desc: nil, named_by: nil, describedby: nil}

  defp label_ids(id, title, description) do
    prefix = id || "mw-" <> hash({title, description})
    desc_id = if description, do: prefix <> "-desc"

    %{
      root: prefix,
      desc: desc_id,
      named_by: if(title, do: nil, else: desc_id),
      describedby: if(title, do: desc_id)
    }
  end

  @doc false
  # The lower-case base-36 `:erlang.phash2/1` of a term: every content-derived id
  # (spec/10 §2.4).
  @spec hash(term()) :: String.t()
  def hash(term), do: term |> :erlang.phash2() |> Integer.to_string(36) |> String.downcase()

  defp put_present(map, _key, nil), do: map
  defp put_present(map, key, value), do: Map.put(map, key, value)

  @doc """
  The node drawn only where `shape` is (`:inside`) or only where it is not (`:outside`)
  (spec/10 §1.1, visualize D-211): the shape keeps its geometry alone, its transform,
  style, clip and data attributes dropped, so it is in the node's own user space and a
  node clipped to itself is clipped to its outline wherever its transform puts it.

      iex> square = Macaw.Draw.IR.Element.rect(0, 0, 10, 10, %{fill: "red"})
      iex> clipped = Macaw.Draw.IR.Element.clip(square, square, :inside)
      iex> {clipped.clip.keep, clipped.clip.shape.style}
      {:inside, %{}}
  """
  @spec clip(t(), t(), :inside | :outside) :: t() | error
  def clip(%__MODULE__{} = node, %__MODULE__{} = shape, keep) when keep in [:inside, :outside] do
    attrs = if is_map(shape.attrs), do: Map.filter(shape.attrs, fn {k, _} -> is_atom(k) end)
    geometry = %{shape | style: %{}, transform: nil, clip: nil, attrs: attrs || %{}}
    %{node | clip: %{shape: geometry, keep: keep}}
  end

  def clip(node, shape, keep) when keep in [:inside, :outside],
    do: Check.types([{node, @element}, {shape, @element}])

  def clip(node, shape, _keep),
    do: Check.types([{node, @element}, {shape, @element}, {nil, :keep}])

  # -- editors -----------------------------------------------------------------------------

  @doc """
  The node with one attribute set: `key` an atom, or a string for an attribute the scene
  has no name for (`"data-mw-id"`).

      iex> Macaw.Draw.IR.Element.group([]) |> Macaw.Draw.IR.Element.put_attr("data-mw-id", "f.1.#1") |> Map.fetch!(:attrs)
      %{"data-mw-id" => "f.1.#1"}
  """
  @spec put_attr(t(), atom() | String.t(), term()) :: t() | error
  def put_attr(%__MODULE__{attrs: attrs} = node, key, value)
      when is_map(attrs) and (is_atom(key) or is_binary(key)),
      do: %{node | attrs: Map.put(attrs, key, value)}

  def put_attr(node, key, _value), do: Check.types([{node, @element}, {key, :key}])

  @doc "The node with attributes merged over its own."
  @spec set_attrs(t(), map()) :: t() | error
  def set_attrs(%__MODULE__{attrs: existing} = node, attrs)
      when is_map(existing) and is_map(attrs),
      do: %{node | attrs: Map.merge(existing, attrs)}

  def set_attrs(node, attrs), do: Check.types([{node, @element}, {attrs, :map}])

  @doc "The node with style keys merged over its own."
  @spec set_style(t(), style()) :: t() | error
  def set_style(%__MODULE__{style: existing} = node, style)
      when is_map(existing) and is_map(style),
      do: %{node | style: Map.merge(existing, style)}

  def set_style(node, style), do: Check.types([{node, @element}, {style, :map}])

  @doc "The node with its transform replaced."
  @spec set_transform(t(), Transform.t()) :: t() | error
  def set_transform(%__MODULE__{} = node, %Transform{} = transform),
    do: %{node | transform: transform}

  def set_transform(node, transform),
    do: Check.types([{node, @element}, {transform, {:struct, Transform, :transform}}])

  @doc "The node translated by `(x, y)` after its own transform's operations."
  @spec translate(t(), number(), number()) :: t() | error
  def translate(%__MODULE__{transform: nil} = node, x, y) when is_number(x) and is_number(y),
    do: %{node | transform: Transform.translate(x, y)}

  def translate(%__MODULE__{transform: %Transform{} = t} = node, x, y)
      when is_number(x) and is_number(y),
      do: %{node | transform: Transform.translate(t, x, y)}

  def translate(node, x, y), do: Check.types([{node, @element}, {x, :number}, {y, :number}])

  @doc "Appends a node, or a list of nodes, to a node's children."
  @spec append(t(), t() | [t()]) :: t() | error
  def append(%__MODULE__{children: children} = parent, %__MODULE__{} = child)
      when is_list(children),
      do: %{parent | children: children ++ [child]}

  def append(%__MODULE__{children: children} = parent, more)
      when is_list(children) and is_list(more),
      do: %{parent | children: children ++ more}

  def append(parent, child), do: Check.types([{parent, @element}, {child, :list}])

  @doc "Prepends a node, or a list of nodes, to a node's children."
  @spec prepend(t(), t() | [t()]) :: t() | error
  def prepend(%__MODULE__{children: children} = parent, %__MODULE__{} = child)
      when is_list(children),
      do: %{parent | children: [child | children]}

  def prepend(%__MODULE__{children: children} = parent, more)
      when is_list(children) and is_list(more),
      do: %{parent | children: more ++ children}

  def prepend(parent, child), do: Check.types([{parent, @element}, {child, :list}])

  @doc "The node with its text content set; `nil` clears it."
  @spec set_content(t(), String.t() | nil) :: t() | error
  def set_content(%__MODULE__{} = node, content) when is_binary(content) or is_nil(content),
    do: %{node | content: content}

  def set_content(node, content), do: Check.types([{node, @element}, {content, :string}])

  @doc "A node, or a list of nodes, in a group translated by `(x, y)`."
  @spec translate_group(t() | [t()], number(), number()) :: t() | error
  def translate_group(nodes, x, y)
      when (is_list(nodes) or is_struct(nodes, __MODULE__)) and is_number(x) and is_number(y),
      do: group(List.wrap(nodes), transform: Transform.translate(x, y))

  def translate_group(nodes, x, y),
    do: Check.types([{nodes, :list}, {x, :number}, {y, :number}])

  # -- the datum ---------------------------------------------------------------------------

  @doc """
  Writes a datum's fields onto the node as the data attributes the tooltip reads
  (spec/10 §1.1, §7.3; visualize D-75, D-225).

  `fields` is a map, written in `Enum.sort/1` order, or a keyword list, in its own order.
  `"data-mw-datum"` lists the field names space-separated; `"data-mw-datum-<field>"`
  carries `to_string/1` of each value, every `_` in the name as `-`, a `nil` value and a
  value with no text form (`text?/1`) writing no attribute; `"data-mw-named-<field>"` is
  the value's display name for each field written that `names` holds. Keys are strings,
  so no atom is made from a row's names.

      iex> Macaw.Draw.IR.Element.circle(1, 2, 3)
      ...> |> Macaw.Draw.IR.Element.datum([state: "degraded", big_n: 2], %{state: "Degraded"})
      ...> |> Map.fetch!(:attrs)
      ...> |> Map.drop([:cx, :cy, :r])
      %{
        "data-mw-datum" => "state big_n",
        "data-mw-datum-big-n" => "2",
        "data-mw-datum-state" => "degraded",
        "data-mw-named-state" => "Degraded"
      }
  """
  @spec datum(t(), map() | keyword(), map()) :: t() | error
  def datum(node, fields, names \\ %{})

  def datum(%__MODULE__{} = node, fields, names)
      when (is_map(fields) or is_list(fields)) and is_map(names) do
    case pairs(fields) do
      {:ok, pairs} ->
        listed = Enum.map_join(pairs, " ", fn {field, _value} -> field_name(field) end)

        attrs =
          for {field, value} <- pairs,
              value != nil and text?(value),
              {prefix, text} <- [{"data-mw-datum-", to_string(value)} | named(names, field)],
              into: %{"data-mw-datum" => listed},
              do: {prefix <> :binary.replace(field_name(field), "_", "-", [:global]), text}

        set_attrs(node, attrs)

      :error ->
        {:error, [{[1], {:type, :fields}}]}
    end
  end

  def datum(node, fields, names),
    do: Check.types([{node, @element}, {fields, :map}, {names, :map}])

  defp pairs(fields) when is_map(fields), do: {:ok, Enum.sort(fields)}

  defp pairs(fields) do
    if Enum.all?(fields, &match?({_, _}, &1)), do: {:ok, fields}, else: :error
  end

  @doc false
  # A datum field's name as its attributes spell it.
  @spec field_name(term()) :: String.t()
  def field_name(field) when is_binary(field), do: field
  def field_name(field) when is_atom(field), do: Atom.to_string(field)
  def field_name(field), do: inspect(field)

  defp named(names, field) do
    case Map.get(names, field) || Map.get(names, field_name(field)) do
      name when is_binary(name) -> [{"data-mw-named-", name}]
      _none -> []
    end
  end

  @doc """
  Whether a value has a text form a tooltip shows (spec/10 §1.1; visualize #1111, D-303):
  a string, a number, an atom, or a `Date`, `Time`, `NaiveDateTime` or `DateTime`. A path,
  a geometry, a point, a list, a tuple and any other struct have none.

      iex> Enum.map(["north", ~D[2024-01-01], %{"type" => "Point"}, {1, 2}], &Macaw.Draw.IR.Element.text?/1)
      [true, true, false, false]
  """
  @spec text?(term()) :: boolean()
  def text?(value) when is_binary(value) or is_number(value) or is_atom(value), do: true
  def text?(%struct{}) when struct in [Date, Time, NaiveDateTime, DateTime], do: true
  def text?(_value), do: false

  # -- the effective paint -----------------------------------------------------------------

  # The nodes that draw a shape a fill or a stroke can paint.
  @painted [:path, :rect, :circle, :ellipse, :line, :polyline, :polygon, :text]

  # The keys a text's font is built from, in the order the CSS shorthand writes them.
  @font_keys [:font_style, :font_weight, :font_size, :font_family]

  @doc """
  Whether a canvas draws the node's fill, by its effective fill: its own `:fill`, else
  `inherited`'s (spec/10 §1.1, visualize #934, D-320). `:none` is never drawn whatever a
  group above set; a `:line` has no area; a node that draws no shape has no fill; an
  absent fill is SVG's initial black on a `:text` and nothing on any other shape (D-122).

      iex> alias Macaw.Draw.IR.Element
      iex> Element.fills?(Element.text("A", 0, 0, %{fill: :none}), %{fill: "#000"})
      false
      iex> Element.fills?(Element.text("A", 0, 0), %{})
      true
      iex> Element.fills?(Element.rect(0, 0, 2, 2), %{})
      false
  """
  @spec fills?(t(), style()) :: boolean() | error
  def fills?(%__MODULE__{type: :line}, inherited) when is_map(inherited), do: false

  def fills?(%__MODULE__{type: type} = node, inherited)
      when type in @painted and is_map(inherited) do
    case effective(node, inherited, :fill) do
      nil -> type == :text
      :none -> false
      _paint -> true
    end
  end

  def fills?(%__MODULE__{}, inherited) when is_map(inherited), do: false
  def fills?(node, inherited), do: Check.types([{node, @element}, {inherited, :map}])

  @doc """
  Whether a canvas draws the node's stroke: a shape or a `:text` whose effective stroke is
  neither absent nor `:none`, SVG's initial stroke being none (spec/10 §1.1, D-320).

      iex> alias Macaw.Draw.IR.Element
      iex> Element.strokes?(Element.rect(0, 0, 2, 2, %{stroke: :none}), %{stroke: "#fff"})
      false
      iex> Element.strokes?(Element.line(0, 0, 2, 2), %{stroke: "#fff"})
      true
  """
  @spec strokes?(t(), style()) :: boolean() | error
  def strokes?(%__MODULE__{type: type} = node, inherited)
      when type in @painted and is_map(inherited),
      do: effective(node, inherited, :stroke) not in [nil, :none]

  def strokes?(%__MODULE__{}, inherited) when is_map(inherited), do: false
  def strokes?(node, inherited), do: Check.types([{node, @element}, {inherited, :map}])

  @doc """
  Whether the node paints its stroke under its fill: a `:text` that `strokes?/2`, its
  stroke its own or its groups' (spec/10 §1.1, visualize D-235). A text's stroke is a
  halo, which frames the glyphs and never covers them; every target asks this.

      iex> alias Macaw.Draw.IR.Element
      iex> Element.stroke_first?(Element.text("A", 0, 0, %{fill: "#222"}), %{stroke: "#fff"})
      true
      iex> Element.stroke_first?(Element.rect(0, 0, 2, 2, %{stroke: "#fff"}), %{})
      false
  """
  @spec stroke_first?(t(), style()) :: boolean() | error
  def stroke_first?(%__MODULE__{type: :text} = text, inherited) when is_map(inherited),
    do: strokes?(text, inherited)

  def stroke_first?(%__MODULE__{}, inherited) when is_map(inherited), do: false
  def stroke_first?(node, inherited), do: Check.types([{node, @element}, {inherited, :map}])

  @doc """
  The font a canvas draws a `:text` in, the CSS shorthand `[style] [weight] size family`
  of its effective `:font_style`, `:font_weight`, `:font_size` and `:font_family`
  (spec/10 §1.1, visualize #1150, D-322): the size `font_size/2`'s with `px`, the family
  `"sans-serif"` where none is set, the style and the weight only where set. `nil` when
  none of the four is set on the text or above it, and for every node but a `:text`.

      iex> alias Macaw.Draw.IR.Element
      iex> Element.font(Element.text("A", 0, 10, %{font_weight: :bold}), %{font_size: 20, font_family: "serif"})
      "bold 20px serif"
      iex> Element.font(Element.text("A", 0, 10), %{})
      nil
  """
  @spec font(t(), style()) :: String.t() | nil | error
  def font(%__MODULE__{type: :text} = text, inherited) when is_map(inherited) do
    [font_style, font_weight, font_size, font_family] =
      Enum.map(@font_keys, &effective(text, inherited, &1))

    if font_style || font_weight || font_size || font_family do
      [
        font_style,
        font_weight,
        "#{Path.format_number(font_size(text, inherited))}px",
        font_family || "sans-serif"
      ]
      |> Enum.reject(&is_nil/1)
      |> Enum.map_join(" ", &font_word/1)
    end
  end

  def font(%__MODULE__{}, inherited) when is_map(inherited), do: nil
  def font(node, inherited), do: Check.types([{node, @element}, {inherited, :map}])

  defp font_word(word) when is_binary(word), do: word
  defp font_word(word) when is_number(word), do: Path.format_number(word)
  defp font_word(word) when is_atom(word), do: Atom.to_string(word)
  defp font_word(word), do: inspect(word)

  @doc """
  A text's effective `:font_size` where it is a number, else `10`, the canvas default's:
  the size `font/2` writes and the one an `em` `dy` is read at (spec/10 §1.1, D-321).

      iex> alias Macaw.Draw.IR.Element
      iex> {Element.font_size(Element.text("A", 0, 10), %{font_size: 20}), Element.font_size(Element.text("A", 0, 10), %{})}
      {20, 10}
  """
  @spec font_size(t(), style()) :: number() | error
  def font_size(%__MODULE__{} = node, inherited) when is_map(inherited) do
    case effective(node, inherited, :font_size) do
      size when is_number(size) -> size
      _absent -> 10
    end
  end

  def font_size(node, inherited), do: Check.types([{node, @element}, {inherited, :map}])

  # The effective value of a style key: the node's own when it sets one, else its groups'.
  defp effective(%__MODULE__{style: style}, inherited, key) when is_map(style) do
    case Map.get(style, key) do
      nil -> Map.get(inherited, key)
      own -> own
    end
  end

  defp effective(%__MODULE__{}, inherited, key), do: Map.get(inherited, key)

  # The faults of positional numbers then the rest of a constructor's arguments.
  defp numbers_then(numbers, rest), do: Check.types(Enum.map(numbers, &{&1, :number}) ++ rest)
end
