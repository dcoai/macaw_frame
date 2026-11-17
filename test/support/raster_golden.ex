defmodule Macaw.Frame.Test.RasterGolden do
  @moduledoc """
  The catalog fixtures' raster goldens (spec/14 §3): `test/support/golden/raster/<fixture>.png`.

  A fixture's raster is its drawing in an `<svg>` root at the still size (700 × 450), every
  theme color as its literal, rasterized at scale 1 on white with the default fonts (the
  bundled DejaVu Sans). It stands in for `Macaw.Frame.Output.png/3` (spec/10 §10.2), which
  lands with macaw_frame#12, and draws the same picture.

  Regenerate only when a picture changes on purpose (its SVG golden changes with it) or a
  new resvg release moves pixels beyond the tolerance:

      MACAW_FRAME_RESVG=/path/to/resvg MIX_ENV=test mix run -e 'Macaw.Frame.Test.RasterGolden.write!()'
  """

  alias Macaw.Frame.Fixtures
  alias Macaw.Frame.Test.{Golden, Host, Resvg}

  @size {700, 450}

  @doc "The still size every catalog raster is drawn at."
  def size, do: @size

  @doc "The standalone SVG a fixture's raster is drawn from."
  def standalone(fixture) do
    {w, h} = @size

    inner =
      fixture
      |> Host.value(context_opts: [size: @size, mode: :socketless])
      |> then(& &1.drawing.svg)
      |> literal()

    ~s(<svg xmlns="http://www.w3.org/2000/svg" width="#{w}" height="#{h}" ) <>
      ~s(viewBox="0 0 #{w} #{h}" font-family="DejaVu Sans">#{inner}</svg>)
  end

  # A theme color's fallback for its reference, and a moving color's `oklch(from c …)` as
  # `c`, the color it stands still at. A tile is drawn through its proxy route on a page;
  # a still output inlines the tile's captured response (macaw_frame#12), so until then the
  # raster leaves the tile images out and draws what lies over them.
  defp literal(svg) do
    svg
    |> then(&Regex.replace(~r/<image [^>]*\/>/, &1, ""))
    |> then(&Regex.replace(~r/var\(--[\w-]+,\s*([^)]+)\)/, &1, "\\1"))
    |> then(&Regex.replace(~r/oklch\(from\s+([^ )]+)\s+l c h \/ alpha\)/, &1, "\\1"))
  end

  @doc "A fixture's PNG: `{:ok, png, warnings}` or the rasterizer's failure."
  def png(fixture),
    do:
      Macaw.Draw.Render.Raster.to_png(
        standalone(fixture),
        [scale: 1, background: "#ffffff"] ++ Resvg.opts()
      )

  @doc "Writes every catalog fixture's raster golden."
  def write! do
    for fixture <- Fixtures.catalog() do
      {:ok, png, []} = png(fixture)
      path = Golden.path("raster/#{fixture.name}.png")
      File.mkdir_p!(Path.dirname(path))
      File.write!(path, png)
    end

    :ok
  end
end
