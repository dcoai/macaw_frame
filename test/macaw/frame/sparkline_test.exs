defmodule Macaw.Frame.SparklineTest do
  # The Sparkline (spec/01 §6).
  use ExUnit.Case, async: true

  import Macaw.Frame.Test.Host, only: [context: 2]

  alias Macaw.Component
  alias Macaw.Component.Assigns
  alias Macaw.Frame.{Fixtures, Sparkline}

  @modes [:live, :socketless, :neutral, :print]

  defp spark(name) do
    Enum.find(Fixtures.sparkline(), &(&1.name == name))
  end

  defp render(fixture, mode, drawn \\ :live) do
    {:ok, settings} = Component.settings(Sparkline, fixture.settings)
    {:ok, declarations} = Component.declarations(Sparkline, fixture.settings)

    {:ok, assigns} =
      Assigns.new(
        context: context(fixture, mode: mode, size: {120, 18}),
        settings: settings,
        declarations: declarations,
        drawn: drawn,
        deliveries: fixture.deliveries,
        value: nil
      )

    Sparkline.render(:content, assigns) |> Phoenix.HTML.safe_to_string()
  end

  # components-sparkline-rule
  @tag verifies: ["spec/01-components.md#components-sparkline-rule"]
  test "the Sparkline over a delivery renders a span holding a named svg and its sentence in every mode, with no axis, legend, label, hook or event wire; its budget is four rows a pixel for a line and one per two for bars; with a design it draws the design's layers and none of its furniture",
    do: components_sparkline_rule()

  defp components_sparkline_rule do
    for fixture <- Fixtures.sparkline(), mode <- @modes do
      html = render(fixture, mode)
      where = "#{fixture.name} #{mode}"

      # Phrasing content: a span holding the image and its sentence, and nothing that is
      # not phrasing content.
      assert html =~ ~r/^<span class="mw-sparkline" id="f1-spark"/, where
      refute html =~ ~r/<(div|p|table|ul|ol|h[1-6]|section)[\s>]/, where

      [_, label] = Regex.run(~r/<svg[^>]* role="img"[^>]* aria-label="([^"]+)"/, html)
      assert label != ""
      assert html =~ ~s(aria-describedby="f1-spark-text")

      [_, sentence] =
        Regex.run(~r/<span class="mw-frame-hidden" id="f1-spark-text">([^<]+)</, html)

      assert sentence =~ ~r/^#{Regex.escape(label)}: from .+ to .+; least .+, greatest .+\.$/,
             where

      # No furniture, no hook and no event wire.
      for absent <- [
            "mw-axis",
            "mw-legend",
            "mw-label",
            "mw-grid",
            "phx-hook",
            "phx-click",
            "phx-value-",
            "tabindex"
          ],
          do: refute(html =~ absent, "#{where}: #{absent}")
    end

    # The label: the setting, else the y field's label; the sentence in the field's unit.
    assert render(spark("spark extremes"), :live) =~ ~s(aria-label="Latency")
    line = render(spark("spark line"), :live)
    assert line =~ ~s(aria-label="p50")
    assert line =~ ~r/from 20 ms to [\d.]+ ms; least [\d.]+ ms, greatest [\d.]+ ms\./

    # The marks: the last reading, or the least and greatest, carry a point; none with "none".
    circles = &length(Regex.scan(~r/mw-layer-circle/, &1))
    assert circles.(line) == 1
    assert circles.(render(spark("spark extremes"), :live)) == 2
    assert circles.(render(spark("spark bar"), :live)) == 0

    # Its drawn states are notices in a span.
    stale = render(spark("spark line"), :live, :stale)
    assert stale =~ ~s(<span class="mw-drawn mw-drawn-stale" data-mw-drawn="stale">)
    refute stale =~ ~r/<p[\s>]/

    # The budget is its pixels.
    for {w, line_rows, bar_rows} <- [{120, 480, 60}, {121.5, 488, 61}] do
      assert Sparkline.budget("values", %{"kind" => "line"}, {w, 18}) == line_rows
      assert Sparkline.budget("values", %{"kind" => "area"}, {w, 18}) == line_rows
      assert Sparkline.budget("values", %{"kind" => "bar"}, {w, 18}) == bar_rows
    end

    # It writes no state, shares no key and emits no event.
    {:ok, declarations} = Component.declarations(Sparkline, %{})
    assert declarations.isolation == :pure
    assert {declarations.writes, declarations.local, declarations.events} == {%{}, %{}, []}
    assert declarations.slots["values"].requires["x"].window == true

    # With a design: the design's layers, none of its furniture (the fixture's design has
    # two axes, a grid and a title label).
    design = spark("spark design")
    assert design.settings["design"].frames["main"].axes != []
    html = render(design, :live)
    assert html =~ "mw-layer-line"
    refute html =~ "mw-axis" or html =~ "mw-grid" or html =~ "mw-label"

    assert Map.keys(
             Component.declarations(Sparkline, design.settings)
             |> elem(1)
             |> Map.get(:slots)
           ) == ["series"]
  end
end
