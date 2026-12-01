defmodule Macaw.Frame.Test.RasterHelpersTest do
  # The suite's own raster helpers (spec/14 §3, §6): the PNG decoder the raster tests read
  # pixels with, and the test helper's handling of MACAW_FRAME_RESVG and the CI's pinned
  # binary. `async: false`: the helper's test sets MACAW_FRAME_RESVG and PATH. The raster
  # target, its fonts and its ports are macaw_draw's (its spec/10 §9, spec/14 §3).
  use ExUnit.Case, async: false

  alias Macaw.Draw.Render.Raster
  alias Macaw.Frame.Test.{PNG, Resvg}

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
end
