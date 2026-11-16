defmodule Macaw.Draw.Render.SVGTest do
  # The dispatch and the SVG renderer (spec/10 §1.1's rendered hints, §2.1–§2.5,
  # §3.1–§3.5), from visualize's backend tests (text_halo, clip_blend, the SVG backend's
  # doctests) adapted to faults as values and classes in place of inline styles.
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Macaw.Draw.IR.{Element, Paint, Path, Transform}
  alias Macaw.Draw.Render
  alias Macaw.Draw.Render.SVG
  alias Macaw.Frame.Test.{Generators, Total, Work}

  doctest Render
  doctest SVG

  defp svg(node) do
    {:ok, text} = Render.to_string(node, :svg, [])
    text
  end

  # A scene of every node type and style key of spec/10 §1.1, each built through its
  # constructor.
  defp every_node do
    paint = %Paint{id: "fade", type: :linear, geometry: %{x1: 0, y1: 0, x2: 0, y2: 1}}
    path = Path.new() |> Path.move_to(0, 0) |> Path.line_to(10, 10) |> Path.close()

    style = %{
      fill: paint,
      stroke: Macaw.Layers.Color.rgb(1, 2, 3),
      stroke_width: 1.5,
      stroke_linecap: :round,
      stroke_linejoin: :bevel,
      stroke_dasharray: "2 2",
      stroke_dashoffset: 1,
      opacity: 0.5,
      fill_opacity: 0.5,
      stroke_opacity: 0.5,
      font_size: 12,
      font_family: "DejaVu Sans",
      font_weight: :bold,
      font_style: :italic,
      text_anchor: :middle,
      dominant_baseline: :central,
      vector_effect: :non_scaling_stroke,
      class: ["mark"],
      blend: :color_dodge,
      effect: :shadow,
      effect_radius: 2,
      effect_offset: [1, 1],
      effect_color: "#000",
      transition: [{:fill, 200, :quad_in}],
      animation: %{name: :pulse, duration: 1000, easing: :linear, iterations: :infinite, delay: 0},
      enter: %{name: :fade, duration: 300, easing: :linear},
      exit: %{name: :fade, duration: 300, easing: :linear}
    }

    lines =
      Element.text("", 0, 0)
      |> Element.set_content(nil)
      |> Element.append([Element.tspan("one", %{x: 0, dy: "1.2em"})])

    defs =
      Element.defs([
        Element.clip_path("c", [Element.rect(0, 0, 5, 5)]),
        Element.linear_gradient("g",
          x1: 0,
          y1: 0,
          x2: 1,
          y2: 0,
          stops: [Element.stop(0, "#fff")]
        ),
        Element.radial_gradient("r",
          cx: 0.5,
          cy: 0.5,
          r: 0.5,
          stops: [Element.stop("50%", "#000", opacity: 0.5)]
        ),
        Paint.definition(%Paint{
          id: "h",
          type: :hatch,
          color: "#333",
          geometry: %{pattern: :dots, angle: 0, spacing: 4, width: 1}
        }),
        Element.filter("f", [Element.drop_shadow(1, 1, 2, "#000"), Element.gaussian_blur(2)]),
        Paint.definition(paint)
      ])

    leaves = [
      Element.path(path, style),
      Element.rect(0, 0, 10, 10, style),
      Element.circle(5, 5, 5, style),
      Element.ellipse(5, 5, 4, 2, style),
      Element.line(0, 0, 10, 10, style),
      Element.polyline([{0, 0}, {5, 5}], style),
      Element.polygon([{0, 0}, {5, 5}, {0, 5}], style),
      Element.text("a & b", 1, 2, style),
      lines,
      Element.image("/macaw/proxy/macaw.frame/tiles/d?x=0&y=0&z=0", 0, 0, 256, 256)
    ]

    Element.root(100, 100,
      title: "All",
      description: "Every node",
      children: [
        defs,
        Element.title("A title"),
        Element.group(leaves, style: %{stroke: "#fff"}, transform: Transform.translate(1, 1))
      ]
    )
  end

  # rendering-scene-types
  @tag verifies: [
         "spec/10-rendering.md#rendering-scene-types",
         "spec/10-rendering.md#rendering-targets-list",
         "spec/10-rendering.md#rendering-scene-nodes"
       ]
  test "every node type and style key of this section builds through its constructor, and a scene built of all of them renders on every target without a fault",
    do: rendering_scene_types()

  defp rendering_scene_types do
    scene = every_node()

    types = scene |> collect() |> MapSet.new()

    assert MapSet.equal?(types, MapSet.new(Element.types())),
           "missing #{inspect(MapSet.difference(MapSet.new(Element.types()), types))}"

    for {name, _module} <- Render.targets() do
      assert {:ok, output} = Render.render(scene, name, []), "#{name}"
      assert IO.iodata_length(output) > 0
    end
  end

  defp collect(%Element{children: children} = node),
    do: [node.type | Enum.flat_map(children, &collect/1)]

  # rendering-scene-clip
  @tag verifies: ["spec/10-rendering.md#rendering-scene-clip"]
  test "clip/3 keeps only the shape's geometry; a translated node clipped to itself is clipped where it is drawn, on SVG and both canvases",
    do: rendering_scene_clip()

  defp rendering_scene_clip do
    shape =
      Element.rect(0, 0, 10, 10, %{fill: "red"})
      |> Element.translate(50, 0)
      |> Element.put_attr("data-mw-id", "f.1.#1")
      |> Element.clip(Element.circle(0, 0, 1), :inside)

    clipped = Element.clip(shape, shape, :inside)
    assert clipped.clip.shape.transform == nil
    assert clipped.clip.shape.style == %{}
    assert clipped.clip.shape.clip == nil
    assert clipped.clip.shape.attrs == %{x: 0, y: 0, width: 10, height: 10}

    # On SVG: the clip's shape in the node's own user space, the node under its transform.
    text = svg(clipped)
    [_, id] = Regex.run(~r/<clipPath id="(mw-clip-[0-9a-z]+)">/, text)
    assert text =~ ~s(<clipPath id="#{id}"><rect height="10" width="10" x="0" y="0"/></clipPath>)
    assert text =~ ~s|clip-path="url(##{id})"|
    assert text =~ ~s|transform="translate(50,0)"|
    refute text =~ ~r/<clipPath[^>]*>[^<]*<rect[^>]*transform/
  end

  # rendering-scene-stroke-first
  @tag verifies: ["spec/10-rendering.md#rendering-scene-stroke-first"]
  test "a text stroked by itself or by a group above it paints its stroke first on SVG, the canvas and the raster; an unstroked text and every other node do not",
    do: rendering_scene_stroke_first()

  defp rendering_scene_stroke_first do
    halo = %{stroke: "#fff", stroke_width: 3}
    assert svg(Element.text("A", 0, 0, halo)) =~ ~s(paint-order="stroke")

    under =
      Element.group([Element.group([Element.text("A", 0, 0)])], style: halo) |> svg()

    assert under =~ ~r/<text[^>]*paint-order="stroke"/
    refute under =~ ~r/<g[^>]*paint-order/
    refute svg(Element.text("A", 0, 0)) =~ "paint-order"
    refute svg(Element.rect(0, 0, 1, 1, halo)) =~ "paint-order"
    # A group's :none ends the halo below it.
    refute Element.group([Element.text("A", 0, 0, %{stroke: :none})], style: halo) |> svg() =~
             "paint-order"
  end

  # rendering-dispatch-rule
  @tag verifies: [
         "spec/10-rendering.md#rendering-dispatch-rule",
         "spec/10-rendering.md#rendering-dispatch"
       ]
  test "render/3 sends a path, a node and a list to the target's three callbacks with the options; to_string/3 is render/3 as a binary; no configuration changes the target",
    do: rendering_dispatch_rule()

  defmodule Recorder do
    @moduledoc false
    @behaviour Macaw.Draw.Render.Target
    @impl true
    def render_path(path, opts), do: {:ok, ["path:", inspect({path.commands, opts})]}
    @impl true
    def render_node(node, opts), do: {:ok, ["node:", inspect({node.type, opts})]}
    @impl true
    def render_scene(nodes, opts), do: {:ok, ["scene:", inspect({length(nodes), opts})]}
  end

  defp rendering_dispatch_rule do
    path = Path.from_commands([{:M, 0, 0}])
    node = Element.circle(0, 0, 1)

    assert Render.render(path, Recorder, a: 1) ==
             {:ok, ["path:", inspect({[{:M, 0, 0}], [a: 1]})]}

    assert Render.render(node, Recorder, b: 2) == {:ok, ["node:", inspect({:circle, [b: 2]})]}
    assert Render.render([node, node], Recorder, c: 3) == {:ok, ["scene:", inspect({2, [c: 3]})]}
    assert Render.to_string(node, Recorder, b: 2) == {:ok, "node:" <> inspect({:circle, [b: 2]})}

    for scene <- [path, node, [node]] do
      {:ok, iodata} = Render.render(scene, :svg, [])
      assert Render.to_string(scene, :svg, []) == {:ok, IO.iodata_to_binary(iodata)}
    end

    # The target is the caller's: an unknown one is an option fault, and no application
    # environment is read, so setting one changes nothing.
    assert Render.render(node, :nope, []) == {:error, [{[], {:bad_option, :target, :nope}}]}
    assert Render.render(node, "svg", []) == Render.render(node, :svg, [])
    before = Render.to_string(node, :svg, [])
    Application.put_env(:macaw_frame, :default_target, Recorder)
    assert Render.to_string(node, :svg, []) == before
    Application.delete_env(:macaw_frame, :default_target)
    assert Render.to_string(node) == before
    assert Render.path_data(path, :svg) == "M0,0"
  end

  # rendering-determinism-rule
  @tag verifies: [
         "spec/10-rendering.md#rendering-determinism-rule",
         "spec/10-rendering.md#rendering-determinism"
       ]
  test "two renders of one scene on each target are byte-equal, and ids are content hashes that differ for different content",
    do: rendering_determinism_rule()

  defp rendering_determinism_rule do
    check all(scene <- Generators.scene(), max_runs: 100) do
      for {name, _module} <- Render.targets() do
        assert Render.to_string(scene, name, []) == Render.to_string(scene, name, [])
      end
    end

    a = Element.rect(0, 0, 1, 1)
    b = Element.rect(0, 0, 2, 1)

    id = fn node ->
      Regex.run(~r/id="(mw-[a-z]+-[0-9a-z]+)"/, svg(Element.clip(node, node, :outside)))
    end

    assert id.(a) == id.(a)
    refute id.(a) == id.(b)
    assert Element.root(1, 1, title: "x").attrs.id == "mw-" <> Element.hash({"x", nil})
  end

  # rendering-faults-rule
  @tag verifies: [
         "spec/10-rendering.md#rendering-faults-rule",
         "spec/10-rendering.md#rendering-faults"
       ]
  test "a scene with an unknown type, a missing attribute, a non-number coordinate and a bad command answers every fault by path and raises nothing, on every target, for generated malformed scenes",
    do: rendering_faults_rule()

  defp rendering_faults_rule do
    check all({scene, faults} <- Generators.malformed_scene(), max_runs: 200) do
      for {name, _module} <- Render.targets() do
        answer = Total.assert_total(&Render.render/3, [scene, name, []])
        assert {:error, found} = answer
        assert Enum.sort(found) == faults
        assert Enum.all?(found, &is_binary(Render.format_fault(&1)))
      end
    end

    # A bad transform and a bad option, every fault at once.
    bad = %{Element.rect(0, 0, 1, 1) | transform: %Transform{operations: [{:spin, 1}]}}

    assert Render.render(Element.group([bad, %Element{type: :blob}]), :svg, []) ==
             {:error, [{[0], {:bad_transform, {:spin, 1}}}, {[1], {:unknown_type, :blob}}]}

    assert Render.render(bad, :svg, tint: 1) == {:error, [{[], {:bad_option, :tint, 1}}]}
    assert Render.render([bad], :svg, wrap: 2) == {:error, [{[], {:bad_option, :wrap, 2}}]}

    assert Render.format_fault({[2, 0], {:missing_attr, :r}}) ==
             "at [2, 0]: the attribute r is missing"
  end

  # rendering-svg-tags-rule
  @tag verifies: [
         "spec/10-rendering.md#rendering-svg-tags-rule",
         "spec/10-rendering.md#rendering-svg-tags",
         "spec/10-rendering.md#rendering-svg"
       ]
  test "each node type writes its tag with its attributes and children, the self-closing tags close themselves, and a clipped node writes its clip or mask beside it in its own user space",
    do: rendering_svg_tags_rule()

  defp rendering_svg_tags_rule do
    path = Path.from_commands([{:M, 0, 0}, {:L, 1, 2}])

    for {node, markup} <- [
          {Element.path(path, %{fill: :none}), ~s(<path d="M0,0L1,2" fill="none"/>)},
          {Element.rect(1, 2, 3, 4), ~s(<rect height="4" width="3" x="1" y="2"/>)},
          {Element.circle(1, 2, 3), ~s(<circle cx="1" cy="2" r="3"/>)},
          {Element.ellipse(1, 2, 3, 4), ~s(<ellipse cx="1" cy="2" rx="3" ry="4"/>)},
          {Element.line(1, 2, 3, 4), ~s(<line x1="1" x2="3" y1="2" y2="4"/>)},
          {Element.polyline([{0, 0}, {1, 1}]), ~s(<polyline points="0,0 1,1"/>)},
          {Element.polygon([{0, 0}, {1, 1}]), ~s(<polygon points="0,0 1,1"/>)},
          {Element.image("/a.png", 0, 0, 2, 2),
           ~s(<image height="2" href="/a.png" width="2" x="0" y="0"/>)},
          {Element.text("a < b", 1, 2), ~s(<text x="1" y="2">a &lt; b</text>)},
          {Element.tspan("x", %{x: 0, dy: "1em"}), ~s(<tspan dy="1em" x="0">x</tspan>)},
          {Element.title("T & U"), ~s(<title>T &amp; U</title>)},
          {Element.desc("D"), ~s(<desc>D</desc>)},
          {Element.defs([Element.clip_path("c", [])]),
           ~s(<defs><clipPath id="c"></clipPath></defs>)},
          {Element.linear_gradient("g", x1: 0, stops: [Element.stop(0, "#fff")]),
           ~s(<linearGradient id="g" x1="0"><stop offset="0" stop-color="#fff"/></linearGradient>)},
          {Element.radial_gradient("r", r: 1),
           ~s(<radialGradient id="r" r="1"></radialGradient>)},
          {Element.filter("f", [Element.gaussian_blur(2), Element.drop_shadow(1, 2, 3)]),
           ~s(<filter id="f"><feGaussianBlur stdDeviation="2"/><feDropShadow dx="1" dy="2" flood-opacity="0.35" stdDeviation="3"/></filter>)},
          {Element.new(:pattern,
             attrs: %{id: "p", pattern_units: "userSpaceOnUse", pattern_transform: "rotate(45)"}
           ),
           ~s|<pattern id="p" patternTransform="rotate(45)" patternUnits="userSpaceOnUse"></pattern>|},
          {Element.group([Element.circle(0, 0, 1)], style: %{fill: "red"}, attrs: %{id: "g"}),
           ~s(<g fill="red" id="g"><circle cx="0" cy="0" r="1"/></g>)},
          {Element.root(10, 20, children: [Element.circle(0, 0, 1)]),
           ~s(<svg height="20" role="img" viewBox="0 0 10 20" width="10" xmlns="http://www.w3.org/2000/svg"><circle cx="0" cy="0" r="1"/></svg>)}
        ] do
      assert svg(node) == markup
    end

    # A root's style and transform are ignored; a group's attrs are written over its style.
    root = %{Element.root(1, 1) | style: %{fill: "red"}, transform: Transform.translate(1, 1)}
    refute svg(root) =~ "fill" or svg(root) =~ "transform"

    assert svg(Element.group([], style: %{class: "a"}, attrs: %{class: "b"})) ==
             ~s(<g class="b"></g>)

    # A clipped node writes its definition beside it; outside is a mask.
    square = Element.rect(0, 0, 4, 4) |> Element.translate(10, 10)
    outside = svg(Element.group([Element.clip(square, square, :outside)]))

    assert outside =~
             ~r{<g><mask height="200000" id="(mw-mask-[0-9a-z]+)" maskUnits="userSpaceOnUse" width="200000" x="-100000" y="-100000"><rect fill="white" height="200000" width="200000" x="-100000" y="-100000"/><rect fill="black" height="4" width="4" x="0" y="0"/></mask><rect height="4" mask="url\(#\1\)" transform="translate\(10,10\)" width="4" x="0" y="0"/></g>}

    # The builder writes the renderer's markup for the same IR.
    scene =
      Element.group([
        Element.clip(square, square, :inside),
        Element.text("A", 0, 0, %{stroke: "#fff"})
      ])

    assert Macaw.Draw.SVG.to_string(Macaw.Draw.SVG.Element.from_ir(scene)) == svg(scene)
  end

  # rendering-svg-attributes-rule
  @tag verifies: [
         "spec/10-rendering.md#rendering-svg-attributes-rule",
         "spec/10-rendering.md#rendering-svg-attributes"
       ]
  test "attributes are sorted by SVG name, nil ones dropped, camel-cased names spelled as SVG spells them, values and text escaped, for generated attribute maps",
    do: rendering_svg_attributes_rule()

  @camel %{
    view_box: "viewBox",
    preserve_aspect_ratio: "preserveAspectRatio",
    gradient_units: "gradientUnits",
    pattern_units: "patternUnits",
    std_deviation: "stdDeviation",
    mask_units: "maskUnits"
  }

  defp rendering_svg_attributes_rule do
    key =
      one_of([
        member_of([:stroke_width, :font_size, :data_x | Map.keys(@camel)]),
        string(:alphanumeric, min_length: 1, max_length: 6)
      ])

    value =
      one_of([
        constant(nil),
        integer(),
        float(min: -10.0, max: 10.0),
        string(:printable, max_length: 8),
        constant(Macaw.Layers.Color.rgb(1, 2, 3))
      ])

    check all(
            attrs <- map_of(key, value, max_length: 6),
            content <- string(:printable, max_length: 10)
          ) do
      text =
        svg(
          %{Element.group([]) | attrs: Map.put(attrs, :id, "g")}
          |> Element.append(Element.title(content))
        )

      [_, written] = Regex.run(~r/\A<g([^>]*)>/, text)
      names = Regex.scan(~r/ ([^= ]+)="/, written) |> Enum.map(&Enum.at(&1, 1))

      expected =
        for {k, v} <- attrs,
            v != nil,
            into: MapSet.new(),
            do:
              if(is_atom(k),
                do: Map.get(@camel, k, k |> Atom.to_string() |> String.replace("_", "-")),
                else: k
              )

      assert names == Enum.sort(names)
      assert MapSet.new(names) == MapSet.put(expected, "id")
      refute written =~ ~r/="[^"]*[<>][^"]*"/
      assert text =~ "<title>" <> escape_text(content) <> "</title>"
    end

    assert svg(Element.group([], attrs: %{"data-x" => ~s(a"&<b>)})) ==
             ~s(<g data-x="a&quot;&amp;&lt;b&gt;"></g>)

    assert svg(Element.rect(0.1 + 0.2, 0, 1, 1)) =~ ~s(x="0.30000000000000004")

    assert svg(Element.rect(0, 0, 1, 1, %{fill: Macaw.Layers.Color.rgb(59, 111, 168)})) =~
             ~s(fill="#3b6fa8")
  end

  defp escape_text(text),
    do:
      text
      |> String.replace("&", "&amp;")
      |> String.replace("<", "&lt;")
      |> String.replace(">", "&gt;")

  # rendering-svg-style-rule
  @tag verifies: [
         "spec/10-rendering.md#rendering-svg-style-rule",
         "spec/10-rendering.md#rendering-svg-style"
       ]
  test "every style key writes its SVG attribute or class; a blend is a class with its rule in the static stylesheet; motion keys write no attribute; no render writes a style attribute or a style element",
    do: rendering_svg_style_rule()

  defp rendering_svg_style_rule do
    paint = %Paint{id: "fade", type: :linear, geometry: %{x1: 0, y1: 0, x2: 0, y2: 1}}

    assert SVG.style_to_attrs(%{
             fill: :none,
             stroke: :current_color,
             stroke_width: 2,
             stroke_linecap: :round,
             stroke_linejoin: :miter,
             text_anchor: :end,
             dominant_baseline: :hanging,
             font_weight: :bold,
             opacity: nil,
             unknown_key: "kept"
           }) == %{
             fill: "none",
             stroke: "currentColor",
             stroke_width: 2,
             stroke_linecap: "round",
             stroke_linejoin: "miter",
             text_anchor: "end",
             dominant_baseline: "hanging",
             font_weight: "bold",
             unknown_key: "kept"
           }

    assert SVG.style_to_attrs(%{fill: paint}) == %{fill: "url(#fade)"}

    assert SVG.style_to_attrs(%{class: ["a", "b"], blend: :multiply}) == %{
             class: "a b mw-blend-multiply"
           }

    assert SVG.style_to_attrs(%{blend: :normal}) == %{}
    assert SVG.style_to_attrs(%{blend: :sparkle}) == %{}
    assert SVG.style_to_attrs(%{effect: :blur}) == %{filter: "url(#mw-effect-blur-3)"}
    assert SVG.style_to_attrs(%{effect: :none}) == %{}

    assert %{filter: "url(#mw-effect-shadow-2-" <> _} =
             SVG.style_to_attrs(%{effect: :shadow, effect_radius: 2, effect_color: "#000"})

    # vector-effect does not inherit: a group's goes to its children.
    group =
      Element.group([Element.line(0, 0, 1, 1), Element.line(0, 0, 1, 1, %{vector_effect: nil})],
        style: %{vector_effect: :non_scaling_stroke}
      )

    assert svg(group) ==
             ~s(<g><line vector-effect="non-scaling-stroke" x1="0" x2="1" y1="0" y2="1"/><line x1="0" x2="1" y1="0" y2="1"/></g>)

    motion = %{
      transition: [{:fill, 200, :linear}],
      animation: %{name: :pulse, duration: 1, easing: :linear, iterations: 1, delay: 0},
      enter: %{name: :fade, duration: 1, easing: :linear},
      exit: %{name: :fade, duration: 1, easing: :linear},
      line_height: 1.2
    }

    assert SVG.style_to_attrs(motion) == %{}

    check all(scene <- Generators.scene(), max_runs: 100) do
      text = svg(scene)
      refute text =~ ~r/\sstyle=/
      refute text =~ "<style"
    end

    refute svg(every_node()) =~ ~r/\sstyle=/
    refute svg(every_node()) =~ "<style"
  end

  # rendering-svg-points
  @tag verifies: [
         "spec/10-rendering.md#rendering-svg-points",
         "spec/10-rendering.md#rendering-svg-transform"
       ]
  test "a transform with operations is written as its string and an empty one is not; points are formatted pairs, a string verbatim",
    do: rendering_svg_points()

  defp rendering_svg_points do
    moved =
      Element.rect(0, 0, 1, 1)
      |> Element.set_transform(
        Transform.new()
        |> Transform.translate(1.5, 2)
        |> Transform.rotate(45, 1, 1)
      )

    assert svg(moved) =~ ~s|transform="translate(1.5,2) rotate(45,1,1)"|
    refute svg(Element.set_transform(Element.rect(0, 0, 1, 1), Transform.new())) =~ "transform"

    assert svg(Element.polygon([{0, 1 / 3}, {2.5, -0.0}])) ==
             ~s(<polygon points="0,0.3333 2.5,0"/>)

    assert svg(Element.polyline("0,0 1 1")) == ~s(<polyline points="0,0 1 1"/>)

    assert Render.render(%{Element.polygon([]) | attrs: %{points: [{:a, 1}]}}, :svg, []) ==
             {:error, [{[], {:not_a_number, :points}}]}
  end

  # rendering-svg-heex-rule
  @tag verifies: [
         "spec/10-rendering.md#rendering-svg-heex-rule",
         "spec/10-rendering.md#rendering-svg-heex"
       ]
  test "a scene interpolated into HEEx is its SVG, unescaped; a faulted node is left out of the interpolation and reported by render/3",
    do: rendering_svg_heex_rule()

  defp rendering_svg_heex_rule do
    scene = Element.group([Element.text("a < b", 0, 0), Element.circle(0, 0, 1)])
    assert "#{scene}" == svg(scene)

    faulted = Element.group([Element.circle(0, 0, 1), %Element{type: :blob}])
    assert "#{faulted}" == ~s(<g><circle cx="0" cy="0" r="1"/></g>)
    assert Render.render(faulted, :svg, []) == {:error, [{[1], {:unknown_type, :blob}}]}

    # Into HEEx through Phoenix.HTML.Safe, compiled only when Phoenix.HTML is loaded:
    # Macaw.Draw takes no Phoenix dependency, so without it the protocol is not implemented.
    if Code.ensure_loaded?(Phoenix.HTML.Safe) do
      assert IO.iodata_to_binary(apply(Phoenix.HTML.Safe, :to_iodata, [scene])) == svg(scene)
    else
      refute Code.ensure_loaded?(Phoenix.HTML.Safe.Macaw.Draw.IR.Element)
    end
  end

  describe "the rendering row's SVG pins (spec/12 §8)" do
    @describetag :gate
    @line Element.path(
            Path.from_commands([
              {:M, 0, 0} | for(i <- 1..9_999, do: {:L, i * 0.07, :math.sin(i / 40) * 100})
            ]),
            %{stroke: "#3b6fa8", fill: :none}
          )
    @scatter Element.group(
               for(
                 i <- 1..5_000,
                 do:
                   Element.circle(rem(i * 37, 700) * 1.0, rem(i * 91, 450) * 1.0, 3, %{
                     fill: "#3b6fa8"
                   })
               )
             )

    test "the SVG of a 10,000-point line counts within its pin" do
      {count, {:ok, _}} = Work.gate(fn -> Render.to_string(@line, :svg, []) end)
      # Measured 2026-11-16 (macaw_frame#40): 440,664 reductions, 12 ms.
      assert count <= 484_730, "#{count} over the pin 484,730 (measured 440,664)"
    end

    test "the SVG of a 5,000-point scatter scene counts within its pin" do
      {count, {:ok, _}} = Work.gate(fn -> Render.to_string(@scatter, :svg, []) end)
      # Measured 2026-11-16 (macaw_frame#40): 1,693,393 reductions, 44 ms.
      assert count <= 1_862_732, "#{count} over the pin 1,862,732 (measured 1,693,393)"
    end
  end
end
