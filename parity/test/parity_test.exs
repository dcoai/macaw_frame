defmodule Macaw.Frame.ParityTest do
  # The parity gate (macaw_frame spec/12 §7): the same designs on the same data cost no
  # more through macaw_frame than through visualize. Each pair draws the same picture
  # before anything is counted; then, per pair and target, compile, still render, tick,
  # the grid's move, its wire bytes and the live frame are counted the same way on both
  # sides (`Macaw.Frame.Test.Work.gate/2`, macaw_data's Elixir path), and the Frame's
  # count is at most visualize's plus 0.5 % beside its named allowances (spec/12 §7,
  # macaw_frame#64): the Macaw-model work visualize's step does not do, each counted here
  # the same way. visualize's side is SVG; the Frame's draws each layer on the target it
  # chooses at compile (spec/10 §2.7), so a live line over its budget ticks on the binary
  # canvas against visualize's SVG. The grid's wire bytes are compared on SVG, the cells'
  # layer drawn with `render: :svg`: visualize's component diffs SVG markup, and a canvas
  # move's bytes are held by spec/10 §6's diff bound (rendering-segments-diff).
  use ExUnit.Case, async: true

  alias Macaw.Component
  alias Macaw.Data.{Delivery, Table}
  alias Macaw.Frame.Parity.{GridPair, Scenes}
  alias Macaw.Frame.Test.{FrameLoop, Grid, PNG, Work}
  alias Macaw.Frame.{Summary, Value}
  alias Phoenix.LiveView.{Diff, Socket}

  @moduletag timeout: 1_800_000

  # The residue of two counts of one function (spec/12 §1.2).
  @residue 1.005

  # A pixel matches within 8 a channel, a picture within 0.1 % of its pixels (spec/14 §3).
  @tolerance 8
  @share 0.001

  defp count(fun), do: fun |> Work.gate(native: :elixir) |> elem(0)

  # The Frame's count, less its named allowances, at most visualize's plus the residue.
  defp within!(frame, visualize, allowances, what) do
    allowed = allowances |> Keyword.values() |> Enum.sum()
    own = frame - allowed

    assert own <= visualize * @residue,
           "#{what}: macaw_frame #{frame} reductions, #{allowed} of them allowed " <>
             "#{inspect(allowances)}, visualize #{visualize} " <>
             "(#{Float.round(100 * (own / visualize - 1), 2)} % over)"
  end

  # -- the allowances (spec/12 §7) -------------------------------------------------------------
  #
  # Each is the Macaw model's own work, which visualize's step does not do, counted as the
  # step is. Nothing of the Frame's own drawing is ever allowed: that is fixed, or fails.

  # A drawing's accessible path (spec/11 §2.1, §4): the data table a render writes beside
  # the root, and the summary a realization derives, which visualize's tick and render
  # carry neither of.
  defp accessible(%Value{drawing: drawing} = value) do
    unsummarized = %{value | drawing: Map.drop(drawing, [:summary, :entries])}
    title = Macaw.Frame.Render.title(%{}, value)

    [
      table: count(fn -> Summary.table(value, context: value.context, caption: title) end),
      summary: count(fn -> Summary.new(unsummarized) end)
    ]
  end

  # A scene of several slots (spec/01 §3.3): the contract hands a Frame one slot a
  # delivery, each drawing, where visualize ticks every source at once; every delivery
  # before the last is the contract's.
  defp earlier(value, deliveries) do
    case Enum.sort(deliveries) do
      [_one] ->
        []

      sorted ->
        before = Enum.drop(sorted, -1)
        [deliveries: count(fn -> Enum.reduce(before, value, &deliver/2) end)]
    end
  end

  defp deliver({slot, delivery}, value), do: Value.delivery(value, slot, delivery)

  # -- the scenes -----------------------------------------------------------------------------

  defp raster(svg) do
    opts = [background: "#ffffff"] ++ resvg()
    {:ok, png, _warnings} = Macaw.Draw.Render.Raster.to_png(svg, opts)
    PNG.decode(png)
  end

  defp resvg do
    case System.get_env("MACAW_FRAME_RESVG") do
      nil -> []
      path -> [resvg: path]
    end
  end

  defp same_picture!(a, b, what) do
    {w, h, pa} = raster(a)
    {^w, ^h, pb} = raster(b)
    differing = PNG.differing(pa, pb, @tolerance)

    assert differing <= @share * w * h,
           "#{what}: #{differing} of #{w * h} pixels differ beyond #{@tolerance}"
  end

  # perf-parity-scenes
  @tag :resvg
  @tag verifies: ["spec/12-performance.md#perf-parity-scenes"]
  test "every catalog fixture has a visualize pair in parity/, and each pair draws the same picture within the raster tolerance before any count",
    do: perf_parity_scenes()

  defp perf_parity_scenes do
    assert Scenes.names() == Enum.map(Macaw.Frame.Fixtures.frame(), & &1.name)

    for pair <- Scenes.pairs(),
        do: same_picture!(Scenes.frame_svg(pair), Scenes.visualize_svg(pair), pair.name)

    # The grid's board, before the move, on both sides.
    {value, _now} = Grid.before(50, 50, mode: :socketless)
    {before, _now} = GridPair.applied(50, 50)

    same_picture!(
      Scenes.standalone(value.drawing.svg, {1208, 1208}),
      Scenes.standalone(Visualize.Chart.render(before, resolve: :literal), {1208, 1208}),
      "grid 50 x 50"
    )
  end

  # -- the costs -------------------------------------------------------------------------------

  # perf-parity-cost
  @tag verifies: ["spec/12-performance.md#perf-parity-cost"]
  test "for each pair and target, compile, still render, tick and grid move count at most visualize's plus 0.5 % beside the named allowances, and wire bytes no more than visualize's",
    do: perf_parity_cost()

  # Every pair has its counts, each step its own test below (spec/12 §1.2).
  defp perf_parity_cost do
    assert length(Scenes.pairs()) == length(Macaw.Frame.Fixtures.frame())
  end

  # Each slot's rows with every number moved by one and every time by a minute.
  defp shifted(rows) do
    for row <- rows do
      Map.new(row, fn
        {k, %DateTime{} = t} -> {k, DateTime.add(t, 60)}
        {k, n} when is_number(n) -> {k, n + 1}
        other -> other
      end)
    end
  end

  for name <- Scenes.names() do
    @name name

    # perf-parity-cost
    @tag verifies: ["spec/12-performance.md#perf-parity-cost"]
    test "for each pair and target, compile, still render, tick and grid move count at most visualize's plus 0.5 % beside the named allowances, and wire bytes no more than visualize's: #{name} compile on svg" do
      pair = Scenes.pair(@name)
      {:ok, settings} = Component.settings(Macaw.Frame, pair.fixture.settings)
      context = Scenes.context(pair)
      sources = Scenes.sources(pair)
      schemas = Scenes.schemas(pair)

      frame = count(fn -> Macaw.Frame.init(settings, context) end)

      visualize =
        count(fn ->
          Visualize.Chart.compile(pair.design,
            sources: sources,
            schemas: schemas,
            size: Scenes.size()
          )
        end)

      within!(frame, visualize, [], "#{@name}: compile")
    end

    # perf-parity-cost
    @tag verifies: ["spec/12-performance.md#perf-parity-cost"]
    test "for each pair and target, compile, still render, tick and grid move count at most visualize's plus 0.5 % beside the named allowances, and wire bytes no more than visualize's: #{name} still render on svg" do
      pair = Scenes.pair(@name)
      {:ok, declarations} = Component.declarations(Macaw.Frame, pair.fixture.settings)
      sources = Scenes.sources(pair)
      schemas = Scenes.schemas(pair)

      frame = count(fn -> pair |> Scenes.frame() |> Grid.render(declarations) end)
      init = Macaw.Frame.init(pair.fixture.settings, Scenes.context(pair))
      allowances = accessible(Scenes.frame(pair)) ++ earlier(init, pair.fixture.deliveries)

      visualize =
        count(fn ->
          {:ok, applied} =
            Visualize.Chart.apply(pair.design,
              sources: sources,
              schemas: schemas,
              size: Scenes.size()
            )

          Visualize.Chart.render(applied)
        end)

      within!(frame, visualize, allowances, "#{@name}: still render")
    end

    # perf-parity-cost
    @tag verifies: ["spec/12-performance.md#perf-parity-cost"]
    test "for each pair and target, compile, still render, tick and grid move count at most visualize's plus 0.5 % beside the named allowances, and wire bytes no more than visualize's: #{name} tick on svg" do
      pair = Scenes.pair(@name)
      {:ok, declarations} = Component.declarations(Macaw.Frame, pair.fixture.settings)
      value = Scenes.frame(pair, :live)

      deliveries =
        Map.new(pair.fixture.deliveries, fn {slot, d} ->
          {:ok, rows} = Delivery.rows(d)
          {slot, Delivery.new!(shifted(rows))}
        end)

      ticked = fn -> deliveries |> Enum.sort() |> Enum.reduce(value, &deliver/2) end
      frame = count(fn -> ticked.() |> Grid.render(declarations) end)
      allowances = accessible(ticked.()) ++ earlier(value, deliveries)

      {:ok, %{"main" => compiled}} =
        Visualize.Chart.compile(pair.design,
          sources: Scenes.sources(pair),
          schemas: Scenes.schemas(pair),
          size: Scenes.size()
        )

      sources =
        Map.new(Scenes.sources(pair), fn {slot, d} ->
          {:ok, rows} = Delivery.rows(d)
          {slot, Delivery.new!(shifted(rows), schema: d.schema)}
        end)

      visualize = count(fn -> Visualize.Chart.Compiled.tick(compiled, sources, at: 0) end)
      within!(frame, visualize, allowances, "#{@name}: tick")
    end
  end

  # perf-parity-cost
  @tag verifies: ["spec/12-performance.md#perf-parity-cost"]
  test "for each pair and target, compile, still render, tick and grid move count at most visualize's plus 0.5 % beside the named allowances, and wire bytes no more than visualize's: grid move on svg",
    do: grid_move()

  defp grid_move do
    for {rows, cols} <- Grid.sizes() do
      {value, now} = Grid.before(rows, cols)
      declarations = Grid.declarations(value)
      frame = count(fn -> Grid.moved(value, now, declarations) end)
      allowances = accessible(Value.delivery(value, "cells", now))
      visualize = count(GridPair.drawn(rows, cols))
      within!(frame, visualize, allowances, "#{rows} x #{cols} grid move")
    end
  end

  # perf-parity-cost
  @tag verifies: ["spec/12-performance.md#perf-parity-cost"]
  test "for each pair and target, compile, still render, tick and grid move count at most visualize's plus 0.5 % beside the named allowances, and wire bytes no more than visualize's: grid wire on svg",
    do: grid_wire()

  # visualize's bytes are its component's LiveView diff, JSON as the socket carries it.
  # macaw_frame's are its keyed render's (`Grid.wire/2`): the Frame's render is one
  # markup, and its keyed comprehension is `Macaw.Draw.Render.Segments`. The cells'
  # layer is on SVG, the target this step compares (the header above).
  # The allowance (spec/12 §7): the token, on the root and the image (spec/01 §4.4), whose
  # change re-sends both tags whole as `wire/2` keys them, and the item attributes the
  # contract writes for identity-addressed events and cues (spec/10 §7), left out of both
  # renders before the move is diffed.
  @contract ~r/ data-mw-(token|identity|value|cue)="[^"]*"/

  defp grid_wire do
    {value, now} = Grid.before(50, 50, render: :svg)
    declarations = Grid.declarations(value)
    first = Grid.render(value, declarations)
    {_moved, markup} = Grid.moved(value, now, declarations)
    whole = byte_size(Grid.wire(first, markup))
    frame = byte_size(Grid.wire(uncontracted(first), uncontracted(markup)))

    {before, after_} = GridPair.applied(50, 50)
    component = Visualize.Components.Chart
    {:ok, socket} = component.mount(%Socket{assigns: %{__changed__: %{}}})
    socket = updated(component, socket, before)

    {_first, prints, components} =
      diff(component, socket, Diff.new_fingerprints(), Diff.new_components())

    socket = %{socket | assigns: Map.put(socket.assigns, :__changed__, %{})}

    {moved, _prints, _components} =
      diff(component, updated(component, socket, after_), prints, components)

    visualize = byte_size(Jason.encode!(moved))

    assert frame <= visualize,
           "a move sends #{whole} bytes, #{frame} without the token and the contract's " <>
             "item attributes, visualize's #{visualize}"
  end

  defp uncontracted(markup), do: Regex.replace(@contract, markup, "")

  defp updated(component, socket, chart) do
    {:ok, socket} = component.update(%{id: "grid", chart: chart}, socket)
    socket
  end

  defp diff(component, socket, prints, components) do
    Diff.render(
      %Socket{},
      component.render(Map.put(socket.assigns, :myself, 1)),
      prints,
      components
    )
  end

  # perf-parity-cost
  @tag verifies: ["spec/12-performance.md#perf-parity-cost"]
  test "for each pair and target, compile, still render, tick and grid move count at most visualize's plus 0.5 % beside the named allowances, and wire bytes no more than visualize's: live frame on svg",
    do: live_frame()

  # The cell's share of a live frame (spec/12 §5.5) at 2,000 rows: the Frame's delivery and
  # render against visualize's compiled chart ticked with the same holding.
  defp live_frame do
    loop = FrameLoop.start("line", rows: 2_000, chunk: 100)
    {delivery, _next} = FrameLoop.frame(loop)
    frame = count(fn -> FrameLoop.draw(loop.value, delivery, loop.declarations) end)
    allowances = accessible(Value.delivery(loop.value, "s", delivery))

    design = %{
      version: 3,
      budget: 2_000,
      sources: %{s: %{fields: [:t, :v, :w]}},
      frames: %{
        main: %{
          kind: :cartesian,
          margin: %{top: 10, right: 20, bottom: 30, left: 40},
          scales: %{x: %{kind: :time}, y: %{kind: :linear}},
          axes: [%{scale: :x, side: :bottom}, %{scale: :y, side: :left}]
        }
      },
      marks: [%{type: :line, data: :s, channels: %{x: :t, y: :v}}]
    }

    held = %{s: Delivery.new!(loop.holding)}
    next = %{s: Delivery.new!(Table.slice(delivery.rows, 0, Table.size(delivery.rows)))}

    {:ok, %{"main" => compiled}} =
      Visualize.Chart.compile(design, sources: held, size: {FrameLoop.plot() + 60, 300})

    {_payload, compiled} = Visualize.Chart.Compiled.tick(compiled, held, at: 0)
    visualize = count(fn -> Visualize.Chart.Compiled.tick(compiled, next, at: 0) end)
    within!(frame, visualize, allowances, "live frame, line at 2,000 rows")
  end
end
