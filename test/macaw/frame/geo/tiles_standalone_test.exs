defmodule Macaw.Frame.Geo.TilesStandaloneTest do
  # Tiles in every output the Frame writes (spec/10 §8.1): a tile's href is the proxy
  # route's same-origin path, Macaw.Component.Proxy.path/3 under the Frame's name.
  use ExUnit.Case, async: true

  import Macaw.Frame.Test.Host

  alias Macaw.Data.{Delivery, Schema}

  @url "https://tile.example/{z}/{x}/{y}.png"

  defp design do
    {:ok, url} = Macaw.Layers.Url.new(@url)

    %{
      slots: %{"sites" => %{fields: ["lon", "lat"]}},
      frames: %{"main" => %{kind: "geographic", projection: %{type: "mercator"}}},
      layers: [
        %{kind: "tiles", tiles: %{url: url, attribution: "© Example"}},
        %{
          kind: "circle",
          data: %{slot: "sites", steps: [%{op: "projection", fields: ["lon", "lat"]}]},
          channels: %{"x" => "x", "y" => "y"}
        }
      ]
    }
  end

  defp images(svg),
    do: Regex.scan(~r/<image[^>]*href="([^"]*)"/, svg, capture: :all_but_first) |> List.flatten()

  # geo-tiles-standalone-rule
  @tag verifies: ["spec/10-rendering.md#geo-tiles-standalone-rule"]
  test "a standalone SVG of a tiled map writes each tile's image href as the proxy route's same-origin path, never a provider URL and never a data: URI",
    do: geo_tiles_standalone_rule()

  # macaw_frame#12's Macaw.Frame.Output (spec/10 §10.2) is not yet built: the standalone
  # SVG here is the one the Frame writes into its value once, which every mode's render
  # and the standalone document read (spec/01 §3.7), and the neutral render around it.
  defp geo_tiles_standalone_rule do
    schema = Schema.new!(%{"lon" => %{type: :number}, "lat" => %{type: :number}})

    fixture = %{
      bindings: %{"sites" => %{"lon" => "lon", "lat" => "lat"}},
      schemas: %{"sites" => schema},
      settings: %{"design" => design()}
    }

    value = Macaw.Frame.init(%{"design" => design()}, context(fixture, size: {512, 256}))
    value = Macaw.Frame.delivery(value, "sites", Delivery.new!([%{"lon" => -0.1, "lat" => 51.5}]))
    assert value.faults == []

    {:ok, declarations} = Macaw.Component.declarations(Macaw.Frame, %{"design" => design()})
    [route] = declarations.proxy_routes
    {:ok, digest} = Macaw.Component.Proxy.digest(route)
    prefix = "/macaw/proxy/macaw.frame/#{route.name}/#{digest}?"

    for svg <- [
          value.drawing.svg,
          render(value, fixture, mode: :neutral),
          render(value, fixture, mode: :print)
        ] do
      hrefs = images(svg)
      assert hrefs != []
      assert Enum.all?(hrefs, &String.starts_with?(&1, prefix)), inspect(hrefs)
      refute svg =~ "tile.example"
      refute svg =~ "data:"
    end
  end
end
