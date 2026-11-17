defmodule Macaw.Frame.Test.SceneTable do
  @moduledoc """
  The totality table of spec/10's scene and renderers (spec/06 §1.2, spec/10 §2.5): each
  public function with a valid argument list and, per position, the type it takes:
  `{type, path}` where a term of another type is a fault at `path`, or `:any` for a
  position that takes every term. `Macaw.Draw.TotalityTest` runs it beside spec/06's and
  spec/07's; `wrong/1` generates the terms of the wrong type its kinds name.
  """

  alias Macaw.Draw.IR.{Element, Motion, Paint, Path, Transform}
  alias Macaw.Frame.Test.Generators

  @doc "The table's rows: `{module, function, [{valid, type}]}`."
  def table, do: element() ++ path() ++ transform() ++ paint() ++ motion() ++ render()

  @doc "The dispatch and the SVG renderer's rows (spec/10 §2, §3)."
  def render do
    alias Macaw.Draw.Render
    alias Macaw.Draw.Render.SVG
    scene = {Element.circle(0, 0, 1), {:scene, []}}

    [
      {Render, :render, [scene, {:svg, :any}, {[], {:list, [2]}}]},
      {Render, :to_string, [scene, {:svg, :any}, {[], {:list, [2]}}]},
      {Render, :path_data, [{Path.new(), {:path, []}}, {:svg, :any}]},
      {Render, :format_fault, [{{[], {:missing_attr, :r}}, :any}]},
      {SVG, :render_node, [el(0), {[], {:list, [1]}}]},
      {Macaw.Draw.Render.Canvas, :render_node, [el(0), {[], {:list, [1]}}]},
      {Macaw.Draw.Render.Canvas, :render_path, [{Path.new(), {:path, []}}, {[], {:list, [1]}}]},
      {Macaw.Draw.Render.Canvas, :render_scene, [{[], {:list, []}}, {[], {:list, [1]}}]},
      {Macaw.Draw.Render.Canvas, :json, [{[], {:list, []}}]},
      {Macaw.Draw.Render.Canvas, :path_data, [{Path.new(), {:path, []}}]},
      {Macaw.Draw.Render.Segments, :svg, [el(0), {%{}, {:map, [1]}}]},
      {Macaw.Draw.Render.Segments, :json, [el(0), {%{}, {:map, [1]}}]},
      {Macaw.Draw.Render.Segments, :binary, [el(0), {%{}, {:map, [1]}}]},
      {Macaw.Draw.Render.Segments, :text, [{[], {:list, []}}, {:svg, :any}]},
      {Macaw.Draw.Render.Segments, :base64, [{[], {:list, []}}]},
      {Macaw.Draw.Render.Segments, :to_base64, [{<<>>, {:string, []}}]},
      {Macaw.Draw.Render.Incremental, :scroll_mode,
       [{{0, 0}, {:size, []}}, {{1, 1}, {:size, [1]}}]},
      {Macaw.Draw.Render.Incremental, :exposed_regions,
       [{{0, 0}, {:size, []}}, {{1, 1}, {:size, [1]}}]},
      {Macaw.Draw.Render.Incremental, :filter_to_regions,
       [{{[], []}, {:size, []}}, {[], {:list, [1]}}]},
      {Macaw.Draw.Render.Incremental, :encode_incremental,
       [{{1, 0}, {:size, []}}, {{9, 9}, {:size, [1]}}, {[], {:list, [2]}}, {[], {:list, [3]}}]},
      {Macaw.Draw.Render.Incremental, :encode_full_redraw, [el(0), {{1, 1}, {:size, [1]}}]},
      {Macaw.Draw.Render.Incremental, :stale_regions,
       [{{1, 0}, {:size, []}}, {{9, 9}, {:size, [1]}}, {nil, :any}]},
      {Macaw.Draw.Render.Binary, :encode, [el(0), {[], {:list, [1]}}]},
      {Macaw.Draw.Render.Binary, :encode_path, [{Path.new(), {:path, []}}, {[], {:list, [1]}}]},
      {Macaw.Draw.Render.Binary, :render_node, [el(0), {[], {:list, [1]}}]},
      {Macaw.Draw.Render.Binary, :render_path, [{Path.new(), {:path, []}}, {[], {:list, [1]}}]},
      {Macaw.Draw.Render.Binary, :render_scene, [{[], {:list, []}}, {[], {:list, [1]}}]},
      {Macaw.Draw.Render.Binary.Decoder, :decode, [{<<>>, {:string, []}}, {[], {:list, [1]}}]},
      {Macaw.Draw.Render.Binary.Decoder, :decode_path, [{<<>>, {:string, []}}]},
      {Macaw.Draw.Render.Binary.SVG, :encode_tree,
       [{%Macaw.Draw.SVG.Element{tag: :rect}, {:element, []}}, {:f32, :any}]},
      {SVG, :render_path, [{Path.new(), {:path, []}}, {[], {:list, [1]}}]},
      {SVG, :render_scene, [{[], {:list, []}}, {[], {:list, [1]}}]},
      {SVG, :wrap_root, [{"", :any}, {[], {:list, [1]}}]},
      {SVG, :style_to_attrs, [{%{}, {:map, []}}]},
      {SVG, :points, [{[{0, 0}], {:points, []}}]},
      {SVG, :blend_class, [{:multiply, :any}]},
      {SVG, :effect_id, [{:shadow, :any}, {3, :any}, {nil, :any}, {nil, :any}]},
      {Macaw.Draw.Render.Motion, :sheet, [{[], {:list, []}}]},
      {Macaw.Draw.Render.Motion, :classes, [{%{}, {:map, []}}]},
      {Macaw.Draw.Render.Motion, :class, [{{:enter, %{}}, {:part, []}}]},
      {Macaw.Draw.Render.Motion, :identifier?, [{"a", :any}]},
      {Macaw.Draw.Render.Fonts, :new, [{[], {:list, []}}]},
      {Macaw.Draw.Render.Fonts, :faults, [{Macaw.Draw.Render.Fonts.default(), :any}]},
      {Macaw.Draw.Render.Fonts, :flags, [{Macaw.Draw.Render.Fonts.default(), {:fonts, []}}]},
      {Macaw.Draw.Render.Raster, :to_png, [{"<svg/>", :any}, {[], :any}]},
      {Macaw.Draw.Render.Raster, :to_png, [{"<svg/>", :any}, {[], :any}, {false, :any}]}
    ]
  end

  defp n(i), do: {0, {:number, if(i == 0, do: [], else: [i])}}
  defp style(i), do: {%{}, {:map, [i]}}
  defp el(i), do: {Element.rect(0, 0, 1, 1), {:element, if(i == 0, do: [], else: [i])}}

  defp element do
    [
      {Element, :new, [{:group, {:atom, []}}, {[], {:list, [1]}}]},
      {Element, :rect, [n(0), n(1), n(2), n(3), style(4)]},
      {Element, :circle, [n(0), n(1), n(2), style(3)]},
      {Element, :ellipse, [n(0), n(1), n(2), n(3), style(4)]},
      {Element, :line, [n(0), n(1), n(2), n(3), style(4)]},
      {Element, :polyline, [{[{0, 0}], {:points, []}}, style(1)]},
      {Element, :polygon, [{[{0, 0}], {:points, []}}, style(1)]},
      {Element, :text, [{"a", {:string, []}}, {[], {:list, [1]}}]},
      {Element, :text, [{"a", {:string, []}}, n(1), n(2), style(3)]},
      {Element, :tspan, [{"a", {:string, []}}, {%{}, {:map, [1]}}]},
      {Element, :image, [{"/t.png", {:string, []}}, n(1), n(2), n(3), n(4), style(5)]},
      {Element, :defs, [{[], {:list, []}}]},
      {Element, :clip_path, [{"c", {:string, []}}, {[], {:list, [1]}}]},
      {Element, :linear_gradient, [{"g", {:string, []}}, {[], {:list, [1]}}]},
      {Element, :radial_gradient, [{"g", {:string, []}}, {[], {:list, [1]}}]},
      {Element, :stop, [{0.5, {:offset, []}}, {"#000", :any}, {[], {:list, [2]}}]},
      {Element, :filter, [{"f", {:string, []}}, {[], {:list, [1]}}]},
      {Element, :drop_shadow, [n(0), n(1), n(2)]},
      {Element, :drop_shadow, [n(0), n(1), n(2), {"#000", :any}]},
      {Element, :gaussian_blur, [n(0)]},
      {Element, :title, [{"t", {:string, []}}]},
      {Element, :desc, [{"d", {:string, []}}]},
      {Element, :root, [n(0), n(1), {[], {:list, [2]}}]},
      {Element, :clip, [el(0), el(1), {:inside, {:keep, [2]}}]},
      {Element, :put_attr, [el(0), {"data-x", {:key, [1]}}, {1, :any}]},
      {Element, :set_attrs, [el(0), {%{}, {:map, [1]}}]},
      {Element, :set_style, [el(0), {%{}, {:map, [1]}}]},
      {Element, :set_transform, [el(0), {Transform.translate(1, 1), {:transform, [1]}}]},
      {Element, :translate, [el(0), n(1), n(2)]},
      {Element, :prepend, [el(0), {[], {:list, [1]}}]},
      {Element, :set_content, [el(0), {"a", {:string, [1]}}]},
      {Element, :translate_group, [{[], {:child, []}}, n(1), n(2)]},
      {Element, :datum, [el(0), {[], {:fields, [1]}}, {%{}, {:map, [2]}}]},
      {Element, :text?, [{1, :any}]},
      {Element, :fills?, [el(0), {%{}, {:map, [1]}}]},
      {Element, :strokes?, [el(0), {%{}, {:map, [1]}}]},
      {Element, :stroke_first?, [el(0), {%{}, {:map, [1]}}]},
      {Element, :font, [el(0), {%{}, {:map, [1]}}]},
      {Element, :font_size, [el(0), {%{}, {:map, [1]}}]}
    ]
  end

  defp path do
    p = {Path.new(), {:path, []}}

    builders =
      for {fun, arity} <- [
            move_to_rel: 2,
            line_to_rel: 2,
            horizontal_to_rel: 1,
            vertical_to_rel: 1,
            curve_to_rel: 6,
            smooth_curve_to: 4,
            smooth_curve_to_rel: 4,
            quad_to: 4,
            quad_to_rel: 4,
            smooth_quad_to: 2,
            smooth_quad_to_rel: 2
          ],
          do: {Path, fun, [p | Enum.map(1..arity, &n/1)]}

    builders ++
      [
        {Path, :arc_to_rel,
         [p, n(1), n(2), n(3), {0, {:flag, [4]}}, {1, {:flag, [5]}}, n(6), n(7)]},
        {Path, :empty?, [p]},
        {Path, :command_count, [p]},
        {Path, :concat, [{[], {:list, []}}]},
        {Path, :append, [p, {Path.new(), {:path, [1]}}]},
        {Path, :transform, [p, {{1, 0, 0, 1, 0, 0}, {:matrix_or_transform, [1]}}]},
        {Path, :expand_smooth, [p]},
        {Path, :absolute, [p]}
      ]
  end

  defp transform do
    t = {Transform.new(), {:transform, []}}
    m = {1, 0, 0, 1, 0, 0}

    [
      {Transform, :translate, [t, n(1), n(2)]},
      {Transform, :rotate, [n(0)]},
      {Transform, :rotate, [t, n(1)]},
      {Transform, :rotate, [t, n(1), n(2), n(3)]},
      {Transform, :scale, [n(0)]},
      {Transform, :scale, [{1, {:number_or_transform, []}}, n(1)]},
      {Transform, :scale, [t, n(1), n(2)]},
      {Transform, :skew_x, [t, n(1)]},
      {Transform, :skew_y, [t, n(1)]},
      {Transform, :matrix, [t | Enum.map(1..6, &n/1)]},
      {Transform, :empty?, [t]},
      {Transform, :concat, [t, {Transform.new(), {:transform, [1]}}]},
      {Transform, :to_matrix, [t]},
      {Transform, :multiply, [{m, {:matrix, []}}, {m, {:matrix, [1]}}]},
      {Transform, :apply_matrix, [{m, {:matrix, []}}, {{0, 0}, {:point, [1]}}]},
      {Transform, :to_string, [t]}
    ]
  end

  defp paint do
    paint = %Paint{id: "p", type: :linear, geometry: %{x1: 0, y1: 0, x2: 1, y2: 0}}

    [
      {Paint, :url, [{paint, {:paint, []}}]},
      {Paint, :definition, [{paint, {:paint, []}}]},
      {Paint, :bounds, [el(0)]}
    ]
  end

  defp motion do
    exit = %{name: :fade, duration: 300, easing: :linear}

    [
      {Motion, :samples, [{:linear, {:easing, []}}]},
      {Motion, :css_easing, [{:linear, {:easing, []}}]},
      {Motion, :css_properties, [{:fill, {:easing, []}}]},
      {Motion, :css_transition, [{[], {:list, []}}]},
      {Motion, :oklch, [{"#fff", :any}]},
      {Motion, :span, [{"id", {:string, []}}, el(1), {%{}, {:map, [2]}}]},
      {Motion, :exit_attribute, [{exit, {:map, []}}, el(1)]},
      {Motion, :keyframes, [{:pulse, :any}]},
      {Motion, :css_keyframes, [{:pulse, :any}]},
      {Motion, :css_animation, [{%{}, {:map, []}}]},
      {Motion, :transitions, [{[], {:list, []}}]},
      {Motion, :json, [{[], :any}]}
    ]
  end

  @doc "Terms of the wrong type for the kinds this table names."
  def wrong(:points),
    do: StreamData.filter(Generators.any(), &(not (is_list(&1) or is_binary(&1))))

  def wrong(:offset),
    do: StreamData.filter(Generators.any(), &(not (is_number(&1) or is_binary(&1))))

  def wrong(:keep), do: StreamData.filter(Generators.any(), &(&1 not in [:inside, :outside]))

  def wrong(:fields),
    do: StreamData.filter(Generators.any(), &(not (is_map(&1) or is_list(&1))))

  def wrong(:transform), do: StreamData.filter(Generators.any(), &(not is_struct(&1, Transform)))

  def wrong(:number_or_transform),
    do: StreamData.filter(Generators.any(), &(not (is_number(&1) or is_struct(&1, Transform))))

  def wrong(:matrix), do: StreamData.filter(Generators.any(), &(not matrix?(&1)))

  def wrong(:matrix_or_transform),
    do: StreamData.filter(Generators.any(), &(not (matrix?(&1) or is_struct(&1, Transform))))

  def wrong(:paint), do: StreamData.filter(Generators.any(), &(not is_struct(&1, Paint)))

  def wrong(:easing),
    do: StreamData.filter(Generators.any(), &(not (is_atom(&1) or is_binary(&1))))

  def wrong(:scene),
    do:
      StreamData.filter(
        Generators.any(),
        &(not (is_list(&1) or is_struct(&1, Element) or is_struct(&1, Path)))
      )

  def wrong(:part),
    do:
      StreamData.filter(
        Generators.any(),
        &(not match?({kind, _} when kind in [:transition, :animation, :enter], &1))
      )

  def wrong(:fonts),
    do: StreamData.filter(Generators.any(), &(not is_struct(&1, Macaw.Draw.Render.Fonts)))

  def wrong(_kind), do: nil

  defp matrix?({a, b, c, d, e, f}), do: Enum.all?([a, b, c, d, e, f], &is_number/1)
  defp matrix?(_term), do: false
end
