defmodule Macaw.Frame.Hooks.Items do
  @moduledoc """
  The hit index of a canvas drawing (spec/10 §7.3), copied from visualize's
  `Visualize.Hooks.Tooltip.Items`: what `FrameTooltip` reads on a canvas, where no element
  carries an item, so a click at one point emits the same event on SVG, the canvas
  commands and the binary canvas.

  `index(scene)` answers one entry per layer with an event (`data-tooltip-event` or
  `data-tooltip-context-event` on its group), `%{"event", "context", "frame", "items"}`,
  each item the keyed element's (`data-mw-item`)
  `[item, identity, value, "r", x, y, w, h]`, `[item, identity, value, "c", cx, cy, r]`
  or `[item, identity, value, "p", x, y, w, h, d, [a, b, c, d, e, f], filled, width]`,
  `identity` the declared identity (`data-mw-identity`) or `null` and `value` the
  declared fields' pairs (`data-mw-value`), in the chart's user units under every
  transform above it, grown by half its stroke width, built from the same scene the
  canvas stream is. `json/1` writes it as `data-mw-items` takes it.
  """

  alias Macaw.Draw.IR.{Element, Path, Transform}
  alias Macaw.Draw.IR.Paint, as: IRPaint
  alias Macaw.Draw.Scale.Check

  @identity {1, 0, 0, 1, 0, 0}
  @epsilon 1.0e-9

  @doc "The hit index of a scene: one entry per layer with an event, in drawing order."
  @spec index(Element.t()) :: [map()] | {:error, [Macaw.Base.Fault.t()]}
  def index(%Element{} = scene), do: scene |> layers(@identity, %{}, []) |> Enum.reverse()
  def index(_scene), do: Check.bad(:element)

  @doc """
  The hit index as the JSON text of `data-mw-items`.

      iex> Macaw.Frame.Hooks.Items.json(Macaw.Draw.IR.Element.group([]))
      "[]"
  """
  @spec json(Element.t()) :: String.t() | {:error, [Macaw.Base.Fault.t()]}
  def json(%Element{} = scene), do: scene |> index() |> JSON.encode!()
  def json(_scene), do: Check.bad(:element)

  @doc """
  The hit index as keyed pieces, `{[{key, json}], cache}`: each a JSON object of one
  layer's entry, `{"layer", "event", "context", "frame", "items"}`, holding a run of at
  most `size` of its items, keyed by the layer and the run. The hook joins a layer's pieces
  back into one entry in order, so a move that changes one item resends one piece, never
  the index (spec/10 §6). `cache` is the last call's: an item whose element, transform and
  paint equal the last drawing's at its place reuses the text written then. It is an
  economy only: the pieces are the same with `%{}`.
  """
  @spec pieces(Element.t(), map(), pos_integer()) ::
          {[{String.t(), String.t()}], map()} | {:error, [Macaw.Base.Fault.t()]}
  def pieces(scene, cache \\ %{}, size \\ 64)

  def pieces(%Element{} = scene, cache, size)
      when is_map(cache) and is_integer(size) and size > 0 do
    entries = scene |> walk(@identity, %{}, []) |> Enum.reverse()

    {pieces, next} =
      entries
      |> Enum.with_index()
      |> Enum.flat_map_reduce(%{}, fn {{header, items, tooltip}, layer}, next ->
        {texts, next} =
          items
          |> Enum.with_index()
          |> Enum.map_reduce(next, fn {{node, m, paint} = seen, i}, next ->
            key = {layer, i}

            text =
              case cache do
                %{^key => {^seen, text}} -> text
                _other -> item_text(node, m, paint)
              end

            {{text, tip(node, tooltip)}, Map.put(next, key, {seen, text})}
          end)

        texts = Enum.reject(texts, &is_nil(elem(&1, 0)))
        head = JSON.encode!(header) |> binary_part(0, byte_size(JSON.encode!(header)) - 1)

        runs =
          for {run, i} <- Enum.with_index(chunks(texts, size)) do
            {"#{layer}.#{i}",
             IO.iodata_to_binary([
               head,
               ~s(,"layer":),
               Integer.to_string(layer),
               ~s(,"items":[),
               Enum.intersperse(Enum.map(run, &elem(&1, 0)), ","),
               ~s(],"tips":),
               JSON.encode!(Enum.map(run, &elem(&1, 1))),
               "}"
             ])}
          end

        {runs, next}
      end)

    {pieces, next}
  end

  def pieces(scene, cache, size),
    do: Check.types([{scene, {:struct, Element, :element}}, {cache, :map}, {size, :integer}])

  # Each layer with an event, or with a tooltip (its elements carry datum attributes): its
  # header, its items, each `{element, transform, paint}`, and its tooltip's template and
  # show (macaw_frame#157). A layer with neither is not walked.
  defp walk(%Element{attrs: attrs} = node, m, paint, acc) do
    {m, paint} = enter(node, m, paint)
    event = Map.get(attrs, "data-tooltip-event")
    context = Map.get(attrs, "data-tooltip-context-event")
    header = %{"event" => event, "context" => context, "frame" => Map.get(attrs, "data-frame")}
    tooltip = Map.take(attrs, ["data-tooltip-template", "data-tooltip-show"])

    cond do
      is_binary(event) or is_binary(context) ->
        items = node.children |> Enum.reduce([], &keyed(&1, m, paint, &2)) |> Enum.reverse()
        [{header, items, tooltip} | acc]

      Map.has_key?(attrs, "data-layer") ->
        case node.children |> Enum.reduce([], &tipped(&1, m, paint, &2)) |> Enum.reverse() do
          [] -> acc
          items -> [{header, items, tooltip} | acc]
        end

      true ->
        Enum.reduce(node.children, acc, &walk(&1, m, paint, &2))
    end
  end

  defp walk(_other, _m, _paint, acc), do: acc

  defp tipped(%Element{attrs: attrs} = node, m, paint, acc) do
    {inner, inner_paint} = enter(node, m, paint)

    if is_binary(Map.get(attrs, "data-mw-datum")),
      do: [{node, m, paint} | acc],
      else: Enum.reduce(node.children, acc, &tipped(&1, inner, inner_paint, &2))
  end

  defp tipped(_other, _m, _paint, acc), do: acc

  @doc """
  An element's tooltip text as `FrameTooltip` shows it from its datum attributes (spec/10
  §7.3): the layer's template with each `{field}` replaced by the field's named value,
  else its value, `""` where neither is written; with no template, one `field: value` line
  per field in order. `nil` for an element with no datum, or a layer that shows none.

      iex> el = Macaw.Draw.IR.Element.new(:rect, attrs: %{"data-mw-datum" => "host load", "data-mw-datum-host" => "a", "data-mw-named-host" => "Alpha", "data-mw-datum-load" => "3"})
      iex> Macaw.Frame.Hooks.Items.tip(el, %{})
      "host: Alpha\\nload: 3"
      iex> Macaw.Frame.Hooks.Items.tip(el, %{"data-tooltip-template" => "{host} at {load}"})
      "Alpha at 3"
  """
  @spec tip(Element.t(), map()) :: String.t() | nil
  def tip(%Element{attrs: attrs}, tooltip) when is_map(tooltip) do
    with listed when is_binary(listed) <- Map.get(attrs, "data-mw-datum"),
         false <- Map.get(tooltip, "data-tooltip-show") == "false" do
      names = String.split(listed, " ", trim: true)

      values =
        Map.new(names, fn name ->
          field = String.replace(name, "_", "-")

          {name,
           Map.get(attrs, "data-mw-named-" <> field) || Map.get(attrs, "data-mw-datum-" <> field) ||
             ""}
        end)

      case Map.get(tooltip, "data-tooltip-template") do
        template when is_binary(template) ->
          Regex.replace(~r/\{([^}]+)\}/, template, fn _, name -> Map.get(values, name, "") end)

        nil ->
          Enum.map_join(names, "\n", &"#{&1}: #{values[&1]}")
      end
    else
      _none -> nil
    end
  end

  def tip(_element, _tooltip), do: nil

  defp keyed(%Element{attrs: attrs} = node, m, paint, acc) do
    {inner, inner_paint} = enter(node, m, paint)

    if is_binary(Map.get(attrs, "data-mw-item")),
      do: [{node, m, paint} | acc],
      else: Enum.reduce(node.children, acc, &keyed(&1, inner, inner_paint, &2))
  end

  defp keyed(_other, _m, _paint, acc), do: acc

  defp item_text(%Element{attrs: attrs} = node, m, paint) do
    {m, paint} = enter(node, m, paint)

    case shape(node, m, paint) do
      nil ->
        nil

      shape ->
        JSON.encode!([
          attrs["data-mw-item"],
          decoded(attrs["data-mw-identity"]),
          decoded(attrs["data-mw-value"]) || [] | shape
        ])
    end
  end

  defp chunks([], _size), do: [[]]
  defp chunks(items, size), do: Enum.chunk_every(items, size)

  defp layers(%Element{attrs: attrs} = node, m, paint, acc) do
    {m, paint} = enter(node, m, paint)
    event = Map.get(attrs, "data-tooltip-event")
    context = Map.get(attrs, "data-tooltip-context-event")

    if is_binary(event) or is_binary(context) do
      items = node.children |> Enum.reduce([], &items(&1, m, paint, &2)) |> Enum.reverse()

      entry = %{
        "event" => event,
        "context" => context,
        "frame" => Map.get(attrs, "data-frame"),
        "items" => items
      }

      [entry | acc]
    else
      if Map.has_key?(attrs, "data-layer"),
        do: acc,
        else: Enum.reduce(node.children, acc, &layers(&1, m, paint, &2))
    end
  end

  defp layers(_other, _m, _paint, acc), do: acc

  defp items(%Element{attrs: attrs} = node, m, paint, acc) do
    {m, paint} = enter(node, m, paint)

    case Map.get(attrs, "data-mw-item") do
      item when is_binary(item) ->
        case shape(node, m, paint) do
          nil ->
            acc

          shape ->
            [
              [
                item,
                decoded(attrs["data-mw-identity"]),
                decoded(attrs["data-mw-value"]) || [] | shape
              ]
              | acc
            ]
        end

      nil ->
        Enum.reduce(node.children, acc, &items(&1, m, paint, &2))
    end
  end

  defp items(_other, _m, _paint, acc), do: acc

  defp decoded(text) when is_binary(text) do
    case JSON.decode(text) do
      {:ok, value} -> value
      {:error, _reason} -> nil
    end
  end

  defp decoded(_none), do: nil

  defp enter(%Element{transform: transform, style: style}, m, paint),
    do:
      {compose(m, transform),
       Map.merge(paint, Map.take(style || %{}, [:fill, :stroke, :stroke_width]))}

  defp shape(%Element{type: :rect} = node, m, paint) do
    pad = stroke_width(paint) / 2

    case {axis_aligned?(m), IRPaint.bounds(node)} do
      {_, nil} -> nil
      {true, box} -> ["r" | transformed(grow(box, pad), m)]
      {false, {x, y, w, h}} -> path(rect_path(x, y, w, h), m, true, stroke_width(paint))
    end
  end

  defp shape(%Element{type: :circle, attrs: %{cx: cx, cy: cy, r: r}} = node, m, paint) do
    pad = stroke_width(paint) / 2

    case uniform(m) do
      nil -> ["r" | transformed(grow(IRPaint.bounds(node), pad), m)]
      s -> ["c", apply_x(m, cx, cy), apply_y(m, cx, cy), (r + pad) * s]
    end
  end

  defp shape(%Element{type: :path, path: %Path{} = p}, m, paint),
    do: path(p, m, Map.get(paint, :fill) not in [:none, "none"], stroke_width(paint))

  defp shape(%Element{type: :group, children: children}, m, _paint) do
    case for(child <- children, box = child_box(child, m), box != nil, do: box) do
      [] -> nil
      boxes -> ["r" | box_list(union(boxes))]
    end
  end

  defp shape(%Element{} = node, m, _paint) do
    case IRPaint.bounds(node) do
      {_, _, _, _} = box -> ["r" | transformed(box, m)]
      _none -> nil
    end
  end

  defp child_box(%Element{type: :group, children: children} = node, m) do
    m = compose(m, node.transform)

    case for(child <- children, box = child_box(child, m), box != nil, do: box) do
      [] -> nil
      boxes -> union(boxes)
    end
  end

  defp child_box(%Element{} = node, m) do
    m = compose(m, node.transform)

    case IRPaint.bounds(node) do
      {_, _, _, _} = box -> box |> corners() |> Enum.map(&apply_point(m, &1)) |> bounding()
      _none -> nil
    end
  end

  defp child_box(_other, _m), do: nil

  defp path(%Path{} = p, m, filled?, width) do
    case IRPaint.bounds(%Element{type: :path, path: p}) do
      {_, _, _, _} = box ->
        {a, b, c, d, e, f} = m
        pad = width / 2
        {x, y, w, h} = box |> corners() |> Enum.map(&apply_point(m, &1)) |> bounding()

        [
          "p",
          x - pad,
          y - pad,
          w + 2 * pad,
          h + 2 * pad,
          Path.to_string(p),
          [a, b, c, d, e, f],
          if(filled?, do: 1, else: 0),
          width
        ]

      _none ->
        nil
    end
  end

  defp rect_path(x, y, w, h),
    do: %Path{commands: [{:M, x, y}, {:L, x + w, y}, {:L, x + w, y + h}, {:L, x, y + h}, :Z]}

  defp stroke_width(style) do
    case Map.get(style, :stroke) do
      s when s in [nil, :none, "none"] -> 0
      _stroke -> if is_number(style[:stroke_width]), do: style[:stroke_width], else: 1
    end
  end

  defp compose(m, nil), do: m

  defp compose(m, %Transform{operations: ops}) when is_list(ops),
    do: Enum.reduce(ops, m, &multiply(&2, op(&1)))

  defp compose(m, _other), do: m

  defp op({:translate, x, y}), do: {1, 0, 0, 1, x, y}
  defp op({:scale, sx, sy}), do: {sx, 0, 0, sy, 0, 0}

  defp op({:rotate, deg}) do
    rad = deg * :math.pi() / 180
    {:math.cos(rad), :math.sin(rad), -:math.sin(rad), :math.cos(rad), 0, 0}
  end

  defp op({:rotate, deg, cx, cy}),
    do: {1, 0, 0, 1, cx, cy} |> multiply(op({:rotate, deg})) |> multiply({1, 0, 0, 1, -cx, -cy})

  defp op({:skew_x, deg}), do: {1, 0, :math.tan(deg * :math.pi() / 180), 1, 0, 0}
  defp op({:skew_y, deg}), do: {1, :math.tan(deg * :math.pi() / 180), 0, 1, 0, 0}
  defp op({:matrix, a, b, c, d, e, f}), do: {a, b, c, d, e, f}
  defp op(_other), do: @identity

  defp multiply({a, b, c, d, e, f}, {a2, b2, c2, d2, e2, f2}) do
    {a * a2 + c * b2, b * a2 + d * b2, a * c2 + c * d2, b * c2 + d * d2, a * e2 + c * f2 + e,
     b * e2 + d * f2 + f}
  end

  defp apply_x({a, _b, c, _d, e, _f}, x, y), do: a * x + c * y + e
  defp apply_y({_a, b, _c, d, _e, f}, x, y), do: b * x + d * y + f
  defp apply_point(m, {x, y}), do: {apply_x(m, x, y), apply_y(m, x, y)}

  defp axis_aligned?({_a, b, c, _d, _e, _f}), do: abs(b) < @epsilon and abs(c) < @epsilon

  defp uniform({a, b, c, d, _e, _f}) do
    sx = :math.sqrt(a * a + b * b)
    sy = :math.sqrt(c * c + d * d)
    if abs(sx - sy) < @epsilon and abs(a * c + b * d) < @epsilon, do: sx
  end

  defp transformed(box, m),
    do: box |> corners() |> Enum.map(&apply_point(m, &1)) |> bounding() |> box_list()

  defp grow({x, y, w, h}, pad), do: {x - pad, y - pad, w + 2 * pad, h + 2 * pad}
  defp corners({x, y, w, h}), do: [{x, y}, {x + w, y}, {x, y + h}, {x + w, y + h}]

  defp bounding(points) do
    {xs, ys} = Enum.unzip(points)
    {x0, x1} = Enum.min_max(xs)
    {y0, y1} = Enum.min_max(ys)
    {x0, y0, x1 - x0, y1 - y0}
  end

  defp union(boxes), do: boxes |> Enum.flat_map(&corners/1) |> bounding()
  defp box_list({x, y, w, h}), do: [x, y, w, h]
end
