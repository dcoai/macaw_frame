defmodule Macaw.Draw.SVG do
  @moduledoc """
  The plain SVG builder's fluent API (spec/07 §24; visualize spec/02 §5), copied from
  visualize's `Visualize.SVG`: markup for host code and tests without a frame. A frame
  draws through the scene IR and its renderers (spec/10), and the builder shares their
  attribute naming and escaping, so the two write the same markup for the same element.

      iex> alias Macaw.Draw.SVG
      iex> SVG.new(width: 400, height: 300)
      ...> |> SVG.append(:rect, x: 10, y: 10, width: 100, height: 50, fill: "blue")
      ...> |> SVG.append(:circle, cx: 200, cy: 150, r: 40, fill: "red")
      ...> |> SVG.to_string()
      ~s(<svg height="300" width="400" xmlns="http://www.w3.org/2000/svg">) <>
        ~s(<rect fill="blue" height="50" width="100" x="10" y="10"/>) <>
        ~s(<circle cx="200" cy="150" fill="red" r="40"/></svg>)

  `render/1` answers the markup as iodata, `to_string/1` as a binary. A path is a
  `Macaw.Draw.IR.Path`; visualize's `Visualize.SVG.Path` shim is not carried over.
  """

  alias Macaw.Draw.Scale.Check
  alias Macaw.Draw.SVG.{Element, Renderer}

  @typedoc "A refusal: faults with their paths."
  @type error :: {:error, [Macaw.Layers.Fault.t()]}

  @doc "A root `<svg>` with `attrs`."
  @spec new(Element.attrs()) :: Element.t() | error
  def new(attrs \\ []), do: Element.svg(attrs)

  @doc "Appends an element, a scene IR element or a list of them to `parent`."
  @spec append(Element.t(), term()) :: Element.t() | error
  def append(parent, child), do: Element.append(parent, child)

  @doc "Appends a new element of `tag` with `attrs` to `parent`."
  @spec append(Element.t(), atom(), Element.attrs()) :: Element.t() | error
  def append(%Element{} = parent, tag, attrs) do
    case Element.new(tag, attrs) do
      %Element{} = child ->
        Element.append(parent, child)

      {:error, faults} ->
        {:error,
         Enum.map(faults, fn
           {[i], r} -> {[i + 1], r}
           {[], r} -> {[1], r}
         end)}
    end
  end

  def append(_parent, _tag, _attrs), do: Check.bad(:element)

  @doc "Appends each of `children` in order."
  @spec append_all(Element.t(), [term()]) :: Element.t() | error
  def append_all(%Element{} = parent, children) when is_list(children),
    do: Element.append(parent, children)

  def append_all(parent, children),
    do: Check.types([{parent, {:struct, Element, :element}}, {children, :list}])

  @doc "A `<g>` with `attrs`."
  @spec group(Element.attrs()) :: Element.t() | error
  def group(attrs \\ []), do: Element.g(attrs)

  @doc "A `<g transform=\"translate(x,y)\">` around `elements`."
  @spec translate(Element.t() | [Element.t()], number(), number()) :: Element.t() | error
  def translate(elements, x, y) when is_number(x) and is_number(y) do
    case Element.append(Element.g(transform: "translate(#{x},#{y})"), elements) do
      %Element{} = group -> group
      {:error, _faults} -> {:error, [{[], {:type, :element}}]}
    end
  end

  def translate(_elements, x, y),
    do: {:error, for({v, i} <- [{x, 1}, {y, 2}], not is_number(v), do: {[i], {:type, :number}})}

  @doc "The markup as iodata."
  @spec render(Element.t()) :: iodata() | error
  def render(element), do: Renderer.render(element)

  @doc "The markup as a binary."
  @spec to_string(Element.t()) :: String.t() | error
  def to_string(element), do: Renderer.render_to_string(element)

  @doc "A `<rect>`."
  @spec rect(Element.attrs()) :: Element.t() | error
  def rect(attrs \\ []), do: Element.rect(attrs)

  @doc "A `<circle>`."
  @spec circle(Element.attrs()) :: Element.t() | error
  def circle(attrs \\ []), do: Element.circle(attrs)

  @doc "A `<line>`."
  @spec line(Element.attrs()) :: Element.t() | error
  def line(attrs \\ []), do: Element.line(attrs)

  @doc "A `<path>`."
  @spec path(Element.attrs()) :: Element.t() | error
  def path(attrs \\ []), do: Element.path(attrs)

  @doc "A `<polyline>`."
  @spec polyline(Element.attrs()) :: Element.t() | error
  def polyline(attrs \\ []), do: Element.polyline(attrs)

  @doc "A `<polygon>`."
  @spec polygon(Element.attrs()) :: Element.t() | error
  def polygon(attrs \\ []), do: Element.polygon(attrs)

  @doc "A `<text>` of `content`."
  @spec text(String.t(), Element.attrs()) :: Element.t() | error
  def text(content, attrs \\ [])

  def text(content, attrs) when is_binary(content) do
    case Element.text(attrs) do
      %Element{} = text -> Element.content(text, content)
      {:error, _faults} -> {:error, [{[1], {:type, :attrs}}]}
    end
  end

  def text(_content, _attrs), do: Check.bad(:string)
end
