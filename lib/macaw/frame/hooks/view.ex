defmodule Macaw.Frame.Hooks.View do
  @moduledoc """
  The server half of a geographic pan or zoom (spec/03 §8.4, spec/10 §7.6): the `"view"`
  request `FrameZoom` sends at the end of a gesture, answered with the moved view's box.

  The client holds the projection's parameters (`data-mw-projection`), not its inverse, so
  the box is the server's. The request carries the frame's name and the hook's transform of
  the zoom group, `translate(x, y) scale(k)` in the drawing's user units; the plot group
  sits inside it at its offset `o` (the frame's box and margin), so a point `p` of the plot
  is drawn at `k · (p + o) + (x, y)`, which is the projection moved to `scale · k` and
  `k · translate + k · o + (x, y) − o`. The box is that projection's
  (`Macaw.Frame.Events.gesture/3`, `Macaw.Frame.Coordinates.Geographic.box/2`).

  `clamp/1` is the zoom range the hook allows, relative to the drawn view: down to a world
  one 256-pixel tile wide, up to the tiles layer's `max_zoom`, or `2^8` without tiles.
  """

  alias Macaw.Draw.Geo.Projection
  alias Macaw.Frame.Coordinates.Model
  alias Macaw.Frame.Value

  @requests ["view"]
  @tile 256
  @no_tiles 256

  @doc "The requests the Frame declares for a geographic pan or zoom."
  @spec requests() :: [String.t(), ...]
  def requests, do: @requests

  @doc """
  The answer to a `"view"` request and the value unchanged: `%{"box" => %{"west", "south",
  "east", "north"}}`, or `%{"error" => reason}` for a payload that is no transform, a frame
  the drawing doesn't hold or isn't geographic, or a view of no part of the sphere.
  """
  @spec handle(Value.t(), term()) :: {map(), Value.t()}
  def handle(%Value{drawing: %{models: models}} = value, %{} = payload) do
    with {:ok, {frame, k, x, y}} <- transform(payload),
         %Model{projection: %Projection{} = p} = model <- Map.get(models, frame),
         {:ok, scale, translate} <- moved(model, p, k, {x, y}),
         {:ok, %{value: %{box: box}}} <-
           Macaw.Frame.Events.gesture(value, frame, %{
             kind: :view,
             scale: scale,
             translate: translate
           }) do
      {%{"box" => Map.new(box, fn {edge, v} -> {Atom.to_string(edge), v} end)}, value}
    else
      :bad_request -> {%{"error" => "bad_request"}, value}
      _none -> {%{"error" => "no_view"}, value}
    end
  end

  def handle(%Value{} = value, _payload), do: {%{"error" => "bad_request"}, value}

  defp transform(%{"frame" => frame, "k" => k, "x" => x, "y" => y})
       when is_binary(frame) and is_number(k) and k > 0 and is_number(x) and is_number(y),
       do: {:ok, {frame, k, x, y}}

  defp transform(_payload), do: :bad_request

  defp moved(%Model{box: [bx, by | _], margin: margin}, %Projection{} = p, k, {x, y}) do
    {ox, oy} = {bx + margin.left, by + margin.top}
    {tx, ty} = p.translate
    {:ok, p.scale * k, {k * tx + k * ox + x - ox, k * ty + k * oy + y - oy}}
  end

  defp moved(_model, _p, _k, _t), do: :error

  @doc """
  The answer to a `"locate"` request (spec/01 §5.3, macaw_frame#164) and the value
  unchanged: the position under a chart point `{frame, x, y}` (the drawing's user units, as
  the tooltip hook reads a click) inverted through the frame's projection,
  `%{"at" => [lon, lat]}` in degrees rounded to 1e-6; `%{"error" => "off_sphere"}` for a
  point outside the plot or the sphere, `"bad_request"` for any other payload.
  """
  @spec locate(Value.t(), term()) :: {map(), Value.t()}
  def locate(%Value{drawing: %{models: models}} = value, %{"frame" => frame, "x" => x, "y" => y})
      when is_binary(frame) and is_number(x) and is_number(y) do
    with %Model{name: :geographic, box: [bx, by | _], margin: margin, plot: plot} = model <-
           Map.get(models, frame),
         {px, py} = {x - bx - margin.left, y - by - margin.top},
         true <- px >= 0 and py >= 0 and px <= plot.width and py <= plot.height,
         {:ok, {lon, lat}} <- Macaw.Frame.Coordinates.Geographic.invert(model, {px, py}) do
      {%{"at" => [Float.round(lon * 1.0, 6), Float.round(lat * 1.0, 6)]}, value}
    else
      _none -> {%{"error" => "off_sphere"}, value}
    end
  end

  def locate(%Value{} = value, _payload), do: {%{"error" => "bad_request"}, value}

  @doc """
  The zoom range `FrameZoom` allows on a geographic frame, `{min, max}` relative to the
  drawn view: the world stays at least one tile wide (`2π · scale · k ≥ 256`), and the
  tiles' zoom stays at most `max_zoom` (`2π · scale · k ≤ 256 · 2^max_zoom`), `max_zoom`
  `nil` without tiles, where the view may grow `2^8` times.

      iex> {lo, hi} = Macaw.Frame.Hooks.View.clamp(%{scale: 256 / (2 * :math.pi()), max_zoom: 3})
      iex> {Float.round(lo, 6), Float.round(hi, 6)}
      {1.0, 8.0}
  """
  @spec clamp(%{scale: number(), max_zoom: non_neg_integer() | nil}) :: {float(), float()}
  def clamp(%{scale: scale, max_zoom: max_zoom}) when is_number(scale) and scale > 0 do
    world = 2 * :math.pi() * scale
    lo = @tile / world

    hi =
      if is_integer(max_zoom), do: @tile * :math.pow(2, max_zoom) / world, else: @no_tiles * 1.0

    {min(lo, 1.0) * 1.0, max(hi, 1.0) * 1.0}
  end
end
