defmodule Macaw.Draw.Render do
  @moduledoc """
  A scene written to a target (spec/10 §2, §3), at the scope the axes use: the SVG writer
  of `Macaw.Draw.IR.Element` groups, paths, lines and texts. The dispatch over every
  target, the other node types and the canvases join it with the scene (proposal #7).

  `to_string(node, opts)` answers `{:ok, svg}`, written through the one serializer of
  spec/10 §3.2, the plain builder's `Macaw.Draw.SVG.Renderer`, from the tree
  `Macaw.Draw.SVG.Element.from_ir/1` makes: attributes in SVG-name order, a key hyphenated
  (`font_size` as `font-size`) unless SVG spells it in camel case, a number by
  `Macaw.Draw.IR.Path.format_number/1`, a literal color by `Macaw.Layers.Color.to_css/1`,
  attribute values escaped and text escaped of `&`, `<` and `>`. `:backend` names the target, `:svg` (the default and,
  for now, the only one); another is `{[:backend], {:unknown, :backend, spelling}}`.
  Nothing is read from the application environment (spec/06 §1.1).
  """

  alias Macaw.Draw.IR.{Element, Path, Transform}
  alias Macaw.Draw.Scale.Check
  alias Macaw.Layers.Color

  @typedoc "A refusal: faults with their paths."
  @type error :: {:error, [Macaw.Layers.Fault.t()]}

  @tags %{group: :g, root: :svg}

  @doc "The theme mode a backend writes: `:css` for SVG (spec/10 §3)."
  @spec mode(term()) :: :css | :literal
  def mode(:canvas), do: :literal
  def mode("canvas"), do: :literal
  def mode(_backend), do: :css

  @doc "`node` written by the target `:backend` names: `{:ok, string}` or `{:error, faults}`."
  @spec to_string(Element.t(), keyword()) :: {:ok, String.t()} | error
  def to_string(node, opts \\ [])

  def to_string(%Element{} = node, opts) when is_list(opts) do
    case Keyword.get(opts, :backend, :svg) do
      backend when backend in [:svg, "svg"] ->
        {:ok,
         node |> Macaw.Draw.SVG.Element.from_ir() |> Macaw.Draw.SVG.Renderer.render_to_string()}

      backend ->
        {:error, [{[:backend], {:unknown, :backend, spelling(backend)}}]}
    end
  end

  def to_string(node, opts),
    do: Check.types([{node, {:struct, Element, :element}}, {opts, :list}])

  defp spelling(backend) when is_atom(backend), do: Atom.to_string(backend)
  defp spelling(backend), do: backend

  @doc false
  # A node's SVG tag: `:group` is `g`, `:root` is `svg`, any other type its own name.
  @spec tag(Element.t()) :: atom()
  def tag(%Element{type: type}), do: Map.get(@tags, type, type)

  @doc false
  # A node's attributes as its SVG writer writes them: geometry, then style over it (`nil`
  # left out), then the path's `d` and the transform, each key by its SVG name and each
  # value as the text written (a number by `Macaw.Draw.IR.Path.format_number/1`, a literal
  # color by `Macaw.Layers.Color.to_css/1`). `Macaw.Draw.SVG.Element.from_ir/1` builds the
  # builder's element from these, and the builder's writer writes them.
  @spec attributes(Element.t()) :: %{String.t() => String.t()}
  def attributes(%Element{} = node) do
    geometric = for {k, v} <- node.attrs || %{}, do: {name(k), value(v)}
    styled = for {k, v} <- node.style || %{}, v != nil, do: {name(k), value(v)}
    drawn = if node.path, do: [{"d", Path.to_string(node.path)}], else: []

    moved =
      case node.transform do
        %Transform{} = t -> [{"transform", Transform.to_string(t)}]
        _ -> []
      end

    Map.new(geometric ++ styled ++ drawn ++ moved)
  end

  defp name(key) when is_atom(key) or is_binary(key),
    do: Macaw.Draw.SVG.Renderer.attribute_name(key)

  defp name(key), do: inspect(key)

  defp value(%Color{} = color), do: Color.to_css(color)
  defp value(v) when is_number(v), do: Path.format_number(v)
  defp value(v) when is_binary(v), do: v
  defp value(v) when is_atom(v), do: Atom.to_string(v)
  defp value(v), do: inspect(v)
end
