defmodule Macaw.Frame.A11yStatusTest do
  # Status beyond hue, what a layer kind owes, and the functions (spec/11 §8–§10).
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Macaw.Data.Schema
  alias Macaw.Draw.Render
  alias Macaw.Frame.{Keyboard, LayerKit, Placements, Reach, Summary}
  alias Macaw.Frame.Document.Coverage
  alias Macaw.Frame.Test.{A11y, LayerDraw, LayerFixtures, LayerKinds}

  defp tree(html), do: LazyHTML.from_fragment(html)
  defp all(html, selector), do: html |> tree() |> LazyHTML.query(selector) |> Enum.to_list()

  defp attr(node, name) do
    case LazyHTML.attribute(node, name) do
      [value | _] -> value
      [] -> nil
    end
  end

  @zones %{
    "color" => %{kind: :ordinal, domain: ["ok", "warn", "down"], range: [:good, :warning, :bad]}
  }

  defp zones,
    do:
      for(
        {z, i} <- Enum.with_index(["ok", "warn", "down"]),
        do: %{"x" => i, "y" => i + 1, "zone" => z}
      )

  defp symbols(frame, style) do
    design = %{
      slots: %{"s" => %{fields: ["x", "y", "zone"]}},
      frames: %{"main" => frame},
      layers: [%{kind: "symbol", data: "s", channels: %{"x" => "x", "y" => "y"}, style: style}]
    }

    value = A11y.value(design, %{"s" => zones()})
    assert value.faults == []

    for path <- all(Macaw.Frame.Render.svg(value.drawing), ".mw-layer-symbol path"),
        do: attr(path, "d")
  end

  # -- §8.1 -------------------------------------------------------------------------------

  # a11y-cues-rule
  @tag verifies: ["spec/11-accessibility.md#a11y-cues-rule"]
  test "a symbol layer with marker shape {:field, \"zone\"} through an ordinal color scale onto good, warning and bad draws a circle, a triangle and a cross; a stroke dash bound the same way draws the roles' dashes; a polar symbol keeps its glyph",
    do: a11y_cues_rule()

  defp a11y_cues_rule do
    frame = A11y.frame(@zones)
    bound = symbols(frame, %{marker: %{shape: {:field, "zone"}}})

    glyph = fn shape, i -> Enum.at(symbols(frame, %{marker: %{shape: shape}}), i) end
    assert bound == [glyph.(:circle, 0), glyph.(:triangle, 1), glyph.(:cross, 2)]

    # A stroke dash bound to the field: each role's dash, solid for good.
    lines = %{
      slots: %{"s" => %{fields: ["x", "y", "zone"]}},
      frames: %{"main" => frame},
      layers: [
        %{
          kind: "line",
          data: "s",
          channels: %{"x" => "x", "y" => "y", "series" => "zone"},
          style: %{stroke: %{dash: {:field, "zone"}}}
        }
      ]
    }

    rows = for z <- ["ok", "warn", "down"], x <- 0..2, do: %{"x" => x, "y" => x, "zone" => z}
    value = A11y.value(lines, %{"s" => rows})
    assert value.faults == []

    dashes =
      for path <- all(Macaw.Frame.Render.svg(value.drawing), ".mw-layer-line path"),
          do: {attr(path, "data-series"), attr(path, "stroke-dasharray")}

    assert Enum.sort(dashes) == Enum.sort([{"ok", nil}, {"warn", "6 3"}, {"down", "2 3"}])

    # A polar symbol keeps its glyph at its bent point: the same path, moved.
    polar = %{
      kind: "polar",
      scales:
        Map.merge(@zones, %{
          "angle" => %{kind: :linear},
          "r" => %{kind: :linear, domain: [0, :auto]}
        })
    }

    [_circle, triangle, _cross] = symbols(polar, %{marker: %{shape: {:field, "zone"}}})
    assert triangle == Enum.at(bound, 1)
  end

  # -- §8.2 -------------------------------------------------------------------------------

  # a11y-data-colors-rule
  @tag verifies: ["spec/11-accessibility.md#a11y-data-colors-rule"]
  test "a rect layer coloring by a :term field of colors whose value is under 3:1 on the background draws neutral and reports the fault at the layer; the kit refuses a kind that draws a data color with no declared cue",
    do: a11y_data_colors_rule()

  defp a11y_data_colors_rule do
    design = %{
      slots: %{"s" => %{fields: ["x", "y", "c"]}},
      frames: %{"main" => A11y.frame()},
      layers: [
        %{
          kind: "rect",
          data: "s",
          channels: %{"x0" => "x", "x1" => 1, "y0" => 0, "y1" => "y"},
          style: %{fill: {:field, "c"}}
        }
      ]
    }

    schema =
      Schema.new!(%{"x" => %{type: :number}, "y" => %{type: :number}, "c" => %{type: :term}})

    rows = [%{"x" => 0.2, "y" => 2, "c" => "#1f4e79"}, %{"x" => 0.6, "y" => 3, "c" => "#f8f8f8"}]
    value = A11y.value(design, %{"s" => rows}, schemas: %{"s" => schema})

    assert [{["design", :layers, 0, :style], {:data_color, "c", {:contrast, ratio}}}] =
             value.faults

    assert ratio < 3
    [readable, pale] = all(Macaw.Frame.Render.svg(value.drawing), "rect")
    assert attr(readable, "fill") == "#1f4e79"
    assert attr(pale, "fill") =~ "var(--mw-neutral"
    # Each data color carries its cue.
    assert attr(readable, "data-mw-cue") == "c"

    # The kit refuses a kind that draws a data color with no cue beside it.
    assert [{:theme_roles, {_where, {:literal, _tag, "fill", "#ff0000"}}} | _] =
             LayerKit.check(:theme_roles, LayerKinds.Literal, [])
  end

  # -- §8.3 -------------------------------------------------------------------------------

  # a11y-coverage-rule
  @tag verifies: ["spec/11-accessibility.md#a11y-coverage-rule"]
  test "a status strip whose style mapping covers ok and warning but the schema also declares down is {:uncovered, \"state\", [\"down\"]}; with a declared name \"Degraded\" for \"degraded\", the summary, the table and the readout say Degraded",
    do: a11y_coverage_rule()

  defp a11y_coverage_rule do
    schema = Schema.new!(%{"state" => %{type: :category, values: ["ok", "warning", "down"]}})

    strip = %{
      slots: %{"s" => %{fields: ["state"]}},
      styles: %{"ok" => %{fill: :good}, "warning" => %{fill: :warning}},
      layers: [%{kind: "rect", data: "s", style: [{:field, "state"}]}]
    }

    assert {:error, [{[:layers, 0, :style], {:uncovered, "state", ["down"]}}]} =
             Coverage.check(strip, %{"s" => schema})

    # A declared name labels the value in the summary, the table and the readout alike.
    named =
      Schema.new!(%{
        "state" => %{
          type: :category,
          values: [%{value: "ok", name: "OK"}, %{value: "degraded", name: "Degraded"}]
        },
        "t" => %{type: :number},
        "n" => %{type: :number}
      })

    design = %{
      slots: %{"s" => %{fields: ["t", "n", "state"]}},
      frames: %{"main" => A11y.frame()},
      layers: [
        %{kind: "line", data: "s", channels: %{"x" => "t", "y" => "n", "series" => "state"}}
      ]
    }

    rows =
      for {s, i} <- Enum.with_index(["ok", "degraded"]),
          t <- 0..2,
          do: %{"t" => t, "n" => i + t, "state" => s}

    value = A11y.value(design, %{"s" => rows}, schemas: %{"s" => named})
    assert Summary.text(value) =~ "2 series: OK and Degraded"
    reach = Reach.new(value)
    assert [%{name: "OK"}, %{name: "Degraded"}] = Reach.series(reach)
    assert Reach.point(reach, {1, 0}).text =~ "Degraded, 1 of 3"
    {:ok, html} = Summary.table(value)
    assert IO.iodata_to_binary(html) =~ "<td>Degraded</td>"
  end

  # -- §9 ---------------------------------------------------------------------------------

  defmodule Unsummarized do
    @moduledoc false
    # A dot that answers no summary contribution.
    use LayerKinds.Base, except: [:summary]
    def summary(_layer, _table, _model), do: nil
  end

  # a11y-kind-contract-rule
  @tag verifies: ["spec/11-accessibility.md#a11y-kind-contract-rule"]
  test "the layer kit fails a test kind that answers no summary contribution, and passes every first-cut kind's fixtures on all five checks",
    do: a11y_kind_contract_rule()

  defp a11y_kind_contract_rule do
    assert [{:summary, {_where, {:not_a_summary, nil}}} | _] =
             LayerKit.check(:summary, Unsummarized, [])

    for name <-
          ~w(line area percentile_band rect band rose x_band rule symbol circle needle arc path text choose tiles),
        kind = LayerDraw.kind(name),
        fixtures = LayerFixtures.of(name) do
      # 1. its summary contribution, and 2. its items' row keys (the kit's :summary
      # check holds both); 3. the cue beside every data color (:theme_roles).
      assert LayerKit.check(:summary, kind, fixtures: fixtures) == [], name
      assert LayerKit.check(:theme_roles, kind, fixtures: fixtures) == [], name

      # 4. It places its items for the keyboard in a cartesian model: drawn from the
      # placement it draws as it draws placing itself.
      for %{model: %{kind: "cartesian"} = frame} = fixture <- fixtures do
        table = LayerDraw.table(fixture.rows)
        model = LayerDraw.model(frame, fixture.layer, table, size: fixture.size)

        {:ok, layer} =
          Macaw.Frame.Layer.checked(fixture.layer, kind: kind, schema: fixture.schema)

        layer = Map.put(layer, "frame", "main")
        placed = Placements.place(layer, table, model)
        {:ok, own} = kind.draw(layer, table, model)
        {:ok, read} = kind.draw(placed, table, model)

        assert Render.to_string(own, :svg, []) == Render.to_string(read, :svg, []),
               "#{name} #{fixture.name}"

        assert kind.summary(layer, table, model) == kind.summary(placed, table, model)
      end
    end

    # 5. Its role cues where it draws a marker or a stroke bound by a field: the marker
    # kinds and the stroked kinds read a role's glyph and dash (§8.1, a11y-cues).
    frame = A11y.frame(@zones)

    for kind <- ["symbol"] do
      design = %{
        slots: %{"s" => %{fields: ["x", "y", "zone"]}},
        frames: %{"main" => frame},
        layers: [
          %{
            kind: kind,
            data: "s",
            channels: %{"x" => "x", "y" => "y"},
            style: %{marker: %{shape: {:field, "zone"}}}
          }
        ]
      }

      value = A11y.value(design, %{"s" => zones()})

      assert all(Macaw.Frame.Render.svg(value.drawing), ".mw-layer path")
             |> Enum.map(&attr(&1, "d"))
             |> Enum.uniq()
             |> length() == 3
    end
  end

  # -- §10 --------------------------------------------------------------------------------

  # a11y-functions-rule
  @tag verifies: ["spec/11-accessibility.md#a11y-functions-rule"]
  test "every function of the table answers its documented shape for a fixture Frame and never raises on generated malformed input",
    do: a11y_functions_rule()

  defp a11y_functions_rule do
    value = A11y.value(A11y.line_design(), %{"s" => A11y.line_rows()})
    summary = Summary.new(value)
    assert %Summary{name: "Line chart", frames: [%{kind: "line chart"}]} = summary
    assert is_binary(Summary.text(summary)) and Summary.text(value) == Summary.text(summary)
    assert {:ok, html} = Summary.table(value, limit: 5)
    assert IO.iodata_to_binary(html) =~ "<table"

    assert [role: "img", "aria-label": "Line chart", "aria-describedby": "d"] =
             Summary.attrs(summary, "d")

    assert Summary.description(summary, "d") =~ ~s(id="d")
    placements = Placements.new(value)
    assert %{0 => %{read: %Macaw.Frame.Layer.Read{}}} = placements
    reach = Reach.new(value, placements)

    assert Keyboard.request(%{"from" => nil, "moves" => ["next", %{"at" => [1, 2]}], "seq" => 1}) ==
             {:ok, %{from: nil, moves: [:next, {:at, {1, 2}}], seq: 1}}

    assert Keyboard.request(%{"moves" => ["sideways"], "seq" => 1}) == :error

    assert %{seq: 4, at: {0, 0}, point: %{text: _}, series: 1, points: 51} =
             Keyboard.answer(reach, 4, {0, 0})

    assert %{"seq" => 4, "at" => [0, 0]} = Keyboard.payload(Keyboard.answer(reach, 4, {0, 0}))

    # A chart lays out no diagram: it has no walk, and writes none.
    assert Macaw.Frame.Keyboard.Graph.new(value) == nil
    assert Macaw.Frame.Keyboard.Graph.payload(nil, "Line") == nil
    assert Macaw.Frame.Keyboard.Graph.attrs(nil, "Line") == []

    check all(junk <- term(), other <- term(), max_runs: 60) do
      _ = Summary.new(junk)
      _ = Summary.text(junk)
      assert {:error, _} = Summary.table(junk, [])
      table = Summary.table(value, junk)
      assert match?({:ok, _}, table) or match?({:error, [_ | _]}, table)
      _ = Summary.attrs(junk, other)
      _ = Summary.description(junk, other)
      assert Placements.new(junk) == %{} or is_struct(junk, Macaw.Frame.Value)
      junk_reach = Reach.new(junk, nil)
      assert Reach.count(junk_reach) == 0
      _ = Reach.series(junk)
      _ = Reach.point(reach, junk)
      _ = Reach.move(reach, junk, [other])
      _ = Reach.move(reach, nil, List.wrap(junk))
      _ = Reach.identity(reach, junk)
      _ = Reach.find(reach, junk)
      _ = Reach.nearest(reach, junk)
      _ = Reach.keyed(reach, junk)
      assert Keyboard.request(junk) == :error or match?({:ok, _}, Keyboard.request(junk))
      assert is_map(Keyboard.answer(junk, other, junk))
      assert is_map(Keyboard.payload(junk))
      assert Macaw.Frame.Keyboard.Graph.new(junk) == nil
      assert Macaw.Frame.Keyboard.Graph.payload(junk, other) == nil
      assert Macaw.Frame.Keyboard.Graph.attrs(junk, other) == []
      {answer, _value} = Macaw.Frame.request(value, {"key", junk})
      assert is_map(answer)
    end
  end
end
