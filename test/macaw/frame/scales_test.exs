defmodule Macaw.Frame.ScalesTest do
  # Scale ownership (spec/03 §2): realization, inference over columns, automatic ranges and
  # adoption, through a test model of the grid shape and the five models.
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Macaw.Draw.Scale
  alias Macaw.Frame.{Coordinates, Scales}
  alias Macaw.Frame.Coordinates.Cartesian
  alias Macaw.Frame.Test.{Inputs, Models, Total}
  alias Macaw.Layers.Theme

  @grid Models.Grid
  @plot %{width: 200, height: 100}

  defp realize(scales, layers, opts \\ []) do
    frame = %{kind: "grid", scales: scales, axes: Keyword.get(opts, :axes, [])}
    inputs = Inputs.inputs(layers, Keyword.get(opts, :slots, %{}))
    Scales.realize(@grid, frame, inputs, @plot, [path: [:frames, "main"]] ++ opts)
  end

  defp scale!(scales, layers, name, opts \\ []) do
    {:ok, %{scales: scales}} = realize(scales, layers, opts)
    Map.fetch!(scales, name)
  end

  defp line(columns, channels \\ %{"x" => "t", "y" => "v"}, opts \\ []),
    do: Inputs.layer("line", channels, columns, opts)

  # coords-scales-realize-rule
  @tag verifies: ["spec/03-coordinates.md#coords-scales-realize-rule"]
  test "each of the thirteen scale kinds realizes from its node with its parameters; an unknown on color defaults to the axis role; a range the kind cannot take is a fault at the range's path from validation or realization, never a raise",
    do: coords_scales_realize_rule()

  defp coords_scales_realize_rule do
    nodes = %{
      "linear" =>
        {%{kind: :linear, domain: [0, 10], range: [0, 100], clamp: true}, %Scale.Linear{}},
      "log" => {%{kind: :log, domain: [1, 1000], range: [0, 3], base: 10}, %Scale.Log{}},
      "power" => {%{kind: :power, domain: [0, 2], range: [0, 4], exponent: 2}, %Scale.Power{}},
      "sqrt" => {%{kind: :sqrt, domain: [0, 4], range: [0, 2]}, %Scale.Power{}},
      "symlog" =>
        {%{kind: :symlog, domain: [-10, 10], range: [0, 1], constant: 2}, %Scale.Symlog{}},
      "time" =>
        {%{
           kind: :time,
           domain: [~U[2026-01-01 00:00:00Z], ~U[2026-01-02 00:00:00Z]],
           range: [0, 1]
         }, %Scale.Time{}},
      "ordinal" =>
        {%{kind: :ordinal, domain: ["a", "b"], range: [1, 2], unknown: 0}, %Scale.Ordinal{}},
      "band" =>
        {%{kind: :band, domain: ["a", "b"], range: [0, 100], padding: 0.2, align: 0.5},
         %Scale.Band{}},
      "quantize" => {%{kind: :quantize, domain: [0, 10], range: [1, 2]}, %Scale.Quantize{}},
      "quantile" => {%{kind: :quantile, domain: [1, 2, 3, 4], range: [1, 2]}, %Scale.Quantile{}},
      "threshold" => {%{kind: :threshold, domain: [5], range: [1, 2]}, %Scale.Threshold{}},
      "sequential" => {%{kind: :sequential, domain: [0, 1]}, %Scale.Color{}},
      "diverging" => {%{kind: :diverging, domain: [-1, 1]}, %Scale.Color{}}
    }

    {:ok, %{scales: scales}} = realize(Map.new(nodes, fn {n, {node, _}} -> {n, node} end), [])

    for {name, {_node, %module{}}} <- nodes,
        do: assert(%^module{} = Map.fetch!(scales, name), name)

    assert Scale.apply(scales["linear"], 20) == 100.0
    assert_in_delta Scale.apply(scales["power"], 1), 1.0, 1.0e-9
    assert Scale.apply(scales["ordinal"], "z") == 0
    assert Scale.kind(scales["sqrt"]) == :sqrt
    assert scales["diverging"].domain == [-1, 0.0, 1]

    # An unknown on color is the axis role; a node's own wins.
    color = scale!(%{"color" => %{kind: :ordinal, domain: ["a"]}}, [], "color")
    assert Scale.apply(color, "zz") == {:color, "axis"}
    own = scale!(%{"color" => %{kind: :ordinal, domain: ["a"], unknown: :none}}, [], "color")
    assert Scale.apply(own, "zz") == :none

    # Refused ranges: at validation where the node alone decides, at realization otherwise.
    bad = %{
      "q" => %{kind: :quantize, range: {:ramp, "status"}},
      "l" => %{kind: :linear, range: %{"a" => {:color, "red"}}},
      "e" => %{kind: :linear, range: []}
    }

    assert Scales.check(%{scales: bad}, [:frames, "main"]) == [
             {[:frames, "main", :scales, "e", :range], {:range, :empty}},
             {[:frames, "main", :scales, "l", :range], {:range, :color_map}},
             {[:frames, "main", :scales, "q", :range], {:range, {:ramp, :quantize}}}
           ]

    assert {:error, faults} = Total.assert_total(&realize/2, [bad, []])
    assert Enum.all?(faults, fn {path, {:range, _}} -> List.last(path) == :range end)

    assert {:error, [{[:frames, "main", :scales, "b", :range | _], {:range, _}}]} =
             realize(%{"b" => %{kind: :band, range: [0, :x]}}, [])
  end

  # coords-inference-rule
  @tag verifies: ["spec/03-coordinates.md#coords-inference-rule"]
  test "an auto domain is the extent, the diverging triple, the time extent, the samples or the distinct values by kind; one end can be fixed; a collapsed extent stays collapsed; nothing bound gives each unit domain; fixed scales read no column; inference reads columns and calls Table.get/2 zero times; a clipped row still feeds its other domains; declared colors fill an auto ordinal color range by position",
    do: coords_inference_rule()

  defp coords_inference_rule do
    t0 = ~U[2026-03-01 00:00:00Z]
    t1 = ~U[2026-03-02 00:00:00Z]

    columns = [
      {"t", :number, [3, 1, 2]},
      {"v", :number, [5, -1, nil]},
      {"c", :category, ["b", "a", "b"]}
    ]

    layer = line(columns, %{"x" => "t", "y" => "v", "series" => "c"})

    assert scale!(%{"step" => %{kind: :linear}}, [layer], "step").domain == [1, 3]
    assert scale!(%{"lane" => %{kind: :diverging}}, [layer], "lane").domain == [-1, 2.0, 5]

    assert scale!(%{"lane" => %{kind: :quantile}}, [layer], "lane").domain |> Enum.sort() == [
             -1,
             5
           ]

    assert scale!(%{"color" => %{kind: :ordinal}}, [layer], "color").domain == ["b", "a"]
    assert scale!(%{"step" => %{kind: :band}}, [layer], "step").domain == [3, 1, 2]

    timed = line([{"t", :time, [t1, t0]}, {"v", :number, [1, 2]}])
    assert scale!(%{"step" => %{kind: :time}}, [timed], "step").domain == [t0, t1]

    # One end fixed, a collapsed extent kept.
    assert scale!(%{"lane" => %{kind: :linear, domain: [0, :auto]}}, [layer], "lane").domain == [
             0,
             5
           ]

    assert scale!(%{"lane" => %{kind: :linear, domain: [:auto, 100]}}, [layer], "lane").domain ==
             [-1, 100]

    flat = line([{"t", :number, [4, 4]}, {"v", :number, [1, 1]}])
    assert scale!(%{"step" => %{kind: :linear}}, [flat], "step").domain == [4, 4]

    # Nothing bound: each unit domain.
    for {kind, unit} <- [
          linear: [0, 1],
          log: [1, 10],
          diverging: [0, 0.5, 1],
          ordinal: [],
          band: []
        ],
        do: assert(scale!(%{"step" => %{kind: kind}}, [], "step").domain == unit, inspect(kind))

    assert scale!(%{"step" => %{kind: :time}}, [], "step").domain ==
             [~U[1970-01-01 00:00:00Z], ~U[1970-01-02 00:00:00Z]]

    # A wrong reading on a time scale is a fault at the layer's channel.
    assert {:error, [{[:layers, 0, :channels, "x"], {:reads, :time}}]} =
             realize(%{"step" => %{kind: :time}}, [line(columns, %{"x" => "c"})])

    # A constant counts once the layer has a row; a scale end never.
    constant = line(columns, %{"x" => "t", "y" => 50})
    assert scale!(%{"lane" => %{kind: :linear}}, [constant], "lane").domain == [50, 50]
    ends = line(columns, %{"x" => "t", "y" => {:scale, :max}})
    assert scale!(%{"lane" => %{kind: :linear}}, [ends], "lane").domain == [0, 1]
    empty = line([{"t", :number, []}], %{"x" => "t", "y" => 50})
    assert scale!(%{"lane" => %{kind: :linear}}, [empty], "lane").domain == [0, 1]

    # A row a projection clipped (nil positions) still feeds its color.
    clipped =
      line([{"t", :number, [nil, 1]}, {"c", :category, ["x", "y"]}], %{
        "x" => "t",
        "series" => "c"
      })

    assert scale!(%{"color" => %{kind: :ordinal}}, [clipped], "color").domain == ["x", "y"]

    # Declared colors fill an auto ordinal color range, else the value's palette position:
    # the page's, which the context carries on the slot's input (#127), not the schema's.
    schema = %{c: %{type: :category, values: ["a", "b", "z"]}}

    slots = %{
      "s" => Map.put(Inputs.slot(nil, schema), :colors, %{"c" => %{"a" => {:color, "bad"}}})
    }

    color = scale!(%{"color" => %{kind: :ordinal}}, [layer], "color", slots: slots)
    assert color.domain == ["b", "a"]
    assert Scale.apply(color, "a") == {:color, "bad"}
    assert Scale.apply(color, "b") == {:series, 2}
  end

  # coords-declared-order
  @tag verifies: ["spec/03-coordinates.md#coords-declared-order"]
  test "a band domain over a field with a declared order lists its observed values in that order, an undeclared one after them, and no unobserved declared value; read by y the ranking is reversed so its first value is at the bottom; a listing keeps reading order on y; on x a ranking runs left to right; a written domain is kept as written",
    do: coords_declared_order()

  defp coords_declared_order do
    observed = ["high", "odd", "idle", "high", "low"]

    ranked = %{
      "s" => Inputs.slot(nil, %{state: %{type: :category, order: ~w(idle low mid high)}})
    }

    listed = %{"s" => Inputs.slot(nil, %{state: %{type: :category, values: ~w(idle low high)}})}
    # The test model's y family is "lane" and its x family "step".
    band = %{"lane" => %{kind: :band}}

    on_y =
      line([{"t", :number, [0, 1, 2, 3, 4]}, {"state", :category, observed}], %{
        "x" => "t",
        "y" => "state"
      })

    on_x =
      line([{"state", :category, observed}, {"v", :number, [0, 1, 2, 3, 4]}], %{
        "x" => "state",
        "y" => "v"
      })

    # Observed values at their declared places, the undeclared "odd" after them, and the
    # declared "mid" no row holds left out. On y the ranking climbs: idle at the bottom.
    assert scale!(band, [on_y], "lane", slots: ranked).domain == ["odd", "high", "low", "idle"]

    # A listing keeps reading order on y; a ranking runs left to right on x.
    assert scale!(band, [on_y], "lane", slots: listed).domain == ["idle", "low", "high", "odd"]

    assert scale!(%{"step" => %{kind: :band}}, [on_x], "step", slots: ranked).domain ==
             ["idle", "low", "high", "odd"]

    # No schema: first appearance, as before; a written domain is kept as written.
    assert scale!(band, [on_y], "lane").domain == ["high", "odd", "idle", "low"]
    written = %{"lane" => %{kind: :band, domain: ["low", "high", "idle", "odd"]}}
    assert scale!(written, [on_y], "lane", slots: ranked).domain == ["low", "high", "idle", "odd"]
  end

  # coords-ranges-rule
  @tag verifies: ["spec/03-coordinates.md#coords-ranges-rule"]
  test "each auto range is as the table gives per model and name; a band y lists its first category at the top; a size scale with an auto range is a fault at its range; a ramp spreads an ordinal domain end to end and polarity reverses or folds it; an offset scale ranges over its outer band's width; a lane no axis names spans its family's plot range; a given range wins",
    do: coords_ranges_rule()

  defp coords_ranges_rule do
    # The model's own names, then the common rules.
    assert scale!(%{"step" => %{kind: :linear}}, [], "step").range == [0, 200]

    assert scale!(%{"other" => %{kind: :linear}}, [], "other",
             axes: [%{scale: "other", side: :left}]
           ).range == [100, 0]

    assert scale!(%{"other" => %{kind: :linear}}, [], "other").range == [0, 1]

    assert {:error, [{[:frames, "main", :scales, "size", :range], {:range, :auto}}]} =
             realize(%{"size" => %{kind: :sqrt}}, [])

    series = scale!(%{"color" => %{kind: :ordinal, domain: ["a", "b", "c"]}}, [], "color")

    assert Enum.map(["a", "b", "c"], &Scale.apply(series, &1)) == [
             {:series, 1},
             {:series, 2},
             {:series, 3}
           ]

    ramp = fn polarity ->
      node = %{
        kind: :ordinal,
        domain: ["a", "b", "c"],
        range: {:ramp, "status"},
        polarity: polarity
      }

      s = scale!(%{"r" => node}, [], "r")
      Enum.map(["a", "b", "c"], &Scale.apply(s, &1))
    end

    assert ramp.(nil) == [{:ramp, "status", 0.0}, {:ramp, "status", 0.5}, {:ramp, "status", 1.0}]

    assert ramp.(:higher_is_better) == [
             {:ramp, "status", 1.0},
             {:ramp, "status", 0.5},
             {:ramp, "status", 0.0}
           ]

    assert ramp.(:neutral) == [
             {:ramp, "status", 1.0},
             {:ramp, "status", 0.0},
             {:ramp, "status", 1.0}
           ]

    sequential = scale!(%{"heat" => %{kind: :sequential, domain: [0, 1]}}, [], "heat")
    {:ok, light} = Theme.ramp(Theme.default(), "sequential", 0)
    assert Scale.apply(sequential, 0) == light

    # A lane: a scale a y- or x-family channel is renamed to, with no axis, spans that
    # family's plot range in the cartesian model (#142), so 0.85 over [0, 1] sits 85 % up
    # the plot; a scale no channel reads as a position keeps [0, 1].
    cartesian = fn scales, layers ->
      frame = %{kind: "cartesian", scales: scales, axes: []}
      inputs = Inputs.inputs(layers)

      {:ok, %{scales: realized}} =
        Scales.realize(Cartesian, frame, inputs, @plot, path: [:frames, "main"])

      realized
    end

    arrows =
      Inputs.layer(
        "text",
        %{"x" => "t", "y" => "y"},
        [{"t", :number, [1]}, {"y", :number, [0.85]}],
        scales: %{"y" => "lane"}
      )

    marks =
      Inputs.layer(
        "rect",
        %{"x0" => "t", "x1" => "t", "y0" => 0, "y1" => "y"},
        [{"t", :number, [1]}, {"y", :number, [1]}],
        scales: %{"x" => "track"}
      )

    lanes =
      cartesian.(
        %{
          "x" => %{kind: :linear, domain: [0, 2]},
          "y" => %{kind: :linear},
          "lane" => %{kind: :linear, domain: [0, 1]},
          "track" => %{kind: :linear, domain: [0, 2]},
          "spare" => %{kind: :linear, domain: [0, 1]}
        },
        [arrows, marks]
      )

    assert lanes["lane"].range == [100, 0]
    assert Scale.apply(lanes["lane"], 0.85) == 15.0
    assert lanes["track"].range == [0, 200]
    assert lanes["spare"].range == [0, 1]

    # A given range wins.
    assert scale!(%{"step" => %{kind: :linear, range: [5, 6]}}, [], "step").range == [5, 6]
  end

  # coords-adoption-rule
  @tag verifies: ["spec/03-coordinates.md#coords-adoption-rule"]
  test "four frames adopting one y share its inferred domain over all their layers and keep their own ranges; a layer reading an adopted scale declares its field with the owner's type and draws through the Frame; a chain resolves to its owner; a cycle and an undeclared reference are faults at the adopting scale's path; two Frame components never share a scale",
    do: coords_adoption_rule()

  defp coords_adoption_rule do
    {:ok, registry} = Coordinates.registry([Models])
    lane = %{kind: :linear}

    design = %{
      frames: %{
        "a" => %{kind: "grid", box: [0, 0, 1, 0.25], scales: %{"lane" => lane}},
        "b" => %{
          kind: "grid",
          box: [0, 0.25, 1, 0.25],
          scales: %{"lane" => {:frame, "a", "lane"}}
        },
        "c" => %{kind: "grid", box: [0, 0.5, 1, 0.25], scales: %{"lane" => {:frame, "b", "lane"}}},
        "d" => %{
          kind: "grid",
          box: [0, 0.75, 0.5, 0.25],
          scales: %{"lane" => {:frame, "a", "lane"}}
        }
      }
    }

    inputs =
      for {name, values} <- [{"a", [1, 2]}, {"b", [-5, 0]}, {"c", [9]}, {"d", [3]}],
          into: %{},
          do: {name, Inputs.inputs([line([{"v", :number, values}], %{"y" => "v"})])}

    {:ok, models} = Coordinates.realize_all(registry, design, inputs, size: {400, 400})
    assert Enum.map(~w(a b c d), &models[&1].scales["lane"].domain) == List.duplicate([-5, 9], 4)
    assert models["a"].scales["lane"].range == [0, 100.0]
    assert models["d"].scales["lane"].range == [0, 100.0]
    assert models["c"].domains == %{"lane" => [-5, 9]}

    # Through the Frame: a layer reading the adopted x declares its field with the owner's
    # type (a time), and the fixture draws both frames (#141).
    {:ok, adopted} = Macaw.Frame.Fixtures.fixture("adopted")
    {:ok, declared} = Macaw.Component.declarations(Macaw.Frame, adopted.settings)
    assert declared.slots["series"].requires["t"].type == [:time]

    # A chain resolves to its owner; a cycle and an undeclared reference are faults.
    assert {:ok, %{"lane" => ^lane}} = Scales.nodes(design.frames["c"], design)

    cyclic = %{
      frames: %{
        "x" => %{scales: %{"s" => {:frame, "y", "s"}}},
        "y" => %{scales: %{"s" => {:frame, "x", "s"}}}
      }
    }

    assert {:error, [{[:frames, "x", :scales, "s"], {:cycle, :scale, "s"}}]} =
             Scales.nodes(cyclic.frames["x"], cyclic, [:frames, "x"])

    assert {:error, [{[:scales, "s"], {:undeclared, :frame, "nope"}}]} =
             Scales.nodes(%{scales: %{"s" => {:frame, "nope", "s"}}}, design)

    assert {:error, [{[:scales, "s"], {:undeclared, :scale, "zz"}}]} =
             Scales.nodes(%{scales: %{"s" => {:frame, "a", "zz"}}}, design)

    # Two components: two designs realize apart, and neither reads the other's layers.
    {:ok, alone} =
      Coordinates.realize_all(
        registry,
        %{frames: %{"a" => design.frames["a"]}},
        %{"a" => inputs["a"]},
        size: {400, 400}
      )

    assert alone["a"].scales["lane"].domain == [1, 2]
  end

  property "realization answers every generated scale declaration and never raises" do
    kinds = Macaw.Frame.Document.Schema.Frame.scale_kinds()

    value =
      one_of([
        integer(),
        float(),
        constant(:auto),
        string(:alphanumeric, max_length: 3),
        constant(nil)
      ])

    check all(
            kind <- member_of(kinds),
            domain <- one_of([constant(:auto), list_of(value, max_length: 3)]),
            range <-
              one_of([
                constant(:auto),
                list_of(value, max_length: 3),
                constant({:ramp, "status"})
              ]),
            values <- list_of(one_of([integer(), float(), constant(nil)]), max_length: 5)
          ) do
      node = %{kind: kind, domain: domain, range: range}
      layer = line([{"v", :number, values}], %{"x" => "v", "y" => "v"})
      answer = Total.assert_total(&realize/2, [%{"step" => node, "lane" => node}, [layer]])
      assert match?({:ok, _}, answer) or match?({:error, [_ | _]}, answer)
    end
  end
end

defmodule Macaw.Frame.ScalesColumnsTest do
  # Inference reads columns, never rows (spec/03 §2.3, macaw_data#294): counted over a
  # realization, alone, so no other test's calls are counted.
  use ExUnit.Case, async: false

  alias Macaw.Frame.Scales
  alias Macaw.Frame.Test.{Inputs, Models}

  test "an inferring realization calls Table.get/2 zero times and a fixed one reads no column" do
    Code.ensure_loaded!(Macaw.Data.Table)
    mfa = {Macaw.Data.Table, :get, 2}
    column = {Macaw.Data.Table, :column, 2}
    extent = {Macaw.Data.Table, :extent, 2}
    1 = :erlang.trace_pattern(mfa, true, [:call_count])
    1 = :erlang.trace_pattern(column, true, [:call_count])
    1 = :erlang.trace_pattern(extent, true, [:call_count])

    layer =
      Inputs.layer("line", %{"x" => "t", "y" => "v"}, [
        {"t", :number, Enum.to_list(1..1000)},
        {"v", :number, Enum.to_list(1..1000)}
      ])

    inputs = Inputs.inputs([layer])

    frame = %{
      kind: "grid",
      scales: %{"step" => %{kind: :linear}, "lane" => %{kind: :linear, domain: [0, 1]}}
    }

    {:ok, _} = Scales.realize(Models.Grid, frame, inputs, %{width: 10, height: 10}, [])
    {:call_count, gets} = :erlang.trace_info(mfa, :call_count)
    {:call_count, columns} = :erlang.trace_info(column, :call_count)
    {:call_count, extents} = :erlang.trace_info(extent, :call_count)

    fixed = %{kind: "grid", scales: %{"step" => %{kind: :linear, domain: [0, 1]}}}
    {:ok, _} = Scales.realize(Models.Grid, fixed, inputs, %{width: 10, height: 10}, [])
    {:call_count, after_fixed} = :erlang.trace_info(extent, :call_count)

    :erlang.trace_pattern(mfa, false, [:call_count])
    :erlang.trace_pattern(column, false, [:call_count])
    :erlang.trace_pattern(extent, false, [:call_count])

    # A linear domain is the column's extent, read from its buffers: no column decoded (#62).
    assert gets == 0
    assert columns == 0
    assert extents == 1
    assert after_fixed == extents
  end
end
