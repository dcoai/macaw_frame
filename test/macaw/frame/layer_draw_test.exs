defmodule Macaw.Frame.LayerDrawTest do
  # The drawing rules every kind shares, inline labels and device pixels (spec/04 §1.7,
  # §1.8, §1.12), over the test kind Disc and the pure parts of Layer.Device.
  use ExUnit.Case, async: true

  alias Macaw.Data.{Schema, Table}
  alias Macaw.Draw.IR.{Element, Path}
  alias Macaw.Draw.Render
  alias Macaw.Frame.{Coordinates, Layer}
  alias Macaw.Frame.Layer.{Device, Label}
  alias Macaw.Frame.Test.LayerKinds.Disc
  alias Macaw.Layers.{Color, Theme}

  @frame %{
    kind: "cartesian",
    margin: %{top: 0, right: 0, bottom: 0, left: 0},
    scales: %{"x" => %{kind: :linear, domain: [0, 10]}, "y" => %{kind: :linear, domain: [0, 10]}}
  }

  defp model(frame \\ @frame) do
    {:ok, models} = Coordinates.registry([])

    {:ok, model} =
      Coordinates.realize(models, frame, %{layers: []}, name: "main", size: {100, 100})

    model
  end

  defp table(rows) do
    {:ok, table} = Table.from(rows)
    table
  end

  defp drawn(node, rows, opts \\ []) do
    {:ok, layer} = Layer.checked(node, Keyword.put(opts, :kind, Disc))
    {:ok, group} = Disc.draw(Map.put(layer, "frame", "main"), table(rows), model())
    group
  end

  defp svg(element) do
    {:ok, svg} = Render.to_string(element, :svg, [])
    svg
  end

  @rows [
    %{"t" => 0, "v" => 0, "s" => "a"},
    %{"t" => 5, "v" => 5, "s" => "b"},
    %{"t" => 10, "v" => 10, "s" => nil}
  ]
  @node %{kind: "disc", channels: %{"x" => "t", "y" => "v", "series" => "s"}}

  test "a layer draws one untranslated keyed group of the generator's own elements" do
    group = drawn(@node, @rows)
    assert group.style.class == "mw-layer mw-layer-disc"
    assert group.attrs["data-frame"] == "main"
    assert group.attrs["data-layer"] == "0"
    assert group.transform == nil
    [a, b, c] = group.children

    assert Map.take(a.attrs, [:cx, :cy, :r]) ==
             Map.take(Element.circle(0.0, 100.0, 3.0).attrs, [:cx, :cy, :r])

    assert {a.attrs["data-row"], b.attrs["data-row"], c.attrs["data-row"]} == {"0", "1", "2"}
  end

  test "series name their elements and paint them the series' role; a nil series names none" do
    [a, b, c] = drawn(@node, @rows).children
    assert a.attrs["data-series"] == "a" and b.attrs["data-series"] == "b"
    refute Map.has_key?(c.attrs, "data-series")
    assert a.style.fill =~ "var(--mw-series-1"
    assert b.style.fill =~ "var(--mw-series-2"
    refute Map.has_key?(c.style, :fill)
  end

  test "an unstyled layer's paint is its position's series role; a style's paint wins over the series" do
    group = drawn(%{@node | channels: %{"x" => "t", "y" => "v"}}, @rows, path: [:layers, 2])
    assert group.style.fill =~ "var(--mw-series-3"

    styled = drawn(Map.put(@node, :style, %{fill: {:color, "bad"}}), @rows)
    assert styled.style.fill =~ "var(--mw-bad"
    assert Enum.all?(styled.children, &(not Map.has_key?(&1.style, :fill)))
  end

  test "a nil field color is no paint, and a data color carries its cue" do
    rows = [%{"t" => 0, "v" => 0, "c" => "#ff0000"}, %{"t" => 1, "v" => 1, "c" => nil}]
    node = %{kind: "disc", channels: %{"x" => "t", "y" => "v"}, style: %{fill: {:field, "c"}}}
    [red, none] = drawn(node, rows).children
    assert red.attrs["data-mw-cue"] == "c"
    assert none.style.fill == :none
  end

  test "inside clips a doubled stroke to the shape, outside draws fill then a doubled outline clipped outside, double overlays a third-width outline" do
    stroke = %{stroke: %{color: {:color, "text"}, width: 3, placement: :inside}}
    [inside | _] = drawn(Map.put(@node, :style, stroke), @rows).children
    assert inside.style.stroke_width == 6
    assert inside.clip.keep == :inside

    outside =
      drawn(Map.put(@node, :style, put_in(stroke, [:stroke, :placement], :outside)), @rows)

    [fill, outline | _] = outside.children
    assert fill.style.stroke == :none
    assert outline.style.fill == :none and outline.style.stroke_width == 6
    assert outline.clip.keep == :outside

    double = drawn(Map.put(@node, :style, put_in(stroke, [:stroke, :placement], :double)), @rows)
    [_element, overlay | _] = double.children
    assert overlay.style.stroke_width == 1.0
  end

  test "a moving layer's elements carry data-mw-id by declared identity in name order, else by ordinal" do
    {:ok, schema} =
      Schema.new(%{"t" => %{type: :number}, "s" => %{type: :category, identity: true}})

    node = Map.put(@node, :transition, %{duration: 200})
    [a | _] = drawn(node, @rows, schema: schema).children
    assert a.attrs["data-mw-id"] == "main.0.s=a"

    [first | _] = drawn(node, @rows).children
    assert first.attrs["data-mw-id"] == "main.0.#0"
  end

  test "a labeled layer is the wrapper of an elements group and a labels group, labels in their own style" do
    node =
      Map.merge(@node, %{
        style: %{stroke: %{width: 4}},
        label: %{text: "v=\#{field(v)}", anchor: :right}
      })

    group = drawn(node, @rows)
    [elements, labels] = group.children
    assert elements.style.class == "mw-layer-elements"
    assert labels.style.class == "mw-layer-labels"
    [label | _] = labels.children
    assert label.content == "v=0"
    assert label.attrs.x == 4.0 and label.attrs.dy == "0.32em"
    assert label.style.text_anchor == :start
    refute Map.get(label.style, :stroke_width) == 4

    empty = drawn(node, [])
    assert [%{children: []}, %{children: []}] = empty.children
  end

  test "fit truncates to what fits with an ellipsis, hides all or nothing, and a short rectangle draws no fitted label" do
    theme = Theme.default()

    ctx = %{
      label: %{"text" => "abcdefghij", "fit" => :truncate, "style" => %{font_size: 10}},
      name: "rect",
      kind: Disc,
      theme: theme,
      mode: :css,
      model: model(),
      paint: {:fill, nil},
      static: %{}
    }

    child = %{element: Element.rect(0, 0, 36, 20), bounds: {0, 0, 36, 20}}
    assert Label.element(ctx, child, {18, 10}, "abcdefghij").content == "abcde…"

    hide = put_in(ctx, [:label, "fit"], :hide)
    assert Label.element(hide, child, {18, 10}, "abcdefghij") == nil
    assert Label.element(hide, child, {18, 10}, "abc").content == "abc"

    short = %{child | bounds: {0, 0, 36, 8}}
    assert Label.element(ctx, short, {18, 4}, "abc") == nil
  end

  test "outward and inward run along the ray beyond or inside the rim, anchored by side" do
    ctx = %{
      label: %{"text" => "x", "anchor" => :outward, "style" => %{}},
      name: "arc",
      kind: Disc,
      theme: Theme.default(),
      mode: :css,
      model: model(),
      paint: {:fill, nil},
      static: %{}
    }

    out = Label.element(ctx, %{element: Element.circle(0, 0, 1), radii: {0, 10}}, {5, 0}, "x")
    assert {out.attrs.x, out.attrs.y, out.style.text_anchor} == {14.0, 0.0, :start}

    inward =
      Label.element(
        put_in(ctx, [:label, "anchor"], :inward),
        %{element: Element.circle(0, 0, 1), radii: {0, 10}},
        {-5, 0},
        "x"
      )

    assert {inward.attrs.x, inward.style.text_anchor} == {-6.0, :start}
  end

  test "a contrast label inks against the composited color under it, as a theme role" do
    theme = Theme.default()
    ctx = %{theme: theme, mode: :css, paint: {:fill, nil}, static: %{}}
    dark = Label.under(%{element: Element.rect(0, 0, 1, 1, %{fill: "#000000"})}, ctx)
    pale = Label.under(%{element: Element.rect(0, 0, 1, 1, %{fill: "#ffffff"})}, ctx)
    light_ink = Label.ink(ctx, dark)
    dark_ink = Label.ink(ctx, pale)
    refute light_ink == dark_ink
    assert dark_ink =~ "var(--mw-text"

    assert Label.under(
             %{element: Element.rect(0, 0, 1, 1, %{fill: "#000000", fill_opacity: 0})},
             ctx
           ) ==
             %{Color.parse(Color.to_hex(theme.background)) | opacity: 1.0}
  end

  test "M4 keeps the first, lowest, highest and last point of each device pixel column of a run over the limit" do
    run = for i <- 0..999, do: {i / 100, :math.sin(i)}
    [reduced] = Device.m4([run], {0, 1, 40})
    assert length(reduced) <= 4 * 10
    assert hd(reduced) == hd(run) and List.last(reduced) == List.last(run)
    assert Device.m4([Enum.take(run, 10)], {0, 1, 40}) == [Enum.take(run, 10)]
    assert Device.limit(100, 2) == 800
  end

  test "a covered opaque point is left out and the last kept; every point is kept under the limit or when translucent" do
    points = for i <- 0..9, do: {i, 1.2, 1.4, :same}
    assert Device.covered(points, {0, 1, 4}, true) == [{9, 1.2, 1.4, :same}]
    assert Device.covered(points, {0, 1, 40}, true) == points
    assert Device.covered(points, {0, 1, 4}, false) == points
    refute Device.opaque?(%{opacity: 0.5})
    assert Device.opaque?(%{fill: "var(--mw-series-1, #000)"})
  end

  test "a path is cut at the claim's x with no curve changing shape" do
    path = Path.from_commands([{:M, 0, 0}, {:L, 10, 10}, {:L, 20, 0}])
    {settled, tail} = Device.cut(path, {5, 1})
    assert settled.commands == [{:M, 0, 0}, {:L, 5, 5.0}]
    assert tail.commands == [{:M, 5, 5.0}, {:L, 10, 10}, {:L, 20, 0}]

    cubic = Path.from_commands([{:M, 0, 0}, {:C, 0, 10, 10, 10, 10, 0}])
    {head, rest} = Device.cut(cubic, {5, 1})
    assert [{:M, 0, 0}, {:C, _, _, _, _, 5, _}] = head.commands
    assert [{:M, 5, _}, {:C, _, _, _, _, 10, 0}] = rest.commands

    assert Device.cut(path, {-1, 1}) == {Path.from_commands([]), path}
  end

  test "an instant is measured in seconds" do
    assert Device.measure(~U[1970-01-01 00:01:00Z]) == 60.0
    assert Device.measure(~D[1970-01-02]) == 86_400
    assert Device.measure(7) == 7
    assert Device.measure("x") == nil
  end

  test "drawing twice is byte-identical SVG" do
    assert svg(drawn(@node, @rows)) == svg(drawn(@node, @rows))
  end
end
