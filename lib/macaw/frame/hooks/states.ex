defmodule Macaw.Frame.Hooks.States do
  @moduledoc """
  View states as data (spec/10 §7.2), copied from visualize's `Visualize.Hooks.States`: a
  hook draws a hover or a focus in an overlay outside the patched subtree, where the
  style stack cannot reach it, so the server resolves the state's look and hands it over.

  `attrs(value, state)` answers `[{"data-mw-hover", json}]` or `[{"data-mw-focused",
  json}]`: a JSON object from an SVG presentation attribute to its value, the palette's
  `"hover"` or `"focused"` style looked up as every palette name is (the document's own
  styles, then the theme's palette), resolved `:literal`, only the keys an overlay draws
  (`fill`, `fill-opacity`, `stroke`, `stroke-width`, `stroke-opacity`,
  `stroke-dasharray`, `stroke-linecap`, `stroke-linejoin`, `opacity`), a binding or a
  paint left out. The focus marker lays its look over a 2-unit stroke in the theme's text
  color dashed `4 2` (spec/11 §5.6); a hover has no look of its own beyond its style. A
  theme swap is a new value, so the next hover's outline is the new theme's.

  **The looks are resolved once per theme and document styles** (`looks/2`, held in the
  drawing's `looks` and carried from drawing to drawing while neither changes): a render
  writes the JSON held and resolves nothing, so no tick pays for a look (spec/12 §7).
  """

  alias Macaw.Frame.Value
  alias Macaw.Layers.Color

  @overlay [
    :fill,
    :fill_opacity,
    :stroke,
    :stroke_width,
    :stroke_opacity,
    :stroke_dasharray,
    :stroke_linecap,
    :stroke_linejoin,
    :opacity
  ]

  @doc """
  The view state's attribute for `value`'s Frame: `data-mw-hover` for `:hover`,
  `data-mw-focused` for `:focused`, each a JSON object of presentation attributes. A
  state of another name is `{:error, [{[1], {:enum, [:hover, :focused]}}]}`.
  """
  @spec attrs(Value.t() | term(), :hover | :focused) ::
          [{String.t(), String.t()}] | {:error, [Macaw.Layers.Fault.t()]}
  def attrs(value, :hover), do: [{"data-mw-hover", held(value).hover}]
  def attrs(value, :focused), do: [{"data-mw-focused", held(value).focused}]

  def attrs(_value, _state), do: {:error, [{[1], {:enum, [:hover, :focused]}}]}

  # The looks the drawing holds; a value with no drawing has them resolved here.
  defp held(%Value{drawing: %{looks: %{hover: _, focused: _} = looks}}), do: looks
  defp held(%Value{compiled: %{theme: theme, design: design}}), do: looks(theme, design)
  defp held(_value), do: looks(nil, %{})

  @doc false
  # Each view state's look for a theme and a concrete design, its JSON as `attrs/2`
  # writes it: `%{hover: json, focused: json}`. What a drawing holds in its `looks`.
  @spec looks(Macaw.Layers.Theme.t() | nil, map()) :: %{hover: String.t(), focused: String.t()}
  def looks(theme, design) do
    styles = (is_map(design) && Map.get(design, :styles)) || %{}

    %{
      hover: JSON.encode!(look(theme, styles, "hover", %{})),
      focused: JSON.encode!(look(theme, styles, "focused", focus_base(theme)))
    }
  end

  defp look(%Macaw.Layers.Theme{} = theme, styles, name, base) do
    case Macaw.Frame.Style.resolve(Macaw.Frame.Style.lookup(styles, name, theme), theme, :literal) do
      {:ok, %{} = style} -> Map.merge(base, overlay(style))
      _none -> base
    end
  end

  defp look(_theme, _styles, _name, base), do: base

  defp focus_base(%Macaw.Layers.Theme{} = theme) do
    %{
      "fill" => "none",
      "stroke" => text_color(theme),
      "stroke-width" => "2",
      "stroke-dasharray" => "4 2"
    }
  end

  defp focus_base(_theme),
    do: %{
      "fill" => "none",
      "stroke" => "currentColor",
      "stroke-width" => "2",
      "stroke-dasharray" => "4 2"
    }

  defp overlay(style) do
    for {key, value} <- style,
        key in @overlay,
        written = written(value),
        written != nil,
        into: %{},
        do: {key |> Atom.to_string() |> String.replace("_", "-"), written}
  end

  defp written(%Color{} = color), do: Color.to_css(color)
  defp written(value) when is_binary(value), do: value
  defp written(value) when is_number(value), do: to_string(value)
  defp written(:none), do: "none"

  defp written(value) when value in [:butt, :round, :square, :miter, :bevel],
    do: Atom.to_string(value)

  defp written(list) when is_list(list), do: Enum.map_join(list, " ", &to_string/1)
  defp written(_other), do: nil

  defp text_color(theme) do
    case Macaw.Layers.Theme.resolve(theme, "text", :literal) do
      {:ok, %Color{} = color} -> Color.to_css(color)
      {:ok, written} when is_binary(written) -> written
      _none -> "currentColor"
    end
  end
end
