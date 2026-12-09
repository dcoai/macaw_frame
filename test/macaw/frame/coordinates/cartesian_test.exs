defmodule Macaw.Frame.Coordinates.CartesianTest do
  # The cartesian model (spec/03 §6) and what a model writes (§5), with its inversion (§4.3).
  use ExUnit.Case, async: true

  alias Macaw.Data.Schema
  alias Macaw.Draw.Scale
  alias Macaw.Frame.Coordinates.Cartesian
  alias Macaw.Frame.Document.Validator
  alias Macaw.Frame.{Hit, Writes}
  alias Macaw.Frame.Test.{Inputs, Kinds, Work}

  @t0 ~U[2026-05-01 00:00:00Z]

  defp realize(frame, inputs \\ %{}, opts \\ []) do
    {:ok, model} =
      Cartesian.realize(
        Map.put_new(frame, :kind, "cartesian"),
        inputs,
        [name: "main", size: {600, 400}] ++ opts
      )

    model
  end

  defp gesture(kind, extra \\ %{}),
    do: Map.merge(%{kind: kind, instance: "chart-1", time: @t0}, extra)

  # coords-cartesian-place-rule
  @tag verifies: ["spec/03-coordinates.md#coords-cartesian-place-rule"]
  test "position channels land at band centers and edge channels at band edges, offsets inside; unplaceable readings drop a row or break a path; the default margin is 20, 20, 30, 40",
    do: coords_cartesian_place_rule()

  defp coords_cartesian_place_rule do
    frame = %{
      margin: %{top: 0, right: 0, bottom: 0, left: 0},
      scales: %{
        "x" => %{kind: :band, domain: ["a", "b"]},
        "y" => %{kind: :linear, domain: [0, 10]},
        "x_offset" => %{kind: :band, domain: ["p", "q"]}
      }
    }

    model = realize(frame)
    assert model.scales["x_offset"].range == [0, 300.0]
    assert Cartesian.position(model, "x", "b") == 450.0
    assert Cartesian.position(model, "x0", "b") == 300.0
    assert Cartesian.position(model, "x1", "b") == 600.0
    assert Cartesian.position(model, "x", "b", "q") == 300.0 + 150.0 + 75.0
    assert Cartesian.position(model, "x0", "a", "q") == 150.0
    assert Cartesian.place(model, {"a", 5}) == {150.0, 200.0}

    # Unplaceable readings place nothing.
    assert Cartesian.place(model, {"zz", 5}) == nil
    assert Cartesian.place(model, {"a", nil}) == nil
    assert Cartesian.position(model, "x", "a", "nope") == nil

    assert realize(%{}).margin == %{top: 20, right: 20, bottom: 30, left: 40}
    assert Cartesian.margin() == %{top: 20, right: 20, bottom: 30, left: 40}
  end

  # coords-cartesian-viewport-rule
  @tag verifies: ["spec/03-coordinates.md#coords-cartesian-viewport-rule"]
  @tag :gate
  test "a viewport scale's domain is the newest reading less the span per delivery and is never inferred; only its furniture redraws; a viewport on an undeclared or discrete scale is a fault; a 16x window adds under 60k reductions to a delivery",
    do: coords_cartesian_viewport_rule()

  defp coords_cartesian_viewport_rule do
    times = for s <- [0, 30, 90, 60], do: DateTime.add(@t0, s, :second)

    layer =
      Inputs.layer("line", %{"x" => "t", "y" => "v"}, [
        {"t", :time, times},
        {"v", :number, [1, 2, 3, 4]}
      ])

    frame = %{
      scales: %{"x" => %{kind: :time}, "y" => %{kind: :linear, domain: [0, 10]}},
      viewport: %{scale: "x", span: 60}
    }

    model = realize(frame, Inputs.inputs([layer]))
    hi = DateTime.add(@t0, 90, :second)
    assert model.scales["x"].domain == [DateTime.add(hi, -60, :second), hi]
    assert model.domains == %{"x" => [DateTime.add(hi, -60, :second), hi]}
    assert model.reads == ["s"]

    # A later delivery moves the viewport; the fixed y is reused, so only x's furniture redraws.
    later =
      Inputs.layer("line", %{"x" => "t", "y" => "v"}, [
        {"t", :time, [DateTime.add(@t0, 120, :second)]},
        {"v", :number, [1]}
      ])

    {:ok, again} =
      Macaw.Frame.Coordinates.refresh(model, {:delivery, "s"}, frame, Inputs.inputs([later]),
        name: "main",
        size: {600, 400}
      )

    assert again.realized == ["x"]
    assert again.scales["y"] == model.scales["y"]

    # A viewport on an undeclared or a discrete scale is a fault.
    path = [:frames, "main"]

    assert Cartesian.validate(%{scales: %{}, viewport: %{scale: "x", span: 1}}, %{path: path}) ==
             [{path ++ [:viewport], {:viewport, :scale}}]

    assert Cartesian.validate(
             %{scales: %{"x" => %{kind: :band}}, viewport: %{scale: "x", span: 1}},
             %{path: path}
           ) == [{path ++ [:viewport], {:viewport, :scale}}]

    # A 16× window: the viewport's added work on a delivery, pinned under 60,000 reductions.
    # Measured 2026-11-16: 26,199 reductions over 8,640 rows (16 × the 540 px plot).
    n = 16 * 540

    big =
      Inputs.layer("line", %{"x" => "t", "y" => "v"}, [
        {"t", :number, Enum.to_list(1..n)},
        {"v", :number, Enum.to_list(1..n)}
      ])

    inputs = Inputs.inputs([big])

    fixed = %{
      scales: %{
        "x" => %{kind: :linear, domain: [n - 540, n]},
        "y" => %{kind: :linear, domain: [0, n]}
      }
    }

    windowed =
      %{fixed | scales: %{fixed.scales | "x" => %{kind: :linear}}}
      |> Map.put(:viewport, %{scale: "x", span: 540})

    {plain, _} = Work.gate(fn -> realize(fixed, inputs) end)
    {viewport, model} = Work.gate(fn -> realize(windowed, inputs) end)
    assert model.scales["x"].domain == [n - 540, n]
    assert viewport - plain < 60_000
  end

  # coords-cartesian-gestures-rule
  @tag verifies: ["spec/03-coordinates.md#coords-cartesian-gestures-rule"]
  test "a brush on a band or log x is refused at the interaction's path; a moving brush sends only the group's brush key; a finished brush emits brush; a zoom within the served window and resolution emits nothing, one beyond it emits zoom with the extent",
    do: coords_cartesian_gestures_rule()

  defp coords_cartesian_gestures_rule do
    for kind <- [:band, :log] do
      design = %{
        frames: %{"main" => %{kind: "cartesian", scales: %{"x" => %{kind: kind}}}},
        interaction: %{brush: :x}
      }

      assert {:error, [{[:interaction, :brush], {:brush, :x_scale, ^kind}}]} =
               Validator.validate(design, models: Kinds.registry().models)
    end

    model = realize(%{scales: %{"x" => %{kind: :linear, domain: [0, 100]}}}, %{}, sync: "ops")
    # While it moves only the group's brush key travels, a window of domain values.
    assert Writes.follow(model, {:brush, %{from: 10, to: 20}}).attrs.class == "mw-brush"
    assert Cartesian.local(model)["ops.brush"] == :window

    {:ok, brush} = Cartesian.gesture(model, gesture(:brush, %{from: 60, to: 20}))
    assert {brush.name, brush.value, brush.identity} == {"brush", %{from: 20, to: 60}, nil}

    served = %{from: 0, to: 100}
    assert Cartesian.gesture(model, gesture(:zoom, %{from: 10, to: 70, served: served})) == :none
    assert Cartesian.gesture(model, gesture(:pan, %{from: 20, to: 80, served: served})) == :none
    {:ok, zoom} = Cartesian.gesture(model, gesture(:zoom, %{from: 10, to: 40, served: served}))
    assert {zoom.name, zoom.value} == {"zoom", %{from: 10, to: 40}}
    {:ok, pan} = Cartesian.gesture(model, gesture(:pan, %{from: 60, to: 120, served: served}))
    assert pan.value == %{from: 60, to: 120}
    {:ok, reset} = Cartesian.gesture(model, gesture(:reset))
    assert {reset.name, reset.value} == {"reset", nil}
  end

  # coords-cartesian-hit-rule
  @tag verifies: ["spec/03-coordinates.md#coords-cartesian-hit-rule"]
  test "the crosshair's nearest datum per series by x is found from the series arrays in domain units; the summary describes each axis by title, kind and range",
    do: coords_cartesian_hit_rule()

  defp coords_cartesian_hit_rule do
    layer =
      Inputs.layer("line", %{"x" => "t", "y" => "v", "series" => "h"}, [
        {"t", :number, [1, 2, 3, 1, 5]},
        {"v", :number, [10, 20, 30, 40, 50]},
        {"h", :category, ["a", "a", "a", "b", "b"]}
      ])

    frame = %{
      scales: %{"x" => %{kind: :linear}, "y" => %{kind: :linear, domain: [0, 60]}},
      axes: [%{scale: "x", side: :bottom, measure: %{unit: "s"}}, %{scale: "y", side: :left}]
    }

    inputs = Inputs.inputs([layer])
    model = realize(frame, inputs)
    series = Cartesian.series(model, inputs)
    assert series["a"] == %{x: [1, 2, 3], y: [10, 20, 30]}
    assert Cartesian.nearest(series, 2.2) == %{"a" => {2, 20}, "b" => {1, 40}}
    assert Cartesian.nearest(series, 4.9) == %{"a" => {3, 30}, "b" => {5, 50}}

    assert Cartesian.summary(model) == %{
             kind: "chart",
             axes: [
               %{scale: "x", side: :bottom, title: "s", kind: :linear, range: [1, 5]},
               %{scale: "y", side: :left, title: "y", kind: :linear, range: [0, 60]}
             ]
           }
  end

  # coords-invert-rule
  @tag verifies: ["spec/03-coordinates.md#coords-invert-rule"]
  test "invert answers the domain point for continuous cartesian and polar scales and through the projection's inverse, none outside or for discrete scales and layouts; data-mw-x and data-mw-y carry exactly the linear interpolation the scale applies, in component pixels, and only for linear or time scales",
    do: coords_invert_rule()

  defp coords_invert_rule do
    frame = %{
      box: [0.5, 0, 0.5, 1],
      scales: %{
        "x" => %{kind: :linear, domain: [0, 100]},
        "y" => %{kind: :time, domain: [@t0, DateTime.add(@t0, 3600, :second)]}
      }
    }

    model = realize(frame)
    assert model.plot == %{width: 240.0, height: 350}
    {:ok, {x, y}} = Cartesian.invert(model, {120.0, 175})
    assert x == 50.0
    assert DateTime.diff(y, @t0) == 1800

    attrs = Hit.attrs(model)
    left = 300 + 40
    assert attrs["data-mw-x"] == "0,100,#{left},#{left + 240},600"
    ms = DateTime.to_unix(@t0, :millisecond)
    assert attrs["data-mw-y"] == "#{ms},#{ms + 3_600_000},370,20,400"
    assert attrs["data-mw-plot"] == "#{left},20,#{left + 240},370"

    # The time y's mapping says it is time; the linear x's says nothing.
    assert attrs["data-mw-y-kind"] == "time"
    refute Map.has_key?(attrs, "data-mw-x-kind")

    # The written mapping is the scale's own linear interpolation.
    [d0, d1, x0, x1, _w] =
      attrs["data-mw-x"] |> String.split(",") |> Enum.map(&String.to_integer/1)

    for v <- [0, 13, 77, 100],
        do:
          assert(
            x0 + (v - d0) / (d1 - d0) * (x1 - x0) == Scale.apply(model.scales["x"], v) + left
          )

    # Discrete or non-linear scales: no inversion of a band, no client mapping of a log.
    band = realize(%{scales: %{"x" => %{kind: :band, domain: ["a"]}, "y" => %{kind: :linear}}})
    assert Cartesian.invert(band, {10, 10}) == :none
    log = realize(%{scales: %{"x" => %{kind: :log, domain: [1, 100]}, "y" => %{kind: :linear}}})
    assert {:ok, _} = Cartesian.invert(log, {10, 10})
    refute Map.has_key?(Hit.attrs(log), "data-mw-x")
    assert Map.has_key?(Hit.attrs(log), "data-mw-y")
  end

  # coords-writes-standard-rule
  @tag verifies: ["spec/03-coordinates.md#coords-writes-standard-rule"]
  test "each model's writes are the table's for a realized frame; a band x writes no window; no declared identity writes no selection; the Frame declares the union over its frames",
    do: coords_writes_standard_rule()

  defp coords_writes_standard_rule do
    schema = %{id: %{type: :category, identity: true}, t: %{type: :time}}
    slots = %{"s" => Inputs.slot(nil, schema)}
    layer = Inputs.layer("line", %{"x" => "t"}, nil)
    design = fn interaction -> %{frames: %{"main" => %{}}, interaction: interaction} end
    time = %{scales: %{"x" => %{kind: :time}}}

    picks = realize(time, Inputs.inputs([layer], slots, design.(%{pick: true, brush: :x})))
    assert Cartesian.writes(picks) == %{"selection" => :identity, "window" => :window}

    band =
      realize(
        %{scales: %{"x" => %{kind: :band}}},
        Inputs.inputs([layer], slots, design.(%{pick: true, brush: :x}))
      )

    assert Cartesian.writes(band) == %{"selection" => :identity}

    anonymous =
      realize(
        time,
        Inputs.inputs(
          [layer],
          %{"s" => Inputs.slot(nil, %{t: %{type: :time}})},
          design.(%{pick: true, zoom: :x})
        )
      )

    assert Cartesian.writes(anonymous) == %{"window" => :window}

    assert Writes.union(%{"a" => band, "b" => anonymous}) == %{
             "selection" => :identity,
             "window" => :window
           }

    assert Writes.union([]) == %{}
  end

  # coords-writes-local-rule
  @tag verifies: ["spec/03-coordinates.md#coords-writes-local-rule"]
  test "a frame with a sync group declares the group's keys of the table with their domain types and one without sync declares none; no key's value is a pixel; a hover from a frame of another width lands on the same domain value; following a key draws the crosshair, the outline, the band or the view",
    do: coords_writes_local_rule()

  defp coords_writes_local_rule do
    time = %{scales: %{"x" => %{kind: :time, domain: [@t0, DateTime.add(@t0, 100, :second)]}}}

    assert Cartesian.local(realize(time, %{}, sync: "ops")) == %{
             "ops" => :time,
             "ops.brush" => :window,
             "ops.item" => :identity
           }

    assert Cartesian.local(realize(%{scales: %{"x" => %{kind: :band}}}, %{}, sync: "ops")) == %{
             "ops.item" => :identity
           }

    assert Cartesian.local(realize(time)) == %{}

    refute Enum.any?(
             Map.values(Cartesian.local(realize(time, %{}, sync: "ops"))),
             &(&1 == :pixels)
           )

    # A hover from a frame of another width: invert there, follow here, the same value.
    narrow = realize(time, %{}, sync: "ops", size: {300, 400})
    wide = realize(time, %{}, sync: "ops")
    {:ok, {value, _}} = Cartesian.invert(narrow, {120, 0})
    {:ok, {back, _}} = Cartesian.invert(wide, {Scale.apply(wide.scales["x"], value), 0})
    assert DateTime.compare(value, back) == :eq
    line = Writes.follow(wide, {:value, value})
    assert line.attrs.class == "mw-crosshair"
    assert hd(line.children).attrs.x1 == Scale.apply(wide.scales["x"], value)

    # The band and the outline.
    assert Writes.follow(wide, {:brush, %{from: @t0, to: DateTime.add(@t0, 50, :second)}}).attrs.class ==
             "mw-brush"

    scene =
      Macaw.Draw.IR.Element.group([Macaw.Draw.IR.Element.rect(1, 2, 3, 4) |> Hit.key_row(0)])
      |> Hit.key_layer("main", 0)

    outline =
      Writes.follow(wide, {:item, %{"id" => "a"}},
        scene: scene,
        identities: %{{0, 0} => %{"id" => "a"}}
      )

    assert [%{attrs: %{x: 1.0, y: 2.0, width: 3.0, height: 4.0}}] = outline.children
    assert Writes.follow(wide, {:view, %{west: 0, south: 0, east: 1, north: 1}}) == nil
  end

  # coords-gestures-rule
  @tag verifies: ["spec/03-coordinates.md#coords-gestures-rule"]
  test "each gesture becomes its event with the value in domain units, ascending; picks carry the declared identity; a gesture that cannot invert emits nothing; a sub-pixel brush is a pick; the five names are reserved",
    do: coords_gestures_rule()

  defp coords_gestures_rule do
    t1 = DateTime.add(@t0, 60, :second)

    model =
      realize(%{scales: %{"x" => %{kind: :time, domain: [@t0, DateTime.add(@t0, 600, :second)]}}})

    {:ok, brush} = Cartesian.gesture(model, gesture(:brush, %{from: t1, to: @t0}))
    assert brush.value == %{from: @t0, to: t1}

    assert %Macaw.Data.Event{
             instance: "chart-1",
             time: @t0,
             initiator: :visitor,
             element: %{frame: "main"}
           } = brush

    schema = Schema.new!(%{host: %{type: :category, identity: true}, v: %{type: :number}})

    {:ok, pick} =
      Cartesian.gesture(
        model,
        gesture(:pick, %{row: %{"host" => "mx1", "v" => 3}, schema: schema})
      )

    assert {pick.name, pick.identity, pick.value} ==
             {"pick", %{"host" => "mx1"}, [["host", "mx1"], ["v", 3]]}

    plain = Schema.new!(%{v: %{type: :number}})

    {:ok, anonymous} =
      Cartesian.gesture(model, gesture(:pick, %{row: %{"v" => 3}, schema: plain}))

    assert {anonymous.identity, anonymous.value} == {nil, [["v", 3]]}
    {:ok, nothing} = Cartesian.gesture(model, gesture(:pick))
    assert {nothing.identity, nothing.value} == {nil, []}

    # A band x cannot invert: no brush, zoom or reset.
    band = realize(%{scales: %{"x" => %{kind: :band, domain: ["a"]}}})
    assert Cartesian.gesture(band, gesture(:brush, %{from: "a", to: "a"})) == :none
    assert Cartesian.gesture(band, gesture(:reset)) == :none

    # A brush narrower than one pixel is a pick.
    {:ok, tiny} =
      Cartesian.gesture(model, gesture(:brush, %{from: @t0, to: DateTime.add(@t0, 1, :second)}))

    assert tiny.name == "pick"

    assert Writes.reserved() == ~w(brush zoom reset pick view)
    assert Writes.reserved?(:view) and not Writes.reserved?("select")
  end
end
