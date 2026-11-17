defmodule Macaw.Draw.Render.Binary.SVG do
  @moduledoc """
  The binary encoder of the SVG builder's elements (spec/10 §4.7), copied from visualize's
  `Visualize.Backend.CanvasBinary.SVG` and `.SVG.Defs`: a tree of
  `Macaw.Draw.SVG.Element`s written to the stream of `Macaw.Draw.Render.Binary`
  (spec/10 §4.2–§4.3), reading presentation attributes rather than a style map.
  `Macaw.Draw.Render.Binary.encode/2` dispatches a builder tree here.

  **Groups.** `svg` and `g` write their group state (the effective fill, stroke, width,
  opacities, cap, join, dash and dash offset, filter and blend) inside `save`/`restore`,
  inherited as SVG inherits them: a descendant's own value wins. A group's `opacity` is
  its children's global alpha, the groups' above it multiplied in. A group that writes no
  state and no transform is its children's records alone.

  **Drawing elements.** `rect`, `circle`, `path` (its `d` parsed: `M m L l H h V v C c Q
  q A a Z z`, numbers with sign, point and exponent, implicit repetition, a move's as a
  line; `S s T t` end the parse), `line`, `ellipse`, `polygon` and `polyline` write their
  own records, scoped by `save`/`restore` when they write a transform, a style, an
  effect, a paint state or a blend. Element opacity and paint opacity are folded into the
  colors' alphas. `text` and every other tag write nothing.

  **Attributes.** A `transform` is read as SVG reads it, an unreadable one written as
  none; a number that does not read is written as absent. A blend is read from
  `mix-blend-mode` as an attribute, else from an inline `style` declaration, else from an
  `mw-blend-<word>` class, the form `Macaw.Draw.Render.SVG` writes (spec/10 §3.3). A
  `url(#id)` resolves against every element's `id`: a `clipPath` of one shape and the
  library's own masks are `clip` records; a filter of one `feDropShadow` or
  `feGaussianBlur` is an `effect`; a `linearGradient`, a `radialGradient` or the hatch
  `pattern` is a `paint`, with its fallback painted where the records cannot express it,
  never black.

  **What it does not draw**: a clip of several shapes, a filter of several primitives, a
  reflected or repeated gradient, a focal radial gradient, a pattern other than the hatch,
  a whole-group filter or blend as one composite; each is drawn as if the attribute were
  absent.
  """

  import Bitwise

  alias Macaw.Draw.IR
  alias Macaw.Draw.IR.Paint, as: IRPaint
  alias Macaw.Draw.IR.Transform
  alias Macaw.Draw.Render.{Binary, Paint}
  alias Macaw.Draw.Render.Binary.SVG.Defs
  alias Macaw.Draw.SVG.Element

  # The tags that draw, and so read the stroke's attributes.
  @drawn [:rect, :circle, :ellipse, :path, :line, :polyline, :polygon]

  # The presentation attributes a `g` (or the root `svg`) passes on to what it holds, as
  # SVG inherits them: a descendant's own value wins (visualize #734, D-192). `opacity` is
  # not among them: it is the group's, its children's global alpha. Nor are a clip, a mask,
  # a filter, a blend or a vector effect, which SVG does not inherit.
  @inherited [
    :fill,
    :fill_opacity,
    :stroke,
    :stroke_opacity,
    :stroke_width,
    :stroke_linecap,
    :stroke_linejoin,
    :stroke_dasharray,
    :stroke_dashoffset
  ]

  @doc """
  A builder tree's stream (spec/10 §4.7): the least version its records need first (`5`
  for a dash offset, `4` for a clip or a blend, `3` for a paint state, `2` for a paint or
  an effect, none for version 1 records alone), then the paints its elements draw, each
  once, in the order they first draw them, then its records. `precision` is the path
  records' coordinate width.

      iex> rect = Macaw.Draw.SVG.Element.rect(x: 0, y: 0, width: 1, height: 1)
      iex> Macaw.Draw.Render.Binary.SVG.encode_tree(rect, :f32)
      <<0x04, 1::little-32, 0.0::little-float-64, 0.0::little-float-64, 1.0::little-float-64, 1.0::little-float-64>>
  """
  @spec encode_tree(Element.t(), Binary.precision()) ::
          binary() | {:error, [Macaw.Layers.Fault.t()]}
  def encode_tree(%Element{} = element, precision) when precision in [:f32, :f64] do
    ctx = %{precision: precision, ids: Defs.ids(element)}
    {records, paints} = encode(element, ctx, %{}, %{})

    case version(element, ctx, paints) do
      nil ->
        records

      version ->
        IO.iodata_to_binary([
          <<Binary.op(:version), version>>,
          paints |> Enum.sort_by(&elem(&1, 1)) |> Enum.map(&Binary.paint_record/1),
          records
        ])
    end
  end

  def encode_tree(%Element{}, _precision), do: {:error, [{[1], {:type, :precision}}]}
  def encode_tree(_element, _precision), do: {:error, [{[], {:type, :element}}]}

  defp version(element, ctx, paints) do
    uses = uses(element, ctx)

    cond do
      :dash_offset in uses -> 5
      :clip in uses or :blend in uses -> 4
      :paint_state in uses -> 3
      :effect in uses or paints != %{} -> 2
      true -> nil
    end
  end

  # The records of version 2 and above the drawn elements of a tree write: the groups and
  # the drawing elements, never what a definition holds.
  defp uses(%Element{tag: tag, attrs: attrs, children: children}, ctx)
       when tag in [:g, :svg | @drawn] do
    own =
      for {use, used?} <- [
            clip: tag != :svg and Defs.clips(references(attrs), ctx.ids) != [],
            blend: blend(attrs) != nil,
            paint_state: paint_state(attrs) != <<>>,
            dash_offset: Paint.dash_offset(attr(attrs, :stroke_dashoffset)) != nil,
            effect: Defs.effect(attr(attrs, :filter), ctx.ids) != <<>>
          ],
          used?,
          do: use

    Enum.reduce(children, MapSet.new(own), &MapSet.union(uses(&1, ctx), &2))
  end

  defp uses(_element, _ctx), do: MapSet.new()

  defp references(attrs), do: %{clip_path: attr(attrs, :clip_path), mask: attr(attrs, :mask)}

  # -- elements ------------------------------------------------------------------------------

  # Each element's records, and `paints`, the stream's paints by index, with those it draws
  # added (D-218).
  #
  # A clipped or masked group or drawing element (spec/10 §4.3.18, D-211): in its own user
  # space, as SVG resolves a clip, `save`, its transform, each clip's shape and its `clip`
  # record, then its own records without the transform, `restore`.
  defp encode(%Element{tag: tag, attrs: attrs} = element, ctx, inherited, paints)
       when tag in [:g | @drawn] do
    case Defs.clips(references(attrs), ctx.ids) do
      [] ->
        draw(element, ctx, inherited, paints)

      clips ->
        bare = %{element | attrs: Map.drop(attrs, [:transform, :clip_path, :"clip-path", :mask])}
        {records, paints} = draw(bare, ctx, inherited, paints)

        {IO.iodata_to_binary([
           <<Binary.op(:save)>>,
           transform_record(Map.get(attrs, :transform)),
           for {keep, shape} <- clips do
             [geometry(shape, ctx.precision), <<Binary.op(:clip), keep(keep)>>]
           end,
           records,
           <<Binary.op(:restore)>>
         ]), paints}
    end
  end

  defp encode(element, ctx, inherited, paints), do: draw(element, ctx, inherited, paints)

  defp keep(:inside), do: 0x01
  defp keep(:outside), do: 0x02

  # `inherited` is what the groups above pass on: their presentation attributes under the
  # names of `@inherited`, the nearest group's value for each, and `:group_opacity`, the
  # product of their opacities.
  defp draw(%Element{tag: tag, attrs: attrs, children: children}, ctx, inherited, paints)
       when tag in [:svg, :g] and is_map(attrs) and is_list(children) do
    own = presentation(attrs)
    effective = Map.merge(inherited, own)
    opacity = group_opacity(attrs, inherited)
    passed = if opacity, do: Map.put(effective, :group_opacity, opacity), else: effective

    # A root draws nothing of its own transform: its `viewBox` places it.
    transform =
      case {tag, Map.get(attrs, :transform)} do
        {:g, transform} when transform != nil -> transform_record(transform)
        _root_or_none -> <<>>
      end

    # The group's state, which its children draw in: what it sets, combined with what it
    # inherits (a fill-opacity over an inherited fill), its effect, its cap, join and dash,
    # and its blend.
    state =
      IO.iodata_to_binary([
        transform,
        group_style(own, effective, opacity),
        Defs.effect(attr(attrs, :filter), ctx.ids),
        paint_state(attrs),
        blend_record(attrs)
      ])

    {child_data, paints} = Enum.map_reduce(children, paints, &encode(&1, ctx, passed, &2))
    child_data = IO.iodata_to_binary(child_data)

    case state do
      <<>> when not is_map_key(attrs, :transform) or tag == :svg ->
        {child_data, paints}

      state ->
        {<<Binary.op(:save), state::binary, child_data::binary, Binary.op(:restore)>>, paints}
    end
  end

  defp draw(%Element{tag: :rect, attrs: attrs} = element, ctx, inherited, paints)
       when is_map(attrs),
       do: leaf(element, ctx, inherited, rect_record(attrs), &draws/1, paints)

  defp draw(%Element{tag: :circle, attrs: attrs} = element, ctx, inherited, paints)
       when is_map(attrs),
       do: leaf(element, ctx, inherited, circle_record(attrs), &draws/1, paints)

  # A path, an ellipse, a polygon and a polyline are drawn as the commands they are
  # (visualize #825): one that makes no commands draws nothing.
  defp draw(%Element{tag: tag, attrs: attrs} = element, ctx, inherited, paints)
       when tag in [:path, :ellipse, :polygon, :polyline] and is_map(attrs) do
    case commands(element) do
      [] ->
        {<<>>, paints}

      commands ->
        geometry = Binary.path_record(commands, ctx.precision)
        leaf(element, ctx, inherited, geometry, &draws/1, paints)
    end
  end

  # A move and a line, stroked where its effective stroke is present and never filled: a
  # line has no area, and SVG's stroke is `none` until one is set (visualize #757).
  defp draw(%Element{tag: :line, attrs: attrs} = element, ctx, inherited, paints)
       when is_map(attrs) do
    [x1, y1, x2, y2] = numbers(attrs, [:x1, :y1, :x2, :y2])
    geometry = Binary.path_record([{:M, x1, y1}, {:L, x2, y2}], ctx.precision)

    draws = fn effective ->
      if has_color?(effective[:stroke]), do: [<<Binary.op(:stroke)>>], else: []
    end

    leaf(element, ctx, inherited, geometry, draws, paints)
  end

  # Text is not drawn by the binary stream (spec/10 §4.6), and any other tag draws nothing.
  defp draw(_element, _ctx, _inherited, paints), do: {<<>>, paints}

  defp rect_record(attrs) do
    [x, y, w, h] = numbers(attrs, [:x, :y, :width, :height])

    <<Binary.op(:rects), 1::little-32, x::little-float-64, y::little-float-64, w::little-float-64,
      h::little-float-64>>
  end

  defp circle_record(attrs) do
    [cx, cy, r] = numbers(attrs, [:cx, :cy, :r])

    <<Binary.op(:circles), 1::little-32, cx::little-float-64, cy::little-float-64,
      r::little-float-64>>
  end

  # Geometry attributes as floats, each that is absent or does not read `0`, SVG's initial
  # value.
  defp numbers(attrs, keys), do: for(key <- keys, do: number(Map.get(attrs, key)) || 0.0)

  # A clip's shape, its geometry record alone (spec/10 §4.3.18): what it would be drawn with.
  defp geometry(%Element{tag: :rect, attrs: attrs}, _precision), do: rect_record(attrs)
  defp geometry(%Element{tag: :circle, attrs: attrs}, _precision), do: circle_record(attrs)

  defp geometry(%Element{} = shape, precision),
    do: Binary.path_record(commands(shape), precision)

  # The commands of a shape drawn as a path: a path's `d`; an ellipse's four cubic
  # quarter-arcs, as the scene encoder writes one (spec/10 §4.4); a polyline's move and
  # lines, and a polygon's, closed. An ellipse without a positive radius, or a list of
  # points without one whole pair, makes none, as SVG renders none.
  defp commands(%Element{tag: :path, attrs: attrs}), do: path_commands(Map.get(attrs, :d))

  defp commands(%Element{tag: :ellipse, attrs: attrs}) do
    [cx, cy, rx, ry] = numbers(attrs, [:cx, :cy, :rx, :ry])
    if rx > 0 and ry > 0, do: Binary.ellipse_path(cx, cy, rx, ry).commands, else: []
  end

  defp commands(%Element{tag: tag, attrs: attrs}) when tag in [:polyline, :polygon] do
    case points(Map.get(attrs, :points)) do
      [] ->
        []

      [{x, y} | rest] ->
        close = if tag == :polygon, do: [:Z], else: []
        [{:M, x, y} | for({px, py} <- rest, do: {:L, px, py})] ++ close
    end
  end

  defp commands(_shape), do: []

  # A drawing element's records: its transform, its style, its effect, its paint state and
  # its blend, its geometry, its box where it draws a paint, and its draws (visualize #693,
  # D-211, D-218). The style carries what its own attributes set, each combined with what
  # the groups pass on; the draws are its effective attributes', its own over the groups'.
  #
  # A leaf that writes a transform, a style, an effect, a paint state or a blend writes all
  # its records inside `save` … `restore`, its transform first, so none outlives it on a
  # later sibling (visualize #744, #746, D-193). A leaf that writes none pays nothing.
  defp leaf(%Element{attrs: attrs} = element, ctx, inherited, geometry, draws, paints) do
    {effective, referenced} =
      inherited |> Map.merge(presentation(attrs)) |> resolve_paints(element, ctx)

    draws = draws.(effective)

    # A paint it does not draw, a line's fill, is no field and no paint of the stream.
    drawn = [fill: <<Binary.op(:fill)>>, stroke: <<Binary.op(:stroke)>>]

    effective =
      Enum.reduce(drawn, effective, fn {part, draw}, acc ->
        if is_struct(acc[part], IRPaint) and draw not in draws,
          do: Map.put(acc, part, :none),
          else: acc
      end)

    used = for part <- [:fill, :stroke], is_struct(effective[part], IRPaint), do: effective[part]
    paints = Enum.reduce(used, paints, &Map.put_new(&2, &1, map_size(&2)))
    box = if used == [], do: [], else: [Binary.box_record(bounds(element))]

    setup =
      IO.iodata_to_binary([
        transform_record(Map.get(attrs, :transform)),
        leaf_style(attrs, effective, draws, referenced, paints),
        Defs.effect(attr(attrs, :filter), ctx.ids),
        paint_state(attrs),
        blend_record(attrs)
      ])

    records =
      case setup do
        <<>> ->
          IO.iodata_to_binary([geometry | draws])

        setup ->
          IO.iodata_to_binary([
            <<Binary.op(:save)>>,
            setup,
            geometry,
            box,
            draws,
            <<Binary.op(:restore)>>
          ])
      end

    {records, paints}
  end

  # The effective fill and stroke with each `url(#…)` reference resolved (D-218): into its
  # paint, its opacities folded in; into the one color it paints, its opacity multiplied
  # into the paint's; or `:none`. And the parts that were references, which the element's
  # own style record writes whether its own attributes set them or a group's do, since a
  # paint is built over the box of the element it paints.
  defp resolve_paints(effective, %Element{attrs: attrs} = element, ctx) do
    opacity = Map.get(attrs, :opacity)
    box = fn -> bounds(element) end

    for {part, paint_opacity} <- [fill: :fill_opacity, stroke: :stroke_opacity],
        reduce: {effective, []} do
      {effective, referenced} ->
        alpha = alpha(effective[paint_opacity], opacity)

        case Defs.paint(effective[part], ctx.ids, box, alpha) do
          :color ->
            {effective, referenced}

          {:paint, paint} ->
            {Map.put(effective, part, paint), [part | referenced]}

          {:color, color, color_opacity} ->
            folded = opacity(effective[paint_opacity]) * opacity(color_opacity)

            {effective |> Map.put(part, color) |> Map.put(paint_opacity, folded),
             [part | referenced]}

          :none ->
            {Map.put(effective, part, :none), [part | referenced]}
        end
    end
  end

  # An element's tight bounding box in its own user units, what SVG's `objectBoundingBox`
  # is measured over (`Macaw.Draw.IR.Paint.bounds/1`): a path's, an ellipse's and a list
  # of points' by the geometry they are drawn with.
  defp bounds(%Element{tag: :rect, attrs: attrs}) do
    [x, y, w, h] = numbers(attrs, [:x, :y, :width, :height])
    IRPaint.bounds(IR.Element.rect(x, y, w, h))
  end

  defp bounds(%Element{tag: :circle, attrs: attrs}) do
    [cx, cy, r] = numbers(attrs, [:cx, :cy, :r])
    IRPaint.bounds(IR.Element.circle(cx, cy, r))
  end

  defp bounds(%Element{tag: :line, attrs: attrs}) do
    [x1, y1, x2, y2] = numbers(attrs, [:x1, :y1, :x2, :y2])
    {min(x1, x2), min(y1, y2), abs(x2 - x1), abs(y2 - y1)}
  end

  defp bounds(%Element{tag: :ellipse, attrs: attrs}) do
    [cx, cy, rx, ry] = numbers(attrs, [:cx, :cy, :rx, :ry])
    {cx - rx, cy - ry, 2 * rx, 2 * ry}
  end

  defp bounds(%Element{} = shape),
    do: IRPaint.bounds(%IR.Element{type: :path, path: %IR.Path{commands: commands(shape)}})

  # The `blend` record (spec/10 §4.3.19) of an element's blend, or `<<>>`: `normal` and a
  # word outside the fifteen write nothing, as on the scene encoder.
  defp blend_record(attrs) do
    case blend(attrs) do
      nil -> <<>>
      mode -> <<Binary.op(:blend), mode>>
    end
  end

  # `mix-blend-mode` as an attribute, else in the inline `style`, else the `mw-blend-<word>`
  # class the SVG renderer writes (spec/10 §3.3).
  defp blend(attrs) do
    word =
      attr(attrs, :mix_blend_mode) || Defs.inline_style(Map.get(attrs, :style), "mix-blend-mode") ||
        class_blend(Map.get(attrs, :class))

    Binary.blend_mode(word)
  end

  defp class_blend(class) when is_binary(class) do
    class
    |> String.split()
    |> Enum.find_value(fn
      "mw-blend-" <> word -> word
      _other -> nil
    end)
  end

  defp class_blend(classes) when is_list(classes),
    do: classes |> Enum.filter(&is_binary/1) |> Enum.join(" ") |> class_blend()

  defp class_blend(_none), do: nil

  # Version 3's `paint_state` record with the cap, the join and the dash an element's
  # attributes set, and version 5's dash offset (spec/10 §4.3.17): the opacities are folded
  # into the colors here, so its alpha bits are never set; `<<>>` when it sets none.
  defp paint_state(attrs) do
    Binary.paint_state(%{
      stroke_linecap: attr(attrs, :stroke_linecap),
      stroke_linejoin: attr(attrs, :stroke_linejoin),
      stroke_dasharray: attr(attrs, :stroke_dasharray),
      stroke_dashoffset: attr(attrs, :stroke_dashoffset)
    })
  end

  @hyphenated %{
    fill: :fill,
    stroke: :stroke,
    fill_opacity: :"fill-opacity",
    stroke_opacity: :"stroke-opacity",
    stroke_width: :"stroke-width",
    stroke_linecap: :"stroke-linecap",
    stroke_linejoin: :"stroke-linejoin",
    stroke_dasharray: :"stroke-dasharray",
    stroke_dashoffset: :"stroke-dashoffset",
    clip_path: :"clip-path",
    mask: :mask,
    filter: :filter,
    mix_blend_mode: :"mix-blend-mode",
    vector_effect: :"vector-effect"
  }

  # An attribute under its underscore name or its hyphenated one.
  defp attr(attrs, key), do: Map.get(attrs, key) || Map.get(attrs, Map.fetch!(@hyphenated, key))

  # The inherited presentation attributes an element sets, under their underscore names.
  defp presentation(attrs) do
    for key <- @inherited, value = attr(attrs, key), value != nil, into: %{}, do: {key, value}
  end

  # A group's opacity times the groups' above it, or nil when it sets none or one that does
  # not read: a group's opacity composites the group in SVG, and here it is its children's
  # global alpha, exact where they do not overlap (D-192).
  defp group_opacity(attrs, inherited) do
    case number(Map.get(attrs, :opacity)) do
      nil -> nil
      opacity -> opacity * Map.get(inherited, :group_opacity, 1.0)
    end
  end

  # A drawing element's style record: the fill where its own attributes touch the fill (its
  # color, its opacity, or the element's `opacity`), the stroke where they touch the stroke
  # (likewise), the width where it sets one. Each color is the effective one at the
  # effective paint opacity times the element's `opacity`, as SVG multiplies them
  # (visualize #742). An element that strokes with `vector-effect="non-scaling-stroke"`
  # writes its effective width, `1` where none is set, with bit 4 (D-211).
  #
  # A fill or a stroke that was a `url(#…)` reference is always its own field: its paint by
  # index (bit 5 or 6), or the color it resolved to (D-218).
  defp leaf_style(attrs, effective, draws, referenced, paints) do
    opacity = Map.get(attrs, :opacity)

    touched? = fn [part | _] = keys ->
      touches?(attrs, keys) or opacity != nil or part in referenced
    end

    width =
      if non_scaling?(attrs) and <<Binary.op(:stroke)>> in draws,
        do: {:non_scaling, effective[:stroke_width] || 1},
        else: attr(attrs, :stroke_width)

    style_record(
      touched?.([:fill, :fill_opacity]),
      {effective[:fill], alpha(effective[:fill_opacity], opacity)},
      touched?.([:stroke, :stroke_opacity]),
      {effective[:stroke], alpha(effective[:stroke_opacity], opacity)},
      width,
      nil,
      paints
    )
  end

  defp non_scaling?(attrs),
    do: attr(attrs, :vector_effect) in ["non-scaling-stroke", :non_scaling_stroke]

  # A group's style record: as a leaf's, over what the group sets, and its opacity as the
  # record's global alpha (bit 3), the groups' above it multiplied in. A `url(#…)` paint is
  # no field of a group's: each child it passes to writes its own (D-218).
  defp group_style(own, effective, opacity) do
    style_record(
      touches?(own, [:fill, :fill_opacity]) and not Defs.reference?(effective[:fill]),
      {effective[:fill], opacity(effective[:fill_opacity])},
      touches?(own, [:stroke, :stroke_opacity]) and not Defs.reference?(effective[:stroke]),
      {effective[:stroke], opacity(effective[:stroke_opacity])},
      own[:stroke_width],
      opacity,
      %{}
    )
  end

  defp touches?(attrs, keys), do: Enum.any?(keys, &(attr(attrs, &1) != nil))

  # A paint's opacity times the element's, `1.0` for either that is absent.
  defp alpha(paint, element), do: opacity(paint) * opacity(element)

  # An opacity as a float, `1.0` where it is absent or does not read.
  defp opacity(value), do: number(value) || 1.0

  # The style record (spec/10 §4.3.5) with the fields given, `<<>>` when it sets none: a
  # fill or a stroke whose color is absent or `none` sets no field, and one that is a paint
  # its index among `paints` (bits 5 and 6, D-218).
  defp style_record(
         fill?,
         {fill, fill_alpha},
         stroke?,
         {stroke, stroke_alpha},
         width,
         alpha,
         paints
       ) do
    {width, non_scaling?} =
      case width do
        {:non_scaling, w} -> {number(w), true}
        w -> {number(w), false}
      end

    fields = [
      {0x01, fill? and color?(fill) and rgba(fill, fill_alpha)},
      {0x02, stroke? and color?(stroke) and rgba(stroke, stroke_alpha)},
      {0x04, width != nil and Binary.f32s([width])},
      {0x08, alpha != nil and Binary.f32s([alpha])},
      {0x10, non_scaling? and width != nil and <<>>},
      {0x20, fill? and is_struct(fill, IRPaint) and <<Map.fetch!(paints, fill)::little-16>>},
      {0x40, stroke? and is_struct(stroke, IRPaint) and <<Map.fetch!(paints, stroke)::little-16>>}
    ]

    case for {bit, bytes} <- fields, is_binary(bytes), do: {bit, bytes} do
      [] ->
        <<>>

      set ->
        flags = Enum.reduce(set, 0, fn {bit, _}, acc -> acc ||| bit end)
        IO.iodata_to_binary([<<Binary.op(:style), flags>> | Enum.map(set, &elem(&1, 1))])
    end
  end

  # A color's bytes at an opacity, as the scene encoder reads a color (spec/10 §4.4): a term
  # from its channels, text by `Macaw.Layers.Color.parse/1`, an atom by its name; one that
  # does not read is black at the opacity.
  defp rgba(color, opacity) when is_atom(color), do: rgba(Atom.to_string(color), opacity)

  defp rgba(color, opacity) do
    {r, g, b, a} = Paint.rgba(color, opacity)
    <<r, g, b, a>>
  end

  defp color?(paint), do: has_color?(paint) and not is_struct(paint, IRPaint)

  defp has_color?(nil), do: false
  defp has_color?(:none), do: false
  defp has_color?("none"), do: false
  defp has_color?(_color), do: true

  # The draws of an element's effective attributes: a fill where it has a fill and a stroke
  # where it has a stroke. A missing fill is not filled, as on every canvas (D-122), where
  # SVG's initial value would paint it black.
  defp draws(effective) do
    for {paint, name} <- [fill: :fill, stroke: :stroke],
        has_color?(effective[paint]),
        do: <<Binary.op(name)>>
  end

  # -- transforms ------------------------------------------------------------------------------

  # The `transform` attribute as SVG reads it (visualize #746): the whole list, each
  # operation into its `Macaw.Draw.IR.Transform` operation, written as the scene encoder
  # writes a transform. A list in error is ignored, as SVG ignores it, and so is an empty
  # one; a transform term is written as it is.
  defp transform_record(transform) when is_binary(transform) do
    case transform(transform) do
      {:ok, transform} -> Binary.transform(transform)
      :error -> <<>>
    end
  end

  defp transform_record(%Transform{operations: ops} = transform) when is_list(ops) do
    if Transform.bad_operations(ops) == [], do: Binary.transform(transform), else: <<>>
  end

  defp transform_record(_absent), do: <<>>

  @doc false
  # A transform list as SVG reads it (above), an element's, a gradient's or a pattern's
  # (D-218), or `:error` for one in error.
  @spec transform(String.t()) :: {:ok, Transform.t()} | :error
  def transform(string) when is_binary(string) do
    with {:ok, ops} <- transform_operations(string, []), do: {:ok, %Transform{operations: ops}}
  end

  @transform_op ~r/\A[\s,]*(matrix|translate|scale|rotate|skewX|skewY)\s*\(([^)]*)\)/
  @number ~r/\A[+-]?(?:\d+\.?\d*|\.\d+)(?:[eE][+-]?\d+)?/
  @separator ~r/\A\s*,?\s*/

  defp transform_operations(str, acc) do
    case {String.trim(str), Regex.run(@transform_op, str)} do
      {"", _} ->
        {:ok, Enum.reverse(acc)}

      {_, [whole, name, args]} ->
        with {:ok, numbers} <- transform_numbers(String.trim(args), []),
             {:ok, op} <- transform_operation(name, numbers) do
          transform_operations(binary_slice(str, byte_size(whole)..-1//1), [op | acc])
        end

      {_, nil} ->
        :error
    end
  end

  # The numbers of one operation, separated by commas or whitespace.
  defp transform_numbers("", acc), do: {:ok, Enum.reverse(acc)}

  defp transform_numbers(str, acc) do
    case next_number(str) do
      {n, rest} -> transform_numbers(rest, [n | acc])
      nil -> :error
    end
  end

  defp transform_operation("matrix", [a, b, c, d, e, f]), do: {:ok, {:matrix, a, b, c, d, e, f}}
  defp transform_operation("translate", [x]), do: {:ok, {:translate, x, 0.0}}
  defp transform_operation("translate", [x, y]), do: {:ok, {:translate, x, y}}
  defp transform_operation("scale", [s]), do: {:ok, {:scale, s, s}}
  defp transform_operation("scale", [sx, sy]), do: {:ok, {:scale, sx, sy}}
  defp transform_operation("rotate", [a]), do: {:ok, {:rotate, a}}
  defp transform_operation("rotate", [a, cx, cy]), do: {:ok, {:rotate, a, cx, cy}}
  defp transform_operation("skewX", [a]), do: {:ok, {:skew_x, a}}
  defp transform_operation("skewY", [a]), do: {:ok, {:skew_y, a}}
  defp transform_operation(_name, _numbers), do: :error

  # The number that begins `str` and what follows it past one separator, or nil.
  defp next_number(str) do
    case Regex.run(@number, str) do
      [number] ->
        rest = binary_slice(str, byte_size(number)..-1//1)
        {read(number), Regex.replace(@separator, rest, "")}

      nil ->
        nil
    end
  end

  # `Float.parse/1` wants a digit before the point: `.5` and `-.5` read as `0.5`, `-0.5`.
  defp read(number) do
    {n, _} = number |> String.replace(~r/\A([+-]?)\./, "\\g{1}0.") |> Float.parse()
    n
  end

  @doc false
  # A number as a float: a number, or a string that reads whole as one (`.5`, `1e3`);
  # `nil` for anything else, which is written as absent.
  @spec number(term()) :: float() | nil
  def number(n) when is_number(n), do: n * 1.0

  def number(text) when is_binary(text) do
    trimmed = String.trim(text)

    case Regex.run(@number, trimmed) do
      [^trimmed] -> read(trimmed)
      _other -> nil
    end
  end

  def number(_other), do: nil

  # -- path data -------------------------------------------------------------------------------

  # The arity of each path command the stream draws; `S s T t` and any other letter end the
  # parse, as does a number that does not read, SVG drawing the path up to its error.
  @arity %{"M" => 2, "L" => 2, "H" => 1, "V" => 1, "C" => 6, "Q" => 4, "A" => 7, "Z" => 0}
         |> Enum.flat_map(fn {letter, n} -> [{letter, n}, {String.downcase(letter), n}] end)
         |> Map.new()

  @letters Map.new(Map.keys(@arity), &{&1, String.to_atom(&1)})

  defp path_commands(d) when is_binary(d), do: d |> path_data(nil, []) |> Enum.reverse()
  defp path_commands(_absent), do: []

  defp path_data(str, implicit, acc) do
    str = Regex.replace(~r/\A[\s,]*/, str, "")

    case str do
      "" ->
        acc

      <<letter::binary-size(1), rest::binary>> when is_map_key(@arity, letter) ->
        if acc == [] and letter not in ["M", "m"],
          do: acc,
          else: path_command(letter, rest, acc)

      _number ->
        if implicit, do: path_command(implicit, str, acc), else: acc
    end
  end

  # A close is one record whichever its case.
  defp path_command(letter, rest, acc) when letter in ["Z", "z"],
    do: path_data(rest, nil, [:Z | acc])

  defp path_command(letter, rest, acc) do
    case take_numbers(rest, Map.fetch!(@arity, letter), []) do
      {:ok, numbers, rest} ->
        command = path_tuple(letter, numbers)
        path_data(rest, implicit(letter), [command | acc])

      :error ->
        acc
    end
  end

  # After a move its further pairs are lines, after any other command the same command.
  defp implicit("M"), do: "L"
  defp implicit("m"), do: "l"
  defp implicit(letter), do: letter

  defp take_numbers(rest, 0, acc), do: {:ok, Enum.reverse(acc), rest}

  defp take_numbers(str, n, acc) do
    case next_number(Regex.replace(~r/\A[\s,]*/, str, "")) do
      {number, rest} -> take_numbers(rest, n - 1, [number | acc])
      nil -> :error
    end
  end

  defp path_tuple(letter, [rx, ry, rotation, large, sweep, x, y]) when letter in ["A", "a"],
    do: {Map.fetch!(@letters, letter), rx, ry, rotation, flag(large), flag(sweep), x, y}

  defp path_tuple(letter, numbers), do: List.to_tuple([Map.fetch!(@letters, letter) | numbers])

  defp flag(n) when n == 0, do: 0
  defp flag(_n), do: 1

  # A `points` list: a string of numbers, separated by commas or whitespace and paired in
  # order, an odd last one dropped as SVG drops it; or a list of `{x, y}`. A string that
  # does not read is drawn up to its error, a pair that does not read ends the list.
  defp points(points) when is_list(points) do
    points
    |> Enum.map(fn
      {x, y} -> {number(x), number(y)}
      _other -> {nil, nil}
    end)
    |> Enum.take_while(fn {x, y} -> is_float(x) and is_float(y) end)
  end

  defp points(points) when is_binary(points) do
    points
    |> String.trim()
    |> point_numbers([])
    |> Enum.chunk_every(2, 2, :discard)
    |> Enum.map(fn [x, y] -> {x, y} end)
  end

  defp points(_absent), do: []

  defp point_numbers("", acc), do: Enum.reverse(acc)

  defp point_numbers(str, acc) do
    case next_number(str) do
      {n, rest} -> point_numbers(rest, [n | acc])
      nil -> Enum.reverse(acc)
    end
  end
end
