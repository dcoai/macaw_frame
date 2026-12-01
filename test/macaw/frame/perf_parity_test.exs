defmodule Macaw.Frame.PerfParityTest do
  # The parity gate (spec/12 §7): the same designs on the same data cost no more through
  # macaw_frame than they did through visualize. visualize's side was counted once, at the
  # commit its record names, and is held in test/support/parity/ (#136); the Frame's side
  # is counted here as it always was (`Macaw.Frame.Test.Work.gate/2`, macaw_data's Elixir
  # path), and its count is at most visualize's recorded count plus 0.5 % beside its named
  # allowances (macaw_frame#64): the Macaw-model work visualize's step did not do, each
  # counted here the same way. The Frame draws each layer on the target it chooses at
  # compile (spec/10 §2.7), so a live line over its budget ticks on the binary canvas
  # against visualize's SVG. The grid's wire bytes are compared on SVG, the cells' layer
  # drawn with `render: :svg`: visualize's component diffed SVG markup, and a canvas move's
  # bytes are held by spec/10 §6's diff bound (rendering-segments-diff).
  use ExUnit.Case, async: true

  alias Macaw.Component
  alias Macaw.Data.Delivery
  alias Macaw.Frame.Test.{FrameLoop, Grid, Parity, PNG, Resvg, Work}
  alias Macaw.Frame.{Summary, Value}

  @moduletag :gate
  @moduletag timeout: 1_800_000

  # The residue of two counts of one function (spec/12 §1.2).
  @residue 1.005

  # A pixel matches within 8 a channel, a picture within 0.1 % of its pixels (spec/14 §3).
  @tolerance 8
  @share 0.001

  @recorded Parity.recorded()

  defp count(fun), do: fun |> Work.gate(native: :elixir) |> elem(0)

  # The Frame's count, less its named allowances, at most visualize's plus the residue.
  defp within!(frame, visualize, allowances, what) do
    allowed = allowances |> Keyword.values() |> Enum.sum()
    own = frame - allowed

    assert own <= visualize * @residue,
           "#{what}: macaw_frame #{frame} reductions, #{allowed} of them allowed " <>
             "#{inspect(allowances)}, visualize recorded #{visualize} " <>
             "(#{Float.round(100 * (own / visualize - 1), 2)} % over)"
  end

  # -- the allowances (spec/12 §7) -------------------------------------------------------------
  #
  # Each is the Macaw model's own work, which visualize's step did not do, counted as the
  # step is. Nothing of the Frame's own drawing is ever allowed: that is fixed, or fails.

  # A drawing's accessible path (spec/11 §2.1, §4): the data table a render writes beside
  # the root, and the summary a realization derives, which visualize's tick and render
  # carried neither of.
  defp accessible(%Value{drawing: drawing} = value) do
    unsummarized = %{value | drawing: Map.drop(drawing, [:summary, :entries])}
    title = Macaw.Frame.Render.title(%{}, value)

    [
      table: count(fn -> Summary.table(value, context: value.context, caption: title) end),
      summary: count(fn -> Summary.new(unsummarized) end)
    ]
  end

  # A scene of several slots (spec/01 §3.3): the contract hands a Frame one slot a
  # delivery, each drawing, where visualize ticked every source at once; every delivery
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

  # -- the record -----------------------------------------------------------------------------

  # perf-parity-record
  @tag verifies: ["spec/12-performance.md#perf-parity-record"]
  test "the record names its provenance and covers its scenes' compile, still render and tick, every grid size's move, the grid's wire bytes and the live frame, with a picture of every scene; every scene it names is a Frame fixture" do
    # Read at run time, so the checks are on the data, not on a compile-time constant.
    recorded = Parity.recorded()
    %{provenance: provenance, scenes: scenes, grid_move: moves} = recorded

    assert %{visualize: <<_::binary-size(40)>>, elixir: _, otp: _, recorded: %Date{}} =
             provenance

    # A fixture renamed or removed would leave its recorded count gating nothing.
    assert scenes |> Map.keys() |> Enum.sort() == Enum.sort(Parity.names())
    assert length(Parity.names()) == 13

    for {name, steps} <- scenes do
      assert steps |> Map.keys() |> Enum.sort() == [:compile, :still, :tick], name
      assert Enum.all?(Map.values(steps), &(is_integer(&1) and &1 > 0)), name
      assert Parity.visualize_svg(name) =~ "<svg"
    end

    assert moves |> Map.keys() |> Enum.sort() == Enum.sort(Grid.sizes())
    assert recorded.grid_wire > 0
    assert recorded.live_frame > 0
    assert Parity.visualize_svg("grid 50 x 50") =~ "<svg"
  end

  # perf-parity-no-visualize
  @tag verifies: ["spec/12-performance.md#perf-parity-no-visualize"]
  # A call to a Visualize module would not compile without it: the suite compiles with
  # warnings as errors, so the mix files and locks are what is checked here.
  test "visualize is no dependency of the repository: no mix file or lock names it" do
    root = Path.expand("../../..", __DIR__)

    named =
      for file <- Path.wildcard(Path.join(root, "**/{mix.exs,mix.lock}")),
          not String.contains?(file, ["/deps/", "/_build/"]),
          File.read!(file) =~ ~r/:visualize\b|"visualize"/,
          do: Path.relative_to(file, root)

    assert named == []
  end

  # -- the scenes -----------------------------------------------------------------------------

  defp raster(svg) do
    {:ok, png, _warnings} =
      Macaw.Draw.Render.Raster.to_png(svg, [background: "#ffffff"] ++ Resvg.opts())

    PNG.decode(png)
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
  test "every scene has a recorded visualize picture, and the Frame draws the same picture within the raster tolerance before any count" do
    for name <- Parity.names(),
        do: same_picture!(Parity.frame_svg(Parity.pair(name)), Parity.visualize_svg(name), name)

    # The grid's board, before the move.
    {value, _now} = Grid.before(50, 50, mode: :socketless)

    same_picture!(
      Parity.standalone(value.drawing.svg, {1208, 1208}),
      Parity.visualize_svg("grid 50 x 50"),
      "grid 50 x 50"
    )
  end

  # -- the costs -------------------------------------------------------------------------------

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

  for name <- Parity.names() do
    @name name

    # perf-parity-cost
    @tag verifies: ["spec/12-performance.md#perf-parity-cost"]
    test "for each scene and target, compile, still render, tick and grid move count at most visualize's recorded count plus 0.5 % beside the named allowances, and wire bytes no more than visualize's: #{name} compile on svg" do
      pair = Parity.pair(@name)
      {:ok, settings} = Component.settings(Macaw.Frame, pair.fixture.settings)
      context = Parity.context(pair)
      frame = count(fn -> Macaw.Frame.init(settings, context) end)
      within!(frame, @recorded.scenes[@name].compile, [], "#{@name}: compile")
    end

    # perf-parity-cost
    @tag verifies: ["spec/12-performance.md#perf-parity-cost"]
    test "for each scene and target, compile, still render, tick and grid move count at most visualize's recorded count plus 0.5 % beside the named allowances, and wire bytes no more than visualize's: #{name} still render on svg" do
      pair = Parity.pair(@name)
      {:ok, declarations} = Component.declarations(Macaw.Frame, pair.fixture.settings)
      frame = count(fn -> pair |> Parity.frame() |> Grid.render(declarations) end)
      init = Macaw.Frame.init(pair.fixture.settings, Parity.context(pair))
      allowances = accessible(Parity.frame(pair)) ++ earlier(init, pair.fixture.deliveries)
      within!(frame, @recorded.scenes[@name].still, allowances, "#{@name}: still render")
    end

    # perf-parity-cost
    @tag verifies: ["spec/12-performance.md#perf-parity-cost"]
    test "for each scene and target, compile, still render, tick and grid move count at most visualize's recorded count plus 0.5 % beside the named allowances, and wire bytes no more than visualize's: #{name} tick on svg" do
      pair = Parity.pair(@name)
      {:ok, declarations} = Component.declarations(Macaw.Frame, pair.fixture.settings)
      value = Parity.frame(pair, :live)

      deliveries =
        Map.new(pair.fixture.deliveries, fn {slot, d} ->
          {:ok, rows} = Delivery.rows(d)
          {slot, Delivery.new!(shifted(rows))}
        end)

      ticked = fn -> deliveries |> Enum.sort() |> Enum.reduce(value, &deliver/2) end
      frame = count(fn -> ticked.() |> Grid.render(declarations) end)
      allowances = accessible(ticked.()) ++ earlier(value, deliveries)
      within!(frame, @recorded.scenes[@name].tick, allowances, "#{@name}: tick")
    end
  end

  # perf-parity-cost
  @tag verifies: ["spec/12-performance.md#perf-parity-cost"]
  test "for each scene and target, compile, still render, tick and grid move count at most visualize's recorded count plus 0.5 % beside the named allowances, and wire bytes no more than visualize's: grid move on svg" do
    for {rows, cols} <- Grid.sizes() do
      {value, now} = Grid.before(rows, cols)
      declarations = Grid.declarations(value)
      frame = count(fn -> Grid.moved(value, now, declarations) end)
      allowances = accessible(Value.delivery(value, "cells", now))
      visualize = Map.fetch!(@recorded.grid_move, {rows, cols})
      within!(frame, visualize, allowances, "#{rows} x #{cols} grid move")
    end
  end

  # The bytes visualize's component sent for the move were its LiveView diff, JSON as the
  # socket carried it, recorded. macaw_frame's are its keyed render's (`Grid.wire/2`): the
  # Frame's render is one markup, and its keyed comprehension is
  # `Macaw.Draw.Render.Segments`. The cells' layer is on SVG, the target compared.
  # The allowance (spec/12 §7): the token, on the root and the image (spec/01 §4.4), whose
  # change re-sends both tags whole as `wire/2` keys them, and the item attributes the
  # contract writes for identity-addressed events and cues (spec/10 §7), left out of the
  # render before the move is diffed.
  @contract ~r/ data-mw-(token|identity|value|cue)="[^"]*"/

  # perf-parity-cost
  @tag verifies: ["spec/12-performance.md#perf-parity-cost"]
  test "for each scene and target, compile, still render, tick and grid move count at most visualize's recorded count plus 0.5 % beside the named allowances, and wire bytes no more than visualize's: grid wire on svg" do
    {value, now} = Grid.before(50, 50, render: :svg)
    declarations = Grid.declarations(value)
    first = Grid.render(value, declarations)
    {_moved, markup} = Grid.moved(value, now, declarations)
    whole = byte_size(Grid.wire(first, markup))
    frame = byte_size(Grid.wire(uncontracted(first), uncontracted(markup)))

    assert frame <= @recorded.grid_wire,
           "a move sends #{whole} bytes, #{frame} without the token and the contract's " <>
             "item attributes, visualize's recorded #{@recorded.grid_wire}"
  end

  defp uncontracted(markup), do: Regex.replace(@contract, markup, "")

  # perf-parity-cost
  @tag verifies: ["spec/12-performance.md#perf-parity-cost"]
  test "for each scene and target, compile, still render, tick and grid move count at most visualize's recorded count plus 0.5 % beside the named allowances, and wire bytes no more than visualize's: live frame on svg" do
    # The cell's share of a live frame (spec/12 §5.5) at 2,000 rows: the Frame's delivery
    # and render against visualize's compiled chart ticked with the same holding, recorded.
    loop = FrameLoop.start("line", rows: 2_000, chunk: 100)
    {delivery, _next} = FrameLoop.frame(loop)
    frame = count(fn -> FrameLoop.draw(loop.value, delivery, loop.declarations) end)
    allowances = accessible(Value.delivery(loop.value, "s", delivery))
    within!(frame, @recorded.live_frame, allowances, "live frame, line at 2,000 rows")
  end
end
