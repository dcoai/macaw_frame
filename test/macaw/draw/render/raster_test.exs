defmodule Macaw.Draw.Render.RasterTest do
  # The raster target and its fonts (spec/10 §9), from visualize's raster_test.exs and
  # raster_port_test.exs, with the binary and the fonts as options and no application
  # environment. `async: false`: these tests set TMPDIR and PATH, which are global.
  use ExUnit.Case, async: false

  alias Macaw.Draw.IR.Element
  alias Macaw.Draw.Render.{Fonts, Raster}
  alias Macaw.Frame.Test.{PNG, Resvg}

  doctest Fonts

  setup do
    tmpdir = System.get_env("TMPDIR")
    path = System.get_env("PATH")

    on_exit(fn ->
      if tmpdir, do: System.put_env("TMPDIR", tmpdir), else: System.delete_env("TMPDIR")
      System.put_env("PATH", path)
    end)
  end

  defp swatch(children \\ [Element.rect(0, 0, 5, 6, %{fill: "#ff0000", stroke: :none})]),
    do: Element.root(10, 6, children: children)

  defp resvg, do: Resvg.opts()

  # A stand-in binary: a script that prints `version` for --version, and otherwise reads
  # its input and prints
  # every argument it was given, one per line, and fails.
  defp stand_in(dir, version) do
    path = Path.join(dir, "resvg")

    File.write!(path, """
    #!/bin/sh
    if [ "$1" = "--version" ]; then echo '#{version}'; exit 0; fi
    cat > /dev/null
    for a in "$@"; do echo "$a"; done
    exit 3
    """)

    File.chmod!(path, 0o755)
    path
  end

  # Whether any process of the group `os_pid` led is left: signal 0 to the group fails
  # when none is. A killed process is reaped by its parent asynchronously and no message
  # says when, so this asks up to `tries` times, waiting on nothing 10 ms between: thirty
  # seconds, a bound on a defect (visualize D-148).
  defp group_alive?(os_pid, tries \\ 3_000) do
    {_, status} =
      System.cmd("/bin/sh", ["-c", ~S(kill -0 -- "-$1" 2>/dev/null), "sh", "#{os_pid}"])

    cond do
      status != 0 ->
        false

      tries == 0 ->
        true

      true ->
        receive do
        after
          10 -> group_alive?(os_pid, tries - 1)
        end
    end
  end

  # A fresh directory of the test's own under the system's temp directory, removed when
  # the test ends.
  defp fresh_dir do
    dir = Path.join(System.tmp_dir!(), "macaw-frame-raster-#{System.unique_integer([:positive])}")
    File.mkdir_p!(dir)
    on_exit(fn -> File.rm_rf!(dir) end)
    dir
  end

  # rendering-raster-options-rule
  @tag verifies: [
         "spec/10-rendering.md#rendering-raster-options-rule",
         "spec/10-rendering.md#rendering-raster-options"
       ]
  test(
    "each option becomes its flag; a resvg path that is not a string, a scale that is not positive, a background that is not a string, a font configuration naming a missing directory and a timeout that is not a positive integer are each an option error before any binary is looked for",
    _ctx,
    do: rendering_raster_options_rule(fresh_dir())
  )

  defp rendering_raster_options_rule(tmp_dir) do
    binary = stand_in(tmp_dir, Raster.minimum())
    {:ok, fonts} = Fonts.new(dirs: [tmp_dir], families: [monospace: "Mono"], system: true)

    assert {:error, {:rasterizer, args}} =
             Raster.to_png(swatch(),
               resvg: binary,
               scale: 2,
               background: "#ffffff",
               fonts: fonts,
               timeout: 5_000
             )

    args = String.split(args, "\n")
    assert ["--resources-dir", tmp | _] = args
    assert tmp == System.tmp_dir!()
    assert "--zoom" in args and "2.0" in args

    assert ["--background", "#ffffff"] ==
             Enum.drop_while(args, &(&1 != "--background")) |> Enum.take(2)

    assert Enum.count(args, &(&1 == "--use-fonts-dir")) == 2
    assert Path.expand(tmp_dir) in args and Fonts.bundled_dir() in args
    refute "--skip-system-fonts" in args

    assert ["--monospace-family", "Mono"] ==
             Enum.drop_while(args, &(&1 != "--monospace-family")) |> Enum.take(2)

    assert Enum.take(args, -2) == ["-", "-c"]

    # Each wrong option is its error, answered before any binary is looked for: here no
    # binary is available at all.
    missing = %{Fonts.default() | dirs: [Path.join(tmp_dir, "nowhere")]}

    for {key, value} <- [
          resvg: :resvg,
          scale: 0,
          scale: -1,
          scale: "2",
          background: :white,
          fonts: missing,
          fonts: "fonts",
          font_family: 1,
          timeout: 0,
          timeout: 1.5,
          gamut: :p3
        ] do
      assert Raster.to_png(swatch(), [{key, value}], false) == {:error, {:option, key, value}}

      assert Raster.to_png(swatch(), [{key, value}, resvg: "/no/such/resvg"]) ==
               {:error, {:option, key, value}}
    end

    assert Raster.to_png(swatch(), [], false) == {:error, :no_rasterizer}
    assert Raster.to_png(Element.rect(0, 0, 1, 1), [], false) == {:error, :not_a_root}
    assert Raster.to_png("not svg", [], false) == {:error, :not_a_root}

    assert Raster.to_png(swatch([Element.rect(0, 0, 1, 1, %{fill: "var(--mw-red, #f00)"})]), []) ==
             {:error, :css_references}
  end

  # rendering-raster-png
  @tag :resvg
  @tag verifies: [
         "spec/10-rendering.md#rendering-raster-png",
         "spec/10-rendering.md#rendering-raster-results",
         "spec/10-rendering.md#rendering-raster-input",
         "spec/10-rendering.md#rendering-raster"
       ]
  test "a frame's root renders to a PNG whose IHDR is its size times the scale, with no warnings under the bundled fonts; malformed SVG is a rasterizer error with resvg's message",
    do: rendering_raster_png()

  defp rendering_raster_png do
    root =
      Element.root(70, 45,
        title: "Swatch",
        responsive: true,
        children: [
          Element.rect(0, 0, 35, 45, %{fill: "#ff0000", stroke: :none, blend: :multiply}),
          Element.text("Label", 40, 20, %{fill: "#000000", font_size: 11}),
          Element.text("Bold", 40, 35, %{fill: "#000000", font_size: 11, font_weight: :bold})
        ]
      )

    for scale <- [1, 2, 1.5] do
      assert {:ok, png, []} =
               Raster.to_png(root, [scale: scale, background: "#ffffff"] ++ resvg())

      assert PNG.size(png) == {round(70 * scale), round(45 * scale)}
      image = PNG.decode(png)
      {r, g, b, 255} = PNG.pixel(image, 1, 1)
      assert r > 200 and g < 50 and b < 50
    end

    # The rules of the classes it uses are embedded; the same document as a string, too.
    {:ok, page} = Macaw.Draw.Render.to_string(root, :svg, resolve: :literal)
    refute page =~ "<style"
    embedded = Raster.embed(page)
    assert embedded =~ ~s(<style data-mw-sheet="">)
    assert embedded =~ "mix-blend-mode: multiply" and embedded =~ "width: 100%"
    assert Raster.embed(embedded) == embedded
    assert {:ok, _png, []} = Raster.to_png(page, resvg())

    assert {:error, {:rasterizer, message}} = Raster.to_png("<svg><rect", resvg())
    assert message =~ "Error"
  end

  # rendering-raster-binary-rule
  @tag verifies: [
         "spec/10-rendering.md#rendering-raster-binary-rule",
         "spec/10-rendering.md#rendering-raster-binary"
       ]
  test(
    "a resvg option naming nothing is no_rasterizer even with resvg on the PATH; with no option the PATH's binary is used; a stand-in printing a version under the minimum, or none, is refused; a stand-in replaced between two calls is probed again; the module reads no application environment and writes no persistent term; the absent branch is reached through the availability argument",
    _ctx,
    do: rendering_raster_binary_rule(fresh_dir())
  )

  defp rendering_raster_binary_rule(tmp_dir) do
    on_path = Path.join(tmp_dir, "bin")
    File.mkdir_p!(on_path)
    stand_in(on_path, Raster.minimum())
    System.put_env("PATH", on_path <> ":" <> System.get_env("PATH"))

    terms = :persistent_term.info().count
    env = Application.get_all_env(:macaw_frame)

    assert Raster.to_png(swatch(), resvg: "/no/such/dir/resvg") == {:error, :no_rasterizer}
    assert Raster.to_png(swatch(), resvg: tmp_dir) == {:error, :no_rasterizer}

    # With no option the PATH's binary runs: the stand-in, which echoes its flags.
    assert {:error, {:rasterizer, args}} = Raster.to_png(swatch(), [])
    assert args =~ "--resources-dir"

    old = Path.join(tmp_dir, "old")
    File.mkdir_p!(old)
    binary = stand_in(old, "0.40.0")

    assert Raster.to_png(swatch(), resvg: binary) ==
             {:error, {:rasterizer_version, "0.40.0", Raster.minimum()}}

    stand_in(old, "resvg nightly")

    assert Raster.to_png(swatch(), resvg: binary) ==
             {:error, {:rasterizer_version, "resvg nightly", Raster.minimum()}}

    # Replaced in place, the binary is probed again on the next call.
    stand_in(old, Raster.minimum())
    assert {:error, {:rasterizer, _args}} = Raster.to_png(swatch(), resvg: binary)

    assert :persistent_term.info().count == terms
    assert Application.get_all_env(:macaw_frame) == env

    # The absent branch, wherever a binary is.
    assert Raster.to_png(swatch(), [resvg: binary], false) == {:error, :no_rasterizer}
  end

  # rendering-raster-early-exit
  @tag verifies: [
         "spec/10-rendering.md#rendering-raster-early-exit",
         "spec/10-rendering.md#rendering-raster-port"
       ]
  test "a program that exits at once (/bin/true with an empty input and with one larger than a pipe's buffer, and resvg over an empty SVG) run a few hundred times in a tight loop answers {:exit, status, output} every time, with nothing raised and no exit reaching the caller",
    do: rendering_raster_early_exit()

  @past_buffer :binary.copy("x", 256 * 1024)

  defp rendering_raster_early_exit do
    Process.flag(:trap_exit, true)

    for input <- ["", @past_buffer], _ <- 1..300 do
      assert {:exit, status, _output} = Raster.run("/bin/true", [], input, 5_000)
      assert status in [0, :epipe]
    end

    # A program that kills its group while most of its input is queued: the write fails
    # with EPIPE, or the kill's own exit status reaches the port first.
    statuses =
      for _ <- 1..50 do
        assert {:exit, status, _} =
                 Raster.run(
                   "/bin/sh",
                   ["-c", "kill -s KILL 0"],
                   :binary.copy("x", 1_000_000),
                   5_000
                 )

        status
      end

    assert Enum.all?(statuses, &(&1 in [:epipe, 137]))

    if binary = Resvg.path() do
      for _ <- 1..200 do
        assert {:exit, status, output} = Raster.run(binary, ["-", "-c"], "", 5_000)
        assert status != 0
        assert output =~ "Error"
      end
    end

    refute_received {:EXIT, _, _}
  end

  # rendering-raster-scheduler
  @tag :resvg
  @tag timeout: 300_000
  @tag verifies: ["spec/10-rendering.md#rendering-raster-scheduler"]
  test "on a peer node with one scheduler a ticker completes 20 ticks while a render is in flight, by count, reading no clock",
    do: rendering_raster_scheduler()

  defp rendering_raster_scheduler do
    paths = Enum.flat_map(:code.get_path(), &[~c"-pa", &1])
    {:ok, peer, _node} = :peer.start(%{connection: :standard_io, args: [~c"+S", ~c"1:1" | paths]})
    on_exit(fn -> :peer.stop(peer) end)

    {:ok, _} = :peer.call(peer, :application, :ensure_all_started, [:elixir])
    assert :peer.call(peer, :erlang, :system_info, [:schedulers_online]) == 1

    code = """
    alias Macaw.Draw.IR.Element
    parent = self()
    rects = for i <- 0..399, do: Element.rect(rem(i, 20) * 10, div(i, 20) * 10, 9, 9, %{fill: "#3b6fa8"})
    root = Element.root(200, 200, children: rects)

    spawn(fn ->
      results = for _ <- 1..3, do: Macaw.Draw.Render.Raster.to_png(root, [scale: 8] ++ #{inspect(resvg())})
      send(parent, {:rendered, results})
    end)

    tick = fn tick, n ->
      receive do
        {:rendered, results} -> {n, results}
      after
        1 -> tick.(tick, n + 1)
      end
    end

    tick.(tick, 0)
    """

    {{ticks, results}, _binding} = :peer.call(peer, Code, :eval_string, [code], 300_000)
    assert [{:ok, _, []}, {:ok, _, []}, {:ok, _, []}] = results
    assert ticks >= 20, "#{ticks} ticks ran while three renders were in flight"
  end

  # rendering-raster-timeout
  @tag timeout: 600_000
  @tag verifies: ["spec/10-rendering.md#rendering-raster-timeout"]
  test "a render and a stand-in at a 1 ms timeout return timeout with no process of their group left; a hundred runs each leave the group gone; a first signal that lands nowhere is repeated, and one that never lands still returns after the bound",
    do: rendering_raster_timeout()

  defp rendering_raster_timeout do
    assert {:timeout, os_pid} = Raster.run("/bin/sh", ["-c", "sleep 60"], "<svg/>", 50)
    refute group_alive?(os_pid)

    for _ <- 1..100 do
      assert {:timeout, os_pid} = Raster.run("/bin/sh", ["-c", "sleep 60"], "<svg/>", 1)
      if os_pid, do: refute(group_alive?(os_pid))
    end

    rounds = :counters.new(1, [])

    signal = fn os_pid ->
      :counters.add(rounds, 1, 1)
      if :counters.get(rounds, 1) == 1, do: :ok, else: Raster.signal(os_pid)
    end

    assert {:timeout, os_pid} = Raster.run("/bin/sh", ["-c", "sleep 60"], "<svg/>", 50, signal)
    assert :counters.get(rounds, 1) >= 2
    refute group_alive?(os_pid)

    # A kill that never lands returns at the bound, the port closed; the test then ends
    # the group itself.
    before = Port.list()

    assert {:timeout, os_pid} =
             Raster.run("/bin/sh", ["-c", "sleep 60"], "<svg/>", 50, fn _ -> :ok end)

    assert Port.list() -- before == []
    :ok = Raster.signal(os_pid)
    refute group_alive?(os_pid)

    if binary = Resvg.path() do
      rects =
        for i <- 0..399, do: Element.rect(rem(i, 20) * 10, div(i, 20) * 10, 9, 9, %{fill: "#000"})

      root = Element.root(200, 200, children: rects)
      assert Raster.to_png(root, scale: 10, timeout: 1, resvg: binary) == {:error, :timeout}
      {:ok, svg} = Macaw.Draw.Render.to_string(root, :svg, resolve: :literal)

      assert {:timeout, os_pid} =
               Raster.run(
                 binary,
                 ["--resources-dir", System.tmp_dir!(), "--zoom", "10.0", "-", "-c"],
                 svg,
                 1
               )

      if os_pid, do: refute(group_alive?(os_pid))
    end
  end

  # rendering-raster-no-temp
  @tag :resvg
  @tag verifies: ["spec/10-rendering.md#rendering-raster-no-temp"]
  test(
    "with TMPDIR at a fresh empty directory a render leaves it empty and the working directory unchanged",
    _ctx,
    do: rendering_raster_no_temp(fresh_dir())
  )

  defp rendering_raster_no_temp(tmp_dir) do
    empty = Path.join(tmp_dir, "tmp")
    File.mkdir_p!(empty)
    System.put_env("TMPDIR", empty)
    assert System.tmp_dir!() == empty

    cwd = File.ls!()
    assert {:ok, _, []} = Raster.to_png(swatch(), [scale: 4] ++ resvg())
    assert File.ls!(empty) == []
    assert File.ls!() == cwd
  end

  # rendering-raster-fonts-rule
  @tag :resvg
  @tag verifies: [
         "spec/10-rendering.md#rendering-raster-fonts-rule",
         "spec/10-rendering.md#rendering-raster-fonts"
       ]
  test(
    "the default configuration loads only the bundled directory with system fonts off and maps every generic to the bundled family; every catalog fixture rasterizes with no missing-family warning; a host's directory and family are passed as flags",
    _ctx,
    do: rendering_raster_fonts_rule(fresh_dir())
  )

  defp rendering_raster_fonts_rule(tmp_dir) do
    default = Fonts.default()
    assert default.dirs == [Fonts.bundled_dir()]
    refute default.system

    assert default.families ==
             Map.new([:serif, :sans_serif, :monospace, :cursive, :fantasy], &{&1, "DejaVu Sans"})

    assert ["--use-fonts-dir", dir, "--skip-system-fonts" | generics] = Fonts.flags(default)
    assert dir == Fonts.bundled_dir()
    assert length(generics) == 10 and Enum.count(generics, &(&1 == "DejaVu Sans")) == 5

    # Every scene the drawing library draws text in today, each generic and both weights,
    # rasterizes with no warning; the catalog fixtures join this set with the catalogs.
    {:ok, axis} =
      Macaw.Draw.Axis.bottom!(Macaw.Draw.Scale.new!(:linear, domain: [0, 10], range: [0, 200]))
      |> Macaw.Draw.Axis.generate(resolve: :literal)

    texts =
      for {family, i} <-
            Enum.with_index(["sans-serif", "serif", "monospace", "cursive", "fantasy"]),
          weight <- [:normal, :bold],
          do:
            Element.text(
              "#{family} #{weight}",
              4,
              14 + i * 24 + if(weight == :bold, do: 12, else: 0),
              %{font_family: family, font_weight: weight, fill: "#000"}
            )

    root =
      Element.root(260, 160,
        children: [
          Element.group([axis], transform: Macaw.Draw.IR.Transform.translate(20, 130)) | texts
        ]
      )

    assert {:ok, _png, []} = Raster.to_png(root, [background: "#ffffff"] ++ resvg())

    {:ok, fonts} = Fonts.new(dirs: [tmp_dir], families: [sans_serif: "Inter"])
    flags = Fonts.flags(fonts)

    assert ["--use-fonts-dir", Fonts.bundled_dir(), "--use-fonts-dir", Path.expand(tmp_dir)] ==
             Enum.take(flags, 4)

    assert ["--sans-serif-family", "Inter"] ==
             Enum.drop_while(flags, &(&1 != "--sans-serif-family")) |> Enum.take(2)

    assert Fonts.new(dirs: [:a]) == {:error, [{[:dirs, 0], {:type, :string}}]}

    assert {:error, [{[:families], {:unknown, :generic, ":gothic"}}]} =
             Fonts.new(families: [gothic: "X"])
  end

  # rendering-raster-warnings-rule
  @tag :resvg
  @tag verifies: [
         "spec/10-rendering.md#rendering-raster-warnings-rule",
         "spec/10-rendering.md#rendering-raster-warnings"
       ]
  test "a missing family rendered through the CI's resvg is read back as missing_family with the printed list unquoted; any other line is a rasterizer warning; repeats are kept once",
    do: rendering_raster_warnings_rule()

  defp rendering_raster_warnings_rule do
    # resvg 0.48 draws a family it cannot match in its default family, which the bundled
    # configuration resolves; a configuration whose generics name faces it lacks leaves
    # the text undrawn and says so.
    missing = Element.text("A", 1, 10, %{font_family: "Nowhere Sans, Elsewhere", fill: "#000"})
    root = Element.root(40, 20, children: [missing, missing])
    assert {:ok, _png, []} = Raster.to_png(root, resvg())

    {:ok, lacking} = Fonts.new(families: [serif: "Gone Serif", sans_serif: "Gone Sans"])
    assert {:ok, png, warnings} = Raster.to_png(root, [fonts: lacking] ++ resvg())
    assert PNG.size(png) == {40, 20}
    assert {:missing_family, "Nowhere Sans, Elsewhere"} in warnings
    assert Enum.all?(warnings, &match?({:missing_family, _}, &1))
    assert warnings == Enum.uniq(warnings)

    assert Raster.warnings("""
           Warning (in usvg::text): No match for '"A B", serif' font-family.
           something else

           Warning (in usvg::text): No match for '"A B", serif' font-family.
           """) == [{:missing_family, "A B, serif"}, {:rasterizer, "something else"}]

    # The root's default family is written unless it has one.
    {:ok, _png, []} =
      Raster.to_png(
        Element.root(40, 20, children: [Element.text("A", 1, 10, %{fill: "#000"})]),
        resvg()
      )
  end
end
