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

  # The attribute names the package writes, hyphenated once when the module compiles, so
  # a write looks a name up rather than spelling it (spec/12 §5.1).
  @hyphenated ~w(x y x1 y1 x2 y2 cx cy r rx ry width height d points transform href id class
                 offset fill fill_opacity fill_rule stroke stroke_width stroke_dasharray
                 stroke_dashoffset stroke_linejoin stroke_linecap stroke_opacity
                 stroke_miterlimit font_family font_size font_weight font_style text_anchor
                 dominant_baseline opacity vector_effect paint_order clip_path mask filter
                 stop_color stop_opacity dx dy xmlns mix_blend_mode)a
  @names Map.merge(
           Map.new(@hyphenated, &{&1, &1 |> Atom.to_string() |> String.replace("_", "-")}),
           @camel_case
         )

  @doc "An element tree's markup as iodata."
  @spec render(Element.t()) :: iodata() | error
  def render(%Element{} = element), do: element(element, patterns())
  def render(_element), do: Check.bad(:element)

  @doc "An element tree's markup as a binary."
  @spec render_to_string(Element.t()) :: String.t() | error
  def render_to_string(%Element{} = element),
    do: element |> element(patterns()) |> IO.iodata_to_binary()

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
    case Map.fetch(@names, key) do
      {:ok, name} -> name
      :error -> key |> Atom.to_string() |> :binary.replace("_", "-", [:global])
    end
  end

  def attribute_name(key) when is_binary(key), do: key
  def attribute_name(_key), do: Check.bad(:key)

  # The patterns every value is searched for, compiled once a render (spec/12 §5.1): a
  # search with a pattern compiled per call spends more time compiling it than searching.
  defp patterns do
    %{
      text: :binary.compile_pattern(["&", "<", ">"]),
      quote: :binary.compile_pattern("\""),
      all: :binary.compile_pattern(["&", "\"", "<", ">"])
    }
  end

  @doc false
  # The attributes as written: nil omitted, sorted by SVG name, values escaped.
  @spec attributes(map()) :: iodata()
  def attributes(attrs), do: attributes(attrs, patterns())

  defp attributes(attrs, _patterns) when map_size(attrs) == 0, do: []

  defp attributes(attrs, patterns) do
    sorted = :lists.keysort(1, attrs |> :maps.to_list() |> named([]))
    written(sorted, patterns, [])
  end

  # The attributes' names, `nil` values left out; then each written, in one pass each, so
  # an element's attributes cost a few calls apiece (spec/12 §5.1).
  defp named([], acc), do: :lists.reverse(acc)
  defp named([{_key, nil} | rest], acc), do: named(rest, acc)
  defp named([{key, value} | rest], acc), do: named(rest, [{name(key), value} | acc])

  defp written([], _patterns, acc), do: :lists.reverse(acc)

  defp written([{name, value} | rest], patterns, acc),
    do: written(rest, patterns, [[" ", name, "=\"", value(value, patterns), "\""] | acc])

  @doc false
  # Text content: `&`, `<` and `>` escaped, text with none of them as it is.
  @spec text(term()) :: iodata()
  def text(text), do: text(text, patterns())

  defp text(text, %{text: special}) when is_binary(text) do
    case :binary.match(text, special) do
      :nomatch -> text
      _found -> escaped(text, :binary.matches(text, special), 0)
    end
  end

  defp text(text, patterns), do: text |> Kernel.to_string() |> text(patterns)

  @doc false
  # An attribute value: a string escaped, a number and an atom written, a color its CSS.
  @spec value(term()) :: iodata()
  def value(value), do: value(value, patterns())

  defp value(value, %{text: special, quote: quote, all: all}) when is_binary(value) do
    case :binary.match(value, special) do
      # The common case, a value with no `&`, `<` or `>` (a class, a number's text, an
      # item's JSON): only its quotes, split once and joined by their entity.
      :nomatch ->
        case :binary.split(value, quote, [:global]) do
          [_one] -> value
          parts -> Enum.intersperse(parts, "&quot;")
        end

      _found ->
        escaped(value, :binary.matches(value, all), 0)
    end
  end

  defp value(%Color{} = color, _patterns), do: Color.to_css(color)
  defp value(value, _patterns) when is_float(value), do: :erlang.float_to_binary(value, [:short])
  defp value(value, _patterns) when is_integer(value), do: Integer.to_string(value)
  defp value(value, _patterns) when is_atom(value), do: Atom.to_string(value)
  defp value(value, patterns), do: value |> inspect() |> value(patterns)

  # A text with its matched characters (`:binary.matches/2`'s `{at, 1}`) replaced by
  # their entities, the runs between them kept as they are: one pass, whatever it holds.
  defp escaped(text, [], from), do: [binary_part(text, from, byte_size(text) - from)]

  defp escaped(text, [{at, 1} | rest], from) do
    [
      binary_part(text, from, at - from),
      entity(:binary.at(text, at)) | escaped(text, rest, at + 1)
    ]
  end

  defp entity(?&), do: "&amp;"
  defp entity(?"), do: "&quot;"
  defp entity(?<), do: "&lt;"
  defp entity(?>), do: "&gt;"

  defp name(key) when is_binary(key), do: key
  defp name(key) when is_atom(key), do: attribute_name(key)
  defp name(key), do: inspect(key)

  defp element(%Element{tag: tag, attrs: attrs, children: [], content: nil}, patterns)
       when tag in @self_closing,
       do: ["<", Atom.to_string(tag), attributes(attrs || %{}, patterns), "/>"]

  defp element(
         %Element{tag: tag, attrs: attrs, children: children, content: content},
         patterns
       ) do
    tag = tag_name(tag)
    inner = if content == nil, do: [], else: text(content, patterns)

    [
      "<",
      tag,
      attributes(attrs || %{}, patterns),
      ">",
      inner,
      Enum.map(List.wrap(children), &element(&1, patterns)),
      "</",
      tag,
      ">"
    ]
  end

  defp element(_other, _patterns), do: []

  defp tag_name(tag) when is_atom(tag), do: Atom.to_string(tag)
  defp tag_name(tag), do: Kernel.to_string(tag)
end
