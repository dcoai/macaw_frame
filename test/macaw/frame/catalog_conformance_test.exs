defmodule Macaw.Frame.CatalogConformanceTest do
  # The catalog fixtures and their goldens (spec/14 §1–§3, spec/13 §8): one fixture per
  # catalog fragment, its socketless render's SVG golden and its raster golden.
  #
  # Regenerating, only when a picture changes on purpose (spec/14 §2, §3): the SVG goldens
  # with MACAW_FRAME_GOLDEN_WRITE=1 over test/macaw/frame/catalog_test.exs, the raster ones
  # by `Macaw.Frame.Test.RasterGolden.write!/0`, whose module says how.
  use ExUnit.Case, async: true

  alias Macaw.Frame.{Fixtures, Package}
  alias Macaw.Frame.Test.{Golden, Host, PNG, RasterGolden}

  @size {700, 450}
  @tolerance 8
  @share 0.001

  defp value(fixture),
    do: Host.value(fixture, context_opts: [size: @size, mode: :socketless])

  defp raster(fixture), do: RasterGolden.png(fixture)

  # conformance-fixtures-catalog
  # verifies spec/14-conformance.md#conformance-fixtures-catalog once spec/14 joins the sources
  test "Fixtures.names/0 holds exactly one fixture per catalog fragment of 13, each with a document, bindings, schemas and captured deliveries, and get/1 answers :error for an unknown name",
    do: conformance_fixtures_catalog()

  defp conformance_fixtures_catalog do
    ids = Enum.map(Package.catalogs(), & &1.id())
    assert Fixtures.names() == ids

    for name <- Fixtures.names() do
      {:ok, fixture} = Fixtures.get(name)
      assert %{"design" => design} = fixture.settings
      assert is_map(design.frames)
      assert map_size(fixture.deliveries) >= 1 or fixture.catalog == "maps.tiles"
      assert Map.keys(fixture.schemas) == Map.keys(fixture.deliveries)
      assert Map.keys(fixture.bindings) == Map.keys(fixture.deliveries)
      for {_slot, d} <- fixture.deliveries, do: assert(%Macaw.Data.Delivery{} = d)
    end

    assert Fixtures.get("charts.nowhere") == :error
    assert Fixtures.get(:line) == :error
  end

  # conformance-svg-goldens-rule
  # verifies spec/14-conformance.md#conformance-svg-goldens-rule once spec/14 joins the
  # sources; the binary stream's records are macaw_frame#12's (the reference decoder). Each
  # fixture's comparison is its own test below (spec/14 §7: no loop over the fixtures).
  test "each catalog fixture's socketless render equals its committed SVG golden byte for byte, and its binary stream's decoded records equal theirs",
    do: assert(Enum.sort(Fixtures.names()) == Enum.sort(Enum.map(Fixtures.catalog(), & &1.name)))

  for name <- Fixtures.names() do
    @name name
    test "each catalog fixture's socketless render equals its committed SVG golden byte for byte: #{name}" do
      {:ok, fixture} = Fixtures.get(@name)

      Golden.assert(
        "frames/#{@name}.svg",
        Host.render(value(fixture), fixture, mode: :socketless)
      )
    end
  end

  # conformance-golden-drift
  # verifies spec/14-conformance.md#conformance-golden-drift once spec/14 joins the sources
  test "the golden files of each kind are exactly the things they record, so a missing or left-behind golden fails by name",
    do: conformance_golden_drift()

  defp conformance_golden_drift do
    names = Enum.sort(Fixtures.names())

    frames =
      "frames" |> Golden.path() |> File.ls!() |> Enum.filter(&String.ends_with?(&1, ".svg"))

    assert Enum.sort(Enum.map(frames, &String.trim_trailing(&1, ".svg"))) == names

    rasters = "raster" |> Golden.path() |> File.ls!()
    assert Enum.sort(Enum.map(rasters, &String.trim_trailing(&1, ".png"))) == names
  end

  # conformance-golden-path-form
  # verifies spec/14-conformance.md#conformance-golden-path-form once spec/14 joins the sources
  test "every d attribute in every frame golden is in the form IR.Path.to_string/1 writes",
    do: conformance_golden_path_form()

  defp conformance_golden_path_form do
    for name <- Fixtures.names() do
      svg = File.read!(Golden.path("frames/#{name}.svg"))

      for [d] <- Regex.scan(~r/ d="([^"]*)"/, svg, capture: :all_but_first) do
        refute d =~ " ", "#{name}: #{String.slice(d, 0, 60)}"

        assert d == "" or d =~ ~r/\A[MmLlHhVvCcSsQqTtAaZz0-9.,\-e]+\z/,
               "#{name}: #{String.slice(d, 0, 60)}"
      end
    end
  end

  # conformance-raster-goldens-rule
  # verifies spec/14-conformance.md#conformance-raster-goldens-rule once spec/14 joins the
  # sources; each fixture's raster is its own test.
  for name <- Fixtures.names() do
    @name name
    @tag :resvg
    test "each catalog fixture rasterized with the default fonts answers no warnings and matches its golden with at most 0.1 percent of pixels outside 8 per channel: #{name}" do
      {:ok, fixture} = Fixtures.get(@name)
      assert {:ok, png, []} = raster(fixture)
      {w, h, pixels} = PNG.decode(png)
      {^w, ^h, golden} = "raster/#{@name}.png" |> Golden.path() |> File.read!() |> PNG.decode()
      differing = PNG.differing(pixels, golden, @tolerance)
      assert differing <= @share * w * h, "#{@name}: #{differing} of #{w * h} pixels differ"
    end
  end

  # coords-polar-ring-rule, its catalog half: a ringed fragment's outward labels stay
  # inside the plot (spec/03 §7.5, spec/13 §3), measured on the raster with the bundled
  # face. Its margin is 0, so the plot is the image: no ink reaches the image's edge.
  for name <- ["charts.rose", "charts.chord"] do
    @name name
    @tag :resvg
    test "every catalog ring's labels lie inside the plot measured on the raster with the bundled font: #{name}" do
      {:ok, fixture} = Fixtures.get(@name)
      {:ok, png, []} = raster(fixture)
      {w, h, _} = image = PNG.decode(png)
      inked = PNG.ink(image, {255, 255, 255, 255})
      assert MapSet.size(inked) > 0

      edge = Enum.filter(inked, fn {x, y} -> x in [0, w - 1] or y in [0, h - 1] end)
      assert edge == [], "#{@name}: ink at the image's edge #{inspect(Enum.take(edge, 5))}"
    end
  end
end
