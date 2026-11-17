defmodule Macaw.Draw.Render.RasterConformanceTest do
  # The raster's conformance (spec/14 §3, §6) and its listed cost (spec/12 §5.8): the PNG
  # decoder the raster tests read pixels with, the bundled faces, the test helper's
  # handling of MACAW_FRAME_RESVG and the CI's pinned binary, and the two ports a render
  # opens. `async: false`: the helper's tests set MACAW_FRAME_RESVG and PATH, and the cost
  # test traces every new port.
  use ExUnit.Case, async: false
  use ExUnitProperties

  alias Macaw.Draw.IR.Element
  alias Macaw.Draw.Render.{Fonts, Raster}
  alias Macaw.Frame.Test.{Generators, PNG, Resvg, Total}

  # A PNG chunk: its length, type, data and CRC.
  defp chunk(type, data),
    do: <<byte_size(data)::32, type::binary, data::binary, :erlang.crc32(type <> data)::32>>

  # conformance-png-decoder
  test "the decoder reads a two-by-two image built by hand, one row unfiltered and one Sub-filtered, and pixel/3 refuses a point off the image",
    do: conformance_png_decoder()

  defp conformance_png_decoder do
    # Row 0 unfiltered: red, green. Row 1 Sub-filtered: blue, then white as its delta from
    # blue.
    raw = <<0, 255, 0, 0, 255, 0, 255, 0, 255>> <> <<1, 0, 0, 255, 255, 255, 255, 0, 0>>

    png =
      <<137, 80, 78, 71, 13, 10, 26, 10>> <>
        chunk("IHDR", <<2::32, 2::32, 8, 6, 0, 0, 0>>) <>
        chunk("IDAT", :zlib.compress(raw)) <> chunk("IEND", "")

    assert PNG.size(png) == {2, 2}
    image = PNG.decode(png)
    assert PNG.pixel(image, 0, 0) == {255, 0, 0, 255}
    assert PNG.pixel(image, 1, 0) == {0, 255, 0, 255}
    assert PNG.pixel(image, 0, 1) == {0, 0, 255, 255}
    assert PNG.pixel(image, 1, 1) == {255, 255, 255, 255}
    assert PNG.pixel(image, 2, 0) == {:error, :off_image}
    assert PNG.pixel(image, 0, -1) == {:error, :off_image}
    assert PNG.decode("not a png") == {:error, :not_a_png}
  end

  # conformance-raster-fonts
  test "priv/fonts holds DejaVu Sans regular and bold and no other face, its LICENSE carries the Bitstream Vera notice covering both, and every raster fixture names only the sans family",
    do: conformance_raster_fonts()

  defp conformance_raster_fonts do
    dir = Fonts.bundled_dir()
    assert File.ls!(dir) |> Enum.sort() == ["DejaVuSans-Bold.ttf", "DejaVuSans.ttf", "LICENSE"]

    license = File.read!(Path.join(dir, "LICENSE"))
    assert license =~ "Bitstream Vera Fonts Copyright"
    assert license =~ "DejaVu changes are in public domain"
    assert license =~ "DejaVuSans.ttf" and license =~ "DejaVuSans-Bold.ttf"

    # The two faces are the files the LICENSE names, by their checksums.
    for {face, sha} <- [
          {"DejaVuSans.ttf", "57f73e11f51999432bf7ab22ce55b6f945d5eca1bf824404cfa9ec2e3718c84e"},
          {"DejaVuSans-Bold.ttf",
           "e6476c1b80502924294eed40894c5b18e06c181444ca953e5334262df9c27724"}
        ] do
      digest =
        :crypto.hash(:sha256, File.read!(Path.join(dir, face))) |> Base.encode16(case: :lower)

      assert digest == sha
      assert license =~ sha
    end

    # Every family the default configuration names is the bundled sans face; the catalog
    # fixtures join the raster set with the catalogs (spec/14 §3).
    assert Fonts.default().families |> Map.values() |> Enum.uniq() == ["DejaVu Sans"]
  end

  # conformance-ci-resvg
  test "the test helper passes the binary MACAW_FRAME_RESVG names as the resvg option of every raster test, sets no application environment, stops the suite when it names nothing executable, and excludes the resvg tests with one line when no binary exists",
    do: conformance_ci_resvg()

  defp conformance_ci_resvg do
    saved = {System.get_env("MACAW_FRAME_RESVG"), System.get_env("PATH")}
    env = Application.get_all_env(:macaw_frame)

    on_exit(fn ->
      {variable, path} = saved

      if variable,
        do: System.put_env("MACAW_FRAME_RESVG", variable),
        else: System.delete_env("MACAW_FRAME_RESVG")

      System.put_env("PATH", path)
    end)

    System.put_env("MACAW_FRAME_RESVG", "/no/such/resvg")
    assert {:stop, line} = Resvg.setup()
    assert line =~ "names no executable"
    assert Resvg.opts() == [resvg: "/no/such/resvg"]

    System.put_env("MACAW_FRAME_RESVG", "/bin/sh")
    assert Resvg.setup() == :ok
    assert Resvg.opts() == [resvg: "/bin/sh"]

    System.delete_env("MACAW_FRAME_RESVG")
    System.put_env("PATH", "/nonexistent")
    assert {:exclude, line} = Resvg.setup()
    refute line =~ "\n"
    assert Resvg.opts() == []
    assert Application.get_all_env(:macaw_frame) == env

    # The CI downloads one pinned release, checks it against its SHA-256 before any test
    # runs, and names it in the variable.
    ci = File.read!(".gitlab-ci.yml")

    assert [_, url] =
             Regex.run(
               ~r/RESVG_URL: (https:\/\/github\.com\/linebender\/resvg\/releases\/download\/v[\d.]+\/resvg-linux-x86_64\.tar\.gz)/,
               ci
             )

    assert url =~ "v" <> Raster.minimum() <> "/"
    assert ci =~ ~r/RESVG_SHA256: [0-9a-f]{64}/
    assert ci =~ ~s(sha256sum -c -)
    assert ci =~ "MACAW_FRAME_RESVG="
  end

  # perf-raster-probe
  @tag :resvg
  @tag verifies: ["spec/12-performance.md#perf-raster-probe"]
  test "a raster render traced opens two ports, the version probe and the render, and writes neither :persistent_term nor the application environment; a second render opens two again",
    do: perf_raster_probe()

  defp perf_raster_probe do
    root = Element.root(10, 10, children: [Element.rect(0, 0, 5, 5, %{fill: "#ff0000"})])
    me = self()
    terms = :persistent_term.info().count
    env = Application.get_all_env(:macaw_frame)

    {pid, _monitor} =
      spawn_monitor(fn ->
        receive do: (:go -> :ok)
        send(me, {:rendered, Raster.to_png(root, Resvg.opts())})
        receive do: (:again -> :ok)
        send(me, {:rendered, Raster.to_png(root, Resvg.opts())})
      end)

    :erlang.trace(pid, true, [:procs, :set_on_spawn, {:tracer, self()}])
    :erlang.trace(:new_ports, true, [:ports, {:tracer, self()}])

    send(pid, :go)
    assert_receive {:rendered, {:ok, _, []}}, 30_000
    first = opens(pid)
    send(pid, :again)
    assert_receive {:rendered, {:ok, _, []}}, 30_000
    :erlang.trace(:new_ports, false, [:ports])

    assert length(first) == 2
    assert length(opens(pid)) == 2
    assert :persistent_term.info().count == terms
    assert Application.get_all_env(:macaw_frame) == env
  end

  # conformance-never-raise-render (the raster's options and inputs; the streams' half is
  # the canvas targets')
  @tag timeout: 300_000
  test "generated malformed scenes, deliveries, option lists and byte streams answer values or errors on every renderer, the decoder, the raster and the benchmark, never a raise",
    do: conformance_never_raise_render()

  defp conformance_never_raise_render do
    key =
      StreamData.member_of([:resvg, :scale, :background, :fonts, :font_family, :timeout, :tint])

    options = StreamData.list_of(StreamData.tuple({key, Generators.any()}), max_length: 3)

    check all(
            opts <- options,
            input <- StreamData.one_of([Generators.any(), Generators.scene()]),
            max_runs: 300
          ) do
      answer = Total.assert_total(&Raster.to_png/3, [input, opts, false])

      assert match?({:error, {:option, _, _}}, answer) or
               answer in [
                 {:error, :not_a_root},
                 {:error, :no_rasterizer},
                 {:error, :css_references}
               ]
    end

    check all(
            opts <-
              StreamData.list_of(
                StreamData.tuple(
                  {StreamData.member_of([:rows, :iterations, :size, :targets, :clock, :fixture]),
                   Generators.any()}
                ),
                max_length: 3
              ),
            max_runs: 200
          ) do
      answer = Total.assert_total(&Macaw.Frame.Benchmark.run/1, [benchmark_options(opts)])
      assert match?({:ok, %{config: _}}, answer) or match?({:error, [_ | _]}, answer)
    end

    check all({scene, _faults} <- Generators.malformed_scene(), max_runs: 100) do
      for {name, _} <- Macaw.Draw.Render.targets() do
        assert {:error, [_ | _]} =
                 Total.assert_total(&Macaw.Draw.Render.render/3, [scene, name, []])
      end
    end
  end

  # The benchmark's options for a generated list: one iteration over two rows, then the
  # generated options. The benchmark takes the last of a repeated key and honors any
  # positive count, so a generated count would replace the small one, and two drawn
  # together (rows: 943_134, iterations: 162_093 at seed 787994) ask for about 10^11 row
  # renders, hours of work the harness does as asked (spec/12 §6 bounds neither). A
  # generated positive count is folded to 1..4, so the property keeps the valid path and
  # the work stays small; every other value is the generated one, faults and all (#97).
  defp benchmark_options(opts) do
    [iterations: 1, rows: 2] ++
      for {key, value} <- opts do
        case value do
          n when key in [:rows, :iterations] and is_integer(n) and n > 0 -> {key, rem(n, 4) + 1}
          _ -> {key, value}
        end
      end
  end

  # The case seed 787994 drew (#97): on the options as the property passed them before,
  # the benchmark ran for hours past the property's timeout.
  @tag timeout: 60_000
  test "the benchmark options seed 787994 drew, rows 943134 and iterations 162093, answer a result well within the property's budget" do
    opts = benchmark_options(rows: 943_134, iterations: 162_093)

    assert {:ok, %{config: %{rows: rows, iterations: iterations}}} =
             Macaw.Frame.Benchmark.run(opts)

    assert rows * iterations <= 16
  end

  # The ports the traced process and the processes it spawned opened since the last read,
  # the trace messages taken from the mailbox.
  defp opens(pid) do
    {:messages, messages} = Process.info(self(), :messages)
    spawned = MapSet.new([pid | for({:trace, _, :spawn, child, _} <- messages, do: child)])

    for {:trace, port, :open, owner, _name} = message <- messages do
      receive do: (^message -> :ok)
      if MapSet.member?(spawned, owner), do: port
    end
    |> Enum.reject(&is_nil/1)
  end

  # perf-raster-ms
  @tag :benchmark
  @tag :resvg
  @tag verifies: ["spec/12-performance.md#perf-raster-ms"]
  test "perf-raster-ms", do: perf_raster_ms()

  # The probe's share of a render, in time (spec/12 §5.8): reductions do not count the work
  # of a program in its own OS process, so the gate is perf-raster-probe's two ports and
  # the time this benchmark's, reported beside it and never asserted (§1.1). Each median is
  # of eleven runs after two warm-up runs, the line fixture drawn by the Frame at 700 × 450.
  # The Frame draws its theme as custom properties with literal fallbacks, which a page's
  # stylesheet resolves; a raster reads none (spec/10 §9.1), so the fixture's SVG is written
  # with each reference's fallback before it is timed.
  defp perf_raster_ms do
    binary = Resvg.path()
    fixture = Macaw.Frame.Test.Host.fixture("line")

    context =
      Macaw.Frame.Test.Host.context(fixture, size: {700, 450}, mode: :socketless)

    %{drawing: %{scene: %Element{} = scene}} =
      Macaw.Frame.Test.Host.value(fixture, context: context)

    {:ok, svg} =
      Macaw.Draw.Render.to_string(Element.root(700, 450, children: [scene]), :svg,
        resolve: :literal
      )

    svg = Regex.replace(~r/var\(--[\w-]+, ((?:[^()]|\([^()]*\))*)\)/, svg, "\\1")
    refute svg =~ "var(--"

    probe = median_ms(fn -> :ok = Raster.check_version(binary) end)

    render =
      median_ms(fn -> {:ok, <<137, "PNG", _::binary>>, _} = Raster.to_png(svg, Resvg.opts()) end)

    IO.puts(
      "raster at 700 x 450, the line fixture: the version probe #{probe} ms, " <>
        "a whole render #{render} ms (the probe #{Float.round(100 * probe / render, 1)} % of it)"
    )

    assert probe > 0 and render > probe
  end

  defp median_ms(fun) do
    for _ <- 1..2, do: fun.()

    1..11
    |> Enum.map(fn _ -> fun |> :timer.tc() |> elem(0) end)
    |> Enum.sort()
    |> Enum.at(5)
    |> Kernel./(1000)
    |> Float.round(2)
  end
end
