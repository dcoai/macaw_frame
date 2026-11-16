defmodule Macaw.Draw.SVG.Renderer do
  @moduledoc """
  The writer of the plain SVG builder (spec/07 §24; visualize D-11, #812), copied from
  visualize's `Visualize.SVG.Renderer`: the one serializer of tags, attributes and text
  every SVG the package writes goes through (spec/10 §3.2).

      iex> alias Macaw.Draw.SVG.{Element, Renderer}
      iex> Element.rect(%{x: 1, stroke_width: 2, fill: nil}) |> Renderer.render_to_string()
      ~s(<rect stroke-width="2" x="1"/>)

  - **Attribute names** (`attribute_name/1`): a snake_case atom hyphenates unless it names
    a camel-cased SVG attribute (`view_box` → `viewBox`, …); an already camel-cased atom
    and a binary key pass through.
  - **Attributes** with a `nil` value are omitted; the rest are written sorted by their SVG
    name. A string value escapes `&`, `"`, `<` and `>`; a number is `to_string/1`, an atom
    its name, a `%Macaw.Layers.Color{}` its CSS by `Macaw.Layers.Color.to_css/1`.
  - **Text content** escapes `&`, `<` and `>` only; text with none of them is written as
    it is, uncopied.
  - **Self-closing tags** (`circle`, `ellipse`, `line`, `path`, `polygon`, `polyline`,
    `rect`, `image`, `use`, `stop`, `feDropShadow`, `feGaussianBlur`) close themselves when
    they have no children and no content.

  No `style` attribute is ever written by the writer itself.
  """

  alias Macaw.Draw.Scale.Check
  alias Macaw.Draw.SVG.Element
  alias Macaw.Layers.Color

  @typedoc "A refusal: faults with their paths."
  @type error :: {:error, [Macaw.Layers.Fault.t()]}

  @self_closing ~w(circle ellipse line path polygon polyline rect image use stop feDropShadow feGaussianBlur)a

  # The SVG attributes spelled in camel case rather than hyphenated (visualize D-11).
  @camel_case %{
    view_box: "viewBox",
    preserve_aspect_ratio: "preserveAspectRatio",
    gradient_units: "gradientUnits",
    gradient_transform: "gradientTransform",
    pattern_units: "patternUnits",
    pattern_transform: "patternTransform",
    clip_path_units: "clipPathUnits",
    mask_units: "maskUnits",
    std_deviation: "stdDeviation",
    marker_width: "markerWidth",
    marker_height: "markerHeight",
    marker_units: "markerUnits",
    ref_x: "refX",
    ref_y: "refY",
    spread_method: "spreadMethod",
    text_length: "textLength",
    length_adjust: "lengthAdjust"
  }

  @doc "An element tree's markup as iodata."
  @spec render(Element.t()) :: iodata() | error
  def render(%Element{} = element), do: element(element)
  def render(_element), do: Check.bad(:element)

  @doc "An element tree's markup as a binary."
  @spec render_to_string(Element.t()) :: String.t() | error
  def render_to_string(%Element{} = element), do: element |> element() |> IO.iodata_to_binary()
  def render_to_string(_element), do: Check.bad(:element)

  @doc """
  The SVG attribute name of a key, shared by every SVG writer.

      iex> Macaw.Draw.SVG.Renderer.attribute_name(:stroke_width)
      "stroke-width"
      iex> Macaw.Draw.SVG.Renderer.attribute_name(:view_box)
      "viewBox"
      iex> Macaw.Draw.SVG.Renderer.attribute_name(:viewBox)
      "viewBox"
  """
  @spec attribute_name(atom() | String.t()) :: String.t() | error
  def attribute_name(key) when is_atom(key) do
    case Map.fetch(@camel_case, key) do
      {:ok, name} -> name
      :error -> key |> Atom.to_string() |> :binary.replace("_", "-", [:global])
    end
  end

  def attribute_name(key) when is_binary(key), do: key
  def attribute_name(_key), do: Check.bad(:key)

  @doc false
  # The attributes as written: nil omitted, sorted by SVG name, values escaped.
  @spec attributes(map()) :: iodata()
  def attributes(attrs) when map_size(attrs) == 0, do: []

  def attributes(attrs) do
    named = for {key, value} <- attrs, value != nil, do: {name(key), value}
    for {name, value} <- List.keysort(named, 0), do: [" ", name, "=\"", value(value), "\""]
  end

  @doc false
  # Text content: `&`, `<` and `>` escaped, text with none of them as it is.
  @spec text(term()) :: iodata()
  def text(text) when is_binary(text) do
    case :binary.match(text, ["&", "<", ">"]) do
      :nomatch ->
        text

      _found ->
        text
        |> String.replace("&", "&amp;")
        |> String.replace("<", "&lt;")
        |> String.replace(">", "&gt;")
    end
  end

  def text(text), do: text |> Kernel.to_string() |> text()

  @doc false
  # An attribute value: a string escaped, a number and an atom written, a color its CSS.
  @spec value(term()) :: iodata()
  def value(value) when is_binary(value) do
    case :binary.match(value, ["&", "\"", "<", ">"]) do
      :nomatch ->
        value

      _found ->
        value
        |> String.replace("&", "&amp;")
        |> String.replace("\"", "&quot;")
        |> String.replace("<", "&lt;")
        |> String.replace(">", "&gt;")
    end
  end

  def value(%Color{} = color), do: Color.to_css(color)
  def value(value) when is_number(value), do: Kernel.to_string(value)
  def value(value) when is_atom(value), do: Atom.to_string(value)
  def value(value), do: value |> inspect() |> value()

  defp name(key) when is_atom(key) or is_binary(key), do: attribute_name(key)
  defp name(key), do: inspect(key)

  defp element(%Element{tag: tag, attrs: attrs, children: [], content: nil})
       when tag in @self_closing,
       do: ["<", Atom.to_string(tag), attributes(attrs || %{}), "/>"]

  defp element(%Element{tag: tag, attrs: attrs, children: children, content: content}) do
    tag = tag_name(tag)
    inner = if content == nil, do: [], else: text(content)

    [
      "<",
      tag,
      attributes(attrs || %{}),
      ">",
      inner,
      Enum.map(List.wrap(children), &element/1),
      "</",
      tag,
      ">"
    ]
  end

  defp element(_other), do: []

  defp tag_name(tag) when is_atom(tag), do: Atom.to_string(tag)
  defp tag_name(tag), do: Kernel.to_string(tag)
end
