defmodule Macaw.Frame.Client.CanvasTest do
  # The canvas commands (spec/10 §4.1), from visualize's canvas_test.exs, canvas_scope_test.exs
  # and paint_test.exs. The canvas targets' rows of the grid gate (spec/12 §5.1) join with
  # keyed segments (spec/10 §6), the agreement of the canvas targets with the binary stream.
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Macaw.Draw.IR.{Element, Path, Transform}
  alias Macaw.Draw.IR.Paint, as: IRPaint
  alias Macaw.Draw.Render
  alias Macaw.Draw.Render.Canvas
  alias Macaw.Frame.Test.Generators

  @tau 2 * :math.pi()

  defp commands(node) do
    {:ok, commands} = Render.render(node, :canvas, format: :commands)
    commands
  end

  # rendering-canvas-commands-rule
  @tag verifies: ["spec/10-rendering.md#rendering-canvas-commands-rule"]
  test "rendering-canvas-commands-rule", do: rendering_canvas_commands_rule()

  defp rendering_canvas_commands_rule do
    fill = %{fill: "#f00", stroke: :none}

    # Each node type writes its commands; a leaf with a style is scoped.
    assert commands(Element.rect(1, 2, 3, 4, fill)) ==
             [
               save: [],
               set_fillStyle: ["#f00"],
               beginPath: [],
               rect: [1, 2, 3, 4],
               fill: [],
               restore: []
             ]

    # Absence of a fill is not :none: a canvas fills nothing (spec/10 §2.3).
    assert commands(Element.circle(1, 2, 3)) == [beginPath: [], arc: [1, 2, 3, 0, @tau]]

    assert commands(Element.ellipse(1, 2, 3, 4, %{fill: "#000"})) ==
             [
               save: [],
               set_fillStyle: ["#000"],
               beginPath: [],
               ellipse: [1, 2, 3, 4, 0, 0, @tau],
               fill: [],
               restore: []
             ]

    # A line is never filled, and strokes only where its effective stroke is present.
    assert commands(Element.line(0, 0, 4, 4)) == [beginPath: [], moveTo: [0, 0], lineTo: [4, 4]]

    assert commands(Element.group([Element.line(0, 0, 4, 4)], style: %{fill: "#f00"})) ==
             [
               save: [],
               set_fillStyle: ["#f00"],
               beginPath: [],
               moveTo: [0, 0],
               lineTo: [4, 4],
               restore: []
             ]

    assert commands(Element.polygon([{0, 0}, {1, 0}, {1, 1}], %{fill: :none, stroke: "#000"})) ==
             [
               save: [],
               set_strokeStyle: ["#000"],
               beginPath: [],
               moveTo: [0, 0],
               lineTo: [1, 0],
               lineTo: [1, 1],
               closePath: [],
               stroke: [],
               restore: []
             ]

    assert commands(Element.polyline([], %{})) == [beginPath: []]

    path = Path.from_commands([{:M, 0, 0}, {:C, 1, 1, 2, 2, 3, 3}, {:Q, 4, 4, 5, 5}, :Z])

    assert commands(Element.path(path, %{fill: :none, stroke: "#000"})) ==
             [
               save: [],
               set_strokeStyle: ["#000"],
               beginPath: [],
               moveTo: [0, 0],
               bezierCurveTo: [1, 1, 2, 2, 3, 3],
               quadraticCurveTo: [4, 4, 5, 5],
               closePath: [],
               stroke: [],
               restore: []
             ]

    # A group: save, its transform, its style, children, restore, always.
    g =
      Element.group([Element.circle(0, 0, 1)],
        transform: Transform.translate(3, 4),
        style: %{fill: "#0f0"}
      )

    assert commands(g) ==
             [
               save: [],
               translate: [3, 4],
               set_fillStyle: ["#0f0"],
               beginPath: [],
               arc: [0, 0, 1, 0, @tau],
               fill: [],
               restore: []
             ]

    assert commands(Element.group([])) == [save: [], restore: []]

    # A root is its children; definitions, titles and descriptions draw nothing.
    root =
      Element.root(10, 10, children: [Element.title("t"), Element.desc("d"), Element.defs([])])

    assert commands(root) == []

    assert commands(Element.image("/a.png", 0, 0, 4, 4)) == [drawImage: ["/a.png", 0, 0, 4, 4]]

    # A clipped node: save, its transform, the clip, its own commands without the transform.
    clipped =
      Element.clip(
        %{Element.rect(0, 0, 9, 9) | transform: Transform.translate(1, 1)},
        Element.circle(0, 0, 5),
        :outside
      )

    assert [
             save: [],
             translate: [1, 1],
             beginPath: [],
             rect: [-100_000, -100_000, 200_000, 200_000],
             arc: [0, 0, 5, 0, @tau],
             clip: ["evenodd"],
             beginPath: [],
             rect: [0, 0, 9, 9],
             restore: []
           ] = commands(clipped)

    # A leaf with a transform is scoped; one without writes no pair.
    moved = %{Element.circle(0, 0, 1) | transform: Transform.translate(2, 2)}
    assert [{:save, []}, {:translate, [2, 2]} | _] = commands(moved)
    assert List.last(commands(moved)) == {:restore, []}
    refute {:save, []} in commands(Element.circle(0, 0, 1))

    # An identity's span around its commands.
    span = Element.put_attr(Element.rect(0, 0, 2, 2), "data-mw-id", "a")
    assert [{:motion, ["a", [0, 0, 2, 2], []]} | rest] = commands(span)
    assert List.last(rest) == {:motionEnd, []}

    # Every command, over generated scenes, names a method or property but the seven.
    %{methods: methods, properties: properties} = Canvas.canvas_names()
    known = methods ++ properties ++ Canvas.replayed()
    assert length(Canvas.replayed()) == 7

    check all(scene <- Generators.scene(), max_runs: 200) do
      for {cmd, args} <- commands(scene) do
        assert cmd in known and is_list(args)
        name = cmd |> Atom.to_string() |> String.trim_leading("set_")
        assert name =~ ~r/^[a-zA-Z_]+$/
      end
    end
  end

  # rendering-canvas-json
  @tag verifies: ["spec/10-rendering.md#rendering-canvas-json"]
  test "rendering-canvas-json", do: rendering_canvas_json()

  defp rendering_canvas_json do
    {:ok, json} = Render.render(Element.text("a \"q\"\n\\", 0, 1.5), :canvas, format: :json)
    json = IO.iodata_to_binary(json)
    assert json == ~S([{"cmd":"fillText","args":["a \"q\"\n\\",0,1.5]}])
    refute Regex.replace(~r/"(\\.|[^"\\])*"/, json, "") =~ ~r/\s/

    assert {:error, [{[1], {:bad_command, {:nope, []}}}]} =
             Canvas.json([{:fill, []}, {:nope, []}])

    check all(scene <- Generators.scene(), max_runs: 200) do
      {:ok, commands} = Render.render(scene, :canvas, format: :commands)
      {:ok, json} = Render.render(scene, :canvas, format: :json)
      json = IO.iodata_to_binary(json)
      refute json =~ ~r/[\n\t]/
      decoded = JSON.decode!(json)
      assert length(decoded) == length(commands)

      for {%{"cmd" => cmd, "args" => args}, {name, expected}} <- Enum.zip(decoded, commands) do
        assert cmd == Atom.to_string(name)
        assert same?(args, expected), "#{cmd}: #{inspect(args)} vs #{inspect(expected)}"
      end
    end
  end

  # Numbers as path data formats them, round-tripped within its precision.
  defp same?(a, b) when is_list(a) and is_list(b),
    do: length(a) == length(b) and Enum.all?(Enum.zip(a, b), fn {x, y} -> same?(x, y) end)

  defp same?(a, b) when is_number(a) and is_number(b), do: abs(a - b) <= 1.0e-3 * max(1, abs(b))
  defp same?(nil, nil), do: true
  defp same?(a, b) when is_binary(a) and is_atom(b), do: a == Atom.to_string(b)
  defp same?(a, b), do: a == b

  # rendering-canvas-text
  @tag verifies: ["spec/10-rendering.md#rendering-canvas-text"]
  test "rendering-canvas-text", do: rendering_canvas_text()

  defp rendering_canvas_text do
    # A text under a group of font size 20 sets font 20px sans-serif, its em dy read at 20.
    text = Element.text("A", x: 0, y: 10, dy: "0.5em")
    group = Element.group([text], style: %{font_size: 20})
    commands = commands(group)
    assert {:set_font, ["20px sans-serif"]} in commands
    assert {:fillText, ["A", 0, 20.0]} in commands

    # A group's setup writes no set_font.
    [{:save, []} | after_save] = commands
    assert hd(after_save) == {:save, []}

    # A first tspan without dy takes the text's dy; later lines their own.
    lines =
      Element.text("", x: 0, y: 0, dy: 5)

    lines = %{
      lines
      | content: nil,
        children: [Element.tspan("one", %{x: 0}), Element.tspan("two", %{x: 0, dy: 12})]
    }

    # The renderers require a tspan's dy; the commands read one that has none as SVG does.
    draws = for {:fillText, args} <- Canvas.commands(lines, %{}), do: args
    assert draws == [["one", 0, 5], ["two", 0, 17]]

    # A text whose own fill is none under a group's fill writes strokeText alone.
    halo = Element.text("H", 0, 0, %{fill: :none, stroke: "#fff"})
    drawn = commands(Element.group([halo], style: %{fill: "#000"}))
    assert {:strokeText, ["H", 0, 0]} in drawn
    refute Enum.any?(drawn, &match?({:fillText, _}, &1))
  end

  # rendering-canvas-paint
  @tag verifies: ["spec/10-rendering.md#rendering-canvas-paint"]
  test "rendering-canvas-paint", do: rendering_canvas_paint()

  defp rendering_canvas_paint do
    linear = %IRPaint{
      id: "l",
      type: :linear,
      geometry: %{x1: 0, y1: 0, x2: 1, y2: 1},
      stops: [{0, "#000000", 1}, {1, "#ffffff", 0.5}]
    }

    # A linear gradient on a 4:1 box is mapped exactly: at every point of the box the
    # canvas gradient's parameter equals the box-unit gradient's.
    rect = Element.rect(10, 20, 40, 10, %{fill: linear})

    [{:linearGradient, ["fill", x0, y0, x1, y1, stops]}] =
      for {:linearGradient, _} = c <- commands(rect), do: c

    assert stops == [[0, "rgba(0,0,0,1)"], [1, "rgba(255,255,255,0.502)"]]

    for u <- [0, 0.25, 0.5, 1], v <- [0, 0.3, 1] do
      {px, py} = {10 + 40 * u, 20 + 10 * v}
      canvas = ((px - x0) * (x1 - x0) + (py - y0) * (y1 - y0)) / ((x1 - x0) ** 2 + (y1 - y0) ** 2)
      box = (u + v) / 2
      assert_in_delta canvas, box, 1.0e-9
    end

    # A radial fill is drawn under the box transform.
    radial = %IRPaint{
      id: "r",
      type: :radial,
      geometry: %{cx: 0.5, cy: 0.5, r: 0.5},
      stops: [{0, "#000", 1}]
    }

    assert [
             save: [],
             transform: [40, 0, 0, 10, 10, 20],
             radialGradient: ["fill", 0.5, 0.5, 0.5, _],
             fill: [],
             restore: []
           ] =
             commands(Element.rect(10, 20, 40, 10, %{fill: radial}))
             |> Enum.drop_while(&(&1 != {:save, []}))
             |> Enum.take(5)

    # A box without area draws no paint.
    flat = commands(Element.rect(0, 0, 10, 0, %{fill: linear}))
    refute Enum.any?(flat, &match?({:linearGradient, _}, &1))
    refute {:fill, []} in flat

    # A hatch draws whatever the box.
    hatch = %IRPaint{
      id: "h",
      type: :hatch,
      color: "#333",
      geometry: %{pattern: :lines, angle: 45, spacing: 6, width: 1}
    }

    hatched = commands(Element.rect(0, 0, 10, 0, %{fill: hatch}))
    assert {:hatchPattern, ["fill", "lines", 45, 6, 1, "rgba(51,51,51,1)", nil]} in hatched
    assert {:fill, []} in hatched
  end

  # rendering-targets-agree
  @tag verifies: ["spec/10-rendering.md#rendering-targets-agree"]
  test "rendering-targets-agree", do: rendering_targets_agree()

  defp rendering_targets_agree do
    alias Macaw.Frame.Test.CanvasReplay
    alias Macaw.Frame.Client.CanvasAgreeTest.Helpers

    path =
      Path.from_commands([{:M, 0, 0}, {:L, 4, 0}, {:C, 5, 1, 6, 2, 7, 3}, {:Q, 8, 4, 9, 5}, :Z])

    styles = [
      %{fill: "#f00"},
      %{stroke: "#00f", stroke_width: 3, stroke_linecap: :round, stroke_linejoin: :bevel},
      %{stroke: "#000", stroke_dasharray: "3 1", stroke_dashoffset: 2},
      %{fill: "#0f0", fill_opacity: 0.5, stroke: "#000", stroke_opacity: 0.25},
      %{fill: "#0f0", opacity: 0.5, blend: :multiply},
      %{fill: "#0f0", effect: :shadow, effect_radius: 4},
      %{fill: "#0f0", effect: :blur},
      %{fill: :none, stroke: :current_color, stroke_width: 2, vector_effect: :non_scaling_stroke}
    ]

    leaves =
      for style <- styles,
          node <- [
            Element.rect(1, 2, 3, 4, style),
            Element.circle(5, 5, 2, style),
            Element.ellipse(5, 5, 3, 2, style),
            Element.line(0, 0, 9, 9, style),
            Element.polyline([{0, 0}, {3, 4}, {6, 0}], style),
            Element.polygon([{0, 0}, {3, 4}, {6, 0}], style),
            Element.path(path, style)
          ],
          do: node

    scene =
      Element.group(
        [
          Element.group(leaves,
            style: %{fill: "#333", stroke: "#999"},
            transform: Transform.translate(2, 3)
          ),
          Element.group([Element.group(Enum.take(leaves, 7), style: %{opacity: 0.5})],
            style: %{stroke_width: 2}
          ),
          Element.clip(
            Element.rect(0, 0, 9, 9, %{fill: "#123"}),
            Element.circle(4, 4, 3),
            :inside
          ),
          Element.text("not on the stream", 0, 0),
          Element.image("/a.png", 0, 0, 1, 1)
        ],
        transform: %Transform{operations: [{:scale, 2, 2}, {:rotate, 10}]}
      )

    commands = CanvasReplay.geometric(CanvasReplay.draws(:canvas, scene))
    binary = CanvasReplay.draws(:binary, scene)
    assert length(commands) > 100
    assert Helpers.same?(commands, binary)

    # The regression (seeds 28 and 780286, macaw_frame#85): a path that opens with no move,
    # closes, then arcs to where it opened. It opens at the origin on every target, so the
    # close returns there and the arc is drawn from it, not dropped by one target and drawn
    # by the other.
    opened =
      Element.path(
        Path.from_commands([
          {:L, 1000.0, 1000.0},
          :Z,
          {:A, 50.0, 50.0, 180.0, 0, 0, 1000.0, 1000.0}
        ]),
        %{fill: "#3b6fa8", stroke: :current_color}
      )

    assert [{:moveTo, [0, 0]}, {:lineTo, [1000.0, 1000.0]}, {:closePath, []}, {:ellipse, _}] =
             Canvas.path_data(opened.path)

    assert Helpers.same?(
             CanvasReplay.geometric(CanvasReplay.draws(:canvas, opened)),
             CanvasReplay.draws(:binary, opened)
           )

    assert File.read!("priv/static/macaw_frame/decoder.js") =~ "ctx.moveTo(0, 0);"

    check all(scene <- Generators.scene(), max_runs: 200) do
      assert Helpers.same?(
               CanvasReplay.geometric(CanvasReplay.draws(:canvas, scene)),
               CanvasReplay.draws(:binary, scene)
             )
    end
  end

  # rendering-targets-opacity
  @tag verifies: ["spec/10-rendering.md#rendering-targets-opacity"]
  test "rendering-targets-opacity", do: rendering_targets_opacity()

  # The raster half (the same pixels as resvg's raster of the SVG) runs where resvg is,
  # in the :resvg test below.
  defp rendering_targets_opacity do
    alias Macaw.Frame.Test.CanvasReplay

    circle = Element.circle(5, 5, 4, %{fill: "#f00", opacity: 0.5})

    scene =
      Element.group([Element.group([circle], style: %{opacity: 0.5})], style: %{opacity: 0.5})

    assert [%{alpha: 0.125}] = CanvasReplay.geometric(CanvasReplay.draws(:canvas, scene))
    assert [%{alpha: 0.125}] = CanvasReplay.draws(:binary, scene)

    # An incremental strip's region stream draws it at the same alpha.
    {:ok, record} =
      Macaw.Draw.Render.Incremental.encode_incremental({2, 0}, {20, 20}, [{{0, 0, 20, 20}, scene}])

    {:ok, [{:incremental, :scroll_x, _, _, _, [{_region, records}]}]} =
      Macaw.Draw.Render.Binary.Decoder.decode(record)

    assert [%{alpha: 0.125}] = CanvasReplay.records(records)

    # The SVG-element stream folds the element's opacity into its color: the product holds.
    {:ok, svg_stream} = Macaw.Draw.Render.Binary.encode(Macaw.Draw.SVG.Element.from_ir(scene), [])
    [%{alpha: alpha, paint: {_, _, _, a}}] = CanvasReplay.stream(svg_stream)
    assert_in_delta alpha * a / 255, 0.125, 0.005
  end

  @tag :resvg
  # rendering-targets-opacity
  @tag verifies: ["spec/10-rendering.md#rendering-targets-opacity"]
  test "a circle at 0.125 through three opacities rasterizes as resvg rasterizes the SVG" do
    circle = Element.circle(10, 10, 8, %{fill: "#ff0000", opacity: 0.5})

    scene =
      Element.group([Element.group([circle], style: %{opacity: 0.5})], style: %{opacity: 0.5})

    flat = Element.circle(10, 10, 8, %{fill: "#ff0000", opacity: 0.125})

    raster = fn node ->
      {:ok, svg} = Macaw.Draw.Render.to_string([node], :svg, width: 20, height: 20)
      {:ok, png, _warnings} = Macaw.Draw.Render.Raster.to_png(svg, Macaw.Frame.Test.Resvg.opts())
      png
    end

    # The canvas writes the product as one alpha: the flat circle is its picture.
    {_w, _h, a} = Macaw.Frame.Test.PNG.decode(raster.(scene))
    {_w, _h, b} = Macaw.Frame.Test.PNG.decode(raster.(flat))
    assert Macaw.Frame.Test.PNG.differing(a, b, 2) == 0
  end

  # The grid gate's canvas rows (spec/12 §5.1): visualize's bounds per target and grid.
  @grid_bounds %{
    {:canvas, {50, 50}} => 3_400_000,
    {:canvas, {16, 30}} => 670_000,
    {:binary, {50, 50}} => 3_500_000,
    {:binary, {16, 30}} => 690_000
  }

  # Measured 2026-11-17 (macaw_frame#70), the delivery and the render with the host's
  # declarations held, the hit index and the hooks' elements written: canvas 1,756,260 and
  # 402,549; binary 2,014,027 and 452,312.
  @grid_measured %{
    {:canvas, {50, 50}} => 1_756_260,
    {:canvas, {16, 30}} => 402_549,
    {:binary, {50, 50}} => 2_014_027,
    {:binary, {16, 30}} => 452_312
  }

  # perf-grid-work
  @tag :gate
  @tag timeout: 600_000
  @tag verifies: ["spec/12-performance.md#perf-grid-work"]
  test "perf-grid-work", do: perf_grid_work()

  defp perf_grid_work do
    alias Macaw.Frame.Test.{Grid, Work}

    for {{target, {rows, cols}} = row, bound} <- @grid_bounds do
      {value, now} = Grid.before(rows, cols, render: target)
      declarations = Grid.declarations(value)
      {count, {moved, markup}} = Work.gate(fn -> Grid.moved(value, now, declarations) end)

      assert moved.faults == [] and markup =~ "<canvas"
      assert [%{target: ^target}] = moved.drawing.canvases

      assert count <= bound,
             "#{rows} × #{cols} on #{target}: #{count} reductions, over #{bound} " <>
               "(measured #{@grid_measured[row]})"
    end
  end

  # perf-grid-wire
  @tag :gate
  @tag timeout: 600_000
  @tag verifies: ["spec/12-performance.md#perf-grid-wire"]
  test "perf-grid-wire", do: perf_grid_wire()

  # The binary canvas's wire counts its stream (macaw_frame#63): the diff of the render
  # and the cell's stream element, plus the frames carrying the changed segments' bytes.
  # Measured 2026-11-17: canvas 3,049 bytes of 3,075,084; binary 2,624 bytes (its diff
  # and one frame) of 2,031,442.
  defp perf_grid_wire do
    alias Macaw.Frame.Test.Grid

    for target <- [:canvas, :binary] do
      {value, now} = Grid.before(50, 50, render: target)
      declarations = Grid.declarations(value)
      first = Grid.render(value, declarations)
      {moved, markup} = Grid.moved(value, now, declarations)
      {diff, frames} = Grid.live({value, first}, {moved, markup})
      sent = byte_size(diff) + Enum.sum_by(frames, &byte_size/1)
      whole = byte_size(Grid.wire("", Grid.first(value, first)))

      assert sent <= 200_000, "#{target}: a move sent #{sent} bytes"
      assert sent < whole / 10, "#{target}: a move sent #{sent} bytes; the first render #{whole}"
    end
  end

  # perf-grid-stream
  @tag :gate
  @tag timeout: 600_000
  @tag verifies: ["spec/12-performance.md#perf-grid-stream"]
  test "perf-grid-stream", do: perf_grid_stream()

  # A connected move on the binary canvas (macaw_frame#63): its frames carry the changed
  # segments raw, at most three quarters of their Base64; the move (delivery, render and
  # `segments/1`, which the cell reads after the batch) calls no `Base.encode64`, counted
  # by a trace, and its reductions, counted by the gate, stay within the grid's bound.
  # Measured 2026-11-17 at 50 × 50: 1,889,628 reductions (the move alone with Base64
  # segments, before macaw_frame#63: 2,014,027); 233 raw bytes against 312 in Base64.
  defp perf_grid_stream do
    alias Macaw.Frame.Test.{Grid, Stream, Trace, Work}

    {value, now} = Grid.before(50, 50, render: :binary)
    declarations = Grid.declarations(value)
    first = Grid.render(value, declarations)

    move = fn ->
      {moved, markup} = Grid.moved(value, now, declarations)
      {moved, markup, Macaw.Frame.segments(moved)}
    end

    {count, {moved, markup, drawing}} = Work.gate(move)
    assert count <= @grid_bounds[{:binary, {50, 50}}], "a connected move spent #{count}"

    {calls, _} = Trace.count(move, [{Base, :encode64, 1}, {Base, :encode64, 2}])
    assert calls == %{{Base, :encode64, 1} => 0, {Base, :encode64, 2} => 0}

    {_entries, frames} = Stream.carry(Stream.first(Macaw.Frame.segments(value)), drawing)
    assert frames != []
    raw = Enum.sum_by(frames, fn {_key, _token, bytes} -> byte_size(bytes) end)
    base64 = Enum.sum_by(frames, fn {_key, _token, bytes} -> byte_size(Base.encode64(bytes)) end)
    assert raw * 4 <= base64 * 3, "#{raw} raw bytes against #{base64} in Base64"

    # The wire counts the frames, and the markup carries none of their bytes.
    {diff, sent} = Grid.live({value, first}, {moved, markup})
    assert length(sent) == length(frames)
    refute Enum.any?(frames, fn {_k, _t, bytes} -> diff =~ Base.encode64(bytes) end)
  end

  # perf-grid-ms
  @tag :benchmark
  @tag verifies: ["spec/12-performance.md#perf-grid-ms"]
  test "perf-grid-ms", do: perf_grid_ms()

  defp perf_grid_ms do
    alias Macaw.Frame.Test.Grid

    for target <- [:canvas, :binary],
        {{rows, cols}, budget} <- [{{50, 50}, 100}, {{16, 30}, 25}] do
      {before, now} = Grid.move(rows, cols)
      {value, _now} = Grid.before(rows, cols, render: target)
      declarations = Grid.declarations(value)

      task =
        Task.async(fn ->
          {times, _value} =
            Enum.map_reduce(1..9, value, fn i, value ->
              delivery = if rem(i, 2) == 1, do: now, else: before

              {us, {moved, _markup}} =
                :timer.tc(fn -> Grid.moved(value, delivery, declarations) end)

              {us, moved}
            end)

          times |> Enum.take(-5) |> Enum.sort() |> Enum.at(2)
        end)

      median = Task.await(task, :infinity)
      assert median <= budget * 1000, "#{rows} × #{cols} on #{target}: #{div(median, 1000)} ms"
    end
  end

  test "every renderer answers faults for a scene it cannot write, on the canvas too" do
    check all({scene, _expected} <- Generators.malformed_scene(), max_runs: 50) do
      {:error, svg} = Render.render(scene, :svg, [])
      assert {:error, ^svg} = Render.render(scene, :canvas, format: :commands)
    end
  end
end

defmodule Macaw.Frame.Client.CanvasAgreeTest.Helpers do
  @moduledoc false
  # Draws compared field by field: the box within half a unit (f32 and an ellipse's cubic
  # arcs hold it so), every other number within the f32 the binary stream writes it in.
  def same?(a, b) do
    length(a) == length(b) and
      Enum.all?(Enum.zip(a, b), fn {x, y} ->
        Map.keys(x) == Map.keys(y) and close?(x.box, y.box) and
          Enum.all?(Map.delete(x, :box), fn {k, v} -> near?(v, Map.fetch!(y, k)) end)
      end)
  end

  defp close?(nil, nil), do: true

  defp close?(a, b) when is_list(a) and is_list(b),
    do:
      Enum.all?(Enum.zip(a, b), fn {p, q} -> abs(p - q) <= 0.5 + 1.0e-3 * max(abs(p), abs(q)) end)

  defp close?(_a, _b), do: false

  defp near?(a, b) when is_number(a) and is_number(b), do: abs(a - b) <= 2.0e-3 * max(1, abs(b))

  defp near?(a, b) when is_list(a) and is_list(b),
    do: length(a) == length(b) and Enum.all?(Enum.zip(a, b), fn {p, q} -> near?(p, q) end)

  defp near?(a, b) when is_tuple(a) and is_tuple(b),
    do: near?(Tuple.to_list(a), Tuple.to_list(b))

  defp near?(a, b), do: a == b
end
