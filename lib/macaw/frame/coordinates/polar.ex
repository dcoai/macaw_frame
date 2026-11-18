defmodule Macaw.Frame.Coordinates.Polar do
  @moduledoc """
  The polar model (spec/03 §7): `angle` and `r` as position scales, `color` and any other
  declared scale. Its grid, layers and polar axes sit in a group translated to the plot's
  center; `R = min(w, h) / 2` is the outer radius.

  - **The angle** (§7.2): `angle`'s range is a sweep from a start, `[start, start + sweep]`
    in radians clockwise from 12 o'clock (`start: 0`, `sweep: 360` degrees); a zero or
    over-full sweep is `{:sweep, value}`. A categorical angle widens its range by half a
    step at each end so band centers span the sweep.
  - **Furniture** (§7.3): an axis on `angle` is an arc at its `radius` (a circle on a full
    turn) with ticks outward and spokes as its grid; on `r` a spoke by `side` or `at` with
    ticks across and arcs as its grid; every coordinate rounded to six decimals with
    negative zero folded; a zero-radius ring not drawn.
  - **The bend** (§7.4, `bend/2`): a layer laid out as in cartesian (`x` through `angle`,
    `y` through `r`) is bent about the center; over a categorical angle straight segments
    are chords. Polar-native kinds and paths are not bent (their kind declares it).
  - **The ring rule** (§7.5): an `r` range of `:ring` (or `%{ring: inner}`) resolves to
    `[inner, min(w, h) / 2 − (4 + dr + t + 4)]` for the frame's outward labels, an `inner`
    under 1 a share of that outer radius.
  - **Hit-testing, writes and summary** (§7.6): `invert/2` from `atan2` and the distance
    from the center; a pick writes `selection`, never `window`; its group's `.item` key.

  Copied from visualize's `Visualize.Chart.Frame` (`:polar`), its polar furniture and
  `Visualize.Chart.Mark.Bend`.
  """

  @behaviour Macaw.Frame.Coordinates

  alias Macaw.Draw.{Axis, Scale, Text}
  alias Macaw.Draw.IR.{Element, Path}
  alias Macaw.Draw.Scale.Band
  alias Macaw.Frame.{Furniture, Labels, Scales, Writes}
  alias Macaw.Frame.Furniture.Legend
  alias Macaw.Frame.Coordinates.{Cartesian, Common, Model}
  alias Macaw.Frame.Coordinates.Polar.Bend
  alias Macaw.Layers.Names

  @margin %{top: 20, right: 20, bottom: 30, left: 40}
  @x ~w(x x0 x1)
  @y ~w(y y0 y1 median inner_lo inner_hi outer_lo outer_hi q1 q3 lo hi open high low close)
  @turn 2 * :math.pi()
  @inverting [Scale.Linear, Scale.Time, Scale.Log, Scale.Power, Scale.Symlog]

  @impl true
  def name, do: :polar

  @impl true
  def keys, do: []

  @impl true
  def validate(frame, context) when is_map(frame) and is_map(context) do
    path = Map.get(context, :path, [])

    sweep =
      with %{} = scales <- Map.get(frame, :scales),
           {:ok, %{} = node} <- Names.fetch(scales, "angle"),
           sweep when is_number(sweep) <- Map.get(node, :sweep),
           true <- sweep == 0 or abs(sweep) > 360 do
        [{path ++ [:scales, "angle", :sweep], {:sweep, sweep}}]
      else
        _fine -> []
      end

    Scales.check(frame, path) ++ sweep
  end

  def validate(_frame, _context), do: []

  # -- scales (§2.2, §2.4, §7.2, §7.5) -----------------------------------------------------

  @impl true
  def channel_scale(channel, _kind, _frame) when channel in @x, do: "angle"
  def channel_scale(channel, _kind, _frame) when channel in @y, do: "r"
  def channel_scale(channel, kind, frame), do: Cartesian.table(channel, kind, frame)

  @impl true
  def auto_range("angle", node, _plot) do
    start = number(Map.get(node, :start), 0)
    sweep = number(Map.get(node, :sweep), 360)
    a0 = start * :math.pi() / 180
    a1 = (start + sweep) * :math.pi() / 180

    case {Map.get(node, :kind), Map.get(node, :domain)} do
      {:band, [_ | _] = domain} -> {:ok, categorical(a0, a1, length(domain))}
      _continuous -> {:ok, [a0, a1]}
    end
  end

  def auto_range("r", node, plot) do
    outer = min(plot.width, plot.height) / 2

    case Map.get(node, :range, :auto) do
      :ring -> {:ok, [0, outer - Map.get(plot, :ring, 0)]}
      %{ring: inner} -> {:ok, ring(number(inner, 0), outer - Map.get(plot, :ring, 0))}
      _auto -> {:ok, [0, outer]}
    end
  end

  def auto_range(name, _node, _plot) when name in ["x_offset", "y_offset"], do: {:ok, :band}
  def auto_range(_name, _node, _plot), do: :none

  # A ring's inner radius: under 1 a share of the ring's outer radius, as a catalog ring
  # states its radii with no size (spec/03 §7.5, spec/13 §3); else pixels.
  defp ring(inner, outer) when inner >= 0 and inner < 1, do: [inner * outer, outer]
  defp ring(inner, outer), do: [inner, outer]

  # Band centers span the sweep (§7.2, visualize #393): on a full turn the step is
  # `sweep / n` and the ring closes; on a partial sweep `sweep / (n − 1)`, ends inclusive.
  defp categorical(a0, a1, n) do
    sweep = a1 - a0

    if abs(sweep) >= @turn - 1.0e-9 do
      step = sweep / n
      [a0 - step / 2, a1 - step / 2]
    else
      step = sweep / max(1, n - 1)
      [a0 - step / 2, a1 + step / 2]
    end
  end

  defp number(n, _default) when is_number(n), do: n
  defp number(_n, default), do: default

  @impl true
  def realize(frame, inputs, opts) when is_map(frame) and is_map(inputs) and is_list(opts),
    do: Common.realize(__MODULE__, frame, inputs, opts, @margin, &prepare(frame, &1))

  def realize(frame, inputs, opts),
    do: Common.realize(__MODULE__, frame, inputs, opts, @margin, &{:ok, &1})

  # The ring rule's reach (§7.5): 4, the outward label's `dr`, the longest label any outward
  # label of the frame draws at its font size, and 4; none without outward labels.
  defp prepare(_frame, ctx) do
    layers = ctx.inputs |> Map.get(:layers, []) |> List.wrap() |> Enum.filter(&is_map/1)
    size = font_size(ctx.opts)
    measure = Macaw.Frame.Text.measure(ctx.opts, Common.theme(ctx.opts))

    reaches =
      for %{label: %{anchor: anchor} = label} = layer <- layers,
          anchor in [:outward, "outward"] do
        longest =
          layer
          |> texts(label)
          |> Enum.map(&Text.width(&1, size, measure))
          |> Enum.max(fn -> 0 end)

        4 + number(Map.get(label, :dr), 0) + longest + 4
      end

    {:ok, %{scale_plot: Map.put(ctx.plot, :ring, Enum.max(reaches, fn -> 0 end))}}
  end

  defp font_size(opts) do
    case Furniture.style("label", theme: Common.theme(opts), mode: :literal) do
      %{font_size: n} when is_number(n) -> n
      _none -> Common.theme(opts).label_size
    end
  end

  # Every text an inline label draws: its literal parts and each row's field holes, read by
  # column.
  defp texts(layer, label) do
    case Macaw.Frame.Text.parse(Map.get(label, :text, "")) do
      {:ok, parts} ->
        table = Map.get(layer, :table)
        rows = if is_struct(table, Macaw.Data.Table), do: Macaw.Data.Table.size(table), else: 0
        columns = for {:field, f} <- parts, into: %{}, do: {f, Scales.column(table, f)}

        if map_size(columns) == 0 do
          [Enum.map_join(parts, "", &literal/1)]
        else
          for i <- 0..(rows - 1)//1 do
            Enum.map_join(parts, "", fn
              {:field, f} -> columns |> Map.get(f, []) |> Enum.at(i) |> written()
              part -> literal(part)
            end)
          end
        end

      _bad ->
        []
    end
  end

  defp literal(text) when is_binary(text), do: text
  defp literal(_hole), do: ""

  defp written(nil), do: ""
  defp written(value), do: Axis.default_label(value)

  # -- placement (§7.4) --------------------------------------------------------------------

  @impl true
  def context(%Model{plot: plot}),
    do: %{frame: %{width: plot.width, height: plot.height, center: [0, 0]}}

  @impl true
  def place(%Model{scales: scales, plot: plot}, {a, r}) do
    with %{} = angle <- Map.get(scales, "angle"),
         %{} = radius <- Map.get(scales, "r"),
         pa when is_number(pa) <- Scale.apply(angle, a),
         pr when is_number(pr) <- Scale.apply(radius, r) do
      pa = if is_struct(angle, Band), do: pa + Band.bandwidth(angle) / 2, else: pa
      {bx, by} = Bend.point({pa, pr})
      {Bend.crisp(plot.width / 2 + bx), Bend.crisp(plot.height / 2 + by)}
    else
      _unplaced -> nil
    end
  end

  def place(_model, _point), do: nil

  @impl true
  def bend(%Model{scales: scales}, %Element{} = element),
    do: Bend.bend(element, chords: is_struct(Map.get(scales, "angle"), Band))

  def bend(_model, element), do: element

  @impl true
  def clip(%Model{plot: %{width: w, height: h}}), do: {:rect, -w / 2, -h / 2, w, h}

  # -- furniture (§7.3) --------------------------------------------------------------------

  @impl true
  def furniture(%Model{} = model, opts) when is_list(opts) do
    {polar, other} =
      model
      |> Furniture.axis_nodes()
      |> Enum.with_index()
      |> Enum.split_with(fn {node, _i} -> Names.name(Map.get(node, :scale)) in ["angle", "r"] end)

    with {:ok, axes} <- polar_axes(model, polar, opts),
         {:ok, outer} <-
           Furniture.cartesian(
             model,
             Keyword.merge(opts, axes: Enum.map(other, &elem(&1, 0)), parts: true)
           ) do
      lines = Enum.flat_map(axes, fn {node, axis} -> grid(model, node, axis) end)
      grid = if lines == [], do: [], else: [Furniture.grid_group(lines, opts)]

      parts = %{
        grid: grid,
        axes: Enum.map(axes, fn {node, axis} -> draw(model, node, axis, opts) end),
        outer: outer.grid ++ outer.axes,
        legend: Legend.generate(model, opts),
        labels: Labels.generate(model, opts),
        origin: {model.plot.width / 2, model.plot.height / 2}
      }

      Furniture.finish(parts, opts)
    end
  end

  def furniture(_model, _opts), do: {:error, [{[:model], {:type, :model}}]}

  defp polar_axes(model, indexed, opts) do
    results =
      for {node, i} <- indexed do
        length = length_of(model, node)
        Furniture.axis(model, node, Keyword.merge(opts, index: i, length: length, run: run(node)))
      end

    case for({:error, faults} <- results, do: faults) |> List.flatten() do
      [] ->
        {:ok, Enum.zip(Enum.map(indexed, &elem(&1, 0)), for({:ok, axis} <- results, do: axis))}

      faults ->
        {:error, faults}
    end
  end

  defp length_of(model, node) do
    case Names.name(Map.get(node, :scale)) do
      "angle" ->
        {a0, a1} = sweep(model)
        radius(model, node) * abs(a1 - a0)

      _r ->
        {r0, r1} = radii(model)
        r1 - r0
    end
  end

  defp run(node) do
    case Names.name(Map.get(node, :scale)) do
      "angle" ->
        :bottom

      _r ->
        {ux, uy} = direction(node)
        if abs(uy) > abs(ux), do: :left, else: :bottom
    end
  end

  defp outer(model), do: min(model.plot.width, model.plot.height) / 2

  defp sweep(%Model{scales: scales}) do
    case Map.get(scales, "angle") do
      %{range: [a0, a1]} when is_number(a0) and is_number(a1) -> {a0, a1}
      _none -> {0, @turn}
    end
  end

  defp radii(%Model{scales: scales} = model) do
    case Map.get(scales, "r") do
      %{range: [r0, r1]} when is_number(r0) and is_number(r1) -> {min(r0, r1), max(r0, r1)}
      _none -> {0, outer(model)}
    end
  end

  defp radius(model, node) do
    case Map.get(node, :radius) do
      nil -> outer(model)
      fraction when is_number(fraction) and fraction <= 1 -> outer(model) * fraction
      units when is_number(units) -> units
      _other -> outer(model)
    end
  end

  defp unit(angle), do: {Bend.crisp(:math.sin(angle)), Bend.crisp(-:math.cos(angle))}

  defp direction(node) do
    case Map.get(node, :at) do
      degrees when is_number(degrees) -> unit(degrees * :math.pi() / 180)
      _side -> side(Map.get(node, :side))
    end
  end

  defp side(side) when side in [:top, "top"], do: {0, -1}
  defp side(side) when side in [:right, "right"], do: {1, 0}
  defp side(side) when side in [:bottom, "bottom"], do: {0, 1}
  defp side(_left), do: {-1, 0}

  defp full_turn?(a0, a1), do: abs(a1 - a0) >= @turn - 1.0e-9

  defp arc(r, a0, a1, style) do
    if full_turn?(a0, a1) do
      Element.new(:circle, attrs: %{cx: 0, cy: 0, r: r}, style: style)
    else
      {x0, y0} = unit(a0)
      {x1, y1} = unit(a1)
      large = if abs(a1 - a0) > :math.pi(), do: 1, else: 0
      sweep = if a1 > a0, do: 1, else: 0

      Path.new()
      |> Path.move_to(Bend.crisp(r * x0), Bend.crisp(r * y0))
      |> Path.arc_to(r, r, 0, large, sweep, Bend.crisp(r * x1), Bend.crisp(r * y1))
      |> Element.path(style)
    end
  end

  # The grid of a polar axis (§7.3): spokes over the radius band for `angle`, arcs over the
  # sweep for `r`, a ring of zero radius not drawn.
  defp grid(model, node, axis) do
    if Map.get(node, :grid) == true do
      case Names.name(Map.get(node, :scale)) do
        "angle" ->
          {r0, r1} = radii(model)

          for v <- Furniture.tick_values(axis), a = Axis.tick_position(axis, v), is_number(a) do
            {ux, uy} = unit(a)

            Element.line(
              Bend.crisp(r0 * ux),
              Bend.crisp(r0 * uy),
              Bend.crisp(r1 * ux),
              Bend.crisp(r1 * uy)
            )
          end

        _r ->
          {a0, a1} = sweep(model)

          for v <- Furniture.tick_values(axis),
              p = Scale.apply(axis.scale, v),
              is_number(p),
              r = Bend.crisp(p),
              r > 0,
              do: arc(r, a0, a1, %{fill: :none})
      end
    else
      []
    end
  end

  defp draw(model, node, axis, opts) do
    style = Furniture.style(Map.get(node, :style, "axis"), opts)

    stroke =
      style |> Map.take(Furniture.stroke_keys()) |> Map.put_new(:stroke, color(opts, "axis"))

    fill = style |> Map.take(Furniture.text_keys()) |> Map.put_new(:fill, color(opts, "text"))
    name = Names.name(Map.get(node, :scale))
    anchor = if name == "angle", do: :middle, else: spoke_anchor(direction(node))

    {domain, ticks} =
      if name == "angle",
        do: ring(model, node, axis, stroke, fill),
        else: spoke(model, node, axis, stroke, fill)

    Element.group([domain | ticks],
      style:
        Map.merge(%{fill: :none, text_anchor: anchor}, Map.take(style, Furniture.group_keys())),
      attrs: %{class: "mw-axis mw-axis-#{name}", aria_hidden: "true"}
    )
  end

  defp color(opts, slot) do
    case Macaw.Layers.Theme.resolve(Common.theme(opts), slot, Keyword.get(opts, :mode, :css)) do
      {:ok, color} -> color
      _error -> :none
    end
  end

  defp ring(model, node, axis, stroke, fill) do
    r = radius(model, node)
    {a0, a1} = sweep(model)
    inner = axis.tick_size_inner
    pad = axis.tick_padding

    ticks =
      for v <- Furniture.tick_values(axis), a = Axis.tick_position(axis, v), is_number(a) do
        {ux, uy} = unit(a)
        c = &Bend.crisp/1

        line =
          Element.line(c.(r * ux), c.(r * uy), c.((r + inner) * ux), c.((r + inner) * uy), stroke)

        label =
          tick_text(
            axis,
            v,
            c.((r + inner + pad) * ux),
            c.((r + inner + pad) * uy),
            "0.32em",
            fill
          )

        Element.group([line, label], attrs: %{class: "tick"})
      end

    {arc(r, a0, a1, stroke), ticks}
  end

  defp spoke(model, node, axis, stroke, fill) do
    {r0, r1} = radii(model)
    {ux, uy} = direction(node)
    {px, py} = {-uy, ux}
    inner = axis.tick_size_inner
    pad = axis.tick_padding
    c = &Bend.crisp/1

    ticks =
      for v <- Furniture.tick_values(axis), p = Scale.apply(axis.scale, v), is_number(p) do
        d = c.(p)

        line =
          Element.line(
            c.(d * ux),
            c.(d * uy),
            c.(d * ux + inner * px),
            c.(d * uy + inner * py),
            stroke
          )

        label =
          tick_text(
            axis,
            v,
            c.(d * ux + (inner + pad) * px),
            c.(d * uy + (inner + pad) * py),
            spoke_dy({px, py}),
            fill
          )

        Element.group([line, label], attrs: %{class: "tick"})
      end

    {Element.line(c.(r0 * ux), c.(r0 * uy), c.(r1 * ux), c.(r1 * uy), stroke), ticks}
  end

  defp spoke_anchor({ux, uy}) do
    case {-uy, ux} do
      {px, _} when px > 0 -> :start
      {px, _} when px < 0 -> :end
      _vertical -> :middle
    end
  end

  defp spoke_dy({_px, py}) when py > 0, do: "0.71em"
  defp spoke_dy({_px, py}) when py < 0, do: "0em"
  defp spoke_dy(_perpendicular), do: "0.32em"

  defp tick_text(axis, value, x, y, dy, fill),
    do: Element.text(Furniture.written(axis.tick_format, value), x: x, y: y, dy: dy, style: fill)

  # -- hit-testing, writes and summary (§7.6) ----------------------------------------------

  @impl true
  def invert(%Model{scales: %{"angle" => %as{} = angle, "r" => %rs{} = r}, plot: plot}, {px, py})
      when as in @inverting and rs in @inverting and is_number(px) and is_number(py) do
    dx = px - plot.width / 2
    dy = py - plot.height / 2
    a = :math.atan2(dx, -dy)
    distance = :math.sqrt(dx * dx + dy * dy)
    {a0, a1} = {Enum.min(angle.range), Enum.max(angle.range)}

    a =
      Enum.find(
        [a, a + @turn, a - @turn, a + 2 * @turn],
        a,
        &(&1 >= a0 - 1.0e-9 and &1 <= a1 + 1.0e-9)
      )

    case {Scale.invert(angle, a), Scale.invert(r, distance)} do
      {va, vr} when va != nil and vr != nil -> {:ok, {va, vr}}
      _outside -> :none
    end
  end

  def invert(_model, _pixel), do: :none

  @impl true
  def writes(%Model{} = model), do: Writes.selection(model)

  @impl true
  def local(%Model{sync: group}), do: Writes.keys(group, [:item])

  @impl true
  def gesture(%Model{} = model, %{kind: :pick} = gesture), do: Writes.pick(model, gesture)
  def gesture(_model, _gesture), do: :none

  @impl true
  def summary(%Model{layers: layers, scales: scales}) do
    kinds = Enum.map(layers, &Names.name(Map.get(&1, :kind)))
    inner? = match?(%{range: [r0, _]} when is_number(r0) and r0 > 0, Map.get(scales, "r"))

    kind =
      cond do
        "needle" in kinds -> "gauge"
        "arc" in kinds and inner? -> "donut chart"
        "arc" in kinds -> "pie chart"
        "rose" in kinds -> "rose chart"
        "rect" in kinds -> "radial bar chart"
        Enum.any?(kinds, &(&1 in ["line", "area"])) -> "radar chart"
        true -> "polar chart"
      end

    axes =
      for {name, scale} <- Enum.sort(scales),
          name in ["angle", "r"],
          do: %{scale: name, kind: Scale.kind(scale), range: Map.get(scale, :domain)}

    %{kind: kind, axes: axes}
  end
end
