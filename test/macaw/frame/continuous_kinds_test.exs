defmodule Macaw.Frame.ContinuousKindsTest do
  # The continuous kinds (spec/04 §4.1–§4.6): line, area, band, x_band, rule and
  # percentile_band, drawn as the Frame draws them.
  use ExUnit.Case, async: true

  import Macaw.Frame.Test.LayerDraw

  alias Macaw.Draw.IR.Element
  alias Macaw.Draw.Shape.Line, as: LineShape

  @frame %{
    kind: "cartesian",
    margin: %{top: 0, right: 0, bottom: 0, left: 0},
    scales: %{"x" => %{kind: :linear, domain: [0, 10]}, "y" => %{kind: :linear, domain: [0, 10]}}
  }

  @polar %{
    kind: "polar",
    margin: %{top: 0, right: 0, bottom: 0, left: 0},
    scales: %{
      "angle" => %{kind: :band, domain: ["a", "b", "c", "d"]},
      "r" => %{kind: :linear, domain: [0, 10]}
    }
  }

  defp paths(group), do: of_type(group, :path)

  # layers-line-category-y
  @tag verifies: ["spec/04-layer-kinds.md#layers-line-category-y"]
  test "a step line over states declared in the order idle, low, high places each row at its state's band center with idle lowest and high highest; an observed state the schema does not declare is placed above the declared ones; an area over a band y fills to the range's start",
    do: layers_line_category_y()

  defp layers_line_category_y do
    schema = Macaw.Data.Schema.new!(%{state: %{type: :category, order: ~w(idle low high)}})
    frame = %{@frame | scales: %{"x" => %{kind: :linear, domain: [0, 10]}, "y" => %{kind: :band}}}

    rows =
      for {t, state} <- [{0, "idle"}, {2, "high"}, {4, "low"}, {6, "stuck"}, {8, "idle"}],
          do: %{"t" => t, "state" => state}

    node = %{kind: "line", channels: %{"x" => "t", "y" => "state"}, style: %{curve: :step_after}}
    {group, _svg, _layer, model} = draw(node, rows, frame, schema: schema, size: {100, 120})

    y = model.scales["y"]
    assert y.domain == ["stuck", "high", "low", "idle"]
    center = fn state -> Macaw.Draw.Scale.apply(y, state) + Macaw.Draw.Scale.bandwidth(y) / 2 end
    assert center.("idle") > center.("low") and center.("low") > center.("high")

    # The step path visits each row's band center, in row order: idle 105, high 45, low 75,
    # the undeclared stuck 15 (first, at the top), idle again.
    assert Enum.map(~w(idle high low stuck), center) == [105.0, 45.0, 75.0, 15.0]
    [path] = paths(group)
    assert d(path) == "M0,105H20V45H40V75H60V15H80V105"

    # An area over the same band y fills down to the range's start.
    area = %{kind: "area", channels: %{"x" => "t", "y" => "state"}}
    {_group, _svg, layer, model} = draw(area, rows, frame, schema: schema, size: {100, 120})
    assert Macaw.Frame.Layers.Area.baseline(layer, model) == hd(model.scales["y"].range) * 1.0
  end

  # layers-line-rule
  @tag verifies: ["spec/04-layer-kinds.md#layers-line-rule"]
  test "a line draws one path per series in its curve, breaks at unplaced rows and at gaps, draws nothing for a wholly unplaced series, closes over a full categorical turn by appending its first row at angle plus sweep, and is labeled at each series' last point",
    do: layers_line_rule()

  defp layers_line_rule do
    rows = [
      %{"t" => 0, "v" => 0, "s" => "a"},
      %{"t" => 2, "v" => 2, "s" => "a"},
      %{"t" => 4, "v" => nil, "s" => "a"},
      %{"t" => 6, "v" => 6, "s" => "a"},
      %{"t" => 8, "v" => 8, "s" => "a"},
      %{"t" => 1, "v" => 5, "s" => "b"},
      %{"t" => 3, "v" => 5, "s" => "b"},
      %{"t" => 5, "v" => nil, "s" => "z"}
    ]

    node = %{
      kind: "line",
      channels: %{"x" => "t", "y" => "v", "series" => "s"},
      label: %{text: "\#{field(s)}"}
    }

    {group, _svg, _layer, _model} = draw(node, rows, @frame, size: {100, 100})

    # One path per placed series, broken at the unplaced row; z draws nothing.
    [a, b] = paths(group)
    assert {a.attrs["data-series"], b.attrs["data-series"]} == {"a", "b"}
    assert d(a) == "M0,100L20,80M60,40L80,20"
    assert d(b) == "M10,50L30,50"

    # The curve is the style's, and equals the generator's direct call.
    curved = put_in(node, [:style], %{curve: :monotone_x})
    {group, _, _, _} = draw(curved, Enum.take(rows, 2), @frame, size: {100, 100})
    {:ok, shape} = LineShape.curve(LineShape.new(), :monotone_x, [])

    assert d(hd(paths(group))) ==
             Macaw.Draw.Render.path_data(
               LineShape.runs_path(shape, [[{0.0, 100.0}, {20.0, 80.0}]]),
               :svg
             )

    # Labeled at each series' last placed point.
    [la, lb] = labels(elem(draw(node, rows, @frame, size: {100, 100}), 0))
    assert {la.attrs.x, la.attrs.y, la.content} == {80.0, 16.0, "a"}
    assert {lb.attrs.x, lb.content} == {30.0, "b"}

    # A full categorical turn appends the first row at its angle plus the sweep.
    turn = [
      %{"c" => "a", "v" => 5},
      %{"c" => "b", "v" => 5},
      %{"c" => "c", "v" => 5},
      %{"c" => "d", "v" => 5}
    ]

    {group, _, _, model} =
      draw(%{kind: "line", channels: %{"x" => "c", "y" => "v"}}, turn, @polar)

    [radar] = paths(group)
    commands = radar.path.commands
    assert length(Enum.filter(commands, &match?({:M, _, _}, &1))) == 1
    assert model.name == :polar
    assert length(commands) >= 5

    # A gap in the window field breaks the path.
    {:ok, schema} =
      Macaw.Data.Schema.new(%{
        "t" => %{type: :number, window: true},
        "v" => %{type: :number, continuity: 1}
      })

    gapped = [
      %{"t" => 0, "v" => 1},
      %{"t" => 1, "v" => 2},
      %{"t" => 5, "v" => 3},
      %{"t" => 6, "v" => 4}
    ]

    {group, _, _, _} =
      draw(%{kind: "line", channels: %{"x" => "t", "y" => "v"}}, gapped, @frame,
        schema: schema,
        size: {100, 100}
      )

    assert d(hd(paths(group))) == "M0,90L10,80M50,70L60,60"
  end

  # layers-device-line
  @tag verifies: ["spec/04-layer-kinds.md#layers-device-line"]
  test "a linear cartesian line of more than 4w points draws M4 of its device pixel columns at the context's resolution within the ink bound; within the limit, under any other curve, dashed, or in another model it draws every point; keys, crosshair, keyboard and summary read every row",
    do: layers_device_line()

  defp layers_device_line do
    n = 2_000
    rows = for i <- 0..(n - 1), do: %{"t" => i * 10 / n, "v" => 5 + 4 * :math.sin(i / 7)}
    node = %{kind: "line", channels: %{"x" => "t", "y" => "v"}}

    points = fn group ->
      group |> of_type(:path) |> hd() |> Map.fetch!(:path) |> Map.fetch!(:commands)
    end

    # 100 px wide: the limit is 400 points at resolution 1, 800 at 2.
    {group, _, layer, model} = draw(node, rows, @frame, size: {100, 100})
    reduced = points.(group)
    assert length(reduced) <= 400
    {sharper, _, _, _} = draw(node, rows, @frame, size: {100, 100}, resolution: 2)
    assert length(points.(sharper)) > length(reduced) and length(points.(sharper)) <= 800

    # Within the ink bound: every kept point is a drawn point, and each device pixel column
    # keeps its first, lowest, highest and last, so the ink moves within one pixel.
    assert length(points.(elem(draw(node, Enum.take(rows, 300), @frame, size: {100, 100}), 0))) ==
             300

    assert length(points.(elem(draw(node, rows, @frame, size: {1000, 100}), 0))) == n
    kept = Enum.map(reduced, fn {_c, x, y} -> {x, y} end)
    place = &Macaw.Draw.Scale.apply(model.scales[&1], &2)
    original = Enum.map(rows, fn r -> {place.("x", r["t"]), place.("y", r["v"])} end)
    rounded = fn {x, y} -> {Float.round(x * 1.0, 6), Float.round(y * 1.0, 6)} end
    assert MapSet.subset?(MapSet.new(kept, rounded), MapSet.new(original, rounded))
    by_column = Enum.group_by(kept, fn {x, _y} -> floor(x) end)
    original = Enum.group_by(original, fn {x, _y} -> floor(x) end)

    for {column, kept} <- by_column do
      ys = Enum.map(Map.fetch!(original, column), &elem(&1, 1))
      kept_ys = Enum.map(kept, &elem(&1, 1))
      assert_in_delta Enum.min(kept_ys), Enum.min(ys), 1.0e-6
      assert_in_delta Enum.max(kept_ys), Enum.max(ys), 1.0e-6
    end

    # Any other curve, a dash, another model: every point.
    assert length(
             points.(
               elem(
                 draw(Map.put(node, :style, %{curve: :monotone_x}), rows, @frame,
                   size: {100, 100}
                 ),
                 0
               )
             )
           ) > 400

    assert length(
             points.(
               elem(
                 draw(Map.put(node, :style, %{stroke: %{dash: [4, 2]}}), rows, @frame,
                   size: {100, 100}
                 ),
                 0
               )
             )
           ) == n

    # Every row is still read: the summary counts and reaches all of them.
    summary = kind("line").summary(layer, table(rows), model)
    assert summary.count == n and length(summary.reach) == n
  end

  # layers-area-rule
  @tag verifies: ["spec/04-layer-kinds.md#layers-area-rule"]
  test "an area fills to the clamped zero baseline when none is given and to a given one as given, one path per series, breaking as a line; its summary word follows a stack step's offset",
    do: layers_area_rule()

  defp layers_area_rule do
    rows = [
      %{"t" => 0, "v" => 6, "lo" => 4, "s" => "a"},
      %{"t" => 10, "v" => 8, "lo" => 5, "s" => "a"},
      %{"t" => 0, "v" => 2, "lo" => 1, "s" => "b"},
      %{"t" => 10, "v" => 3, "lo" => 1, "s" => "b"}
    ]

    above_zero = put_in(@frame, [:scales, "y"], %{kind: :linear, domain: [2, 10]})
    node = %{kind: "area", channels: %{"x" => "t", "y" => "v", "series" => "s"}}
    {group, _, _, _} = draw(node, Enum.take(rows, 2), above_zero, size: {100, 100})
    # A domain excluding zero fills to the nearer plot edge, the bottom.
    assert d(hd(paths(group))) == "M0,50L100,25L100,100L0,100Z"

    {group, _, _, _} =
      draw(put_in(node, [:channels, "y0"], "lo"), Enum.take(rows, 2), above_zero,
        size: {100, 100}
      )

    assert d(hd(paths(group))) == "M0,50L100,25L100,62.5L0,75Z"

    {group, _, _, _} = draw(node, rows, @frame, size: {100, 100})
    assert Enum.map(paths(group), & &1.attrs["data-series"]) == ["a", "b"]

    {:ok, layer} = Macaw.Frame.Layer.checked(node, kind: kind("area"))
    model = model(@frame, node, table(rows))
    table = table(rows)
    area = kind("area")
    assert area.summary(layer, table, model).kind == "area chart"
    stacked = %{layer | "data" => %{slot: "s", steps: [%{"op" => "stack", "fields" => ["v"]}]}}
    assert area.summary(stacked, table, model).kind == "stacked area chart"

    wiggle = %{
      layer
      | "data" => %{
          slot: "s",
          steps: [%{"op" => "stack", "fields" => ["v"], "offset" => :wiggle}]
        }
    }

    assert area.summary(wiggle, table, model).kind == "streamgraph"
  end

  # layers-band-rule
  @tag verifies: ["spec/04-layer-kinds.md#layers-band-rule"]
  test "a band draws one rectangle per row from x0 to x1 at y with its height, bends to a sector in polar, fits labels by its width and is auxiliary beside a data layer",
    do: layers_band_rule()

  defp layers_band_rule do
    frame = put_in(@frame, [:scales, "y"], %{kind: :band, domain: ["up", "down"]})

    rows = [
      %{"a" => 1, "b" => 3, "y" => "up", "s" => "long label"},
      %{"a" => 5, "b" => 9, "y" => "down", "s" => "ok"}
    ]

    node = %{
      kind: "band",
      channels: %{"x0" => "a", "x1" => "b", "y" => "y"},
      options: %{"height" => 20},
      label: %{text: "\#{field(s)}", anchor: :middle, fit: :hide}
    }

    {group, _, layer, model} = draw(node, rows, frame, size: {100, 100})
    [r1, r2] = of_type(group, :rect)

    assert Map.take(r1.attrs, [:x, :y, :width, :height]) == %{
             x: 10.0,
             y: 15.0,
             width: 20.0,
             height: 20
           }

    assert Map.take(r2.attrs, [:x, :width]) == %{x: 50.0, width: 40.0}
    # The 20-wide band hides its 10-character label; the 40-wide one fits "ok".
    assert Enum.map(labels(group), & &1.content) == ["ok"]

    {sector, _, _, _} =
      draw(
        %{node | channels: %{"x0" => "a", "x1" => "b", "y" => 5}},
        [%{"a" => 1, "b" => 3}],
        %{
          @polar
          | scales: %{
              "angle" => %{kind: :linear, domain: [0, 10]},
              "r" => %{kind: :linear, domain: [0, 10]}
            }
        }
      )

    assert [path] = paths(sector)
    assert Enum.any?(path.path.commands, &match?({:A, _, _, _, _, _, _, _}, &1))

    band = kind("band")
    summary = band.summary(layer, table(rows), model)
    assert summary.auxiliary and summary.kind == nil
    alone = put_in(layer, ["context", :alone], true)
    assert band.summary(alone, table(rows), model).kind == "timeline"
  end

  # layers-x-band-rule
  @tag verifies: ["spec/04-layer-kinds.md#layers-x-band-rule"]
  test "an x band spans the plot's height clamped to its width and draws nothing wholly outside; in polar it is a wedge over the r range; its label is the generator's",
    do: layers_x_band_rule()

  defp layers_x_band_rule do
    rows = [%{"a" => -5, "b" => 3, "s" => "x"}, %{"a" => 12, "b" => 15, "s" => "y"}]

    node = %{
      kind: "x_band",
      channels: %{"x0" => "a", "x1" => "b"},
      label: %{text: "\#{field(s)}"}
    }

    {group, _, _, _} = draw(node, rows, @frame, size: {100, 100})
    [rect] = of_type(group, :rect)

    assert Map.take(rect.attrs, [:x, :y, :width, :height]) == %{
             x: 0,
             y: 0,
             width: 30.0,
             height: 100
           }

    [label] = labels(group)
    assert {label.content, label.attrs.dx, label.attrs.dy} == {"x", 3, 10}

    polar = %{
      @polar
      | scales: %{
          "angle" => %{kind: :linear, domain: [0, 10]},
          "r" => %{kind: :linear, domain: [0, 10]}
        }
    }

    {wedge, _, _, _} = draw(%{node | label: nil}, [%{"a" => 1, "b" => 3}], polar)
    assert [path] = paths(wedge)
    assert Enum.any?(path.path.commands, &match?({:A, _, _, _, _, _, _, _}, &1))
  end

  # layers-rule-rule
  @tag verifies: ["spec/04-layer-kinds.md#layers-rule-rule"]
  test "a rule at x spans the plot height and at y the plot width with its label at the left end; outside the plot it draws nothing; in polar x is a spoke and y an arc; its reading feeds the domain",
    do: layers_rule_rule()

  defp layers_rule_rule do
    {down, _, _, _} =
      draw(%{kind: "rule", channels: %{"x" => "t"}}, [%{"t" => 5}, %{"t" => 20}], @frame,
        size: {100, 100}
      )

    [line] = of_type(down, :line)
    assert Map.take(line.attrs, [:x1, :x2, :y1, :y2]) == %{x1: 50.0, x2: 50.0, y1: 0, y2: 100}

    {across, _, _, _} =
      draw(%{kind: "rule", channels: %{"y" => "v"}, label: %{text: "max"}}, [%{"v" => 5}], @frame,
        size: {100, 100}
      )

    [line] = of_type(across, :line)
    assert Map.take(line.attrs, [:x1, :x2, :y1, :y2]) == %{x1: 0, x2: 100, y1: 50.0, y2: 50.0}
    [label] = labels(across)
    assert {label.attrs.x, label.attrs.dx, label.attrs.dy, label.content} == {0, 3, -3, "max"}
    assert line.style.stroke =~ "var(--mw-series-1"

    polar = %{
      @polar
      | scales: %{
          "angle" => %{kind: :linear, domain: [0, 10]},
          "r" => %{kind: :linear, domain: [0, 10]}
        }
    }

    {spoke, _, _, _} = draw(%{kind: "rule", channels: %{"x" => "t"}}, [%{"t" => 5}], polar)
    {ring, _, _, _} = draw(%{kind: "rule", channels: %{"y" => "v"}}, [%{"v" => 5}], polar)
    assert [_spoke] = paths(spoke) ++ of_type(spoke, :line)
    assert [arc] = paths(ring)

    radii =
      for {_c, x, y} <- arc.path.commands,
          uniq: true,
          do: Float.round(:math.sqrt(x * x + y * y), 3)

    assert [_one_radius] = radii
    assert length(arc.path.commands) > 10

    # A threshold's reading feeds the y domain, so it is in view.
    inferred = put_in(@frame, [:scales, "y"], %{kind: :linear})
    model = model(inferred, %{kind: "rule", channels: %{"y" => 90}}, table([%{"v" => 1}]))
    assert Enum.max(model.scales["y"].domain) >= 90
  end

  # layers-percentile-band-rule
  @tag verifies: ["spec/04-layer-kinds.md#layers-percentile-band-rule"]
  test "a percentile band draws the outer band, the inner band and the median in that order at their opacities, omits a band whose channels are absent, takes no series, and breaks all three paths at a gap",
    do: layers_percentile_band_rule()

  defp layers_percentile_band_rule do
    rows = [
      %{"t" => 0, "m" => 5, "il" => 4, "ih" => 6, "ol" => 2, "oh" => 8},
      %{"t" => 1, "m" => 5, "il" => 4, "ih" => 6, "ol" => 2, "oh" => 8},
      %{"t" => 5, "m" => 5, "il" => 4, "ih" => 6, "ol" => 2, "oh" => 8},
      %{"t" => 6, "m" => 5, "il" => 4, "ih" => 6, "ol" => 2, "oh" => 8}
    ]

    channels = %{
      "x" => "t",
      "median" => "m",
      "inner_lo" => "il",
      "inner_hi" => "ih",
      "outer_lo" => "ol",
      "outer_hi" => "oh"
    }

    {group, _, _, _} =
      draw(%{kind: "percentile_band", channels: channels}, rows, @frame, size: {100, 100})

    [outer, inner, median] = paths(group)

    assert {outer.style.class, outer.style.fill_opacity, outer.style.stroke} ==
             {"outer", 0.2, :none}

    assert {inner.style.class, inner.style.fill_opacity} == {"inner", 0.4}
    assert {median.style.class, median.style.fill} == {"median", :none}

    {inner_only, _, _, _} =
      draw(
        %{kind: "percentile_band", channels: Map.drop(channels, ["outer_lo", "outer_hi"])},
        rows,
        @frame
      )

    assert Enum.map(paths(inner_only), & &1.style.class) == ["inner", "median"]
    refute Enum.any?(kind("percentile_band").channels(), &(&1.name == "series"))

    {:ok, schema} =
      Macaw.Data.Schema.new(%{
        "t" => %{type: :number, window: true},
        "m" => %{type: :number, continuity: 2},
        "il" => %{type: :number},
        "ih" => %{type: :number},
        "ol" => %{type: :number},
        "oh" => %{type: :number}
      })

    {gapped, _, _, _} =
      draw(%{kind: "percentile_band", channels: channels}, rows, @frame,
        schema: schema,
        size: {100, 100}
      )

    for path <- paths(gapped) do
      assert length(Enum.filter(path.path.commands, &match?({:M, _, _}, &1))) == 2
    end

    assert %Element{} = group
  end
end
