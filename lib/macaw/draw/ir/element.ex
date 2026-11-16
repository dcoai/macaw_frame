defmodule Macaw.Draw.IR.Element do
  @moduledoc """
  A scene node (spec/10 §1.1), at the scope the axes use: the struct, `new/2` and the
  `group/2`, `path/2`, `line/5`, `rect/5` and `text/2` constructors, copied from visualize's
  `Visualize.IR.Element`. The other node types' constructors join it with the scene
  (proposal #7).

  A node is `%Macaw.Draw.IR.Element{type, attrs, style, transform, children, content,
  path, clip}`: geometric attributes, the style keys a target writes, a
  `Macaw.Draw.IR.Transform`, child nodes, a text's content and a `:path`'s
  `Macaw.Draw.IR.Path`. A constructor given an argument of the wrong type answers its
  fault.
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

  @type t :: %__MODULE__{
          type: atom(),
          attrs: map(),
          style: map(),
          transform: Transform.t() | nil,
          children: [t()],
          content: String.t() | nil,
          path: Path.t() | nil,
          clip: nil | %{shape: t(), keep: :inside | :outside}
        }
  @typedoc "A node's style: the keys of spec/10 §1.1."
  @type style :: map()
  @typedoc "A refusal: faults with their paths."
  @type error :: {:error, [Macaw.Layers.Fault.t()]}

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

  @doc "A `:line` node from `(x1, y1)` to `(x2, y2)`."
  @spec line(number(), number(), number(), number(), style()) :: t() | error
  def line(x1, y1, x2, y2, style \\ %{})

  def line(x1, y1, x2, y2, style)
      when is_number(x1) and is_number(y1) and is_number(x2) and is_number(y2) and is_map(style),
      do: new(:line, attrs: %{x1: x1, y1: y1, x2: x2, y2: y2}, style: style)

  def line(x1, y1, x2, y2, style),
    do: Check.types([{x1, :number}, {y1, :number}, {x2, :number}, {y2, :number}, {style, :map}])

  @doc "A `:rect` node at `(x, y)`, `width` by `height`."
  @spec rect(number(), number(), number(), number(), style()) :: t() | error
  def rect(x, y, width, height, style \\ %{})

  def rect(x, y, width, height, style)
      when is_number(x) and is_number(y) and is_number(width) and is_number(height) and
             is_map(style),
      do: new(:rect, attrs: %{x: x, y: y, width: width, height: height}, style: style)

  def rect(x, y, width, height, style),
    do:
      Check.types([
        {x, :number},
        {y, :number},
        {width, :number},
        {height, :number},
        {style, :map}
      ])

  @doc "A `:text` node with options `:x`, `:y`, `:dx`, `:dy` and `:style`."
  @spec text(String.t(), keyword()) :: t() | error
  def text(content, opts) when is_binary(content) and is_list(opts) do
    attrs = opts |> Keyword.take([:x, :y, :dx, :dy]) |> Map.new()
    new(:text, attrs: attrs, style: Keyword.get(opts, :style, %{}), content: content)
  end

  def text(content, opts), do: Check.types([{content, :string}, {opts, :list}])

  @doc "Appends a node, or a list of nodes, to a node's children."
  @spec append(t(), t() | [t()]) :: t() | error
  def append(%__MODULE__{children: children} = parent, %__MODULE__{} = child),
    do: %{parent | children: children ++ [child]}

  def append(%__MODULE__{children: children} = parent, more) when is_list(more),
    do: %{parent | children: children ++ more}

  def append(parent, child),
    do: Check.types([{parent, {:struct, __MODULE__, :element}}, {child, :list}])
end
