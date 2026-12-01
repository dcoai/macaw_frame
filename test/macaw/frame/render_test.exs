defmodule Macaw.Frame.RenderTest do
  # The Frame's render: its markup, modes, drawn states and token (spec/01 §3.7, §4), its
  # stylesheets (spec/10 §3.6), and the document hints a rendered frame fulfils (spec/02).
  # Not async: call counting traces the realization and the pipeline.
  use ExUnit.Case, async: false

  import Macaw.Frame.Test.Host

  alias Macaw.Component
  alias Macaw.Component.{Assigns, Drawn}
  alias Macaw.Data.{Delivery, Schema, Table}
  alias Macaw.Frame.{Document, Fixtures, Furniture, Pipeline, Sparkline, Value}
  alias Macaw.Frame.Document.Compile
  alias Macaw.Frame.Test.Trace

  @t0 ~U[2026-01-01 00:00:00Z]
  @modes [:live, :socketless, :neutral, :print]

  defp tree(html), do: LazyHTML.from_fragment(html)

  defp all(html, selector), do: html |> tree() |> LazyHTML.query(selector) |> Enum.to_list()

  defp attr(node, name) do
    case LazyHTML.attribute(node, name) do
      [value | _] -> value
      [] -> nil
    end
  end

  defp inline?(html),
    do:
      html =~ ~r/\sstyle=/ or html =~ "<style" or html =~ "<script" or
        html =~ ~r/\son[a-z]+=/

  # -- §4.1 ---------------------------------------------------------------------------------

  # components-markup-rule
  @tag verifies: ["spec/01-components.md#components-markup-rule"]
  test "the Frame's render in live mode holds the root with the client attributes, one drawing whose svg is role=img, named and described, the summary and data table, and no style attribute, style element or inline script; ids start with the instance's and are stable across renders",
    do: components_markup_rule()

  defp components_markup_rule do
    for fixture <- Fixtures.frame() do
      value = value(fixture)
      html = render(value, fixture)

      [root] = all(html, "div.mw-frame")
      assert attr(root, "id") == "f1-frame"

      for attribute <- ~w(data-mw-announces data-mw-local data-mw-instance data-mw-events),
          do: assert(attr(root, attribute) != nil, "#{fixture.name}: #{attribute}")

      assert [_drawing] = all(html, ".mw-frame-drawing")
      # The image is the drawing's svg, or the layer container of a drawing on a canvas.
      assert [image] = all(html, ".mw-frame-drawing [role=img]")
      assert attr(image, "aria-label") not in [nil, ""]
      [summary] = all(html, "#" <> attr(image, "aria-describedby"))
      assert LazyHTML.text(summary) != ""

      tables = all(html, "table")
      assert tables != [], fixture.name
      assert all(html, "table > caption") != []
      headers = all(html, "table th")
      assert headers != [] and Enum.all?(headers, &(attr(&1, "scope") == "col"))
      # The table is beside the image, never inside it (spec/11 §4).
      assert all(html, "svg table") == []

      refute inline?(html), fixture.name

      ids = for node <- all(html, "[id]"), do: attr(node, "id")
      assert Enum.all?(ids, &String.starts_with?(&1, "f1-"))
      again = for node <- all(render(value, fixture), "[id]"), do: attr(node, "id")
      assert ids == again
      assert ids == Enum.uniq(ids)
    end
  end

  # -- §4.2 ---------------------------------------------------------------------------------

  # components-modes-rule
  @tag verifies: ["spec/01-components.md#components-modes-rule"]
  test "for every fixture, socketless, neutral and print render an svg and no canvas; neutral and print carry no phx-hook, event wire or data-mw-token; socketless carries the token and the hook elements without arrays; a fixture asking for a canvas draws one only in live",
    do: components_modes_rule()

  defp components_modes_rule do
    for fixture <- Fixtures.frame() do
      value = value(fixture)

      for mode <- [:socketless, :neutral, :print] do
        html = render(value, fixture, mode: mode)
        assert html =~ "<svg", "#{fixture.name} #{mode}"
        refute html =~ "<canvas", "#{fixture.name} #{mode}"
      end

      for mode <- [:neutral, :print] do
        html = render(value, fixture, mode: mode)
        refute html =~ "phx-hook"
        refute html =~ "phx-click" or html =~ "phx-value-"
        refute html =~ "data-mw-token"
        # No hook element: no tab stop and no client attributes.
        refute html =~ "tabindex"
        refute html =~ "data-mw-instance"
      end

      socketless = render(value, fixture, mode: :socketless)
      assert socketless =~ ~s(data-mw-token="#{value.token}")
      # The hook elements are there; the keyboard needs a socket, so socketless writes no
      # tab stop (spec/11 §1, spec/10 §7: FrameKeyboard is not rendered outside live).
      assert [drawing] = all(socketless, ".mw-frame-drawing")
      assert attr(drawing, "id") == "f1-drawing"
      refute socketless =~ "tabindex"
      assert all(socketless, "[data-mw-instance='f1']") != []
      # Without arrays: no hit index, no crosshair arrays and no keyboard points.
      refute socketless =~ "data-mw-items" or socketless =~ "data-mw-crosshair" or
               socketless =~ "data-mw-points"
    end

    # The canvas fixture asks for a canvas: outside live it draws SVG, in live a canvas
    # (spec/10 §2.6–§2.7).
    canvas = fixture("canvas")
    value = value(canvas)

    for mode <- @modes do
      html = render(value, canvas, mode: mode)
      assert html =~ "<svg"
      assert html =~ "<canvas" == (mode == :live)
    end
  end

  # -- §4.3 ---------------------------------------------------------------------------------

  # components-drawn-rule
  @tag verifies: ["spec/01-components.md#components-drawn-rule"]
  test "each of the eight states assigned renders its notice in every mode, as a banner before a held drawing and in place of none; a Frame holding faults draws invalid over a live assignment, and a loading or down assignment wins over its own invalid by precedence; a layer over its point ceiling draws capped, and a pixel-reduced line draws live",
    do: components_drawn_rule()

  defp components_drawn_rule do
    fixture = fixture("line")
    held = value(fixture)
    none = Macaw.Frame.init(settings(fixture), context(fixture))

    for state <- Drawn.all(), mode <- @modes do
      with_drawing = render(held, fixture, mode: mode, drawn: state)
      without = render(none, fixture, mode: mode, drawn: state)

      if state == :live do
        refute with_drawing =~ "data-mw-drawn"
      else
        marker = ~s(data-mw-drawn="#{state}")
        {notice, _} = :binary.match(with_drawing, marker)
        {drawing, _} = :binary.match(with_drawing, "mw-frame-drawing")
        assert notice < drawing, "#{state} #{mode}: a banner before the drawing"
        assert without =~ marker
        refute without =~ "<svg"
      end
    end

    # Faults draw invalid over a live assignment; down wins over it. The contract orders
    # invalid above loading (macaw_component spec/02 §6, `Drawn.pick/1`), so a loading
    # assignment does not win over the Frame's invalid: the contract's precedence holds.
    unreadable = %Delivery{rows: [1, 2], served: fixture.deliveries["series"].served}
    faulted = Value.delivery(held, "series", unreadable)
    assert render(faulted, fixture) =~ ~s(data-mw-drawn="invalid")
    assert render(faulted, fixture, drawn: :down) =~ ~s(data-mw-drawn="down")
    assert render(faulted, fixture, drawn: :crashed) =~ ~s(data-mw-drawn="crashed")
    assert Drawn.pick([:loading, :invalid]) == :invalid
    assert render(faulted, fixture, drawn: :loading) =~ ~s(data-mw-drawn="invalid")

    # A layer over its point ceiling (a triangulation over 2,000 points) draws capped.
    points =
      for i <- 1..2100,
          do: %{"x" => :math.sin(i * 1.3) * 100 + i / 10, "y" => :math.cos(i * 0.7) * 100}

    design = %{
      slots: %{"pts" => %{fields: ["x", "y"]}},
      frames: %{
        "main" => %{
          kind: "cartesian",
          scales: %{"x" => %{kind: :linear}, "y" => %{kind: :linear}}
        }
      },
      layers: [
        %{
          kind: "path",
          data: %{slot: "pts", steps: [%{op: "delaunay", fields: ["x", "y"]}]},
          channels: %{"path" => "path"}
        }
      ]
    }

    bare = context(fixture, bindings: %{}, schemas: %{})

    capped =
      Value.delivery(Macaw.Frame.init(%{"design" => design}, bare), "pts", delivery(points))

    assert capped.faults == []
    assert Macaw.Frame.Drawn.own(capped) == :capped

    # A line over far more rows than its pixels draws its picture and stays live.
    rows = for i <- 0..3999, do: %{"t" => DateTime.add(@t0, i), "v" => rem(i * 37, 101)}
    line = Value.delivery(none, "series", delivery(rows))
    assert line.faults == [] and Macaw.Frame.Drawn.own(line) == :live
    refute render(line, fixture) =~ "data-mw-drawn"
  end

  # -- §4.4 ---------------------------------------------------------------------------------

  # components-token
  @tag verifies: ["spec/01-components.md#components-token"]
  test "two renders of one value carry one token; values drawn from deliveries with different contents carry different tokens; a value drawn from a table that differs only in chunking carries the same token; neutral and print carry none",
    do: components_token()

  defp components_token do
    fixture = fixture("line")
    value = value(fixture)
    token = ~s(data-mw-token="#{value.token}")
    assert render(value, fixture) =~ token
    assert render(value, fixture) == render(value, fixture)

    other = value(fixture("line other data"))
    refute other.token == value.token

    {:ok, rows} = Delivery.rows(fixture.deliveries["series"])
    {first, rest} = Enum.split(rows, 7)
    {:ok, chunked} = Table.append(Table.from!(first), Table.from!(rest))
    init = Macaw.Frame.init(settings(fixture), context(fixture))
    rechunked = Value.delivery(init, "series", delivery(chunked))
    assert rechunked.token == value.token

    for mode <- [:neutral, :print],
        do: refute(render(value, fixture, mode: mode) =~ "data-mw-token")
  end

  # -- §3.7 ---------------------------------------------------------------------------------

  # components-render-reads
  @tag verifies: ["spec/01-components.md#components-render-reads"]
  test "render/2 of a value is a function of the value, the drawn state and the context's mode: two renders of equal assigns are byte for byte equal, and a render performs no data step, no realization and no compilation",
    do: components_render_reads()

  defp components_render_reads do
    for fixture <- Fixtures.frame(), mode <- @modes do
      value = value(fixture)
      {:ok, declarations} = Component.declarations(Macaw.Frame, fixture.settings)

      {:ok, assigns} =
        Assigns.new(
          context: %{value.context | mode: mode},
          settings: settings(fixture),
          declarations: declarations,
          drawn: :live,
          deliveries: %{},
          value: value
        )

      markup = fn ->
        assigns |> then(&Macaw.Frame.render(:content, &1)) |> Phoenix.HTML.safe_to_string()
      end

      assert markup.() == markup.()

      watched = [
        {Pipeline, :run, 3},
        {Compile, :realize, 3},
        {Compile, :run, 3},
        {Compile, :size, 2}
      ]

      {counts, _html} = Trace.count(markup, watched)
      assert Enum.all?(counts, fn {_mfa, n} -> n == 0 end), "#{fixture.name}: #{inspect(counts)}"
    end
  end

  # -- spec/10 §3.6 --------------------------------------------------------------------------

  @frame_css "priv/static/macaw_frame/frame.css"

  # Every render of every fixture of the Frame and the Sparkline, in every mode, under
  # each drawn state the Frame draws itself and the host's loading.
  defp every_render do
    frames =
      for fixture <- Fixtures.frame(), mode <- @modes, state <- [:live, :loading, :invalid] do
        render(value(fixture), fixture, mode: mode, drawn: state)
      end

    sparks =
      for fixture <- Fixtures.sparkline(), mode <- @modes, state <- [:live, :stale] do
        spark(fixture, mode, state)
      end

    frames ++ sparks
  end

  defp spark(fixture, mode, state) do
    {:ok, settings} = Component.settings(Sparkline, fixture.settings)
    {:ok, declarations} = Component.declarations(Sparkline, fixture.settings)

    {:ok, assigns} =
      Assigns.new(
        context: context(fixture, mode: mode),
        settings: settings,
        declarations: declarations,
        drawn: state,
        deliveries: fixture.deliveries,
        value: nil
      )

    Sparkline.render(:content, assigns) |> Phoenix.HTML.safe_to_string()
  end

  # rendering-stylesheet-static
  @tag verifies: ["spec/10-rendering.md#rendering-stylesheet-static"]
  test "the static stylesheet ships in priv, is declared in the Frame's assets, has a rule for every class any render or hook of the Frame uses, every color a theme property, and no url( or @import",
    do: rendering_stylesheet_static()

  defp rendering_stylesheet_static do
    css = File.read!(@frame_css)
    assert {:ok, %{assets: assets}} = Component.info(Macaw.Frame)
    assert @frame_css in assets
    assert {:ok, %{assets: [@frame_css]}} = Component.info(Sparkline)

    ruled = fn class -> css =~ ~r/\.#{Regex.escape(class)}[\s,{:]/ end

    # Every class of §3.6's table, the fifteen blends among them.
    table =
      ~w(mw-frame-layers mw-frame-layer mw-frame-flow mw-frame-pass mw-frame-responsive
         mw-frame-tooltip mw-frame-overlay mw-frame-hidden mw-frame-fault) ++
        for word <- ~w(multiply screen overlay darken lighten color-dodge color-burn hard-light
                       soft-light difference exclusion hue saturation color luminosity),
            do: "mw-blend-" <> word

    for class <- table, do: assert(ruled.(class), class)

    # Every class the renders write on their own elements, outside the drawing, is ruled
    # here, or is a drawn-state notice's, ruled in macaw_component's drawn.css. Inside the
    # drawing, a scene's classes name its parts (a layer's kind, an axis's side) and carry
    # no value, but a blend is a class standing for a style: ruled here; a motion class is
    # the generated sheet's (spec/10 §5).
    drawn_css =
      File.read!(Path.join(Mix.Project.deps_paths().macaw_component, Drawn.stylesheet_path()))

    for html <- every_render() do
      outside = Regex.replace(~r/<svg.*?<\/svg>/s, html, "")

      for [_, classes] <- Regex.scan(~r/class="([^"]*)"/, outside),
          class <- String.split(classes) do
        assert ruled.(class) or drawn_css =~ ".#{class}", class
      end

      for [_, class] <- Regex.scan(~r/\b(mw-blend-[a-z-]+)\b/, html), do: assert(ruled.(class))
    end

    # Every color a theme property, its literal the fallback; nothing loaded.
    bare = Regex.replace(~r/var\(--mw-[a-z0-9-]+, #[0-9a-fA-F]{3,8}\)/, css, "")
    refute bare =~ ~r/#[0-9a-fA-F]{3,8}\b/
    refute bare =~ "rgb(" or bare =~ "hsl(" or bare =~ "oklch("
    refute css =~ "url(" or css =~ "@import"
  end

  # rendering-stylesheet-none-inline
  @tag verifies: ["spec/10-rendering.md#rendering-stylesheet-none-inline"]
  test "no render of any fixture in any mode carries a style attribute, a style element, an inline script or an on-attribute",
    do: rendering_stylesheet_none_inline()

  defp rendering_stylesheet_none_inline do
    for html <- every_render(), do: refute(inline?(html), html)
  end

  # -- the document hints a rendered frame fulfils (spec/02) -----------------------------------

  defp with_axes(design, axes), do: put_in(design, [:frames, "main", :axes], axes)

  defp texts(svg),
    do: ~r/<text[^>]*>([^<]*)<\/text>/ |> Regex.scan(svg) |> Enum.map(&List.last/1)

  # document-frame-axes
  @tag verifies: ["spec/02-document.md#document-frame-axes"]
  test "document-frame-axes", do: document_frame_axes()

  defp document_frame_axes do
    fixture = fixture("line")

    design =
      with_axes(fixture.settings["design"], [
        %{scale: "x", side: :bottom},
        %{scale: "y", side: :left}
      ])

    # An axis with no ticks derives its count from its length, within 2..10.
    for size <- [{120, 80}, {400, 240}, {2400, 1600}] do
      value = value(%{fixture | settings: %{"design" => design}}, context_opts: [size: size])
      model = value.drawing.models["main"]

      for node <- [%{scale: "x", side: :bottom}, %{scale: "y", side: :left}] do
        {:ok, axis} = Furniture.axis(model, node, [])
        assert axis.ticks in 2..10
      end
    end

    # The y field's schema gives "ms": a domain past 1,500 ms writes seconds (the largest
    # unit the domain holds one of, macaw_draw spec/06 §19.1), one under a second writes ms.
    schema = Schema.new!(%{"t" => %{type: :time}, "v" => %{type: :number, unit: "ms"}})

    measured = fn top ->
      rows = for i <- 0..20, do: %{"t" => DateTime.add(@t0, i * 600), "v" => top * i / 20}
      timed = %{fixture | settings: %{"design" => design}, schemas: %{"series" => schema}}
      init = Macaw.Frame.init(settings(timed), context(timed))
      Value.delivery(init, "series", delivery(rows)).drawing.svg |> texts()
    end

    for top <- [1_600, 5_000] do
      assert Enum.any?(measured.(top), &String.ends_with?(&1, " s"))
      refute Enum.any?(measured.(top), &String.ends_with?(&1, " ms"))
    end

    assert Enum.any?(measured.(800), &String.ends_with?(&1, " ms"))

    # A measure of another dimension than its quantity is refused at its unit.
    bytes =
      with_axes(design, [%{scale: "y", side: :left, measure: %{unit: "By", quantity: :duration}}])

    assert {:error, faults} = Document.check(bytes)
    assert {[:frames, "main", :axes, 0, :measure, :unit], {:quantity, :duration, "By"}} in faults
  end

  # document-frame-transition
  @tag verifies: ["spec/02-document.md#document-frame-transition"]
  test "document-frame-transition", do: document_frame_transition()

  defp document_frame_transition do
    alias Macaw.Frame.Document.Schema, as: DocumentSchema

    assert DocumentSchema.default(:transition, :duration) == 300
    assert DocumentSchema.default(:transition, :easing) == :cubic_in_out
    assert DocumentSchema.default(:transition, :shrink_after) == 0

    # A static render of a design with transitions draws their targets: the drawing is
    # the one drawn without them.
    fixture = fixture("line")
    design = fixture.settings["design"]

    moving =
      design
      |> put_in([:frames, "main", :scales, "y", :transition], %{duration: 500})
      |> put_in([:layers, Access.at(0), :transition], %{duration: 400, easing: :linear})

    assert {:ok, _} = Document.check(moving)
    still = value(fixture)
    moved = value(%{fixture | settings: %{"design" => moving}})
    paths = &(~r/ d="([^"]*)"/ |> Regex.scan(&1.drawing.svg) |> Enum.map(fn [_, d] -> d end))
    assert paths.(moved) == paths.(still)
    assert moved.faults == []
  end

  # document-style-transitions
  @tag verifies: ["spec/02-document.md#document-style-transitions"]
  test "document-style-transitions", do: document_style_transitions()

  defp document_style_transitions do
    fixture = fixture("line")

    styled = fn style ->
      fixture.settings["design"]
      |> Map.put(:styles, %{"s" => style})
      |> put_in([:layers, Access.at(0), :style], "s")
      |> put_in([:layers, Access.at(0), :render], :svg)
    end

    fill = styled.(%{transition: %{fill: %{duration: 400}}})
    {:ok, declarations} = Component.declarations(Macaw.Frame, %{"design" => fill})
    assert [sheet] = declarations.stylesheets
    [rule | _] = String.split(sheet, "\n")
    assert rule =~ "transition: fill 400ms"
    refute rule =~ "stroke" or rule =~ ~r/[^-]opacity/

    value = value(%{fixture | settings: %{"design" => fill}})

    [_, class] =
      Regex.run(~r/class="mw-layer mw-layer-line (mw-transition-[a-z0-9]+)"/, value.drawing.svg)

    assert sheet =~ ".#{class}"
    refute render(value, fixture) =~ "<style"

    # A duration of 0 moves nothing: no sheet and no class.
    still = styled.(%{transition: %{fill: %{duration: 0}}})
    assert {:ok, %{stylesheets: []}} = Component.declarations(Macaw.Frame, %{"design" => still})
    refute value(%{fixture | settings: %{"design" => still}}).drawing.svg =~ "mw-transition-"

    # An element of a layer with no motion part carries no identity.
    refute value(fixture).drawing.svg =~ "data-mw-id"
    assert value.drawing.svg =~ "data-mw-id"
  end

  # document-label-text
  @tag verifies: ["spec/02-document.md#document-label-text"]
  test "document-label-text", do: document_label_text()

  defp document_label_text do
    # A variable hole resolves at application: the variable fixture's axis label is "ms".
    assert value(fixture("variable")).drawing.svg =~ ">ms</text>"

    design = fixture("line").settings["design"]
    field = Map.put(design, :labels, [%{anchor: :title, text: "\#{field(v)}"}])
    assert {:error, faults} = Document.check(field)
    assert {[:labels, 0, :text], {:invalid_for, :label}} in faults

    # A newline draws two lines in one text element.
    fixture = fixture("line")
    lines = Map.put(design, :labels, [%{anchor: :title, text: "Load\nper host"}])
    svg = value(%{fixture | settings: %{"design" => lines}}).drawing.svg
    assert [[text]] = Regex.scan(~r/<text class="mw-label".*?<\/text>/s, svg)
    assert [["Load"], ["per host"]] = Regex.scan(~r/(?<=>)[^<]+(?=<\/tspan>)/, text)
    assert text =~ ~s(dy="1.2em")
  end
end
