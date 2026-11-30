defmodule Macaw.Frame.Layer.Draw do
  @moduledoc """
  The drawing rules every layer kind shares (spec/04 §1.7), copied from visualize's
  `Visualize.Chart.Mark` (the group), `Visualize.Chart.Mark.Series`, `.Strokes`,
  `.Styled` and `.Identity`.

  A kind's `draw/3` builds its **children**, one per element it draws, each a map:

    * `element` - the generator's own `Macaw.Draw.IR.Element`, so a layer is byte for
      byte the direct call with the same numbers;
    * `row` - the row's index in the layer's rows, or `nil` for an element no row draws;
    * `series` - the series value the element draws, or `nil`;
    * `anchor` - its inline label's anchor point `{x, y}` (§1.8.1), `nil` for none;
    * `bounds` - `{x, y, w, h}` of a rectangular element, for the edge anchors and the
      fit; `extent` the width a label fits into, `:none` for any; `radii` an arc's radii;
    * `tail` - `true` for the provisional part of a cut path (§1.12).

  and hands them to `group/4`, which applies every shared rule in one pass:

  1. **Series** (§1.7.2): each element of a series carries `data-series` (`to_string/1`
     of the value) and is painted the series' color: the frame's `color` scale's value
     for it when the frame declares the scale (a value outside its domain takes the
     scale's `unknown`), else the theme's series role for the series' position among the
     layer's series values; anything more specific wins. A `nil` series names none.
  2. **Paint and parts** (§1.7.3): the group carries the resolved style's keys of the
     parts the kind declares, and its paint key: the style's, else the theme's series role
     for the layer's position among the document's layers; a stroked kind takes `fill:
     none`. A `{:field, f}` binding is read per element from its row; one reading `nil`
     is `none`. Every color is a theme role or a value bound from data, which carries its
     cue (`data-mw-cue`).
  3. **Keys and identity** (§1.7.5): every element drawn from a row carries `data-row`;
     the group carries `data-frame` and `data-layer`; a moving layer's elements carry
     `data-mw-id`, `<frame>.<layer>.<identity>`.
  4. **Tooltip** (§1.9): the datum attributes of each element's row, and the group's.
  5. **Stroke placement** (§1.7.4): `inside`, `outside` and `double`, drawn by the kind.
  6. **The polar bend**: a kind that `bend?/0` is bent by the model.
  7. **The group** (§1.7.1): one group `class="mw-layer mw-layer-<kind>"`, or the
     wrapper of an elements group and a labels group when the layer has a label
     (`Macaw.Frame.Layer.Label`); a centered kind outside a polar frame translates its
     group to the plot's center.

  Pixels are columns (§1.12): a kind zips the columns of `Macaw.Frame.Layer.Read` into
  its children in one pass, and only an edge that names a row reads it, by index.
  """

  alias Macaw.Data.Table
  alias Macaw.Draw.IR.{Element, Transform}
  alias Macaw.Draw.Scale
  alias Macaw.Frame.{Columns, Hit}
  alias Macaw.Frame.Coordinates.Model
  alias Macaw.Frame.Coordinates.Polar.Bend
  alias Macaw.Frame.Layer.{Label, Read, Tooltip}
  alias Macaw.Frame.Style
  alias Macaw.Base.Names
  alias Macaw.Layers.{Color, Theme}

  @element_keys [
    :fill,
    :fill_opacity,
    :stroke,
    :stroke_width,
    :stroke_dasharray,
    :stroke_linejoin,
    :stroke_linecap,
    :stroke_opacity,
    :font_family,
    :font_size,
    :font_weight,
    :font_style,
    :text_anchor,
    :opacity,
    :blend,
    :effect,
    :effect_radius,
    :effect_offset,
    :effect_color,
    :vector_effect,
    :class
  ]
  @motion [:transition, :animation, :enter, :exit]
  @shapes [:path, :rect, :circle, :ellipse, :polygon]
  @centered ["arc", "rose", "needle"]

  @typedoc "One element a kind draws, with what the shared rules read of it."
  @type child :: %{
          required(:element) => Element.t(),
          optional(:row) => non_neg_integer() | nil,
          optional(:series) => term(),
          optional(:anchor) => tuple() | nil,
          optional(:bounds) => {number(), number(), number(), number()} | nil,
          optional(:extent) => number() | :none | nil,
          optional(:radii) => {number(), number()} | nil,
          optional(:tail) => boolean()
        }

  @doc """
  The drawing context of a checked layer over its table in its model: the theme and mode,
  the static style (its kind's parts), its bindings, its paint `{key, color}`, its series
  values by position, the color scale and the label. A kind reads it to build its
  children; `group/4` reads it to apply the shared rules.
  """
  @spec context(map(), Table.t(), Model.t()) :: map()
  def context(%{"kind" => kind} = layer, %Table{} = table, %Model{} = model) do
    ctx = Map.get(layer, "context", %{})
    theme = Map.get(ctx, :theme) || Theme.default()
    mode = Map.get(ctx, :mode, :css)
    style = layer |> Map.get("style", %{}) |> Style.drawn(kind.parts())
    {bound, static} = Enum.split_with(style, fn {_key, value} -> match?({:field, _}, value) end)
    static = Map.new(static)
    paint_key = kind.paint()

    series =
      case layer |> Map.get("channels", %{}) |> Map.get("series") do
        {:field, field} ->
          table
          |> Read.field(field)
          |> Enum.reject(&is_nil/1)
          |> Enum.uniq()
          |> Enum.with_index(1)
          |> Map.new()

        _none ->
          nil
      end

    %{
      layer: layer,
      kind: kind,
      name: Map.get(layer, "name"),
      model: model,
      table: table,
      theme: theme,
      mode: mode,
      static: static,
      bound: Map.new(bound),
      paint: {paint_key, paint(static, paint_key, theme, mode, Map.get(ctx, :position, 1))},
      series: series,
      default_paint?: default_paint?(series, static, paint_key, theme, mode),
      color: color_scale(layer, model),
      schema: Map.get(ctx, :schema),
      label: Map.get(layer, "label"),
      tooltip: Map.get(layer, "tooltip"),
      position: Map.get(ctx, :position, 1),
      identity: identity_fields(Map.get(ctx, :schema)),
      # What each element's row writes, settled once per layer (spec/12 §5.1): the
      # tooltip's datum attributes and the moving identity's prefix.
      datum: Tooltip.writer(Map.get(layer, "tooltip"), Map.get(ctx, :schema)),
      id_prefix: "#{frame_name(Map.get(layer, "frame"))}.#{Map.get(layer, "index", 0)}."
    }
  end

  defp paint(_static, nil, _theme, _mode, _position), do: nil

  defp paint(static, key, theme, mode, position) do
    case Map.get(static, key) do
      nil -> series_role(theme, position, mode)
      color -> color
    end
  end

  defp series_role(theme, i, mode) do
    case Theme.resolve(theme, {:series, i}, mode) do
      {:ok, color} -> color
      {:error, _faults} -> :none
    end
  end

  # The layer's color scale: `color`, renamed by its `scales` node.
  defp color_scale(layer, %Model{scales: scales}) do
    name = layer |> Map.get("scales", %{}) |> Map.get("color", "color")
    Map.get(scales, name)
  end

  @doc """
  The layer's group of children (§1.7): every shared rule applied, in one pass over the
  children, the labels of `Macaw.Frame.Layer.Label` beside them when the layer has a
  label. `{:ok, group}`. Options: `labels:` text elements the kind lifts into the labels
  group itself (a rule's and an x band's generator labels), `paint: false` for a kind
  whose paint sits on its elements (a rule's line), `center: true` for a centered kind.
  """
  @spec group(map(), [child()], keyword()) :: {:ok, Element.t()}
  def group(ctx, children, opts \\ []) when is_map(ctx) and is_list(children) do
    rows = rows(ctx, children)
    moves? = moves?(ctx)

    {bound, _} =
      Enum.map_reduce(children, 0, fn child, ordinal ->
        row = Map.get(child, :row)
        datum = if row != nil, do: Map.get(rows, row, %{}), else: %{}

        element =
          child.element
          |> Element.set_style(element_style(ctx, child, datum))
          |> cued(ctx)
          |> stamp(Map.get(child, :series))
          |> keyed(row)
          |> Tooltip.write(datum, ctx.datum)
          |> identified(moves?, ctx, datum, ordinal, child)

        {%{child | element: element}, ordinal + 1}
      end)

    bent = bend(bound, ctx)
    elements = Enum.flat_map(bent, &strokes(&1.element, ctx))
    labels = Label.elements(bent, ctx, rows) ++ Keyword.get(opts, :labels, [])

    group =
      if ctx.label == nil and Keyword.get(opts, :labels, []) == [] do
        Element.group(elements, style: group_style(ctx, opts), attrs: Tooltip.group(ctx.tooltip))
      else
        Element.group(
          [
            Element.group(elements,
              style: %{group_style(ctx, opts) | class: "mw-layer-elements"}
            ),
            Element.group(labels, style: %{class: "mw-layer-labels"})
          ],
          style: %{class: class(ctx)},
          attrs: Tooltip.group(ctx.tooltip)
        )
      end

    frame = ctx.layer |> Map.get("frame") |> frame_name()
    index = Map.get(ctx.layer, "index", 0)
    group = Hit.key_layer(group, frame, index)
    {:ok, center(group, ctx, Keyword.get(opts, :center, ctx.name in @centered))}
  end

  defp frame_name(name) when is_binary(name), do: name
  defp frame_name(name) when is_atom(name) and name != nil, do: Atom.to_string(name)
  defp frame_name(_none), do: "main"

  # -- styles --------------------------------------------------------------------------------

  @doc "The group's class: `mw-layer mw-layer-<kind>`, then the style's own class."
  @spec class(map()) :: String.t()
  def class(%{name: name, static: static}) do
    case Map.get(static, :class) do
      nil -> "mw-layer mw-layer-#{name}"
      class -> "mw-layer mw-layer-#{name} #{class}"
    end
  end

  defp group_style(%{static: static, paint: {key, color}} = ctx, opts) do
    # The style's motion in the scene's form (spec/10 §5): the renderer writes its classes,
    # whose rules are the Frame's generated stylesheet.
    style =
      static
      |> Map.take(@element_keys)
      |> Map.merge(Macaw.Frame.Style.Motion.drawn(static))
      |> Map.put(:class, class(ctx))

    style =
      if key != nil and Keyword.get(opts, :paint, true) and not match?({:field, _}, color),
        do: Map.put(style, key, color),
        else: style

    if key == :stroke and not Map.has_key?(style, :fill),
      do: Map.put(style, :fill, :none),
      else: style
  end

  # An element's own style: its series' paint unless something more specific paints it,
  # then the bindings read from its row (a `nil` color reading is no paint).
  defp element_style(ctx, child, datum) do
    series_paint = series_paint(ctx, child)

    bound =
      if map_size(ctx.bound) == 0,
        do: %{},
        else:
          ctx.bound
          |> Style.bind(datum, %{"color" => ctx.color}, ctx.mode)
          |> cues(ctx, datum)
          |> Map.new(fn {key, value} -> {key, themed(ctx, key, value)} end)

    series_paint |> Map.merge(bound)
  end

  # A color the layer's color scale answered as the theme's (a role, a series slot, a ramp
  # position, spec/03 §2.4): written in the layer's mode, as every other paint is; a value
  # the theme can't resolve is no paint.
  defp themed(ctx, key, value) when key in [:fill, :stroke] and is_tuple(value) do
    case Macaw.Layers.Color.resolve(value, ctx.theme, ctx.mode) do
      {:ok, written} -> written
      {:error, _faults} -> :none
    end
  end

  defp themed(_ctx, _key, value), do: value

  # The bindings that say a role beyond its hue (spec/11 §8.1, §8.2): a dash bound by a
  # field reads it through the layer's color scale, and a reading the scale maps to a role
  # draws that role's dash; a color read from data with no scale between is held to the
  # theme's 3:1 guard, the theme's neutral in its place where it fails.
  defp cues(bound, ctx, datum) do
    Enum.reduce(bound, bound, fn
      {:stroke_dasharray, _value}, acc ->
        {:field, f} = Map.fetch!(ctx.bound, :stroke_dasharray)

        case role_cue(ctx, Map.get(datum, f)) do
          {:ok, %{dash: nil}} -> Map.delete(acc, :stroke_dasharray)
          {:ok, %{dash: dash}} -> Map.put(acc, :stroke_dasharray, dash)
          :none -> acc
        end

      {key, value}, acc when key in [:fill, :stroke] and value != :none ->
        if ctx.color == nil, do: Map.put(acc, key, data_color(ctx, value)), else: acc

      _other, acc ->
        acc
    end)
  end

  @doc """
  The cue of the role a reading has through the layer's color scale (spec/11 §8.1):
  `{:ok, %{glyph, dash}}` where the scale maps the reading to one of the theme's roles
  (`Macaw.Layers.Theme.cue/1`), `:none` otherwise.
  """
  @spec role_cue(map(), term()) :: {:ok, %{glyph: atom(), dash: String.t() | nil}} | :none
  def role_cue(%{color: nil}, _reading), do: :none
  def role_cue(_ctx, nil), do: :none

  def role_cue(%{color: scale}, reading) do
    role =
      case Scale.apply(scale, Names.category(reading)) do
        {:color, name} when is_binary(name) -> name
        {:color, name} when is_atom(name) -> Atom.to_string(name)
        name when is_binary(name) -> name
        _other -> nil
      end

    case role && Theme.cue(role) do
      {:ok, cue} -> {:ok, cue}
      _none -> :none
    end
  end

  @doc """
  A color read from data, as drawn (spec/11 §8.2): the literal where it reaches 3:1
  against the theme's background (`Macaw.Layers.Theme.data_color/2`), else the theme's
  neutral, in the layer's mode.
  """
  @spec data_color(map(), term()) :: term()
  def data_color(ctx, value) do
    case guard(ctx.theme, value) do
      {:error, _reason} -> neutral(ctx)
      _ok_or_no_color -> value
    end
  end

  # A reading is a data color when it is a color value or a CSS color's text; anything
  # else (a style's name, a role) is no data color and is not guarded.
  defp guard(theme, value) do
    color =
      cond do
        is_binary(value) -> Color.parse(value)
        is_struct(value, Color) -> value
        true -> nil
      end

    case color && Theme.data_color(theme, color) do
      {:ok, _color} -> :ok
      {:error, reason} -> {:error, reason}
      nil -> :none
    end
  end

  defp neutral(ctx) do
    case Theme.resolve(ctx.theme, "neutral", ctx.mode) do
      {:ok, %Color{} = color} -> Color.to_css(color)
      {:ok, written} -> written
      {:error, _faults} -> :none
    end
  end

  @doc """
  The faults of the data colors a checked layer draws over `table` in `model` (spec/11
  §8.2): each field bound to a fill or a stroke with no color scale between, whose first
  value under the theme's 3:1 guard is `{:data_color, field, reason}` at the layer's
  `style`. The column is read once, each distinct value judged once.
  """
  @spec data_color_faults(map(), Table.t(), Model.t()) :: [{list(), term()}]
  def data_color_faults(%{"kind" => kind} = layer, %Table{} = table, %Model{} = model) do
    ctx = layer |> Map.get("context", %{}) |> then(&if(is_map(&1), do: &1, else: %{}))
    theme = Map.get(ctx, :theme) || Theme.default()

    if color_scale(layer, model) != nil do
      []
    else
      for {key, {:field, f}} <- Style.drawn(Map.get(layer, "style", %{}), kind.parts()),
          key in [:fill, :stroke],
          reason = first_failing(theme, Read.field(table, f)),
          reason != nil,
          uniq: true,
          do: {[:style], {:data_color, f, reason}}
    end
  end

  def data_color_faults(_layer, _table, _model), do: []

  defp first_failing(theme, values) do
    values
    |> Enum.reject(&is_nil/1)
    |> Enum.uniq()
    |> Enum.find_value(fn value ->
      case guard(theme, value) do
        {:error, reason} -> reason
        _ok_or_no_color -> nil
      end
    end)
  end

  # A color read from data names its cue: the field it reads (§1.7.3).
  defp cued(element, %{bound: bound}) when map_size(bound) == 0, do: element

  defp cued(element, %{bound: bound, color: scale}) do
    case for({key, {:field, f}} <- bound, key in [:fill, :stroke], scale == nil, do: f) do
      [] -> element
      fields -> Element.put_attr(element, "data-mw-cue", Enum.join(Enum.uniq(fields), " "))
    end
  end

  defp series_paint(%{series: nil}, _child), do: %{}
  defp series_paint(%{paint: {nil, _}}, _child), do: %{}

  defp series_paint(%{paint: {key, _}} = ctx, %{element: element} = child) do
    value = Map.get(child, :series)

    cond do
      value == nil -> %{}
      Map.has_key?(element.style, key) -> %{}
      Map.has_key?(ctx.static, key) and not series_slot?(ctx, Map.get(ctx.static, key)) -> %{}
      Map.has_key?(ctx.bound, key) -> %{}
      true -> %{key => series_color(ctx, value)}
    end
  end

  # A static paint that is one of the theme's series slots is the layer's default paint,
  # which a series colors per series (spec/13 §3: a fragment writes `series_1` for the one
  # series it draws without a series role, and its series' paints with one).
  defp series_slot?(%{default_paint?: default?}, _paint), do: default?
  defp series_slot?(_ctx, _paint), do: false

  # Whether the static paint is a series slot, read once per layer when it has a series.
  defp default_paint?(nil, _static, _key, _theme, _mode), do: false

  defp default_paint?(_series, static, key, theme, mode) do
    case Map.fetch(static, key) do
      {:ok, paint} ->
        Enum.any?(1..12, &(Theme.resolve(theme, {:series, &1}, mode) == {:ok, paint}))

      :error ->
        false
    end
  end

  @doc """
  A series value's color (§1.7.2): the color scale's value for it, or the theme's series
  role for its position among the layer's series values.
  """
  @spec series_color(map(), term()) :: term()
  def series_color(%{color: nil} = ctx, value),
    do: series_role(ctx.theme, position(ctx, value), ctx.mode)

  def series_color(%{color: scale} = ctx, value) do
    case Scale.apply(scale, Names.category(value)) do
      %Color{} = color -> written(color, ctx)
      color when is_binary(color) -> color
      nil -> series_role(ctx.theme, position(ctx, value), ctx.mode)
      {:error, _faults} -> series_role(ctx.theme, position(ctx, value), ctx.mode)
      term -> resolved(term, ctx)
    end
  end

  defp written(%Color{} = color, %{mode: :css, theme: theme}) do
    case Color.resolve(color, theme, :css) do
      {:ok, css} -> css
      _other -> Color.to_css(color)
    end
  end

  defp written(color, _ctx), do: color

  # A theme color term a scale answers, written in the layer's mode.
  defp resolved(term, ctx) do
    case Color.resolve(term, ctx.theme, ctx.mode) do
      {:ok, %Color{} = color} -> Color.to_css(color)
      {:ok, written} -> written
      {:error, _faults} -> series_role(ctx.theme, 1, ctx.mode)
    end
  end

  defp position(%{series: series}, value), do: Map.get(series || %{}, value, 1)

  defp stamp(element, nil), do: element
  defp stamp(element, value), do: Element.put_attr(element, "data-series", to_string(value))

  defp keyed(element, nil), do: element
  defp keyed(element, row) when is_integer(row) and row >= 0, do: Hit.key_row(element, row)

  # -- identity (§1.7.5) --------------------------------------------------------------------

  @doc "Whether a layer moves: its style carries motion, or it has a transition (§1.7.5)."
  @spec moves?(map()) :: boolean()
  def moves?(%{layer: layer, static: static}) do
    Map.get(layer, "transition") != nil or
      Enum.any?(@motion, &(Map.get(Map.get(layer, "style", %{}), &1) != nil)) or
      Enum.any?(@motion, &Map.has_key?(static, &1))
  end

  defp identified(element, false, _ctx, _datum, _ordinal, _child), do: element

  defp identified(element, true, ctx, datum, ordinal, child) do
    fields = ctx.identity

    text =
      case identity_pairs(fields, datum) do
        [] -> ["#", Integer.to_string(Map.get(child, :row) || ordinal)]
        pairs -> pairs
      end

    tail = if Map.get(child, :tail), do: "~provisional", else: ""
    id = IO.iodata_to_binary([ctx.id_prefix, text, tail])
    %{element | attrs: Map.put(element.attrs, "data-mw-id", id)}
  end

  # The identity's `field=value` pairs a row holds, joined by `&`, as iodata.
  defp identity_pairs([], _datum), do: []

  defp identity_pairs([f | rest], datum) do
    case datum do
      %{^f => v} ->
        case identity_pairs(rest, datum) do
          [] -> [string(f), "=", string(v)]
          more -> [string(f), "=", string(v), "&" | more]
        end

      _absent ->
        identity_pairs(rest, datum)
    end
  end

  # The schema's identity fields, sorted: read once per layer, in its context.
  defp identity_fields(%Macaw.Data.Schema{} = schema),
    do: schema |> Macaw.Data.Schema.identity() |> Enum.sort()

  defp identity_fields(_ctx), do: []

  defp string(value) when is_binary(value), do: value

  defp string(value) do
    if String.Chars.impl_for(value), do: to_string(value), else: inspect(value)
  end

  # -- what names a row (§1.12) -----------------------------------------------------------

  # The rows the children's edges name, by index, read at once: whole where the tooltip
  # writes every column, else only the fields the bindings, the label's holes, the
  # tooltip's fields and the identity read. A declared event reads no row here: its
  # identity and value are written by column (`Macaw.Frame.Events.write/3`).
  defp rows(ctx, children) do
    indices = for %{row: row} <- children, is_integer(row), uniq: true, do: row

    fields =
      Enum.uniq(
        for({_key, {:field, f}} <- ctx.bound, do: f) ++
          Label.fields(ctx.label) ++
          tooltip_fields(ctx.tooltip) ++
          if(moves?(ctx), do: ctx.identity, else: [])
      )

    cond do
      indices == [] ->
        %{}

      Tooltip.every_column?(ctx.tooltip) ->
        indices |> Enum.zip(Read.rows_at(ctx.table, indices)) |> Map.new()

      fields == [] ->
        %{}

      true ->
        # Only the rows named, gathered at once: a column is never decoded whole for the
        # few rows an edge names (spec/04 §1.12, macaw_frame#62).
        sorted = Enum.sort(indices)

        picked =
          for f <- fields, do: {f, Columns.pick(ctx.table, Read.name(ctx.table, f), sorted)}

        sorted
        |> Enum.with_index()
        |> Map.new(fn {row, k} ->
          {row, Map.new(picked, fn {f, values} -> {f, elem(values, k)} end)}
        end)
    end
  end

  defp tooltip_fields(%{"fields" => fields}) when is_list(fields), do: fields
  defp tooltip_fields(_tooltip), do: []

  # -- stroke placement (§1.7.4) ------------------------------------------------------------

  defp strokes(element, %{static: static}) when not is_map_key(static, :placement),
    do: [element]

  defp strokes(element, %{static: static, kind: kind} = ctx) do
    width = stroke_width(static)

    case Map.get(static, :placement) do
      placement when placement in [:inside, "inside"] ->
        if kind.closed?() and element.type in @shapes,
          do: [
            element |> Element.set_style(%{stroke_width: 2 * width}) |> clipped(element, :inside)
          ],
          else: [element]

      placement when placement in [:outside, "outside"] ->
        if kind.closed?() and element.type in @shapes,
          do: [
            Element.set_style(element, %{stroke: :none}),
            element
            |> Element.set_style(%{fill: :none, stroke_width: 2 * width})
            |> clipped(element, :outside)
            |> Map.update!(:attrs, &Map.delete(&1, "data-row"))
          ],
          else: [element]

      placement when placement in [:double, "double"] ->
        if element.type in @shapes,
          do: [
            element,
            element
            |> Element.set_style(%{fill: :none, stroke: gap_color(ctx), stroke_width: width / 3})
            |> Map.update!(:attrs, &Map.delete(&1, "data-row"))
          ],
          else: [element]

      _center ->
        [element]
    end
  end

  defp clipped(element, shape, keep) do
    case Element.clip(element, shape, keep) do
      %Element{} = clipped -> clipped
      _error -> element
    end
  end

  defp stroke_width(static) do
    case Map.get(static, :stroke_width) do
      n when is_number(n) -> n
      _other -> 1
    end
  end

  defp gap_color(%{paint: {:fill, color}}) when is_binary(color), do: color

  defp gap_color(%{theme: theme, mode: mode}) do
    case Theme.resolve(theme, :background, mode) do
      {:ok, color} -> color
      _other -> :none
    end
  end

  # -- the polar bend -----------------------------------------------------------------------

  defp bend(children, %{model: %Model{name: :polar} = model, kind: kind, name: name}) do
    cond do
      not kind.bend?() ->
        children

      name == "symbol" ->
        Enum.map(children, fn child ->
          child |> Map.update!(:element, &place(&1, model)) |> bend_anchor()
        end)

      true ->
        Enum.map(children, fn child ->
          child
          |> Map.update!(:element, &model.module.bend(model, &1))
          |> bend_anchor()
          |> then(fn
            %{bounds: {_x, y, _w, h}} = c ->
              c |> Map.put(:bounds, nil) |> Map.put(:radii, {y, y + h})

            c ->
              c
          end)
        end)
    end
  end

  defp bend(children, _ctx), do: children

  defp bend_anchor(%{anchor: {a, r}} = child) when is_number(a) and is_number(r),
    do: %{child | anchor: Bend.point({a, r})}

  defp bend_anchor(child), do: child

  # A glyph keeps its shape: only its point bends.
  defp place(
         %Element{transform: %Transform{operations: [{:translate, a, r} | rest]}} = element,
         _model
       ) do
    {x, y} = Bend.point({a, r})
    %{element | transform: %Transform{operations: [{:translate, x, y} | rest]}}
  end

  defp place(element, _model), do: element

  # -- the provisional look (§1.12) ---------------------------------------------------------

  @provisional %{stroke: %{dash: [4, 3]}, fill: %{opacity: 0.5}}

  @doc """
  What a provisional element draws in over its layer's style (§1.12, D-274): the style
  named `provisional`, the design's entry over the theme's palette entry, laid at the
  data-style layer; a dashed stroke and a half-opaque fill where neither names one. The
  keys it changes, resolved in the layer's mode.
  """
  @spec provisional(map()) :: map()
  def provisional(%{layer: layer, theme: theme, mode: mode, kind: kind}) do
    styles = layer |> Map.get("context", %{}) |> Map.get(:styles) || %{}

    node =
      case Style.lookup(styles, "provisional", theme) do
        empty when empty == %{} -> @provisional
        node -> node
      end

    case Style.resolve(node, theme, mode) do
      {:ok, style} -> style |> Style.drawn(kind.parts()) |> Map.take(@element_keys)
      {:error, _faults} -> %{}
    end
  end

  # -- centering ----------------------------------------------------------------------------

  defp center(group, %{model: %Model{name: :polar}}, _centered?), do: group

  defp center(group, %{model: %Model{plot: plot}}, true),
    do: Element.set_transform(group, Transform.translate(plot.width / 2, plot.height / 2))

  defp center(group, _ctx, _centered?), do: group
end
