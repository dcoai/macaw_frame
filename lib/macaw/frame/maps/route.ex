defmodule Macaw.Frame.Maps.Route do
  @moduledoc """
  `maps.route` (spec/13 §7.2), a second-cut map layer: a track's positions projected
  (`projection(fields: [longitude, latitude])`) and drawn as one `line` in time order,
  **broken where its readings are further apart than their continuity** (spec/04 §6: a
  line over a projected track is placed by the slot's window field `t` and breaks on its
  longitude's and latitude's continuity), with its newest reading as a `circle` (`head`).
  A track with a declared identity draws one line per identity. A route is `maps.points`'
  slot with a `line` instead (spec/13 §6.3); its positions are its `longitude` and
  `latitude` roles, as `maps.points`' and the map's `fit` read. New in the second cut.

      iex> Macaw.Frame.Maps.Route.id()
      "maps.route"
  """

  use Macaw.Frame.Catalog.Build,
    id: "maps.route",
    kind: :layers,
    doc: "A route: a track's positions joined in time order, broken at gaps, its newest marked."

  @doc "Its parameters (spec/13 §7.2)."
  @impl Macaw.Frame.Catalog
  @spec parameters() :: [{String.t(), map()}]
  def parameters do
    [
      param("stroke_width", :number, 3, "the route's width"),
      param("head", :boolean, true, "mark the newest reading with a circle"),
      param("head_radius", :number, 6, "the head's radius")
    ]
  end

  @doc "Its slot: `track`, a longitude, a latitude, the window field `t` and an optional identity."
  @impl Macaw.Frame.Catalog
  @spec slots() :: %{String.t() => map()}
  def slots do
    %{
      "track" => %{
        requires: %{
          "longitude" => role(:number),
          "latitude" => role(:number),
          "t" => role(:time, window: true),
          "id" => role([:category, :text], identity: true, optional: true)
        },
        doc: "one row per reading of a position"
      }
    }
  end

  @doc "The fragment: projection under a line and, at the newest reading, a circle."
  @impl Macaw.Frame.Catalog
  @spec fragment() :: map()
  def fragment do
    projected = %{"op" => "projection", "fields" => ["longitude", "latitude"]}

    %{
      vars: vars(parameters()),
      slots: slot_nodes(slots()),
      styles: %{
        "route.line" => %{
          stroke: %{color: {:series, 1}, width: var("stroke_width")},
          curve: %{type: :linear}
        },
        "route.head" => %{fill: {:series, 1}, stroke: %{color: {:color, "background"}, width: 2}}
      },
      layers: [
        %{
          id: "route.line",
          kind: "line",
          data: %{slot: "track", steps: [projected]},
          channels: %{"x" => "x", "y" => "y", "series" => "id"},
          style: "route.line"
        },
        %{
          id: "route.head",
          kind: "circle",
          data: %{
            slot: "track",
            steps: [%{"op" => "sort", "field" => "t"}, %{"op" => "take", "n" => 1}, projected]
          },
          channels: %{"x" => "x", "y" => "y"},
          options: %{radius: var("head_radius")},
          style: "route.head",
          show: var("head")
        }
      ]
    }
  end

  @doc "Its fixture (spec/14 §1): a run along the Thames with a gap where the signal dropped."
  @impl Macaw.Frame.Catalog
  @spec fixtures() :: [map()]
  def fixtures do
    [
      fixture("maps.route",
        site: %{
          "ref" => "maps.map",
          "bind" => %{"title" => "Morning run", "fit" => "track", "min_span" => 2000},
          "stack" => [%{"ref" => "maps.route"}]
        },
        slots: %{"track" => track()},
        bindings: %{"track" => %{"longitude" => "lon", "latitude" => "lat", "t" => "at"}}
      )
    ]
  end

  @doc false
  # The track fixture: `{schema fields, rows}`, a reading every 10 s with 90 s lost.
  def track do
    rows =
      for i <- 0..59, i not in 25..33 do
        %{
          "at" => DateTime.add(t0(), i * 10),
          "lon" => Float.round(-0.14 + i * 0.0009, 5),
          "lat" => Float.round(51.5 + 0.004 * :math.sin(i / 8), 5)
        }
      end

    {%{
       "at" => %{type: :time, window: true},
       "lon" => %{type: :number, continuity: 30},
       "lat" => %{type: :number, continuity: 30}
     }, rows}
  end
end
