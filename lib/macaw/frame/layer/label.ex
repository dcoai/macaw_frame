defmodule Macaw.Frame.Layer.Label do
  @moduledoc """
  A layer's inline label (spec/04 §1.8): anchors, fit and contrast ink, copied from
  visualize's `Visualize.Chart.Mark.Label` and `Visualize.Chart.Label.Polar` (the polar
  rotation is `Macaw.Frame.Labels.rotation/4`'s).

  A layer's `label` labels each element from its own row: `text` (with `{:field, f}`
  holes), `anchor`, `style` (`label` by default, never the layer's), `dx`, `dy`, `dr`,
  `rotate` (degrees, `:tangent` or `:radial`) and `fit` (`:none`, `:truncate`, `:hide`).
  One text per element with an anchor point, drawn in the labels group.

  **Anchors** (§1.8.1), from the element's anchor point `(px, py)`:

  | Anchor | Position | `text-anchor` |
  |---|---|---|
  | `top` | `(px, py − 4)` | `middle` |
  | `bottom` | `(px, py + 4)`, `dy 0.71em` | `middle` |
  | `left`, `right` | `(px ∓ 4, py)`, `dy 0.32em` | `end`, `start` |
  | `start`, `middle`, `end` | `(px, py)`, `dy 0.32em` | as named |
  | `x0`, `x1` | the bounds' left or right edge midpoint, 4 outside | `end`, `start` |
  | `y1`, `y0` | the top or bottom edge midpoint, 4 outside (`y0` with `dy 0.71em`) | `middle` |
  | `outward`, `inward` | 4 + `dr` along the ray from the center, beyond the rim or inside it | by side |

  The edge anchors read an element's bounds (a rect's or a band's); without them they fall
  back to the side of the same name. A `text-anchor` in the label's style replaces the
  anchor's.

  **Fit** (§1.8.2): `:truncate` cuts the text to the characters that fit and `…`, nothing
  when not one fits; `:hide` draws nothing unless the whole text fits. The element's width
  is its `extent` (a rect's width, a circle's diameter, an arc's length at the label's
  radius; `:none` fits everything); a label on a rectangle also needs the rectangle as
  tall as its font under any fit but `:none`. The text's width is the Frame's measurer's
  (`Macaw.Draw.Text.width/3`, macaw_layers#59): by the estimate `:truncate` keeps
  `capacity/2` characters, by another measurer the longest prefix whose width with the `…`
  fits.

  **Ink** (§1.8.3): a label color of `{:contrast, :under}` is resolved per label against
  the color under it, composited over the theme's background, as the theme's ink of it,
  written as the role it is (`text` or `background`).
  """

  alias Macaw.Draw.IR.{Element, Transform}
  alias Macaw.Draw.Text, as: Measure
  alias Macaw.Layers.Text.Estimate
  alias Macaw.Frame.{Labels, Text}
  alias Macaw.Frame.Coordinates.Model
  alias Macaw.Layers.{Color, Theme}

  @inset 4
  @edges [:x0, :x1, :y0, :y1]
  @contrast [:contrast, {:contrast, :under}]

  @doc "The fields a label reads of each row: its text's holes and its style's bindings."
  @spec fields(map() | nil) :: [String.t()]
  def fields(nil), do: []

  def fields(label) when is_map(label) do
    holes =
      case Text.parse(Map.get(label, "text")) do
        {:ok, parts} -> for {:field, f} <- parts, do: to_string(f)
        _error -> []
      end

    bound = for {_key, {:field, f}} <- Map.get(label, "style") || %{}, do: f
    Enum.uniq(holes ++ bound)
  end

  @doc """
  A label's text for a row (§1.8): its parts with each `{:field, f}` hole read from the
  row, a `nil` reading as nothing.

      iex> Macaw.Frame.Layer.Label.text("load \#{field(v)}%", %{"v" => 42})
      "load 42%"
  """
  @spec text(term(), map()) :: String.t()
  def text(text, row) when is_map(row) do
    case Text.parse(text) do
      {:ok, parts} ->
        Enum.map_join(parts, "", fn
          part when is_binary(part) ->
            part

          {:field, f} ->
            row |> Map.get(to_string(f)) |> then(&if(&1 == nil, do: "", else: to_string(&1)))

          _other ->
            ""
        end)

      _error ->
        ""
    end
  end

  @doc """
  The label texts of a layer's children (§1.8), in their order: one for each child with
  an anchor, placed, fitted and inked; `rows` the children's rows by index.
  """
  @spec elements([map()], map(), map()) :: [Element.t()]
  def elements(_children, %{label: nil}, _rows), do: []
  def elements(_children, %{name: name}, _rows) when name in ["rule", "x_band"], do: []

  def elements(children, %{label: label} = ctx, rows) do
    for child <- children,
        point = point(Map.get(child, :anchor)),
        point != nil,
        row = Map.get(rows, Map.get(child, :row), %{}),
        content = text(Map.get(label, "text"), row),
        # An empty text draws no label (a catalog's labels turned off, spec/13 §4.4).
        content != "",
        element = element(ctx, child, point, content),
        element != nil do
      case Map.get(child, :series) do
        nil -> element
        value -> Element.put_attr(element, "data-series", to_string(value))
      end
    end
  end

  defp point({x, y}) when is_number(x) and is_number(y), do: {x, y}
  defp point({x, y, _radii}) when is_number(x) and is_number(y), do: {x, y}
  defp point(_none), do: nil

  @doc """
  One label text at an anchor point (§1.8): `nil` when its fit draws nothing. `child`
  gives the element's `bounds`, `extent`, `radii` and the color `under` it.
  """
  @spec element(map(), map(), {number(), number()}, String.t()) :: Element.t() | nil
  def element(ctx, child, {px, py}, content) do
    label = ctx.label
    style = Map.get(label, "style") || %{}
    node = Map.get(label, "node") || %{}
    anchor = anchor(ctx, label)
    bounds = Map.get(child, :bounds)
    dx = number(Map.get(label, "dx"))
    dy = number(Map.get(label, "dy"))
    center = center(ctx)

    {x, y, baseline, text_anchor} =
      case anchor do
        polar when polar in [:outward, :inward] ->
          ray(polar, {px, py}, center, radii(child), @inset + number(Map.get(label, "dr")))

        _other ->
          place(anchor, px, py, bounds)
      end

    {x, y} = {x + dx, y + dy}

    {rotation, text_anchor} =
      Labels.rotation(Map.get(label, "rotate"), {x, y}, center, text_anchor)

    font_size = font_size(style, ctx.theme)
    fit = Map.get(label, "fit") || :none

    content =
      content
      |> fitted(fit, extent(ctx, child, {x, y}, center), font_size, measure(ctx, style))
      |> held(fit, bounds, anchor, font_size)

    case content do
      nil ->
        nil

      content ->
        attrs = if baseline, do: %{x: x, y: y, dy: baseline}, else: %{x: x, y: y}

        own =
          Map.drop(style, [
            :curve,
            :marker,
            :placement,
            :text,
            :transition,
            :animation,
            :enter,
            :exit
          ])

        style =
          %{class: "mw-layer-label", text_anchor: text_anchor}
          |> Map.merge(own)
          |> Map.put(:class, "mw-layer-label")
          |> inked(node, child, ctx)

        text = Element.new(:text, attrs: attrs, style: style, content: content) |> cued(node)

        text =
          if is_number(rotation) and rotation != 0,
            do: %{text | transform: Transform.rotate(Transform.new(), rotation, x, y)},
            else: text

        Labels.position(text, node, outward(anchor), box(bounds, ctx))
    end
  end

  defp anchor(ctx, label) do
    case Map.get(label, "anchor") do
      nil -> if ctx.name == "needle", do: :outward, else: :top
      anchor when is_atom(anchor) -> anchor
      anchor when is_binary(anchor) -> known(anchor)
    end
  end

  @anchors ~w(top bottom left right start middle end x0 x1 y0 y1 outward inward)a
  defp known(spelled), do: Enum.find(@anchors, :top, &(Atom.to_string(&1) == spelled))

  defp number(n) when is_number(n), do: n
  defp number(_other), do: 0

  defp radii(%{radii: {_, _} = radii}), do: radii
  defp radii(%{anchor: {_x, _y, {_, _} = radii}}), do: radii
  defp radii(_child), do: nil

  # The model's center: the origin of a polar plot and of a centered kind, else the plot's
  # middle.
  defp center(%{model: %Model{name: :polar}}), do: {0, 0}
  defp center(%{name: name}) when name in ["arc", "rose", "needle"], do: {0, 0}
  defp center(%{model: %Model{plot: plot}}), do: {plot.width / 2, plot.height / 2}

  defp box({_x, _y, w, h}, _ctx), do: {w, h}
  defp box(_bounds, %{model: %Model{plot: plot}}), do: {plot.width, plot.height}

  defp place(:x0, _px, _py, {x, y, _w, h}), do: place(:left, x, y + h / 2, nil)
  defp place(:x1, _px, _py, {x, y, w, h}), do: place(:right, x + w, y + h / 2, nil)
  defp place(:y1, _px, _py, {x, y, w, _h}), do: place(:top, x + w / 2, y, nil)
  defp place(:y0, _px, _py, {x, y, w, h}), do: place(:bottom, x + w / 2, y + h, nil)
  defp place(:x0, px, py, nil), do: place(:left, px, py, nil)
  defp place(:x1, px, py, nil), do: place(:right, px, py, nil)
  defp place(:y1, px, py, nil), do: place(:top, px, py, nil)
  defp place(:y0, px, py, nil), do: place(:bottom, px, py, nil)
  defp place(:top, px, py, _bounds), do: {px, py - @inset, nil, :middle}
  defp place(:bottom, px, py, _bounds), do: {px, py + @inset, "0.71em", :middle}
  defp place(:left, px, py, _bounds), do: {px - @inset, py, "0.32em", :end}
  defp place(:right, px, py, _bounds), do: {px + @inset, py, "0.32em", :start}

  defp place(named, px, py, _bounds) when named in [:start, :middle, :end],
    do: {px, py, "0.32em", named}

  defp place(_other, px, py, bounds), do: place(:top, px, py, bounds)

  # Along the ray from the center through the point: beyond the rim (or the point) by
  # `reach`, or inside it; anchored by the side the point is on.
  defp ray(direction, {px, py}, {cx, cy}, radii, reach) do
    dx = px - cx
    dy = py - cy
    r = :math.sqrt(dx * dx + dy * dy)
    {ux, uy} = if r < 1.0e-9, do: {0.0, -1.0}, else: {dx / r, dy / r}

    rim =
      case radii do
        {_inner, outer} when is_number(outer) -> outer
        _none -> r
      end

    at = if direction == :outward, do: rim + reach, else: max(rim - reach, 0)

    text_anchor =
      cond do
        abs(ux) < 1.0e-6 -> :middle
        ux > 0 -> if direction == :outward, do: :start, else: :end
        true -> if direction == :outward, do: :end, else: :start
      end

    {cx + ux * at, cy + uy * at, "0.32em", text_anchor}
  end

  defp outward(:top), do: {0, -1}
  defp outward(:bottom), do: {0, 1}
  defp outward(:left), do: {-1, 0}
  defp outward(:right), do: {1, 0}
  defp outward(:start), do: {1, 0}
  defp outward(:end), do: {-1, 0}
  defp outward(:x0), do: {-1, 0}
  defp outward(:x1), do: {1, 0}
  defp outward(:y1), do: {0, -1}
  defp outward(:y0), do: {0, 1}
  defp outward(_middle), do: nil

  # -- fit (§1.8.2) -----------------------------------------------------------------------

  defp extent(ctx, child, point, center) do
    cond do
      Map.has_key?(child, :extent) ->
        span(Map.get(child, :extent), point, center)

      match?({_, _, _, _}, Map.get(child, :bounds)) ->
        elem(child.bounds, 2)

      function_exported?(ctx.kind, :extent, 2) ->
        span(ctx.kind.extent(child, point), point, center)

      true ->
        :none
    end
  end

  # An arc's extent is its angular span, a length at the label's radius.
  defp span({:span, radians}, {x, y}, {cx, cy}) when is_number(radians),
    do: radians * :math.sqrt((x - cx) * (x - cx) + (y - cy) * (y - cy))

  defp span(width, _point, _center), do: width

  defp fitted(content, :none, _width, _font_size, _measure), do: content
  defp fitted(content, _fit, :none, _font_size, _measure), do: content
  defp fitted(content, _fit, nil, _font_size, _measure), do: content

  defp fitted(content, fit, width, font_size, measure) when is_number(width) do
    cond do
      Measure.width(content, font_size, measure) <= width -> content
      fit == :hide -> nil
      true -> truncated(content, width, font_size, measure)
    end
  end

  defp fitted(content, _fit, _width, _font_size, _measure), do: content

  # The text cut to what fits with its `…`, nothing when not one character does. By the
  # estimate that is its inverse, `capacity/2`; by another measurer, the longest prefix
  # whose width with the `…` it measures within the width.
  defp truncated(content, width, font_size, measure) do
    if Keyword.get(measure, :metrics) in [nil, Estimate] do
      room = Measure.capacity(width, font_size)
      if room <= 1, do: nil, else: String.slice(content, 0, room - 1) <> "…"
    else
      graphemes = content |> String.graphemes() |> List.to_tuple()
      fits? = fn k -> Measure.width(prefix(graphemes, k) <> "…", font_size, measure) <= width end

      case longest(1, tuple_size(graphemes) - 1, fits?, 0) do
        0 -> nil
        k -> prefix(graphemes, k) <> "…"
      end
    end
  end

  defp prefix(graphemes, k), do: graphemes |> Tuple.to_list() |> Enum.take(k) |> Enum.join()

  # The largest k in `lo..hi` that fits, `best` when none does: a bisection, a prefix
  # measuring no narrower than a shorter one.
  defp longest(lo, hi, _fits?, best) when lo > hi, do: best

  defp longest(lo, hi, fits?, best) do
    mid = div(lo + hi, 2)
    if fits?.(mid), do: longest(mid + 1, hi, fits?, mid), else: longest(lo, mid - 1, fits?, best)
  end

  # The Frame's measurer (the model's, macaw_layers#59) and the label's font: its style's
  # family, else the theme's.
  defp measure(ctx, style) do
    measure = Macaw.Frame.Text.measure(Map.get(ctx, :model), Map.get(ctx, :theme))

    case Map.get(style, :font_family) do
      family when is_binary(family) -> Keyword.put(measure, :font, family)
      _theme_s -> measure
    end
  end

  defp held(nil, _fit, _bounds, _anchor, _font_size), do: nil
  defp held(content, :none, _bounds, _anchor, _font_size), do: content
  defp held(content, _fit, nil, _anchor, _font_size), do: content
  defp held(content, _fit, _bounds, anchor, _font_size) when anchor in @edges, do: content
  defp held(_content, _fit, {_x, _y, _w, h}, _anchor, font_size) when h < font_size, do: nil
  defp held(content, _fit, _bounds, _anchor, _font_size), do: content

  defp font_size(style, theme) do
    case Map.get(style, :font_size) do
      n when is_number(n) -> n
      _other -> theme.label_size
    end
  end

  # -- ink (§1.8.3) -------------------------------------------------------------------------

  defp inked(style, node, child, ctx) do
    Enum.reduce([:fill, :stroke], style, fn key, acc ->
      if contrast?(Map.get(node, key)),
        do: Map.put(acc, key, ink(ctx, under(child, ctx))),
        else: acc
    end)
  end

  # A contrast ink neither of the theme's text nor its background reaches 4.5:1 with is
  # black or white, written as a literal that carries its cue: `label`, macaw_component's
  # word for a color whose meaning its text carries (its kit's `:colors` check).
  defp cued(%Element{style: style} = text, node) do
    literal? =
      Enum.any?([:fill, :stroke], fn key ->
        contrast?(Map.get(node, key)) and is_binary(Map.get(style, key)) and
          not String.starts_with?(Map.get(style, key), "var(")
      end)

    if literal?, do: Element.put_attr(text, "data-mw-cue", "label"), else: text
  end

  defp contrast?(%{type: :solid, color: color}), do: color in @contrast
  defp contrast?(value), do: value in @contrast

  @doc """
  The ink a contrast label takes over `under` (§1.8.3): the theme's ink of that literal
  color, written as the theme role it is (`text` or `background`) in the layer's mode;
  `nil` under is the background's ink.
  """
  @spec ink(map(), Color.t() | nil) :: term()
  def ink(%{theme: theme, mode: mode}, under) do
    {:ok, ink} = Theme.ink(theme, under)

    role =
      cond do
        same?(ink, theme.text) -> :text
        same?(ink, theme.background) -> :background
        true -> nil
      end

    case role && Theme.resolve(theme, role, mode) do
      {:ok, color} -> color
      _neither -> Color.to_hex(ink)
    end
  end

  defp same?(%Color{} = a, %Color{} = b), do: Color.to_hex(a) == Color.to_hex(b)
  defp same?(_a, _b), do: false

  @doc """
  The color under a label (§1.8.3): the element's own fill once its bindings are read,
  else the layer's paint when the kind is filled, a translucent fill composited over the
  background, a gradient by its first stop; `nil` with nothing under it (a stroked
  element, a text).
  """
  @spec under(map(), map()) :: Color.t() | nil
  def under(%{under: %Color{} = under}, _ctx), do: under

  def under(%{element: %Element{style: style}}, %{paint: paint, static: static, theme: theme}) do
    group =
      case paint do
        {:fill, color} -> color
        _stroked -> Map.get(static, :fill)
      end

    case style |> Map.get(:fill, group) |> literal(theme) do
      nil ->
        nil

      color ->
        alpha =
          opacity(Map.get(style, :fill_opacity, Map.get(static, :fill_opacity))) *
            opacity(Map.get(style, :opacity, Map.get(static, :opacity))) * color.opacity

        over(color, alpha, literal(theme.background, theme))
    end
  end

  def under(_child, _ctx), do: nil

  defp literal("var(" <> rest, theme) do
    case String.split(rest, ",", parts: 2) do
      [_name, fallback] ->
        fallback |> String.trim() |> String.replace_suffix(")", "") |> literal(theme)

      _no_fallback ->
        nil
    end
  end

  defp literal(string, _theme) when is_binary(string), do: Color.parse(string)
  defp literal(%Color{} = color, _theme), do: color

  defp literal({:paint, %{stops: [%{color: first} | _]}}, theme), do: literal(first, theme)

  defp literal({:paint, %{type: :hatch, background: background}}, theme),
    do: literal(background, theme)

  defp literal({:color, _name} = color, theme) do
    case Color.resolve(color, theme, :literal) do
      {:ok, %Color{} = literal} -> literal
      _other -> nil
    end
  end

  defp literal(_none, _theme), do: nil

  defp opacity(n) when is_number(n), do: min(max(n, 0), 1)
  defp opacity(_absent), do: 1

  defp over(color, alpha, background) when alpha >= 1 or background == nil,
    do: %{color | opacity: 1.0}

  defp over(color, alpha, background),
    do: %{Color.interpolate_rgb(background, color, alpha) | opacity: 1.0}
end
