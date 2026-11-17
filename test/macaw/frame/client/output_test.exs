defmodule Macaw.Frame.Client.OutputTest do
  # Output and printouts' frame side (spec/10 §10), from visualize's render and stylesheet
  # tests: a Frame renders completely without a socket at a given now, and to a
  # standalone SVG and a PNG.
  use ExUnit.Case, async: true

  import Macaw.Frame.Test.Host

  alias Macaw.Component.Context
  alias Macaw.Data.{Delivery, Schema, Table}
  alias Macaw.Frame.{Fixtures, Output}
  alias Macaw.Frame.Test.{A11y, Trace}

  # rendering-output-modes
  @tag verifies: ["spec/10-rendering.md#rendering-output-modes"]
  test "rendering-output-modes", do: rendering_output_modes()

  defp rendering_output_modes do
    for fixture <- Fixtures.frame(), mode <- [:socketless, :neutral, :print] do
      value = value(fixture, context_opts: [mode: mode])
      html = render(value, fixture, mode: mode)

      assert html =~ "<svg", "#{fixture.name} #{mode}"
      refute html =~ "<canvas", "#{fixture.name} #{mode}"
      assert html =~ "<desc" and html =~ "<table", "#{fixture.name} #{mode}"
      refute html =~ "aria-live"

      if mode in [:neutral, :print] do
        refute html =~ "phx-hook" or html =~ "<script" or html =~ "data-mw-token"
        refute html =~ "data-mw-events" or html =~ "phx-click"
      end
    end
  end

  @now ~U[2026-03-01 12:00:00Z]

  # rendering-output-now
  @tag verifies: ["spec/10-rendering.md#rendering-output-now"]
  test "rendering-output-now", do: rendering_output_now()

  defp rendering_output_now do
    design = %{
      slots: %{"s" => %{fields: ["t", "v"]}},
      frames: %{
        "main" => %{
          kind: "cartesian",
          viewport: %{scale: "x", span: 3600},
          scales: %{"x" => %{kind: :time}, "y" => %{kind: :linear, domain: [0, 100]}}
        }
      },
      layers: [%{kind: "line", data: "s", channels: %{"x" => "t", "y" => "v"}}]
    }

    schema = Schema.new!(%{"t" => %{type: :time, window: true}, "v" => %{type: :number}})

    rows =
      Table.new!([
        {"t", :time, for(i <- 0..120, do: DateTime.add(@now, -i * 60, :second))},
        {"v", :number, for(i <- 0..120, do: rem(i * 7, 100))}
      ])

    draw = fn ->
      {:ok, context} =
        Context.new(
          mode: :print,
          instance: "p",
          size: {400, 200},
          now: @now,
          bindings: %{"s" => %{"t" => "t", "v" => "v"}},
          schemas: %{"s" => schema}
        )

      value = Macaw.Frame.init(%{"design" => design}, context)
      value = Macaw.Frame.Value.delivery(value, "s", Delivery.new!(rows))
      {:ok, svg, _warnings} = Output.svg(value, context, [])
      svg
    end

    {calls, first} =
      Trace.count(draw, [
        {DateTime, :utc_now, 0},
        {DateTime, :utc_now, 1},
        {System, :os_time, 0},
        {System, :system_time, 1}
      ])

    assert Enum.all?(calls, fn {_mfa, n} -> n == 0 end), inspect(calls)
    assert draw.() == first
  end

  # rendering-output-svg
  @tag verifies: ["spec/10-rendering.md#rendering-output-svg"]
  test "rendering-output-svg", do: rendering_output_svg()

  defp rendering_output_svg do
    value = A11y.value(A11y.line_design(), %{"s" => A11y.line_rows()})
    {:ok, svg, warnings} = Output.svg(value, value.context, [])
    assert warnings == []
    assert String.starts_with?(svg, ~s(<svg xmlns="http://www.w3.org/2000/svg"))
    # Literal colors, no class rule left out and no reference to another file.
    refute svg =~ "var(--"
    refute svg =~ "url(http" or svg =~ "@import"
    assert svg =~ "<desc>"

    # A blended frame's document holds its blend rule, and only the rules its classes select.
    blended =
      A11y.line_design(%{styles: %{"b" => %{blend: :multiply}}})
      |> put_in([:layers, Access.at(0), :style], "b")

    value = A11y.value(blended, %{"s" => A11y.line_rows()})
    {:ok, svg, _warnings} = Output.svg(value, value.context, [])
    assert svg =~ ~s(<style data-mw-sheet="">)
    assert svg =~ ".mw-blend-multiply { mix-blend-mode: multiply; }"
    [style] = Regex.run(~r/<style data-mw-sheet="">(.*?)<\/style>/s, svg, capture: :all_but_first)
    classes = Output.classes(svg)

    for [selector] <- Regex.scan(~r/\.([A-Za-z0-9_-]+)/, style, capture: :all_but_first),
        do: assert(selector in classes or style =~ "mw-blend-multiply", selector)
  end

  @tag :resvg
  # rendering-output-svg
  @tag verifies: ["spec/10-rendering.md#rendering-output-svg"]
  test "a standalone SVG of a frame rasterizes with no css_references error" do
    value = A11y.value(A11y.line_design(), %{"s" => A11y.line_rows()})
    {:ok, svg, _warnings} = Output.svg(value, value.context, [])

    assert {:ok, _png, _warnings} =
             Macaw.Draw.Render.Raster.to_png(svg, Macaw.Frame.Test.Resvg.opts())
  end

  # rendering-output-embed
  @tag verifies: ["spec/10-rendering.md#rendering-output-embed"]
  test "rendering-output-embed", do: rendering_output_embed()

  defp rendering_output_embed do
    markup =
      ~s(<div><svg class="mw-frame-svg"><g class="mw-blend-screen"/></svg><svg class="x"></svg></div>)

    embedded = Output.embed(markup)
    assert embedded =~ ~s(<svg class="mw-frame-svg"><style data-mw-sheet="">)
    assert embedded =~ ".mw-blend-screen"
    # The first svg only.
    assert length(String.split(embedded, "data-mw-sheet")) == 2
    assert Output.embed(embedded) == embedded

    # Nothing to embed, or no svg: unchanged.
    plain = ~s(<svg class="not-ours"></svg>)
    assert Output.embed(plain) == plain

    assert Output.embed(~s(<div class="mw-frame-svg"></div>)) ==
             ~s(<div class="mw-frame-svg"></div>)

    assert {:error, _} = Output.embed(nil)
  end

  # rendering-output-png
  @tag :resvg
  @tag verifies: ["spec/10-rendering.md#rendering-output-png"]
  test "rendering-output-png" do
    for fixture <- Fixtures.frame() do
      value = value(fixture, context_opts: [mode: :print])
      {:ok, png, warnings} = Output.png(value, value.context, Macaw.Frame.Test.Resvg.opts())
      assert warnings == [], fixture.name
      assert Macaw.Frame.Test.PNG.size(png) == value.context.size, fixture.name
    end
  end
end
