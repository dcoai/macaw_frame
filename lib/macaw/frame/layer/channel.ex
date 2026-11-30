defmodule Macaw.Frame.Layer.Channel do
  @moduledoc """
  A channel declaration (spec/04 §1.2): a typed slot of a layer kind, with its role.

  `%Macaw.Frame.Layer.Channel{}` holds:

    * `name` - the channel's name, a string (`"x"`, `"y0"`, `"value"`, `"series"`);
    * `required` - `true`, `false`, `{:unless, names}` (required unless all of those are
      given) or `{:one_of, names}` (one of a group is required);
    * `role` - what the reading is: `:position`, `:edge`, `:size`, `:share`, `:angle`,
      `:radius`, `:color`, `:series`, `:geometry` or `:text` (`roles/0`);
    * `family` - the scale family a `:position`, `:edge`, `:radius` or `:color` channel
      reads by default (`"x"`, `"y"`, `"angle"`, `"r"`, `"color"`), or `nil`;
    * `types` - the `macaw_data` types a field read by the channel may hold;
    * `constant` - whether a number may stand in for a field;
    * `scale_end` - whether `{:scale, :min}` and `{:scale, :max}` may be given;
    * `doc` - its meaning, for a person.

  visualize declared these in one table (`Visualize.Chart.Schema.Mark`'s `@marks`); here
  each kind declares its own (`c:Macaw.Frame.Layer.channels/0`).

  **Channels declare the Frame's slot roles** (`roles/3`): every field a layer's channels
  and its steps' field options read from the slot before any step derives a column is a
  role of that slot, its `type` the intersection of the `types` of the channels reading
  it. `bind/3` holds a surface's binding of those roles to a source's fields to the
  types.

      iex> alias Macaw.Frame.Layer.Channel
      iex> x = Channel.new("x", role: :position, family: "x", types: [:time, :number])
      iex> {x.name, x.required, x.constant, x.scale_end}
      {"x", false, true, true}
  """

  alias Macaw.Data.Operations
  alias Macaw.Data.Operations.Option
  alias Macaw.Layers.Fault

  @roles [:position, :edge, :size, :share, :angle, :radius, :color, :series, :geometry, :text]
  @families ["x", "y", "angle", "r", "color", "size"]
  # macaw_data's types, which hold no color (a column of colors is `:term`, #127), and `:any`.
  @types [:time, :number, :category, :text, :point, :term, :any]

  @enforce_keys [:name]
  defstruct [
    :name,
    required: false,
    role: :position,
    family: nil,
    types: [:number],
    constant: true,
    scale_end: true,
    doc: ""
  ]

  @type requirement :: boolean() | {:unless, [String.t()]} | {:one_of, [String.t()]}
  @type role ::
          :position
          | :edge
          | :size
          | :share
          | :angle
          | :radius
          | :color
          | :series
          | :geometry
          | :text

  @type t :: %__MODULE__{
          name: String.t(),
          required: requirement(),
          role: role(),
          family: String.t() | nil,
          types: [atom()],
          constant: boolean(),
          scale_end: boolean(),
          doc: String.t()
        }

  @typedoc """
  A slot role a layer declares (spec/04 §1.2; macaw_component 01 §1.3): the field name the
  document writes, its types, and its `window`, `many` and `optional` flags.
  """
  @type slot_role :: %{
          name: String.t(),
          type: [atom()],
          window: boolean(),
          many: boolean(),
          optional: boolean()
        }

  @doc "The roles a channel may have (§1.2)."
  @spec roles() :: [role(), ...]
  def roles, do: @roles

  @doc "The scale families a channel may read by default (§1.2)."
  @spec families() :: [String.t(), ...]
  def families, do: @families

  @doc "The `macaw_data` types a channel may list (`:term` for any value, `:any` likewise)."
  @spec types() :: [atom(), ...]
  def types, do: @types

  @doc """
  A channel named `name` with the fields of `opts` (a keyword list or map of the struct's
  keys). A `:series` channel takes no constant and no scale end; a `:geometry` or a
  `:text` channel no scale end. A name that is no string, or an option the struct lacks,
  is a type fault.

      iex> Macaw.Frame.Layer.Channel.new("series", role: :series).constant
      false
      iex> Macaw.Frame.Layer.Channel.new(:x, [])
      {:error, [{[:name], {:type, :string}}]}
  """
  @spec new(term(), term()) :: t() | {:error, [Fault.t(), ...]}
  def new(name, opts \\ [])

  def new(name, opts) when is_binary(name) and (is_list(opts) or is_map(opts)) do
    opts = Map.new(opts)
    role = Map.get(opts, :role, :position)

    defaults =
      case role do
        :series -> %{constant: false, scale_end: false, types: [:category, :text, :number]}
        :geometry -> %{constant: false, scale_end: false, types: [:term]}
        :text -> %{constant: false, scale_end: false, types: [:any]}
        _other -> %{}
      end

    unknown = Map.keys(opts) -- Map.keys(%__MODULE__{name: name})

    if unknown == [] do
      struct(__MODULE__, defaults |> Map.merge(opts) |> Map.put(:name, name))
    else
      {:error, for(key <- Enum.sort(unknown), do: {[key], :unknown_key})}
    end
  end

  def new(name, _opts) when not is_binary(name), do: {:error, [{[:name], {:type, :string}}]}
  def new(_name, _opts), do: {:error, [{[:opts], {:type, :keyword}}]}

  @doc """
  The faults of a channel declaration (the kit's `:declarations` check): its name a
  non-empty string, its role and family known, its types `macaw_data`'s, its requirement
  one of the four forms. `[]` for a good one.
  """
  @spec check(term()) :: [Fault.t()]
  def check(%__MODULE__{} = channel) do
    for {ok?, fault} <- [
          {is_binary(channel.name) and channel.name != "", {[:name], {:type, :string}}},
          {channel.role in @roles, {[:role], {:enum, @roles}}},
          {channel.family in [nil | @families], {[:family], {:enum, @families}}},
          {is_list(channel.types) and channel.types != [] and
             Enum.all?(channel.types, &(&1 in @types)), {[:types], {:type, :types}}},
          {requirement?(channel.required), {[:required], {:type, :requirement}}},
          {is_boolean(channel.constant), {[:constant], {:type, :boolean}}},
          {is_boolean(channel.scale_end), {[:scale_end], {:type, :boolean}}}
        ],
        not ok?,
        do: fault
  end

  def check(_channel), do: [{[], {:type, :channel}}]

  defp requirement?(r) when is_boolean(r), do: true

  defp requirement?({form, names}) when form in [:unless, :one_of] and is_list(names),
    do: names != [] and Enum.all?(names, &is_binary/1)

  defp requirement?(_r), do: false

  @doc """
  Whether a reading is allowed on a channel (spec/04 §1.2, §1.3): a field always; a number
  where the channel takes a constant; `{:scale, :min | :max}` where it takes a scale end;
  `{:scale, :boundary}` on a positional channel. `{:error, reason}` names what is refused,
  as the validator reports it at the channel.
  """
  @spec allows(t(), term()) :: :ok | {:error, :constant | :scale_end}
  def allows(%__MODULE__{constant: false}, n) when is_number(n), do: {:error, :constant}

  def allows(%__MODULE__{scale_end: false}, {:scale, at}) when at in [:min, :max, :boundary],
    do: {:error, :scale_end}

  def allows(%__MODULE__{}, _reading), do: :ok

  # -- slot roles (§1.2) -----------------------------------------------------------------

  @doc """
  The slot roles a layer declares (§1.2): every field its channels and its steps' field
  options read from the slot **before any step derives a column**. `channels` are the
  kind's declarations, `given` the layer's channel readings (`%{name => reading}`, a
  reading a field's name, `{:field, f}`, a number or a scale end), and `steps` the
  layer's step nodes. Options: `operations:` the operations registry (macaw_data's by
  default), `context:` the step context a spatial step's outputs are judged in (the
  Frame registry's `step_context`, a frame), `window:` the channels read as a time axis
  (a gap-breaking kind's `["x"]`).

  A role's `type` is the intersection of the types of the channels that read it (every
  type for a field only a step reads); `window: true` where a window channel reads it;
  `many: true` where a step's list option names it; `optional: true` where every channel
  reading it is optional and no step reads it. A field a step derives (a stack's `"y1"`)
  is the step's output, not a role. Roles are sorted by name.

      iex> alias Macaw.Frame.Layer.Channel
      iex> channels = [Channel.new("x", required: true, types: [:time, :number]),
      ...>   Channel.new("y", required: true, types: [:number])]
      iex> Channel.roles(channels, %{"x" => "t", "y" => "cpu"}, [], window: ["x"])
      [%{name: "cpu", type: [:number], window: false, many: false, optional: false},
       %{name: "t", type: [:time, :number], window: true, many: false, optional: false}]
  """
  @spec roles([t()], map(), list(), keyword()) :: [slot_role()]
  def roles(channels, given, steps, opts \\ [])

  def roles(channels, given, steps, opts)
      when is_list(channels) and is_map(given) and is_list(steps) and is_list(opts) do
    registry = Keyword.get(opts, :operations) || Operations.registry()
    windows = Keyword.get(opts, :window, [])
    {step_reads, derived} = step_reads(registry, steps, Keyword.get(opts, :context, %{}))
    declared = Map.new(channels, &{&1.name, &1})

    channel_reads =
      for {name, reading} <- given,
          field = field(reading),
          field != nil,
          not MapSet.member?(derived, field),
          channel = Map.get(declared, spell(name)),
          channel != nil,
          do: {field, channel}

    fields =
      Enum.uniq(Enum.map(channel_reads, &elem(&1, 0)) ++ Enum.map(step_reads, &elem(&1, 0)))

    fields
    |> Enum.sort()
    |> Enum.map(fn field ->
      readers = for {^field, channel} <- channel_reads, do: channel
      stepped = for {^field, many} <- step_reads, do: many

      %{
        name: field,
        type: intersect(Enum.map(readers, & &1.types)),
        window: Enum.any?(readers, &(&1.name in windows)),
        many: Enum.any?(stepped),
        optional: stepped == [] and readers != [] and Enum.all?(readers, &(&1.required == false))
      }
    end)
  end

  def roles(_channels, _given, _steps, _opts), do: []

  # The fields each step's field options read that no earlier step derived, with whether the
  # option is a list, and the columns the steps derive.
  defp step_reads(registry, steps, context) do
    {reads, derived, _known} =
      Enum.reduce(steps, {[], MapSet.new(), nil}, fn step, {reads, derived, _} ->
        case Map.fetch(registry.transforms, spell(op(step))) do
          {:ok, module} ->
            mine =
              for {key, %Option{type: type}} <- module.options(),
                  value = option(step, key),
                  value != nil,
                  {field, many} <- fields_of(type, value),
                  not MapSet.member?(derived, field),
                  do: {field, many}

            reads = reads ++ mine
            input = for {field, _many} <- Enum.uniq(mine), do: {field, :number}

            outputs =
              case Operations.outputs(registry, [stringed(step)], input, context) do
                {:ok, columns} ->
                  for {name, _type} <- columns, {name, :number} not in input, do: name

                {:error, _faults} ->
                  []
              end

            {reads, MapSet.union(derived, MapSet.new(outputs)), nil}

          :error ->
            {reads, derived, nil}
        end
      end)

    {reads, derived}
  end

  defp fields_of(:field, value) when is_binary(value), do: [{value, false}]
  defp fields_of(:field, value) when is_atom(value) and value != nil, do: [{spell(value), false}]

  defp fields_of({:list, :field}, values) when is_list(values),
    do: for(v <- values, is_binary(v) or is_atom(v), do: {spell(v), true})

  defp fields_of({:list, :field, _min, _max}, values) when is_list(values),
    do: for(v <- values, is_binary(v) or is_atom(v), do: {spell(v), true})

  defp fields_of({:pair, :field}, values) when is_list(values),
    do: for(v <- values, is_binary(v) or is_atom(v), do: {spell(v), true})

  defp fields_of({:one_of, types}, value),
    do: Enum.find_value(types, [], fn type -> nonempty(fields_of(type, value)) end)

  defp fields_of(_type, _value), do: []

  defp nonempty([]), do: nil
  defp nonempty(list), do: list

  defp op(%{} = step), do: Map.get(step, "op") || Map.get(step, :op)
  defp op(_step), do: nil

  defp option(step, key), do: Enum.find_value(step, fn {k, v} -> if spell(k) == key, do: v end)

  defp stringed(step), do: Map.new(step, fn {k, v} -> {spell(k), v} end)

  defp intersect([]), do: @types -- [:term, :any]

  defp intersect([first | rest]),
    do: Enum.reduce(rest, expand(first), fn types, acc -> acc -- (acc -- expand(types)) end)

  defp expand(types) do
    if :any in types or :term in types, do: @types -- [:term, :any], else: types
  end

  @doc """
  A surface's binding of a layer's roles to a source's fields, held to the roles' types
  (§1.2, `test:layers-channels-types`): `bindings` maps a role's name to the source's
  field (a role it lacks reads its own name), `schema` is the source's
  `Macaw.Data.Schema`. A field whose schema type is not among its role's types is
  `{[:roles, role], {:type, role, type}}`; a required role bound to a field the schema
  lacks is `{[:roles, role], {:undeclared, :field, field}}`. `:ok` when every role holds.
  """
  @spec bind([slot_role()], map(), Macaw.Data.Schema.t()) :: :ok | {:error, [Fault.t(), ...]}
  def bind(roles, bindings, %Macaw.Data.Schema{} = schema)
      when is_list(roles) and is_map(bindings) do
    faults =
      Enum.flat_map(roles, fn %{name: role} = declared ->
        field = Map.get(bindings, role, role)

        case Macaw.Data.Schema.fetch(schema, field) do
          {:ok, %{type: type}} ->
            if type in declared.type,
              do: [],
              else: [{[:roles, role], {:type, role, type}}]

          :error ->
            if declared.optional, do: [], else: [{[:roles, role], {:undeclared, :field, field}}]
        end
      end)

    if faults == [], do: :ok, else: {:error, faults}
  end

  def bind(_roles, _bindings, _schema), do: {:error, [{[:roles], {:type, :roles}}]}

  @doc "The field a reading names: a field's name or `{:field, f}`, else `nil`."
  @spec field(term()) :: String.t() | nil
  def field({:field, name}) when is_binary(name), do: name
  def field({:field, name}) when is_atom(name) and name not in [nil, true, false], do: spell(name)
  def field(name) when is_binary(name), do: name
  def field(_reading), do: nil

  defp spell(name) when is_atom(name), do: Atom.to_string(name)
  defp spell(name), do: name

  @doc """
  The name a model's channel table (`c:Macaw.Frame.Coordinates.channel_scale/3`, spec/03
  §2.2) reads a layer's channel by: the channel's own, except two of the second cut's
  (spec/04 §5.1). A `polyline`'s `dimension` is its position along `x` and reads as `x`
  does. An `interval` given `y` and no `x` draws across, so its `lo` and `hi` are
  positions along `x` and read as `x0` and `x1` do. `channels` are the layer's given
  channels, a map or their names.

      iex> Macaw.Frame.Layer.Channel.read_as("interval", "lo", %{"y" => {:field, "k"}})
      "x0"
      iex> Macaw.Frame.Layer.Channel.read_as("interval", "lo", %{"x" => {:field, "k"}})
      "lo"
      iex> Macaw.Frame.Layer.Channel.read_as("polyline", "dimension", %{})
      "x"
  """
  @spec read_as(term(), term(), term()) :: term()
  def read_as(kind, channel, channels)

  def read_as(_kind, channel, _channels) when channel not in ["lo", "hi", "dimension"],
    do: channel

  def read_as(kind, "dimension", _channels) when kind in ["polyline", :polyline], do: "x"

  def read_as(kind, channel, channels) when channel in ["lo", "hi"] do
    names = channel_names(channels)

    if spelled(kind) == "interval" and "y" in names and "x" not in names,
      do: if(channel == "lo", do: "x0", else: "x1"),
      else: channel
  end

  def read_as(_kind, channel, _channels), do: channel

  defp channel_names(channels) when is_map(channels),
    do: for({name, _reading} <- channels, do: spelled(name))

  defp channel_names(channels) when is_list(channels), do: Enum.map(channels, &spelled/1)
  defp channel_names(_channels), do: []

  defp spelled(name) when is_binary(name), do: name
  defp spelled(name) when is_atom(name), do: Atom.to_string(name)
  defp spelled(_name), do: nil
end
