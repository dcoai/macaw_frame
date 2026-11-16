defmodule Macaw.Draw.SVGGeneratorsTest.Tenants do
  @moduledoc false
  # A host's generators, as spec/07 §25.2 writes them.
  use Macaw.Draw.Generators

  defgenerator tenant_style(tenant, ctx) do
    case tenant do
      "acme" -> %{fill: Macaw.Layers.Color.rgb(255, 0, 0), stroke_width: width(ctx, "acme")}
      _other -> %{fill: :none}
    end
  end

  defgenerator(echo(ctx), do: ctx)
  defgenerator(crash(_tenant, _ctx), do: raise(ArgumentError, "the host's bug"))

  # A generator of two clauses is listed once.
  defgenerator(tier(:gold, _ctx), do: :good)
  defgenerator(tier(_other, _ctx), do: :neutral)

  defp width(%{assigns: %{viewer: viewer}}, viewer), do: 3
  defp width(_ctx, _tenant), do: 1
end

defmodule Macaw.Draw.SVGGeneratorsTest.Other do
  @moduledoc false
  use Macaw.Draw.Generators
  defgenerator(echo(_ctx), do: :other)
end

defmodule Macaw.Draw.SVGGeneratorsTest do
  # The SVG builder and generators (spec/07 §24, §25), from visualize's
  # svg/bridge_test.exs and generators_test.exs.
  use ExUnit.Case, async: true

  alias Macaw.Draw.{Generators, Render, SVG}
  alias Macaw.Draw.IR.{Element, Path}
  alias Macaw.Draw.SVG.{Renderer}
  alias Macaw.Draw.SVGGeneratorsTest.{Other, Tenants}
  alias Macaw.Frame.Test.Total
  alias Macaw.Layers.Color

  doctest SVG
  doctest SVG.Element
  doctest SVG.Renderer
  doctest Generators

  # shapes-svg-builder
  @tag verifies: [
         "spec/07-draw-shapes.md#shapes-svg-builder",
         "spec/07-draw-shapes.md#shapes-svg"
       ]
  test "the builder writes visualize's builder output byte for byte for the module's examples: attributes sorted by SVG name with nil omitted, camel-cased names mapped, a color term written by to_css, values and text escaped, self-closing tags without children; from_ir/1 renders the markup the SVG renderer writes for the same IR; an element interpolates into HEEx when Phoenix is loaded",
    do: shapes_svg_builder()

  defp shapes_svg_builder do
    # visualize's Visualize.SVG doctest, byte for byte.
    markup =
      SVG.new(width: 400, height: 300)
      |> SVG.append(:rect, x: 10, y: 10, width: 100, height: 50, fill: "blue")
      |> SVG.append(:circle, cx: 200, cy: 150, r: 40, fill: "red")
      |> SVG.render()
      |> IO.iodata_to_binary()

    assert markup ==
             ~s(<svg height="300" width="400" xmlns="http://www.w3.org/2000/svg">) <>
               ~s(<rect fill="blue" height="50" width="100" x="10" y="10"/>) <>
               ~s(<circle cx="200" cy="150" fill="red" r="40"/></svg>)

    assert Renderer.attribute_name(:view_box) == "viewBox"
    assert Renderer.attribute_name(:preserve_aspect_ratio) == "preserveAspectRatio"
    assert Renderer.attribute_name(:clip_path_units) == "clipPathUnits"
    assert Renderer.attribute_name(:clip_path) == "clip-path"
    assert Renderer.attribute_name(:stroke_width) == "stroke-width"
    assert Renderer.attribute_name(:viewBox) == "viewBox"
    assert Renderer.attribute_name("data-x") == "data-x"

    assert SVG.to_string(SVG.Element.new(:stop, %{offset: "0%", stop_color: nil})) ==
             ~s(<stop offset="0%"/>)

    assert SVG.to_string(SVG.new(view_box: "0 0 1 1")) ==
             ~s(<svg viewBox="0 0 1 1" xmlns="http://www.w3.org/2000/svg"></svg>)

    assert SVG.to_string(SVG.rect(fill: Color.rgb(255, 136, 0))) == ~s(<rect fill="#ff8800"/>)

    assert SVG.to_string(SVG.text("a < b & c > \"d\"", title: ~s(say "hi" & <go>))) ==
             ~s(<text title="say &quot;hi&quot; &amp; &lt;go&gt;">a &lt; b &amp; c &gt; "d"</text>)

    assert SVG.to_string(SVG.group()) == "<g></g>"

    assert SVG.to_string(SVG.path(d: "M0,0") |> SVG.Element.content("x")) ==
             ~s(<path d="M0,0">x</path>)

    assert SVG.to_string(SVG.translate([SVG.circle(r: 1)], 5, 6)) ==
             ~s|<g transform="translate(5,6)"><circle r="1"/></g>|

    refute SVG.to_string(SVG.new() |> SVG.append_all([SVG.rect(), SVG.line()])) =~ "style="

    # Every constructor builds its tag; attrs/2 merges.
    assert SVG.to_string(SVG.polyline(points: "0,0 1,1")) == ~s(<polyline points="0,0 1,1"/>)

    assert SVG.to_string(SVG.polygon(points: "0,0 1,1 1,0")) ==
             ~s(<polygon points="0,0 1,1 1,0"/>)

    for tag <-
          ~w(g rect circle ellipse line polyline polygon path text tspan defs clipPath linearGradient radialGradient stop title)a do
      assert %SVG.Element{tag: ^tag, attrs: %{id: "a"}} = apply(SVG.Element, tag, [[id: "a"]])
    end

    assert SVG.Element.attrs(SVG.rect(x: 1), %{y: 2}).attrs == %{x: 1, y: 2}

    assert SVG.to_string(SVG.Element.svg(%{width: 2})) ==
             ~s(<svg width="2" xmlns="http://www.w3.org/2000/svg"></svg>)

    assert SVG.Element.new(:rect) == SVG.rect()
    assert "#{SVG.circle(r: 3)}" == ~s(<circle r="3"/>)

    # from_ir/1 is the tree the SVG renderer writes: the same markup for the same IR.
    scene =
      Element.group(
        [
          Element.path(Path.from_commands([{:M, 0, 0}, {:L, 10.5, 1 / 3}]), %{
            stroke: Color.rgb(0, 0, 255),
            stroke_width: 1.5,
            fill: nil
          }),
          Element.rect(1, 2, 3, 4, %{class: "band", view_box: "0 0 1 1"}),
          Element.text("a <b> & \"c\"", x: 1, y: 2, style: %{text_anchor: :start})
        ],
        style: %{class: "rule"}
      )

    {:ok, rendered} = Render.to_string(scene)
    assert SVG.to_string(SVG.Element.from_ir(scene)) == rendered
    assert SVG.to_string(SVG.new() |> SVG.append(scene)) =~ rendered
    assert rendered =~ ~s(d="M0,0L10.5,0.3333")
    assert rendered =~ ~s(viewBox="0 0 1 1")

    # Into HEEx through Phoenix.HTML.Safe, compiled only when Phoenix.HTML is loaded:
    # macaw_frame takes no Phoenix dependency, so here the protocol is not implemented.
    if Code.ensure_loaded?(Phoenix.HTML.Safe) do
      assert IO.iodata_to_binary(apply(Phoenix.HTML.Safe, :to_iodata, [SVG.circle(r: 3)])) ==
               ~s(<circle r="3"/>)
    else
      refute Code.ensure_loaded?(Phoenix.HTML.Safe.Macaw.Draw.SVG.Element)
    end
  end

  # shapes-generators-rule
  @tag capture_log: true
  @tag verifies: [
         "spec/07-draw-shapes.md#shapes-generators-rule",
         "spec/07-draw-shapes.md#shapes-generators",
         "spec/07-draw-shapes.md#shapes-generators-call",
         "spec/07-draw-shapes.md#shapes-generators-modules",
         "spec/07-draw-shapes.md#shapes-generators-registry"
       ]
  test "a defgenerator module lists its generators in definition order and a head without a context fails to compile; registry/1 answers a non-generator module and a duplicate name and arity as faults; lookup and check match a string name by spelling, report undeclared and wrong-arity names, and create no atom; call reads field arguments through the reader, passes the context last, and lets a generator's raise through",
    do: shapes_generators_rule()

  defp shapes_generators_rule do
    assert Tenants.__generators__() == [tenant_style: 2, echo: 1, crash: 2, tier: 2]

    assert_raise CompileError, ~r/context parameter/, fn ->
      Code.compile_string("""
      defmodule Macaw.Draw.SVGGeneratorsTest.NoContext do
        use Macaw.Draw.Generators
        defgenerator bare, do: 1
      end
      """)
    end

    assert Generators.generate(:echo) == {:ok, {:generate, "echo", []}}

    assert Generators.generate("tenant_style", [{:field, "t"}]) ==
             {:ok, {:generate, "tenant_style", [{:field, "t"}]}}

    assert Generators.generate("two words", []) == {:error, [{[:name], {:type, :name}}]}
    assert Generators.generate(:echo, :none) == {:error, [{[:args], {:type, :list}}]}

    {:ok, registry} = Generators.registry([Tenants])
    assert registry[{:tenant_style, 2}] == Tenants

    assert Generators.registry([Tenants, Enum, Other]) ==
             {:error, [{[1], {:not_generators, Enum}}, {[2], {:duplicate, :echo, 1, Tenants}}]}

    assert Generators.registry([Macaw.Draw.SVGGeneratorsTest.NotLoaded]) ==
             {:error, [{[0], {:not_generators, Macaw.Draw.SVGGeneratorsTest.NotLoaded}}]}

    assert Generators.lookup(registry, "tier", 2) == {:ok, {:tier, Tenants}}
    assert Generators.lookup(registry, :tier, 2) == {:ok, {:tier, Tenants}}
    assert Generators.lookup(registry, "tier", 3) == :error
    assert Generators.defines?(registry, "crash")
    refute Generators.defines?(registry, "never_defined_generator_name")

    {:ok, call} = Generators.generate("tenant_style", [{:field, "tenant"}])
    assert Generators.check(registry, call) == :ok

    # No atom is made from a design's name.
    unseen = "generator_name_no_module_spells_#{System.unique_integer([:positive])}"
    {:ok, undeclared} = Generators.generate(unseen, [])
    assert Generators.check(registry, undeclared) == {:error, {:undeclared, :generator, unseen}}
    assert Generators.lookup(registry, unseen, 1) == :error
    assert_raise ArgumentError, fn -> String.to_existing_atom(unseen) end

    {:ok, short} = Generators.generate("tenant_style", [])
    assert Generators.check(registry, short) == {:error, {:arity, :generator, "tenant_style", 0}}

    context = %{theme: nil, params: %{}, assigns: %{viewer: "acme"}}
    read = fn "tenant" -> "acme" end

    assert Generators.call(registry, call, read, context) ==
             {:ok, %{fill: Color.rgb(255, 0, 0), stroke_width: 3}}

    {:ok, echo} = Generators.generate(:echo)
    assert Generators.call(registry, echo, read, context) == {:ok, context}
    {:ok, literal} = Generators.generate(:tier, [:gold])
    assert Generators.call(registry, literal, read, context) == {:ok, :good}

    assert Generators.call(registry, short, read, context) ==
             {:error, {:arity, :generator, "tenant_style", 0}}

    {:ok, crash} = Generators.generate(:crash, [{:field, "tenant"}])

    assert {:raised, %ArgumentError{message: "the host's bug"}} =
             Total.answer(&Generators.call/4, [registry, crash, read, context])
  end

  # shapes-no-nx
  @tag verifies: [
         "spec/07-draw-shapes.md#shapes-no-nx",
         "spec/07-draw-shapes.md#shapes-not-carried"
       ]
  test "macaw_frame's dependencies, optional ones included, name no nx; no Macaw.Draw module references Nx or defines LineNx; Macaw.Draw.Shape and Macaw.Draw define no stack, rows reader or path shim module",
    do: shapes_no_nx()

  defp shapes_no_nx do
    deps = Enum.map(Mix.Project.config()[:deps], &elem(&1, 0))
    refute :nx in deps

    refute "nx" in Map.keys(
             Mix.Dep.Lock.read()
             |> Map.new(fn {k, v} -> {Atom.to_string(k), v} end)
           )

    for file <- Elixir.Path.wildcard("lib/macaw/draw/**/*.ex") ++ ["lib/macaw/draw.ex"] do
      refute File.read!(file) =~ ~r/\bNx\.|\bNx\b(?! is)|LineNx/, "#{file} references Nx"
    end

    {:ok, modules} = :application.get_key(:macaw_frame, :modules)

    names =
      for module <- modules,
          name = inspect(module),
          String.starts_with?(name, "Macaw.Draw"),
          do: name

    refute Enum.any?(names, &String.contains?(&1, "LineNx"))
    refute "Macaw.Draw.Shape.Stack" in names

    refute Enum.any?(
             names,
             &(&1 in ["Macaw.Draw.Data.Rows", "Macaw.Draw.Shape.Rows", "Macaw.Draw.Rows"])
           )

    refute "Macaw.Draw.SVG.Path" in names
  end
end
