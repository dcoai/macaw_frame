defmodule Macaw.Frame.Furniture.Legend do
  @moduledoc """
  The frame's legend (spec/03 §3.3): its entries, its placement, and whether it is drawn,
  all from **one layout**, so the drawing, the extent, the margin it takes and its fit
  cannot disagree.

  - **Entries** (§3.3.1): one per `Macaw.Draw.Scale.ticks/2` value of the scale (five of
    a continuous one), or one per declared value with `values`; a 12 × 12 swatch and, 16
    to its right, its label as the axis prints it with `prefix` and `unit`. A value with a
    declared name in its slot's schema is labeled by the name. Each entry's group carries
    `data-series`, the value's string.
  - **Placement** (§3.3.2): a corner or a side, inside the plot 8 from its edges or in a
    margin 8 out from it; a top or bottom row wraps to the plot's width and in a margin
    grows that margin, `(rows − 1) × 16 + 12 + 8`. `max_label` cuts a label to
    `max_label − 1` characters and `…`, the full label kept as its `<title>` and
    `aria-label`. Text widths are the Frame's measurer's (`Macaw.Draw.Text.width/3`,
    macaw_layers#59), the estimate by default.
  - **Omission** (§3.3.3): a legend that cannot be laid out is omitted, not a fault: no
    group, no margin, extent zero; the reason the first of `:min_entries`, `:cell`,
    `:row`, `:height`, `:width` that holds.
  - **Fit** (§3.3.4): `status/2` is the model's `legend_fit`, `extent/2` its box less the 8.

  The options: `:theme`, `:mode`, `:styles` (the design's styles), `:schemas` (each
  slot's schema, for declared names) and `:bindings` (the cell's binding of each slot's
  roles to the schema's fields). Copied from visualize's `Visualize.Chart.Frame.Legend`.
  """

  alias Macaw.Data.Schema, as: SlotSchema
  alias Macaw.Draw.{Axis, Scale, Text}
  alias Macaw.Draw.IR.{Element, Transform}
  alias Macaw.Frame.{Furniture, Scales}
  alias Macaw.Frame.Coordinates.{Common, Model}
  alias Macaw.Layers.{Color, Names, Theme}

  @swatch 12
  @gap 16
  @row 16
  @inset 8
  @right [:top_right, :bottom_right, :right]
  @horizontal [:top, :bottom]
  @positions [:top_left, :top_right, :bottom_left, :bottom_right, :top, :bottom, :left, :right]

  @typedoc "Why a legend is omitted (§3.3.3)."
  @type omission :: :min_entries | :cell | :row | :height | :width

  @doc """
  The legend group, `[]` when the frame has no legend or its legend is omitted (§3.3).
  """
  @spec generate(term(), term()) :: [Element.t()]
  def generate(%Model{} = model, opts) when is_list(opts) do
    case layout(model, opts) do
      nil ->
        []

      {:omitted, _reason, _count} ->
        []

      layout ->
        {x, y} = place(layout, model.plot)

        [
          Element.group(layout.elements,
            style: layout.group_style,
            attrs: %{class: "mw-legend"},
            transform: Transform.translate(x, y)
          )
        ]
    end
  end

  def generate(_model, _opts), do: []

  @doc """
  The box the legend is laid out in, `%{width, height}`, not counting the 8 between it
  and the plot (§3.3.4); zero with no legend or an omitted one.
  """
  @spec extent(term(), term()) :: %{width: number(), height: number()}
  def extent(model, opts \\ [])

  def extent(%Model{} = model, opts) when is_list(opts) do
    case layout(model, Keyword.put(opts, :mode, :literal)) do
      %{extent: extent} -> extent
      _none -> %{width: 0, height: 0}
    end
  end

  def extent(_model, _opts), do: %{width: 0, height: 0}

  @doc """
  Whether the legend is drawn (§3.3.4): `nil` with no legend, `%{status: :drawn,
  entries: n}`, or `%{status: :omitted, reason: r, entries: n}`.
  """
  @spec status(term(), term()) :: map() | nil
  def status(%Model{} = model, opts) when is_list(opts) do
    case layout(model, Keyword.put(opts, :mode, :literal)) do
      nil -> nil
      {:omitted, reason, count} -> %{status: :omitted, reason: reason, entries: count}
      layout -> %{status: :drawn, entries: layout.entries}
    end
  end

  def status(_model, _opts), do: nil

  @doc """
  The margin the frame takes for its legend (§3.3.2): its own, with a top or bottom margin
  of a legend `inside: false` grown to the legend's rows. An omitted legend takes none.
  """
  @spec fit(term(), term()) :: map()
  def fit(%Model{margin: margin} = model, opts) when is_list(opts) do
    case layout(model, Keyword.put(opts, :mode, :literal)) do
      %{inside?: false, position: side} = layout when side in @horizontal ->
        Map.update!(margin, side, &max(&1, layout.extent.height + @inset))

      _drawn_or_omitted ->
        margin
    end
  end

  def fit(%Model{margin: margin}, _opts), do: margin
  def fit(_model, _opts), do: %{top: 0, right: 0, bottom: 0, left: 0}

  # -- an entry's swatch, shared with the Legend component ---------------------------------

  @doc """
  The paint an entry's swatch is filled with (§3.3.1): a literal color as itself, a color
  value (a role, a series, a ramp position) resolved against `theme` in `mode` (`:css` or
  `:literal`), and anything else, or a color value that resolves to nothing, the theme's
  series role at the entry's one-based `position`. The shared Legend paints its entries
  with it (spec/01 §7), so both legends show a value in one color. A wrong-typed
  `position`, `theme` or `mode` is a type fault at its argument.
  """
  @spec paint(term(), term(), term(), term()) ::
          Color.t() | String.t() | :none | {:error, [{list(), term()}, ...]}
  def paint(color, position, %Theme{} = theme, mode)
      when is_integer(position) and position >= 1 and mode in [:css, :literal],
      do: paint_of(color, position, theme, mode)

  def paint(_color, position, theme, mode) do
    checks = [
      {[1], is_integer(position) and position >= 1, :pos_integer},
      {[2], is_struct(theme, Theme), :theme},
      {[3], mode in [:css, :literal], :mode}
    ]

    {:error, for({path, false, type} <- checks, do: {path, {:type, type}})}
  end

  @doc """
  An entry's swatch (§3.3.1): the 12 × 12 square filled with `paint` (`paint/4`'s answer),
  its left edge at `x`. Every entry of the frame's legend is drawn with it, and every entry
  of the shared Legend (spec/01 §7). A non-numeric `x` is a type fault at `[1]`.
  """
  @spec swatch(term(), term()) :: Element.t() | {:error, [{list(), term()}, ...]}
  def swatch(paint, x \\ 0)
  def swatch(paint, x) when is_number(x), do: Element.rect(x, 0, @swatch, @swatch, %{fill: paint})
  def swatch(_paint, _x), do: {:error, [{[1], {:type, :number}}]}

  # -- the one layout ----------------------------------------------------------------------

  defp layout(%Model{node: node} = model, opts) do
    case Map.get(node, :legend) do
      %{show: false} -> nil
      %{} = legend when not is_struct(legend) -> layout(model, legend, opts)
      _none -> nil
    end
  end

  defp layout(model, legend, opts) do
    theme = Common.theme(opts)
    style = Furniture.style(Map.get(legend, :style, "label"), opts)
    font_size = font_size(style, theme)
    measure = measure(model, theme, style)
    entries = entries(model, legend, theme, opts)
    count = length(entries)
    title = title(Map.get(legend, :title))
    position = position(Map.get(legend, :position))
    inside? = Map.get(legend, :inside, true) != false

    base = %{
      position: position,
      inside?: inside?,
      entries: count,
      group_style: Map.take(style, [:font_family, :font_size, :opacity])
    }

    fill = Map.take(style, [:fill])

    with :ok <- at_least(count, Map.get(legend, :min_entries, 1)),
         %{} = laid <-
           lay_out(base, entries, title, {font_size, measure}, fill, model.plot.width, legend),
         :ok <- room(laid, model) do
      laid
    else
      {:omitted, reason} -> {:omitted, reason, count}
    end
  end

  defp at_least(count, min) when is_integer(min) and count < min, do: {:omitted, :min_entries}
  defp at_least(_count, _min), do: :ok

  defp position(position) when position in @positions, do: position

  defp position(position) when is_binary(position),
    do: Enum.find(@positions, :top_right, &(Atom.to_string(&1) == position))

  defp position(_position), do: :top_right

  defp title(title) when is_binary(title) and title != "", do: title
  defp title(_title), do: nil

  # The Frame's measurer (the model's, macaw_layers#59) and the font the legend is set in:
  # its style's family, else the theme's.
  defp measure(model, theme, style) do
    measure = Macaw.Frame.Text.measure(model, theme)

    case Map.get(style, :font_family) do
      family when is_binary(family) -> Keyword.put(measure, :font, family)
      _theme_s -> measure
    end
  end

  defp font_size(style, theme) do
    case Map.get(style, :font_size) do
      n when is_number(n) -> n
      _other -> theme.label_size
    end
  end

  # Inside the plot it always has room; a top or bottom margin may grow but must leave
  # the plot some height; a side margin must hold 8 and the legend's width (§3.3.3).
  defp room(%{inside?: true}, _model), do: :ok

  defp room(%{position: side} = layout, %Model{margin: margin, plot: plot})
       when side in @horizontal do
    needs = layout.extent.height + @inset
    given = Map.fetch!(margin, side)
    if given < needs and needs >= plot.height + given, do: {:omitted, :height}, else: :ok
  end

  defp room(layout, %Model{margin: margin}) do
    side = if layout.position in @right, do: :right, else: :left
    if Map.fetch!(margin, side) < @inset + layout.extent.width, do: {:omitted, :width}, else: :ok
  end

  defp lay_out(base, entries, title, font, fill, plot_width, legend) do
    if base.position in @horizontal do
      wrap? = Map.get(legend, :wrap, true) != false

      with {:ok, {elements, rows, widest}} <-
             rows(entries, title, font, fill, plot_width, wrap?) do
        Map.merge(base, %{
          elements: elements,
          rows: rows,
          width: widest,
          extent: %{width: widest, height: (rows - 1) * @row + @swatch}
        })
      end
    else
      right? = base.inside? and base.position in @right
      count = length(entries) + if(title, do: 1, else: 0)
      width = width(entries, title, font)

      Map.merge(base, %{
        elements: stacked(entries, title, right?, fill),
        rows: count,
        width: width,
        extent: %{width: width, height: if(count == 0, do: 0, else: (count - 1) * @row + @swatch)}
      })
    end
  end

  # -- entries (§3.3.1) --------------------------------------------------------------------

  defp entries(model, legend, theme, opts) do
    mode = Keyword.get(opts, :mode, :css)
    prefix = string(Map.get(legend, :prefix))
    unit = string(Map.get(legend, :unit))
    max_label = Map.get(legend, :max_label)
    named = namer(model, legend, opts)

    case Map.get(legend, :values) do
      [_ | _] = values ->
        styles = Keyword.get(opts, :styles, %{})
        scale = Map.get(model.scales, legend |> Map.get(:scale) |> Names.name())

        for {value, i} <- Enum.with_index(values, 1) do
          {label, full} =
            cut(prefix <> (named.(value) || Axis.default_label(value)) <> unit, max_label)

          swatch =
            case scale && Scale.apply(scale, value) do
              %Color{} = color ->
                color

              color when is_tuple(color) and elem(color, 0) != :error ->
                paint(color, i, theme, mode)

              _none ->
                named_swatch(value, styles, i, theme, mode)
            end

          {value, label, full, swatch}
        end

      _scale ->
        case Map.get(model.scales, legend |> Map.get(:scale) |> Names.name()) do
          nil ->
            []

          scale ->
            for {value, i} <- scale |> ticks() |> Enum.with_index(1) do
              {label, full} =
                cut(prefix <> (named.(value) || Axis.default_label(value)) <> unit, max_label)

              {value, label, full, paint(Scale.apply(scale, value), i, theme, mode)}
            end
        end
    end
  end

  defp ticks(scale) do
    case Scale.ticks(scale, 5) do
      values when is_list(values) -> values
      _error -> []
    end
  end

  defp string(text) when is_binary(text), do: text
  defp string(_none), do: ""

  # The declared name of a value, looked up through the fields the frame's layers read by
  # the legend's scale, in their slots' schemas (§3.3.1, visualize D-224, D-225).
  defp namer(model, legend, opts) do
    schemas =
      opts |> Keyword.get(:schemas, %{}) |> then(&if(is_map(&1), do: Names.keys(&1), else: %{}))

    scale = legend |> Map.get(:scale) |> Names.name()

    bindings = opts |> Keyword.get(:bindings) |> then(&if(is_map(&1), do: &1, else: %{}))

    maps =
      with true <- map_size(schemas) > 0,
           {:ok, nodes} <- Scales.model_nodes(model) do
        for {^scale, layer, _channel, reading} <-
              Scales.reads(model.module, model.node, model.layers, nodes),
            role = field(reading),
            role != nil,
            slot = Map.get(layer, :slot) || "",
            field = bound(bindings, slot, role),
            %SlotSchema{} = schema <- [Map.get(schemas, slot)],
            names = SlotSchema.value_names(schema, field),
            map_size(names) > 0,
            do: names
      else
        _none -> []
      end

    fn value ->
      Enum.find_value(maps, fn names ->
        Enum.find_value(names, fn {v, name} -> if Names.same?(v, value), do: name end)
      end)
    end
  end

  # The source field a role is bound to on the cell (`:bindings`), else the role itself.
  defp bound(bindings, slot, role) do
    case bindings |> Map.get(slot, %{}) |> then(&if(is_map(&1), do: Map.get(&1, role))) do
      field when is_binary(field) -> field
      _unbound -> role
    end
  end

  defp field({:field, field}), do: Names.name(field)
  defp field(field) when is_binary(field), do: field
  defp field(_reading), do: nil

  # A `values` entry's swatch: the fill of the style the value names, else its stroke,
  # else the series role.
  defp named_swatch(value, styles, i, theme, mode) do
    name = if is_binary(value) or is_atom(value), do: Names.name(value)
    node = if is_binary(name), do: Macaw.Frame.Style.lookup(styles, name, theme), else: %{}

    resolved =
      case Macaw.Frame.Style.resolve(node, theme, mode) do
        {:ok, resolved} -> resolved
        _error -> %{}
      end

    case {Map.get(resolved, :fill), Map.get(resolved, :stroke)} do
      {fill, _stroke} when is_binary(fill) or is_struct(fill, Color) -> fill
      {_fill, stroke} when is_binary(stroke) or is_struct(stroke, Color) -> stroke
      _neither -> resolve(theme, {:series, i}, mode)
    end
  end

  defp paint_of(%Color{} = color, _i, _theme, _mode), do: color

  defp paint_of(color, i, theme, mode) when is_tuple(color) do
    case Color.resolve(color, theme, mode) do
      {:ok, resolved} -> resolved
      _not_a_color -> resolve(theme, {:series, i}, mode)
    end
  end

  defp paint_of(_value, i, theme, mode), do: resolve(theme, {:series, i}, mode)

  defp resolve(theme, color, mode) do
    case Theme.resolve(theme, color, mode) do
      {:ok, resolved} -> resolved
      _error -> :none
    end
  end

  # A label longer than `max_label` characters is its first `max_label − 1` and "…".
  defp cut(label, max) when is_integer(max) and max >= 1 do
    if length(String.graphemes(label)) > max,
      do: {String.slice(label, 0, max - 1) <> "…", label},
      else: {label, nil}
  end

  defp cut(label, _max), do: {label, nil}

  defp item({value, label, full, color}, swatch_x, label_x, anchor, fill, {x, y}) do
    named = if full, do: [Element.new(:title, content: full)], else: []
    series = %{"data-series" => to_string(value), class: "mw-legend-item"}
    attrs = if full, do: Map.put(series, "aria-label", full), else: series

    Element.group(
      named ++
        [
          swatch(color, swatch_x),
          Element.text(label,
            x: label_x,
            y: @swatch / 2,
            dy: "0.32em",
            style: Map.put(fill, :text_anchor, anchor)
          )
        ],
      attrs: attrs,
      transform: Transform.translate(x, y)
    )
  end

  defp stacked(entries, title, right?, fill) do
    offset = if title, do: @row, else: 0

    heading =
      if title, do: [heading(title, 0, if(right?, do: :end, else: :start), fill)], else: []

    items =
      Enum.with_index(entries, fn entry, i ->
        if right?,
          do: item(entry, -@swatch, -@gap, :end, fill, {0, offset + i * @row}),
          else: item(entry, 0, @gap, :start, fill, {0, offset + i * @row})
      end)

    heading ++ items
  end

  defp rows(entries, title, {font_size, measure}, fill, plot_width, wrap?) do
    title_cell = if title, do: [{:title, title, Text.width(title, font_size, measure)}], else: []

    cells =
      title_cell ++
        Enum.map(entries, &{:entry, &1, Text.width(elem(&1, 1), font_size, measure)})

    placed = if wrap?, do: wrap(cells, plot_width), else: unwrapped(cells, plot_width)

    with {:ok, rows} <- placed, do: {:ok, laid_out(rows, fill)}
  end

  defp laid_out(rows, fill) do
    laid = Enum.map(rows, &lay/1)
    widest = laid |> Enum.map(&elem(&1, 1)) |> Enum.max(fn -> 0 end)
    several? = length(laid) > 1

    elements =
      laid
      |> Enum.with_index()
      |> Enum.flat_map(fn {{cells, width}, i} ->
        shift = if several?, do: (widest - width) / 2, else: 0

        Enum.map(cells, fn
          {:title, title, x} ->
            heading(title, if(several?, do: x + shift, else: x), :start, fill)

          {:entry, entry, x} ->
            item(
              entry,
              0,
              @gap,
              :start,
              fill,
              if(several?, do: {x + shift, i * @row}, else: {x, 0})
            )
        end)
      end)

    {elements, max(length(laid), 1), widest}
  end

  defp lay(cells) do
    {placed, x} =
      Enum.map_reduce(cells, 0, fn
        {:title, title, width}, x -> {{:title, title, x}, x + width + @inset}
        {:entry, entry, width}, x -> {{:entry, entry, x}, x + @gap + width + @inset}
      end)

    {placed, max(x - @inset, 0)}
  end

  defp wrap(cells, plot_width) do
    if Enum.any?(cells, &(cell_width(&1) > plot_width)),
      do: {:omitted, :cell},
      else: {:ok, greedy(cells, plot_width)}
  end

  defp greedy(cells, plot_width) do
    cells
    |> Enum.reduce([], fn cell, rows ->
      width = cell_width(cell)

      case rows do
        [{row, end_x} | rest] when end_x + @inset + width <= plot_width ->
          [{[cell | row], end_x + @inset + width} | rest]

        _other ->
          [{[cell], width} | rows]
      end
    end)
    |> Enum.reverse()
    |> Enum.map(fn {row, _end_x} -> Enum.reverse(row) end)
  end

  defp unwrapped(cells, plot_width) do
    {_placed, width} = lay(cells)
    if width > plot_width, do: {:omitted, :row}, else: {:ok, [cells]}
  end

  defp cell_width({:title, _title, width}), do: width
  defp cell_width({:entry, _entry, width}), do: @gap + width

  defp heading(title, x, anchor, fill) do
    Element.text(title,
      x: x,
      y: @swatch / 2,
      dy: "0.32em",
      style: Map.merge(fill, %{font_weight: :bold, text_anchor: anchor})
    )
  end

  defp width(entries, title, {font_size, measure}) do
    labels = Enum.map(entries, &elem(&1, 1)) ++ List.wrap(title)
    @gap + (labels |> Enum.map(&Text.width(&1, font_size, measure)) |> Enum.max(fn -> 0.0 end))
  end

  # -- position ----------------------------------------------------------------------------

  defp place(%{inside?: true} = layout, plot), do: origin(layout.position, plot, layout)
  defp place(layout, plot), do: outside(layout.position, plot, layout)

  defp outside(:top_left, _plot, %{width: width}), do: {-@inset - width, @inset}
  defp outside(:top_right, plot, _layout), do: {plot.width + @inset, @inset}

  defp outside(:bottom_left, plot, %{rows: rows, width: width}),
    do: {-@inset - width, plot.height - rows * @row}

  defp outside(:bottom_right, plot, %{rows: rows}),
    do: {plot.width + @inset, plot.height - rows * @row}

  defp outside(:left, plot, %{rows: rows, width: width}),
    do: {-@inset - width, plot.height / 2 - rows * @row / 2}

  defp outside(:right, plot, %{rows: rows}),
    do: {plot.width + @inset, plot.height / 2 - rows * @row / 2}

  defp outside(:top, plot, %{rows: rows, width: width}),
    do: {plot.width / 2 - width / 2, -@inset - @swatch - (rows - 1) * @row}

  defp outside(:bottom, plot, %{width: width}),
    do: {plot.width / 2 - width / 2, plot.height + @inset}

  defp origin(:top_left, _plot, _layout), do: {@inset, @inset}
  defp origin(:top_right, plot, _layout), do: {plot.width - @inset, @inset}
  defp origin(:bottom_left, plot, %{rows: rows}), do: {@inset, plot.height - @inset - rows * @row}

  defp origin(:bottom_right, plot, %{rows: rows}),
    do: {plot.width - @inset, plot.height - @inset - rows * @row}

  defp origin(:left, plot, %{rows: rows}), do: {@inset, plot.height / 2 - rows * @row / 2}

  defp origin(:right, plot, %{rows: rows}),
    do: {plot.width - @inset, plot.height / 2 - rows * @row / 2}

  defp origin(:top, plot, %{width: width}), do: {plot.width / 2 - width / 2, @inset}

  defp origin(:bottom, plot, %{rows: rows, width: width}),
    do: {plot.width / 2 - width / 2, plot.height - @inset - @swatch - (rows - 1) * @row}
end
