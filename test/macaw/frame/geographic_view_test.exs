defmodule Macaw.Frame.GeographicViewTest do
  # A geographic frame's pan and zoom (spec/03 §8.4, spec/10 §7.6, macaw_frame#163): the
  # Frame's bound view, the view request the hook asks the moved box with, and the hook's
  # wrapper.
  use ExUnit.Case, async: true

  alias Macaw.Component
  alias Macaw.Frame.Coordinates.Geographic
  alias Macaw.Frame.Test.Host
  alias Macaw.Frame.Value

  @dir "priv/static/macaw_frame"

  defp tile_zoom(html) do
    Regex.scan(~r/z=(\d+)"/, html)
    |> Enum.map(fn [_, z] -> String.to_integer(z) end)
    |> Enum.uniq()
  end

  # coords-geographic-view-bound
  @tag verifies: ["spec/03-coordinates.md#coords-geographic-view-bound"]
  test "a bound view box realizes the moved projection and a nil view the fit; a view request's transform answers the moved view's box, and an error for an unknown frame; the tiles' zoom follows the bound view; pan on a geographic frame declares view and reset and the view request, and writes FrameZoom with the projection and its clamp; a view of another shape is a fault at settings view",
    do: coords_geographic_view_bound()

  defp coords_geographic_view_bound do
    fixture = Host.fixture("maps.tiles")
    value = Host.value(fixture)
    model = value.drawing.models["main"]
    {:ok, fitted} = Geographic.box(model.projection, model.plot)

    # A quarter of the fitted view, about its center, bound as the event's value carries it.
    {cx, cy} = {(fitted.west + fitted.east) / 2, (fitted.south + fitted.north) / 2}
    {dx, dy} = {(fitted.east - fitted.west) / 8, (fitted.north - fitted.south) / 8}
    box = %{"west" => cx - dx, "south" => cy - dy, "east" => cx + dx, "north" => cy + dy}

    moved = Value.bound(value, "view", %{"box" => box})
    assert moved.faults == value.faults
    assert moved.drawing.models["main"].projection.scale > model.projection.scale * 3

    # The tiles are covered again at the moved projection's zoom.
    [z0] = tile_zoom(Host.render(value, fixture))
    [z1 | _] = tile_zoom(Host.render(moved, fixture))
    assert z1 > z0

    # nil is the fit again.
    back = Value.bound(moved, "view", nil)
    assert back.drawing.models["main"].projection == model.projection

    # A view request: the hook's transform of the zoom group answers the moved view's box,
    # which is the box a bound view of it shows; an unknown frame is an error.
    {%{"box" => answered}, ^value} =
      Value.request(value, {"view", %{"frame" => "main", "k" => 2, "x" => -200, "y" => -100}})

    assert answered["east"] - answered["west"] < fitted.east - fitted.west
    assert answered["north"] - answered["south"] < fitted.north - fitted.south

    assert {%{"error" => "no_view"}, _} =
             Value.request(value, {"view", %{"frame" => "nope", "k" => 1, "x" => 0, "y" => 0}})

    assert {%{"error" => "bad_request"}, _} = Value.request(value, {"view", %{"k" => -1}})

    # The declarations: the view request, and view and reset events.
    {:ok, declarations} = Component.declarations(Macaw.Frame, fixture.settings)
    assert "view" in declarations.requests
    assert "view" in declarations.events and "reset" in declarations.events

    # The wrapper: the projection, the frame's name and the tiles' clamp.
    html = Host.render(value, fixture)
    [zoom] = Regex.run(~r/<div[^>]*phx-hook="FrameZoom"[^>]*>/, html)
    assert zoom =~ ~s(data-mw-frame="main")
    assert zoom =~ ~r/data-mw-projection="mercator,/
    [lo, hi] = Regex.run(~r/data-mw-zoom="([^"]+)"/, zoom) |> List.last() |> String.split(",")
    {lo, hi} = {String.to_float(lo), String.to_float(hi)}
    assert lo <= 1.0 and hi > 1.0

    # A view of another shape is a fault at its setting, the drawing kept.
    faulted = Value.bound(value, "view", %{"west" => "far"})
    assert {["settings", "view"], {:type, :box}} in faulted.faults
    assert faulted.drawing == value.drawing
  end

  # components-events-locate
  @tag verifies: ["spec/01-components.md#components-events-locate"]
  test "locate on a geographic frame declares the locate event and request and writes data-mw-locate on the tooltip hook; the request answers the clicked position through the projection, rounded to 1e-6, and off_sphere outside the plot; locate on a cartesian frame is a fault at the key; the hook requests on a click and emits the answer as lon and lat pairs with the hit identity",
    do: components_events_locate()

  defp locates(fixture) do
    update_in(fixture, [:settings, "design"], fn design ->
      Map.update(design, :interaction, %{locate: true}, &Map.put(&1, :locate, true))
    end)
  end

  defp components_events_locate do
    fixture = locates(Host.fixture("maps.points"))
    {:ok, declarations} = Component.declarations(Macaw.Frame, fixture.settings)
    assert "locate" in declarations.events and "locate" in declarations.requests

    value = Host.value(fixture)
    html = Host.render(value, fixture)
    assert html =~ ~r/phx-hook="FrameTooltip"[^>]*data-mw-locate="main"/

    # The plot's center, in the drawing's user units, is the projection's inverse of it.
    model = value.drawing.models["main"]
    [bx, by | _] = model.box
    {w, h} = {model.plot.width, model.plot.height}
    x = bx + model.margin.left + w / 2
    y = by + model.margin.top + h / 2
    {:ok, {lon, lat}} = Geographic.invert(model, {w / 2, h / 2})

    assert {%{"at" => [alon, alat]}, ^value} =
             Value.request(value, {"locate", %{"frame" => "main", "x" => x, "y" => y}})

    assert {alon, alat} == {Float.round(lon * 1.0, 6), Float.round(lat * 1.0, 6)}

    assert {%{"error" => "off_sphere"}, _} =
             Value.request(value, {"locate", %{"frame" => "main", "x" => -5, "y" => y}})

    assert {%{"error" => "bad_request"}, _} = Value.request(value, {"locate", %{"x" => 1}})

    # A cartesian frame can't locate.
    line = locates(Host.fixture("line"))
    assert {:error, faults} = Component.declarations(Macaw.Frame, line.settings)

    assert Enum.any?(faults, fn {path, reason} ->
             List.last(path) == :locate and reason == {:locate, :model, "cartesian"}
           end)

    # The hook: a click's chart point in the request, the answer emitted as pairs.
    source = File.read!(Path.join(@dir, "tooltip.js"))
    assert source =~ "requestDeclared(this, 'locate', { frame, x: at.x, y: at.y })"
    assert source =~ "onAnswer(this, 'locate'"
    assert source =~ "[['lon', answer.at[0]], ['lat', answer.at[1]]]"
  end

  # rendering-hooks-zoom-geographic
  @tag verifies: ["spec/10-rendering.md#rendering-hooks-zoom-geographic"]
  test "a geographic frame with pan writes one FrameZoom wrapper carrying its projection, its name and the tiles' clamp, and its declarations list the view request and the view and reset events; the hook requests view at a gesture's end and emits the answer's box, and resets its transform when the projection changes",
    do: rendering_hooks_zoom_geographic()

  defp rendering_hooks_zoom_geographic do
    fixture = Host.fixture("maps.points")
    html = Host.render(Host.value(fixture), fixture)
    assert [_one] = Regex.scan(~r/phx-hook="FrameZoom"/, html)

    assert html =~ ~r/phx-hook="FrameZoom"[^>]*data-mw-projection=/ or
             html =~ ~r/data-mw-projection=[^>]*phx-hook="FrameZoom"/

    {:ok, declarations} = Component.declarations(Macaw.Frame, fixture.settings)
    assert "view" in declarations.requests and "reset" in declarations.events

    source = File.read!(Path.join(@dir, "zoom.js"))
    assert source =~ "requestDeclared(this, 'view', { frame, k: t.k, x: t.x, y: t.y })"
    assert source =~ "onAnswer(this, 'view'"
    assert source =~ "emitDeclared(this, 'view', { value: { box: answer.box } })"
    assert source =~ "projection !== this.projection"
  end
end
