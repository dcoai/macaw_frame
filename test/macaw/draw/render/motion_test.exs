defmodule Macaw.Draw.Render.MotionTest do
  # Motion as generated stylesheets (spec/10 §5), from visualize's
  # test/visualize/chart/style_motion_test.exs: the sheet's classes and rules, and the SVG
  # renderer's classes, wrappers, oklch colors and exits in `:css` resolution.
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Macaw.Draw.IR.{Element, Motion}
  alias Macaw.Draw.Render
  alias Macaw.Draw.Render.Motion, as: Sheet

  doctest Sheet

  @fade [{:opacity, 300, :linear}]
  @color [{:fill, 200, :quad_in}, {:stroke, 200, :quad_in}]
  @pulse %{name: :pulse, duration: 1200, easing: :linear, iterations: :infinite, delay: 0}
  @spin %{name: :spin, duration: 800, easing: :cubic_in_out, iterations: 2, delay: 100}
  @grow %{name: :grow, duration: 300, easing: :linear}
  @reduced ~s|@media (prefers-reduced-motion: reduce) { [class*="mw-transition-"], [class*="mw-transition-"] * { transition: none !important } [class*="mw-animation-"], [class*="mw-enter-"] { animation: none !important } }|

  defp svg(node, opts \\ []) do
    {:ok, text} = Render.to_string(node, :svg, opts)
    text
  end

  # rendering-motion-sheet
  @tag verifies: [
         "spec/10-rendering.md#rendering-motion-sheet",
         "spec/10-rendering.md#rendering-motion"
       ]
  test "sheet/1 answers one class and rule per distinct part, the same part the same class in any sheet, oklch colors for a moving color, wrappers for animations and enters, and ends with the reduced-motion rule",
    do: rendering_motion_sheet()

  defp rendering_motion_sheet do
    styles = [
      %{transition: @fade, fill: "red"},
      %{transition: @fade},
      %{transition: @color, animation: @pulse},
      %{animation: @spin, enter: @grow},
      %{fill: "blue"}
    ]

    {css, classes} = Sheet.sheet(styles)

    parts = [
      {:transition, @fade},
      {:transition, @color},
      {:animation, @pulse},
      {:animation, @spin},
      {:enter, @grow}
    ]

    assert Map.keys(classes) |> Enum.sort() == Enum.sort(parts)
    assert length(Enum.uniq(Map.values(classes))) == 5

    for {kind, _value} = part <- parts do
      class = classes[part]
      assert String.starts_with?(class, "mw-#{kind}-")
      assert class == Sheet.class(part)
      # The same part has the same class in any sheet that holds it.
      {_, alone} = Sheet.sheet([%{kind => elem(part, 1)}])
      assert alone[part] == class
      assert length(Regex.scan(~r/\.#{class}[ ,]/, css)) == 1
    end

    fade = classes[{:transition, @fade}]
    assert css =~ ".#{fade}, :where(.#{fade}) * { transition: opacity 300ms linear; }"
    color = classes[{:transition, @color}]
    assert css =~ "transition: fill 200ms linear("
    assert css =~ "stroke-width 200ms linear("
    refute css =~ "all "

    pulse = classes[{:animation, @pulse}]

    assert css =~
             ".#{pulse} { animation: mw-pulse 1200ms linear 0ms infinite; transform-box: fill-box; transform-origin: center; }"

    grow = classes[{:enter, @grow}]

    assert css =~
             ".#{grow} { animation: mw-enter-grow 300ms linear 0ms 1; transform-box: fill-box; transform-origin: center; }"

    assert css =~ Motion.css_keyframes(:pulse)
    assert css =~ Motion.css_keyframes(:spin)
    assert css =~ Motion.css_keyframes({:enter, :grow})
    assert String.ends_with?(css, @reduced)
    refute css =~ "url(" or css =~ "@import"
    assert color != fade

    # oklch colors for a moving color, and wrappers for animations and enters, as the
    # renderer writes the drawing the sheet is of.
    moving = Element.rect(0, 0, 4, 4, %{fill: "#ffffff", stroke: "#000000", transition: @color})
    text = svg(moving)
    assert text =~ ~s|fill="oklch(1 0 0)"|
    assert text =~ ~s|stroke="oklch(0 0 0)"|
    assert text =~ ~s|class="#{color}"|

    under =
      svg(
        Element.group([Element.circle(0, 0, 1, %{fill: "var(--mw-red, #c23238)"})],
          style: %{transition: @color}
        )
      )

    assert under =~ ~s|fill="oklch(from var(--mw-red, #c23238) l c h / alpha)"|

    wrapped = svg(Element.rect(0, 0, 1, 1, %{animation: @spin, enter: @grow}))
    spin = classes[{:animation, @spin}]

    assert wrapped ==
             ~s|<g class="#{grow}"><g class="#{spin}"><rect height="1" width="1" x="0" y="0"/></g></g>|

    # No motion, no sheet; a host's keyframes name is held to a CSS identifier.
    assert Sheet.sheet([%{fill: "red"}, %{}]) == {"", %{}}
    assert {css, _} = Sheet.sheet([%{animation: %{@pulse | name: "wobble"}}])
    assert css =~ "animation: wobble 1200ms"
    refute css =~ "@keyframes wobble"

    assert Sheet.sheet([%{fill: "red"}, %{animation: %{@pulse | name: "a;}"}}]) ==
             {:error, [{[1, :animation], {:not_identifier, "a;}"}}]}

    assert {:error, [{[0, :transition, 0], {:unknown, :ease, "nope"}}]} =
             Sheet.sheet([%{transition: [{:fill, 1, :nope}]}])
  end

  # rendering-motion-svg-classes
  @tag verifies: ["spec/10-rendering.md#rendering-motion-svg-classes"]
  test "a moving node carries its classes and no style attribute, and a browser-free check of the sheet against the markup finds a rule for every motion class the markup uses",
    do: rendering_motion_svg_classes()

  defp rendering_motion_svg_classes do
    styles = [
      %{fill: "#3b6fa8", transition: @color, class: "mark"},
      %{opacity: 0.5, transition: @fade, animation: @pulse},
      %{enter: @grow, exit: %{name: :fade, duration: 200, easing: :linear}}
    ]

    nodes =
      for {style, i} <- Enum.with_index(styles) do
        Element.rect(i * 10, 0, 8, 8, style) |> Element.put_attr("data-mw-id", "f.1.#{i + 1}")
      end

    scene = Element.root(40, 10, children: [Element.group(nodes)])
    markup = svg(scene)
    {css, classes} = Sheet.sheet(styles)

    refute markup =~ ~r/\sstyle=/
    refute markup =~ "<style"
    assert markup =~ ~s|class="mark #{classes[{:transition, @color}]}"|

    used =
      for [_, value] <- Regex.scan(~r/class="([^"]*)"/, markup),
          class <- String.split(value),
          String.starts_with?(class, ["mw-transition-", "mw-animation-", "mw-enter-"]),
          uniq: true,
          do: class

    assert length(used) == 4

    for class <- used do
      assert css =~ ".#{class} {" or css =~ ".#{class}, :where(.#{class}) *",
             "no rule for #{class}"
    end

    # Each node's classes are classes/1's, in order.
    for style <- styles, class <- Sheet.classes(style), do: assert(class in used)

    # A node that names its identity and leaves carries its exit; one without does not.
    assert markup =~ ~s|data-mw-exit="[&quot;fade&quot;,200,[0,1],[20,0,8,8]|

    refute svg(Element.rect(0, 0, 1, 1, %{exit: %{name: :fade, duration: 1, easing: :linear}})) =~
             "data-mw-exit"

    # In :literal resolution no motion is written: the node draws its end state.
    literal = svg(scene, resolve: :literal)
    refute literal =~ "mw-transition-" or literal =~ "mw-animation-" or literal =~ "mw-enter-"
    refute literal =~ "oklch" or literal =~ "data-mw-exit"

    # A scene with no motion writes byte for byte what it wrote without the renderer's
    # motion step, in either resolution.
    still = Element.group([Element.rect(0, 0, 1, 1, %{fill: "red"})])
    assert svg(still) == svg(still, resolve: :literal)
  end
end
