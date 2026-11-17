defmodule Macaw.Frame.Maps.Tiles do
  @moduledoc """
  `maps.tiles` (spec/13 §6.2), a map layer: the tile basemap, a `tiles` layer
  (spec/04 §4.16) beneath every other layer, its tiles drawn from the proxy route it
  declares and its attribution in the plot's corner. It has no default URL: the provider
  and its usage policy are the host's, so `url` and `attribution` are required. A map
  whose projection is not tile-aligned refuses it at the layer. Copied from the gallery's
  marathon basemap (`examples/lib/examples/charts/marathon.ex`).

      iex> Macaw.Frame.Maps.Tiles.id()
      "maps.tiles"
  """

  use Macaw.Frame.Catalog.Build,
    id: "maps.tiles",
    kind: :layers,
    doc: "A tile basemap beneath a map's other layers, through the Frame's proxy route."

  @doc "Its parameters (spec/13 §6.2)."
  @impl Macaw.Frame.Catalog
  @spec parameters() :: [{String.t(), map()}]
  def parameters do
    [
      param("url", :url, :required, "the provider's tile template, with {z}, {x}, {y} and {s}"),
      param("attribution", :text, :required, "the provider's attribution, drawn in the corner"),
      param("subdomains", {:list, :string}, ["a", "b", "c"], "the template's {s} values"),
      param("max_zoom", :integer, 19, "the deepest zoom the provider serves")
    ]
  end

  @doc "Its slots: none."
  @impl Macaw.Frame.Catalog
  @spec slots() :: %{String.t() => map()}
  def slots, do: %{}

  @doc "The fragment: one tiles layer."
  @impl Macaw.Frame.Catalog
  @spec fragment() :: map()
  def fragment do
    %{
      vars: vars(parameters()),
      layers: [
        %{
          id: "tiles.basemap",
          kind: "tiles",
          tiles: %{
            url: var("url"),
            attribution: var("attribution"),
            subdomains: var("subdomains"),
            max_zoom: var("max_zoom")
          }
        }
      ]
    }
  end

  @doc "Its fixture (spec/14 §1): a Mercator map of the cities over an example provider's tiles."
  @impl Macaw.Frame.Catalog
  @spec fixtures() :: [map()]
  def fixtures do
    [
      fixture("maps.tiles",
        site: %{
          "ref" => "maps.map",
          "bind" => %{"title" => "Basemap", "fit" => "points", "fit_padding" => 40},
          "stack" => [
            %{"ref" => "maps.tiles", "bind" => tile_bind()},
            %{"ref" => "maps.points"}
          ]
        },
        slots: %{"points" => Macaw.Frame.Maps.Points.cities()},
        bindings: %{"points" => Macaw.Frame.Maps.Points.city_bindings()}
      )
    ]
  end

  @doc false
  def tile_bind,
    do: %{
      "url" => "https://{s}.tiles.example.org/{z}/{x}/{y}.png",
      "attribution" => "© Example tiles"
    }
end
