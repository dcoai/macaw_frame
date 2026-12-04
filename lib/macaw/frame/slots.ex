defmodule Macaw.Frame.Slots do
  @moduledoc """
  The slots a frame document declares and each slot's roles and their requirements, from
  its layers' channels (spec/05 §1). Copied from visualize's
  `Visualize.Board.required_sources/3` (a slot per source a design reads, one design in
  two cells two sets of slots) and `Visualize.Chart.contract/1` and `check_types/2` (what
  each field a layer reads through a scale needs of its type, visualize spec/14 §7.4,
  D-153); binding a slot and checking the binding are the host's,
  `Macaw.Component.Slot.check/3` (§1.3).

  **A role is a field a layer reads from the slot's own rows** (§1.2): through a channel,
  or through a step's field option before any step derives a column
  (`Macaw.Frame.Layer.Channel.roles/4`). Its requirement follows the table of §1.2:

  | The reading | The requirement |
  |---|---|
  | a channel through a `:time` scale | `type: [:time]` |
  | through a numeric scale, or a number with no scale between | `type: [:number]` |
  | through `:band` or `:ordinal` | `type: [:category, :text]` |
  | a `series` channel | `type: [:category, :text]`, `optional` when the channel is |
  | the frame's `x` over the slot's window field (`requires` `:window`) | `type: [:time, :number]`, `window: true` |
  | a hierarchy's `id`, a graph's nodes' `id` | `identity: true` |
  | a role the document declares `many` (bound to several fields) | `many: true` |
  | a field a step's list option names (a fold's columns) | a role of its own, of one field |
  | a field only steps read | every type a column may hold |

  - **A document's own `types` and `requires`** narrow it further: a declared type is the
    role's type, `requires` `:identity` and `:window` set the flags (spec/02 §2.4).
  - **Two layers reading one role agree or the document is refused** (§1.2): readings
    whose types share none are `{:role_type, slot, role, a, b}` at the second layer's
    channel, so a slot's requirements are one per role.
  - **Graph-shaped data is slots** (§1.4): a hierarchy step's `id` is an identity role and
    its parent field (`by`) an optional one; a graph's `fields` are its links' `source`
    and `target`, its `field` an optional `:number` value, and the slot its `nodes`
    option names carries the `id` role, an identity.
  - **What a step makes is not a role:** a bin's `x0`, a stack's `y1`, a layout's `x`.

  `of/2` answers `{:ok, %{slot => %{roles: %{role => requirement}}}}` in the shape
  `Macaw.Frame.Declarations` hands macaw_component (`type`, `window`, `identity`, `many`,
  `optional`), or `{:error, faults}`.
  """

  alias Macaw.Frame.Compiled
  alias Macaw.Frame.Document.Migration
  alias Macaw.Frame.Layer.Channel
  alias Macaw.Frame.Scales
  alias Macaw.Base.Names

  # macaw_data's types: it holds no color, so a column of colors is `:term` (#123, #127).
  @all [:time, :number, :category, :text, :point, :term]

  @doc """
  A design with each `many` role a step's list option names read as the fields a surface
  binds it to (spec/02 §2.3, spec/13 §4.3): in a layer's steps over a slot, a list
  option's element that names one of the slot's `many` roles is replaced by that role's
  bound fields, in order. A role bound to no list, a design with no binding, and anything
  that is no design answer the design as given.

      iex> design = %{slots: %{"d" => %{fields: ["x", "vs"], many: ["vs"]}},
      ...>   frames: %{"main" => %{kind: "cartesian"}},
      ...>   layers: [%{kind: "area", data: %{slot: "d", steps: [%{"op" => "stack", "fields" => ["vs"]}]}}]}
      iex> [layer] = Macaw.Frame.Slots.expand(design, %{"d" => %{"vs" => ["a", "b"]}}).layers
      iex> layer.data.steps
      [%{"op" => "stack", "fields" => ["a", "b"]}]
  """
  @spec expand(term(), term()) :: term()
  def expand(%{layers: layers} = design, bindings)
      when is_list(layers) and is_map(bindings) and map_size(bindings) > 0 do
    design = Migration.canonical(design)
    slots = if is_map(design[:slots]), do: design.slots, else: %{}

    %{design | layers: Enum.map(design.layers, &expand_layer(&1, slots, bindings))}
  end

  def expand(design, _bindings), do: design

  defp expand_layer(%{data: %{slot: slot, steps: steps} = data} = layer, slots, bindings)
       when is_list(steps) do
    many = slots |> Map.get(slot, %{}) |> many_of()
    bound = bindings |> Map.get(slot, %{}) |> then(&if(is_map(&1), do: &1, else: %{}))

    fields =
      for role <- many, list = Map.get(bound, role), is_list(list), into: %{}, do: {role, list}

    if fields == %{},
      do: layer,
      else: %{layer | data: %{data | steps: Enum.map(steps, &expand_step(&1, fields))}}
  end

  defp expand_layer(layer, _slots, _bindings), do: layer

  defp many_of(%{many: many}) when is_list(many), do: many
  defp many_of(_slot), do: []

  defp expand_step(step, fields) when is_map(step) and not is_struct(step) do
    Map.new(step, fn
      {key, list} when is_list(list) ->
        {key, Enum.flat_map(list, &Map.get(fields, &1, [&1]))}

      other ->
        other
    end)
  end

  defp expand_step(step, _fields), do: step

  @numeric [
    :linear,
    :log,
    :power,
    :sqrt,
    :symlog,
    :radial,
    :quantize,
    :quantile,
    :threshold,
    :sequential,
    :diverging
  ]
  @discrete [:band, :ordinal]
  @hierarchies ["tree", "cluster", "partition", "treemap", "pack"]
  @graphs ["chord", "sankey", "force"]

  @typedoc "A role's requirement, macaw_component's slot requirement (spec/01 §1.3)."
  @type requirement :: %{
          type: [atom(), ...],
          window: boolean(),
          identity: boolean(),
          many: boolean(),
          optional: boolean()
        }

  @doc """
  The slots of a compiled document (§1.1, §1.2): each slot the document declares, with
  every role its layers read and that role's requirement; `{:role_type, slot, role, a,
  b}` at the second layer's channel where two readings of one role share no type.
  Anything but a compiled document is a type fault.
  """
  @spec of(term(), term()) ::
          {:ok, %{String.t() => %{roles: %{String.t() => requirement()}}}}
          | {:error, [{list(), term()}, ...]}
  def of(%Compiled{design: design, layers: layers} = compiled, registry) when is_map(registry) do
    declared = Map.get(design, :slots) || %{}
    operations = Map.get(registry, :operations)

    step_context = Map.get(registry, :step_context) || %{}

    readings =
      for layer <- layers,
          is_binary(layer.slot),
          reading <- readings(layer, compiled, operations, step_context),
          do: reading

    graph = for layer <- layers, reading <- graph_readings(layer), do: reading

    {roles, faults} =
      Enum.reduce(readings ++ graph, {%{}, []}, fn reading, {roles, faults} ->
        key = {reading.slot, reading.role}

        case Map.fetch(roles, key) do
          :error ->
            {Map.put(roles, key, reading), faults}

          {:ok, held} ->
            case merge(held, reading) do
              {:ok, merged} ->
                {Map.put(roles, key, merged), faults}

              :disjoint ->
                fault =
                  {reading.at, {:role_type, reading.slot, reading.role, held.type, reading.type}}

                {roles, faults ++ [fault]}
            end
        end
      end)

    case faults do
      [] ->
        {:ok,
         Map.new(declared, fn {name, slot} ->
           mine = for {{^name, role}, reading} <- roles, into: %{}, do: {role, reading}
           {name, %{roles: requirements(slot, mine)}}
         end)}

      _faults ->
        {:error, Enum.uniq(faults)}
    end
  end

  def of(%Compiled{}, _registry), do: {:error, [{[:registry], {:type, :registry}}]}
  def of(_compiled, _registry), do: {:error, [{[:compiled], {:type, :compiled}}]}

  # Each field one layer reads from its slot's rows, with its requirement.
  defp readings(layer, compiled, operations, step_context) do
    channels = if layer.module, do: layer.module.channels(), else: []
    declared = Map.new(channels, &{&1.name, &1})
    frame = Map.get(compiled.design.frames || %{}, layer.frame) || %{}
    scales = scale_nodes(frame, compiled.design)
    geographic? = frame_kind(compiled, layer.frame) == "geographic"
    opts = if operations, do: [operations: operations, context: step_context], else: []
    roles = Channel.roles(channels, layer.channels, layer.steps, opts)
    by_field = Map.new(roles, &{&1.name, &1})

    channel_readings =
      for {name, reading} <- layer.channels,
          field = Channel.field(reading),
          Map.has_key?(by_field, field),
          channel = Map.get(declared, to_string(name)),
          channel != nil do
        scale = Map.get(scales, Map.get(layer.scales || %{}, to_string(name)))

        %{
          slot: layer.slot,
          role: field,
          type: required(channel, scale, geographic?),
          window: false,
          identity: false,
          many: false,
          optional: channel.role == :series and channel.required == false,
          at: [:layers, layer.index, :channels, to_string(name)]
        }
      end

    read_by_channel = MapSet.new(channel_readings, & &1.role)

    step_readings =
      for %{name: field} <- roles, not MapSet.member?(read_by_channel, field) do
        # A field a step's list option names (a fold's, a projection's pair) is one role of
        # one field: the document names each, so each binds to one field of the source.
        %{
          slot: layer.slot,
          role: field,
          type: @all,
          window: false,
          identity: false,
          many: false,
          optional: false,
          at: [:layers, layer.index, :data]
        }
      end

    # A role every channel reading it leaves optional is optional (Channel.roles/4).
    optional = for %{name: f, optional: true} <- roles, into: MapSet.new(), do: f

    Enum.map(channel_readings, fn r ->
      %{r | optional: r.optional or MapSet.member?(optional, r.role)}
    end) ++ step_readings
  end

  # The frame's scale nodes by name, each adoption `{:frame, f, s}` resolved to the node it
  # names (spec/03 §2.5), so a channel through an adopted scale requires what that scale
  # requires. A chain that doesn't resolve is the validator's fault at the adopting scale
  # (`Macaw.Frame.Scales.nodes/3`); here its channels read as unscaled, as they would with
  # the entry left out.
  defp scale_nodes(frame, design) do
    case Scales.nodes(frame, design) do
      {:ok, nodes} ->
        nodes

      {:error, _faults} ->
        for {name, %{} = node} <- Map.get(frame, :scales) || %{},
            not is_struct(node),
            into: %{},
            do: {Names.name(name), node}
    end
  end

  # The type a channel's reading requires, by the scale it reads through (§1.2).
  defp required(%Channel{role: :series}, _scale, _geo), do: [:category, :text]

  defp required(%Channel{} = channel, scale, geographic?) do
    case scale && kind(Map.get(scale, :kind)) do
      :time -> [:time]
      kind when kind in @numeric -> [:number]
      kind when kind in @discrete -> [:category, :text]
      _none when geographic? and channel.family in ["x", "y"] -> [:number]
      _none -> unscaled(channel)
    end
  end

  # A reading with no scale between: a number where the channel reads one (a radius, a
  # size, a share), else what the channel takes.
  defp unscaled(%Channel{role: role}) when role in [:size, :share, :radius, :angle],
    do: [:number]

  defp unscaled(%Channel{types: types}), do: expand(types)

  defp expand(types) do
    if :any in types or :term in types, do: @all, else: Enum.filter(types, &(&1 in @all))
  end

  defp kind(kind) when is_atom(kind), do: kind

  defp kind(kind) when is_binary(kind),
    do: Enum.find(@numeric ++ @discrete ++ [:time], &(Atom.to_string(&1) == kind))

  defp kind(_kind), do: nil

  defp frame_kind(%Compiled{model: model}, frame) do
    case Map.get(model || %{}, frame) do
      %{name: name} -> to_string(name)
      _none -> nil
    end
  end

  # The roles graph-shaped steps read (§1.4): a hierarchy's id and parent, a graph's ends,
  # value and its nodes slot's id.
  defp graph_readings(layer) do
    for {step, j} <- Enum.with_index(layer.steps),
        is_map(step),
        op = step |> option("op") |> spell(),
        op in @hierarchies or op in @graphs,
        reading <- graph(op, step, layer, [:layers, layer.index, :data, :steps, j]),
        do: reading
  end

  defp graph(op, step, layer, at) when op in @hierarchies do
    id = spell(option(step, "id") || "id")
    parent = spell(option(step, "by") || "parent")

    [
      role(layer.slot, id, @all, at, identity: true),
      role(layer.slot, parent, @all, at, optional: true)
    ]
  end

  defp graph(_op, step, layer, at) do
    ends =
      case option(step, "fields") do
        [source, target] ->
          [role(layer.slot, spell(source), @all, at), role(layer.slot, spell(target), @all, at)]

        _none ->
          []
      end

    value =
      case option(step, "field") do
        nil -> []
        field -> [role(layer.slot, spell(field), [:number], at, optional: true)]
      end

    nodes =
      case option(step, "nodes") do
        nil -> []
        slot -> [role(spell(slot), spell(option(step, "id") || "id"), @all, at, identity: true)]
      end

    ends ++ value ++ nodes
  end

  defp role(slot, field, type, at, flags \\ []) do
    %{
      slot: slot,
      role: field,
      type: type,
      window: false,
      identity: Keyword.get(flags, :identity, false),
      many: false,
      optional: Keyword.get(flags, :optional, false),
      at: at,
      graph: true
    }
  end

  defp option(step, key), do: Enum.find_value(step, fn {k, v} -> if spell(k) == key, do: v end)

  defp spell(name) when is_atom(name) and name not in [nil, true, false], do: Atom.to_string(name)
  defp spell(name), do: name

  # Two readings of one role: their types' intersection and their flags joined, or
  # `:disjoint` when they share no type.
  defp merge(a, b) do
    case a.type -- (a.type -- b.type) do
      [] ->
        :disjoint

      type ->
        {:ok,
         %{
           a
           | type: type,
             window: a.window or b.window,
             identity: a.identity or b.identity,
             many: a.many or b.many,
             # A graph step's role says what its field is (a root has no parent), over
             # the step's generic reading of it.
             optional: if(Map.get(b, :graph), do: b.optional, else: a.optional and b.optional)
         }}
    end
  end

  # A slot's roles as requirements: the document's own fields, types and requires over
  # what the layers read. A declared field no layer reads is a role of every type.
  defp requirements(slot, read) do
    types = Map.get(slot, :types) || %{}
    requires = Map.get(slot, :requires) || %{}
    optional = Map.get(slot, :optional) || []
    many = Map.get(slot, :many) || []
    fields = Enum.uniq((Map.get(slot, :fields) || []) ++ Map.keys(read))

    Map.new(fields, fn field ->
      reading =
        Map.get(read, field, %{
          type: @all,
          window: false,
          identity: false,
          many: false,
          optional: false
        })

      required = List.wrap(Map.get(requires, field, []))
      window? = :window in required or reading.window

      type =
        case Map.get(types, field) do
          nil when window? -> intersect(reading.type, [:time, :number])
          nil -> reading.type
          declared -> [declared]
        end

      {field,
       %{
         type: type,
         window: window?,
         identity: :identity in required or reading.identity,
         many: field in many or reading.many,
         optional: field in optional or reading.optional
       }}
    end)
  end

  defp intersect(a, b) do
    case a -- (a -- b) do
      [] -> b
      both -> both
    end
  end

  @doc """
  The slots a layer reads (§1.1): its own, and the slots its steps name (a graph's
  `nodes`), by spelling.
  """
  @spec read_by(map()) :: [String.t()]
  def read_by(%{slot: slot, steps: steps}) do
    named =
      for step <- steps,
          is_map(step),
          slot = option(step, "nodes"),
          slot != nil,
          do: Names.name(slot)

    Enum.uniq(List.wrap(if is_binary(slot), do: slot) ++ named)
  end

  def read_by(_layer), do: []

  @doc """
  The slot whose declared identity names a layer's rows (§1.4): the `nodes` slot of a
  graph step answering nodes (its `output` not `:links`), the layer's own slot otherwise.
  """
  @spec identity_slot(map()) :: String.t() | nil
  def identity_slot(%{slot: slot, steps: steps}) do
    Enum.find_value(Enum.reverse(steps), slot, fn step ->
      with true <- is_map(step),
           op when op in @graphs <- spell(option(step, "op")),
           nodes when nodes != nil <- option(step, "nodes"),
           false <- option(step, "output") in [:links, "links", :chords, "chords"] do
        Names.name(nodes)
      else
        _other -> nil
      end
    end)
  end

  def identity_slot(%{slot: slot}), do: slot
  def identity_slot(_layer), do: nil
end
