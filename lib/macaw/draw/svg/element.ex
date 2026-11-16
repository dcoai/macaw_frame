defmodule Macaw.Draw.SVG.Element do
  @moduledoc """
  An SVG element as data (spec/07 §24), copied from visualize's `Visualize.SVG.Element`:
  `%Macaw.Draw.SVG.Element{tag, attrs, children, content}`, mirroring an element one to
  one: `tag` an SVG tag atom, `attrs` a map, `children` a list of elements, `content` text
  or `nil`.

      iex> alias Macaw.Draw.SVG.Element
      iex> Element.svg(width: 10) |> Element.append(Element.circle(r: 2)) |> to_string()
      ~s(<svg width="10" xmlns="http://www.w3.org/2000/svg"><circle r="2"/></svg>)

  `new(tag, attrs)` and one constructor per tag build elements, each taking a map or a
  keyword list; `attrs/2` merges attributes; `append/2` appends an element, a scene IR
  element (converted by `from_ir/1`) or a list mixing both; `content/2` sets the text.
  `from_ir/1` converts a `Macaw.Draw.IR.Element` tree to the element tree its SVG renderer
  writes, exactly: the renderer writes through it (spec/10 §3.2). The element implements
  `String.Chars`, and `Phoenix.HTML.Safe` when `Phoenix.HTML` is loaded, so it
  interpolates into a template as markup; `Macaw.Draw` takes no Phoenix dependency.
  """

  alias Macaw.Draw.IR
  alias Macaw.Draw.Scale.Check

  defstruct tag: nil, attrs: %{}, children: [], content: nil

  @type t :: %__MODULE__{
          tag: atom(),
          attrs: map(),
          children: [t()],
          content: String.t() | nil
        }
  @typedoc "Attributes: a map, or a keyword list."
  @type attrs :: map() | keyword()
  @typedoc "A refusal: faults with their paths."
  @type error :: {:error, [Macaw.Layers.Fault.t()]}

  @doc "An element of `tag` with `attrs`."
  @spec new(atom(), attrs()) :: t() | error
  def new(tag, attrs \\ %{})

  def new(tag, attrs) when is_atom(tag) and (is_map(attrs) or is_list(attrs)) do
    case to_map(attrs) do
      {:ok, attrs} -> %__MODULE__{tag: tag, attrs: attrs}
      :error -> {:error, [{[1], {:type, :attrs}}]}
    end
  end

  def new(tag, attrs) do
    {:error,
     if(is_atom(tag), do: [], else: [{[], {:type, :atom}}]) ++
       if(is_map(attrs) or is_list(attrs), do: [], else: [{[1], {:type, :attrs}}])}
  end

  @doc "A root `<svg>`, with `xmlns=\"http://www.w3.org/2000/svg\"`."
  @spec svg(attrs()) :: t() | error
  def svg(attrs \\ %{}) do
    with %__MODULE__{} = svg <- tagged(:svg, attrs),
         do: %{svg | attrs: Map.put_new(svg.attrs, :xmlns, "http://www.w3.org/2000/svg")}
  end

  for tag <-
        ~w(g rect circle ellipse line polyline polygon path text tspan defs clipPath linearGradient radialGradient stop title)a do
    @doc "A `<#{tag}>` element."
    @spec unquote(tag)(attrs()) :: t() | error
    def unquote(tag)(attrs \\ %{}), do: tagged(unquote(tag), attrs)
  end

  defp tagged(tag, attrs) do
    case new(tag, attrs) do
      {:error, _faults} -> {:error, [{[], {:type, :attrs}}]}
      element -> element
    end
  end

  @doc "Merges attributes into an element's."
  @spec attrs(t(), attrs()) :: t() | error
  def attrs(%__MODULE__{} = element, attrs) when is_map(attrs) or is_list(attrs) do
    case to_map(attrs) do
      {:ok, attrs} -> %{element | attrs: Map.merge(element.attrs, attrs)}
      :error -> {:error, [{[1], {:type, :attrs}}]}
    end
  end

  def attrs(element, attrs),
    do: Check.types([{element, {:struct, __MODULE__, :element}}, {attrs, :attrs}])

  @doc "Appends an element, a `Macaw.Draw.IR.Element` (by `from_ir/1`), or a list mixing both."
  @spec append(t(), t() | IR.Element.t() | [t() | IR.Element.t()]) :: t() | error
  def append(%__MODULE__{} = parent, children) when is_list(children) do
    case Enum.find_index(children, &(not element?(&1))) do
      nil -> %{parent | children: parent.children ++ Enum.map(children, &child/1)}
      i -> {:error, [{[1, i], {:type, :element}}]}
    end
  end

  def append(%__MODULE__{} = parent, child) do
    if element?(child),
      do: %{parent | children: parent.children ++ [child(child)]},
      else: {:error, [{[1], {:type, :element}}]}
  end

  def append(_parent, _children), do: Check.bad(:element)

  defp element?(term), do: is_struct(term, __MODULE__) or is_struct(term, IR.Element)

  defp child(%IR.Element{} = node), do: from_ir(node)
  defp child(element), do: element

  @doc "Sets an element's text content; `nil` clears it."
  @spec content(t(), String.t() | nil) :: t() | error
  def content(%__MODULE__{} = element, text) when is_binary(text) or is_nil(text),
    do: %{element | content: text}

  def content(element, text),
    do: Check.types([{element, {:struct, __MODULE__, :element}}, {text, :string}])

  @doc """
  The element tree the SVG renderer writes for a scene IR element tree (spec/10 §3): each
  node's tag, its attributes as `Macaw.Draw.Render.SVG` writes them, its children and its
  text, so the builder and the renderer write one markup. A clipped node converted alone
  is its definition and itself, side by side in a group; a node the renderer refuses is
  left out, as an interpolation leaves it out (spec/10 §3.5).
  """
  @spec from_ir(IR.Element.t()) :: t() | error
  def from_ir(%IR.Element{} = node) do
    case Macaw.Draw.Render.SVG.tree(node, [], %{}, %{resolve: :css}) do
      {[element], _faults} -> element
      {elements, _faults} -> %__MODULE__{tag: :g, attrs: %{}, children: elements}
    end
  end

  def from_ir(_node), do: Check.bad(:element)

  defp to_map(attrs) when is_map(attrs), do: {:ok, attrs}

  defp to_map(attrs) do
    if Keyword.keyword?(attrs), do: {:ok, Map.new(attrs)}, else: :error
  end
end

defimpl String.Chars, for: Macaw.Draw.SVG.Element do
  def to_string(element), do: Macaw.Draw.SVG.Renderer.render_to_string(element)
end

# Into a template as markup when Phoenix.HTML is loaded; Macaw.Draw takes no dependency on it.
if Code.ensure_loaded?(Phoenix.HTML.Safe) do
  defimpl Phoenix.HTML.Safe, for: Macaw.Draw.SVG.Element do
    def to_iodata(element), do: Macaw.Draw.SVG.Renderer.render(element)
  end
end
