defmodule Macaw.Draw.Render do
  @moduledoc """
  A scene written to a target (spec/10 §2, §3), at the scope the axes use: the SVG writer
  of `Macaw.Draw.IR.Element` groups, paths, lines and texts. The dispatch over every
  target, the other node types and the canvases join it with the scene (proposal #7).

  `to_string(node, opts)` answers `{:ok, svg}`. Attributes are written in name order, a
  style key hyphenated (`font_size` as `font-size`), a number by
  `Macaw.Draw.IR.Path.format_number/1`, a literal color by `Macaw.Layers.Color.to_css/1`,
  text and attribute values escaped. `:backend` names the target, `:svg` (the default and,
  for now, the only one); another is `{[:backend], {:unknown, :backend, spelling}}`.
  Nothing is read from the application environment (spec/06 §1.1).
  """

  alias Macaw.Draw.IR.{Element, Path, Transform}
  alias Macaw.Draw.Scale.Check
  alias Macaw.Layers.Color

  @typedoc "A refusal: faults with their paths."
  @type error :: {:error, [Macaw.Layers.Fault.t()]}

  @tags %{group: "g", root: "svg"}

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
      backend when backend in [:svg, "svg"] -> {:ok, node |> svg() |> IO.iodata_to_binary()}
      backend -> {:error, [{[:backend], {:unknown, :backend, spelling(backend)}}]}
    end
  end

  def to_string(node, opts),
    do: Check.types([{node, {:struct, Element, :element}}, {opts, :list}])

  defp spelling(backend) when is_atom(backend), do: Atom.to_string(backend)
  defp spelling(backend), do: backend

  defp svg(%Element{type: type, children: children, content: content} = node) do
    tag = Map.get(@tags, type, Atom.to_string(type))
    attrs = attrs(node)

    case {children, content} do
      {[], nil} ->
        ["<", tag, attrs, "/>"]

      _ ->
        inner = [Enum.map(List.wrap(children), &svg/1), escape(content)]
        ["<", tag, attrs, ">", inner, "</", tag, ">"]
    end
  end

  defp svg(_other), do: []

  defp attrs(%Element{} = node) do
    geometric = for {k, v} <- node.attrs || %{}, do: {name(k), value(v)}
    styled = for {k, v} <- node.style || %{}, v != nil, do: {name(k), value(v)}
    drawn = if node.path, do: [{"d", Path.to_string(node.path)}], else: []

    moved =
      case node.transform do
        %Transform{} = t -> [{"transform", Transform.to_string(t)}]
        _ -> []
      end

    (geometric ++ styled ++ drawn ++ moved)
    |> Map.new()
    |> Enum.sort()
    |> Enum.map(fn {k, v} -> [" ", k, "=\"", escape(v), "\""] end)
  end

  defp name(key) when is_atom(key), do: key |> Atom.to_string() |> String.replace("_", "-")
  defp name(key) when is_binary(key), do: key
  defp name(key), do: inspect(key)

  defp value(%Color{} = color), do: Color.to_css(color)
  defp value(v) when is_number(v), do: Path.format_number(v)
  defp value(v) when is_binary(v), do: v
  defp value(v) when is_atom(v), do: Atom.to_string(v)
  defp value(v), do: inspect(v)

  defp escape(nil), do: []

  defp escape(text) when is_binary(text) do
    for <<c::utf8 <- text>>, into: "" do
      case c do
        ?& -> "&amp;"
        ?< -> "&lt;"
        ?> -> "&gt;"
        ?" -> "&quot;"
        c -> <<c::utf8>>
      end
    end
  end

  defp escape(other), do: escape(Kernel.to_string(other))
end
