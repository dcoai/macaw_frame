defmodule Macaw.Frame.Coordinates.Geographic do
  @moduledoc """
  The geographic model (spec/03 §8): a projection and a view. It owns no position scales:
  positions come from the `projection` spatial step, which reads the model's projection
  through its context. It owns `color` and any other non-position scale.

  - **What it owns** (§8.1): `projection` (`type`, required, one of
    `Macaw.Draw.Geo.Projection`'s types; `scale`, `translate`, `center`, `rotate`,
    `parallels`, `clip_angle`; `translate` the plot's center by default) and `fit`.
  - **Clipping is the view's** (§8.2): a row the projection clips keeps its place with
    `nil` positions, so inference and the summary read every row.
  - **The fit** (§8.3): `scale` and `translate` set to the plot inset by `padding` over
    the points of a slot's rows before any step, by `fields` (`[longitude, latitude]`) or
    `field` (a GeoJSON geometry), `min_span` meters widening coincident points; re-run on
    every delivery to the slot and on `size`.
  - **The view and the box window** (§8.4): the option `view:` (a box, the Frame's bound
    state) is the view a realization shows; a finished pan or zoom emits `"view"` with the
    box enclosing the plot's corners and edge midpoints inverted through the projection;
    it writes `window` only over a `:point` window field; a view of empty space emits
    nothing.
  - **Tiles alignment** (§8.5): a `tiles` layer needs a Mercator, `center` latitude 0,
    no tilt or roll, else `{:tiles, :projection, what}` at the layer's `kind`.
  - **Hit-testing, writes and summary** (§8.6): `invert/2` through the projection's
    inverse, `data-mw-projection` for the client (`attrs/1`), the summary "map" with the
    view's box.

  Copied from visualize's `Visualize.Chart.Frame` (`:geo`) over `Macaw.Draw.Geo.Projection`
  and `Macaw.Draw.Geo.Tiles`.
  """

  @behaviour Macaw.Frame.Coordinates

  alias Macaw.Data.Operations.Option
  alias Macaw.Draw.Geo.{Projection, Tiles}
  alias Macaw.Draw.IR.Path
  alias Macaw.Frame.{Furniture, Labels, Scales, Writes}
  alias Macaw.Frame.Furniture.Legend
  alias Macaw.Frame.Coordinates.{Cartesian, Common, Model}
  alias Macaw.Base.Names

  @margin %{top: 0, right: 0, bottom: 0, left: 0}
  @positions ~w(x x0 x1 y y0 y1 median inner_lo inner_hi outer_lo outer_hi inner outer q1 q3 lo hi open high low close)
  @position_scales ~w(x y angle r)

  @impl true
  def name, do: :geographic

  @impl true
  def keys do
    [
      {"projection", %Option{type: :term, required: true, doc: "the projection node"}},
      {"fit", %Option{type: :term, doc: "the view fitted to a slot's points"}}
    ]
  end

  @impl true
  def validate(frame, context) when is_map(frame) and is_map(context) do
    path = Map.get(context, :path, [])

    Scales.check(frame, path) ++
      projection_faults(Map.get(frame, :projection), path ++ [:projection]) ++
      fit_faults(Map.get(frame, :fit), path ++ [:fit]) ++
      axis_faults(frame, path) ++ tiles_faults(frame, context)
  end

  def validate(_frame, _context), do: []

  # A projection whose type is a variable is typed once the variable is resolved.
  defp projection_faults(%{type: %Macaw.Layers.Var{}}, _path), do: []

  defp projection_faults(%{type: type}, path) do
    case Projection.new(type, []) do
      {:ok, _projection} ->
        []

      {:error, faults} ->
        for {[:type | rest], reason} <- faults, do: {path ++ [:type | rest], reason}
    end
  end

  defp projection_faults(_node, _path), do: []

  # One of `fields` and `field` (§8.3).
  defp fit_faults(%{} = fit, path) when not is_struct(fit) do
    case {Map.has_key?(fit, :fields), Map.has_key?(fit, :field)} do
      {false, false} -> [{path, {:required, "fields"}}]
      {true, true} -> [{path ++ [:field], {:invalid_for, :fit}}]
      _one -> []
    end
  end

  defp fit_faults(_fit, _path), do: []

  # An axis on a position scale has nothing to measure here (§3.2).
  defp axis_faults(frame, path) do
    for {node, i} <- frame |> Map.get(:axes, []) |> List.wrap() |> Enum.with_index(),
        is_map(node),
        Names.name(Map.get(node, :scale)) in @position_scales,
        do: {path ++ [:axes, i], {:axis, :model, "geographic"}}
  end

  # A tiles layer under a frame that is not tile-aligned (§8.5).
  defp tiles_faults(frame, %{design: %{layers: layers} = design, path: [:frames, name | _]})
       when is_list(layers) do
    with {:ok, projection} <- built(Map.get(frame, :projection), %{width: 600, height: 400}),
         {:error, what} <- Tiles.aligned(projection) do
      only? = design |> Map.get(:frames, %{}) |> map_size() == 1

      for {layer, i} <- Enum.with_index(layers),
          is_map(layer),
          Names.name(Map.get(layer, :kind)) == "tiles",
          only? or Names.same?(Map.get(layer, :frame), name),
          do: {[:layers, i, :kind], {:tiles, :projection, what}}
    else
      _aligned -> []
    end
  end

  defp tiles_faults(_frame, _context), do: []

  # -- scales (§2.2) -----------------------------------------------------------------------

  @impl true
  def channel_scale(channel, _kind, _frame) when channel in @positions, do: :pixels
  def channel_scale(channel, _kind, _frame) when channel in ["angle", "start", "end"], do: :pixels
  def channel_scale("value", kind, _frame) when kind in ["rose", :rose], do: :pixels
  def channel_scale(channel, kind, frame), do: Cartesian.table(channel, kind, frame)

  @impl true
  def auto_range(_name, _node, _plot), do: :none

  # -- realization (§8.1, §8.3) ------------------------------------------------------------

  @impl true
  def realize(frame, inputs, opts) when is_map(frame) and is_map(inputs) and is_list(opts),
    do: Common.realize(__MODULE__, frame, inputs, opts, @margin, &prepare(frame, &1))

  def realize(frame, inputs, opts),
    do: Common.realize(__MODULE__, frame, inputs, opts, @margin, &{:ok, &1})

  defp prepare(frame, ctx) do
    path = ctx.path ++ [:projection]

    case built(Map.get(frame, :projection), ctx.plot) do
      {:ok, projection} ->
        {projection, reads} = fit(projection, Map.get(frame, :fit), ctx)

        {:ok,
         %{
           fields: %{projection: viewed(projection, Keyword.get(ctx.opts, :view), ctx.plot)},
           reads: reads
         }}

      {:error, faults} ->
        {:error, for({p, r} <- faults, do: {path ++ p, r})}
    end
  end

  # The view the Frame's bound state holds (§8.4): the server's next realization shows it,
  # never the hook's transform.
  defp viewed(projection, %{west: _, south: _, east: _, north: _} = box, plot) do
    case Macaw.Draw.Geo.Viewport.fit_box(projection, {plot.width, plot.height}, box) do
      %Projection{} = moved -> moved
      _refused -> projection
    end
  end

  defp viewed(projection, _none, _plot), do: projection

  @doc false
  # The projection a node describes over a plot, `translate` its center by default.
  @spec built(term(), map()) :: {:ok, Projection.t()} | {:error, list()}
  def built(%{type: type} = node, plot) do
    opts =
      for key <- [:scale, :translate, :center, :rotate, :parallels, :clip_angle],
          value = Map.get(node, key),
          value != nil,
          do: {key, pair(value)}

    opts = Keyword.put_new(opts, :translate, {plot.width / 2, plot.height / 2})
    Projection.new(type, opts)
  end

  def built(_node, _plot), do: {:error, [{[:type], :required}]}

  defp pair([a, b]), do: {a, b}
  defp pair([a, b, c]), do: {a, b, c}
  defp pair(value), do: value

  # The view fitted to a slot's points before any step (§8.3); the slot it reads.
  defp fit(projection, %{slot: slot} = node, ctx) do
    slot = Names.name(slot)

    slots =
      ctx.inputs |> Map.get(:slots, %{}) |> then(&if(is_map(&1), do: Names.keys(&1), else: %{}))

    pad = number(Map.get(node, :padding))
    span = number(Map.get(node, :min_span))

    points =
      case Map.get(slots, slot) do
        %{table: table} -> fit_points(table, node)
        _undelivered -> []
      end

    box = [[0, 0], [ctx.plot.width, ctx.plot.height]]

    case points do
      [] -> {projection, [slot]}
      points -> {Projection.fit(projection, box, points, padding: pad, min_span: span), [slot]}
    end
  end

  defp fit(projection, _node, _ctx), do: {projection, []}

  defp number(n) when is_number(n) and n >= 0, do: n
  defp number(_n), do: 0

  defp fit_points(table, %{fields: [lon, lat]}) do
    Enum.zip(whole(table, lon), whole(table, lat))
    |> Enum.filter(fn {a, b} -> is_number(a) and is_number(b) end)
  end

  defp fit_points(table, %{field: field}),
    do: table |> Scales.column(field) |> Enum.flat_map(&positions/1)

  defp fit_points(_table, _node), do: []

  # A column read whole, `nil`s kept, so two columns' rows pair up.
  defp whole(%Macaw.Data.Table{} = table, field) do
    case Enum.find(Macaw.Data.Table.names(table), &Names.same?(&1, field)) do
      nil -> []
      name -> Macaw.Frame.Columns.read(table, name)
    end
  end

  defp whole(_table, _field), do: []

  # Every position of a GeoJSON value at any depth (visualize `positions/1`).
  defp positions([lon, lat | _]) when is_number(lon) and is_number(lat), do: [{lon, lat}]
  defp positions(list) when is_list(list), do: Enum.flat_map(list, &positions/1)

  defp positions(%{} = geo) when not is_struct(geo) do
    keys = [
      {"coordinates", :coordinates},
      {"geometries", :geometries},
      {"geometry", :geometry},
      {"features", :features}
    ]

    Enum.flat_map(keys, fn {string, atom} ->
      positions(Map.get(geo, string) || Map.get(geo, atom))
    end)
  end

  defp positions(_other), do: []

  # -- placement ---------------------------------------------------------------------------

  @impl true
  def context(%Model{plot: plot, projection: projection}),
    do: %{
      frame: %{width: plot.width, height: plot.height, center: [plot.width / 2, plot.height / 2]},
      projection: projection
    }

  @impl true
  def place(%Model{projection: %Projection{} = p}, {lon, lat})
      when is_number(lon) and is_number(lat) do
    case Projection.project(p, lon, lat) do
      {x, y} -> {x, y}
      _clipped -> nil
    end
  end

  def place(_model, _point), do: nil

  @impl true
  def bend(_model, element), do: element

  @impl true
  def furniture(%Model{} = model, opts) when is_list(opts) do
    axes =
      model
      |> Furniture.axis_nodes()
      |> Enum.reject(&(Names.name(Map.get(&1, :scale)) in @position_scales))

    with {:ok, parts} <- Furniture.cartesian(model, Keyword.merge(opts, axes: axes, parts: true)) do
      Furniture.finish(
        %{
          parts
          | grid: [],
            legend: Legend.generate(model, opts),
            labels: Labels.generate(model, opts)
        },
        opts
      )
    end
  end

  def furniture(_model, _opts), do: {:error, [{[:model], {:type, :model}}]}

  @impl true
  def clip(%Model{plot: plot}), do: {:rect, 0, 0, plot.width, plot.height}

  # -- hit-testing, the view and writes (§8.4, §8.6) ---------------------------------------

  @impl true
  def invert(%Model{projection: %Projection{} = p}, {px, py})
      when is_number(px) and is_number(py) do
    case Projection.invert(p, px, py) do
      {lon, lat} when is_number(lon) and is_number(lat) ->
        if inside?(p, lon, lat, px, py), do: {:ok, {lon, lat}}, else: :none

      _off_the_sphere ->
        :none
    end
  end

  def invert(_model, _pixel), do: :none

  @doc """
  The Frame's `view` setting read as a box (spec/01 §2.1, §8.4): `{:ok, %{west, south,
  east, north}}` from a box or the `"view"` event's value `%{box: box}`, string or atom
  keys, numbers in degrees; `{:ok, nil}` for `nil`; `:error` for any other term.

      iex> Macaw.Frame.Coordinates.Geographic.view_box(%{"box" => %{"west" => -10, "south" => 40, "east" => 5, "north" => 52}})
      {:ok, %{west: -10, south: 40, east: 5, north: 52}}
      iex> Macaw.Frame.Coordinates.Geographic.view_box(nil)
      {:ok, nil}
      iex> Macaw.Frame.Coordinates.Geographic.view_box(%{"west" => "far"})
      :error
  """
  @spec view_box(term()) :: {:ok, map() | nil} | :error
  def view_box(nil), do: {:ok, nil}

  def view_box(%{} = view) when not is_struct(view) do
    case Enum.find(view, fn {key, _v} -> to_string(key) == "box" end) do
      {_key, %{} = box} -> edges(box)
      nil -> edges(view)
      _other -> :error
    end
  end

  def view_box(_view), do: :error

  defp edges(box) do
    found =
      for edge <- [:west, :south, :east, :north],
          {key, value} <- box,
          to_string(key) == Atom.to_string(edge),
          is_number(value),
          into: %{},
          do: {edge, value}

    if map_size(found) == 4, do: {:ok, found}, else: :error
  end

  # A pixel off the sphere inverts to a point that does not project back to it.
  defp inside?(p, lon, lat, px, py) do
    case Projection.project(p, lon, lat) do
      {x, y} -> abs(x - px) < 0.5 and abs(y - py) < 0.5
      _clipped -> false
    end
  end

  @doc """
  The box a view shows (§8.4): the plot's four corners and its edge midpoints inverted
  through the projection, the box `%{west, south, east, north}` enclosing them, latitudes
  clamped to ±90 and `west` east of `east` when it crosses the antimeridian. When a corner
  or midpoint is off the sphere it contributes nothing, and the box is the finer sample of
  `Macaw.Draw.Geo.Viewport.box/2`, which finds a globe smaller than the plot; `:none` when
  nothing of the sphere is in view.
  """
  @spec box(term(), term()) :: {:ok, map()} | :none
  def box(%Projection{} = p, %{width: w, height: h}) do
    pixels = for x <- [0, w / 2, w], y <- [0, h / 2, h], {x, y} != {w / 2, h / 2}, do: {x, y}
    {lambda, _phi, _gamma} = p.rotate

    points =
      for {px, py} <- pixels,
          {lon, lat} <- [Projection.invert(p, px, py)],
          is_number(lon) and is_number(lat),
          inside?(p, lon, lat, px, py),
          do: {relative(lon + lambda, px, w), max(-90.0, min(90.0, lat))}

    cond do
      length(points) == length(pixels) -> {:ok, enclose(points, lambda)}
      true -> sampled(p, w, h)
    end
  end

  def box(_projection, _plot), do: :none

  # A view whose corners or midpoints leave the sphere (a globe smaller than the plot) is
  # boxed from the finer grid of `Macaw.Draw.Geo.Viewport.box/2`, which keeps every pixel
  # on the sphere; a view of empty space has none.
  defp sampled(p, w, h) do
    case Macaw.Draw.Geo.Viewport.box(p, {w, h}) do
      {:ok, box} -> {:ok, box}
      _empty -> :none
    end
  end

  # A longitude relative to the view's central meridian, in `[−180, 180]`: the right edge's
  # antimeridian is +180, so the view's longitudes run west to east across the plot.
  defp relative(rel, px, w) do
    case normalize(rel) do
      edge when edge == -180 and px == w -> 180
      rel -> rel
    end
  end

  # The box of the view's longitudes, back from the central meridian: `west` east of `east`
  # when it crosses the antimeridian, the whole circle when it spans one.
  defp enclose(points, lambda) do
    {rels, lats} = Enum.unzip(points)
    {lo, hi} = Enum.min_max(rels)

    {west, east} =
      if hi - lo >= 360 - 1.0e-9,
        do: {-180, 180},
        else: {edge(lo - lambda, :west), edge(hi - lambda, :east)}

    %{west: west, south: Enum.min(lats), east: east, north: Enum.max(lats)}
  end

  defp edge(lon, side) do
    case normalize(lon) do
      -180 when side == :east -> 180
      edge when edge == -180.0 and side == :east -> 180.0
      edge -> edge
    end
  end

  defp normalize(lon) when lon > 180, do: normalize(lon - 360)
  defp normalize(lon) when lon < -180, do: normalize(lon + 360)
  defp normalize(lon), do: lon

  @impl true
  def writes(%Model{} = model) do
    pan? = Map.get(Map.get(model.writes_from, :interaction, %{}), :pan) == true

    window =
      if pan? and Map.get(model.writes_from, :window) == :point,
        do: %{"window" => :window},
        else: %{}

    Map.merge(Writes.selection(model), window)
  end

  @impl true
  def local(%Model{sync: group}), do: Writes.keys(group, [:item, :view])

  @doc """
  A finished pan or zoom (§8.4): the gesture's `scale` and `translate`, the moved view,
  set on the model's projection; the `"view"` event's box is that view's.
  """
  @impl true
  def gesture(%Model{} = model, %{kind: :pick} = gesture), do: Writes.pick(model, gesture)

  def gesture(%Model{projection: %Projection{} = p} = model, %{kind: kind} = gesture)
      when kind in [:view, :pan, :zoom] do
    with {:ok, moved} <- moved(p, gesture),
         {:ok, box} <- box(moved, model.plot) do
      Writes.view(model, gesture, box)
    else
      _empty -> :none
    end
  end

  def gesture(_model, _gesture), do: :none

  defp moved(p, gesture) do
    opts =
      for key <- [:scale, :translate, :rotate],
          value = Map.get(gesture, key),
          value != nil,
          do: {key, pair(value)}

    current = [
      scale: p.scale,
      translate: p.translate,
      center: p.center,
      rotate: p.rotate,
      clip_angle: p.clip_angle,
      parallels: p.parallels
    ]

    Projection.new(p.type, Keyword.merge(current, opts))
  end

  @doc """
  The projection's parameters as the client reads them (§8.6): `data-mw-projection`, its
  type and numbers, `type,scale,tx,ty,cx,cy,λ,φ,γ,clip,p1,p2` (`clip` `-` for none).
  """
  @spec attrs(term()) :: %{String.t() => String.t()}
  def attrs(%Model{projection: %Projection{} = p}) do
    {tx, ty} = p.translate
    {cx, cy} = p.center
    {l, ph, g} = p.rotate
    {p1, p2} = p.parallels
    clip = if p.clip_angle, do: p.clip_angle, else: "-"
    numbers = [p.scale, tx, ty, cx, cy, l, ph, g, clip, p1, p2]

    %{
      "data-mw-projection" =>
        Enum.map_join([Atom.to_string(p.type) | numbers], ",", &Path.format_number/1)
    }
  end

  def attrs(_model), do: %{}

  @impl true
  def summary(%Model{projection: projection, plot: plot}) do
    case box(projection, plot) do
      {:ok, box} -> %{kind: "map", box: box}
      :none -> %{kind: "map", box: nil}
    end
  end
end
