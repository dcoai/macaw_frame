defmodule Macaw.Draw.Shape.MarksTest do
  # Bands, rules, x-bands and percentile bands (spec/07 §11–§14), from visualize's
  # band_test.exs, annotation_test.exs and percentile_band_test.exs.
  use ExUnit.Case, async: true

  alias Macaw.Draw.IR.{Element, Path}
  alias Macaw.Draw.Scale
  alias Macaw.Draw.Shape
  alias Macaw.Draw.Shape.{Area, Band, Line, PercentileBand, Rule, XBand}
  alias Macaw.Layers.Color

  doctest Band
  doctest Rule
  doctest XBand
  doctest PercentileBand

  @ok Color.rgb(42, 157, 143)
  @down Color.rgb(231, 111, 81)
  @degraded Color.rgb(233, 196, 106)

  # A day in three states, in pixels already; the third block is zero-width.
  @states [
    %{from: 0, to: 40, state: :ok},
    %{from: 40, to: 70, state: :down},
    %{from: 70, to: 70, state: :ok},
    %{from: 70, to: 100, state: :degraded}
  ]

  defp band do
    colors = %{ok: @ok, down: @down, degraded: @degraded}

    Band.new()
    |> Band.x0(:from)
    |> Band.x1(:to)
    |> Band.y(20)
    |> Band.height(12)
    |> Band.fill(fn d -> colors[d.state] end)
  end

  # shapes-band-rule
  @tag verifies: ["spec/07-draw-shapes.md#shapes-band-rule", "spec/07-draw-shapes.md#shapes-band"]
  test "a band draws one rect per datum from min edge with absolute width, class band and the fill when given; coinciding edges give a zero-width rect; an undefined coordinate draws nothing for that datum; generate_path folds the rects into one path",
    do: shapes_band_rule()

  defp shapes_band_rule do
    rects = Band.generate(band(), @states)
    assert Enum.all?(rects, &(&1.type == :rect))

    assert Enum.map(rects, & &1.attrs) == [
             %{x: 0, y: 20, width: 40, height: 12},
             %{x: 40, y: 20, width: 30, height: 12},
             %{x: 70, y: 20, width: 0, height: 12},
             %{x: 70, y: 20, width: 30, height: 12}
           ]

    assert Enum.map(rects, & &1.style) == [
             %{class: "band", fill: @ok},
             %{class: "band", fill: @down},
             %{class: "band", fill: @ok},
             %{class: "band", fill: @degraded}
           ]

    assert [%{attrs: %{x: 10, width: 40}, style: %{class: "band"}}] =
             Band.generate(Band.new(), [{50, 10}])

    assert [%{style: %{fill: {:series, 2}}}] =
             Band.new() |> Band.fill({:series, 2}) |> Band.generate([{0, 10}])

    assert Band.fill(Band.new(), "steelblue") == {:error, [{[], {:type, :fill}}]}

    # An undefined coordinate: the datum is not emitted.
    assert [_one] = Band.generate(Band.new(), [{0, 10}, {nil, 5}, {"a", 1}])

    assert band() |> Band.generate_path(@states) |> Path.to_string() ==
             "M0,20H40V32H0ZM40,20H70V32H40ZM70,20H70V32H70ZM70,20H100V32H70Z"

    assert Band.generate(band(), []) == []
    assert Band.generate_path(band(), []) == Path.new()
  end

  @t0 ~U[2024-01-01 00:00:00Z]
  @t1 ~U[2024-01-02 00:00:00Z]
  @noon ~U[2024-01-01 12:00:00Z]
  @six ~U[2024-01-01 06:00:00Z]
  @label_style %{
    font_size: 10,
    font_family: "sans-serif",
    text_anchor: :start,
    fill: :current_color
  }

  defp time_scale, do: Scale.new!(:time, domain: [@t0, @t1], range: [0, 240])
  defp linear, do: Scale.new!(:linear, domain: [0, 10], range: [0, 100])

  # shapes-annotations
  @tag verifies: [
         "spec/07-draw-shapes.md#shapes-annotations",
         "spec/07-draw-shapes.md#shapes-rule",
         "spec/07-draw-shapes.md#shapes-x-band"
       ]
  test "a rule is a group of a line at the mapped value and an optional label right of its top; an x band a group of a rect between the mapped edges and an optional label; no scale reads pixels; a value the scale cannot place draws nothing for its datum",
    do: shapes_annotations()

  defp shapes_annotations do
    [group] =
      Rule.new()
      |> Rule.scale(time_scale())
      |> Rule.y0(150)
      |> Rule.y1(10)
      |> Rule.label("deploy")
      |> Rule.generate([@noon])

    assert %Element{type: :group, style: %{class: "rule"}, children: [line, text]} = group

    assert %Element{
             type: :line,
             attrs: %{x1: 120.0, y1: 150, x2: 120.0, y2: 10},
             style: %{stroke: :current_color, stroke_width: 1}
           } = line

    assert %Element{type: :text, attrs: %{x: 120.0, y: 10, dx: 3, dy: 10}, content: "deploy"} =
             text

    assert text.style == @label_style

    events = [%{at: 2, name: "a", y: 50}, %{at: 7, name: nil, y: 50}]

    [first, second] =
      Rule.new()
      |> Rule.x(:at)
      |> Rule.scale(linear())
      |> Rule.y1(:y)
      |> Rule.label(:name)
      |> Rule.generate(events)

    assert [%{attrs: %{x1: 20.0, y2: 50}}, %{content: "a"}] = first.children
    assert [%{attrs: %{x1: 70.0}}] = second.children

    [plain] = Rule.new() |> Rule.label("x") |> Rule.label(nil) |> Rule.generate([33])
    assert [%{type: :line, attrs: %{x1: 33, y1: 0, x2: 33, y2: 100}}] = plain.children

    # A value the scale cannot place, and one that is no pixel, draw nothing.
    assert Rule.new() |> Rule.scale(time_scale()) |> Rule.generate([:never, @noon]) |> length() ==
             1

    assert Rule.generate(Rule.new(), ["a"]) == []

    [window] =
      XBand.new()
      |> XBand.scale(time_scale())
      |> XBand.y1(80)
      |> XBand.label("incident")
      |> XBand.generate([{@noon, @six}])

    assert %Element{type: :group, style: %{class: "x-band"}, children: [rect, label]} = window
    assert rect.attrs == %{x: 60.0, y: 0, width: 60.0, height: 80}
    assert rect.style == %{fill: Color.rgb(119, 119, 119, 0.2)}
    assert label.attrs == %{x: 60.0, y: 0, dx: 3, dy: 10}
    assert label.content == "incident"

    windows = [%{from: 1, to: 3, color: @ok, note: "w1"}, %{from: 5, to: 6}]

    [w1, w2] =
      XBand.new()
      |> XBand.x0(:from)
      |> XBand.x1(:to)
      |> XBand.scale(linear())
      |> XBand.fill(:color)
      |> XBand.label(:note)
      |> XBand.generate(windows)

    assert [%{attrs: %{x: 10.0, width: 20.0}, style: %{fill: @ok}}, %{content: "w1"}] =
             w1.children

    assert [%{attrs: %{x: 50.0, width: 10.0}, style: style}] = w2.children
    assert style == %{}

    [ordered] = XBand.new() |> XBand.y0(90) |> XBand.y1(30) |> XBand.generate([{0, 5}])
    assert [%{attrs: %{y: 30, height: 60}}] = ordered.children

    assert XBand.new() |> XBand.scale(linear()) |> XBand.generate([{0, :later}]) == []
    assert Rule.scale(Rule.new(), %{}) == {:error, [{[], {:type, :scale}}]}
  end

  # Six samples in pixels; the fourth is undefined, so every path splits.
  @samples [
    %{x: 0, p5: 90, p25: 70, p50: 50, p75: 30, p95: 10},
    %{x: 20, p5: 80, p25: 60, p50: 45, p75: 35, p95: 20},
    %{x: 40, p5: 95, p25: 75, p50: 55, p75: 25, p95: 5},
    %{x: 60, p5: nil, p25: nil, p50: nil, p75: nil, p95: nil},
    %{x: 80, p5: 85, p25: 65, p50: 40, p75: 30, p95: 15},
    %{x: 100, p5: 70, p25: 55, p50: 50, p75: 45, p95: 30}
  ]

  defp percentiles do
    PercentileBand.new()
    |> PercentileBand.x(:x)
    |> PercentileBand.median(:p50)
    |> PercentileBand.inner({:p25, :p75})
    |> PercentileBand.outer({:p5, :p95})
  end

  defp defined?(d), do: d.p50 != nil

  # shapes-percentile-band-rule
  @tag verifies: [
         "spec/07-draw-shapes.md#shapes-percentile-band-rule",
         "spec/07-draw-shapes.md#shapes-percentile-band"
       ]
  test "the outer and inner bands are the areas of their pairs and the median the line, under one curve and defined predicate; an unset part is nil; nothing set is three nils",
    do: shapes_percentile_band_rule()

  defp shapes_percentile_band_rule do
    assert PercentileBand.generate(percentiles(), Enum.filter(@samples, &defined?/1)) == %{
             outer: "M0,10L20,20L40,5L80,15L100,30L100,70L80,85L40,95L20,80L0,90Z",
             inner: "M0,30L20,35L40,25L80,30L100,45L100,55L80,65L40,75L20,60L0,70Z",
             median: "M0,50L20,45L40,55L80,40L100,50"
           }

    {:ok, band} =
      PercentileBand.curve(PercentileBand.defined(percentiles(), &defined?/1), :monotone_x)

    %{outer: outer, inner: inner, median: median} = PercentileBand.generate(band, @samples)

    area = fn lo, hi ->
      {:ok, area} =
        Area.new()
        |> Area.x(:x)
        |> Area.y0(lo)
        |> Area.y1(hi)
        |> Area.defined(&defined?/1)
        |> Area.curve(:monotone_x)

      Area.generate(area, @samples)
    end

    {:ok, line} =
      Line.new()
      |> Line.x(:x)
      |> Line.y(:p50)
      |> Line.defined(&defined?/1)
      |> Line.curve(:monotone_x)

    assert outer == area.(:p5, :p95)
    assert inner == area.(:p25, :p75)
    assert median == Line.generate(line, @samples)

    # The gap splits every path, without the predicate too: a nil coordinate is undefined.
    %{outer: split, median: broken} = PercentileBand.generate(percentiles(), @samples)
    assert split == "M0,10L20,20L40,5L40,95L20,80L0,90ZM80,15L100,30L100,70L80,85Z"
    assert broken == "M0,50L20,45L40,55M80,40L100,50"

    assert PercentileBand.generate(PercentileBand.new(), [{0, 1}]) ==
             %{outer: nil, inner: nil, median: nil}

    assert %{outer: nil, inner: "M" <> _, median: nil} =
             percentiles()
             |> PercentileBand.outer(nil)
             |> PercentileBand.median(nil)
             |> PercentileBand.generate(@samples)

    assert %{outer: %Path{}, inner: %Path{}, median: %Path{}} =
             PercentileBand.generate_path(percentiles(), @samples)

    assert PercentileBand.inner(PercentileBand.new(), {:a}) == {:error, [{[], {:type, :pair}}]}
  end

  test "the facade reaches every band, rule, x-band and percentile-band setting" do
    shape =
      Shape.band()
      |> Shape.x0(:from)
      |> Shape.x1(:to)
      |> Shape.y(5)
      |> Shape.height(3)
      |> Shape.fill(:state)

    assert [%Element{type: :rect, attrs: %{y: 5, height: 3}, style: %{fill: @ok}}] =
             Shape.generate(shape, [%{from: 1, to: 2, state: @ok}])

    assert Shape.generate_path(shape, [%{from: 1, to: 2}]) |> Path.to_string() == "M1,5H2V8H1Z"

    [group] =
      Shape.rule()
      |> Shape.x(:at)
      |> Shape.scale(linear())
      |> Shape.y0(5)
      |> Shape.y1(15)
      |> Shape.label(:name)
      |> Shape.generate([%{at: 5, name: "mid"}])

    assert [%{attrs: %{x1: 50.0, y1: 5, y2: 15}}, %{content: "mid"}] = group.children
    assert Shape.generate_path(Shape.rule(), [1]) |> elem(0) == :error

    {:ok, pb} =
      Shape.percentile_band()
      |> Shape.x(:x)
      |> Shape.median(:p50)
      |> Shape.inner({:p25, :p75})
      |> Shape.outer({:p5, :p95})
      |> Shape.defined(&defined?/1)
      |> Shape.curve(:step_after)

    assert %{median: "M0,50H20V45H40V55M80,40H100V50"} = Shape.generate(pb, @samples)
  end
end
