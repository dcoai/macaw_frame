defmodule Macaw.Draw.IR.SceneTest do
  # The scene (spec/10 §1): nodes, paths, transforms, paints and motion values, from
  # visualize's test/visualize/ir/*_test.exs (element_datum, format_number, path_build,
  # path_transform, paint) and the hints of spec/10 §1 that need no renderer.
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Macaw.Draw.{Ease, Render}
  alias Macaw.Draw.IR.{Element, Motion, Paint, Path, Transform}
  alias Macaw.Frame.Test.{Generators, Work}

  doctest Element
  doctest Path
  doctest Transform
  doctest Paint
  doctest Motion

  # rendering-scene-root
  @tag verifies: ["spec/10-rendering.md#rendering-scene-root"]
  test "root/3 names the drawing by aria-label and never by a title child; a description is a desc named by aria-describedby; hidden sets aria-hidden; responsive adds a class and no style attribute",
    do: rendering_scene_root()

  defp rendering_scene_root do
    root = Element.root(300, 150, title: "Sales", description: "Sales by month")
    assert root.attrs.aria_label == "Sales"
    assert root.attrs.width == 300 and root.attrs.height == 150
    assert root.attrs.view_box == "0 0 300 150"
    assert root.attrs.role == "img"
    refute Enum.any?(root.children, &(&1.type == :title))
    assert [%Element{type: :desc, content: "Sales by month", attrs: %{id: id}}] = root.children
    assert root.attrs.aria_describedby == id
    assert id == root.attrs.id <> "-desc"
    assert String.starts_with?(root.attrs.id, "mw-")
    refute Map.has_key?(root.attrs, "aria-labelledby")

    # A description alone names the root by aria-labelledby.
    alone = Element.root(10, 10, description: "Only")
    assert alone.attrs["aria-labelledby"] == alone.attrs.id <> "-desc"
    refute Map.has_key?(alone.attrs, :aria_describedby)
    refute Map.has_key?(alone.attrs, :aria_label)

    # Equal texts share ids, different ones do not; an id given is the root's.
    assert Element.root(1, 1, title: "A").attrs.id == Element.root(2, 2, title: "A").attrs.id
    refute Element.root(1, 1, title: "A").attrs.id == Element.root(1, 1, title: "B").attrs.id
    assert Element.root(1, 1, title: "A", id: "frame-1").attrs.id == "frame-1"
    assert Element.root(1, 1).attrs |> Map.has_key?(:id) == false

    assert Element.root(1, 1, hidden: true).attrs.aria_hidden == "true"
    refute Map.has_key?(Element.root(1, 1).attrs, :aria_hidden)

    responsive = Element.root(1, 1, responsive: true, class: "chart")
    assert responsive.attrs.class == "chart mw-frame-responsive"
    assert responsive.attrs.preserve_aspect_ratio == "xMidYMid meet"
    refute Map.has_key?(responsive.attrs, :style)
    assert responsive.style == %{}
    {:ok, svg} = Render.to_string(responsive)
    refute svg =~ ~r/\sstyle=/
    assert svg =~ ~s(class="chart mw-frame-responsive")
  end

  # rendering-scene-datum
  @tag verifies: ["spec/10-rendering.md#rendering-scene-datum"]
  test "datum/3 writes the field list in order, one attribute per non-nil field with underscores as hyphens, and a named attribute only for fields with a display name",
    do: rendering_scene_datum()

  defp rendering_scene_datum do
    attrs =
      Element.circle(1, 2, 3)
      |> Element.datum([zone: "north", big_value: 4, gap: nil], %{zone: "North"})
      |> Map.fetch!(:attrs)

    assert attrs["data-mw-datum"] == "zone big_value gap"
    assert attrs["data-mw-datum-zone"] == "north"
    assert attrs["data-mw-datum-big-value"] == "4"
    refute Map.has_key?(attrs, "data-mw-datum-gap")
    assert attrs["data-mw-named-zone"] == "North"
    refute Map.has_key?(attrs, "data-mw-named-big-value")

    # A map's fields in sorted order; string field names and a string-keyed name map.
    sorted = Element.datum(Element.rect(0, 0, 1, 1), %{"b" => 1, "a" => 2}, %{"b" => "Bee"})
    assert sorted.attrs["data-mw-datum"] == "a b"
    assert sorted.attrs["data-mw-named-b"] == "Bee"

    assert Element.datum(Element.rect(0, 0, 1, 1), [:not_a_pair]) ==
             {:error, [{[1], {:type, :fields}}]}
  end

  # rendering-scene-text-form
  @tag verifies: ["spec/10-rendering.md#rendering-scene-text-form"]
  test "text?/1 is true for strings, numbers, atoms and the four calendar structs and false for a path, a GeoJSON map, a point tuple, a list and any other struct; datum/3 writes no attribute for a field whose value has no text form",
    do: rendering_scene_text_form()

  defp rendering_scene_text_form do
    for value <- [
          "a",
          1,
          1.5,
          :north,
          ~D[2024-01-01],
          ~T[10:00:00],
          ~N[2024-01-01 10:00:00],
          ~U[2024-01-01 10:00:00Z]
        ],
        do: assert(Element.text?(value), inspect(value))

    geojson = %{"type" => "Point", "coordinates" => [0, 0]}

    for value <- [Path.new(), geojson, {1, 2}, [1, 2], URI.parse("http://a"), Transform.new()],
        do: refute(Element.text?(value), inspect(value))

    attrs = Element.datum(Element.circle(0, 0, 1), shape: geojson, at: {1, 2}, name: "a").attrs
    assert attrs["data-mw-datum"] == "shape at name"
    assert attrs["data-mw-datum-name"] == "a"
    refute Map.has_key?(attrs, "data-mw-datum-shape")
    refute Map.has_key?(attrs, "data-mw-datum-at")
  end

  # rendering-scene-effective-paint
  @tag verifies: ["spec/10-rendering.md#rendering-scene-effective-paint"]
  test "fills?/2 is false for a text whose own fill is none under a group's fill, for a line under a group's fill and for a group, true for an unfilled text and false for an unfilled rect; strokes?/2 is false for a rect whose own stroke is none under a group's stroke and true for a line under a group's stroke",
    do: rendering_scene_effective_paint()

  defp rendering_scene_effective_paint do
    group_fill = %{fill: "#000"}
    refute Element.fills?(Element.text("A", 0, 0, %{fill: :none}), group_fill)
    refute Element.fills?(Element.line(0, 0, 1, 1), group_fill)
    refute Element.fills?(Element.group([]), group_fill)
    assert Element.fills?(Element.text("A", 0, 0), %{})
    refute Element.fills?(Element.rect(0, 0, 1, 1), %{})
    assert Element.fills?(Element.rect(0, 0, 1, 1), group_fill)
    refute Element.fills?(Element.image("/a.png", 0, 0, 1, 1), group_fill)

    group_stroke = %{stroke: "#fff"}
    refute Element.strokes?(Element.rect(0, 0, 1, 1, %{stroke: :none}), group_stroke)
    assert Element.strokes?(Element.line(0, 0, 1, 1), group_stroke)
    refute Element.strokes?(Element.line(0, 0, 1, 1), %{})
    refute Element.strokes?(Element.group([]), group_stroke)

    # stroke_first?/2 is strokes?/2 on a text alone.
    assert Element.stroke_first?(Element.text("A", 0, 0), group_stroke)
    refute Element.stroke_first?(Element.rect(0, 0, 1, 1), group_stroke)
  end

  # rendering-scene-font
  @tag verifies: ["spec/10-rendering.md#rendering-scene-font"]
  test "font/2 of a bold text under a group of size 20 and family serif is \"bold 20px serif\"; a text with no font key on it or above is nil; font_size/2 is the group's size under a group and 10 with none",
    do: rendering_scene_font()

  defp rendering_scene_font do
    text = Element.text("A", 0, 10, %{font_weight: :bold})
    group = %{font_size: 20, font_family: "serif"}
    assert Element.font(text, group) == "bold 20px serif"
    assert Element.font(Element.text("A", 0, 10), %{}) == nil

    assert Element.font(Element.text("A", 0, 10, %{font_style: :italic}), %{}) ==
             "italic 10px sans-serif"

    assert Element.font(Element.rect(0, 0, 1, 1, %{font_size: 3}), %{}) == nil
    assert Element.font_size(Element.text("A", 0, 10), group) == 20
    assert Element.font_size(Element.text("A", 0, 10), %{}) == 10
    assert Element.font_size(Element.text("A", 0, 10, %{font_size: "1em"}), %{}) == 10
  end

  # rendering-path-linear
  @tag verifies: ["spec/10-rendering.md#rendering-path-linear"]
  @tag :gate
  test "building a path of n commands through from_commands/1 costs work linear in n, counted in reductions for n and 16n",
    do: rendering_path_linear()

  defp rendering_path_linear do
    build = fn n ->
      fn ->
        commands = [{:M, 0, 0} | for(i <- 1..n, do: {:L, i, rem(i * 7, 97)})]
        path = Path.from_commands(commands)
        {Path.command_count(path), Path.to_string(path)}
      end
    end

    {small, {1_001, _}} = Work.gate(build.(1_000))
    {large, {16_001, _}} = Work.gate(build.(16_000))

    # Linear is 16x the work; a builder appending one command at a time is a square of it,
    # 256x (visualize #414).
    assert large < small * 20,
           "16 times the commands cost #{Float.round(large / small, 1)}x the reductions"
  end

  # rendering-path-format
  @tag verifies: ["spec/10-rendering.md#rendering-path-format"]
  test "format_number/1 never writes an exponent or -0, trims to four decimals, and writes a whole float past 1.0e253 as its digits, for generated floats",
    do: rendering_path_format()

  # The form before visualize #812: four decimals, then the zeros and the point trimmed.
  defp before(n) do
    :erlang.float_to_binary(Float.round(n, 4) + 0.0, decimals: 4)
    |> String.trim_trailing("0")
    |> String.trim_trailing(".")
  end

  defp rendering_path_format do
    check all(mantissa <- float(min: -1.0, max: 1.0), exponent <- integer(-12..300)) do
      n = mantissa * :math.pow(10, exponent)
      text = Path.format_number(n)
      refute text =~ "e"
      refute text == "-0"
      assert text =~ ~r/\A-?\d+(\.\d{1,4})?\z/

      case String.split(text, ".") do
        [_whole, decimals] -> refute String.ends_with?(decimals, "0")
        [_whole] -> :ok
      end

      if abs(n) < 1.0e15, do: assert(text == before(n))
    end

    for n <- [1.0e253, 3.5e260, -2.0e300, 1.0e308] do
      assert Path.format_number(n) == Integer.to_string(trunc(n))
    end

    assert Path.format_number(-0.0) == "0"
    assert Path.format_number(-0.00001) == "0"
    assert Path.format_number(12.5) == "12.5"
    assert Path.format_number(3) == "3"
    assert Path.format_number(2.99999) == "3"
  end

  # rendering-path-absolute
  @tag verifies: ["spec/10-rendering.md#rendering-path-absolute"]
  test "absolute/1 and expand_smooth/1 draw the same figure as the path they rewrite, for generated paths of every command",
    do: rendering_path_absolute()

  defp rendering_path_absolute do
    check all(path <- Generators.path(16), max_runs: 300) do
      figure = figure(path)
      absolute = Path.absolute(path)
      expanded = Path.expand_smooth(path)

      assert Enum.all?(absolute.commands, fn
               :Z -> true
               command -> elem(command, 0) in [:M, :L, :C, :Q, :A]
             end)

      refute Enum.any?(expanded.commands, &(is_tuple(&1) and elem(&1, 0) in [:S, :s, :T, :t]))
      assert close?(figure(absolute), figure)
      assert close?(figure(expanded), figure)
    end
  end

  # The figure a path draws, read with SVG's own rules and independently of the module:
  # each segment as its absolute start, its absolute controls and its end, a smooth
  # command's control reflected about the current point, an arc by its end and its
  # parameters; a subpath's close as the point it returns to.
  defp figure(%Path{commands: commands}) do
    {segments, _} =
      Enum.map_reduce(
        commands,
        %{cur: {0, 0}, start: {0, 0}, c: nil, q: nil, first: true},
        &walk/2
      )

    segments
  end

  defp walk(command, s) do
    {cx, cy} = s.cur
    rel = fn {x, y} -> if s.first, do: {x, y}, else: {cx + x, cy + y} end
    off = fn {x, y} -> {cx + x, cy + y} end

    reflect = fn
      nil -> s.cur
      {px, py} -> {2 * cx - px, 2 * cy - py}
    end

    case command do
      {:M, x, y} -> moved({x, y}, s)
      {:m, x, y} -> moved(rel.({x, y}), s)
      {:L, x, y} -> lined({x, y}, s)
      {:l, x, y} -> lined(off.({x, y}), s)
      {:H, x} -> lined({x, cy}, s)
      {:h, x} -> lined({cx + x, cy}, s)
      {:V, y} -> lined({cx, y}, s)
      {:v, y} -> lined({cx, cy + y}, s)
      {:C, x1, y1, x2, y2, x, y} -> cubic(s.cur, {x1, y1}, {x2, y2}, {x, y}, s)
      {:c, x1, y1, x2, y2, x, y} -> cubic(s.cur, off.({x1, y1}), off.({x2, y2}), off.({x, y}), s)
      {:S, x2, y2, x, y} -> cubic(s.cur, reflect.(s.c), {x2, y2}, {x, y}, s)
      {:s, x2, y2, x, y} -> cubic(s.cur, reflect.(s.c), off.({x2, y2}), off.({x, y}), s)
      {:Q, x1, y1, x, y} -> quad(s.cur, {x1, y1}, {x, y}, s)
      {:q, x1, y1, x, y} -> quad(s.cur, off.({x1, y1}), off.({x, y}), s)
      {:T, x, y} -> quad(s.cur, reflect.(s.q), {x, y}, s)
      {:t, x, y} -> quad(s.cur, reflect.(s.q), off.({x, y}), s)
      {:A, rx, ry, r, l, w, x, y} -> arced({x, y}, {rx, ry, r, l, w}, s)
      {:a, rx, ry, r, l, w, x, y} -> arced(off.({x, y}), {rx, ry, r, l, w}, s)
      :Z -> {{:close, s.start}, %{s | cur: s.start, c: nil, q: nil, first: false}}
    end
  end

  defp moved(p, s), do: {{:move, p}, %{s | cur: p, start: p, c: nil, q: nil, first: false}}
  defp lined(p, s), do: {{:line, s.cur, p}, %{s | cur: p, c: nil, q: nil, first: false}}

  defp cubic(p0, p1, p2, p3, s),
    do: {{:cubic, p0, p1, p2, p3}, %{s | cur: p3, c: p2, q: nil, first: false}}

  defp quad(p0, p1, p2, s), do: {{:quad, p0, p1, p2}, %{s | cur: p2, c: nil, q: p1, first: false}}
  defp arced(p, arc, s), do: {{:arc, s.cur, p, arc}, %{s | cur: p, c: nil, q: nil, first: false}}

  defp close?(a, b) when is_list(a) and is_list(b),
    do: length(a) == length(b) and Enum.all?(Enum.zip(a, b), fn {x, y} -> close?(x, y) end)

  defp close?(a, b) when is_tuple(a) and is_tuple(b),
    do: close?(Tuple.to_list(a), Tuple.to_list(b))

  defp close?(a, b) when is_number(a) and is_number(b), do: abs(a - b) <= 1.0e-6 * max(1, abs(a))
  defp close?(a, b), do: a == b

  # rendering-transform-matrix
  @tag verifies: ["spec/10-rendering.md#rendering-transform-matrix"]
  test "to_matrix/1 maps a point as the SVG transform string does, for generated operation lists, rotate about a point included",
    do: rendering_transform_matrix()

  defp rendering_transform_matrix do
    small = integer(-90..90)

    operation =
      one_of([
        tuple({constant(:translate), small, small}),
        tuple({constant(:rotate), integer(-360..360)}),
        tuple({constant(:rotate), integer(-360..360), small, small}),
        tuple({constant(:scale), integer(-4..4), integer(-4..4)}),
        tuple({constant(:skew_x), integer(-60..60)}),
        tuple({constant(:skew_y), integer(-60..60)}),
        tuple({constant(:matrix), small, small, small, small, small, small})
      ])

    check all(ops <- list_of(operation, max_length: 6), x <- small, y <- small) do
      t = %Transform{operations: ops}
      {mx, my} = Transform.apply_matrix(Transform.to_matrix(t), {x, y})
      {sx, sy} = Transform.to_string(t) |> parse_transform() |> apply_written({x, y})
      assert_in_delta mx, sx, 1.0e-6 * max(1, abs(sx))
      assert_in_delta my, sy, 1.0e-6 * max(1, abs(sy))
    end

    assert Transform.to_string(Transform.scale(2)) == "scale(2)"
    assert Transform.to_string(Transform.scale(2, 3)) == "scale(2,3)"
    assert Transform.to_string(Transform.new()) == ""

    assert Transform.to_matrix(%Transform{operations: [{:spin, 1}]}) ==
             {:error, [{[:operations, 0], {:bad_transform, {:spin, 1}}}]}
  end

  # The SVG `transform` text read back as its functions, and a point mapped through them
  # as SVG does, the rightmost first, each by its own formula.
  defp parse_transform(""), do: []

  defp parse_transform(text) do
    for [_, name, args] <- Regex.scan(~r/(\w+)\(([^)]*)\)/, text),
        do: {name, args |> String.split(",") |> Enum.map(&parse_number/1)}
  end

  defp parse_number(text) do
    case Float.parse(text) do
      {f, ""} -> f
    end
  end

  defp apply_written(functions, point),
    do: functions |> Enum.reverse() |> Enum.reduce(point, &op/2)

  defp op({"translate", [tx, ty]}, {x, y}), do: {x + tx, y + ty}
  defp op({"scale", [s]}, {x, y}), do: {x * s, y * s}
  defp op({"scale", [sx, sy]}, {x, y}), do: {x * sx, y * sy}

  defp op({"rotate", [a]}, {x, y}) do
    r = a * :math.pi() / 180
    {x * :math.cos(r) - y * :math.sin(r), x * :math.sin(r) + y * :math.cos(r)}
  end

  defp op({"rotate", [a, cx, cy]}, {x, y}) do
    {rx, ry} = op({"rotate", [a]}, {x - cx, y - cy})
    {rx + cx, ry + cy}
  end

  defp op({"skewX", [a]}, {x, y}), do: {x + y * :math.tan(a * :math.pi() / 180), y}
  defp op({"skewY", [a]}, {x, y}), do: {x, y + x * :math.tan(a * :math.pi() / 180)}
  defp op({"matrix", [a, b, c, d, e, f]}, {x, y}), do: {a * x + c * y + e, b * x + d * y + f}

  # rendering-paint-bounds
  @tag verifies: ["spec/10-rendering.md#rendering-paint-bounds"]
  test "bounds/1 is the tight box of a node's geometry, curves and arcs by their extremes, and nil for a node without geometry",
    do: rendering_paint_bounds()

  defp rendering_paint_bounds do
    assert Paint.bounds(Element.rect(10, 20, -4, 6)) == {6, 20, 4, 6}
    assert Paint.bounds(Element.circle(10, 20, 5)) == {5, 15, 10, 10}
    assert Paint.bounds(Element.ellipse(0, 0, 3, 2)) == {-3, -2, 6, 4}
    assert Paint.bounds(Element.line(5, 1, 1, 9)) == {1, 1, 4, 8}
    assert Paint.bounds(Element.polygon([{0, 0}, {4, 1}, {2, 7}])) == {0, 0, 4, 7}
    assert Paint.bounds(Element.polyline([{1, 1}, {3, -1}])) == {1, -1, 2, 2}

    for node <- [
          Element.text("a", x: 1, y: 2),
          Element.group([Element.rect(0, 0, 1, 1)]),
          Element.image("/a.png", 0, 0, 4, 4),
          Element.defs([]),
          Element.path(Path.new()),
          Element.polygon("0,0 1,1")
        ],
        do: assert(Paint.bounds(node) == nil, inspect(node.type))

    cubic = Path.new() |> Path.move_to(0, 0) |> Path.curve_to(0, 100, 100, 100, 100, 0)
    assert {0, 0, 100, h} = Paint.bounds(Element.path(cubic))
    assert_in_delta h, 75, 1.0e-9

    quad = Path.new() |> Path.move_to(0, 0) |> Path.quad_to(50, 100, 100, 0)
    assert {0, 0, 100, h} = Paint.bounds(Element.path(quad))
    assert_in_delta h, 50, 1.0e-9

    # A half circle is half as tall as it is wide, on the side its sweep takes.
    half = Path.new() |> Path.move_to(0, 0) |> Path.arc_to(50, 50, 0, 0, 1, 100, 0)
    {x, y, w, h} = Paint.bounds(Element.path(half))
    assert_in_delta x, 0, 1.0e-9
    assert_in_delta w, 100, 1.0e-9
    assert_in_delta h, 50, 1.0e-9
    assert_in_delta y, -50, 1.0e-9

    # Generated cubics: the box holds every point of the curve and is reached by them.
    check all(
            [p0, p1, p2, p3] <-
              list_of(tuple({Generators.coord(), Generators.coord()}), length: 4)
          ) do
      {x0, y0} = p0
      path = Path.from_commands([{:M, x0, y0}, curve(p1, p2, p3)])
      {bx, by, bw, bh} = Paint.bounds(Element.path(path))
      points = for i <- 0..2_000, do: bezier(p0, p1, p2, p3, i / 2_000)
      {xs, ys} = Enum.unzip(points)
      {lx, hx} = Enum.min_max(xs)
      {ly, hy} = Enum.min_max(ys)
      tolerance = 1.0e-6 * 1000 + (hx - lx + hy - ly) * 1.0e-5
      assert bx <= lx + 1.0e-6 and bx + bw >= hx - 1.0e-6
      assert by <= ly + 1.0e-6 and by + bh >= hy - 1.0e-6
      assert_in_delta bx, lx, tolerance
      assert_in_delta bx + bw, hx, tolerance
      assert_in_delta by, ly, tolerance
      assert_in_delta by + bh, hy, tolerance
    end
  end

  defp curve({x1, y1}, {x2, y2}, {x, y}), do: {:C, x1, y1, x2, y2, x, y}

  defp bezier({x0, y0}, {x1, y1}, {x2, y2}, {x3, y3}, t) do
    s = 1 - t
    {a, b, c, d} = {s * s * s, 3 * s * s * t, 3 * s * t * t, t * t * t}
    {a * x0 + b * x1 + c * x2 + d * x3, a * y0 + b * y1 + c * y2 + d * y3}
  end

  # rendering-motion-one-curve
  @tag verifies: ["spec/10-rendering.md#rendering-motion-one-curve"]
  test "the CSS linear() easing, the canvas span's samples and the hook's eased value agree at every sample point for every easing",
    do: rendering_motion_one_curve()

  defp rendering_motion_one_curve do
    rect = Element.rect(0, 0, 4, 2)

    for easing <- Ease.names() do
      samples = Motion.samples(easing)
      {:ok, curve} = Ease.by_name(easing)

      # The curve itself at every sample point, rounded as every target writes it.
      expected =
        if easing == :linear,
          do: [0, 1],
          else: for(i <- 0..20, do: Float.round(curve.(i / 20) * 1.0, 4))

      assert Enum.map(samples, &(&1 * 1.0)) == Enum.map(expected, &(&1 * 1.0)), "#{easing}"

      # CSS linear() holds exactly those values.
      css = Motion.css_easing(easing)

      css_values =
        if css == "linear",
          do: [0.0, 1.0],
          else:
            css
            |> String.trim_leading("linear(")
            |> String.trim_trailing(")")
            |> String.split(", ")
            |> Enum.map(&parse_number/1)

      assert css_values == Enum.map(samples, &(&1 * 1.0)), "#{easing}"

      # The canvas span carries the same samples, and so does the exit the hook plays.
      [_id, _box, [["opacity", 300, span_samples]]] =
        Motion.span("f.1.#1", rect, %{transition: [{:opacity, 300, easing}]})

      assert span_samples == samples

      [_, _, exit_samples, _, _] =
        Motion.exit_attribute(%{name: :fade, duration: 1, easing: easing}, rect)
        |> decode_json()

      assert Enum.map(exit_samples, &(&1 * 1.0)) == Enum.map(samples, &(&1 * 1.0))
    end

    assert Motion.samples(:nope) == {:error, [{[], {:unknown, :ease, "nope"}}]}
    assert Motion.samples("quad_in") == Motion.samples(:quad_in)
  end

  # The JSON the span writes, read back: lists, numbers, strings and null.
  defp decode_json(text), do: text |> String.to_charlist() |> json_value() |> elem(0)

  defp json_value([?[ | rest]), do: json_list(rest, [])
  defp json_value([?" | rest]), do: json_string(rest, [])
  defp json_value(~c"null" ++ rest), do: {nil, rest}

  defp json_value(chars) do
    {digits, rest} = Enum.split_while(chars, &(&1 in ~c"-0123456789.e"))
    {parse_number(List.to_string(digits)), rest}
  end

  defp json_list([?] | rest], acc), do: {Enum.reverse(acc), rest}
  defp json_list([?, | rest], acc), do: json_list(rest, acc)

  defp json_list(chars, acc) do
    {value, rest} = json_value(chars)
    json_list(rest, [value | acc])
  end

  defp json_string([?" | rest], acc), do: {acc |> Enum.reverse() |> List.to_string(), rest}
  defp json_string([c | rest], acc), do: json_string(rest, [c | acc])

  describe "paths, from visualize's path_build and path_transform tests" do
    test "from_commands/1 is the list it is given, in order" do
      commands = [{:M, 0, 0}, {:L, 10, 5}, {:C, 1, 2, 3, 4, 5, 6}, :Z]
      assert %Path{commands: ^commands} = Path.from_commands(commands)
      assert Path.from_commands([]) == Path.new()
      assert Path.command_count(Path.from_commands(commands)) == 4
    end

    test "every builder appends its command and writes its letter" do
      path =
        Path.new()
        |> Path.move_to(0, 0)
        |> Path.move_to_rel(1, 1)
        |> Path.line_to(2, 2)
        |> Path.line_to_rel(1, 0)
        |> Path.horizontal_to(5)
        |> Path.horizontal_to_rel(1)
        |> Path.vertical_to(5)
        |> Path.vertical_to_rel(1)
        |> Path.curve_to(1, 2, 3, 4, 5, 6)
        |> Path.curve_to_rel(1, 2, 3, 4, 5, 6)
        |> Path.smooth_curve_to(1, 2, 3, 4)
        |> Path.smooth_curve_to_rel(1, 2, 3, 4)
        |> Path.quad_to(1, 2, 3, 4)
        |> Path.quad_to_rel(1, 2, 3, 4)
        |> Path.smooth_quad_to(1, 2)
        |> Path.smooth_quad_to_rel(1, 2)
        |> Path.arc_to(5, 5, 0, 0, 1, 10, 10)
        |> Path.arc_to_rel(5, 5, 0, 1, 0, 1, 1)
        |> Path.close()

      assert Path.to_string(path) ==
               "M0,0m1,1L2,2l1,0H5h1V5v1C1,2,3,4,5,6c1,2,3,4,5,6S1,2,3,4s1,2,3,4" <>
                 "Q1,2,3,4q1,2,3,4T1,2t1,2A5,5,0,0,1,10,10a5,5,0,1,0,1,1Z"

      assert Path.line_to(Path.new(), :x, 1) == {:error, [{[1], {:type, :number}}]}
      assert Path.arc_to(Path.new(), 1, 1, 0, 2, 0, 1, 1) == {:error, [{[4], {:type, :flag}}]}
      assert Path.concat([path, Path.new()]).commands == path.commands
      assert Path.append(Path.new(), path).commands == path.commands
      assert Path.empty?(Path.new()) and not Path.empty?(path)
    end

    test "a translation moves absolute points only and keeps every single-axis command" do
      path =
        Path.from_commands([
          {:M, 1, 2},
          {:l, 3, 4},
          {:H, 9},
          {:h, 2},
          {:V, 5},
          {:v, -1},
          {:c, 1, 1, 2, 2, 3, 3},
          {:S, 4, 4, 5, 5},
          {:q, 1, 0, 2, 0},
          {:T, 7, 7},
          {:A, 20, 10, 0, 0, 1, 30, 30},
          {:a, 5, 5, 0, 1, 0, -2, -2},
          :Z,
          {:m, 1, 1},
          {:L, 0, 0}
        ])

      assert Path.transform(path, {1, 0, 0, 1, 10, 20}).commands == [
               {:M, 11, 22},
               {:l, 3, 4},
               {:H, 19},
               {:h, 2},
               {:V, 25},
               {:v, -1},
               {:c, 1, 1, 2, 2, 3, 3},
               {:S, 14, 24, 15, 25},
               {:q, 1, 0, 2, 0},
               {:T, 17, 27},
               {:A, 20.0, 10.0, 0.0, 0, 1, 40, 50},
               {:a, 5.0, 5.0, 0.0, 1, 0, -2, -2},
               :Z,
               {:m, 1, 1},
               {:L, 10, 20}
             ]

      assert Path.transform(path, Transform.translate(10, 20)) ==
               Path.transform(path, {1, 0, 0, 1, 10, 20})
    end

    test "H and V become L under a rotation; an arc's ellipse is mapped exactly; a reflection flips the sweep" do
      rotated =
        Path.transform(Path.from_commands([{:M, 0, 0}, {:H, 10}, {:V, 5}]), Transform.rotate(90))

      assert [{:M, _, _}, {:L, x1, y1}, {:L, x2, y2}] = rotated.commands
      assert_in_delta x1, 0, 1.0e-9
      assert_in_delta y1, 10, 1.0e-9
      assert_in_delta x2, -5, 1.0e-9
      assert_in_delta y2, 10, 1.0e-9

      arc = Path.from_commands([{:M, 0, 0}, {:A, 20, 10, 0, 0, 1, 30, 30}])
      [_, {:A, rx, ry, rot, 0, 1, _, _}] = Path.transform(arc, Transform.rotate(90)).commands
      assert_in_delta rx, 20, 1.0e-9
      assert_in_delta ry, 10, 1.0e-9
      assert_in_delta rot, 90, 1.0e-9
      assert [_, {:A, _, _, _, 0, 0, 30, -30}] = Path.transform(arc, {1, 0, 0, -1, 0, 0}).commands

      bad = Path.from_commands([{:M, 0, 0}, {:Y, 1}])

      assert Path.transform(bad, {1, 0, 0, 1, 0, 0}) ==
               {:error, [{[:commands, 1], {:bad_command, {:Y, 1}}}]}

      assert {:error, _} = Path.absolute(bad)
    end
  end

  describe "paints" do
    test "a gradient's definition is in box units with a stop per stop; a hatch's tile is in user units" do
      linear = %Paint{
        id: "fade",
        type: :linear,
        geometry: %{x1: 0, y1: 0, x2: 0, y2: 1},
        stops: [{0.0, Macaw.Layers.Color.rgb(59, 111, 168), 0.8}, {1.0, "#3b6fa8", 0.1}]
      }

      %Element{type: :linear_gradient, attrs: attrs, children: [s0, s1]} =
        Paint.definition(linear)

      assert attrs.gradient_units == "objectBoundingBox"
      assert attrs.id == "fade"
      assert {s0.attrs.offset, s0.style.stop_opacity} == {"0%", 0.8}
      assert s1.attrs.offset == "100%"

      radial = %Paint{id: "r", type: :radial, geometry: %{cx: 0.5, cy: 0.5, r: 0.5}}

      assert %Element{type: :radial_gradient, attrs: %{fx: 0.5, fy: 0.5}} =
               Paint.definition(radial)

      for {pattern, marks} <- [lines: 1, crosshatch: 2, dots: 1] do
        hatch = %Paint{
          id: "h",
          type: :hatch,
          color: "#333",
          background: "#fff",
          geometry: %{pattern: pattern, angle: 30, spacing: 8, width: 1}
        }

        %Element{type: :pattern, children: [ground | rest]} = Paint.definition(hatch)
        assert ground.type == :rect and length(rest) == marks
      end

      assert Paint.definition(%Paint{id: "x", type: :linear, geometry: %{}}) ==
               {:error, [{[:geometry], {:missing, :x1}}]}
    end
  end

  describe "the scene's pins (spec/12 §8, the rendering row)" do
    @describetag :gate
    test "Path.to_string/1 of 100,000 commands counts within its pin" do
      path =
        Path.from_commands([
          {:M, 0, 0} | for(i <- 1..99_999, do: {:L, i * 0.5, rem(i, 97) * 1.25})
        ])

      {count, text} = Work.gate(fn -> Path.to_string(path) end)
      assert String.starts_with?(text, "M0,0L0.5,1.25")
      # Measured 2026-11-16 (macaw_frame#39): 3,192,391 reductions.
      assert count <= 3_511_630, "#{count} over the pin 3,511,630 (measured 3,192,391)"
    end
  end
end
