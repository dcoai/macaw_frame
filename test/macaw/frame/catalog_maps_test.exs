defmodule Macaw.Frame.CatalogMapsTest do
  # The first cut's maps (spec/13 §6): maps.map, a geographic frame, and the map layers
  # stacked into it at its use site, each over its fixture (spec/14 §1).
  use ExUnit.Case, async: true

  alias Macaw.Data.Delivery
  alias Macaw.Frame.{Catalog, Fixtures, Value}
  alias Macaw.Frame.Maps.{Hexbin, Points, Tiles}
  alias Macaw.Frame.Test.Host

  @size {700, 450}

  defp store do
    {:ok, store} = Catalog.store([])
    store
  end

  defp fixture(name) do
    {:ok, fixture} = Fixtures.get(name)
    fixture
  end

  defp value(fixture, opts \\ []),
    do:
      Host.value(fixture,
        context_opts: [size: Keyword.get(opts, :size, @size), mode: :socketless]
      )

  # A fixture placed at another site, with other slots or bindings.
  defp refixture(name, site, changes \\ []) do
    fixture = fixture(name)
    {:ok, design} = Catalog.place(site, store())
    fixture = %{fixture | settings: %{"design" => design}, site: site}

    Enum.reduce(changes, fixture, fn
      {:rows, {slot, rows}}, f -> put_in(f, [:deliveries, slot], Delivery.new!(rows))
      {:schemas, schemas}, f -> %{f | schemas: Map.merge(f.schemas, schemas)}
      {:bindings, bindings}, f -> %{f | bindings: Map.merge(f.bindings, bindings)}
    end)
  end

  defp map_site(bind, stack), do: %{"ref" => "maps.map", "bind" => bind, "stack" => stack}

  defp svg(value), do: value.drawing.svg

  defp count(text, pattern), do: length(Regex.scan(pattern, text))

  defp layer_group(svg, i) do
    case Regex.run(
           ~r/<g class="mw-layer[^"]*"[^>]*data-layer="#{i}".*?(?=<g class="mw-layer|<g class="mw-legend|<text class="mw-attribution|$)/s,
           svg
         ) do
      [group] -> group
      nil -> ""
    end
  end

  defp circles(svg),
    do:
      Regex.scan(~r/<circle cx="([-\d.e]+)" cy="([-\d.e]+)"[^>]* r="([\d.]+)"/, svg,
        capture: :all_but_first
      )

  defp numbers(d),
    do:
      ~r/-?[\d.]+(?:e-?\d+)?/
      |> Regex.scan(d)
      |> Enum.map(fn [n] -> String.to_float(if n =~ ".", do: n, else: n <> ".0") end)

  # -- §6.1 maps.map --------------------------------------------------------------------------

  # catalogs-map-rule
  @tag verifies: ["spec/13-catalogs.md#catalogs-map-rule"]
  test "maps.map is a clipped geographic frame of its projection, fitted with padding and a minimum span to the named slot, panning into the box window, and draws nothing until layers are stacked",
    do: catalogs_map_rule()

  defp catalogs_map_rule do
    {:ok, alone} =
      Catalog.place(
        %{
          "ref" => "maps.map",
          "bind" => %{"projection" => "orthographic", "rotate" => [-10, -50, 0]}
        },
        store()
      )

    {:ok, applied} = Macaw.Frame.Document.Apply.apply(alone)
    frame = applied.frames["main"]
    assert frame.kind == "geographic"
    assert frame.clip == true
    assert frame.projection == %{type: "orthographic", rotate: [-10, -50, 0]}
    assert frame.fit == nil
    assert applied.interaction.pan == true
    assert Map.get(alone, :layers, []) == []

    # Fitted to the named slot inside the padding: every city lies 16 or more inside.
    fixture = fixture("maps.map")
    assert fixture.settings["design"].frames["main"].fit.slot == "points"
    drawn = svg(value(fixture))
    {w, h} = @size

    for [x, y, _r] <- circles(drawn) do
      {x, y} = {String.to_float(x), String.to_float(y)}
      assert x >= 15.9 and x <= w - 15.9 and y >= 15.9 and y <= h - 15.9
    end

    # The padding reaches the fit: a wider one draws the cities closer together.
    wide =
      refixture(
        "maps.map",
        map_site(%{"fit" => "points", "fit_padding" => 120}, [%{"ref" => "maps.points"}])
      )

    xs = fn s -> for [x, _, _] <- circles(s), do: String.to_float(x) end

    assert Enum.max(xs.(svg(value(wide)))) - Enum.min(xs.(svg(value(wide)))) <
             Enum.max(xs.(drawn)) - Enum.min(xs.(drawn))

    # One point: the minimum span keeps a view about it, the point at the plot's center.
    {_fields, rows} = Points.cities()
    one = refixture("maps.map", fixture.site, rows: {"points", Enum.take(rows, 1)})
    [[x, y, _]] = circles(svg(value(one)))
    assert_in_delta String.to_float(x), w / 2, 1
    assert_in_delta String.to_float(y), h / 2, 1

    # Panning writes the box window: the Frame emits "view".
    {:ok, declarations} = Macaw.Component.declarations(Macaw.Frame, fixture.settings)
    assert Macaw.Component.Declarations.emits?(declarations, "view")
    {:ok, fixed} = Catalog.place(%{"ref" => "maps.map", "bind" => %{"pan" => false}}, store())
    {:ok, still} = Macaw.Component.declarations(Macaw.Frame, %{"design" => fixed})
    refute Macaw.Component.Declarations.emits?(still, "view")

    # Nothing of its own: a map alone draws no layer, and a clip on its plot once stacked.
    bare =
      Host.value(%{fixture | settings: %{"design" => alone}},
        context_opts: [size: @size, mode: :socketless]
      )

    refute ((bare.drawing && bare.drawing.svg) || "") =~ "mw-layer"
    assert drawn =~ "clip-path"
  end

  # -- §6.2 maps.tiles ------------------------------------------------------------------------

  # catalogs-tiles-rule
  @tag verifies: ["spec/13-catalogs.md#catalogs-tiles-rule"]
  test "maps.tiles requires a url and an attribution, declares its proxy route, draws beneath every other stacked layer with the attribution, and is refused in a map whose projection isn't tile-aligned",
    do: catalogs_tiles_rule()

  defp catalogs_tiles_rule do
    assert {:error, faults} = Catalog.place(map_site(%{}, [%{"ref" => "maps.tiles"}]), store())

    assert faults == [
             {["stack", 0, "bind", "attribution"], {:unbound, "attribution"}},
             {["stack", 0, "bind", "url"], {:unbound, "url"}}
           ]

    fixture = fixture("maps.tiles")
    {:ok, declarations} = Macaw.Component.declarations(Macaw.Frame, fixture.settings)
    [route] = declarations.proxy_routes
    assert route.name == "tiles"
    assert route.url == Tiles.tile_bind()["url"]

    # Stacked after the points, the tiles still draw beneath them, the attribution over all.
    out = svg(value(fixture))
    {tiles_at, _} = :binary.match(out, "<image")
    {points_at, _} = :binary.match(out, "<circle")
    assert tiles_at < points_at
    assert count(out, ~r/<image [^>]*href="\/macaw\/proxy\/macaw.frame\/tiles\//) > 1
    refute out =~ "tiles.example.org"
    assert out =~ ">© Example tiles</text>"

    # A projection that is not tile-aligned refuses the layer.
    assert {:error, refused} =
             Catalog.place(
               map_site(%{"projection" => "orthographic"}, [
                 %{"ref" => "maps.tiles", "bind" => Tiles.tile_bind()}
               ]),
               store()
             )

    assert [{[:layers, 0, :kind], {:tiles, :projection, _}}] = refused
  end

  # -- §6.3 maps.points -----------------------------------------------------------------------

  # catalogs-points-rule
  @tag verifies: ["spec/13-catalogs.md#catalogs-points-rule"]
  test "maps.points projects each point, drops clipped and malformed ones, sizes by a sqrt scale when size is bound, colors by category with its legend, and a pick writes the point's identity",
    do: catalogs_points_rule()

  defp catalogs_points_rule do
    fixture = fixture("maps.points")
    drawn = value(fixture)
    out = svg(drawn)
    points = circles(layer_group(out, 0))
    assert length(points) == 10

    # Sized through a sqrt scale over [0, auto] onto [radius, max_radius].
    {_fields, rows} = Points.cities()

    radii =
      Map.new(Enum.zip(rows, points), fn {row, [_, _, r]} ->
        {row["population"], String.to_float(r)}
      end)

    assert_in_delta radii[8.9], 20, 0.01
    assert_in_delta radii[2.1], 4 + 16 * :math.sqrt(2.1 / 8.9), 0.01
    assert %Macaw.Draw.Scale.Power{exponent: 0.5} = drawn.drawing.models["main"].scales["size"]

    # Colored by category through points.color, with its legend.
    fills =
      for [c, f] <-
            Regex.scan(~r/data-series="(\w+)"[^>]* fill="([^"]*)"/, layer_group(out, 0),
              capture: :all_but_first
            ),
          into: %{},
          do: {c, f}

    assert map_size(fills) == 5 and length(Enum.uniq(Map.values(fills))) == 5
    legend = hd(Regex.run(~r/<g class="mw-legend".*?<\/g><\/g>/s, out))
    for country <- ~w(UK FR DE ES IT), do: assert(legend =~ ">#{country}<")

    # Unsized and uncolored: one radius and no legend.
    plain =
      refixture("maps.points", map_site(%{"fit" => "points"}, [%{"ref" => "maps.points"}]),
        bindings: %{"points" => %{"longitude" => "lon", "latitude" => "lat"}}
      )

    plain_out = svg(value(plain))
    assert Enum.uniq(for [_, _, r] <- circles(plain_out), do: r) == ["4.0"]
    refute plain_out =~ "mw-legend"

    # Clipped and malformed rows draw nothing: a point behind the globe and one with no
    # latitude.
    behind = %{
      "city" => "Antipode",
      "country" => "UK",
      "lon" => -170.0,
      "lat" => -40.0,
      "population" => 1.0
    }

    broken = %{
      "city" => "Nowhere",
      "country" => "FR",
      "lon" => 3.0,
      "lat" => nil,
      "population" => 1.0
    }

    globe =
      refixture(
        "maps.points",
        map_site(%{"projection" => "orthographic", "rotate" => [-5, -48, 0]}, [
          %{"ref" => "maps.points"}
        ]),
        rows: {"points", rows ++ [behind, broken]}
      )

    assert length(circles(layer_group(svg(value(globe)), 0))) == 10

    # A pick writes the point's identity: the Frame declares the selection, and each
    # point carries its city.
    {:ok, declarations} = Macaw.Component.declarations(Macaw.Frame, fixture.settings)
    assert Map.has_key?(declarations.writes, "selection")
    assert Macaw.Component.Declarations.emits?(declarations, "pick")
    assert out =~ ~s(data-mw-identity="{&quot;city&quot;:&quot;London&quot;}")
  end

  # -- §6.4 maps.hexbin -----------------------------------------------------------------------

  # catalogs-map-hexbin-rule
  @tag verifies: ["spec/13-catalogs.md#catalogs-map-hexbin-rule"]
  test "maps.hexbin bins projected points into pixel hexagons colored by count through a sequential scale and re-bins on a view change",
    do: catalogs_map_hexbin_rule()

  defp catalogs_map_hexbin_rule do
    fixture = fixture("maps.hexbin")
    drawn = value(fixture)
    [layer] = drawn.drawing.layers
    counts = Macaw.Data.Table.column(layer.table, "count")
    {_fields, rows} = Hexbin.sightings()
    assert Enum.sum(counts) == length(rows)

    # Hexagons of the radius in pixels: six vertices, 14 from the center to each.
    out = svg(drawn)
    [d | _] = Regex.run(~r/<path d="([^"]*)" data-row/, out, capture: :all_but_first)
    [x1, y1, _x2, _y2, _x3, _y3, x4, y4 | _] = numbers(d)
    assert count(d, ~r/L/) == 5
    assert_in_delta :math.sqrt((x1 - x4) ** 2 + (y1 - y4) ** 2), 28, 0.01

    # Colored by count through hexbin.color, sequential over [0, the greatest count].
    scale = drawn.drawing.models["main"].scales["hexbin.color"]
    assert %Macaw.Draw.Scale.Color{type: :sequential} = scale
    assert scale.domain == [0, Enum.max(counts)]

    assert length(
             Enum.uniq(
               for [f] <-
                     Regex.scan(~r/data-row="\d+" fill="([^"]*)"/, out, capture: :all_but_first),
                   do: f
             )
           ) > 3

    assert out =~ ">Count</text>"

    # A view change bins again: at another size the cells are others.
    resized = Value.size(drawn, {500, 320})
    assert resized.drawing.svg != out
    [again] = resized.drawing.layers
    cells = Macaw.Data.Table.column(again.table, "path")
    before = Macaw.Data.Table.column(layer.table, "path")
    assert cells != before
  end

  # -- §6.5 maps.density ----------------------------------------------------------------------

  # catalogs-map-density-rule
  @tag verifies: ["spec/13-catalogs.md#catalogs-map-density-rule"]
  test "maps.density draws density rings of the projected points, weighted when bound, colored by level through a sequential scale",
    do: catalogs_map_density_rule()

  defp catalogs_map_density_rule do
    fixture = fixture("maps.density")
    drawn = value(fixture)
    [layer] = drawn.drawing.layers
    levels = Macaw.Data.Table.column(layer.table, "value")
    assert length(levels) > 3 and levels == Enum.sort(levels)
    out = svg(drawn)

    fills =
      for [f] <-
            Regex.scan(~r/<path d="[^"]*" data-row="\d+" fill="([^"]*)"/, out,
              capture: :all_but_first
            ),
          do: f

    assert length(Enum.uniq(fills)) > 3
    assert %{} = drawn.drawing.models["main"].scales["density.color"]

    unweighted = %{
      fixture
      | bindings: %{"points" => %{"longitude" => "lon", "latitude" => "lat"}}
    }

    [plain] = value(unweighted).drawing.layers
    plain_levels = Macaw.Data.Table.column(plain.table, "value")
    assert plain_levels != levels
  end

  # -- §6.6 maps.contour ----------------------------------------------------------------------

  # catalogs-map-contour-rule
  @tag verifies: ["spec/13-catalogs.md#catalogs-map-contour-rule"]
  test "maps.contour computes rings over its grid spanning the bounds as geometries, projects them through the map's projection, and colors each by its threshold",
    do: catalogs_map_contour_rule()

  defp catalogs_map_contour_rule do
    fixture = fixture("maps.contour")
    drawn = value(fixture)
    contour = Enum.find(drawn.drawing.layers, &(&1.layer["id"] == "contour.bands"))
    names = Macaw.Data.Table.names(contour.table)
    assert "geometry" in names and "path" in names

    # Rings in degrees inside the bounds.
    geometries = Macaw.Data.Table.column(contour.table, "geometry")

    coordinates =
      geometries
      |> Enum.flat_map(
        &List.flatten(Map.get(&1, "coordinates") || Map.get(&1, :coordinates) || [])
      )

    {lons, lats} =
      coordinates |> Enum.chunk_every(2) |> Enum.map(&List.to_tuple/1) |> Enum.unzip()

    assert Enum.min(lons) >= 0 and Enum.max(lons) <= 24
    assert Enum.min(lats) >= 42 and Enum.max(lats) <= 54

    # Through the map's projection: another projection draws other paths.
    levels = Macaw.Data.Table.column(contour.table, "value")
    assert length(Enum.uniq(levels)) > 3
    other = refixture("maps.contour", put_in(fixture.site, ["bind", "projection"], "mercator"))
    other_contour = Enum.find(value(other).drawing.layers, &(&1.layer["id"] == "contour.bands"))
    paths = Macaw.Data.Table.column(contour.table, "path")
    other_paths = Macaw.Data.Table.column(other_contour.table, "path")
    assert paths != other_paths

    # Each band colored by its threshold, its legend titled on the right.
    out = svg(drawn)

    group =
      layer_group(out, Enum.find_index(drawn.compiled.layers, &(&1.node.id == "contour.bands")))

    assert length(
             Enum.uniq(
               for [f] <-
                     Regex.scan(~r/data-row="\d+" fill="([^"]*)"/, group, capture: :all_but_first),
                   do: f
             )
           ) ==
             length(Enum.uniq(levels))

    assert out =~ ">Height</text>"
  end

  # -- §6.7 maps.voronoi ----------------------------------------------------------------------

  # catalogs-map-voronoi-rule
  @tag verifies: ["spec/13-catalogs.md#catalogs-map-voronoi-rule"]
  test "maps.voronoi draws each projected point's cell bounded by the plot, optionally filled by category and with the dashed hull, and a pick on a cell writes its point's identity",
    do: catalogs_map_voronoi_rule()

  defp catalogs_map_voronoi_rule do
    fixture = fixture("maps.voronoi")
    out = svg(value(fixture))
    cells = layer_group(out, 0)
    ds = for [d] <- Regex.scan(~r/<path d="([^"]*)"/, cells, capture: :all_but_first), do: d
    assert length(ds) == 10
    {w, h} = @size

    for d <- ds, [x, y] <- Enum.chunk_every(numbers(d), 2) do
      assert x >= -0.01 and x <= w + 0.01 and y >= -0.01 and y <= h + 0.01
    end

    # Filled by category, the hull dashed, and each cell carrying its point's identity.
    assert cells =~ ~s(fill-opacity="0.3")
    assert layer_group(out, 1) =~ ~s(stroke-dasharray="4 3")
    assert cells =~ ~s(data-mw-identity="{&quot;city&quot;:&quot;Paris&quot;}")

    {:ok, declarations} = Macaw.Component.declarations(Macaw.Frame, fixture.settings)
    assert Map.has_key?(declarations.writes, "selection")

    # Unfilled and hull-less by default.
    plain =
      refixture("maps.voronoi", map_site(%{"fit" => "points"}, [%{"ref" => "maps.voronoi"}]))

    plain_out = svg(value(plain))
    assert layer_group(plain_out, 0) =~ ~s(fill="none")
    refute plain_out =~ "stroke-dasharray"
  end
end
