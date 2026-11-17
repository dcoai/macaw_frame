defmodule Macaw.Frame.Coordinates.Cartesian do
  @moduledoc """
  The cartesian model (spec/03 §6): position scales `x` and `y`, their offsets, `color`
  and any other scale its axes and layers name. The default model, and the one a
  Sparkline uses.

  - **Placement** (§6.2): `place/2` is `{x(a), y(b)}`; through a band a position channel
    lands at the band's center, an edge channel `x0` at its start and `x1` at its end, an
    offset inside it (`position/4`). A reading a scale cannot place places nothing. The
    default margin is `%{top: 20, right: 20, bottom: 30, left: 40}`.
  - **The viewport** (§6.3): `viewport: %{scale: s, span: n}` makes `s` a streaming window,
    its domain `[hi − n, hi]` on each delivery, `hi` the newest reading of the channels
    naming it, given through `domains` so nothing infers it (a time span in seconds).
  - **Brush, zoom and pan** (§6.4): a brush and a zoom over a `linear` or `time` `x`; a
    moving brush travels only as `<group>.brush`; a finished one emits `"brush"`, a band
    under five pixels nothing and one under a pixel a pick (spec/05 §6.1); a zoom or pan
    emits `"zoom"` only when it needs more detail; a double-click `"reset"`.
  - **Hit-testing and summary** (§6.5): items by the hit index, the crosshair's nearest
    datum per series by `x` (`nearest/2` over `series/2`), and the summary "chart" with
    each axis's title, kind and extent.

  Copied from visualize's `Visualize.Chart.Frame` (`:cartesian`) and
  `Visualize.Chart.Compiled.Window` (the viewport).
  """

  @behaviour Macaw.Frame.Coordinates

  alias Macaw.Data.Operations.Option
  alias Macaw.Data.Table
  alias Macaw.Data.Table.Chunk
  alias Macaw.Draw.Scale
  alias Macaw.Draw.Scale.Band
  alias Macaw.Frame.{Furniture, Scales, Writes}
  alias Macaw.Frame.Coordinates.{Common, Model}
  alias Macaw.Layers.Names

  @margin %{top: 20, right: 20, bottom: 30, left: 40}
  @x ~w(x x0 x1)
  @y ~w(y y0 y1 median inner_lo inner_hi outer_lo outer_hi)
  @inverting [Scale.Linear, Scale.Time, Scale.Log, Scale.Power, Scale.Symlog]

  @impl true
  def name, do: :cartesian

  @impl true
  def keys, do: [{"viewport", %Option{type: :term, doc: "a streaming window: %{scale, span}"}}]

  @doc "The margin a cartesian frame draws with when it gives none (§6.2)."
  @spec margin() :: map()
  def margin, do: @margin

  @impl true
  def validate(frame, context) when is_map(frame) and is_map(context) do
    path = Map.get(context, :path, [])
    Scales.check(frame, path) ++ viewport(frame, path)
  end

  def validate(_frame, _context), do: []

  # A viewport names a declared continuous scale (§6.3).
  defp viewport(%{viewport: %{scale: scale}} = frame, path) do
    case frame
         |> Map.get(:scales, %{})
         |> then(&if(is_map(&1), do: Names.fetch(&1, scale), else: :error)) do
      {:ok, %{kind: kind}} when kind in [:linear, :time, :log, :power, :sqrt, :symlog] -> []
      _undeclared_or_discrete -> [{path ++ [:viewport], {:viewport, :scale}}]
    end
  end

  defp viewport(%{viewport: _other}, path), do: [{path ++ [:viewport], {:viewport, :scale}}]
  defp viewport(_frame, _path), do: []

  # -- scales (§2.2, §2.4) -----------------------------------------------------------------

  @impl true
  def channel_scale(channel, kind, frame), do: table(channel, kind, frame)

  @doc false
  # The channel table of the cartesian column of §2.2, which facet over cartesian shares.
  @spec table(term(), term(), term()) :: String.t() | :pixels
  def table(channel, _kind, _frame) when channel in @x, do: "x"
  def table(channel, _kind, _frame) when channel in @y, do: "y"

  def table(channel, _kind, frame) when channel in ["angle", "start", "end"],
    do: declared(frame, "angle")

  def table(channel, _kind, _frame) when channel in ["inner", "outer"], do: "r"
  def table("value", kind, _frame) when kind in ["rose", :rose], do: "r"
  def table("value", kind, _frame) when kind in ["rect", :rect], do: "color"

  def table("value", kind, frame) when kind in ["symbol", "circle", :symbol, :circle],
    do: declared(frame, "size")

  def table("series", _kind, _frame), do: "color"
  def table(_channel, _kind, _frame), do: :pixels

  @doc false
  # A family read only when the frame declares it, else pixels (or radians).
  @spec declared(term(), String.t()) :: String.t() | :pixels
  def declared(frame, name) when is_map(frame) do
    case Map.get(frame, :scales) do
      %{} = scales -> if match?({:ok, _}, Names.fetch(scales, name)), do: name, else: :pixels
      _none -> :pixels
    end
  end

  def declared(_frame, _name), do: :pixels

  @impl true
  def auto_range("x", _node, plot), do: {:ok, [0, plot.width]}

  def auto_range("y", node, plot) do
    if Map.get(node, :kind) in [:band, :ordinal],
      do: {:ok, [0, plot.height]},
      else: {:ok, [plot.height, 0]}
  end

  def auto_range(name, _node, _plot) when name in ["x_offset", "y_offset"], do: {:ok, :band}
  def auto_range(_name, _node, _plot), do: :none

  # -- realization (§6.3) ------------------------------------------------------------------

  @impl true
  def realize(frame, inputs, opts) when is_map(frame) and is_map(inputs) and is_list(opts),
    do: Common.realize(__MODULE__, frame, inputs, opts, @margin, &prepare(frame, &1))

  def realize(frame, inputs, opts),
    do: Common.realize(__MODULE__, frame, inputs, opts, @margin, &{:ok, &1})

  defp prepare(%{viewport: %{scale: scale, span: span}} = frame, ctx) when is_number(span) do
    name = Names.name(scale)
    layers = ctx.inputs |> Map.get(:layers, []) |> List.wrap() |> Enum.filter(&is_map/1)

    with {:ok, nodes} <- Scales.nodes(frame, Map.get(ctx.inputs, :design), ctx.path) do
      reads =
        for {^name, _l, _c, _r} = read <- Scales.reads(__MODULE__, frame, layers, nodes), do: read

      slots =
        for {_s, layer, _c, _r} <- reads,
            slot = Map.get(layer, :slot),
            is_binary(slot),
            uniq: true,
            do: slot

      case newest(reads) do
        nil -> {:ok, %{reads: slots}}
        hi -> {:ok, %{reads: slots, domains: %{name => [back(hi, span), hi]}}}
      end
    end
  end

  defp prepare(_frame, _ctx), do: {:ok, %{}}

  # The newest reading of the channels naming the viewport's scale, read by column, chunk
  # by chunk: a `:time` column's instants compared as integers and the first greatest read
  # as one value, so no time is built a row (visualize #1032, D-265).
  defp newest(reads) do
    reads
    |> Enum.flat_map(fn {_s, layer, _c, reading} -> greatest(reading, Map.get(layer, :table)) end)
    |> Enum.max_by(&units/1, fn -> nil end)
  end

  defp greatest({:field, field}, table), do: greatest(field, table)

  defp greatest(field, %Table{} = table) when is_binary(field) do
    case Enum.find(Table.names(table), &Names.same?(&1, field)) do
      nil ->
        []

      name ->
        type = Table.column_type(table, name)

        # A table sorted by the field holds its newest reading last (spec/05 §8.2): the
        # last chunk with a reading answers, and no other is read.
        if Table.sorted(table) == name do
          table
          |> Table.chunks()
          |> Enum.reverse()
          |> Enum.find_value([], fn view -> nonempty(chunk_greatest(view, name, type)) end)
        else
          table |> Table.chunks() |> Enum.flat_map(&chunk_greatest(&1, name, type))
        end
    end
  end

  defp greatest(_reading, _table), do: []

  defp nonempty([]), do: nil
  defp nonempty(found), do: found

  defp chunk_greatest({chunk, first, count}, name, :time) do
    case chunk |> Chunk.instants(name, first, count) |> top(0, nil) do
      nil -> []
      {_us, at} -> [Chunk.at(chunk, name, first + at)]
    end
  end

  defp chunk_greatest({chunk, first, count}, name, _type) do
    case chunk |> Chunk.values(name, first, count) |> top(0, nil) do
      nil -> []
      {value, _at} -> [value]
    end
  end

  # The first greatest number of a list and its index, `nil` skipped.
  defp top([], _i, acc), do: acc
  defp top([v | rest], i, nil) when is_number(v), do: top(rest, i + 1, {v, i})

  defp top([v | rest], i, {best, _at}) when is_number(v) and v > best,
    do: top(rest, i + 1, {v, i})

  defp top([_v | rest], i, acc), do: top(rest, i + 1, acc)

  defp units(%DateTime{} = t), do: DateTime.to_unix(t, :microsecond)
  defp units(n) when is_number(n), do: n
  defp units(_other), do: :not_a_number

  defp back(%DateTime{} = hi, span) when is_integer(span), do: DateTime.add(hi, -span, :second)
  defp back(%DateTime{} = hi, span), do: DateTime.add(hi, -round(span * 1_000_000), :microsecond)
  defp back(hi, span) when is_number(hi), do: hi - span

  # -- placement (§6.2) --------------------------------------------------------------------

  @impl true
  def context(%Model{plot: plot}),
    do: %{
      frame: %{width: plot.width, height: plot.height, center: [plot.width / 2, plot.height / 2]}
    }

  @impl true
  def place(%Model{} = model, {a, b}) do
    with x when is_number(x) <- position(model, "x", a),
         y when is_number(y) <- position(model, "y", b),
         do: {x, y},
         else: (_ -> nil)
  end

  def place(_model, _point), do: nil

  @doc """
  One channel's reading in plot pixels (§6.2): through its family's scale, a band's
  center for a position channel, its start for `x0`/`y0` and its end for `x1`/`y1`; with
  an `offset` reading the inner band added inside it. `nil` for a reading the scale
  cannot place.
  """
  @spec position(Model.t(), String.t(), term(), term()) :: number() | nil
  def position(%Model{scales: scales}, channel, value, offset \\ nil) do
    family = if channel in @x, do: "x", else: "y"

    with %{} = scale <- Map.get(scales, family),
         p when is_number(p) <- Scale.apply(scale, value) do
      case {Map.get(scales, family <> "_offset"), offset} do
        {%Band{} = band, offset} when offset != nil ->
          case Scale.apply(band, offset) do
            q when is_number(q) -> p + q + edge(band, channel)
            nil -> nil
          end

        _none ->
          p + edge(scale, channel)
      end
    else
      _unplaced -> nil
    end
  end

  defp edge(%Band{}, channel) when channel in ["x0", "y0"], do: 0
  defp edge(%Band{} = band, channel) when channel in ["x1", "y1"], do: Band.bandwidth(band)
  defp edge(%Band{} = band, _channel), do: Band.bandwidth(band) / 2
  defp edge(_scale, _channel), do: 0

  @impl true
  def bend(_model, element), do: element

  @impl true
  def furniture(%Model{} = model, opts) when is_list(opts), do: Furniture.cartesian(model, opts)
  def furniture(_model, _opts), do: {:error, [{[:model], {:type, :model}}]}

  @impl true
  def clip(%Model{plot: plot}), do: {:rect, 0, 0, plot.width, plot.height}

  # -- hit-testing (§4.3, §6.5) ------------------------------------------------------------

  @impl true
  def invert(%Model{scales: scales}, {px, py}) when is_number(px) and is_number(py) do
    with {:ok, a} <- inverted(Map.get(scales, "x"), px),
         {:ok, b} <- inverted(Map.get(scales, "y"), py),
         true <- a != nil or b != nil do
      {:ok, {a, b}}
    else
      _none -> :none
    end
  end

  def invert(_model, _pixel), do: :none

  # A declared continuous scale inverts; an undeclared one reads `nil`; any other none.
  defp inverted(nil, _pixel), do: {:ok, nil}

  defp inverted(%struct{} = scale, pixel) when struct in @inverting do
    case Scale.invert(scale, pixel) do
      nil -> :none
      value -> {:ok, value}
    end
  end

  defp inverted(_scale, _pixel), do: :none

  @doc """
  The data arrays the Frame writes for the crosshair (§6.5): each series' `x` values and
  `y` values in domain units, from the layers' tables read by column, by the `series`
  reading (`"default"` for a layer with none).
  """
  @spec series(Model.t(), map()) :: %{term() => %{x: list(), y: list()}}
  def series(%Model{}, inputs) when is_map(inputs) do
    inputs
    |> Map.get(:layers, [])
    |> List.wrap()
    |> Enum.filter(&is_map/1)
    |> Enum.reduce(%{}, fn layer, acc ->
      channels = Map.get(layer, :channels, %{})
      table = Map.get(layer, :table)
      xs = column(table, Map.get(channels, "x"))
      ys = column(table, Map.get(channels, "y"))
      keys = column(table, Map.get(channels, "series"))
      keys = if keys == [], do: List.duplicate("default", length(xs)), else: keys

      [keys, xs, ys]
      |> Enum.zip()
      |> Enum.reduce(acc, fn {k, x, y}, acc ->
        Map.update(acc, k, %{x: [x], y: [y]}, &%{x: [x | &1.x], y: [y | &1.y]})
      end)
    end)
    |> Map.new(fn {k, %{x: xs, y: ys}} -> {k, %{x: Enum.reverse(xs), y: Enum.reverse(ys)}} end)
  end

  defp column(%Macaw.Data.Table{} = table, {:field, f}), do: column(table, f)

  defp column(%Macaw.Data.Table{} = table, f) when is_binary(f) do
    names = Macaw.Data.Table.names(table)
    name = Enum.find(names, &Names.same?(&1, f))
    if name, do: Macaw.Frame.Columns.read(table, name), else: []
  end

  defp column(_table, _reading), do: []

  @doc """
  The crosshair's nearest datum per series by `x` (§6.5): for each series of `series/2`,
  `{x, y}` of the reading whose `x` is nearest the value, `nil` dropped.
  """
  @spec nearest(map(), term()) :: %{term() => {term(), term()}}
  def nearest(series, value) when is_map(series) do
    for {key, %{x: xs, y: ys}} <- series,
        pairs = Enum.zip(xs, ys) |> Enum.reject(fn {x, _y} -> x == nil end),
        pairs != [],
        into: %{},
        do: {key, Enum.min_by(pairs, fn {x, _y} -> abs(units(x) - units(value)) end)}
  end

  def nearest(_series, _value), do: %{}

  # -- writes (§5, §6.4) -------------------------------------------------------------------

  @impl true
  def writes(%Model{} = model) do
    interaction = Map.get(model.writes_from, :interaction, %{})
    windowed? = Map.get(interaction, :brush) == :x or Map.get(interaction, :zoom) == :x

    window =
      if windowed? and Writes.domain_type(Map.get(model.scales, "x")) != nil and
           Map.get(model.writes_from, :window) != :point,
         do: %{"window" => :window},
         else: %{}

    Map.merge(Writes.selection(model), window)
  end

  @impl true
  def local(%Model{sync: group, scales: scales}) do
    case Writes.domain_type(Map.get(scales, "x")) do
      nil -> Writes.keys(group, [:item])
      type -> Writes.keys(group, [{:value, type}, :brush, :item])
    end
  end

  # The narrowest band a finished brush keeps, in pixels (spec/05 §6.1).
  @kept 5

  @impl true
  def gesture(%Model{} = model, %{kind: kind} = gesture)
      when kind in [:brush, :zoom, :pan, :reset, :pick] do
    x = Map.get(model.scales, "x")
    inverts? = Writes.domain_type(x) != nil

    cond do
      kind == :pick -> Writes.pick(model, gesture)
      kind == :reset and inverts? -> Writes.reset(model, gesture)
      kind == :brush and inverts? and narrower?(x, gesture, 1) -> Writes.pick(model, gesture)
      # A band too small to keep is a click on the plot: it must not throw away a window
      # a person chose (spec/05 §6.1).
      kind == :brush and inverts? and narrower?(x, gesture, @kept) -> :none
      kind == :brush and inverts? -> Writes.brush(model, gesture)
      kind in [:zoom, :pan] and inverts? -> Writes.zoom(model, gesture)
      true -> :none
    end
  end

  def gesture(_model, _gesture), do: :none

  defp narrower?(x, %{from: from, to: to}, px) do
    case {Scale.apply(x, from), Scale.apply(x, to)} do
      {a, b} when is_number(a) and is_number(b) -> abs(b - a) < px
      _unplaced -> true
    end
  end

  defp narrower?(_x, _gesture, _px), do: true

  @impl true
  def summary(%Model{} = model) do
    axes =
      for node <- Furniture.axis_nodes(model),
          name = Names.name(Map.get(node, :scale)),
          scale = Map.get(model.scales, name),
          scale != nil do
        %{
          scale: name,
          side: Map.get(node, :side),
          title: title(model, node, name),
          kind: Scale.kind(scale),
          range: Map.get(scale, :domain)
        }
      end

    %{kind: "chart", axes: axes}
  end

  defp title(_model, node, name) do
    case Map.get(node, :measure) do
      %{} = measure ->
        case Macaw.Data.Quantity.label(measure) do
          {:ok, label} -> label
          _none -> name
        end

      _none ->
        name
    end
  end
end
