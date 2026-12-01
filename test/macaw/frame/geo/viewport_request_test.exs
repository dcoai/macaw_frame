defmodule Macaw.Frame.Geo.ViewportRequestTest do
  # The box window a geographic frame asks (spec/03 §8.4.1, spec/05 §6.4): a finished pan's
  # "view" box, mapped by a cell action to a state the point slot's request is bound to,
  # on a test surface (Macaw.Frame.Test.Page, a restated host).
  use ExUnit.Case, async: true

  alias Macaw.Frame.Events
  alias Macaw.Frame.Test.Page

  defp design do
    %{
      slots: %{"sites" => %{fields: ["lon", "lat"]}},
      interaction: %{pan: true},
      frames: %{"main" => %{kind: "geographic", projection: %{type: "mercator"}}},
      layers: [
        %{
          kind: "circle",
          data: %{slot: "sites", steps: [%{op: "projection", fields: ["lon", "lat"]}]},
          channels: %{"x" => "x", "y" => "y"}
        }
      ]
    }
  end

  defp sites(window_type) do
    places = [{-175, 10}, {-60, -20}, {0, 40}, {120, 30}, {175, -10}]

    rows =
      for {lon, lat} <- places,
          do: %{"lon" => lon, "lat" => lat, "at" => {lon, lat}, "t" => lon}

    fields = %{
      "lon" => %{type: :number},
      "lat" => %{type: :number},
      "at" => %{type: :point, window: window_type == :point},
      "t" => %{type: :number, window: window_type == :number}
    }

    Page.source(fields, rows)
  end

  defp page(window_type) do
    Page.new(
      sources: %{"places" => sites(window_type)},
      state: %{"box" => nil},
      size: {600, 300},
      cells: %{
        "map" => %{
          module: Macaw.Frame,
          settings: %{"design" => design()},
          slots: %{"sites" => %{source: "places", fields: %{"lon" => "lon", "lat" => "lat"}}},
          params: %{"sites" => %{box: {:state, "box"}}},
          actions: %{"view" => {:set, "box"}}
        }
      }
    )
    |> Page.start()
  end

  defp lons(page),
    do: page.values["map"].slots["sites"].table |> Macaw.Frame.Columns.read("lon") |> Enum.sort()

  # geo-viewport-box-request
  @tag verifies: ["spec/03-coordinates.md#geo-viewport-box-request"]
  test "a geographic frame's point slot is asked the viewport box; a slot whose window field is not a :point answers the window fault rather than an empty delivery; a box crossing the antimeridian serves rows on both sides",
    do: geo_viewport_box_request()

  defp geo_viewport_box_request do
    page = page(:point)
    assert lons(page) == [-175, -60, 0, 120, 175]
    value = page.values["map"]

    # A pan to the Mediterranean: the view's box is what the point slot is asked.
    {:ok, view} = Events.gesture(value, "main", %{kind: :pan, scale: 600, translate: [300, 600]})
    assert %{box: %{west: w, east: e, south: s, north: n}} = view.value
    assert w < e

    panned = Page.event(page, "map", view)
    assert panned.state["box"] == view.value.box
    [_first, fetch] = Page.fetches(panned, "places")
    assert fetch.request.box == view.value.box

    inside =
      for {lon, lat} <- [{-175, 10}, {-60, -20}, {0, 40}, {120, 30}, {175, -10}],
          lon >= w and lon <= e and lat >= s and lat <= n,
          do: lon

    assert inside != [] and length(inside) < 5
    assert lons(panned) == inside

    # A box crossing the antimeridian serves rows on both sides of it.
    crossing = %{west: 170, south: -40, east: -170, north: 40}
    across = Page.event(page, "map", %{view | value: %{box: crossing}})
    assert lons(across) == [-175, 175]

    # A slot whose window field is not a point answers the window fault, never an empty
    # delivery: the value keeps what it held.
    numbers = page(:number)
    faulted = Page.event(numbers, "map", %{view | value: %{box: crossing}})
    assert [{["map", "sites"], faults}] = faulted.faults
    assert Enum.any?(faults, fn {path, _reason} -> List.first(path) == :box end), inspect(faults)
    assert faulted.values["map"] == numbers.values["map"]
  end
end
