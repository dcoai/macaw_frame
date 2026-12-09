defmodule Macaw.Frame.Scales do
  @moduledoc """
  Scale ownership (spec/03 §2): a frame owns its scales, and this module realizes them.

  - **Realization** (§2.1, `realize/5`): each scale node once, through
    `Macaw.Draw.Scale.new/2` with its kind's parameters, then the domain, the range,
    `nice` and `clamp`. A node the constructor refuses is a fault at the node's path,
    `{:range, reason}` for its range; nothing raises.
  - **Which channel reads which scale** (§2.2, `reads/3`): the model's `channel_scale/3`
    maps a channel to a family, the layer's `scales` renames it, its `offset` adds the
    offset scale, and a `{:field, f}` color of its style reads `color`.
  - **Inference** (§2.3): only inferring scales read data, and they read **columns**,
    `Macaw.Data.Table.column/2`, never rows.
  - **Automatic ranges** (§2.4): the model's `auto_range/3`, the theme's series and ramps
    for colors, an offset's band, else the first axis naming the scale.
  - **Adoption** (§2.5, `adoptions/1`, `unite/1`): a scale adopted from another frame is
    that frame's node, its domain shared, its range each frame's own.

  Copied from visualize's `Visualize.Chart.Frame.Scales`, its raising sites made faults.
  """

  alias Macaw.Data.Schema, as: SlotSchema
  alias Macaw.Data.Table
  alias Macaw.Draw.Scale
  alias Macaw.Draw.Scale.Band
  alias Macaw.Frame.Fact
  alias Macaw.Base.{Fault, Names}
  alias Macaw.Layers.Theme

  @color_kinds [:sequential, :diverging]
  @clamped [:linear, :log, :power, :sqrt, :symlog, :time, :radial] ++ @color_kinds
  @epoch ~U[1970-01-01 00:00:00Z]
  @kinds Macaw.Frame.Document.Schema.Frame.scale_kinds()
  @offsets %{"x_offset" => "x", "y_offset" => "y"}

  @typedoc "A read: the scale, the layer's input, the channel (or `:color`, `:offset`) and its reading."
  @type read :: {String.t(), map(), String.t() | atom(), term()}

  @typedoc """
  A realization: the scales by name, those built anew, the extents given, and the scale
  nodes it realized from.
  """
  @type realized :: %{
          scales: %{String.t() => struct()},
          built: [String.t()],
          domains: map(),
          nodes: %{String.t() => map()}
        }

  # -- nodes and adoption (§2.5) -----------------------------------------------------------

  @doc """
  The frame's scale nodes by name, each adopted entry `{:frame, f, s}` resolved to the node
  its chain ends at in `design`: `{:ok, nodes}`, or a cycle `{:cycle, :scale, name}`, an
  undeclared frame `{:undeclared, :frame, f}` or scale `{:undeclared, :scale, s}` at the
  adopting scale's path.
  """
  @spec nodes(term(), term(), list()) :: {:ok, %{String.t() => map()}} | {:error, list()}
  def nodes(frame, design, path \\ [])

  def nodes(frame, design, path) when is_map(frame) and is_list(path) do
    frames = frames_of(design)

    {nodes, faults} =
      frame
      |> Map.get(:scales, %{})
      |> map_or_empty()
      |> Enum.reduce({%{}, []}, fn {name, entry}, {nodes, faults} ->
        name = Names.name(name)

        case resolve(entry, frames, MapSet.new(), 0) do
          {:ok, node} -> {Map.put(nodes, name, node), faults}
          {:error, reason} -> {nodes, [{path ++ [:scales, name], reason} | faults]}
        end
      end)

    if faults == [], do: {:ok, nodes}, else: {:error, Fault.sort(faults)}
  end

  def nodes(_frame, _design, _path), do: {:error, [{[:frame], {:type, :map}}]}

  @doc """
  The frame's scale nodes as compiled (spec/12 §2): the nodes the compilation resolved
  for this frame, which a model's inputs hold as `scale_nodes: %{frame: frame, nodes:
  nodes}`, else `nodes/3` of the frame in the inputs' design. A realization reads its
  nodes so, and so constructs no scale setup from the frame's declarations per delivery.
  """
  @spec resolved(term(), term(), list()) :: {:ok, %{String.t() => map()}} | {:error, list()}
  def resolved(frame, %{scale_nodes: %{frame: frame, nodes: nodes}}, _path) when is_map(nodes),
    do: {:ok, nodes}

  def resolved(frame, inputs, path) when is_map(inputs),
    do: nodes(frame, Map.get(inputs, :design), path)

  def resolved(frame, _inputs, path), do: nodes(frame, nil, path)

  @doc """
  The inputs with their compiled scale nodes held for `frame` (`resolved/3`), where the
  frame they were compiled for declares the same scales: a model realizing a frame it
  derives from its own (a facet's inner frame) reads the nodes compiled for it.
  """
  @spec carried(map(), map()) :: map()
  def carried(%{scale_nodes: %{frame: held} = scale_nodes} = inputs, frame)
      when is_map(held) and is_map(frame) do
    if Map.get(held, :scales) == Map.get(frame, :scales),
      do: %{inputs | scale_nodes: %{scale_nodes | frame: frame}},
      else: inputs
  end

  def carried(inputs, _frame), do: inputs

  @doc """
  A realized model's scale nodes: those it realized from, else `nodes/3` of its frame
  node with no design.
  """
  @spec model_nodes(term()) :: {:ok, %{String.t() => map()}} | {:error, list()}
  def model_nodes(%{scale_nodes: %{} = nodes}), do: {:ok, nodes}
  def model_nodes(%{node: node}), do: nodes(node, nil)
  def model_nodes(_model), do: {:error, [{[:model], {:type, :model}}]}

  defp resolve({:frame, owner, scale} = at, frames, seen, depth) do
    cond do
      MapSet.member?(seen, at) or depth > 64 ->
        {:error, {:cycle, :scale, scale}}

      not Map.has_key?(frames, owner) ->
        {:error, {:undeclared, :frame, owner}}

      true ->
        case frames
             |> Map.fetch!(owner)
             |> Map.get(:scales, %{})
             |> map_or_empty()
             |> fetch(scale) do
          {:ok, next} -> resolve(next, frames, MapSet.put(seen, at), depth + 1)
          :error -> {:error, {:undeclared, :scale, scale}}
        end
    end
  end

  defp resolve(node, _frames, _seen, _depth) when is_map(node), do: {:ok, node}
  defp resolve(_other, _frames, _seen, _depth), do: {:error, {:type, {:node, :scale}}}

  defp frames_of(%{frames: frames}) when is_map(frames), do: Names.keys(frames)
  defp frames_of(_design), do: %{}

  defp fetch(map, name) do
    case Names.fetch(map, name) do
      {:ok, value} -> {:ok, value}
      :error -> :error
    end
  end

  defp map_or_empty(map) when is_map(map) and not is_struct(map), do: map
  defp map_or_empty(_other), do: %{}

  @doc """
  The adoption groups of a design (§2.5): the declared scale a chain ends at, `{frame,
  name}`, and every `{frame, name}` reading it, the owner's own entry included. Only a
  group whose node infers its domain is listed: a fixed domain is shared already.
  """
  @spec adoptions(term()) :: %{{String.t(), String.t()} => [{String.t(), String.t()}]}
  def adoptions(design) when is_map(design) do
    frames = frames_of(design)

    groups =
      for {frame, node} <- frames,
          {name, {:frame, _f, _s} = entry} <- node |> Map.get(:scales, %{}) |> map_or_empty(),
          owner = owner(entry, frames, 0),
          owner != nil,
          reduce: %{} do
        acc ->
          Map.update(acc, owner, [{frame, Names.name(name)}], &[{frame, Names.name(name)} | &1])
      end

    for {{frame, name} = owner, adopters} <- groups,
        node =
          frames
          |> Map.get(frame, %{})
          |> Map.get(:scales, %{})
          |> map_or_empty()
          |> Map.get(name),
        is_map(node),
        infers?(Map.get(node, :domain, :auto)),
        into: %{},
        do: {owner, Enum.sort([owner | adopters])}
  end

  def adoptions(_design), do: %{}

  defp owner({:frame, frame, name}, frames, depth) when depth < 64 do
    case frames
         |> Map.get(frame, %{})
         |> Map.get(:scales, %{})
         |> map_or_empty()
         |> fetch(name) do
      {:ok, {:frame, _f, _s} = next} -> owner(next, frames, depth + 1)
      {:ok, node} when is_map(node) -> {frame, Names.name(name)}
      _absent -> nil
    end
  end

  defp owner(_entry, _frames, _depth), do: nil

  @doc """
  One domain over the domains of an adoption group (§2.5): the extent of continuous ones,
  the categories of discrete ones in order of first appearance.

      iex> Macaw.Frame.Scales.unite([[0, 5], [-2, 3]])
      [-2, 5]
      iex> Macaw.Frame.Scales.unite([["a", "b"], ["c", "a"]])
      ["a", "b", "c"]
  """
  @spec unite(term()) :: term()
  def unite([first | _] = domains) when is_list(first) do
    if Enum.all?(domains, &extent?/1) do
      [
        domains |> Enum.map(&hd/1) |> Enum.min_by(&key/1),
        domains |> Enum.map(&List.last/1) |> Enum.max_by(&key/1)
      ]
    else
      domains |> Enum.filter(&is_list/1) |> Enum.concat() |> Enum.uniq()
    end
  end

  def unite([first | _]), do: first
  def unite(_domains), do: []

  defp extent?([lo, hi]), do: comparable?(lo) and comparable?(hi)
  defp extent?([lo, _mid, hi]), do: is_number(lo) and is_number(hi)
  defp extent?(_domain), do: false

  defp comparable?(value), do: is_number(value) or is_struct(value, DateTime)

  defp key(%DateTime{} = t), do: DateTime.to_unix(t, :microsecond)
  defp key(n), do: n

  # -- which channel reads which scale (§2.2) ----------------------------------------------

  @doc """
  Every read of the frame's layers through `module`'s table (§2.2): `{scale, layer,
  channel, reading}` per channel whose family is a declared scale, per `{:field, f}`
  color of the layer's style (`:color`), and per offset field (`:offset`). A family the
  frame does not declare reads pixels and is not listed. `nodes` are the frame's scale
  nodes by name.
  """
  @spec reads(module(), map(), [map()], map()) :: [read()]
  def reads(module, frame, layers, nodes) when is_list(layers) and is_map(nodes) do
    Enum.flat_map(layers, fn layer ->
      {reads, _faults} = layer_reads(module, frame, layer, nodes)
      reads
    end)
  end

  @doc """
  The undeclared renames of the frame's layers (§2.2): `{:undeclared, :scale, name}` at
  the layer's `scales` path for a rename to a scale the frame does not declare.
  """
  @spec renames(module(), map(), [map()], map()) :: [Fault.t()]
  def renames(module, frame, layers, nodes) when is_list(layers) and is_map(nodes) do
    Enum.flat_map(layers, fn layer ->
      {_reads, faults} = layer_reads(module, frame, layer, nodes)
      faults
    end)
  end

  defp layer_reads(module, frame, layer, nodes) do
    renames = layer |> Map.get(:scales, %{}) |> map_or_empty() |> Names.keys()
    kind = Map.get(layer, :kind)

    given = layer |> Map.get(:channels, %{}) |> map_or_empty()

    channels =
      for {channel, reading} <- given do
        channel = Names.name(channel)

        read_as =
          if channel in ["lo", "hi", "dimension"],
            do: Macaw.Frame.Layer.Channel.read_as(kind, channel, given),
            else: channel

        {family(module.channel_scale(read_as, kind, frame), renames), layer, channel, reading}
      end

    colors =
      for field <- List.wrap(Map.get(layer, :colors)),
          do: {family("color", renames), layer, :color, {:field, field}}

    offsets =
      for {axis, field} <- layer |> Map.get(:offset, %{}) |> map_or_empty() do
        name = "#{Names.name(axis)}_offset"
        {family(name, renames), layer, :offset, {:field, field}}
      end

    {kept, faults} =
      Enum.reduce(channels ++ colors ++ offsets, {[], []}, fn
        {{:renamed, family, scale}, layer, channel, reading}, {kept, faults} ->
          if Map.has_key?(nodes, scale),
            do: {[{scale, layer, channel, reading} | kept], faults},
            else:
              {kept,
               [{layer_path(layer) ++ [:scales, family], {:undeclared, :scale, scale}} | faults]}

        {{:family, scale}, layer, channel, reading}, {kept, faults} ->
          if Map.has_key?(nodes, scale),
            do: {[{scale, layer, channel, reading} | kept], faults},
            else: {kept, faults}

        {:pixels, _layer, _channel, _reading}, acc ->
          acc
      end)

    {Enum.reverse(kept), Enum.uniq(faults)}
  end

  defp family(:pixels, _renames), do: :pixels

  defp family(family, renames) when is_binary(family) do
    case Map.get(renames, family) do
      nil -> {:family, family}
      scale -> {:renamed, family, Names.name(scale)}
    end
  end

  defp family(_other, _renames), do: :pixels

  @doc false
  @spec layer_path(map()) :: list()
  def layer_path(%{path: path}) when is_list(path), do: path
  def layer_path(layer), do: [:layers, Map.get(layer, :index, 0)]

  # -- realization (§2.1, §2.3, §2.4) ------------------------------------------------------

  @doc """
  Every scale of `frame` realized for `module` over the plot (§2.1): `{:ok, %{scales,
  built, domains}}`, or every fault at once.

  `inputs` are the model's (`Macaw.Frame.Coordinates`). Options: `:path` (the frame's
  path, `[:frames, name]`), `:theme`, `:domains` (an extent by name standing in for its
  inference), `:reuse` (a previous realization's scales and plot, `%{scales, plot,
  node}`: a fixed scale whose node and plot are unchanged is reused, not built), `:zone`
  (the viewer's display zone, under a node's own).
  """
  @spec realize(module(), term(), term(), term(), term()) :: {:ok, realized()} | {:error, list()}
  def realize(module, frame, inputs, plot, opts)
      when is_atom(module) and is_map(frame) and is_map(inputs) and is_map(plot) and
             is_list(opts) do
    path = Keyword.get(opts, :path, [])
    theme = theme(Keyword.get(opts, :theme))
    given = opts |> Keyword.get(:domains, %{}) |> map_or_empty() |> Names.keys()
    layers = inputs |> Map.get(:layers, []) |> List.wrap() |> Enum.filter(&is_map/1)

    with {:ok, nodes} <- resolved(frame, inputs, path),
         [] <- renames(module, frame, layers, nodes) do
      reads = reads(module, frame, layers, nodes)

      inferring =
        for {name, node} <- nodes,
            not Map.has_key?(given, name),
            infers?(Map.get(node, :domain, :auto)),
            into: MapSet.new(),
            do: name

      {values, faults} = gather(reads, inferring, nodes)
      reuse = reuse(Keyword.get(opts, :reuse), plot, Map.get(inputs, :design), path)

      ctx = %{
        module: module,
        plot: plot,
        theme: theme,
        frame: frame,
        path: path,
        zone: Keyword.get(opts, :zone)
      }

      {scales, built, faults} =
        nodes
        |> Enum.sort_by(&offset_last/1)
        |> Enum.reduce({%{}, [], faults}, fn {name, node}, {scales, built, faults} ->
          case Map.fetch(reuse, name) do
            {:ok, {^node, scale}} when not is_map_key(given, name) ->
              if MapSet.member?(inferring, name),
                do:
                  build_into(name, node, values, given, reads, inputs, scales, built, faults, ctx),
                else: {Map.put(scales, name, scale), built, faults}

            _new ->
              build_into(name, node, values, given, reads, inputs, scales, built, faults, ctx)
          end
        end)

      if faults == [],
        do: {:ok, %{scales: scales, built: Enum.sort(built), domains: given, nodes: nodes}},
        else: {:error, Fault.sort(Enum.uniq(faults))}
    else
      {:error, faults} -> {:error, faults}
      faults when is_list(faults) -> {:error, Fault.sort(faults)}
    end
  end

  def realize(module, frame, inputs, plot, opts),
    do:
      Macaw.Frame.Coordinates.types([
        {module, :model, :module},
        {frame, :map, :frame},
        {inputs, :map, :inputs},
        {plot, :map, :plot},
        {opts, :list, :opts}
      ])

  defp offset_last({name, _node}), do: {Map.has_key?(@offsets, name), name}

  # A previous realization's scales by name with the node each was built from, when its
  # plot is this one's: a fixed scale of an unchanged node is reused (§1.2).
  defp reuse(%{scales: scales, plot: plot, node: node}, plot, design, path) when is_map(scales) do
    case nodes(node, design, path) do
      {:ok, nodes} ->
        for {name, scale} <- scales,
            Map.has_key?(nodes, name),
            into: %{},
            do: {name, {Map.fetch!(nodes, name), scale}}

      {:error, _faults} ->
        %{}
    end
  end

  defp reuse(_reuse, _plot, _design, _path), do: %{}

  defp build_into(name, node, values, given, reads, inputs, scales, built, faults, ctx) do
    case build(
           name,
           node,
           Map.get(values, name, []),
           Map.get(given, name),
           reads,
           inputs,
           scales,
           ctx
         ) do
      {:ok, scale} -> {Map.put(scales, name, scale), [name | built], faults}
      {:error, found} -> {scales, built, faults ++ found}
    end
  end

  @doc """
  Whether a domain is inferred: `:auto`, `:window` (a domain following the slot's served
  window, inferred where no delivery gives one, spec/05 §3.2), or an extent with `:auto`
  at an end (§2.3).

      iex> Macaw.Frame.Scales.infers?([0, :auto])
      true
      iex> Macaw.Frame.Scales.infers?([0, 1])
      false
  """
  @spec infers?(term()) :: boolean()
  def infers?(:auto), do: true
  def infers?(:window), do: true
  def infers?([lo, hi]), do: lo == :auto or hi == :auto
  def infers?(_domain), do: false

  # -- inference (§2.3) --------------------------------------------------------------------

  # Each inferring scale's parts, a part a column's values, and the faults a time scale
  # finds reading what is no instant.
  defp gather(reads, inferring, nodes) do
    reads
    |> Enum.filter(fn {scale, _layer, _channel, _reading} -> MapSet.member?(inferring, scale) end)
    |> Enum.reduce({%{}, []}, fn {scale, layer, channel, reading}, {values, faults} ->
      kind = kind(Map.fetch!(nodes, scale))
      part = part(kind, reading, Map.get(layer, :table))

      if kind == :time and not Enum.all?(part, &instant?/1) do
        at = layer_path(layer) ++ [:channels, channel_key(channel)]
        {values, [{at, {:reads, :time}} | faults]}
      else
        {Map.update(values, scale, [part], &(&1 ++ [part])), faults}
      end
    end)
  end

  defp channel_key(channel) when is_atom(channel), do: channel
  defp channel_key(channel), do: channel

  # A scale whose domain is its parts' least and greatest number.
  @extent_kinds [:linear, :power, :sqrt, :symlog, :radial, :diverging, :quantize, :sequential]

  # What one reading contributes to a scale of `kind`: where the domain is the parts' least
  # and greatest, a `:number` column's two extremes, and for a time scale a column of
  # instants' two, read from the packed buffers with only those two decoded
  # (`Macaw.Frame.Columns.extent/2`, macaw_frame#62); else every value (`part/2`).
  defp part(kind, {:field, field}, table), do: part(kind, field, table)

  defp part(kind, field, %Table{} = table) when is_binary(field) do
    name = Macaw.Frame.Layer.Read.name(table, field)

    case {kind, name && Macaw.Frame.Columns.type(table, name)} do
      {kind, :number} when kind in @extent_kinds ->
        extremes(table, name)

      {:time, :time} ->
        if instants?(table, name), do: extremes(table, name), else: part(field, table)

      _other ->
        part(field, table)
    end
  end

  defp part(_kind, reading, table), do: part(reading, table)

  defp extremes(table, name) do
    case Macaw.Frame.Columns.extent(table, name) do
      {least, greatest} -> [least, greatest]
      nil -> []
    end
  end

  # Whether every chunk holds the column as UTC or zoned instants: `DateTime`s each.
  defp instants?(table, name) do
    table
    |> Macaw.Frame.Columns.packed(name)
    |> Enum.all?(fn {encoding, _offset, _count} -> elem(encoding, 0) in [:utc, :zoned] end)
  end

  # What one reading contributes: its column's values, `nil` dropped; a constant once the
  # layer has a row; a scale end nothing, since it reads the domain.
  defp part({:scale, _end}, _table), do: []
  defp part(n, table) when is_number(n), do: if(rows?(table), do: [n], else: [])
  defp part(field, table) when is_binary(field), do: column(table, field)
  defp part(_reading, _table), do: []

  defp rows?(%Table{} = table), do: Table.size(table) > 0
  defp rows?(_table), do: false

  @doc """
  One column of a table, `nil` dropped, the column named by either spelling of `field`
  (§2.3): read through `Macaw.Data.Table.column/2`, never row by row. `[]` for a table
  without the column, or no table.
  """
  @spec column(term(), term()) :: [term()]
  def column(%Table{} = table, field) do
    names = Table.names(table)
    name = if field in names, do: field, else: Enum.find(names, &Names.same?(&1, field))

    case name && Macaw.Frame.Columns.read(table, name) do
      values when is_list(values) -> Enum.reject(values, &is_nil/1)
      _none -> []
    end
  end

  def column(_table, _field), do: []

  defp instant?(%DateTime{}), do: true
  defp instant?(us) when is_integer(us), do: true
  defp instant?(_value), do: false

  defp kind(node) do
    case Map.get(node, :kind) do
      kind when is_atom(kind) -> kind
      kind when is_binary(kind) -> Enum.find(@kinds, :linear, &(Atom.to_string(&1) == kind))
      _other -> :linear
    end
  end

  # The domain a node's parts infer, by kind; a written end kept; nothing bound the unit.
  defp domain(node, parts) do
    kind = kind(node)
    written = Map.get(node, :domain, :auto)
    inferred = infer(kind, parts)

    case written do
      # A domain following the window that no delivery's served window gave infers from
      # the rows (spec/05 §3.2).
      written when written in [:auto, :window] ->
        inferred

      [lo, hi] when lo == :auto or hi == :auto ->
        case inferred do
          [ilo, ihi] ->
            [if(lo == :auto, do: ilo, else: lo), if(hi == :auto, do: ihi, else: hi)]

          [ilo, _mid, ihi] ->
            diverge([if(lo == :auto, do: ilo, else: lo), if(hi == :auto, do: ihi, else: hi)])

          other ->
            other
        end

      extent ->
        extent
    end
  end

  defp infer(kind, parts) when kind in [:ordinal, :band],
    do: parts |> Enum.concat() |> Enum.map(&Names.category/1) |> Enum.uniq()

  defp infer(:quantile, parts), do: parts |> Enum.concat() |> Enum.filter(&is_number/1)

  defp infer(:time, parts) do
    case Enum.concat(parts) do
      [] -> [@epoch, DateTime.add(@epoch, 86_400, :second)]
      values -> [Enum.min_by(values, &key/1), Enum.max_by(values, &key/1)]
    end
  end

  defp infer(:diverging, parts) do
    case numbers(:diverging, parts) do
      [] -> [0, 0.5, 1]
      values -> diverge(Enum.min_max(values) |> Tuple.to_list())
    end
  end

  defp infer(kind, parts) do
    case numbers(kind, parts) do
      [] -> if kind == :log, do: [1, 10], else: [0, 1]
      values -> Enum.min_max(values) |> Tuple.to_list()
    end
  end

  defp diverge([lo, hi]) when is_number(lo) and is_number(hi), do: [lo, (lo + hi) / 2, hi]
  defp diverge(domain), do: domain

  defp numbers(:log, parts),
    do: parts |> Enum.concat() |> Enum.filter(&(is_number(&1) and &1 > 0))

  defp numbers(_kind, parts), do: parts |> Enum.concat() |> Enum.filter(&is_number/1)

  # -- one scale (§2.1) --------------------------------------------------------------------

  defp build(name, node, parts, given, reads, inputs, scales, ctx) do
    kind = kind(node)
    path = ctx.path ++ [:scales, name]
    domain = given || domain(node, parts)
    domain = if kind == :diverging and match?([_, _], domain), do: diverge(domain), else: domain

    domain =
      if given == nil, do: declared_order(kind, node, domain, reads, inputs, name), else: domain

    with :ok <- listed(domain, path),
         {:ok, {domain, range}} <-
           range(name, kind, node, domain, reads, inputs, scales, ctx, path) do
      opts = options(kind, name, node, domain, range, ctx)

      case Scale.new(kind, opts) do
        {:ok, scale} -> {:ok, finish(scale, node)}
        {:error, faults} -> {:error, Enum.map(faults, &at_node(&1, path))}
      end
    end
  end

  # An inferred band or point domain in its field's declared order (§2.3): the schema's
  # `order` (a ranking), else its `values` (a listing), each observed value at its declared
  # place and an undeclared one after them in order of appearance. A ranking read by a `y`
  # channel is laid out reversed, so its lowest value sits at the bottom of a band `y`,
  # which lists its first value at the top.
  defp declared_order(kind, node, domain, reads, inputs, name)
       when kind in [:band, :point] and is_list(domain) do
    with written when written in [:auto, :window] <- Map.get(node, :domain, :auto),
         {how, declared} <- declared_list(reads, inputs, name) do
      place = fn value -> Enum.find_index(declared, &Names.same?(&1, value)) end
      {known, unknown} = Enum.split_with(domain, &(place.(&1) != nil))
      ordered = Enum.sort_by(known, place) ++ unknown

      if how == :order and vertical?(reads, name), do: Enum.reverse(ordered), else: ordered
    else
      _undeclared -> domain
    end
  end

  defp declared_order(_kind, _node, domain, _reads, _inputs, _name), do: domain

  # The first declared `order`, else `values`, of a field read through scale `name`.
  defp declared_list(reads, inputs, name) do
    slots = inputs |> Map.get(:slots, %{}) |> map_or_empty() |> Names.keys()

    Enum.find_value(reads, fn
      {^name, layer, _channel, reading} ->
        with field when is_binary(field) <- field(reading),
             {:ok, %{schema: %SlotSchema{} = schema}} <- slot(slots, Map.get(layer, :slot)) do
          case SlotSchema.fetch(schema, field, :order) do
            {:ok, [_ | _] = order} ->
              {:order, order}

            _none ->
              with [_ | _] = values <- SlotSchema.values(schema, field), do: {:values, values}
          end
        else
          _ -> nil
        end

      _other ->
        nil
    end)
  end

  defp vertical?(reads, name),
    do:
      Enum.any?(
        reads,
        &match?({^name, _layer, channel, _r} when channel in ["y", "y0", "y1"], &1)
      )

  # A domain is a list (an extent, categories, samples or thresholds).
  defp listed(domain, _path) when is_list(domain), do: :ok
  defp listed(_domain, path), do: {:error, [{path ++ [:domain], {:type, :extent}}]}

  defp finish(scale, node) do
    scale = if Map.get(node, :nice) == true, do: nice(scale), else: scale
    scale
  end

  defp nice(scale) do
    case Scale.nice(scale) do
      {:error, _faults} -> scale
      nice -> nice
    end
  end

  defp at_node({[:range | rest], reason}, path), do: {path ++ [:range | rest], {:range, reason}}

  defp at_node({[:interpolator | rest], reason}, path),
    do: {path ++ [:range | rest], {:range, reason}}

  defp at_node({at, reason}, path), do: {path ++ at, reason}

  # The constructor's options from the node: its kind's parameters, the domain, the range
  # (an interpolator for a color scale) and clamp.
  defp options(kind, name, node, domain, range, ctx) do
    params =
      case kind do
        :log -> take(node, [:base])
        :power -> take(node, [:exponent])
        :symlog -> take(node, [:constant])
        :time -> zone(node, ctx)
        :ordinal -> unknown(name, node)
        :band -> take(node, [:padding, :padding_inner, :padding_outer, :align, :round])
        _other -> []
      end

    shaped =
      if kind in @color_kinds,
        do: [interpolator: range, domain: domain],
        else: [domain: domain, range: range]

    clamp = if kind in @clamped and Map.get(node, :clamp) == true, do: [clamp: true], else: []
    params ++ shaped ++ clamp
  end

  defp take(node, keys),
    do: for(key <- keys, value = Map.get(node, key), value != nil, do: {key, value})

  defp zone(node, ctx) do
    case Map.get(node, :zone) || ctx.zone do
      zone when is_binary(zone) -> [zone: zone]
      _none -> []
    end
  end

  # The color scale draws a value outside its domain in a visible neutral, the theme's
  # `axis` role, unless the node says otherwise (§2.1, visualize D-122).
  defp unknown(name, node) do
    case Map.get(node, :unknown) do
      nil -> if color?(node, name), do: [unknown: {:color, "axis"}], else: []
      value -> [unknown: value]
    end
  end

  defp color?(node, name), do: name == "color" or color_map?(Map.get(node, :range))

  # A scale a layer reads its color family through by a rename (`scales: %{"color" =>
  # "points.color"}`, spec/02 §5.1) is a color scale as the one named `color` is: a map
  # layer's own color scale (spec/13 §6).
  defp renamed_color?(reads, name) when is_list(reads) do
    Enum.any?(reads, fn
      {_scale, layer, _channel, _reading} when is_map(layer) ->
        layer |> Map.get(:scales, %{}) |> map_or_empty() |> Names.keys() |> Map.get("color") ==
          name

      _other ->
        false
    end)
  end

  defp renamed_color?(_reads, _name), do: false

  defp color_map?(%{ring: _}), do: false
  defp color_map?(range) when is_map(range) and not is_struct(range), do: true
  defp color_map?(_range), do: false

  # -- ranges (§2.4) -----------------------------------------------------------------------

  defp range(name, kind, node, domain, reads, inputs, scales, ctx, path) do
    node = Map.put(node, :__name__, name)
    worth = worth(Map.get(node, :polarity))

    case Map.get(node, :range, :auto) do
      :auto ->
        auto(
          name,
          kind,
          Map.put(node, :domain, domain),
          domain,
          reads,
          inputs,
          scales,
          ctx,
          path,
          worth
        )

      {:ramp, ramp} ->
        ramp(kind, ramp, domain, ctx.theme, worth, path)

      range when is_map(range) and not is_struct(range) and not is_map_key(range, :ring) ->
        pinned(kind, range, domain, path)

      range when range == :ring or (is_map(range) and is_map_key(range, :ring)) ->
        case ctx.module.auto_range(name, Map.put(node, :domain, domain), ctx.plot) do
          {:ok, range} -> {:ok, {domain, range}}
          :none -> {:error, [{path ++ [:range], {:range, :ring}}]}
        end

      [] when kind != :ordinal ->
        {:error, [{path ++ [:range], {:range, :empty}}]}

      list when is_list(list) and kind in @color_kinds ->
        {:ok, {domain, list}}

      list when is_list(list) ->
        {:ok, {domain, list}}

      scheme when (is_binary(scheme) or is_atom(scheme)) and kind in @color_kinds ->
        case Scale.Color.scheme(scheme) do
          nil -> {:error, [{path ++ [:range], {:range, {:scheme, scheme}}}]}
          stops -> {:ok, {domain, stops}}
        end

      other ->
        {:error, [{path ++ [:range], {:range, {:type, other}}}]}
    end
  end

  defp auto(name, kind, node, domain, reads, inputs, scales, ctx, path, worth) do
    cond do
      kind in @color_kinds ->
        ramp(kind, Atom.to_string(kind), domain, ctx.theme, worth, path)

      kind in [:ordinal, :quantize, :threshold] and
          (color?(node, name) or renamed_color?(reads, name)) ->
        {:ok, {domain, series(kind, domain, reads, inputs, name, ctx.theme)}}

      Map.has_key?(@offsets, name) ->
        offset(name, node, domain, scales, ctx)

      true ->
        case ctx.module.auto_range(name, node, ctx.plot) do
          {:ok, range} -> {:ok, {domain, range}}
          :none when name == "size" -> {:error, [{path ++ [:range], {:range, :auto}}]}
          :none -> {:ok, {domain, by_axis(name, node, reads, ctx)}}
        end
    end
  end

  # An offset scale ranges over its family's outer band (§2.4, visualize D-109).
  defp offset(name, node, domain, scales, ctx) do
    outer = ctx.module.channel_scale(Map.fetch!(@offsets, name), "rect", ctx.frame)

    case {Map.get(scales, outer), ctx.module.auto_range(name, node, ctx.plot)} do
      {%Band{} = band, range} when range != :none -> {:ok, {domain, [0, Scale.bandwidth(band)]}}
      _other -> {:ok, {domain, by_axis(name, node, [], ctx)}}
    end
  end

  # Any other name: the span of the first axis naming it; else, for a scale its channels
  # read as a position (a lane: an x- or y-family channel renamed to it), the frame's own
  # automatic range for that family; else `[0, 1]` (§2.4).
  defp by_axis(name, node, reads, ctx) do
    axes = ctx.frame |> Map.get(:axes, []) |> List.wrap()

    case Enum.find(axes, &(is_map(&1) and Names.same?(Map.get(&1, :scale), name))) do
      %{side: side} when side in [:top, :bottom, "top", "bottom"] ->
        [0, ctx.plot.width]

      %{side: side} when side in [:left, :right, "left", "right"] ->
        [ctx.plot.height, 0]

      _none ->
        with family when family in ["x", "y"] <- positional(name, reads, ctx),
             {:ok, range} <- ctx.module.auto_range(family, node, ctx.plot) do
          range
        else
          _none -> [0, 1]
        end
    end
  end

  # The positional family ("x" or "y") the frame's channels read `name` as: the family of
  # the first channel renamed to it, by the model's channel table (§2.2), or nil.
  defp positional(name, reads, ctx) do
    Enum.find_value(reads, fn
      {^name, layer, channel, _reading} when is_map(layer) and is_binary(channel) ->
        case ctx.module.channel_scale(channel, Map.get(layer, :kind), ctx.frame) do
          family when family in ["x", "y"] -> family
          _other -> nil
        end

      _other ->
        nil
    end)
  end

  # The theme's series roles in order, or each value's declared color by position (§2.3,
  # visualize D-224, D-225).
  defp series(kind, domain, reads, inputs, name, theme) do
    n = length(theme.series)

    case declared(reads, inputs, name) do
      {values, colors} when kind == :ordinal ->
        for {value, i} <- Enum.with_index(domain, 1) do
          position = Enum.find_index(values, &Names.same?(&1, value))

          case Enum.find(colors, fn {v, _c} -> Names.same?(v, value) end) do
            {_v, color} -> color
            nil -> {:series, if(position, do: position + 1, else: i)}
          end
        end

      _undeclared ->
        count = if kind == :ordinal, do: max(length(domain), 1), else: n
        Enum.map(1..min(count, n)//1, &{:series, &1}) |> pad(count)
    end
  end

  defp pad(series, count) when length(series) >= count, do: series

  defp pad(series, count),
    do:
      series
      |> Stream.cycle()
      |> Enum.take(count)
      |> Enum.with_index(1)
      |> Enum.map(fn {_s, i} -> {:series, i} end)

  defp declared(reads, inputs, name) do
    slots = inputs |> Map.get(:slots, %{}) |> map_or_empty() |> Names.keys()

    Enum.find_value(reads, fn
      {^name, layer, _channel, reading} ->
        with field when is_binary(field) <- field(reading),
             {:ok, %{schema: %SlotSchema{} = schema} = input} <-
               slot(slots, Map.get(layer, :slot)),
             [_ | _] = values <- SlotSchema.values(schema, field) do
          {values, declared_colors(schema, field, Map.get(input, :colors, %{}))}
        else
          _ -> nil
        end

      _other ->
        nil
    end)
  end

  # Each value's declared color, the page's mapping's (the context's `colors`, carried on
  # the slot's input) else its status role's (spec/01 §7), the one reading the shared
  # Legend paints by too.
  defp declared_colors(schema, field, colors) do
    case Fact.fetch(schema, field, :colors, colors) do
      {:ok, colors} -> Enum.to_list(colors)
      :error -> []
    end
  end

  defp slot(slots, name) when is_binary(name), do: Map.fetch(slots, name)
  defp slot(_slots, _name), do: :error

  defp field({:field, field}), do: Names.name(field)
  defp field(field) when is_binary(field), do: field
  defp field(_reading), do: nil

  # A ramp: a color scale interpolates it; an ordinal spreads its domain end to end and a
  # threshold its buckets, `i / (n − 1)`, polarity reordering it (§2.4, visualize D-143).
  defp ramp(kind, ramp, domain, theme, worth, path) do
    ramp = Names.name(ramp)

    cond do
      ramp not in Theme.ramp_names() ->
        {:error, [{path ++ [:range], {:range, {:ramp, ramp}}}]}

      kind in @color_kinds ->
        {:ok, {domain, fn t -> along(theme, ramp, worth.(t)) end}}

      kind == :ordinal ->
        {:ok, {domain, spread(ramp, length(domain), worth)}}

      kind == :threshold ->
        {:ok, {domain, spread(ramp, length(domain) + 1, worth)}}

      true ->
        {:error, [{path ++ [:range], {:range, {:ramp, kind}}}]}
    end
  end

  defp along(theme, ramp, t) do
    case Theme.ramp(theme, ramp, t) do
      {:ok, color} -> color
      {:error, _faults} -> theme.axis
    end
  end

  defp spread(ramp, n, worth) when n <= 1, do: [{:ramp, ramp, worth.(0)}]
  defp spread(ramp, n, worth), do: for(i <- 0..(n - 1), do: {:ramp, ramp, worth.(i / (n - 1))})

  defp worth(:higher_is_better), do: fn t -> 1 - t end
  defp worth(:neutral), do: fn t -> abs(2 * t - 1) end
  defp worth(_lower_or_nil), do: fn t -> t end

  # A range given as a map of colors pins each category by name (visualize D-143).
  defp pinned(:ordinal, colors, domain, _path) do
    colors = Names.keys(colors)
    members = Enum.filter(domain, &Map.has_key?(colors, Names.category(&1)))
    {:ok, {members, Enum.map(members, &Map.fetch!(colors, Names.category(&1)))}}
  end

  defp pinned(_kind, _colors, _domain, path),
    do: {:error, [{path ++ [:range], {:range, :color_map}}]}

  defp theme(%Theme{} = theme), do: theme
  defp theme(_none), do: Theme.default()

  # -- validation (§2.1) -------------------------------------------------------------------

  @doc """
  The faults a scale node alone decides (§2.1), found at validation: a ramp range on a
  kind that takes none, a color map on a scale that is not ordinal, an empty range on a
  scale that is not ordinal, each `{:range, reason}` at the node's `range`.
  """
  @spec check(term(), list()) :: [Fault.t()]
  def check(frame, path) when is_map(frame) and is_list(path) do
    for {name, node} <- frame |> Map.get(:scales, %{}) |> map_or_empty(),
        is_map(node),
        fault <- check_node(kind(node), Map.get(node, :range, :auto)),
        do: {path ++ [:scales, Names.name(name), :range], {:range, fault}}
  end

  def check(_frame, _path), do: []

  defp check_node(kind, {:ramp, _ramp})
       when kind not in [:ordinal, :threshold, :sequential, :diverging],
       do: [{:ramp, kind}]

  defp check_node(kind, %{} = range) when kind != :ordinal and not is_map_key(range, :ring),
    do: [:color_map]

  defp check_node(kind, []) when kind != :ordinal, do: [:empty]
  defp check_node(_kind, _range), do: []
end
