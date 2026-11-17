defmodule Macaw.Frame.Maps.Map do
  @moduledoc """
  `maps.map` (spec/13 §6.1): a clipped geographic frame of its projection, fitted with a
  padding and a minimum span to the slot its `fit` parameter names, panning into the box
  window, drawing nothing of its own until map layers (the `:layers` fragments of
  `Macaw.Frame.Maps`) are stacked into it at its use site. Copied from the gallery's map
  frames (`examples/lib/examples/charts/world_map.ex`, `day_night_gps.ex`,
  `marathon.ex`): their geographic frame, its projection and the `surface` ocean.

  A map has no legend of its own, so of §3's parameters it takes `title`, `description`,
  `show_title` and `margin`; a stacked layer brings its legend.

      iex> Macaw.Frame.Maps.Map.id()
      "maps.map"
  """

  use Macaw.Frame.Catalog.Build,
    id: "maps.map",
    doc:
      "A map: a geographic frame of a projection, fitted to a slot's points, its layers stacked into it."

  alias Macaw.Frame.Maps.Points

  @doc "The projection names a map's `projection` parameter takes."
  @spec projections() :: [String.t(), ...]
  def projections, do: Enum.map(Macaw.Draw.Geo.Projection.types(), &Atom.to_string/1)

  @doc "Its parameters (spec/13 §3, §6.1)."
  @impl Macaw.Frame.Catalog
  @spec parameters() :: [{String.t(), map()}]
  def parameters do
    [
      param("title", :text, "Map", "the accessible name, and the title label when shown"),
      param("description", :text, "", "the accessible description, before the summary"),
      param("show_title", :boolean, false, "draw the title as a label at the title anchor"),
      param("margin", :margin, zero_margin(), "the frame's margin"),
      param("projection", {:enum, projections()}, "mercator", "the projection"),
      param("rotate", {:list, :number}, [0, 0, 0], "the projection's rotation, degrees"),
      param("fit", :string, nil, "the slot whose points the view is fitted to; none when nil"),
      param("fit_padding", :number, 16, "the fit's padding, pixels"),
      param("min_span", :number, 500, "the fit's least span, meters"),
      param("clip", :boolean, true, "clip the layers to the plot"),
      param("pan", :boolean, true, "pan and zoom, writing the box window")
    ]
  end

  @doc "Its slots: none of its own; a stacked layer brings its slot."
  @impl Macaw.Frame.Catalog
  @spec slots() :: %{String.t() => map()}
  def slots, do: %{}

  @doc "The fragment: the geographic frame, its fit and its pan."
  @impl Macaw.Frame.Catalog
  @spec fragment() :: map()
  def fragment do
    fit = %{
      slot: var("fit"),
      fields: ["longitude", "latitude"],
      padding: var("fit_padding"),
      min_span: var("min_span")
    }

    %{
      meta: meta(),
      vars: vars(parameters()),
      interaction: %{pan: var("pan")},
      frames: %{
        "main" => %{
          kind: "geographic",
          margin: var("margin"),
          clip: var("clip"),
          background: {:color, "surface"},
          projection: %{type: var("projection"), rotate: var("rotate")},
          fit: choose("fit", %{nil => nil, :else => fit})
        }
      },
      labels: [title_label()]
    }
  end

  @doc "Its fixture (spec/14 §1): a map fitted to a few European cities, drawn as points."
  @impl Macaw.Frame.Catalog
  @spec fixtures() :: [map()]
  def fixtures do
    [
      fixture("maps.map",
        bind: %{"title" => "Cities", "fit" => "points"},
        site: %{
          "ref" => "maps.map",
          "bind" => %{"title" => "Cities", "fit" => "points"},
          "stack" => [%{"ref" => "maps.points"}]
        },
        slots: %{"points" => Points.cities()},
        bindings: %{"points" => Points.city_bindings()}
      )
    ]
  end
end
