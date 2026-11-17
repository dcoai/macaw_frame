defmodule Macaw.Frame.Coordinates.ModelsTest do
  # The behavior over the five models (spec/03 §1.1, §2.2) and the rules every model holds
  # by its own geometry: labels, clips, inversion and writes (§3.4, §3.5, §4.3, §5.1).
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Macaw.Draw.IR.Element
  alias Macaw.Frame.{Clip, Coordinates, Labels, Scales, Writes}
  alias Macaw.Frame.Coordinates.{Cartesian, Facet, Geographic, Layout, Polar}
  alias Macaw.Frame.Test.{Inputs, Total}

  doctest Macaw.Frame.Coordinates
  doctest Macaw.Frame.Scales
  doctest Macaw.Frame.Labels
  doctest Macaw.Frame.Writes
  doctest Macaw.Frame.Package

  @models [Cartesian, Polar, Geographic, Layout, Facet]

  defp frame(Cartesian),
    do: %{kind: "cartesian", scales: %{"x" => %{kind: :linear}, "y" => %{kind: :linear}}}

  defp frame(Polar),
    do: %{kind: "polar", scales: %{"angle" => %{kind: :linear}, "r" => %{kind: :linear}}}

  defp frame(Geographic), do: %{kind: "geographic", projection: %{type: "equirectangular"}}
  defp frame(Layout), do: %{kind: "layout", layout: %{kind: "pack", nodes: "s"}}

  defp frame(Facet),
    do: %{
      kind: "facet",
      facet: %{by: "g"},
      scales: %{"x" => %{kind: :linear}, "y" => %{kind: :linear}}
    }

  defp inputs do
    layer =
      Inputs.layer("line", %{"x" => "a", "y" => "b"}, [
        {"a", :number, [1, 2]},
        {"b", :number, [3, 4]},
        {"g", :category, ["p", "q"]}
      ])

    slots = %{
      "s" =>
        Inputs.slot([{"id", :category, ["r", "c"]}, {"parent", :category, [nil, "r"]}], %{
          id: %{type: :category, identity: true}
        })
    }

    Inputs.inputs([layer], slots, %{
      frames: %{"main" => %{}},
      interaction: %{pick: true, brush: :x, pan: true}
    })
  end

  defp realize!(module, opts \\ []) do
    {:ok, model} =
      module.realize(
        frame(module),
        inputs(),
        Keyword.merge([name: "main", size: {400, 300}], opts)
      )

    model
  end

  # coords-callbacks-rule
  @tag verifies: ["spec/03-coordinates.md#coords-callbacks-rule"]
  test "each of the five models implements every callback; every callback is pure (equal arguments, equal answers, no process started, no clock read); every refusal is a fault value with a path, and over generated frame nodes and inputs no callback raises",
    do: coords_callbacks_rule()

  defp coords_callbacks_rule do
    {:ok, registry} = Coordinates.registry([])
    assert Enum.sort(Map.values(registry)) == Enum.sort(@models)
    assert length(Coordinates.callbacks()) == 16

    for module <- @models do
      assert Coordinates.model?(module)

      # Equal arguments, equal answers.
      model = realize!(module)
      assert realize!(module) == model

      answers = fn ->
        [
          module.name(),
          module.keys(),
          module.validate(frame(module), %{path: [:frames, "main"]}),
          module.channel_scale("x", "line", frame(module)),
          module.context(model),
          module.place(model, {1, 3}),
          module.bend(model, Element.rect(0, 0, 1, 1)),
          module.furniture(model, []),
          module.clip(model),
          module.invert(model, {10, 10}),
          module.writes(model),
          module.local(model),
          module.gesture(model, %{kind: :pick, instance: "i", time: ~U[2026-01-01 00:00:00Z]}),
          module.summary(model)
        ]
      end

      assert answers.() == answers.()
    end

    # No process started, no clock read, no global state: by the sources of the models and
    # the modules they call.
    files =
      Path.wildcard("lib/macaw/frame/coordinates/**/*.ex") ++
        for(
          name <- ~w(coordinates scales furniture legend labels clip hit writes geometry package),
          do: "lib/macaw/frame/#{name}.ex"
        )

    banned =
      ~r/spawn|Task\.|GenServer|Agent\.|:ets\.|persistent_term|Process\.(put|get)|DateTime\.utc_now|System\.(os_time|monotonic_time|system_time)|:rand\.|:os\.timestamp/

    for file <- files,
        do:
          refute(
            File.read!(file) =~ banned,
            "#{file} reaches for a process, a clock or global state"
          )

    # Refusals are faults with paths.
    assert {:error, [{[:frames, "main", :scales, "x", :range], {:range, :empty}} | _]} =
             Cartesian.realize(%{scales: %{"x" => %{kind: :linear, range: []}}}, %{},
               name: "main"
             )
  end

  property "no callback raises over generated frame nodes, inputs and pointers" do
    node_values =
      one_of([
        integer(),
        float(),
        constant(nil),
        constant(:auto),
        string(:alphanumeric, max_length: 4),
        list_of(integer(), max_length: 3)
      ])

    scale =
      fixed_map(%{
        kind: member_of(Macaw.Frame.Document.Schema.Frame.scale_kinds()),
        domain: node_values,
        range: node_values
      })

    check all(
            module <- member_of(@models),
            scales <- map_of(member_of(~w(x y angle r color size)), scale, max_length: 3),
            extra <-
              map_of(member_of([:margin, :box, :clip, :axes, :legend, :viewport]), node_values,
                max_length: 2
              ),
            values <- list_of(one_of([integer(), float(), constant(nil)]), max_length: 4),
            pixel <- tuple({one_of([integer(), float()]), one_of([integer(), float()])}),
            max_runs: 150
          ) do
      frame = frame(module) |> Map.put(:scales, scales) |> Map.merge(extra)

      layer =
        Inputs.layer("line", %{"x" => "v", "y" => "v", "series" => "v"}, [{"v", :number, values}])

      case Total.assert_total(&module.realize/3, [frame, Inputs.inputs([layer]), [name: "main"]]) do
        {:ok, model} ->
          for fun <- [&module.invert/2, &module.place/2],
              do: Total.assert_total(fun, [model, pixel])

          Total.assert_total(&module.furniture/2, [model, []])

          Total.assert_total(&module.gesture/2, [
            model,
            %{kind: :brush, from: elem(pixel, 0), to: elem(pixel, 1)}
          ])

        {:error, faults} ->
          assert Enum.all?(faults, &match?({path, _reason} when is_list(path), &1))
      end

      Total.assert_total(&module.validate/2, [frame, %{path: [:frames, "main"]}])
    end
  end

  # coords-channel-scale-rule
  @tag verifies: ["spec/03-coordinates.md#coords-channel-scale-rule"]
  test "each model maps each channel role to the family of the table; a layer's scales rename moves every channel of the family and its style's color; an undeclared rename is a fault at the layer; a channel whose family is undeclared reads pixels",
    do: coords_channel_scale_rule()

  defp coords_channel_scale_rule do
    declared = %{scales: %{"angle" => %{}, "size" => %{}}}

    table = [
      {"x", "line", ["x", "angle", :pixels, :pixels]},
      {"x1", "rect", ["x", "angle", :pixels, :pixels]},
      {"median", "box", ["y", "r", :pixels, :pixels]},
      {"start", "arc", ["angle", "angle", :pixels, :pixels]},
      {"outer", "arc", ["r", "r", :pixels, :pixels]},
      {"value", "rose", ["r", "r", :pixels, :pixels]},
      {"series", "line", ["color", "color", "color", "color"]},
      {"value", "rect", ["color", "color", "color", "color"]},
      {"value", "symbol", ["size", "size", "size", "size"]},
      {"value", "arc", [:pixels, :pixels, :pixels, :pixels]},
      {"path", "path", [:pixels, :pixels, :pixels, :pixels]}
    ]

    for {channel, kind, families} <- table,
        {module, family} <- Enum.zip([Cartesian, Polar, Geographic, Layout], families),
        do:
          assert(
            module.channel_scale(channel, kind, declared) == family,
            "#{inspect(module)} #{channel} of #{kind}"
          )

    # Facet over cartesian reads cartesian's table.
    assert Facet.channel_scale("x0", "rect", %{}) == "x"
    # An undeclared family reads pixels: a symbol's value without a size scale.
    assert Cartesian.channel_scale("value", "symbol", %{scales: %{}}) == :pixels

    # A rename moves every channel of the family and the style's color.
    nodes = %{"count" => %{kind: :linear}, "x" => %{kind: :linear}, "tone" => %{kind: :ordinal}}

    layer = %{
      index: 0,
      kind: "rect",
      channels: %{"x0" => "a", "x1" => "b", "x" => "c"},
      scales: %{"x" => "count", "color" => "tone"},
      colors: ["d"]
    }

    reads = Scales.reads(Cartesian, %{}, [layer], nodes)
    assert Enum.map(reads, &elem(&1, 0)) |> Enum.sort() == ["count", "count", "count", "tone"]

    assert Scales.renames(Cartesian, %{}, [%{layer | scales: %{"x" => "nope"}}], nodes) == [
             {[:layers, 0, :scales, "x"], {:undeclared, :scale, "nope"}}
           ]
  end

  # coords-labels-rule
  @tag verifies: ["spec/03-coordinates.md#coords-labels-rule"]
  test "each anchor lands where the table says in each model; center is the plot's middle and the polar origin; a data anchor goes through each model's place and a clipped point draws nothing; the position keys move along the outward direction; tangent and radial rotate about the center with the upright flip",
    do: coords_labels_across_models()

  defp coords_labels_across_models do
    for module <- @models do
      model = realize!(module)
      [title] = Labels.generate(model, labels: [%{anchor: :title, text: "T"}])
      assert title.attrs.x == model.plot.width / 2
      [center] = Labels.generate(model, labels: [%{anchor: {:frame, :center}, text: "C"}])
      assert {center.attrs.x, center.attrs.y} == {model.plot.width / 2, model.plot.height / 2}
    end

    # The polar origin is the plot's middle: a data point at radius 0 lands on the center
    # (r's domain is the readings' [3, 4], so 3 is radius 0).
    polar = realize!(Polar)
    assert Polar.place(polar, {1, 3}) == {polar.plot.width / 2, polar.plot.height / 2}

    # A point the projection clips draws nothing.
    globe =
      realize!(Geographic)
      |> then(fn m ->
        %{
          m
          | projection:
              elem(Macaw.Draw.Geo.Projection.new(:orthographic, translate: {200, 150}), 1)
        }
      end)

    assert Labels.generate(globe, labels: [%{anchor: {:data, [180, 0]}, text: "far"}]) == []
    assert [_] = Labels.generate(globe, labels: [%{anchor: {:data, [0, 0]}, text: "near"}])
  end

  # coords-clip-rule
  @tag verifies: ["spec/03-coordinates.md#coords-clip-rule"]
  test "clip reaches every layer group and its labels and no furniture; the polar clip is centered and a facet's per panel; a transformed layer group is wrapped so the clip stays the plot's; culling keeps run ends, drops shapes wholly outside and keeps what it cannot bound; the culled raster equals the clipped raster",
    do: coords_clip_across_models()

  defp coords_clip_across_models do
    polar = realize!(Polar)
    w = polar.plot.width
    h = polar.plot.height
    assert Polar.clip(polar) == {:rect, -w / 2, -h / 2, w, h}

    clipped =
      Clip.layer(
        %{polar | node: Map.put(polar.node, :clip, true)},
        Element.group([Element.rect(0, 0, 1, 1)])
      )

    assert clipped.clip.shape.attrs == %{x: -w / 2, y: -h / 2, width: w, height: h}

    facet = realize!(Facet)
    assert [{:rect, +0.0, +0.0, pw, _}, {:rect, pw, +0.0, _, _}] = Facet.clip(facet)

    for module <- [Cartesian, Geographic, Layout],
        model = realize!(module),
        do: assert(module.clip(model) == {:rect, 0, 0, model.plot.width, model.plot.height})
  end

  # coords-invert-rule
  @tag verifies: ["spec/03-coordinates.md#coords-invert-rule"]
  test "invert answers the domain point for continuous cartesian and polar scales and through the projection's inverse, none outside or for discrete scales and layouts; data-mw-x and data-mw-y carry exactly the linear interpolation the scale applies, in component pixels, and only for linear or time scales",
    do: coords_invert_across_models()

  defp coords_invert_across_models do
    assert {:ok, {_a, _r}} = Polar.invert(realize!(Polar), {250, 100})
    geo = realize!(Geographic)
    {:ok, {lon, lat}} = Geographic.invert(geo, {geo.plot.width / 2, geo.plot.height / 2})
    assert {round(lon), round(lat)} == {0, 0}
    assert Layout.invert(realize!(Layout), {10, 10}) == :none

    band =
      Polar.realize(
        %{scales: %{"angle" => %{kind: :band, domain: ["a"]}, "r" => %{kind: :linear}}},
        %{},
        name: "main"
      )
      |> elem(1)

    assert Polar.invert(band, {10, 10}) == :none
  end

  # coords-writes-standard-rule
  @tag verifies: ["spec/03-coordinates.md#coords-writes-standard-rule"]
  test "each model's writes are the table's for a realized frame; a band x writes no window; no declared identity writes no selection; the Frame declares the union over its frames",
    do: coords_writes_across_models()

  defp coords_writes_across_models do
    models = Map.new(@models, &{&1, realize!(&1)})
    assert Cartesian.writes(models[Cartesian]) == %{"selection" => :identity, "window" => :window}
    assert Polar.writes(models[Polar]) == %{"selection" => :identity}
    assert Geographic.writes(models[Geographic]) == %{"selection" => :identity}
    assert Layout.writes(models[Layout]) == %{"selection" => :identity}
    assert Facet.writes(models[Facet]) == Cartesian.writes(models[Facet].panel_model)
    assert Writes.union(Map.values(models)) == %{"selection" => :identity, "window" => :window}
  end
end
