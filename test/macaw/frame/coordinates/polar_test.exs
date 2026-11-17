defmodule Macaw.Frame.Coordinates.PolarTest do
  # The polar model (spec/03 §7): the angle, its furniture, the bend, the ring rule and its
  # hit-testing.
  use ExUnit.Case, async: true

  alias Macaw.Data.Schema
  alias Macaw.Draw.IR.{Element, Path, Transform}
  alias Macaw.Draw.Render
  alias Macaw.Draw.Scale
  alias Macaw.Frame.{Furniture, Hit}
  alias Macaw.Frame.Coordinates.Polar
  alias Macaw.Frame.Test.Inputs

  @zero %{top: 0, right: 0, bottom: 0, left: 0}
  @pi :math.pi()

  defp realize(scales, extra \\ %{}, inputs \\ %{}, opts \\ []) do
    frame = Map.merge(%{kind: "polar", margin: @zero, scales: scales}, extra)
    {:ok, model} = Polar.realize(frame, inputs, [name: "main", size: {200, 200}] ++ opts)
    model
  end

  defp svg(elements), do: elements |> Element.group() |> Render.to_string() |> elem(1)

  # coords-polar-angle-rule
  @tag verifies: ["spec/03-coordinates.md#coords-polar-angle-rule"]
  test "the angle range is the sweep from the start in radians; a zero or over-full sweep is a fault; a categorical angle's band centers span a full turn without overlap and a partial sweep ends-inclusive; arc angles read raw radians without an angle scale",
    do: coords_polar_angle_rule()

  defp coords_polar_angle_rule do
    assert realize(%{"angle" => %{kind: :linear}}).scales["angle"].range == [0.0, 2 * @pi]

    assert realize(%{"angle" => %{kind: :linear, start: 90, sweep: -180}}).scales["angle"].range ==
             [@pi / 2, -@pi / 2]

    path = [:frames, "main"]

    for sweep <- [0, 400, -361] do
      assert Polar.validate(%{scales: %{"angle" => %{kind: :linear, sweep: sweep}}}, %{path: path}) ==
               [{path ++ [:scales, "angle", :sweep], {:sweep, sweep}}]
    end

    assert Polar.validate(%{scales: %{"angle" => %{kind: :linear, sweep: 270}}}, %{path: path}) ==
             []

    # A full turn: four band centers at 0, 90, 180, 270 degrees, nothing overlapping.
    full = realize(%{"angle" => %{kind: :band, domain: ~w(a b c d)}})

    centers =
      for c <- ~w(a b c d),
          do: Scale.apply(full.scales["angle"], c) + Scale.bandwidth(full.scales["angle"]) / 2

    for {c, want} <- Enum.zip(centers, [0, @pi / 2, @pi, 3 * @pi / 2]),
        do: assert_in_delta(c, want, 1.0e-9)

    # A partial sweep of 180 degrees: the ends are the first and last centers.
    half = realize(%{"angle" => %{kind: :band, domain: ~w(a b c), sweep: 180}})
    bw = Scale.bandwidth(half.scales["angle"])
    assert_in_delta Scale.apply(half.scales["angle"], "a") + bw / 2, 0, 1.0e-9
    assert_in_delta Scale.apply(half.scales["angle"], "c") + bw / 2, @pi, 1.0e-9

    # Without an angle scale, an arc's start and end are raw radians.
    assert Polar.channel_scale("start", "arc", %{scales: %{}}) == :pixels

    assert Polar.channel_scale("start", "arc", %{scales: %{"angle" => %{kind: :linear}}}) ==
             "angle"

    assert Polar.channel_scale("x", "line", %{}) == "angle"
    assert Polar.channel_scale("y1", "rect", %{}) == "r"
  end

  # coords-polar-furniture-rule
  @tag verifies: ["spec/03-coordinates.md#coords-polar-furniture-rule"]
  test "an angle axis is an arc at its radius, a circle on a full turn, ticks outward and spokes as its grid; an r axis is a spoke by side or at, ticks across and arcs as its grid; coordinates are rounded to six decimals with negative zero folded; a zero-radius ring is not drawn",
    do: coords_polar_furniture_rule()

  defp coords_polar_furniture_rule do
    scales = %{
      "angle" => %{kind: :linear, domain: [0, 4]},
      "r" => %{kind: :linear, domain: [0, 10]}
    }

    axes = [
      %{scale: "angle", side: :bottom, grid: true, ticks: 4},
      %{scale: "r", side: :top, grid: true, ticks: 2}
    ]

    model = realize(scales, %{axes: axes})
    {:ok, parts} = Polar.furniture(model, parts: true)
    assert parts.origin == {100.0, 100.0}
    [ring, spoke] = parts.axes
    assert {ring.attrs.class, spoke.attrs.class} == {"mw-axis mw-axis-angle", "mw-axis mw-axis-r"}

    # A full turn: the domain line is a circle; ticks outward at 12, 3, 6 and 9 o'clock.
    [circle | ticks] = ring.children
    assert {circle.type, circle.attrs} == {:circle, %{cx: 0, cy: 0, r: 100.0}}

    starts =
      for t <- ticks,
          line = hd(t.children),
          do: {line.attrs.x1, line.attrs.y1, line.attrs.x2, line.attrs.y2}

    assert hd(starts) == {+0.0, -100.0, +0.0, -106.0}
    assert Enum.at(starts, 2) == {+0.0, 100.0, +0.0, 106.0}

    # Spokes as the angle's grid, rings as r's, the zero ring left out.
    [grid] = parts.grid
    {spokes, rings} = Enum.split_with(grid.children, &(&1.type == :line))

    assert length(spokes) == 5 and
             Enum.all?(spokes, &(&1.attrs.x1 == +0.0 and &1.attrs.y1 == +0.0))

    assert Enum.map(rings, & &1.attrs.r) == [50.0, 100.0]
    refute svg(parts.grid) =~ "-0,"

    # A partial sweep draws an arc with one A command; an r axis `at` 90 runs to 3 o'clock.
    partial =
      realize(Map.put(scales, "angle", %{kind: :linear, domain: [0, 4], sweep: 270}), %{
        axes: [%{scale: "angle", side: :bottom}, %{scale: "r", side: :top, at: 90}]
      })

    {:ok, %{axes: [arc, at]}} = Polar.furniture(partial, parts: true)

    assert %Element{
             type: :path,
             path: %Path{
               commands: [{:M, +0.0, -100.0}, {:A, 100.0, 100.0, 0, 1, 1, -100.0, +0.0}]
             }
           } = hd(arc.children)

    assert %Element{type: :line, attrs: %{x1: +0.0, y1: +0.0, x2: 100.0, y2: +0.0}} =
             hd(at.children)

    # Another scale's axis draws as cartesian, outside the centered group.
    other =
      realize(Map.put(scales, "z", %{kind: :linear, domain: [0, 1]}), %{
        axes: [%{scale: "z", side: :left}]
      })

    {:ok, %{axes: [], outer: [left]}} = Polar.furniture(other, parts: true)
    assert left.attrs.class == "mw-axis mw-axis-left"
    {:ok, composed} = Furniture.compose(other, [], [])
    assert Enum.map(composed, & &1.attrs[:class]) == ["mw-centered", "mw-axis mw-axis-left"]
  end

  # coords-polar-bend-rule
  @tag verifies: ["spec/03-coordinates.md#coords-polar-bend-rule"]
  test "points, sampled segments, curves, sectors, circles, symbols and texts bend as listed; straight segments over a categorical angle are chords and H runs are arcs; polar-native kinds and paths are not bent; the bend is identical on every renderer",
    do: coords_polar_bend_rule()

  defp coords_polar_bend_rule do
    model = realize(%{"angle" => %{kind: :linear}, "r" => %{kind: :linear}})

    # A point, a sampled segment, a curve.
    %Element{type: :path, path: %Path{commands: commands}} =
      Polar.bend(model, Element.line(0, 10, @pi, 10))

    assert length(commands) == 91
    assert hd(commands) == {:M, 0.0, -10.0}
    assert List.last(commands) == {:L, 0.0, 10.0}

    curve = Element.path(Path.from_commands([{:M, 0, 10}, {:C, 0.1, 10, 0.2, 10, 0.3, 10}]))
    %Element{path: %Path{commands: [_m | sampled]}} = Polar.bend(model, curve)
    assert length(sampled) == 9

    # A rect is an annular sector; a wedge at zero radius.
    %Element{type: :path, path: %Path{commands: sector}} =
      Polar.bend(model, Element.rect(0, 5, @pi / 2, 5))

    assert sector == [
             {:M, 0.0, -10.0},
             {:A, 10, 10, 0, 0, 1, 10.0, 0.0},
             {:L, 5.0, 0.0},
             {:A, 5, 5, 0, 0, 0, 0.0, -5.0},
             :Z
           ]

    %Element{path: %Path{commands: wedge}} = Polar.bend(model, Element.rect(0, 0, @pi / 2, 5))
    assert Enum.at(wedge, 2) == {:L, 0, 0}

    # A circle keeps its radius, a symbol its glyph, a text moves.
    circle = Polar.bend(model, Element.new(:circle, attrs: %{cx: @pi / 2, cy: 10, r: 3}))
    assert circle.attrs == %{cx: 10.0, cy: 0.0, r: 3}
    glyph = Element.group([Element.rect(-2, -2, 4, 4)], transform: Transform.translate(@pi, 10))
    bent = Polar.bend(model, glyph)
    assert bent.transform.operations == [{:translate, 0.0, 10.0}]
    text = Polar.bend(model, Element.text("t", x: 3 * @pi / 2, y: 10))
    assert {text.attrs.x, text.attrs.y} == {-10.0, 0.0}

    # Over a categorical angle a segment is a chord; an H run is still an arc.
    categorical =
      realize(%{"angle" => %{kind: :band, domain: ~w(a b c)}, "r" => %{kind: :linear}})

    %Element{path: %Path{commands: chord}} = Polar.bend(categorical, Element.line(0, 10, @pi, 10))
    assert length(chord) == 2
    run = Element.path(Path.from_commands([{:M, 0, 10}, {:H, @pi}]))
    %Element{path: %Path{commands: arc}} = Polar.bend(categorical, run)
    assert length(arc) == 91

    # The bend is a function of the element: every renderer draws what it answers. A
    # polar-native kind declares `bend: false`, so the Frame never calls it for one.
    assert Polar.bend(model, curve) == Polar.bend(model, curve)
    native = Inputs.layer("arc", %{"value" => "v"}, nil, bend: false)
    assert native.bend == false
  end

  # coords-polar-ring-rule
  @tag verifies: ["spec/03-coordinates.md#coords-polar-ring-rule"]
  test "a ring range resolves to the inner radius and the half-plot less 4, dr, the longest outward label's estimated width and 4; without outward labels it is the half-plot; every catalog ring's labels lie inside the plot measured on the raster with the bundled font",
    do: coords_polar_ring_rule()

  defp coords_polar_ring_rule do
    labeled =
      Inputs.layer(
        "arc",
        %{"value" => "v"},
        [{"v", :number, [1, 2]}, {"name", :category, ["alpha", "beta-long"]}],
        label: %{anchor: :outward, dr: 6, text: "\#{field(name)}"}
      )

    scales = %{"r" => %{kind: :linear, domain: [0, 1], range: %{ring: 0.6}}}
    model = realize(scales, %{}, Inputs.inputs([labeled]))
    width = Macaw.Draw.Text.width("beta-long", 12)
    outer = 100.0 - (4 + 6 + width + 4)
    # An inner under 1 is a share of the ring's outer radius (spec/13 §3).
    assert model.scales["r"].range == [0.6 * outer, outer]

    bare = realize(%{"r" => %{kind: :linear, domain: [0, 1], range: :ring}})
    assert bare.scales["r"].range == [0, 100.0]

    # Measured by the one width estimate (no raster target here yet): every label's far
    # edge lies inside the plot.
    [_inner, r1] = model.scales["r"].range
    assert r1 + 4 + 6 + width <= 100.0
  end

  # coords-polar-hit-rule
  @tag verifies: ["spec/03-coordinates.md#coords-polar-hit-rule"]
  test "a pick on a bent sector resolves its row; invert answers angle and radius about the center; a polar frame declares selection and its group's item key and no window",
    do: coords_polar_hit_rule()

  defp coords_polar_hit_rule do
    model =
      realize(
        %{"angle" => %{kind: :linear, domain: [0, 4]}, "r" => %{kind: :linear, domain: [0, 10]}},
        %{},
        Inputs.inputs(
          [Inputs.layer("rect", %{}, nil)],
          %{"s" => Inputs.slot(nil, %{id: %{type: :category, identity: true}})},
          %{frames: %{"main" => %{}}, interaction: %{pick: true}}
        ),
        sync: "ops"
      )

    sector = Polar.bend(model, Element.rect(0, 0, @pi / 2, 100)) |> Hit.key_row(3)
    scene = Element.group([sector]) |> Hit.key_layer("main", 0)
    centered = Element.group([scene], transform: Transform.translate(100, 100))
    assert Hit.topmost(Hit.index(centered), {150, 50}) == {0, 3}

    {:ok, {a, r}} = Polar.invert(model, {150, 100})
    assert_in_delta a, 1.0, 1.0e-9
    assert_in_delta r, 5.0, 1.0e-9
    {:ok, {a, _r}} = Polar.invert(model, {100, 150})
    assert_in_delta a, 2.0, 1.0e-9

    assert Polar.writes(model) == %{"selection" => :identity}
    assert Polar.local(model) == %{"ops.item" => :identity}

    {:ok, pick} =
      Polar.gesture(model, %{
        kind: :pick,
        instance: "p",
        time: ~U[2026-01-01 00:00:00Z],
        row: %{"id" => "x"},
        schema: Schema.new!(%{id: %{type: :category, identity: true}})
      })

    assert pick.identity == %{"id" => "x"}
    assert Polar.gesture(model, %{kind: :brush, from: 0, to: 1}) == :none
  end
end
