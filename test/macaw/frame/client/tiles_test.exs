defmodule Macaw.Frame.Client.TilesTest do
  # Tiles through the proxy (spec/10 §8): a tile layer's images are assets from 'self',
  # same-origin paths of Macaw's one asset proxy, drawn in the backdrop beneath the canvas.
  use ExUnit.Case, async: true

  import Macaw.Frame.Test.Host

  alias Macaw.Frame.Output

  defp map(render) do
    {:ok, url} =
      Macaw.Layers.Url.new("https://{s}.tile.example.org/{z}/{x}/{y}.png", subdomains: ["a", "b"])

    fixture = fixture("geographic")

    design =
      fixture.settings["design"]
      |> update_in([:layers], fn [circle] ->
        [
          %{kind: "tiles", tiles: %{url: url, attribution: "© Example"}},
          Map.put(circle, :render, render)
        ]
      end)

    fixture = %{fixture | settings: %{fixture.settings | "design" => design}}
    {fixture, value(fixture)}
  end

  # rendering-tiles-proxy
  @tag verifies: ["spec/10-rendering.md#rendering-tiles-proxy"]
  test "rendering-tiles-proxy", do: rendering_tiles_proxy()

  defp rendering_tiles_proxy do
    {fixture, value} = map(:svg)
    assert value.faults == []
    {:ok, declarations} = Macaw.Component.declarations(Macaw.Frame, fixture.settings)

    # One proxy route per tile source, an https template and image types.
    assert [%{name: "tiles", url: url, types: types}] = declarations.proxy_routes
    assert String.starts_with?(url, "https://")
    assert Enum.all?(types, &String.starts_with?(&1, "image/"))

    # Every image href is a same-origin proxy path; no render holds another origin's URL.
    for mode <- [:live, :socketless, :neutral, :print] do
      html = render(value, fixture, mode: mode)
      hrefs = Regex.scan(~r/<image [^>]*href="([^"]+)"/, html, capture: :all_but_first)
      assert hrefs != [], "#{mode}"

      assert Enum.all?(hrefs, fn [href] ->
               String.starts_with?(href, "/macaw/proxy/macaw.frame/tiles")
             end)

      refute html =~ "tile.example.org"
    end
  end

  # rendering-tiles-backdrop
  @tag verifies: ["spec/10-rendering.md#rendering-tiles-backdrop"]
  test "rendering-tiles-backdrop", do: rendering_tiles_backdrop()

  defp rendering_tiles_backdrop do
    {fixture, value} = map(:binary)
    html = render(value, fixture, mode: :live)

    # Tiles beneath the binary layer in the backdrop, their attribution over it.
    [backdrop | _] = String.split(html, "<canvas", parts: 2)
    assert backdrop =~ ~s(class="mw-frame-svg mw-frame-layer mw-frame-pass mw-frame-backdrop")
    assert backdrop =~ "<image"
    [_, over] = String.split(html, "mw-frame-text", parts: 2)
    assert over =~ "© Example"

    # An unfilled placeholder is a validation fault.
    {:ok, bad} = Macaw.Layers.Url.new("https://tile.example.org/{z}/{x}/{q}.png")
    design = put_in(fixture.settings["design"], [:layers, Access.at(0), :tiles, :url], bad)
    assert {:error, faults} = Macaw.Component.declarations(Macaw.Frame, %{"design" => design})

    assert Enum.any?(faults, fn {_path, reason} -> match?({:placeholders, _}, reason) end),
           inspect(faults)

    # svg/3 of a map writes each tile href as the proxy path and holds no data: URI.
    {:ok, svg, _warnings} = Output.svg(value, value.context, [])
    assert svg =~ "/macaw/proxy/macaw.frame/tiles"
    refute svg =~ "data:"

    # Every clip/mask id in the live HTML and the static SVG is scoped and unique, so
    # LiveView never sees a duplicate id between the backdrop and the main SVG layer.
    assert_unique_clip_ids(html)
    assert_unique_clip_ids(svg)
    assert backdrop =~ ~s(id="#{value.context.instance}-backdrop-mw-)
    refute Regex.match?(~r/id="mw-(?:clip|mask)-/, html)
    refute Regex.match?(~r/id="mw-(?:clip|mask)-/, svg)
  end

  defp assert_unique_clip_ids(markup) do
    ids =
      ~r/<(?:clipPath|mask) id="([^"]+)"/
      |> Regex.scan(markup, capture: :all_but_first)
      |> List.flatten()

    assert ids != []
    assert ids == Enum.uniq(ids), "duplicate clip/mask ids: #{inspect(ids -- Enum.uniq(ids))}"
  end
end
