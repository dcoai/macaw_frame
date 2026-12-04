defmodule Macaw.Frame.StyleTest do
  # The style grammar (spec/02 §3, §13.3): parts and shorthands, values, the palette,
  # resolution, derivation, the stack at a site, precedence, units and motion.
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Macaw.Frame.{Document, Style}
  alias Macaw.Frame.Test.Host
  alias Macaw.Frame.Style.{Defaults, Inherited, Motion, Parts, Sizes}
  alias Macaw.Layers.{Theme, Var}

  @theme Theme.default()
  @frame %{frames: %{"main" => %{kind: "cartesian"}}}

  defp faults(design) do
    case Document.check(design) do
      {:ok, _} -> []
      {:error, faults} -> faults
    end
  end

  # document-style-parts
  @tag verifies: ["spec/02-document.md#document-style-parts"]
  test "every key and part of the tables validates its examples; fill: {:color, \"bad\"} reads as a solid paint, a single-color map as solid, a color list as stops, curve: :step and effect: :shadow as their parts; a stroke with type :hatch is {:enum, _}",
    do: document_style_parts()

  defp document_style_parts do
    example = %{
      extends: "warning",
      fill: %{type: :solid, color: {:color, "bad"}, opacity: 0.8},
      stroke: %{
        type: :solid,
        color: {:color, "bad"},
        width: 2,
        dash: [4, 2],
        join: :round,
        cap: :butt,
        placement: :center
      },
      font: %{family: "Inter", size: 12, weight: :bold, style: :italic, line_height: 1.2},
      text: %{anchor: :middle, baseline: :middle, offset: [4, 0], angle: 0},
      effect: %{type: :shadow, radius: 3},
      opacity: 1,
      blend: :normal,
      marker: %{shape: :circle, size: 64},
      curve: %{type: :monotone_x, tension: 0.5, alpha: 0.5},
      class: "critical"
    }

    assert faults(Map.put(@frame, :styles, %{"s" => example})) == []

    assert Parts.normalize(%{fill: {:color, "bad"}}) == %{
             fill: %{type: :solid, color: {:color, "bad"}}
           }

    assert Parts.normalize(%{fill: %{color: {:color, "bad"}}}) == %{
             fill: %{type: :solid, color: {:color, "bad"}}
           }

    assert Parts.normalize(%{
             fill: %{type: :linear, color: [{:color, "a"}, {:color, "b"}, {:color, "c"}]}
           }).fill.stops ==
             [
               %{at: 0, color: {:color, "a"}},
               %{at: 0.5, color: {:color, "b"}},
               %{at: 1, color: {:color, "c"}}
             ]

    assert Parts.normalize(%{curve: :step, effect: :shadow}) == %{
             curve: %{type: :step},
             effect: %{type: :shadow}
           }

    assert faults(Map.put(@frame, :styles, %{"s" => %{stroke: %{type: :hatch}}})) ==
             [
               {[:styles, "s", :stroke, :type],
                {:enum, [:none, :solid, :linear, :radial, :paint]}}
             ]
  end

  # document-style-values
  @tag verifies: ["spec/02-document.md#document-style-values"]
  test "each value kind resolves as listed; a field binding at a frame label's style is {:invalid_for, :label}; {:color, \"nope\"} is {:undeclared, :color, \"nope\"} against the theme the design draws in or carries, passes in a design read with no theme, and draws the Frame invalid in a context theme lacking it while a theme defining it draws its custom property; a bound color reading outside the scale's domain draws the scale's unknown and a nil reading draws :none",
    do: document_style_values()

  defp document_style_values do
    node = %{
      fill: %{type: :solid, color: {:lighten, {:color, "bad"}, 0.2}},
      stroke: %{type: :solid, color: {:series, 2}, width: {1, :em}},
      font: %{size: :font_size, family: :font_family},
      effect: %{type: :shadow, color: {:contrast, :under}}
    }

    assert {:ok, literal} = Style.resolve(node, @theme, :literal)
    assert %Macaw.Layers.Color{} = literal.fill
    assert literal.stroke_width == @theme.font_size * 1.0
    assert literal.font_size == @theme.font_size
    assert {:ok, css} = Style.resolve(node, @theme, :css)
    assert css.stroke =~ "var(--mw-series-2"

    label = Map.put(@frame, :labels, [%{anchor: :title, text: "T", style: [{:field, "f"}]}])
    assert faults(label) == [{[:labels, 0, :style, 0], {:invalid_for, :label}}]

    # A name is judged against the theme the design draws in (#143): its own when it
    # carries one, the one given; with none, a well-formed name is the host's to define.
    nope = Map.put(@frame, :styles, %{"s" => %{fill: {:color, "nope"}}})
    undeclared = [{[:styles, "s", :fill, :color], {:undeclared, :color, "nope"}}]
    assert faults(Map.put(nope, :theme, "default")) == undeclared
    assert {:error, ^undeclared} = Document.check(nope, theme: @theme)
    assert faults(nope) == []

    assert faults(Map.put(@frame, :styles, %{"s" => %{fill: {:color, "Not A Word"}}})) ==
             [{[:styles, "s", :fill, :color], {:type, :color}}]

    # Through the Frame: a context theme defining a host's name draws its custom property;
    # one lacking it draws the Frame invalid with the fault, never a substituted color.
    host =
      update_in(Host.fixture("line"), [:settings, "design"], fn design ->
        design
        |> Map.put(:styles, %{"rain" => %{stroke: %{type: :solid, color: {:color, "chart_rain"}}}})
        |> Map.update!(:layers, fn [layer] -> [Map.put(layer, :style, "rain")] end)
      end)

    house =
      Theme.new!(name: "house", colors: %{"chart_rain" => Macaw.Layers.Color.parse!("#2e86c1")})

    drawn = Host.value(host, context_opts: [theme: house, mode: :socketless])
    assert drawn.faults == []
    assert Host.render(drawn, host) =~ ~s|stroke="var(--mw-chart-rain, #2e86c1)"|

    refused = Host.value(host, context_opts: [mode: :socketless])

    assert refused.faults == [
             {["design", :styles, "rain", :stroke, :color], {:undeclared, :color, "chart_rain"}}
           ]

    assert Host.render(refused, host) =~ ~s|data-mw-drawn="invalid"|
    refute Host.render(refused, host) =~ "chart-rain"

    unknown = Macaw.Layers.Color.rgb(128, 128, 128)

    {:ok, scale} =
      Macaw.Draw.Scale.new(:ordinal,
        domain: ["ok"],
        range: [Macaw.Layers.Color.rgb(0, 128, 0)],
        unknown: unknown
      )

    bound = %{fill: {:field, "state"}}

    assert Style.bind(bound, %{"state" => "late"}, %{"color" => scale}, :literal) == %{
             fill: unknown
           }

    assert Style.bind(bound, %{"state" => nil}, %{"color" => scale}, :literal) == %{fill: :none}
  end

  # document-style-palette
  @tag verifies: ["spec/02-document.md#document-style-palette"]
  test "style: \"warning\" draws the theme's warning entry, a design entry \"warning\" wins over it, a theme swap restyles an element naming a palette name, and an undeclared name is {:undeclared, :style, name}",
    do: document_style_palette()

  defp document_style_palette do
    {:ok, palette} = Theme.style(@theme, "warning")
    assert Style.lookup(%{}, "warning", @theme) == Parts.normalize(palette)

    own = %{"warning" => %{fill: %{type: :solid, color: {:color, "info"}}}}

    assert Style.lookup(own, "warning", @theme) == %{
             fill: %{type: :solid, color: {:color, "info"}}
           }

    {:ok, light} = Style.resolve(Style.lookup(%{}, "warning", @theme), @theme, :literal)
    dark_theme = Theme.dark()
    {:ok, dark} = Style.resolve(Style.lookup(%{}, "warning", dark_theme), dark_theme, :literal)
    refute light.fill == dark.fill

    layer = Map.put(@frame, :layers, [%{kind: "line", style: "nope"}])
    assert faults(layer) == [{[:layers, 0, :style], {:undeclared, :style, "nope"}}]
  end

  # document-style-resolution
  @tag verifies: ["spec/02-document.md#document-style-resolution"]
  test "one style resolves to var(--mw-…, literal) under :css and to the literal under :literal, its parts projected to the element keys; bind/4 reads a field binding from a datum, an unknown category to the scale's unknown and nil to :none",
    do: document_style_resolution()

  defp document_style_resolution do
    node = %{
      fill: %{type: :solid, color: {:color, "bad"}, opacity: 0.5},
      stroke: %{type: :solid, color: {:field, "c"}, width: 2, join: :round}
    }

    {:ok, css} = Style.resolve(node, @theme, :css)
    {:ok, literal} = Style.resolve(node, @theme, :literal)

    assert css.fill == "var(--mw-bad, #c23238)"
    assert literal.fill == Macaw.Layers.Color.rgb(194, 50, 56)

    assert Map.take(css, [:fill_opacity, :stroke_width, :stroke_linejoin]) == %{
             fill_opacity: 0.5,
             stroke_width: 2,
             stroke_linejoin: :round
           }

    assert css.stroke == {:field, "c"}

    {:ok, scale} =
      Macaw.Draw.Scale.new(:ordinal,
        domain: ["a"],
        range: [Macaw.Layers.Color.rgb(1, 2, 3)],
        unknown: :none
      )

    assert Style.bind(css, %{"c" => "a"}, %{"color" => scale}, :css).stroke == "#010203"
    assert Style.bind(css, %{"c" => "b"}, %{"color" => scale}, :css).stroke == :none
    assert Style.bind(css, %{}, %{"color" => scale}, :css).stroke == :none
  end

  # document-style-extends
  @tag verifies: ["spec/02-document.md#document-style-extends"]
  test "extends keeps the parent's stroke color under a child's width; a solid fill over a linear one replaces the type and keeps the opacity; a partial part keeps the type under it; a two-style cycle is :cycle at both paths",
    do: document_style_extends()

  defp document_style_extends do
    styles = %{"heavy" => %{extends: "axis", stroke: %{width: 2}}}
    {:ok, axis} = Theme.style(@theme, "axis")
    heavy = Style.lookup(styles, "heavy", @theme)
    assert heavy.stroke.width == 2
    assert heavy.stroke.color == Parts.normalize(axis).stroke.color

    linear = %{fill: %{type: :linear, stops: [], opacity: 0.4}}

    assert Style.merge(linear, %{fill: %{type: :solid, color: {:color, "a"}}}) == %{
             fill: %{type: :solid, color: {:color, "a"}, opacity: 0.4}
           }

    assert Style.merge(linear, %{fill: %{opacity: 1}}).fill.type == :linear

    cycle = Map.put(@frame, :styles, %{"a" => %{extends: "b"}, "b" => %{extends: "a"}})
    assert faults(cycle) == [{[:styles, "a"], :cycle}, {[:styles, "b"], :cycle}]
  end

  # document-style-stack
  @tag verifies: ["spec/02-document.md#document-style-stack"]
  test "[:series, :emphasis] lays emphasis over series; a trailing inline node edits only its site; {:field, \"health\"} lays the style its value names per datum, nothing for nil or an unknown name; an undeclared field in an entry is a fault at the entry",
    do: document_style_stack()

  defp document_style_stack do
    styles = %{
      "series" => %{stroke: %{width: 1}, opacity: 0.5},
      "emphasis" => %{stroke: %{width: 3}}
    }

    assert Style.stack(styles, ["series", "emphasis"], @theme) == %{
             stroke: %{width: 3},
             opacity: 0.5
           }

    local = Style.stack(styles, ["series", %{opacity: 1}], @theme)
    assert local == %{stroke: %{width: 1}, opacity: 1}
    assert Style.lookup(styles, "series", @theme).opacity == 0.5

    pick = fn value -> [pick: fn "health" -> value end] end

    assert Style.stack(styles, [{:field, "health"}], @theme, pick.("emphasis")) == %{
             stroke: %{width: 3}
           }

    assert Style.stack(styles, [{:field, "health"}], @theme, pick.(nil)) == %{}
    assert Style.stack(styles, [{:field, "health"}], @theme, pick.("nope")) == %{}

    design =
      Map.merge(@frame, %{
        slots: %{"s" => %{fields: ["t"]}},
        layers: [%{kind: "line", data: "s", style: ["series", {:field, "health"}]}],
        styles: styles
      })

    assert faults(design) == [{[:layers, 0, :style, 1], {:undeclared, :field, "health"}}]
  end

  # document-style-precedence
  @tag verifies: ["spec/02-document.md#document-style-precedence"]
  test "a selected state lays over a field-chosen style and under a trailing local edit; a nearer container's part default is over a farther one's kind entry",
    do: document_style_precedence()

  defp document_style_precedence do
    styles = %{"hot" => %{opacity: 0.2}, "selected" => %{opacity: 0.9, stroke: %{width: 4}}}
    stack = Style.with_state([{:field, "f"}, %{stroke: %{width: 1}}], "selected")
    laid = Style.stack(styles, stack, @theme, pick: fn "f" -> "hot" end)
    assert laid == %{opacity: 0.9, stroke: %{width: 1}}

    farther = %{"line" => %{stroke: %{width: 2}}}
    nearer = %{stroke: %{width: 5}}
    inherited = %Inherited{style: Defaults.layer([farther, nearer], "line"), theme: @theme}
    assert Style.stack(%{}, [], inherited) == %{stroke: %{width: 5}}
  end

  # document-style-units
  @tag verifies: ["spec/02-document.md#document-style-units"]
  test "pt, mm and em convert to the same user units on SVG and canvas, em against the inherited font size; pct at a stroke width is {:no_box, :width}, a unit at an opacity {:no_unit, :opacity}, and a pct marker size reads the layer's band",
    do: document_style_units()

  defp document_style_units do
    for size <- [{3, :pt}, {2, :mm}, {1.5, :em}] do
      node = %{stroke: %{type: :solid, color: {:color, "axis"}, width: size}}
      {:ok, svg} = Style.resolve(node, @theme, :css, font_size: 14)
      {:ok, canvas} = Style.resolve(node, @theme, :literal, font_size: 14)
      assert svg.stroke_width == canvas.stroke_width
    end

    assert Sizes.convert({3, :pt}, :width, %{}) == {:ok, 4.0}
    assert Sizes.convert({1.5, :em}, :width, %{font_size: 14}) == {:ok, 21.0}

    assert Document.check(
             Map.put(@frame, :styles, %{"s" => %{stroke: %{width: {50, :pct}}, opacity: {1, :pt}}})
           ) ==
             {:error,
              [
                {[:styles, "s", :opacity], {:no_unit, :opacity}},
                {[:styles, "s", :stroke, :width], {:no_box, :width}}
              ]}

    assert Sizes.marker({50, :pct}, %{band: 20}) == {:ok, 100.0}
    assert Sizes.marker({50, :pct}, %{}) == {:error, {:no_box, :size}}
  end

  # document-style-animations
  @tag verifies: ["spec/02-document.md#document-style-animations"]
  test "each built-in's keyframes are the table's; a string name that is no CSS identifier is {:unsafe, :animation}; iterations 0 runs nothing",
    do: document_style_animations()

  defp document_style_animations do
    assert Motion.keyframes(:pulse) ==
             {:ok, [{0, %{opacity: 1}}, {0.5, %{opacity: 0.35}}, {1, %{opacity: 1}}]}

    assert Motion.keyframes(:blink) ==
             {:ok,
              [
                {0, %{opacity: 1}},
                {0.4999, %{opacity: 1}},
                {0.5, %{opacity: 0}},
                {1, %{opacity: 0}}
              ]}

    {:ok, shake} = Motion.keyframes(:shake)

    assert Enum.map(shake, fn {at, %{x: x}} -> {at, x} end) == [
             {0, 0},
             {0.2, -3},
             {0.4, 3},
             {0.6, -3},
             {0.8, 3},
             {1, 0}
           ]

    assert Motion.keyframes(:spin) == {:ok, [{0, %{rotate: 0}}, {1, %{rotate: 360}}]}

    unsafe = Map.put(@frame, :styles, %{"s" => %{animation: %{name: "bad name;"}}})
    assert faults(unsafe) == [{[:styles, "s", :animation, :name], {:unsafe, :animation}}]
    assert Motion.animation(%{name: :pulse, iterations: 0}) == nil
  end

  # document-style-enter-exit
  @tag verifies: ["spec/02-document.md#document-style-enter-exit"]
  test "enter and exit parts resolve with their defaults in place; :explode's piece distances and turns are the formula's for i in 0..15; a name that is no part's built-in nor a string is a fault",
    do: document_style_enter_exit()

  defp document_style_enter_exit do
    assert Motion.presence(%{name: :fade}, :enter) ==
             {:ok, %{name: :fade, duration: 400, easing: :cubic_out}}

    assert Motion.presence(%{name: :explode, duration: 200}, :exit) ==
             {:ok, %{name: :explode, duration: 200, easing: :cubic_out}}

    pieces = Motion.explode(30, 20)

    for %{piece: i, distance: d, turn: turn} <- pieces do
      h = rem(7 * i, 16) / 15
      assert d == (0.6 + 0.4 * h) * (1.5 * 30 + 20)
      assert turn == rem(37 * i, 90) - 45
    end

    assert length(pieces) == 16

    assert Motion.presence(%{name: :explode}, :enter) ==
             {:error, [{[:name], {:enum, [:fade, :grow]}}]}

    assert faults(Map.put(@frame, :styles, %{"s" => %{enter: %{name: :explode}}})) ==
             [{[:styles, "s", :enter, :name], {:enum, [:fade, :grow]}}]
  end

  # document-functions-style
  @tag verifies: ["spec/02-document.md#document-functions-style"]
  property "resolve/3 of a node holding a variable answers a fault, never a raise; merge/2 is the §3.5 rule over generated part pairs; drawn/2 removes the fill of a line kind's style" do
    assert Style.resolve(%{opacity: Var.new("o")}, @theme, :css) ==
             {:error, [{[:opacity], {:unresolved, :var, "o"}}]}

    assert Style.resolve(Var.new("whole"), @theme, :css) ==
             {:error, [{[], {:unresolved, :var, "whole"}}]}

    paints = [:solid, :linear, :radial, :none]

    check all(
            t1 <- member_of(paints),
            t2 <- member_of(paints),
            o1 <- float(min: 0.0, max: 1.0),
            w <- integer(1..9)
          ) do
      under = %{stroke: %{type: t1, opacity: o1, width: w, color: {:color, "a"}}}
      over = %{stroke: %{type: t2, color: {:color, "b"}}}
      merged = Style.merge(under, over).stroke

      assert merged.type == t2 and merged.color == {:color, "b"}
      assert merged.width == w and merged.opacity == o1
    end

    {:ok, line} =
      Style.resolve(
        %{
          fill: %{type: :solid, color: {:color, "bad"}},
          stroke: %{type: :solid, color: {:color, "axis"}}
        },
        @theme,
        :literal
      )

    assert Map.keys(Style.drawn(line, [:stroke])) == [:stroke]
  end

  doctest Macaw.Frame.Style
  doctest Macaw.Frame.Style.Sizes
  doctest Macaw.Frame.Style.Motion
  doctest Macaw.Frame.Style.Defaults
  doctest Macaw.Frame.Style.Generated
end
