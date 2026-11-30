defmodule Macaw.Frame.Furniture do
  @moduledoc """
  The grid and the axes a model places (spec/03 §3, §3.1, §3.2), and the order a frame's
  groups draw in.

  - **The order** (§3, `compose/3`): the grid, the layers (a layer kind declaring
    `order: :beneath` first), the axes, the legend, the labels, the same in every model.
    Grid and axes groups are `aria-hidden`; a frame's clip reaches its layers alone.
  - **The grid** (§3.1): `grid: true` on an axis draws a line at each of its ticks across
    the plot, in one group `class="mw-grid"` behind every layer, in the `grid` style.
  - **Axes** (§3.2, `axis/3`): `Macaw.Draw.Axis` over the realized scale, oriented by its
    `side`, placed by the model (cartesian: `bottom` at `translate(0, h)`, `right` at
    `translate(w, 0)`); the derived tick count is the axis's length at 80 pixels a tick
    across and 35 down, clamped to `2..10`; the derived format follows the scale; a
    `measure` (the axis's own, else its bound field's `unit` and `quantity` from the
    slot's schema, spec/02 §4.4) scales the ticks into the display unit under the
    viewer's system, and an
    axis whose ticks cannot carry the unit draws the measure's title unless a label
    anchors there. The group is `class="mw-axis mw-axis-<side>"`.

  Furniture is drawn into `Macaw.Draw.IR` elements. Copied from visualize's
  `Visualize.Chart.Frame.Furniture`, colors as theme roles.

  The options every function here takes: `:theme`, `:mode` (`:css` or `:literal`),
  `:styles` (the design's styles), `:labels` (the frame's labels), `:schemas` (each
  slot's schema, for declared names and measures) and `:bindings` (the cell's binding of
  each slot's roles to fields).
  """

  alias Macaw.Draw.{Axis, Format, Quantity, Scale, Ticks}
  alias Macaw.Draw.IR.{Element, Transform}
  alias Macaw.Frame.Furniture.Legend
  alias Macaw.Frame.Labels
  alias Macaw.Data.Schema
  alias Macaw.Frame.Coordinates.{Common, Model}
  alias Macaw.Frame.Scales
  alias Macaw.Frame.Style
  alias Macaw.Base.Names
  alias Macaw.Layers.Theme

  @stroke_keys [:stroke, :stroke_width, :stroke_dasharray, :stroke_linecap, :stroke_opacity]
  @text_keys [:fill, :fill_opacity, :text_anchor]
  @group_keys [:opacity, :font_family, :font_size, :font_weight, :font_style]
  @numeric [Scale.Linear, Scale.Power, Scale.Radial, Scale.Log, Scale.Symlog]

  @typedoc "A frame's furniture by part, and the translation its layers draw under."
  @type parts :: %{
          grid: [Element.t()],
          axes: [Element.t()],
          outer: [Element.t()],
          legend: [Element.t()],
          labels: [Element.t()],
          origin: {number(), number()}
        }

  # -- the order (§3) ----------------------------------------------------------------------

  @doc """
  The frame's groups in order (§3): its model's grid, the layers given (each an element,
  or `{element, order}` with `order` `:beneath` drawn first), its axes, its legend and its
  labels. In a model whose layers draw about an origin (the polar model's center) the
  grid, the layers and the model's own axes share one group translated there.
  """
  @spec compose(term(), term(), term()) :: {:ok, [Element.t()]} | {:error, list()}
  def compose(%Model{module: module} = model, layers, opts)
      when is_list(layers) and is_list(opts) do
    with {:ok, parts} <- module.furniture(model, Keyword.put(opts, :parts, true)) do
      layers =
        layers |> Enum.map(&ordered/1) |> Enum.sort_by(&elem(&1, 1)) |> Enum.map(&elem(&1, 0))

      inner = parts.grid ++ layers ++ parts.axes

      inner =
        case parts.origin do
          {0, 0} ->
            inner

          {x, y} ->
            [
              Element.group(inner,
                attrs: %{class: "mw-centered"},
                transform: Transform.translate(x, y)
              )
            ]
        end

      {:ok, inner ++ parts.outer ++ parts.legend ++ parts.labels}
    end
  end

  def compose(model, layers, opts),
    do:
      Macaw.Frame.Coordinates.types([
        {model, {:struct, Model}, :model},
        {layers, :list, :layers},
        {opts, :list, :opts}
      ])

  defp ordered({%Element{} = element, :beneath}), do: {element, 0}
  defp ordered({%Element{} = element, _order}), do: {element, 1}
  defp ordered(element), do: {element, 1}

  @doc """
  The cartesian parts of a model (§3.1, §3.2): the grid of every axis asking for one, the
  axes at their sides, the legend and the labels; `axes` is the list of a frame's axis
  nodes to draw (all by default). The answer of a model's `furniture/2` with `parts:
  true`, and its flat list without.
  """
  @spec cartesian(Model.t(), keyword()) :: {:ok, parts() | [Element.t()]} | {:error, list()}
  def cartesian(%Model{} = model, opts) do
    nodes = Keyword.get_lazy(opts, :axes, fn -> axis_nodes(model) end)

    with {:ok, axes} <- axes(model, nodes, opts) do
      parts = %{
        grid: grid(model, axes, opts),
        axes: Enum.map(axes, fn {node, axis} -> place(model, node, axis, opts) end),
        outer: [],
        legend: Legend.generate(model, opts),
        labels: Labels.generate(model, opts),
        origin: {0, 0}
      }

      finish(parts, opts)
    end
  end

  @doc false
  # Parts as a model's `furniture/2` answers them: the map with `parts: true`, else flat.
  @spec finish(parts(), keyword()) :: {:ok, parts() | [Element.t()]}
  def finish(parts, opts) do
    if Keyword.get(opts, :parts, false),
      do: {:ok, parts},
      else: {:ok, parts.grid ++ parts.axes ++ parts.outer ++ parts.legend ++ parts.labels}
  end

  @doc "The frame's axis nodes, as written."
  @spec axis_nodes(Model.t()) :: [map()]
  def axis_nodes(%Model{node: node}),
    do: node |> Map.get(:axes, []) |> List.wrap() |> Enum.filter(&is_map/1)

  # Each axis node with its `Macaw.Draw.Axis`, or the faults of those that cannot draw.
  defp axes(model, nodes, opts) do
    {axes, faults} =
      nodes
      |> Enum.with_index()
      |> Enum.reduce({[], []}, fn {node, i}, {axes, faults} ->
        node = measured(model, node, opts)

        case axis(model, node, Keyword.put(opts, :index, i)) do
          {:ok, axis} -> {axes ++ [{node, axis}], faults}
          {:error, found} -> {axes, faults ++ found}
        end
      end)

    if faults == [], do: {:ok, axes}, else: {:error, faults}
  end

  # -- one axis (§3.2) ---------------------------------------------------------------------

  @doc """
  The `Macaw.Draw.Axis` an axis node describes over the model's realized scale (§3.2),
  its derived defaults filled from the model's geometry: `{:ok, axis}`, or a fault at the
  axis's path for a scale the frame does not realize or cannot draw an axis on. Options
  as the module says, and `:length` (the axis's length in pixels, its range's span by
  default) and `:run` (the side its labels are spaced as, its own by default).
  """
  @spec axis(term(), term(), term()) :: {:ok, Axis.t()} | {:error, list()}
  def axis(%Model{} = model, node, opts) when is_map(node) and is_list(opts) do
    node = measured(model, node, opts)
    path = [:frames, model.frame, :axes, Keyword.get(opts, :index, 0)]
    name = node |> Map.get(:scale) |> Names.name()
    side = side(Map.get(node, :side))

    with {:ok, scale} <- fetch_scale(model, name, path),
         {:ok, axis} <- located(Axis.new(scale, side), path) do
      spec = Map.get(node, :ticks)
      length = Keyword.get_lazy(opts, :length, fn -> axis_length(model, side, scale) end)
      count = count(spec) || Ticks.tick_count(length, Keyword.get(opts, :run, side))
      measure = Map.get(node, :measure)

      axis =
        axis
        |> Axis.theme(Common.theme(opts))
        |> Axis.offset(number(Map.get(node, :offset), 0))
        |> Axis.ticks(count)
        |> tick_spec(spec)
        |> display_ticks(scale, node, count, model.system)
        |> format(scale, Map.get(node, :format), count, measure, model.system)
        |> affixed(Map.get(node, :prefix), Map.get(node, :unit))

      {:ok, axis}
    end
  end

  def axis(model, node, opts),
    do:
      Macaw.Frame.Coordinates.types([
        {model, {:struct, Model}, :model},
        {node, :map, :axis},
        {opts, :list, :opts}
      ])

  # Without a measure of its own, an axis reads its bound field's `unit` and `quantity`
  # from the slot's schema (spec/02 §4.4): the field a layer of the frame reads through
  # the axis's scale, named by the cell's binding of the layer's slot (`:bindings`).
  @doc false
  # An axis node with the measure it is drawn in: its own, else its bound field's.
  @spec measured(Model.t(), map(), keyword()) :: map()
  def measured(_model, %{measure: %{}} = node, _opts), do: node

  def measured(model, node, opts) do
    schemas = Keyword.get(opts, :schemas) || %{}
    bindings = Keyword.get(opts, :bindings) || %{}
    scale = node |> Map.get(:scale) |> Names.name()

    measures =
      with true <- is_map(schemas) and map_size(schemas) > 0,
           {:ok, nodes} <- Scales.model_nodes(model) do
        for {^scale, layer, _channel, reading} <-
              Scales.reads(model.module, model.node, model.layers, nodes),
            role = read_field(reading),
            role != nil,
            slot = Map.get(layer, :slot),
            %Schema{} = schema <- [Map.get(schemas, slot)],
            field = bound_field(bindings, slot, role),
            {:ok, unit} <- [Schema.fetch(schema, field, :unit)],
            is_binary(unit),
            do: measure(unit, Schema.fetch(schema, field, :quantity))
      else
        _none -> []
      end

    case measures do
      [measure | _] -> Map.put(node, :measure, measure)
      [] -> node
    end
  end

  defp read_field({:field, field}), do: Names.name(field)
  defp read_field(field) when is_binary(field), do: field
  defp read_field(_reading), do: nil

  defp bound_field(bindings, slot, role) when is_map(bindings) do
    case bindings |> Map.get(slot, %{}) |> Map.get(role) do
      field when is_binary(field) -> field
      _unbound -> role
    end
  end

  defp bound_field(_bindings, _slot, role), do: role

  defp measure(unit, {:ok, quantity}) when is_atom(quantity) and quantity != nil,
    do: %{unit: unit, quantity: quantity}

  defp measure(unit, _none), do: %{unit: unit}

  defp fetch_scale(model, name, path) do
    case Map.fetch(model.scales, name) do
      {:ok, scale} -> {:ok, scale}
      :error -> {:error, [{path ++ [:scale], {:undeclared, :scale, name}}]}
    end
  end

  defp located({:ok, axis}, _path), do: {:ok, axis}
  defp located({:error, faults}, path), do: {:error, for({p, r} <- faults, do: {path ++ p, r})}

  defp side(side) when side in [:top, :right, :bottom, :left], do: side

  defp side(side) when is_binary(side),
    do: Enum.find([:top, :right, :bottom, :left], :bottom, &(Atom.to_string(&1) == side))

  defp side(_side), do: :bottom

  defp number(n, _default) when is_number(n), do: n
  defp number(_n, default), do: default

  defp count(count) when is_integer(count), do: count
  defp count(%{count: count}) when is_integer(count), do: count
  defp count(_spec), do: nil

  # The axis's length (§3.2): the span of its scale's numeric range, else the plot's side.
  defp axis_length(_model, _side, %{range: [r0, r1]}) when is_number(r0) and is_number(r1),
    do: abs(r1 - r0)

  defp axis_length(model, side, _scale) when side in [:top, :bottom], do: model.plot.width
  defp axis_length(model, _side, _scale), do: model.plot.height

  defp tick_spec(axis, nil), do: axis
  defp tick_spec(axis, count) when is_integer(count), do: Axis.ticks(axis, count)
  defp tick_spec(axis, values) when is_list(values), do: Axis.tick_values(axis, values)

  defp tick_spec(axis, %{} = spec) do
    axis
    |> tick_spec(Map.get(spec, :count))
    |> tick_spec(Map.get(spec, :values))
    |> Axis.tick_size_inner(number(Map.get(spec, :size_inner), 6))
    |> Axis.tick_size_outer(number(Map.get(spec, :size_outer), 6))
    |> Axis.tick_padding(number(Map.get(spec, :padding), 3))
  end

  defp tick_spec(axis, _other), do: axis

  # A measure shown in another unit than the data's, with neither tick values nor a
  # format, ticks at round numbers in the display unit (spec/06 §19, visualize D-156).
  defp display_ticks(axis, scale, node, count, system) do
    with %{} = measure <- Map.get(node, :measure),
         nil <- axis.tick_values,
         nil <- Map.get(node, :format),
         {:ok, [_ | _] = values} <- Quantity.ticks(scale, measure, count: count, system: system) do
      Axis.tick_values(axis, values)
    else
      _own -> axis
    end
  end

  # No format: the scale's derived one at the axis's count, or its measure's (§3.2).
  defp format(axis, scale, nil, count, measure, system) do
    derived =
      if is_map(measure),
        do: Quantity.formatter(scale, measure, count: count, system: system),
        else: Format.for_scale(scale, count: count)

    case derived do
      {:ok, %{} = format} -> Axis.tick_format(axis, format)
      _none -> axis
    end
  end

  defp format(axis, _scale, :duration, _count, _measure, _system),
    do: Axis.tick_format(axis, &duration/1)

  defp format(axis, %Scale.Time{}, spec, _count, _measure, _system) when is_binary(spec) do
    case Macaw.Data.Format.parse_time(spec) do
      {:ok, format} -> Axis.tick_format(axis, format)
      _refused -> axis
    end
  end

  defp format(axis, _scale, spec, _count, _measure, _system) when is_binary(spec) do
    case Macaw.Data.Format.parse(spec) do
      {:ok, format} -> Axis.tick_format(axis, format)
      _refused -> axis
    end
  end

  defp format(axis, _scale, _spec, _count, _measure, _system), do: axis

  defp duration(v) when is_number(v), do: Macaw.Draw.Format.plain(v) <> "s"
  defp duration(v), do: Macaw.Draw.Format.plain(v)

  # The literals around every tick's label (visualize #135).
  defp affixed(axis, nil, nil), do: axis

  defp affixed(axis, prefix, unit) do
    label = axis.tick_format
    Axis.tick_format(axis, fn v -> (prefix || "") <> written(label, v) <> (unit || "") end)
  end

  @doc false
  # A tick's label as the axis writes it.
  @spec written(term(), term()) :: String.t()
  def written(nil, v), do: Axis.default_label(v)
  def written(fun, v) when is_function(fun, 1), do: fun.(v)
  def written(%Format{} = format, v), do: Format.write(format, v)

  def written(%Macaw.Data.Format{} = f, v) when is_number(v), do: Macaw.Data.Format.number(f, v)
  def written(%Macaw.Data.Format.Time{} = f, %DateTime{} = v), do: Macaw.Data.Format.time(f, v)

  def written(%Macaw.Data.Format.Measure{} = f, v) when is_number(v),
    do: Macaw.Data.Format.measure(f, v)

  def written(_format, v), do: Axis.default_label(v)

  # -- placement ---------------------------------------------------------------------------

  @doc false
  # One axis drawn and placed at its side of the plot, its title with it (§3.2).
  @spec place(Model.t(), map(), Axis.t(), keyword()) :: Element.t()
  def place(model, node, axis, opts) do
    side = axis.orient
    mode = Keyword.get(opts, :mode, :css)
    element = axis |> Axis.generate(resolve: mode) |> elem(1) |> restyle(node, opts)
    {dx, dy} = side_offset(side, model.plot)

    title =
      case title_text(model, node, opts) do
        nil -> []
        text -> Labels.axis_title(model, side, text, opts) |> moved_back(dx, dy)
      end

    Element.group([element | title],
      attrs: %{class: "mw-axis mw-axis-#{side}", aria_hidden: "true"},
      transform: Transform.translate(dx, dy)
    )
  end

  defp moved_back(title, 0, 0), do: title

  defp moved_back(title, dx, dy),
    do: [Element.group(title, transform: Transform.translate(-dx, -dy))]

  # The axis says its measure once (§3.2, visualize D-138): when its ticks cannot carry the
  # unit, a title of the measure's label, unless a label of the design anchors there.
  defp title_text(model, %{measure: %{} = measure} = node, opts) do
    scale = Map.get(model.scales, Names.name(node.scale))
    labels = Keyword.get(opts, :labels, [])

    labeled? =
      Enum.any?(labels, fn label ->
        match?({:axis, s} when is_binary(s), Map.get(label, :anchor)) and
          Names.same?(elem(label.anchor, 1), node.scale)
      end)

    carries? =
      Map.get(node, :format) == nil and is_struct(scale) and scale.__struct__ in @numeric and
        match?(
          {:ok, unit} when is_binary(unit),
          Quantity.display_unit(scale.domain, measure, system: model.system)
        ) and
        suffix(scale, measure, model.system) != ""

    if labeled? or carries?, do: nil, else: measure_label(measure)
  end

  defp title_text(_model, _node, _opts), do: nil

  defp suffix(scale, measure, system) do
    case Quantity.display_unit(scale.domain, measure, system: system) do
      {:ok, unit} when is_binary(unit) ->
        case Quantity.suffix(unit) do
          text when is_binary(text) -> String.trim(text)
          _error -> ""
        end

      _none ->
        ""
    end
  end

  defp measure_label(measure) do
    case Macaw.Data.Quantity.label(measure) do
      {:ok, label} when is_binary(label) -> label
      _none -> nil
    end
  end

  @doc false
  @spec side_offset(atom(), map()) :: {number(), number()}
  def side_offset(:bottom, plot), do: {0, plot.height}
  def side_offset(:right, plot), do: {plot.width, 0}
  def side_offset(_top_or_left, _plot), do: {0, 0}

  # An axis style other than the theme's own reaches the axis's elements by kind.
  defp restyle(element, node, opts) do
    case Map.get(node, :style, "axis") do
      "axis" ->
        if Map.has_key?(Keyword.get(opts, :styles, %{}), "axis"),
          do: apply_style(element, style("axis", opts)),
          else: element

      stack ->
        apply_style(element, style(stack, opts))
    end
  end

  defp apply_style(%Element{type: :group} = group, style) do
    %{
      group
      | style: Map.merge(group.style, Map.take(style, @group_keys)),
        children: Enum.map(group.children, &apply_style(&1, style))
    }
  end

  defp apply_style(%Element{type: type} = element, style) when type in [:path, :line],
    do: %{element | style: Map.merge(element.style, Map.take(style, @stroke_keys))}

  defp apply_style(%Element{type: :text} = element, style),
    do: %{element | style: Map.merge(element.style, Map.take(style, @text_keys))}

  defp apply_style(element, _style), do: element

  @doc false
  # A furniture style stack resolved through the design's styles and the theme.
  @spec style(term(), keyword()) :: map()
  def style(stack, opts) do
    theme = Common.theme(opts)
    node = Style.stack(Keyword.get(opts, :styles, %{}), stack, theme)

    case Style.resolve(node, theme, Keyword.get(opts, :mode, :css)) do
      {:ok, resolved} -> resolved
      {:error, _faults} -> %{}
    end
  end

  # -- the grid (§3.1) ---------------------------------------------------------------------

  defp grid(model, axes, opts) do
    lines =
      Enum.flat_map(axes, fn {node, axis} ->
        if Map.get(node, :grid) == true, do: grid_lines(model, axis), else: []
      end)

    case lines do
      [] -> []
      lines -> [grid_group(lines, opts)]
    end
  end

  @doc false
  # The grid's one hidden group in the grid style.
  @spec grid_group([Element.t()], keyword()) :: Element.t()
  def grid_group(lines, opts) do
    style = opts |> then(&style("grid", &1)) |> Map.take(@stroke_keys)
    style = Map.put_new(style, :stroke, theme_color(opts, "grid"))
    Element.group(lines, style: style, attrs: %{class: "mw-grid", aria_hidden: "true"})
  end

  defp theme_color(opts, slot) do
    case Theme.resolve(Common.theme(opts), slot, Keyword.get(opts, :mode, :css)) do
      {:ok, color} -> color
      _error -> :none
    end
  end

  defp grid_lines(model, %Axis{orient: side} = axis) when side in [:top, :bottom] do
    for v <- tick_values(axis),
        p = Axis.tick_position(axis, v),
        is_number(p),
        do: Element.line(p, 0, p, model.plot.height)
  end

  defp grid_lines(model, axis) do
    for v <- tick_values(axis),
        p = Axis.tick_position(axis, v),
        is_number(p),
        do: Element.line(0, p, model.plot.width, p)
  end

  @doc false
  # The values an axis ticks at.
  @spec tick_values(Axis.t()) :: [term()]
  def tick_values(%Axis{tick_values: values}) when is_list(values), do: values

  def tick_values(%Axis{scale: scale, ticks: count}) do
    case Scale.ticks(scale, count || 10) do
      values when is_list(values) -> values
      _error -> []
    end
  end

  @doc false
  @spec stroke_keys() :: [atom()]
  def stroke_keys, do: @stroke_keys

  @doc false
  @spec text_keys() :: [atom()]
  def text_keys, do: @text_keys

  @doc false
  @spec group_keys() :: [atom()]
  def group_keys, do: @group_keys
end
