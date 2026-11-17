defmodule Macaw.Frame.Client.MotionTest do
  # Motion as generated stylesheets and reduced motion (spec/10 §5, spec/11 §7), from
  # visualize's motion tests: the Frame's declared sheet, identities written where a layer
  # may move, and the reduced-motion rules no design turns off.
  use ExUnit.Case, async: true

  alias Macaw.Frame.Test.{A11y, Grid}

  defp moving_design(style) do
    A11y.line_design(%{styles: %{"s" => style}})
    |> put_in([:layers, Access.at(0), :style], "s")
  end

  # rendering-motion-declared
  @tag verifies: ["spec/10-rendering.md#rendering-motion-declared"]
  test "rendering-motion-declared", do: rendering_motion_declared()

  defp rendering_motion_declared do
    settings = %{"design" => moving_design(%{transition: %{stroke: %{duration: 300}}})}
    {:ok, declarations} = Macaw.Component.declarations(Macaw.Frame, settings)
    assert [sheet] = declarations.stylesheets
    {:ok, again} = Macaw.Component.declarations(Macaw.Frame, settings)
    assert again.stylesheets == [sheet]

    # At the path of its SHA-256, with no url( or @import.
    digest = :crypto.hash(:sha256, sheet) |> Base.encode16(case: :lower)
    assert Macaw.Component.Stylesheet.path(sheet) =~ digest
    refute sheet =~ "url(" or sheet =~ "@import"

    # A document that cannot move declares none.
    {:ok, still} = Macaw.Component.declarations(Macaw.Frame, %{"design" => A11y.line_design()})
    assert still.stylesheets == []
  end

  # rendering-motion-identity
  @tag verifies: ["spec/10-rendering.md#rendering-motion-identity"]
  test "rendering-motion-identity", do: rendering_motion_identity()

  defp rendering_motion_identity do
    # The grid's cells may move (a fill transition): every cell carries data-mw-id.
    {value, _now} = Grid.before(4, 4, render: :svg)
    ids = Regex.scan(~r/<rect [^>]*data-mw-id="/, value.drawing.svg)
    assert length(ids) == 16

    # A layer that cannot move writes none and draws as without motion.
    still = A11y.value(A11y.line_design(), %{"s" => A11y.line_rows()})
    refute Macaw.Frame.Render.svg(still.drawing) =~ "data-mw-id"
  end

  # a11y-motion-rule
  @tag verifies: ["spec/11-accessibility.md#a11y-motion-rule"]
  test "a11y-motion-rule", do: a11y_motion_rule()

  defp a11y_motion_rule do
    design =
      moving_design(%{
        transition: %{stroke: %{duration: 300}},
        animation: %{name: :pulse, duration: 900, iterations: :infinite}
      })

    {:ok, declarations} = Macaw.Component.declarations(Macaw.Frame, %{"design" => design})
    [sheet] = declarations.stylesheets
    assert sheet =~ "@media (prefers-reduced-motion: reduce)"
    assert sheet =~ "transition: none !important"
    assert sheet =~ "animation: none !important"

    # The canvas hooks read the media query at every draw and move nothing while it
    # matches; the SVG motion hook plays no exit.
    motion = File.read!("priv/static/macaw_frame/motion.js")
    assert motion =~ "(prefers-reduced-motion: reduce)"
    assert File.read!("priv/static/macaw_frame/motion_hook.js") =~ "reduced"

    # No server easing exists until the contract carries an easing clock (spec/01 §9):
    # under motion: :reduce and :full a moving domain draws its target on the tick it
    # changes, the same drawing either way.
    rows = A11y.line_rows()
    moved = Enum.map(rows, &Map.update!(&1, "y", fn y -> y * 2 end))

    drawn =
      for motion <- [:reduce, :full] do
        value = A11y.value(A11y.line_design(), %{"s" => rows})
        value = %{value | context: %{value.context | motion: motion}}
        {:ok, table} = Macaw.Data.Table.from(moved)
        Macaw.Frame.Value.delivery(value, "s", Macaw.Data.Delivery.new!(table))
      end

    [reduced, full] = Enum.map(drawn, &Macaw.Frame.Render.svg(&1.drawing))
    assert reduced == full
  end
end
