defmodule Macaw.Frame.Client.HooksTest do
  # The client hooks (spec/10 §7–§7.12), from visualize's hook tests. The hooks are static
  # ES modules; with no node on this host their run over the recording stub is macaw#355's
  # (spec/14 §5), so each hint is held here by what the server writes for the hook and by
  # a reading of the hook's source: the names it emits, publishes and requests, the
  # listeners it removes, the text it writes. The Elixir helpers are executed.
  use ExUnit.Case, async: true

  alias Macaw.Data.{Delivery, Table}
  alias Macaw.Draw.IR.Element
  alias Macaw.Frame.Hooks
  alias Macaw.Frame.Hooks.{Brush, Crosshair, Items, States, Zoom}
  alias Macaw.Frame.Test.{A11y, Grid, Host, Work}
  alias Macaw.Frame.Value

  @dir "priv/static/macaw_frame"

  defp js(file), do: File.read!(Path.join(@dir, file))

  # The listener discipline (D-47): each handler added by a reference is removed by it.
  defp listeners_removed?(source) do
    added = Regex.scan(~r/addEventListener\('([a-z]+)', (this\.[A-Za-z]+)/, source)

    Enum.all?(added, fn [_, name, handler] ->
      source =~ "removeEventListener('#{name}', #{handler}"
    end)
  end

  defp line(n \\ 51) do
    rows =
      if n == 51,
        do: A11y.line_rows(),
        else: for(i <- 0..(n - 1), do: %{"x" => i, "y" => rem(i * 37, 101) * 1.0})

    A11y.value(A11y.line_design(), %{"s" => rows})
  end

  # rendering-hooks-declared
  @tag verifies: ["spec/10-rendering.md#rendering-hooks-declared"]
  test "rendering-hooks-declared", do: rendering_hooks_declared()

  defp rendering_hooks_declared do
    {:ok, info} = Macaw.Component.info(Macaw.Frame)
    assert info.hooks == Hooks.hooks()

    table = ~w(FrameTooltip FrameCrosshair FrameBrush FrameZoom FrameLegend FrameKeyboard
               FrameResize FrameMotion FrameCanvas FrameBinary FrameIncremental)

    assert Enum.sort(Map.keys(info.hooks)) == Enum.sort(table)
    siblings = Enum.map(Hooks.files(), &Path.basename/1)

    # The files are the hooks' and the shared sibling modules they import, each once.
    assert Enum.sort(Hooks.files()) == Enum.sort(Map.values(Hooks.hooks()) ++ Hooks.shared())
    assert Enum.all?(Hooks.shared(), &(Path.basename(&1) in siblings))

    for path <- Hooks.files() do
      assert File.regular?(path), path
      source = File.read!(path)

      for [_, from] <- Regex.scan(~r/import\s[^;]*?from\s+'([^']+)'/s, source) do
        assert from == "/macaw_component/client.js" or
                 (String.starts_with?(from, "./") and Path.basename(from) in siblings),
               "#{path} imports #{from}"
      end

      # No top-level object literal defines a key twice (visualize #923): the hook object's
      # methods, read at two spaces of indent.
      keys = Regex.scan(~r/^  ([A-Za-z_]+)\([^)]*\)\s*\{/m, source) |> Enum.map(&List.last/1)

      assert keys -- Enum.uniq(keys) == [],
             "#{path} defines #{inspect(keys -- Enum.uniq(keys))} twice"
    end

    # Each hook file default-exports the hook object, as the contract checks.
    for {_name, path} <- Hooks.hooks(),
        do: assert(Macaw.Component.Compile.default_export?(File.read!(path)), path)
  end

  # rendering-hooks-no-eval
  @tag verifies: ["spec/10-rendering.md#rendering-hooks-no-eval"]
  test "rendering-hooks-no-eval", do: rendering_hooks_no_eval()

  defp rendering_hooks_no_eval do
    for path <- Hooks.files() do
      source = File.read!(path)
      refute source =~ ~r/\beval\s*\(/, path
      refute source =~ ~r/new\s+Function/, path
      refute source =~ ~r/setAttribute\(\s*['"]style['"]/, path
      refute source =~ ~r/\.(innerHTML|outerHTML)\s*=/, path
      refute source =~ ~r/import[^;]*from\s+['"]https?:/, path
      assert listeners_removed?(source), "#{path} keeps a listener"
    end
  end

  # rendering-hooks-arm
  @tag verifies: ["spec/10-rendering.md#rendering-hooks-arm"]
  test "rendering-hooks-arm", do: rendering_hooks_arm()

  defp rendering_hooks_arm do
    value = line()
    html = A11y.render(value, mode: :live)

    # With the request transition present, the drawing holds no crosshair arrays until arm.
    assert html =~ ~s(phx-hook="FrameCrosshair")
    refute html =~ "data-mw-xs"

    {%{"armed" => true}, armed} = Macaw.Frame.request(value, {"arm", %{"hook" => "crosshair"}})
    armed_html = A11y.render(armed, mode: :live)
    assert armed_html =~ "data-mw-xs" and armed_html =~ "data-mw-ys"

    # The arrays arrive with the next delivery too, recomputed over it.
    rows = for i <- 0..60, do: %{"x" => i, "y" => i * 1.0}
    {:ok, table} = Table.from(rows)
    moved = Value.delivery(armed, "s", Delivery.new!(table))
    assert [_ | _] = moved.crosshair
    {"data-mw-xs", xs} = List.keyfind(moved.crosshair, "data-mw-xs", 0)
    assert length(JSON.decode!(xs)) == 61

    # Disarm drops them.
    {%{"armed" => false}, disarmed} =
      Macaw.Frame.request(moved, {"disarm", %{"hook" => "crosshair"}})

    refute A11y.render(disarmed, mode: :live) =~ "data-mw-xs"

    # The hook asks only where the request is declared, redraws at the pointer's last
    # position when the arrays arrive, and draws nothing until then.
    source = js("crosshair.js")
    assert source =~ "requestDeclared(this, 'arm', { hook: 'crosshair' })"
    assert source =~ "requestDeclared(this, 'disarm', { hook: 'crosshair' })"
    assert source =~ ~r/updated\(\)/
  end

  # rendering-hooks-bus
  @tag verifies: ["spec/10-rendering.md#rendering-hooks-bus"]
  test "rendering-hooks-bus", do: rendering_hooks_bus()

  defp rendering_hooks_bus do
    sync = js("sync.js")

    # Values are domain values, mapped through each chart's own data-mw-x: toDomain and
    # toChart, null outside the domain.
    assert sync =~ "export function toDomain" and sync =~ "export function toChart"
    assert sync =~ "export function toChartExtent"
    assert sync =~ "return null"

    # The publisher ignores its echo; a Frame with no group publishes nothing.
    assert sync =~ "contains"
    assert sync =~ "data-mw-group"

    # The keys are the four of 01 §5.2.
    for {file, key} <- [{"tooltip.js", "'.item'"}, {"brush.js", "'.brush'"}],
        do: assert(js(file) =~ key, "#{file} #{key}")

    # The server names the group and the mapping; an undeclared key is refused by the
    # client module (it throws), which the hooks call.
    client = File.read!("deps/macaw_component/priv/static/macaw_component/client.js")
    assert client =~ "is not declared in local"
    assert sync =~ "bus()"

    plain = line()
    grouped = put_in(plain.compiled.context[:sync], "ops")
    html = A11y.render(grouped, mode: :live)
    assert html =~ ~s(data-mw-group="ops")
    assert html =~ "data-mw-x="
    refute A11y.render(line(), mode: :live) =~ "data-mw-group"
  end

  # rendering-hooks-click-key
  @tag verifies: ["spec/10-rendering.md#rendering-hooks-click-key"]
  test "rendering-hooks-click-key", do: rendering_hooks_click_key()

  defp rendering_hooks_click_key do
    # The item's written declared fields and identity, the same on SVG and canvas.
    {svg_value, _now} = Grid.before(4, 4, render: :svg)
    {canvas_value, _now} = Grid.before(4, 4, render: :binary)
    [first | _] = Macaw.Frame.Events.items(svg_value.drawing)
    [canvas_first | _] = Macaw.Frame.Events.items(canvas_value.drawing)
    assert first.identity == canvas_first.identity and first.value == canvas_first.value

    [{_key, piece} | _] = canvas_value.drawing.items
    %{"event" => "cell_click", "items" => [[item, identity, value | _] | _]} = JSON.decode!(piece)
    assert item == first.item and identity == first.identity and value == first.value

    # The hook sends the declared event, else pick, with value and identity and nothing
    # else: no datum, no item key, no ordinal.
    items = js("items.js")
    assert items =~ "item.event || 'pick'"
    assert items =~ "{ value: item.value, identity: item.identity }"
    refute items =~ ~r/emitDeclared\([^)]*item\.item/
  end

  # rendering-hooks-states-rule
  @tag verifies: ["spec/10-rendering.md#rendering-hooks-states-rule"]
  test "rendering-hooks-states-rule", do: rendering_hooks_states_rule()

  defp rendering_hooks_states_rule do
    design =
      A11y.line_design(%{
        styles: %{
          "hover" => %{stroke: %{color: {:color, "bad"}, width: 3}}
        }
      })

    value = A11y.value(design, %{"s" => A11y.line_rows()})
    [{"data-mw-hover", hover}] = States.attrs(value, :hover)
    look = JSON.decode!(hover)
    assert look["stroke"] =~ ~r/^#[0-9a-f]{6}$/ and look["stroke-width"] == "3"
    # Only the keys an overlay draws.
    assert Enum.all?(
             Map.keys(look),
             &(&1 in ~w(fill fill-opacity stroke stroke-width stroke-opacity stroke-dasharray stroke-linecap stroke-linejoin opacity))
           )

    [{"data-mw-focused", focused}] = States.attrs(value, :focused)
    assert JSON.decode!(focused)["stroke-dasharray"] == "4 2"
    # Held by the drawing, so a render resolves no look (spec/12 §7).
    assert %{hover: ^hover, focused: ^focused} = value.drawing.looks
    assert {:error, _} = States.attrs(value, :pressed)

    # A theme swap changes the next hover's outline: the theme's palette is read.
    plain = A11y.value(A11y.line_design(), %{"s" => A11y.line_rows()})
    [{"data-mw-hover", none}] = States.attrs(plain, :hover)
    refute none == hover

    # The hook re-reads it on updated().
    assert js("tooltip.js") =~ "data-mw-hover"
  end

  # rendering-hooks-tooltip-rule
  @tag verifies: ["spec/10-rendering.md#rendering-hooks-tooltip-rule"]
  test "rendering-hooks-tooltip-rule", do: rendering_hooks_tooltip_rule()

  defp rendering_hooks_tooltip_rule do
    source = js("tooltip.js")
    # Text, never markup; named values before raw ones; show false shows nothing.
    assert source =~ ".textContent = "
    refute source =~ "innerHTML"
    assert source =~ "data-mw-named-"
    assert source =~ "data-mw-tooltip-show"
    # Outlined in the hover style; the tooltip and the overlay are removed at teardown.
    assert source =~ "data-mw-hover"
    assert source =~ ~r/destroyed\(\)\s*\{/
    assert source =~ "removeChild(this.tip)"
    assert listeners_removed?(source)

    # The image carries the hook and the hover look.
    html = A11y.render(line(), mode: :live)
    assert html =~ ~s(phx-hook="FrameTooltip")
    assert html =~ "data-mw-hover="
  end

  # rendering-hooks-hit-index
  @tag verifies: ["spec/10-rendering.md#rendering-hooks-hit-index"]
  test "rendering-hooks-hit-index", do: rendering_hooks_hit_index()

  defp rendering_hooks_hit_index do
    {value, _now} = Grid.before(4, 4, render: :canvas)
    [canvas] = value.drawing.canvases
    index = Items.index(Element.group([canvas.scene]))
    [%{"event" => "cell_click", "items" => items}] = index

    # The hit index names exactly the keyed elements of the SVG drawing of the same scene.
    {svg_value, _now} = Grid.before(4, 4, render: :svg)

    keyed =
      Regex.scan(~r/data-mw-item="([^"]+)"/, svg_value.drawing.svg) |> Enum.map(&List.last/1)

    assert Enum.map(items, &hd/1) == keyed

    # Each item is a rect in the chart's user units, grown by half the stroke width.
    assert Enum.all?(items, &match?([_, _, _, "r", _, _, _, _], &1))

    # The pieces join back to the index.
    joined =
      value.drawing.items
      |> Enum.map(fn {_k, piece} -> JSON.decode!(piece) end)
      |> Enum.flat_map(& &1["items"])

    assert joined == items
    assert Items.json(Element.group([])) == "[]"
    assert js("items.js") =~ "isPointInPath"
  end

  # rendering-hooks-observe
  @tag verifies: ["spec/10-rendering.md#rendering-hooks-observe"]
  test "rendering-hooks-observe", do: rendering_hooks_observe()

  defp rendering_hooks_observe do
    source = js("tooltip.js")
    # Absent, nothing is observed; hover_item reports leave then enter on a change.
    assert source =~ "data-mw-observes"
    assert source =~ "hover_item"
    assert source =~ ~r/'leave'[\s\S]*'enter'/
    # view and dwell through an IntersectionObserver at threshold 0.5.
    assert source =~ "IntersectionObserver"
    assert source =~ "0.5"
    # The transport is open (macaw#167): nothing is sent.
    refute source =~ ~r/pushEvent\(['"]mw-observ/

    # The server writes no data-mw-observes until a host enables an observation.
    refute A11y.render(line(), mode: :live) =~ "data-mw-observes"
  end

  # rendering-hooks-context
  @tag verifies: ["spec/10-rendering.md#rendering-hooks-context"]
  test "rendering-hooks-context", do: rendering_hooks_context()

  defp rendering_hooks_context do
    source = js("tooltip.js")
    assert source =~ "contextmenu"
    assert source =~ "500"
    assert source =~ "800"
    assert source =~ "preventDefault"
    assert source =~ "emitItem(this, item, 'context')"
    # Over an item with no context event the menu is left alone.
    assert js("items.js") =~ "if (!name) return false"
  end

  # rendering-hooks-crosshair-rule
  @tag verifies: ["spec/10-rendering.md#rendering-hooks-crosshair-rule"]
  test "rendering-hooks-crosshair-rule", do: rendering_hooks_crosshair_rule()

  defp rendering_hooks_crosshair_rule do
    value = line()
    {:ok, attrs} = Crosshair.attrs(value, 0)
    attrs = Map.new(attrs)
    xs = JSON.decode!(attrs["data-mw-xs"])
    [ys] = JSON.decode!(attrs["data-mw-ys"])

    # The arrays equal the vertices the SVG path draws.
    [_, layer] = String.split(Macaw.Frame.Render.svg(value.drawing), "mw-layer-line", parts: 2)
    [d] = Regex.run(~r/<path d="([^"]+)"/, layer, capture: :all_but_first)

    vertices =
      Regex.scan(~r/[ML]([-0-9.e]+),([-0-9.e]+)/, d)
      |> Enum.map(fn [_, x, y] ->
        {String.to_float(x <> if(x =~ ".", do: "", else: ".0")),
         String.to_float(y <> if(y =~ ".", do: "", else: ".0"))}
      end)

    for {x, y} <- Enum.zip(xs, ys),
        do: assert(Enum.any?(vertices, fn {vx, vy} -> abs(vx - x) < 1 and abs(vy - y) < 1 end))

    assert attrs["data-mw-plot"] =~ ~r/^\d+(\.\d+)?,\d+(\.\d+)?,\d+(\.\d+)?,\d+(\.\d+)?$/
    assert attrs["data-mw-size"] == "400,240"

    # It measures the drawing, never the container, through its viewBox.
    source = js("crosshair.js")
    assert source =~ "drawingOf"
    assert js("items.js") =~ "viewBox"

    # A facet or a polar frame answers an error.
    polar =
      A11y.line_design(%{
        frames: %{
          "main" => %{kind: "polar", scales: %{"x" => %{kind: :linear}, "y" => %{kind: :linear}}}
        }
      })

    polar_value = A11y.value(polar, %{"s" => A11y.line_rows()})
    assert Crosshair.attrs(polar_value, 0) in [{:error, :not_cartesian}, {:error, :no_xy}]
    assert Crosshair.attrs(value, 9) == {:error, :no_xy}
  end

  # rendering-hooks-crosshair-columns
  @tag verifies: ["spec/10-rendering.md#rendering-hooks-crosshair-columns"]
  test "rendering-hooks-crosshair-columns", do: rendering_hooks_crosshair_columns()

  defp rendering_hooks_crosshair_columns do
    xs = for i <- 0..49_999, do: i * 1140 / 50_000
    at_one = Crosshair.at_resolution(xs, 1140, 1)
    at_two = Crosshair.at_resolution(xs, 1140, 2)
    assert length(at_one) <= 1140 * 3 and length(at_two) <= 2280 * 3
    assert length(at_one) < length(xs)

    # A pointer at each column's center snaps to the same x as over the whole array.
    nearest = fn list, p -> Enum.min_by(list, &abs(&1 - p)) end

    for column <- Enum.take_every(0..1139, 37) do
      center = column + 0.5
      assert nearest.(at_one, center) == nearest.(xs, center)
    end

    # Fewer distinct x than columns keeps every one.
    few = [1.0, 5.0, 9.5]
    assert Crosshair.at_resolution(few, 1140, 1) == few
  end

  # rendering-hooks-brush-rule
  @tag verifies: ["spec/10-rendering.md#rendering-hooks-brush-rule"]
  test "rendering-hooks-brush-rule", do: rendering_hooks_brush_rule()

  defp rendering_hooks_brush_rule do
    source = js("brush.js")
    # Published while it moves, emitted once on release over 5 pixels, a click-sized
    # release emits nothing and publishes null, a double-click emits reset.
    assert source =~ "'.brush'"
    assert source =~ "emitDeclared(this, 'brush'"
    assert source =~ "emitDeclared(this, 'reset'"
    assert source =~ ~r/>\s*5\b|5\s*</
    assert source =~ "null"
    assert source =~ "toChartExtent"

    # The server's inverse: a pixel selection read back through the frame's scale.
    value = line()
    model = value.drawing.models["main"]
    [r0, r1] = model.scales["x"].range
    {:ok, %{"from" => lo, "to" => hi}} = Brush.window(%{x0: r1, x1: r0}, model)
    [d0, d1] = model.scales["x"].domain
    assert_in_delta lo, min(d0, d1), 1.0e-6
    assert_in_delta hi, max(d0, d1), 1.0e-6

    band = %{model | scales: %{"x" => Macaw.Draw.Scale.Band.new()}}
    assert Brush.window(%{x0: 0, x1: 5}, band) == {:error, :no_scale}
  end

  # rendering-hooks-brush-time
  @tag verifies: ["spec/10-rendering.md#rendering-hooks-brush-time"]
  test "a time-x Frame with a brush writes data-mw-x-kind=\"time\" with data-mw-x on the brush and crosshair wrappers and the frame's mapping, and a number x writes none; the brush keeps its band as a domain window and places it again after a patch, hiding it where it covers the plot; the tooltip and the item lookup read through the brush's overlay",
    do: rendering_hooks_brush_time()

  defp rendering_hooks_brush_time do
    fixture = Host.fixture("brush")
    value = Host.value(fixture)
    html = Host.render(value, fixture)
    model = value.drawing.models["main"]

    # The time mapping and its kind, together, wherever the mapping is written.
    assert [{"data-mw-x", _}, {"data-mw-x-kind", "time"}] = Macaw.Frame.Hit.x_mapping(model)
    assert Macaw.Frame.Hit.attrs(model)["data-mw-x-kind"] == "time"
    [brush] = Regex.run(~r/<div[^>]*phx-hook="FrameBrush"[^>]*>/, html)
    assert brush =~ ~r/data-mw-x="[^"]+"/ and brush =~ ~s(data-mw-x-kind="time")
    {:ok, crosshair} = Crosshair.attrs(value, 0)
    assert {"data-mw-x-kind", "time"} in crosshair

    # A number x: the mapping alone.
    number = line().drawing.models["main"]
    assert [{"data-mw-x", _}] = Macaw.Frame.Hit.x_mapping(number)
    refute Map.has_key?(Macaw.Frame.Hit.attrs(number), "data-mw-x-kind")

    # The band in domain units, placed again after a patch and hidden where it covers the
    # plot; the overlay read through by the tooltip and the item lookup.
    brush_js = js("brush.js")
    assert brush_js =~ "this.window = [lo, hi]"
    assert brush_js =~ ~r/updated\(\)[\s\S]*this\.place\(true\)/
    assert brush_js =~ "toChartExtent(m, this.window)"
    items = js("items.js")
    assert items =~ "export function underBrush"
    assert items =~ "elementsFromPoint"
    assert items =~ "const target = underBrush(e.target, e.clientX, e.clientY)"
    assert js("tooltip.js") =~ "this.show(underBrush(e.target, e.clientX, e.clientY)"
  end

  # rendering-hooks-canvas-tooltip
  @tag verifies: ["spec/10-rendering.md#rendering-hooks-canvas-tooltip"]
  test "a canvas line chart with a tooltip and no event has index pieces whose items carry their tooltip texts, each the text its SVG element's datum attributes read; a template fills its fields with named values; a layer that shows none carries null; the hook shows an index item's text where no datum element is under the pointer",
    do: rendering_hooks_canvas_tooltip()

  defp tooltip_value(tooltip, render) do
    layer =
      %{kind: "symbol", data: "s", channels: %{"x" => "x", "y" => "y"}, tooltip: tooltip}
      |> then(&if(render, do: Map.put(&1, :render, render), else: &1))

    A11y.value(A11y.line_design(%{layers: [layer]}), %{"s" => Enum.take(A11y.line_rows(), 5)})
  end

  defp tips(value) do
    for {_key, json} <- value.drawing.items,
        piece = JSON.decode!(json),
        tip <- Map.get(piece, "tips", []),
        do: tip
  end

  defp rendering_hooks_canvas_tooltip do
    canvas = tooltip_value(%{fields: ["x", "y"]}, :binary)
    assert [_ | _] = canvas.drawing.canvases
    tips = tips(canvas)
    assert length(tips) == 5

    # Each is what the SVG twin's element reads from its datum attributes.
    svg = Macaw.Frame.Render.svg(tooltip_value(%{fields: ["x", "y"]}, nil).drawing)

    expected =
      for [_, x, y] <- Regex.scan(~r/data-mw-datum-x="([^"]*)" data-mw-datum-y="([^"]*)"/, svg),
          do: "x: #{x}\ny: #{y}"

    assert tips == expected

    # A template fills its fields; a layer that shows none carries null.
    assert hd(tips(tooltip_value(%{fields: ["x"], template: "at {x}"}, :binary))) =~ ~r/^at /
    assert Enum.all?(tips(tooltip_value(%{fields: ["x"], show: false}, :binary)), &is_nil/1)

    # The hook reads the index's text where no element carries a datum.
    tooltip = js("tooltip.js")
    assert tooltip =~ "const item = !el && e ? itemAt(this.el, this, e) : null;"
    assert tooltip =~ "this.placeText(item.tip, pageX, pageY)"
    assert js("items.js") =~ "entry.tips.push("
  end

  # rendering-hooks-zoom-rule
  @tag verifies: ["spec/10-rendering.md#rendering-hooks-zoom-rule"]
  test "rendering-hooks-zoom-rule", do: rendering_hooks_zoom_rule()

  defp rendering_hooks_zoom_rule do
    source = js("zoom.js")
    assert source =~ "wheel"
    assert source =~ "data-mw-zoom"
    assert source =~ "emitDeclared(this, 'zoom'"
    assert source =~ "emitDeclared(this, 'reset'"
    assert source =~ "(dmax - dmin) / 2"

    # The server's helpers: a zoom about a point keeps that point, and inverts.
    t = Zoom.scale_transform(Zoom.identity_transform(), 2, {10, 20})
    assert Zoom.transform_point({10, 20}, t) == {10, 20}
    moved = Zoom.translate_transform(t, 5, -5)
    assert Zoom.inverse_transform_point(Zoom.transform_point({3, 4}, moved), moved) == {3.0, 4.0}
    assert {:error, _} = Zoom.inverse_transform_point({1, 1}, %{k: 0, x: 0, y: 0})
  end

  # rendering-hooks-legend-rule
  @tag verifies: ["spec/10-rendering.md#rendering-hooks-legend-rule"]
  test "rendering-hooks-legend-rule", do: rendering_hooks_legend_rule()

  defp rendering_hooks_legend_rule do
    source = js("legend.js")
    assert source =~ ".mw-legend-item[data-series]"
    assert source =~ ".mw-layer [data-series]"
    assert source =~ "'display', 'none'"
    assert source =~ "mw-legend-item-hidden"
    assert source =~ ~r/updated\(\)/
    assert File.read!(Path.join(@dir, "frame.css")) =~ ".mw-legend-item-hidden"
  end

  # rendering-hooks-legend-mount
  @tag verifies: ["spec/10-rendering.md#rendering-hooks-legend-mount"]
  test "the live render of a two-series line chart with a legend has exactly one FrameLegend element, enclosing every legend entry and every series' marks; the neutral and print renders have none; the same chart drawn on a canvas has none; a chart without a legend has none",
    do: rendering_hooks_legend_mount()

  defp rendering_hooks_legend_mount do
    # The catalog's line chart draws on a canvas when live (its budget), so its SVG twin is
    # the backend setting's.
    line = Host.fixture("charts.line")
    fixture = %{line | settings: Map.put(line.settings, "backend", "svg")}
    value = Host.value(fixture)
    html = Host.render(value, fixture)

    # One wrapper, and inside it every entry and every series' marks.
    assert [_one] = Regex.scan(~r/phx-hook="FrameLegend"/, html)
    [_before, inside] = String.split(html, ~s(phx-hook="FrameLegend"), parts: 2)
    entries = Regex.scan(~r/class="mw-legend-item"[^>]*data-series="([^"]+)"/, html)
    assert length(Enum.uniq(entries)) >= 2

    for [_, series] <- entries do
      assert inside =~ ~s(class="mw-legend-item" data-series="#{series}")

      assert Regex.match?(
               ~r/class="mw-layer[^"]*".*data-series="#{Regex.escape(series)}"/s,
               inside
             )
    end

    # Modes without hooks carry none.
    for mode <- [:neutral, :print],
        do: refute(Host.render(value, fixture, mode: mode) =~ "FrameLegend")

    # A canvas drawing's marks are pixels: no toggle.
    canvas = %{line | settings: Map.put(line.settings, "backend", "canvas")}
    canvas_html = Host.render(Host.value(canvas), canvas)
    assert canvas_html =~ ~s(class="mw-legend-item")
    refute canvas_html =~ "FrameLegend"

    # A chart without a legend entry has none.
    bar = Host.fixture("charts.bar")
    html = Host.render(Host.value(bar), bar)
    refute html =~ ~s(class="mw-legend-item")
    refute html =~ "FrameLegend"
  end

  # perf-hover-client
  @tag verifies: ["spec/12-performance.md#perf-hover-client"]
  test "perf-hover-client", do: perf_hover_client()

  # A move, a received hover and a drag before release push nothing: no pointer or bus
  # handler of the four hooks calls the event wire; only a release emits, once.
  defp perf_hover_client do
    for file <- ~w(tooltip.js crosshair.js brush.js zoom.js) do
      source = js(file)
      refute source =~ "pushEvent", file

      for handler <- ~w(onMouseMove onPointerMove onTouchMove onMove onReceived onHover) do
        case Regex.run(~r/#{handler}\(e?[^)]*\)\s*\{(.*?)\n  \}/s, source) do
          [_, body] -> refute body =~ ~r/emit(Declared|Item|Nothing)\(/, "#{file} #{handler}"
          nil -> :ok
        end
      end
    end

    # The brush emits from its release alone.
    brush = js("brush.js")
    assert length(Regex.scan(~r/emitDeclared\(this, 'brush'/, brush)) == 1

    # The server declares no hover event.
    {:ok, declarations} = Macaw.Component.declarations(Macaw.Frame, line().settings)
    refute "hover" in declarations.events
  end

  # perf-hooks-armed
  @tag :gate
  @tag verifies: ["spec/12-performance.md#perf-hooks-armed"]
  @tag timeout: 600_000
  test "perf-hooks-armed", do: perf_hooks_armed()

  defp perf_hooks_armed do
    value = A11y.value(A11y.line_design(), %{"s" => table(0, 50_000)})
    next = Delivery.new!(table(1, 50_000))
    {_answer, keyboard} = Macaw.Frame.request(value, {"arm", nil})
    {_answer, both} = Macaw.Frame.request(keyboard, {"arm", %{"hook" => "crosshair"}})
    assert [_ | _] = both.crosshair

    {unarmed, _} = Work.gate(fn -> Value.delivery(value, "s", next) end)
    {armed, moved} = Work.gate(fn -> Value.delivery(both, "s", next) end)
    assert [_ | _] = moved.crosshair

    # The crosshair at the plot's resolution: about one value a device pixel.
    {"data-mw-xs", xs} = List.keyfind(moved.crosshair, "data-mw-xs", 0)
    assert length(JSON.decode!(xs)) <= 3 * 1_000

    assert armed - unarmed < 1_000_000, "armed adds #{armed - unarmed} (#{unarmed} → #{armed})"
  end

  defp table(from, n) do
    Table.new!([
      {"x", :number, Enum.to_list(from..(from + n - 1))},
      {"y", :number, for(i <- from..(from + n - 1), do: rem(i * 37, 101) * 1.0)}
    ])
  end

  test "ratio and resolution read a reported ratio, and every hook file is a client file" do
    assert Hooks.ratio(2) == 2
    assert Enum.all?(Map.values(Hooks.hooks()), &(&1 in Hooks.files()))
    assert Host.fixture("line")
  end

  # -- motion, the canvas hooks, resize, the keyboard and the announcer (§7.8–§7.12) -------

  # rendering-hooks-motion-svg
  @tag verifies: ["spec/10-rendering.md#rendering-hooks-motion-svg"]
  test "rendering-hooks-motion-svg", do: rendering_hooks_motion_svg()

  defp rendering_hooks_motion_svg do
    source = js("motion_hook.js")
    # A row gone after a patch: recorded before it, played in an overlay after it.
    assert source =~ "beforeUpdate()" and source =~ "updated()"
    assert source =~ "[data-mw-exit]"
    assert source =~ "'explode'"
    assert source =~ "sixteen" and source =~ "Motion.pieces"
    assert source =~ "mw-enter-"
    assert source =~ "mw-frame-overlay mw-frame-motion"
    assert source =~ "reduced"
    assert listeners_removed?(source)

    # The server writes data-mw-exit on a node that leaves with an exit, and mounts the
    # hook where it does.
    design =
      A11y.line_design(%{styles: %{"s" => %{exit: %{name: :fade, duration: 300}}}})
      |> update_in([:layers, Access.at(0)], &Map.merge(&1, %{style: "s", render: :svg}))

    value = A11y.value(design, %{"s" => A11y.line_rows()})

    if value.drawing.svg =~ "data-mw-exit",
      do: assert(A11y.render(value, mode: :live) =~ ~s(phx-hook="FrameMotion"))
  end

  # rendering-hooks-canvas-replay
  @tag verifies: ["spec/10-rendering.md#rendering-hooks-canvas-replay"]
  test "rendering-hooks-canvas-replay", do: rendering_hooks_canvas_replay()

  defp rendering_hooks_canvas_replay do
    decoder = js("decoder.js")

    # Each canvas hook replays its stream: the commands by method name, a set_ by
    # property, the seven through decoder.js; the binary stream through executeBinary.
    canvas = js("canvas.js")
    assert canvas =~ "data-c"
    assert decoder =~ "set_"

    for name <- Macaw.Draw.Render.Canvas.replayed(),
        do: assert(decoder =~ Atom.to_string(name), "#{name}")

    assert js("binary.js") =~ "executeBinary"
    assert decoder =~ "export function executeBinary"

    # Sized to data-mw-width × data-mw-height before every draw, cleared with clearRect,
    # another plot's payload ignored, a stream without a span drawn once.
    assert decoder =~ "data-mw-width" and decoder =~ "data-mw-height"
    assert js("canvas.js") =~ "clearRect" and js("binary.js") =~ "clearRect"
    assert decoder =~ "data-mw-plot"
    assert js("motion.js") =~ "requestAnimationFrame"

    # The server writes what the hooks read.
    {value, _now} = Grid.before(4, 4, render: :binary)
    html = Grid.render(value)
    assert html =~ ~s(phx-hook="FrameBinary")
    assert html =~ ~s(data-mw-width="104") and html =~ ~s(data-mw-plot="main")
    assert html =~ ~s(data-mw-segments="c0/")
  end

  # rendering-hooks-canvas-stream
  @tag verifies: ["spec/10-rendering.md#rendering-hooks-canvas-stream"]
  test "rendering-hooks-canvas-stream", do: rendering_hooks_canvas_stream()

  # The JS is checked as text until the browser harness runs it (macaw#355).
  defp rendering_hooks_canvas_stream do
    decoder = js("decoder.js")
    # The drawing the runtime hands over, listened for in the capture phase (it lands on
    # the instance's element, an ancestor, and does not bubble), the canvas's own segments
    # taken by its prefix as the Uint8Arrays they came as.
    assert decoder =~ "export const STREAM_EVENT = 'macaw:stream'"
    assert decoder =~ "document.addEventListener(STREAM_EVENT, listener, true)"
    assert decoder =~ "target.contains(el)"
    assert decoder =~ "el.getAttribute('data-mw-segments')"
    assert decoder =~ "s.key.startsWith(prefix) && s.bytes instanceof Uint8Array"

    for {file, received} <- [
          {"binary.js", "received(detail) {"},
          {"incremental.js", "received(detail) {"}
        ] do
      source = js(file)
      assert source =~ "onStream(this.el, (detail) => this.received(detail))", file
      assert source =~ "this.unlisten()", file
      # The handed-over path executes its bytes with no base64 decode.
      [_, body] = String.split(source, received, parts: 2)
      [body | _] = String.split(body, "\n  },", parts: 2)
      assert body =~ "streamSegments(this.el, detail)", file
      refute body =~ "decodeBase64", file
      refute body =~ "atob", file
      # Markup's base64 is still read where a canvas holds its segments in markup.
      assert source =~ "segmentsOf(stream)", file
      assert length(String.split(source, "decodeBase64")) >= 3, file
    end

    # FrameBinary executes the runtime's concatenation when it holds every segment, and
    # FrameIncremental each record's bytes as they came.
    assert js("binary.js") =~ "detail.bytes"
    assert js("incremental.js") =~ "entry.bytes || decodeBase64(entry.c)"

    # The server writes the prefix on each binary canvas and no stream inside it.
    {value, _now} = Grid.before(4, 4, render: :binary)
    html = Grid.render(value)
    [before, canvas] = String.split(html, ~s(phx-hook="FrameBinary"), parts: 2)
    [canvas | _] = String.split(canvas, "</div>", parts: 2)
    [_, opening] = String.split(before, "mw-frame-canvas", parts: 2)
    assert opening =~ ~s(data-mw-segments="c0/")
    assert canvas =~ "</canvas>"
    refute canvas =~ "data-c="
    refute canvas =~ "data-mw-stream"
  end

  # rendering-hooks-incremental-clearing
  @tag verifies: ["spec/10-rendering.md#rendering-hooks-incremental-clearing"]
  test "rendering-hooks-incremental-clearing", do: rendering_hooks_incremental_clearing()

  defp rendering_hooks_incremental_clearing do
    source = js("incremental.js")
    assert source =~ "0x61"
    # Each region cleared inside its clip before its bytes are replayed; in place copies
    # nothing.
    assert source =~ "if (clearing) ctx.clearRect(rx, ry, rw, rh)"
    assert source =~ "0x00"
    # A version 5 stream sets lineDashOffset, which save and restore scope.
    assert js("decoder.js") =~ "ctx.lineDashOffset = "
  end

  # rendering-hooks-canvas-motion
  @tag verifies: ["spec/10-rendering.md#rendering-hooks-canvas-motion"]
  test "rendering-hooks-canvas-motion", do: rendering_hooks_canvas_motion()

  defp rendering_hooks_canvas_motion do
    source = js("motion.js")
    assert source =~ "OKLab"
    assert source =~ "iterations"
    assert source =~ "(prefers-reduced-motion: reduce)"
    assert source =~ "requestAnimationFrame"
    assert source =~ "export function register" or source =~ "register"

    # The spans the hook plays are the encoders': a moving node's span carries its
    # transition, a pulse's animation its iterations.
    node =
      Element.put_attr(
        Element.rect(0, 0, 2, 2, %{fill: "#f00", transition: [{:fill, 200, :linear}]}),
        "data-mw-id",
        "a"
      )

    {:ok, [{:motion, ["a", [0, 0, 2, 2], [["fill", 200, _samples]]]} | _]} =
      Macaw.Draw.Render.render(node, :canvas, format: :commands)
  end

  # rendering-hooks-decode-error
  @tag verifies: ["spec/10-rendering.md#rendering-hooks-decode-error"]
  test "rendering-hooks-decode-error", do: rendering_hooks_decode_error()

  defp rendering_hooks_decode_error do
    decoder = js("decoder.js")
    assert decoder =~ "data-mw-error" and decoder =~ "mw-frame-fault"

    for file <- ~w(canvas.js binary.js incremental.js) do
      source = js(file)
      assert source =~ "reportFault(", file
      assert source =~ "clearFault(", file
      assert source =~ "throw error", file
    end

    assert File.read!(Path.join(@dir, "frame.css")) =~ ".mw-frame-fault"
    # The reference decoder refuses the same stream with its byte and offset.
    assert Macaw.Draw.Render.Binary.Decoder.decode(<<0x99>>) == {:error, {:opcode, 0x99, 0}}
  end

  # rendering-hooks-resize-rule
  @tag verifies: ["spec/10-rendering.md#rendering-hooks-resize-rule"]
  test "rendering-hooks-resize-rule", do: rendering_hooks_resize_rule()

  defp rendering_hooks_resize_rule do
    source = js("resize.js")
    assert source =~ "ResizeObserver"
    assert source =~ "150"
    assert source =~ "reportSize(this.el"
    assert source =~ "data-mw-aspect"
    assert source =~ "disconnect()"
    assert source =~ "clearTimeout"
    assert listeners_removed?(source)

    # The root mounts it with the aspect the height is derived from.
    html = A11y.render(line(), mode: :live)
    assert html =~ ~s(phx-hook="FrameResize")
    assert html =~ ~s(data-mw-aspect="400:240")
  end

  # rendering-hooks-ratio
  @tag verifies: ["spec/10-rendering.md#rendering-hooks-ratio"]
  @tag :capture_log
  test "rendering-hooks-ratio", do: rendering_hooks_ratio()

  defp rendering_hooks_ratio do
    unheard = "ratio_never_an_atom_#{System.unique_integer([:positive])}"
    assert Enum.map([2, 9, 0.5, "2", nil, unheard], &Hooks.ratio/1) == [2, 4, 1, 1, 1, 1]
    assert Hooks.resolution(%{}) == 1
    assert Hooks.resolution(%{ratio: 2}) == 2
    assert Hooks.resolution(%{"ratio" => 9}) == 4

    assert {:raised, %ArgumentError{}} =
             Macaw.Frame.Test.Total.answer(&String.to_existing_atom/1, [unheard])

    source = js("resize.js")
    assert source =~ "(resolution: "
    assert source =~ "pixelRatio()"
  end

  # rendering-hooks-announce
  @tag verifies: ["spec/10-rendering.md#rendering-hooks-announce"]
  test "rendering-hooks-announce", do: rendering_hooks_announce()

  defp rendering_hooks_announce do
    html = A11y.render(line(), mode: :live)
    refute html =~ "aria-live"
    assert html =~ "data-mw-announces"
    keyboard = js("keyboard.js")
    assert keyboard =~ "announce(this.el, { name: 'point'"
    # Two Frames find one pair of regions: the client module's findAnnouncer.
    client = File.read!("deps/macaw_component/priv/static/macaw_component/client.js")
    assert client =~ "export function findAnnouncer()"
    assert client =~ "mw-announcer-polite"
  end

  # a11y-hook-rule
  @tag verifies: ["spec/11-accessibility.md#a11y-hook-rule"]
  @tag :capture_log
  test "a11y-hook-rule", do: a11y_hook_rule()

  defp a11y_hook_rule do
    source = js("keyboard.js")
    # Joined moves while a request is in flight; only the newest answer applied.
    assert source =~ "this.pending.moves = this.pending.moves.concat(moves)"
    assert source =~ "requestDeclared(this, 'key', { from, moves, seq: this.seq })"
    assert source =~ ~r/answer\.seq < this\.seq|seq < /
    # Enter on a keyed point emits the layer's event as a click does: the item's
    # identity and declared fields, no ordinal.
    assert source =~ "emitItem(this, item, 'click')"

    # request/1 refuses an unknown move string and makes no atom.
    unheard = "sideways_#{System.unique_integer([:positive])}"

    assert Macaw.Frame.Keyboard.request(%{"from" => nil, "moves" => [unheard], "seq" => 1}) ==
             :error

    assert {:raised, %ArgumentError{}} =
             Macaw.Frame.Test.Total.answer(&String.to_existing_atom/1, [unheard])

    assert {:ok, %{moves: [:next], seq: 1}} =
             Macaw.Frame.Keyboard.request(%{"from" => nil, "moves" => ["next"], "seq" => 1})
  end
end
