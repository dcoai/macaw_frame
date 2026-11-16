defmodule Macaw.Frame.Coordinates.GeographicTest do
  # The geographic model (spec/03 §8): its projection, clipping, the fit, the view and its
  # box window, tile alignment, and hit-testing.
  use ExUnit.Case, async: true

  alias Macaw.Draw.Geo.{Projection, Tiles}
  alias Macaw.Frame.Coordinates.Geographic
  alias Macaw.Frame.Test.Inputs

  @t0 ~U[2026-01-01 00:00:00Z]

  defp realize(frame, inputs \\ %{}, opts \\ []) do
    frame = Map.merge(%{kind: "geographic", projection: %{type: "equirectangular"}}, frame)
    Geographic.realize(frame, inputs, [name: "map", size: {400, 200}] ++ opts)
  end

  defp realize!(frame, inputs \\ %{}, opts \\ []) do
    {:ok, model} = realize(frame, inputs, opts)
    model
  end

  defp gesture(extra), do: Map.merge(%{kind: :view, instance: "map-1", time: @t0}, extra)

  # coords-geographic-owns-rule
  @tag verifies: ["spec/03-coordinates.md#coords-geographic-owns-rule"]
  test "a geographic frame realizes its projection from its node with translate defaulting to the plot's center; a projection type the drawing library lacks is a fault at its path; it declares no position scale",
    do: coords_geographic_owns_rule()

  defp coords_geographic_owns_rule do
    model = realize!(%{projection: %{type: "mercator", scale: 80, rotate: [10, 0]}})

    assert %Projection{type: :mercator, scale: 80, translate: {200.0, 100.0}, rotate: {10, 0, 0}} =
             model.projection

    assert Geographic.context(model).projection == model.projection

    assert realize!(%{projection: %{type: "mercator", translate: [5, 6]}}).projection.translate ==
             {5, 6}

    path = [:frames, "map"]

    assert [{[:frames, "map", :projection, :type], _reason}] =
             Geographic.validate(%{projection: %{type: "atlantis"}}, %{path: path})

    assert {:error, [{[:frames, "map", :projection, :type], _}]} =
             realize(%{projection: %{type: "atlantis"}})

    for channel <- ~w(x y x0 y1 angle inner),
        do: assert(Geographic.channel_scale(channel, "symbol", %{}) == :pixels)

    assert Geographic.channel_scale("series", "line", %{}) == "color"

    assert Geographic.validate(%{axes: [%{scale: "x", side: :bottom}]}, %{path: path}) == [
             {path ++ [:axes, 0], {:axis, :model, "geographic"}}
           ]

    assert model.scales == %{}
  end

  # coords-geographic-clip-rule
  @tag verifies: ["spec/03-coordinates.md#coords-geographic-clip-rule"]
  test "a row clipped by the projection keeps its row with nil positions, feeds inference and draws nothing; a turning globe keeps each region's inferred color",
    do: coords_geographic_clip_rule()

  defp coords_geographic_clip_rule do
    # The projection step answers the far side's rows with nil positions (09); their other
    # columns still feed the color domain.
    rows = fn xs ->
      Inputs.layer("symbol", %{"x" => "px", "y" => "py", "series" => "region"}, [
        {"px", :number, xs},
        {"py", :number, xs},
        {"region", :category, ["eu", "asia", "am"]}
      ])
    end

    frame = %{projection: %{type: "orthographic"}, scales: %{"color" => %{kind: :ordinal}}}
    front = realize!(frame, Inputs.inputs([rows.([10, nil, nil])]))

    turned =
      realize!(
        put_in(frame, [:projection, :rotate], [180, 0]),
        Inputs.inputs([rows.([nil, 10, 20])])
      )

    assert front.scales["color"].domain == ["eu", "asia", "am"]
    assert turned.scales["color"].domain == front.scales["color"].domain

    # The far side's point places nothing.
    assert Geographic.place(front, {180, 0}) == nil
    assert {_, _} = Geographic.place(front, {0, 0})
  end

  # coords-geographic-fit-rule
  @tag verifies: ["spec/03-coordinates.md#coords-geographic-fit-rule"]
  test "a fit by points and by geometry sets scale and translate to the inset plot over every position; neither or both keys is a fault; center and rotate survive; min_span widens coincident points to the span on the mean-Earth sphere; no rows leave the projection unchanged; a delivery refits",
    do: coords_geographic_fit_rule()

  defp coords_geographic_fit_rule do
    points = %{"pts" => Inputs.slot([{"lon", :number, [-20, 20]}, {"lat", :number, [-10, 10]}])}

    model =
      realize!(%{fit: %{slot: "pts", fields: ["lon", "lat"], padding: 10}}, %{slots: points})

    # The tighter axis fills the inset plot: latitude 10 at 10 pixels, -10 at 190.
    {_, y0} = Projection.project(model.projection, 0, 10)
    {_, y1} = Projection.project(model.projection, 0, -10)
    assert_in_delta y0, 10.0, 1.0e-6
    assert_in_delta y1, 190.0, 1.0e-6
    assert model.reads == ["pts"]

    geometry = %{"type" => "LineString", "coordinates" => [[-20, -10], [0, 0], [20, 10]]}
    shapes = %{"geo" => Inputs.slot([{"shape", :term, [geometry]}])}
    by_geometry = realize!(%{fit: %{slot: "geo", field: "shape", padding: 10}}, %{slots: shapes})
    assert_in_delta by_geometry.projection.scale, model.projection.scale, 1.0e-6

    path = [:frames, "map"]

    assert Geographic.validate(%{fit: %{slot: "pts"}}, %{path: path}) == [
             {path ++ [:fit], {:required, "fields"}}
           ]

    assert Geographic.validate(%{fit: %{slot: "pts", field: "a", fields: ["a", "b"]}}, %{
             path: path
           }) == [{path ++ [:fit, :field], {:invalid_for, :fit}}]

    # Center and rotate survive the fit.
    rotated =
      realize!(
        %{
          projection: %{type: "mercator", rotate: [30, 0], center: [0, 0]},
          fit: %{slot: "pts", fields: ["lon", "lat"]}
        },
        %{slots: points}
      )

    assert {rotated.projection.rotate, rotated.projection.center} == {{30, 0, 0}, {0, 0}}

    # min_span: one point shown with at least the span of ground about it.
    one = %{"pts" => Inputs.slot([{"lon", :number, [5]}, {"lat", :number, [0]}])}

    spanned =
      realize!(%{fit: %{slot: "pts", fields: ["lon", "lat"], min_span: 1_000_000}}, %{slots: one})

    degrees = 1_000_000 / 6_371_008.8 * 180 / :math.pi()
    {a, _} = Projection.project(spanned.projection, 5 - degrees / 2, 0)
    {b, _} = Projection.project(spanned.projection, 5 + degrees / 2, 0)
    assert_in_delta b - a, 200.0, 1.0e-6

    # No rows: the projection as its keys give it; a delivery to the slot refits.
    empty = realize!(%{fit: %{slot: "pts", fields: ["lon", "lat"]}})
    assert empty.projection == realize!(%{}).projection

    {:ok, refit} =
      Macaw.Frame.Coordinates.refresh(empty, {:delivery, "pts"}, empty.node, %{slots: points},
        name: "map",
        size: {400, 200}
      )

    assert refit.projection.scale != empty.projection.scale
  end

  # coords-geographic-view-rule
  @tag verifies: ["spec/03-coordinates.md#coords-geographic-view-rule"]
  test "a finished pan emits view with the box enclosing the inverted corners and midpoints, crossing the antimeridian as west east of east; window is written only over a point window field; corners off the sphere contribute nothing and a view of empty space emits nothing; the next render is the server's view and resets the client transform",
    do: coords_geographic_view_rule()

  defp coords_geographic_view_rule do
    model = realize!(%{projection: %{type: "equirectangular", scale: 400 / (2 * :math.pi())}})
    {:ok, view} = Geographic.gesture(model, gesture(%{translate: [200, 100]}))
    assert view.name == "view"
    assert %{box: %{west: w, south: s, east: e, north: n}} = view.value
    assert_in_delta w, -180, 1.0e-6
    assert_in_delta e, 180, 1.0e-6
    assert {s, n} == {-90.0, 90.0}

    # Panned so the plot straddles the antimeridian: west lies east of east.
    {:ok, crossing} =
      Geographic.gesture(model, gesture(%{rotate: [-180, 0], scale: 400 / :math.pi()}))

    %{box: %{west: w, east: e}} = crossing.value
    assert w > e

    # Window only over a point window field (and a frame that pans).
    point = %{"s" => Inputs.slot(nil, %{at: %{type: :point, window: true}})}
    layer = Inputs.layer("symbol", %{}, nil)
    design = %{frames: %{"map" => %{}}, interaction: %{pan: true}}

    assert Geographic.writes(realize!(%{}, Inputs.inputs([layer], point, design))) == %{
             "window" => :window
           }

    timed = %{"s" => Inputs.slot(nil, %{t: %{type: :time}})}
    assert Geographic.writes(realize!(%{}, Inputs.inputs([layer], timed, design))) == %{}

    # An orthographic view: corners off the sphere contribute nothing; empty space nothing.
    globe = realize!(%{projection: %{type: "orthographic", scale: 60}})
    # A globe smaller than the plot: the corners miss it, the box is what of it shows.
    {:ok, %{value: %{box: %{south: south, north: north}}}} =
      Geographic.gesture(globe, gesture(%{}))

    assert {south, north} == {-90, 90}
    assert Geographic.gesture(globe, gesture(%{translate: [5000, 5000]})) == :none

    # The next realization shows the bound view, whatever the hook's transform was.
    box = %{west: -10, south: -5, east: 10, north: 5}
    bound = realize!(%{}, %{}, view: box)
    {x, _} = Projection.project(bound.projection, -10, 0)
    assert_in_delta x, 0.0, 1.0e-6
  end

  # coords-geographic-tiles-rule
  @tag verifies: ["spec/03-coordinates.md#coords-geographic-tiles-rule"]
  test "a tiles layer under a non-Mercator, offset-center or tilted projection is refused at the layer's kind naming what; a Mercator view's tile zoom follows its scale",
    do: coords_geographic_tiles_rule()

  defp coords_geographic_tiles_rule do
    design = fn projection ->
      %{
        frames: %{"map" => %{}},
        layers: [%{kind: "symbol"}, %{kind: "tiles"}],
        projection: projection
      }
    end

    check = fn projection ->
      Geographic.validate(%{projection: projection}, %{
        path: [:frames, "map"],
        design: design.(projection)
      })
    end

    assert check.(%{type: "mercator"}) == []

    assert check.(%{type: "orthographic"}) == [
             {[:layers, 1, :kind], {:tiles, :projection, {:type, :orthographic}}}
           ]

    assert check.(%{type: "mercator", center: [0, 20]}) == [
             {[:layers, 1, :kind], {:tiles, :projection, :center}}
           ]

    assert check.(%{type: "mercator", rotate: [0, 10]}) == [
             {[:layers, 1, :kind], {:tiles, :projection, :rotate}}
           ]

    near = realize!(%{projection: %{type: "mercator", scale: 256 * 8 / (2 * :math.pi())}})
    assert Tiles.zoom(near.projection) == 3
  end

  # coords-geographic-hit-rule
  @tag verifies: ["spec/03-coordinates.md#coords-geographic-hit-rule"]
  test "the client's inverse from data-mw-projection equals the server's for the five projection families; the summary names a map and its box",
    do: coords_geographic_hit_rule()

  defp coords_geographic_hit_rule do
    for type <- ~w(mercator orthographic albers mollweide natural_earth) do
      model = realize!(%{projection: %{type: type, scale: 90}})
      # The client reads only the attribute: the projection built back from it inverts alike.
      [name, scale, tx, ty, cx, cy, l, p, g, clip, p1, p2] =
        String.split(Geographic.attrs(model)["data-mw-projection"], ",")

      n = fn s -> elem(Float.parse(s), 0) end
      clip = if clip == "-", do: nil, else: n.(clip)

      {:ok, client} =
        Projection.new(name,
          scale: n.(scale),
          translate: {n.(tx), n.(ty)},
          center: {n.(cx), n.(cy)},
          rotate: {n.(l), n.(p), n.(g)},
          clip_angle: clip,
          parallels: {n.(p1), n.(p2)}
        )

      for pixel <- [{200, 100}, {230, 80}, {150, 140}] do
        {:ok, {lon, lat}} = Geographic.invert(model, pixel)
        {clon, clat} = Projection.invert(client, elem(pixel, 0), elem(pixel, 1))
        assert_in_delta lon, clon, 1.0e-3
        assert_in_delta lat, clat, 1.0e-3
      end
    end

    model = realize!(%{projection: %{type: "orthographic", scale: 60}})
    assert Geographic.invert(model, {1, 1}) == :none

    assert %{kind: "map", box: %{west: _, south: _, east: _, north: _}} =
             Geographic.summary(model)
  end
end
