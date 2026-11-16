defmodule Macaw.Frame.Style.Parts do
  @moduledoc """
  A style's compound parts (spec/02 §3.1, §3.5): their shorthands normalized on read and
  the merge rule one style is laid over another by.

  **Shorthands.** `normalize/1` holds a style in the full shape so a tool reads one: a
  `fill` or a `stroke` written as a color is `%{type: :solid, color: c}`, `:none` is
  `%{type: :none}`, `{:paint, name}` is `%{type: :paint, name: name}`; a part map with a
  single `color` and no `type` is `:solid`; a gradient's `color: [a, b, …]` is its stops,
  evenly spaced, `stops` winning where both are given; `curve: :step` is
  `%{type: :step}` and `effect: :shadow` is `%{type: :shadow}`. A value that is neither a
  part nor a shorthand stays where it stands, for the validator to name there.

  **The merge rule** (`merge/2`): every top-level key of the later wins, except a part,
  which merges key by key; when the two name different `type`s of one part, the later
  replaces the earlier and keeps of it only what no type decides (a paint's `opacity`, a
  stroke's `width`, `dash`, `join`, `cap` and `placement`). `under/3` is the same rule for
  the fragment cascade, which merges the rest key by key itself.

      iex> Macaw.Frame.Style.Parts.normalize(%{fill: {:color, "bad"}, curve: :step})
      %{fill: %{type: :solid, color: {:color, "bad"}}, curve: %{type: :step}}

      iex> Macaw.Frame.Style.Parts.merge(%{stroke: %{type: :solid, color: {:color, "red"}}},
      ...>   %{stroke: %{width: 2}})
      %{stroke: %{type: :solid, color: {:color, "red"}, width: 2}}

  Projection, resolution and binding are `Macaw.Frame.Style`'s (spec/02 §3.4, #34).
  """

  alias Macaw.Layers.Var

  @parts [:fill, :stroke, :font, :text, :effect, :marker, :curve] ++
           [:transition, :animation, :enter, :exit]
  @paints [:fill, :stroke]
  @gradients [:linear, :radial]
  @kept %{
    fill: [:opacity],
    paint: [:opacity],
    stroke: [:opacity, :width, :dash, :join, :cap, :placement]
  }

  @doc "The keys of a style that are parts, merged key by key (§3.1)."
  @spec parts() :: [atom(), ...]
  def parts, do: @parts

  @doc """
  A style node with its shorthands as parts (§3.1); any other term as it is.

      iex> Macaw.Frame.Style.Parts.normalize(%{fill: %{color: [{:color, "a"}, {:color, "b"}]}})
      %{fill: %{stops: [%{at: 0, color: {:color, "a"}}, %{at: 1, color: {:color, "b"}}]}}
  """
  @spec normalize(term()) :: term()
  def normalize(node) when is_map(node) and not is_struct(node),
    do: Map.new(node, fn {key, value} -> {key, part(key, value)} end)

  def normalize(node), do: node

  @doc """
  One part's value in the full shape, `key` the part's name; any other key's value as it
  is.
  """
  @spec part(term(), term()) :: term()
  def part(key, value) when key in @paints, do: paint(value)
  def part(key, value) when key in [:curve, :effect], do: typed(value)
  def part(_key, value), do: value

  @doc """
  A paint in the full shape: a color shorthand expanded, a map's type inferred where its
  one color says it, a `color` list written as evenly spaced stops. A variable, a field
  binding and a generator call stand where they are, since their value is a paint only
  once resolved.
  """
  @spec paint(term()) :: term()
  def paint(:none), do: %{type: :none}
  def paint({:paint, name}) when is_binary(name) or is_atom(name), do: %{type: :paint, name: name}
  def paint(%Var{} = var), do: var
  def paint(map) when is_map(map) and not is_struct(map), do: map |> stops() |> solid()
  def paint(value), do: if(color?(value), do: %{type: :solid, color: value}, else: value)

  # A color written in a paint's place: a typed color or a transform, a literal, a field
  # binding or a generator call (§3.2).
  defp color?(%Macaw.Layers.Color{}), do: true
  defp color?(name) when is_binary(name), do: name != ""
  defp color?(name) when is_atom(name), do: name not in [nil, true, false]
  defp color?({:field, _f}), do: true
  defp color?({:generate, _name, _args}), do: true

  defp color?(value),
    do: Macaw.Layers.Color.Typed.value?(value) or Macaw.Layers.Color.Typed.tagged?(value)

  defp typed(word) when is_atom(word) and word not in [nil, true, false], do: %{type: word}
  defp typed(value), do: value

  defp stops(%{color: colors} = map)
       when is_list(colors) and
              (not is_map_key(map, :type) or :erlang.map_get(:type, map) in @gradients) do
    map = Map.delete(map, :color)
    if Map.has_key?(map, :stops), do: map, else: Map.put(map, :stops, spaced(colors))
  end

  defp stops(map), do: map

  defp spaced([]), do: []
  defp spaced([color]), do: [%{at: 0, color: color}]

  defp spaced(colors) do
    last = length(colors) - 1

    colors
    |> Enum.with_index()
    |> Enum.map(fn {color, i} -> %{at: tidy(i / last), color: color} end)
  end

  defp tidy(at) when at == trunc(at), do: trunc(at)
  defp tidy(at), do: Float.round(at, 4)

  defp solid(%{type: _} = map), do: map
  defp solid(%{color: color} = map) when not is_list(color), do: Map.put(map, :type, :solid)
  defp solid(map), do: map

  @doc """
  `over` laid on `under` by the merge rule (§3.5), both normalized first. A term that is
  no style map is replaced by the later one whole.

      iex> Macaw.Frame.Style.Parts.merge(%{fill: %{type: :linear, stops: [], opacity: 0.5}},
      ...>   %{fill: %{type: :solid, color: {:color, "a"}}})
      %{fill: %{type: :solid, color: {:color, "a"}, opacity: 0.5}}
  """
  @spec merge(term(), term()) :: term()
  def merge(under, over)
      when is_map(under) and not is_struct(under) and is_map(over) and not is_struct(over) do
    Map.merge(normalize(under), normalize(over), fn
      key, a, b when key in @parts -> merge_part(key, a, b)
      _key, _a, b -> b
    end)
  end

  def merge(_under, over), do: over

  @doc """
  Two values of one part laid by the merge rule: key by key, or the later part whole but
  for what no type decides when the two name different types.
  """
  @spec merge_part(atom(), term(), term()) :: term()
  def merge_part(key, %{type: t1} = a, %{type: t2} = b)
      when not is_struct(a) and not is_struct(b) and t1 != t2,
      do: a |> Map.take(Map.get(@kept, key, [])) |> Map.merge(b)

  def merge_part(_key, a, b)
      when is_map(a) and not is_struct(a) and is_map(b) and not is_struct(b),
      do: Map.merge(a, b)

  def merge_part(_key, _a, b), do: b

  @doc """
  What of a lower part of node kind `kind` a higher one keeps under it (§3.5): all of it,
  unless the two name different types, when only what no type decides. The fragment
  cascade's `under/3` hook (spec/02 §8.4).
  """
  @spec under(term(), term(), term()) :: term()
  def under(kind, %{type: t1} = lower, %{type: t2} = higher)
      when kind in [:paint, :stroke, :effect, :curve] and not is_struct(lower) and
             not is_struct(higher) and t1 != t2,
      do: Map.take(lower, Map.get(@kept, kind, []))

  def under(_kind, lower, _higher), do: lower

  # -- projection (§3.4) ----------------------------------------------------------------------

  @weights %{light: 300, normal: 400, medium: 500, bold: 700}

  @doc """
  A style node's parts projected onto the flat element keys the drawing layer reads
  (§3.4): `fill`, `fill_opacity`, `stroke`, `stroke_width`, `stroke_dasharray`,
  `stroke_linejoin`, `stroke_linecap`, `stroke_opacity`, `font_family`, `font_size`,
  `font_weight`, `font_style`, `line_height`, `text_anchor`, `opacity`, `blend`, `effect`
  with `effect_radius`, `effect_offset` and `effect_color`, `vector_effect` and `class`.
  `curve`, `marker`, a stroke's `placement`, the text layout and the motion parts reach
  the generator and the placement, never an element, and stay under their own keys. A
  gradient or a hatch written in place is the fill or stroke `{:paint, node}`.

      iex> Macaw.Frame.Style.Parts.project(%{fill: %{type: :solid, color: {:color, "bad"}, opacity: 0.5},
      ...>   font: %{weight: :bold}, curve: %{type: :step}})
      %{fill: {:color, "bad"}, fill_opacity: 0.5, font_weight: 700, curve: %{type: :step}}
  """
  @spec project(term()) :: map()
  def project(node) when is_map(node) and not is_struct(node) do
    node |> normalize() |> Enum.reduce(%{}, fn {key, value}, acc -> project(acc, key, value) end)
  end

  def project(_node), do: %{}

  defp project(acc, key, %{} = paint) when key in @paints and not is_struct(paint) do
    acc
    |> paint(key, paint)
    |> put(:"#{key}_opacity", Map.get(paint, :opacity))
    |> stroke_line(key, paint)
  end

  defp project(acc, :font, %{} = font) when not is_struct(font) do
    acc
    |> put(:font_family, Map.get(font, :family))
    |> put(:font_size, Map.get(font, :size))
    |> put(:font_weight, Map.get(@weights, Map.get(font, :weight), Map.get(font, :weight)))
    |> put(:font_style, Map.get(font, :style))
    |> put(:line_height, Map.get(font, :line_height))
  end

  defp project(acc, :text, %{} = text) when not is_struct(text) do
    acc
    |> put(:text_anchor, Map.get(text, :anchor))
    |> put(:text, Map.delete(text, :anchor), map_size(Map.delete(text, :anchor)) > 0)
  end

  defp project(acc, :effect, %{} = effect) when not is_struct(effect) do
    acc
    |> put(:effect, Map.get(effect, :type))
    |> put(:effect_radius, Map.get(effect, :radius))
    |> put(:effect_offset, Map.get(effect, :offset))
    |> put(:effect_color, Map.get(effect, :color))
  end

  defp project(acc, key, value), do: Map.put(acc, key, value)

  defp paint(acc, key, %{type: :solid} = paint), do: put(acc, key, Map.get(paint, :color))
  defp paint(acc, key, %{type: :none}), do: Map.put(acc, key, :none)
  defp paint(acc, key, %{type: :paint, name: name}), do: Map.put(acc, key, {:paint, name})

  defp paint(acc, key, %{type: type} = paint) when type in [:linear, :radial, :hatch],
    do: Map.put(acc, key, {:paint, Map.drop(paint, [:opacity | stroke_keys()])})

  # A partial paint with no type keeps what it says: its color, else nothing.
  defp paint(acc, key, paint), do: put(acc, key, Map.get(paint, :color))

  defp stroke_line(acc, :stroke, stroke) do
    acc
    |> put(:stroke_width, Map.get(stroke, :width))
    |> put(:stroke_dasharray, Map.get(stroke, :dash))
    |> put(:stroke_linejoin, Map.get(stroke, :join))
    |> put(:stroke_linecap, Map.get(stroke, :cap))
    |> put(:placement, Map.get(stroke, :placement))
    |> put(:vector_effect, if(Map.get(stroke, :non_scaling) == true, do: "non-scaling-stroke"))
  end

  defp stroke_line(acc, :fill, _paint), do: acc

  defp stroke_keys, do: [:width, :dash, :join, :cap, :placement, :non_scaling]

  defp put(acc, _key, nil), do: acc
  defp put(acc, key, value), do: Map.put(acc, key, value)
  defp put(acc, key, value, true), do: Map.put(acc, key, value)
  defp put(acc, _key, _value, false), do: acc

  @doc """
  A projected style without the parts a layer kind does not draw (§3.8; 04-layer-kinds
  §1.7.3): `parts` the kind's `parts/0`, any of `:fill`, `:stroke`, `:marker`, `:font`,
  `:text`. A part a style sets that the kind does not draw is ignored, never a fault.

      iex> Macaw.Frame.Style.Parts.drawn(%{fill: {:color, "a"}, fill_opacity: 1, stroke: {:color, "b"}}, [:stroke])
      %{stroke: {:color, "b"}}
  """
  @spec drawn(term(), term()) :: map()
  def drawn(style, parts) when is_map(style) and is_list(parts) do
    Map.reject(style, fn {key, _value} -> part_of(key) not in [nil | parts] end)
  end

  def drawn(style, _parts) when is_map(style), do: style
  def drawn(_style, _parts), do: %{}

  defp part_of(key) when key in [:fill, :fill_opacity], do: :fill

  defp part_of(key)
       when key in [:stroke, :stroke_width, :stroke_dasharray, :stroke_linejoin, :stroke_linecap] or
              key in [:stroke_opacity, :placement, :vector_effect],
       do: :stroke

  defp part_of(:marker), do: :marker

  defp part_of(key)
       when key in [:font_family, :font_size, :font_weight, :font_style, :line_height],
       do: :font

  defp part_of(key) when key in [:text_anchor, :text], do: :text
  defp part_of(_key), do: nil
end
