defmodule Macaw.Frame.Hit do
  @moduledoc """
  Hit-testing (spec/03 §4): keyed elements, the hit index, and the client inversion
  attributes.

  - **Keys** (§4.1): every element a layer draws from a row carries its key: the layer
    group's `data-frame` and `data-layer` (`key_layer/3`), the element's `data-row` (its
    row's ordinal in the layer's realized rows, `key_row/2`). `resolve/2` answers a key
    against the realized rows the Frame holds, typed as the delivery holds them, never
    from the attribute text; a key it no longer holds is `:none`.
  - **The hit index** (§4.2, `index/1`): one entry per layer with keyed elements, in
    drawing order, each item its row and its shape in the frame's units with every group
    transform composed in: `[row, "r", x, y, w, h]`, `[row, "c", cx, cy, r]`, `[row, "p",
    x, y, w, h, d, [a, b, c, d, e, f], filled, stroke_width]`. It is model-independent,
    built after the bend, the projection or the layout. `topmost/2` is the item the client
    picks: the last entry's last item holding the point.
  - **Inversion attributes** (§4.3, `attrs/1`): `data-mw-x` and `data-mw-y`,
    `d0,d1,x0,x1,width` of a linear or time scale in component pixels, and `data-mw-plot`.

  Copied from visualize's `Visualize.Hooks.Tooltip.Items` (server side) and
  `Visualize.Chart.Frame.sync_attrs/1` and `brush_attrs/1`.
  """

  alias Macaw.Data.Table
  alias Macaw.Draw.IR.{Element, Path}
  alias Macaw.Draw.Scale
  alias Macaw.Frame.Coordinates.Model
  alias Macaw.Frame.Geometry

  @typedoc "A key as the client sends it: the frame, the layer and the row, as attribute text."
  @type key :: %{String.t() => String.t()}

  # -- keys (§4.1) -------------------------------------------------------------------------

  @doc "A layer's group keyed with its frame's name and its position among the frame's layers."
  @spec key_layer(term(), term(), term()) :: Element.t() | {:error, list()}
  def key_layer(%Element{} = group, frame, layer)
      when is_binary(frame) and is_integer(layer) and layer >= 0,
      do: %{
        group
        | attrs:
            Map.merge(group.attrs, %{
              "data-frame" => frame,
              "data-layer" => Integer.to_string(layer)
            })
      }

  def key_layer(group, frame, layer),
    do:
      Macaw.Frame.Coordinates.types([
        {group, {:struct, Element}, :element},
        {frame, :string, :frame},
        {layer, :integer, :layer}
      ])

  @doc "An element drawn from the row at `ordinal` of its layer's realized rows, keyed."
  @spec key_row(term(), term()) :: Element.t() | {:error, list()}
  def key_row(%Element{} = element, ordinal) when is_integer(ordinal) and ordinal >= 0,
    do: %{element | attrs: Map.put(element.attrs, "data-row", Integer.to_string(ordinal))}

  def key_row(element, ordinal),
    do:
      Macaw.Frame.Coordinates.types([
        {element, {:struct, Element}, :element},
        {ordinal, :integer, :row}
      ])

  @doc """
  The row a key names (§4.1): `{:ok, row}`, the typed row of the layer's realized rows
  (`rows` is `%{{frame, layer} => table}`, the rows the Frame's contained value holds),
  or `:none` for a key it no longer holds or cannot read.
  """
  @spec resolve(term(), term()) :: {:ok, map()} | :none
  def resolve(rows, %{"frame" => frame, "layer" => layer, "row" => row}) when is_map(rows) do
    with {layer, ""} <- Integer.parse(to_string(layer)),
         {row, ""} <- Integer.parse(to_string(row)),
         true <- row >= 0,
         {:ok, %Table{} = table} <- Map.fetch(rows, {frame, layer}),
         %{} = found <- Table.row(table, row) do
      {:ok, found}
    else
      _stale -> :none
    end
  end

  def resolve(_rows, _key), do: :none

  # -- the hit index (§4.2) ----------------------------------------------------------------

  @doc """
  The hit index of a scene (§4.2): `[%{frame, layer, items}]` in drawing order, items as
  the module says, `[]` for a scene with no keyed element.
  """
  @spec index(term()) :: [map()]
  def index(%Element{} = tree), do: tree |> layers(Geometry.identity(), %{}, []) |> Enum.reverse()
  def index(_tree), do: []

  defp layers(%Element{} = el, m, paint, acc) do
    case enter(el, m, paint) do
      :error ->
        acc

      {m, paint} ->
        case {Map.get(el.attrs, "data-frame"), Map.get(el.attrs, "data-layer")} do
          {frame, layer} when is_binary(frame) and is_binary(layer) ->
            entry = %{frame: frame, layer: String.to_integer(layer), items: []}
            entry = Enum.reduce(el.children, entry, &items(&1, m, paint, &2))

            if entry.items == [],
              do: acc,
              else: [%{entry | items: Enum.reverse(entry.items)} | acc]

          _other ->
            Enum.reduce(el.children, acc, &layers(&1, m, paint, &2))
        end
    end
  end

  defp layers(_other, _m, _paint, acc), do: acc

  defp items(%Element{} = el, m, paint, entry) do
    case enter(el, m, paint) do
      :error ->
        entry

      {m, paint} ->
        case Map.get(el.attrs, "data-row") do
          row when is_binary(row) ->
            case shape(el, m, paint) do
              nil -> entry
              shape -> %{entry | items: [[String.to_integer(row) | shape] | entry.items]}
            end

          nil ->
            Enum.reduce(el.children, entry, &items(&1, m, paint, &2))
        end
    end
  end

  defp items(_other, _m, _paint, entry), do: entry

  defp enter(%Element{transform: transform, style: style}, m, paint) do
    case Geometry.compose(m, transform) do
      {:ok, m} -> {m, Map.merge(paint, Map.take(style || %{}, [:fill, :stroke, :stroke_width]))}
      :error -> :error
    end
  end

  defp shape(%Element{type: :rect} = el, m, paint) do
    case Geometry.bounds(el) do
      nil ->
        nil

      box ->
        ["r" | box |> grow(stroke_width(paint) / 2) |> Geometry.transform_box(m) |> numbers()]
    end
  end

  defp shape(
         %Element{type: :circle, attrs: %{cx: cx, cy: cy, r: r}},
         {a, b, _c, _d, _e, _f} = m,
         paint
       ) do
    {x, y} = Geometry.apply_point(m, {cx, cy})
    scale = :math.sqrt(a * a + b * b)
    ["c", x, y, (r + stroke_width(paint) / 2) * scale]
  end

  defp shape(%Element{type: :path, path: %Path{} = p} = el, m, paint) do
    case Geometry.bounds(el) do
      nil ->
        nil

      box ->
        {a, b, c, d, e, f} = m
        width = stroke_width(paint)
        {x, y, w, h} = box |> grow(width / 2) |> Geometry.transform_box(m)
        filled = if Map.get(paint, :fill) in [:none, "none"], do: 0, else: 1
        ["p", x, y, w, h, Path.to_string(p), [a, b, c, d, e, f], filled, width]
    end
  end

  defp shape(%Element{type: :group, children: children}, m, _paint) do
    boxes =
      for child <- children,
          {:ok, cm} <- [Geometry.compose(m, child.transform)],
          box = Geometry.bounds(child),
          box != nil,
          do: Geometry.transform_box(box, cm)

    case boxes do
      [] ->
        nil

      boxes ->
        ["r" | boxes |> Enum.flat_map(&Geometry.corners/1) |> Geometry.bounding() |> numbers()]
    end
  end

  defp shape(%Element{} = el, m, _paint) do
    case Geometry.bounds(el) do
      nil -> nil
      box -> ["r" | box |> Geometry.transform_box(m) |> numbers()]
    end
  end

  defp stroke_width(style) do
    case Map.get(style, :stroke) do
      s when s in [nil, :none, "none"] -> 0
      _stroke -> if is_number(style[:stroke_width]), do: style[:stroke_width], else: 1
    end
  end

  defp grow({x, y, w, h}, pad), do: {x - pad, y - pad, w + 2 * pad, h + 2 * pad}
  defp numbers({x, y, w, h}), do: [x, y, w, h]

  @doc """
  The item a point in the frame's units lands on (§4.2): `{layer, row}` of the topmost
  item holding it (the last entry, its last item), or `:none`. A path holds the point by
  its box here; the client tests its `d`.
  """
  @spec topmost(term(), term()) :: {non_neg_integer(), non_neg_integer()} | :none
  def topmost(index, {px, py}) when is_list(index) and is_number(px) and is_number(py) do
    index
    |> Enum.reverse()
    |> Enum.find_value(:none, fn %{layer: layer, items: items} ->
      items
      |> Enum.reverse()
      |> Enum.find_value(fn [row | shape] -> if holds?(shape, px, py), do: {layer, row} end)
    end)
  end

  def topmost(_index, _point), do: :none

  defp holds?(["r", x, y, w, h], px, py), do: px >= x and px <= x + w and py >= y and py <= y + h

  defp holds?(["c", cx, cy, r], px, py),
    do: (px - cx) * (px - cx) + (py - cy) * (py - cy) <= r * r

  defp holds?(["p", x, y, w, h | _rest], px, py), do: holds?(["r", x, y, w, h], px, py)
  defp holds?(_shape, _px, _py), do: false

  @doc "The hit index as the JSON the client's hook reads."
  @spec json(term()) :: String.t()
  def json(tree) do
    entries =
      Enum.map_join(index(tree), ",", fn %{frame: frame, layer: layer, items: items} ->
        ~s({"frame":#{string(frame)},"layer":#{layer},"items":[) <>
          Enum.map_join(items, ",", &value/1) <> "]}"
      end)

    "[" <> entries <> "]"
  end

  defp value(n) when is_number(n), do: Path.format_number(n)
  defp value(list) when is_list(list), do: "[" <> Enum.map_join(list, ",", &value/1) <> "]"
  defp value(s) when is_binary(s), do: string(s)

  defp string(text) do
    escaped =
      for <<c::utf8 <- text>>, into: "" do
        case c do
          ?" -> ~S(\")
          ?\\ -> ~S(\\)
          c when c < 0x20 -> "\\u" <> String.pad_leading(Integer.to_string(c, 16), 4, "0")
          c -> <<c::utf8>>
        end
      end

    ~s(") <> escaped <> ~s(")
  end

  # -- inversion attributes (§4.3) ---------------------------------------------------------

  @doc """
  The inversion attributes a frame group carries (§4.3): `data-mw-x` and `data-mw-y`,
  `d0,d1,x0,x1,width` of the frame's `x` and `y` when each is a linear or a time scale
  (time in milliseconds since the epoch, pixels in the component's coordinates, the
  frame's box offset and margin included), and `data-mw-plot`, `x0,y0,x1,y1` of the plot.
  Beside a time scale's mapping, `data-mw-x-kind` (or `data-mw-y-kind`) is `"time"`, so the
  client writes the instants it emits as dates, never as epoch milliseconds (macaw_frame#157).
  """
  @spec attrs(term()) :: %{String.t() => String.t()}
  def attrs(%Model{} = model) do
    [bx, by | _] = model.box
    left = bx + model.margin.left
    top = by + model.margin.top
    {width, height} = component_size(model)

    plot = %{
      "data-mw-plot" => join([left, top, left + model.plot.width, top + model.plot.height])
    }

    plot
    |> put_mapping("data-mw-x", Map.get(model.scales, "x"), left, width)
    |> put_mapping("data-mw-y", Map.get(model.scales, "y"), top, height)
  end

  def attrs(_model), do: %{}

  @doc """
  The `x` mapping alone, as the hooks that read only `x` carry it (§4.3): `data-mw-x` and,
  beside a time scale's, `data-mw-x-kind`, in that order; `[]` without an invertible `x`.
  """
  @spec x_mapping(term()) :: [{String.t(), String.t()}]
  def x_mapping(model) do
    attrs = attrs(model)
    for key <- ["data-mw-x", "data-mw-x-kind"], Map.has_key?(attrs, key), do: {key, attrs[key]}
  end

  defp component_size(%Model{component: {w, h}}), do: {w, h}

  defp put_mapping(attrs, key, %struct{domain: [d0, d1], range: [r0, r1]}, offset, size)
       when struct in [Scale.Linear, Scale.Time] and is_number(r0) and is_number(r1) do
    attrs =
      Map.put(attrs, key, join([ms(struct, d0), ms(struct, d1), r0 + offset, r1 + offset, size]))

    if struct == Scale.Time, do: Map.put(attrs, key <> "-kind", "time"), else: attrs
  end

  defp put_mapping(attrs, _key, _scale, _offset, _size), do: attrs

  defp ms(_struct, %DateTime{} = t), do: DateTime.to_unix(t, :millisecond)
  defp ms(Scale.Time, us) when is_integer(us), do: us / 1000
  defp ms(_struct, n), do: n

  defp join(numbers), do: Enum.map_join(numbers, ",", &Path.format_number/1)
end
