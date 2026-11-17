defmodule Macaw.Frame.Layers.Flow do
  @moduledoc """
  The `flow` kind (spec/04 §5.3): a map's flow per row, an arc from its origin to its
  destination, new in the second cut.

  | Channel | Role, family | Types | |
  |---|---|---|---|
  | `x0`, `y0` | position: the origin, projected | number | req |
  | `x1`, `y1` | position: the destination, projected | number | req |
  | `value` | size (the stroke's width, pixels) | number | |
  | `series` | series | category, text, number | |

  Options: `great_circle` (`false`), `curvature` (`0.25`, the arc's bow as a share of its
  length), `width` (`2`, the width without a `value`). Parts: `stroke`. Paint: `stroke`
  (`fill: none`). Not bent. In a geographic frame its ends are the `projection` step's
  pixels; in a cartesian one its scales'. One path per row, its stroke's width the
  `value` (through the frame's `size` scale when it declares one, a `sqrt` scale for
  `maps.flows`) or `width`: a quadratic arc bowed to the left of its direction, or with
  `great_circle` the geodesic between the two ends sampled before projecting, each end
  read back through the frame's projection, broken where the projection clips it. A flow
  with an end the projection cannot read back is drawn as an arc. Anchor: the
  destination. Budget: `w`. Summary: "flow map", extremes over `value`.
  """

  use Macaw.Frame.Layer

  alias Macaw.Data.Operations.Option
  alias Macaw.Draw.Geo.Projection
  alias Macaw.Draw.IR.{Element, Path}
  alias Macaw.Frame.Layer.{Channel, Draw, Read, Summary}

  # The geodesic's samples, its two ends included.
  @samples 33

  @impl true
  def name, do: :flow

  @impl true
  def channels do
    end_point = [required: true, types: [:number]]

    [
      Channel.new("x0", [family: "x"] ++ end_point),
      Channel.new("y0", [family: "y"] ++ end_point),
      Channel.new("x1", [family: "x"] ++ end_point),
      Channel.new("y1", [family: "y"] ++ end_point),
      Channel.new("value", role: :size, family: "size", types: [:number]),
      Channel.new("series", role: :series)
    ]
  end

  @impl true
  def options,
    do: [
      {"great_circle",
       %Option{type: :boolean, default: false, doc: "follow the geodesic before projecting"}},
      {"curvature", %Option{type: {:number, -1, 1}, default: 0.25, doc: "the arc's bow"}},
      {"width", %Option{type: :positive, default: 2, doc: "the width without a value"}}
    ]

  @impl true
  def models, do: [:geographic, :cartesian]

  @impl true
  def paint, do: :stroke

  @impl true
  def bend?, do: false

  @impl true
  def summary(layer, table, model) do
    value = if Map.has_key?(layer["channels"] || %{}, "value"), do: "value"
    Summary.of(layer, table, model, "flow map", value, ["x0", "y0", "x1", "y1"], where: "x0")
  end

  @impl true
  def draw(%{} = layer, %Macaw.Data.Table{} = table, model) do
    ctx = Draw.context(layer, table, model)
    read = Read.pixels(layer, table, model)
    options = layer["options"] || %{}
    width = number(options["width"], 2)
    bow = number(options["curvature"], 0.25)
    projection = if options["great_circle"] == true, do: projection(model)
    ends = ["x0", "y0", "x1", "y1"]

    children =
      for {i, x0, y0, x1, y1, value, s} <- Read.zip(read, ends ++ ["value", "series"], ends) do
        path = geodesic(projection, {x0, y0}, {x1, y1}) || arc({x0, y0}, {x1, y1}, bow)
        w = if is_number(value), do: abs(value), else: width

        %{
          element: Element.path(path, %{stroke_width: w}),
          row: i,
          series: s,
          anchor: {x1, y1}
        }
      end

    Draw.group(ctx, children)
  end

  def draw(_layer, _table, _model), do: {:error, [{[], {:type, :layer}}]}

  defp projection(%{projection: %Projection{} = projection}), do: projection
  defp projection(_model), do: nil

  # A quadratic arc from `a` to `b`, its control point `bow` of its length to the left.
  defp arc({x0, y0}, {x1, y1}, bow) do
    {dx, dy} = {x1 - x0, y1 - y0}
    {cx, cy} = {(x0 + x1) / 2 - bow * dy, (y0 + y1) / 2 + bow * dx}
    Path.new() |> Path.move_to(x0, y0) |> Path.quad_to(cx, cy, x1, y1)
  end

  # The geodesic between two projected ends, read back through the projection, sampled
  # and projected again; `nil` without a projection or an end it cannot read back.
  defp geodesic(nil, _a, _b), do: nil

  defp geodesic(projection, {x0, y0}, {x1, y1}) do
    with {lon0, lat0} when is_number(lon0) and is_number(lat0) <-
           Projection.invert(projection, x0, y0),
         {lon1, lat1} when is_number(lon1) and is_number(lat1) <-
           Projection.invert(projection, x1, y1) do
      at = interpolator({lon0, lat0}, {lon1, lat1})

      points =
        for k <- 0..(@samples - 1) do
          {lon, lat} = at.(k / (@samples - 1))

          case Projection.project(projection, lon, lat) do
            {x, y} when is_number(x) and is_number(y) -> {x, y}
            _clipped -> nil
          end
        end

      traced(points)
    else
      _none -> nil
    end
  end

  # The points as a path, broken at every clipped one; `nil` when none is placed.
  defp traced(points) do
    {commands, _pen} =
      Enum.reduce(points, {[], :up}, fn
        nil, {commands, _pen} -> {commands, :up}
        {x, y}, {commands, :up} -> {[{:M, x, y} | commands], :down}
        {x, y}, {commands, :down} -> {[{:L, x, y} | commands], :down}
      end)

    case commands do
      [] -> nil
      _drawn -> Path.from_commands(Enum.reverse(commands))
    end
  end

  # The great circle through two points in degrees, at a share `t` of the way (d3's
  # `geoInterpolate`): the spherical linear interpolation of their unit vectors.
  defp interpolator({lon0, lat0}, {lon1, lat1}) do
    [x0, y0, x1, y1] = Enum.map([lon0, lat0, lon1, lat1], &(&1 * :math.pi() / 180))
    {cy0, sy0, cy1, sy1} = {:math.cos(y0), :math.sin(y0), :math.cos(y1), :math.sin(y1)}
    {kx0, ky0} = {cy0 * :math.cos(x0), cy0 * :math.sin(x0)}
    {kx1, ky1} = {cy1 * :math.cos(x1), cy1 * :math.sin(x1)}
    h = haversin(y1 - y0) + cy0 * cy1 * haversin(x1 - x0)
    d = 2 * :math.asin(:math.sqrt(min(max(h, 0.0), 1.0)))
    k = :math.sin(d)

    if k == 0 do
      fn _t -> {lon0, lat0} end
    else
      fn t ->
        b = :math.sin(t * d) / k
        a = :math.sin(d - t * d) / k
        {x, y, z} = {a * kx0 + b * kx1, a * ky0 + b * ky1, a * sy0 + b * sy1}

        {:math.atan2(y, x) * 180 / :math.pi(),
         :math.atan2(z, :math.sqrt(x * x + y * y)) * 180 / :math.pi()}
      end
    end
  end

  defp haversin(x), do: :math.pow(:math.sin(x / 2), 2)

  defp number(n, _default) when is_number(n), do: n
  defp number(_n, default), do: default
end
