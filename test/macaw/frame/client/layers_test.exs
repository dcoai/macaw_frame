defmodule Macaw.Frame.Client.LayersTest do
  # The Frame's layers (spec/10 §2.6). Every layer renders SVG in this step: the canvas
  # layers, the text layer over a binary canvas and the choice of target are proposal
  # #12's, so `rendering-layers-order` (a tile, a binary layer with labels, a static and
  # an inferred axis in five layers) is tested there, where a layer can be off SVG.
  use ExUnit.Case, async: true

  import Macaw.Frame.Test.Host

  alias Macaw.Frame.Fixtures

  # rendering-layers-svg-only
  @tag verifies: ["spec/10-rendering.md#rendering-layers-svg-only"]
  test "rendering-layers-svg-only", do: rendering_layers_svg_only()

  defp rendering_layers_svg_only do
    # Every fixture outside live mode, and in live the fixtures whose layers all chose SVG.
    svg_only? = fn value ->
      Enum.all?(Macaw.Frame.Render.Target.targets(value), &match?({_, :svg, _}, &1))
    end

    assert Enum.any?(Fixtures.frame(), &svg_only?.(value(&1)))

    for fixture <- Fixtures.frame(),
        mode <- [:live, :socketless, :neutral, :print],
        value = value(fixture),
        mode != :live or svg_only?.(value) do
      html = render(value, fixture, mode: mode)

      # One svg root, no layer container and no layer of one.
      assert length(String.split(html, "<svg")) == 2, "#{fixture.name} #{mode}"
      refute html =~ "mw-frame-layers" or html =~ "mw-frame-layer\""

      # The root holds the scene as the SVG renderer writes it, byte for byte: the
      # segments' texts joined are that output (spec/10 §6), and it is written once, when
      # the value draws, never cut or written again by the render.
      # The root's own description comes first (spec/11 §3), then the scene.
      [_, inner] = Regex.run(~r/<svg[^>]*><desc id="f1-desc">[^<]*<\/desc>(.*)<\/svg>/s, html)
      # A drawing made with canvases in live mode writes them as SVG beneath the rest.
      {:ok, written} = Macaw.Draw.Render.to_string(value.drawing.scene, :svg, [])
      assert inner == IO.iodata_to_binary(Macaw.Frame.Render.svg(value.drawing))
      if value.drawing.canvases == [], do: assert(inner == written)
    end
  end
end
