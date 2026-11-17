defmodule Macaw.Frame.Maps.Flows do
  @moduledoc """
  `maps.flows` (spec/13 §7.2), a second-cut map layer: a `flow` per row from its `origin`
  to its `destination` (each a `{longitude, latitude}` point), its width by `value`
  through a `sqrt` `size` scale up to `max_width`, along the great circle when
  `great_circle` is set. Both ends go through the map's projection: the origin's pixels are
  moved to `x0` and `y0` by macaw_data's `fold` (a rename: one column a fold), and the
  destination's are the second projection's `x` and `y`; a flow whose origin the
  projection clips has no origin and draws nothing. New in the second cut.

      iex> Macaw.Frame.Maps.Flows.id()
      "maps.flows"
  """

  use Macaw.Frame.Catalog.Build,
    id: "maps.flows",
    kind: :layers,
    doc: "Flows: an arc from each origin to its destination, its width its value."

  @doc "Its parameters (spec/13 §7.2)."
  @impl Macaw.Frame.Catalog
  @spec parameters() :: [{String.t(), map()}]
  def parameters do
    [
      param("great_circle", :boolean, false, "follow the geodesic between the ends"),
      param("max_width", :number, 12, "the greatest flow's width, pixels"),
      param("opacity", :number, 0.7, "a flow's opacity")
    ]
  end

  @doc "Its slot: `flows`, an origin and a destination point and a value."
  @impl Macaw.Frame.Catalog
  @spec slots() :: %{String.t() => map()}
  def slots do
    %{
      "flows" => %{
        requires: %{
          "origin" => role(:point),
          "destination" => role(:point),
          "value" => role(:number)
        },
        doc: "one row per flow"
      }
    }
  end

  @doc "The fragment: both ends projected under one flow layer and its size scale."
  @impl Macaw.Frame.Catalog
  @spec fragment() :: map()
  def fragment do
    steps = [
      %{"op" => "projection", "field" => "origin"},
      %{"op" => "fold", "fields" => ["x"], "as" => ["x_from", "x0"]},
      %{"op" => "fold", "fields" => ["y"], "as" => ["y_from", "y0"]},
      %{"op" => "projection", "field" => "destination"}
    ]

    %{
      vars: vars(parameters()),
      slots: slot_nodes(slots()),
      styles: %{
        "flows.flow" => %{
          stroke: %{color: {:series, 1}, opacity: var("opacity")}
        }
      },
      frames: %{
        "main" => %{
          scales: %{
            "size" => %{kind: :sqrt, domain: [0, :auto], range: [1, var("max_width")]}
          }
        }
      },
      layers: [
        %{
          id: "flows.flows",
          kind: "flow",
          data: %{slot: "flows", steps: steps},
          channels: %{"x0" => "x0", "y0" => "y0", "x1" => "x", "y1" => "y", "value" => "value"},
          options: %{great_circle: var("great_circle")},
          style: "flows.flow"
        }
      ]
    }
  end

  @doc "Its fixture (spec/14 §1): shipments from London and Paris to other cities."
  @impl Macaw.Frame.Catalog
  @spec fixtures() :: [map()]
  def fixtures do
    places =
      Map.new([
        {"London", {-0.13, 51.51}},
        {"Paris", {2.35, 48.86}},
        {"Berlin", {13.4, 52.52}},
        {"Madrid", {-3.7, 40.42}},
        {"Rome", {12.5, 41.9}},
        {"Edinburgh", {-3.19, 55.95}}
      ])

    rows =
      for {from, to, n} <- [
            {"London", "Berlin", 120},
            {"London", "Madrid", 45},
            {"London", "Edinburgh", 80},
            {"Paris", "Rome", 60},
            {"Paris", "Berlin", 30},
            {"Paris", "Madrid", 95}
          ],
          do: %{"from" => places[from], "to" => places[to], "tons" => n}

    [
      fixture("maps.flows",
        site: %{
          "ref" => "maps.map",
          "bind" => %{"title" => "Shipments", "fit" => "points"},
          # The points first: a frame has one `size` scale, and the flows' is the one read.
          "stack" => [
            %{"ref" => "maps.points", "bind" => %{"radius" => 3, "show_labels" => true}},
            %{"ref" => "maps.flows", "bind" => %{"great_circle" => true}}
          ]
        },
        slots: %{
          "flows" =>
            {%{
               "from" => %{type: :point},
               "to" => %{type: :point},
               "tons" => %{type: :number}
             }, rows},
          "points" => Macaw.Frame.Maps.Points.cities()
        },
        bindings: %{
          "flows" => %{"origin" => "from", "destination" => "to", "value" => "tons"},
          "points" => Macaw.Frame.Maps.Points.city_bindings()
        }
      )
    ]
  end
end
