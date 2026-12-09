defmodule Macaw.Frame.Value do
  @moduledoc """
  The Frame's contained value and its transitions as pure functions (spec/01 §3), copied
  from visualize's `Visualize.Visual`, the runtime as a value with transitions, on
  macaw_component's contract (macaw_component spec/02 §7). Its `state/4`, `resolve/2`,
  drawing tokens resolving clicks and its two `rescue` sites are not carried over.

  | Transition | Does |
  |---|---|
  | `init/3` | compiles the frame document once (§3.2), from nothing or carrying what the value it replaces built up |
  | `delivery/3` | reads that one slot's data and draws (§3.3) |
  | `size/2` | re-lays out at the new size and draws (§3.4) |
  | `bound/3` | takes a changed bound parameter, design variable or the selection (§3.5) |
  | `tick_interval/1`, `tick/2` | a running force simulation stepped on the host's ticks (§3.6) |

  **The value is pure** (§3.1): a transition does no I/O, reads no clock, starts no
  process and sends nothing, so equal inputs give equal values. **A transition that
  cannot draw is a fault the value holds, never a raise** (§3.1): the drawing it holds is
  kept and `faults` names what went wrong by path, which the Frame draws as `invalid`
  (§4.3).

  The fields of §3.1: `settings`, `context`, `document` (the canonical frame document),
  `compiled` (`Macaw.Frame.Compiled`), `compiled_for` (the size, the document's digest and
  the schemas' versions it was compiled for), `slots` (by slot, `%{delivery, table,
  schema}`), `cache` (the `Macaw.Frame.Pipeline` the layers' steps run through, holding
  the per-chunk `Macaw.Data.Operations.Cache`), `layouts` (each force step's warm
  simulation by graph, §3.6), `selection`, `drawing`, `token` and `faults`. Beside them
  `registry` is the registry of the Frame module that built it (§2.3), and `component` its
  name, the name its proxy routes are served under (spec/10 §8.1). `keyboard` is the
  keyboard's armed reach and the point it stands on (`Macaw.Frame.Keyboard`, spec/11
  §5.4), `nil` while unarmed; `crosshair` the crosshair's arrays while its hook is armed
  (`Macaw.Frame.Hooks.Crosshair`, spec/10 §7, §7.4), `nil` otherwise; `request/2` answers
  the keyboard's and the crosshair's requests.

  | `request/2` | answers a hook's `"arm"`, `"disarm"` or `"key"` request (spec/11 §5.6) |
  | `segments/1` | hands the runtime the drawing's binary segments, raw (spec/10 §6) |
  """

  alias Macaw.Component.Context
  alias Macaw.Data.{Delivery, Table}
  alias Macaw.Frame.{Compiled, Document, Pipeline, Read}
  alias Macaw.Frame.Value.Draw

  defstruct settings: %{},
            context: nil,
            document: nil,
            compiled: nil,
            compiled_for: nil,
            slots: %{},
            cache: nil,
            layouts: %{},
            selection: nil,
            drawing: nil,
            token: nil,
            faults: [],
            registry: nil,
            component: "macaw.frame",
            keyboard: nil,
            crosshair: nil

  @type t :: %__MODULE__{
          settings: map(),
          context: Context.t() | nil,
          document: map() | nil,
          compiled: Compiled.t() | nil,
          compiled_for: map() | nil,
          slots: %{String.t() => %{delivery: Delivery.t(), table: Table.t(), schema: term()}},
          cache: Pipeline.t() | nil,
          layouts: map(),
          selection: term(),
          drawing: map() | nil,
          token: String.t() | nil,
          faults: [{list(), term()}],
          registry: map() | nil,
          component: String.t(),
          keyboard: %{reach: Macaw.Frame.Reach.t(), at: term(), seq: integer()} | nil,
          crosshair: [{String.t(), String.t()}] | nil
        }

  @tick 16

  # -- init (§3.2) --------------------------------------------------------------------------

  @doc """
  The value of `settings` in `context` (§3.2): the document validated, its variables
  resolved at the values the settings give, its layer kinds and coordinate models
  resolved through the registry, and compiled at the context's size, theme and
  preferences; no delivery is held, so nothing is drawn until the first.

  Options: `registry:` the Frame module's registry (`Macaw.Frame`'s by default),
  `component:` the Frame module's name (`"macaw.frame"`), `metrics:` the text measurer
  everything that lays text out measures with (a module implementing
  `Macaw.Layers.Text.Metrics`, macaw_layers#59; `Macaw.Layers.Text.Estimate` without
  one, and any other module the fault `{:type, :metrics}` at `[:context, :metrics]`
  under `"design"`), and
  `from:` the value this one replaces (macaw_component spec/02 §7.1), whose pipeline (its
  cache and warm layouts) and drawing are carried, so a re-initialization keeps what still
  holds and shows its last drawing until the first delivery. A `from` that is no value of
  the same registry starts cold. A document the settings do not hold, or that does not
  compile, is held in `faults` under `["design"]`.
  """
  @spec init(map(), Context.t(), keyword()) :: t()
  def init(settings, context, opts \\ [])

  def init(settings, %Context{} = context, opts) when is_map(settings) and is_list(opts) do
    registry = Keyword.get_lazy(opts, :registry, &Macaw.Frame.__registry__/0)
    context = static_schemas(context, settings)

    value =
      carry(
        %__MODULE__{
          settings: settings,
          context: context,
          registry: registry,
          component: Keyword.get(opts, :component, "macaw.frame"),
          cache: Pipeline.new(registry.operations)
        },
        Keyword.get(opts, :from)
      )

    case compile(settings, context, registry, Keyword.get(opts, :metrics)) do
      {:ok, compiled, document} ->
        %{
          value
          | document: document,
            compiled: compiled,
            compiled_for: compiled_for(compiled, document, context.size),
            faults: contract(document, context)
        }
        |> then(&%{&1 | cache: Draw.checked(&1)})
        |> statics()

      {:error, faults} ->
        %{value | faults: under(["design"], faults)}
    end
  end

  def init(settings, context, opts) do
    %__MODULE__{
      settings: if(is_map(settings), do: settings, else: %{}),
      faults:
        for(
          {ok?, fault} <- [
            {is_map(settings), {["settings"], {:type, :map}}},
            {is_struct(context, Context), {["context"], {:type, :context}}},
            {is_list(opts), {["opts"], {:type, :keyword}}}
          ],
          not ok?,
          do: fault
        )
    }
  end

  # The document's contract on its slots' facts, held to each bound slot's schema
  # (spec/05 §1.3, spec/02 §7.3): a fact a schema lacks is the Frame's invalid at
  # `["sources", slot, "requires", field]` before anything draws. A slot the context
  # gives no schema for is not judged: its binding is the host's to check.
  defp contract(document, %Context{schemas: schemas, bindings: bindings, colors: colors}) do
    bound =
      for {slot, %Macaw.Data.Schema{} = schema} <- schemas || %{}, into: %{}, do: {slot, schema}

    # Each slot's schema read by its roles, so its requires and the facts the design reads
    # name the roles a surface binds.
    # An optional role the cell leaves unbound is no requirement: it draws without what it
    # adds (spec/13 §1.2).
    slots =
      document
      |> Map.get(:slots, %{})
      |> Map.take(Map.keys(bound))
      |> Map.new(fn {slot, node} ->
        {slot, unbound_optional(node, bound[slot], bindings, slot)}
      end)

    case Macaw.Frame.Document.Facts.check(
           Map.put(document, :slots, slots),
           by_role(bound, bindings || %{}),
           colors_by_role(colors, bindings || %{})
         ) do
      :ok ->
        []

      {:error, faults} ->
        for {[:slots, slot | rest], reason} <- faults, not match?({:no_schema, _}, reason) do
          {["sources", slot | Enum.map(rest, &to_string/1)], reason}
        end
    end
  end

  defp unbound_optional(
         %{requires: requires} = node,
         %Macaw.Data.Schema{fields: fields},
         bindings,
         slot
       )
       when is_map(requires) do
    binding = Map.get(bindings || %{}, slot) || %{}
    optional = Map.get(node, :optional) || []

    kept =
      Map.reject(requires, fn {role, _keys} ->
        role in optional and not Map.has_key?(binding, role) and not Map.has_key?(fields, role)
      end)

    %{node | requires: kept}
  end

  defp unbound_optional(node, _schema, _bindings, _slot), do: node

  # A slot of static rows the cell binds no source to (spec/02 §2.3, spec/13 §7.3) is read
  # as a source of the slot's own schema would deliver it: its declared fields at their
  # declared types, its identity from its `requires` (`Macaw.Frame.Read.schema/1`).
  defp static_schemas(%Context{} = context, %{"design" => %{slots: %{} = slots}}) do
    bound = context.bindings || %{}

    schemas =
      for {slot, node} <- slots,
          not Map.has_key?(bound, slot),
          not Map.has_key?(context.schemas || %{}, slot),
          schema = Read.schema(node),
          schema != nil,
          into: context.schemas || %{},
          do: {slot, schema}

    %{context | schemas: schemas}
  end

  defp static_schemas(context, _settings), do: context

  # Each slot's static rows held as its delivery, packed by column
  # (`Macaw.Frame.Read.static/1`), when the cell binds no source to the slot: a source
  # bound to it replaces them. A value holding any draws at once; rows that do not pack
  # are a fault at `["sources", slot]`.
  defp statics(%__MODULE__{compiled: %Compiled{design: design}, context: context} = value) do
    bound = context.bindings || %{}

    held =
      for {slot, node} <- Map.get(design, :slots) || %{},
          not Map.has_key?(bound, slot),
          answer = Read.static(node),
          answer != :none,
          do: {slot, answer}

    if held == [] do
      value
    else
      held
      |> Enum.reduce(value, fn
        {slot, {:ok, delivery}}, value ->
          entry = %{
            delivery: delivery,
            table: delivery.rows,
            schema: Map.get(context.schemas, slot)
          }

          %{value | slots: Map.put(value.slots, slot, entry)}

        {slot, {:error, reason}}, value ->
          fault(value, ["sources", slot], reason)
      end)
      |> Draw.draw()
    end
  end

  defp carry(value, %__MODULE__{registry: registry} = from) when registry == value.registry do
    %{
      value
      | cache: from.cache || value.cache,
        layouts: from.layouts,
        drawing: from.drawing,
        token: from.token
    }
  end

  defp carry(value, _from), do: value

  @doc """
  A request of the Frame's hooks (macaw_component spec/02 §7.3): `{answer, value}`, a
  geographic view's `Macaw.Frame.Hooks.View.handle/2`'s (spec/03 §8.4), a click's position
  `Macaw.Frame.Hooks.View.locate/2`'s (spec/01 §5.3), every other the
  keyboard's `Macaw.Frame.Keyboard.handle/2`'s (spec/11 §5.6).
  """
  @spec request(t(), term()) :: {map(), t()}
  def request(%__MODULE__{} = value, {"view", payload}),
    do: Macaw.Frame.Hooks.View.handle(value, payload)

  def request(%__MODULE__{} = value, {"locate", payload}),
    do: Macaw.Frame.Hooks.View.locate(value, payload)

  def request(%__MODULE__{} = value, request), do: Macaw.Frame.Keyboard.handle(value, request)

  @doc false
  # The settings' document compiled in a context's theme, size, schemas, preferences and
  # motion: `{:ok, compiled, document}` or the faults, by the document's paths. What
  # `init/3` and the budget (`Macaw.Frame.Budget`) compile alike.
  @spec compile(map(), map(), map(), module() | nil) ::
          {:ok, Compiled.t(), map()} | {:error, list()}
  def compile(settings, context, registry, metrics \\ nil)

  def compile(%{"design" => design} = settings, context, registry, metrics)
      when is_map(design) and not is_struct(design) do
    design = Macaw.Frame.Slots.expand(design, Map.get(context, :bindings))

    with {:ok, document} <- Document.check(design, registry: registry),
         {state, literal} = variables(document, settings),
         {:ok, compiled} <-
           Document.compile(
             design,
             %{
               theme: context.theme,
               size: context.size,
               schemas: by_role(context.schemas, Map.get(context, :bindings)),
               colors:
                 colors_by_role(Map.get(context, :colors, %{}), Map.get(context, :bindings)),
               sync: Map.get(settings, "sync"),
               units: Map.get(context.preferences, :units, :as_posted),
               zone: Map.get(context.preferences, :zone, "Etc/UTC"),
               metrics: metrics
             },
             registry: registry,
             vars:
               Map.merge(literal, Map.new(state, fn {name, _v} -> {name, {:state, name}} end)),
             motion: Map.get(context, :motion, :full)
           ),
         {:ok, compiled} <- bind_all(compiled, document, state),
         {:ok, _slots} <- Macaw.Frame.Slots.of(compiled, registry) do
      {:ok, compiled, document}
    end
  end

  def compile(%{"design" => _other}, _context, _registry, _metrics),
    do: {:error, [{[], {:type, :document}}]}

  def compile(_settings, _context, _registry, _metrics), do: {:error, [{[], :required}]}

  # Each slot's schema read by the design's roles (spec/02 §7.3): a fact names a slot's
  # role, so each role bound to a field holds that field's description under the role's
  # name, as the cell's binding renames the field's column (`Macaw.Frame.Columns.bound/2`).
  # The schema's version stays the source's: it is the same schema read through the
  # binding.
  @doc false
  @spec by_role(term(), term()) :: term()
  def by_role(schemas, bindings) when is_map(schemas) and is_map(bindings) do
    Map.new(schemas, fn
      {slot, %Macaw.Data.Schema{fields: fields} = schema} when is_map(fields) ->
        bound =
          for {role, field} <- Map.get(bindings, slot) || %{},
              is_binary(field),
              {:ok, description} <- [Map.fetch(fields, field)],
              do: {role, field, description}

        renamed =
          fields
          |> Map.drop(for {_role, field, _d} <- bound, do: field)
          |> Map.merge(Map.new(bound, fn {role, _field, d} -> {role, d} end))

        {slot, %{schema | fields: renamed, identity: nil}}

      other ->
        other
    end)
  end

  def by_role(schemas, _bindings), do: schemas

  @doc false
  # The page's colors (`Macaw.Component.Context`'s `colors`, keyed by field) read by the
  # roles `by_role/2` renames the fields to, so a `:colors` fact a design reads by a role
  # finds the colors of the field the role is bound to. A field's own key stays.
  @spec colors_by_role(map(), map() | nil) :: map()
  def colors_by_role(colors, bindings) when is_map(colors) and is_map(bindings) do
    roles =
      for {_slot, roles} <- bindings,
          is_map(roles),
          {role, field} <- roles,
          is_binary(field),
          {:ok, values} <- [Map.fetch(colors, field)],
          into: %{},
          do: {role, values}

    Map.merge(colors, roles)
  end

  def colors_by_role(colors, _bindings) when is_map(colors), do: colors

  # The settings' qualified values split by how each variable is bound (§5.4): a variable
  # with a default and a type other than `:term` is bound to state, so `bound/3` reaches it
  # at its paths; any other takes the settings' value as a literal.
  defp variables(document, settings) do
    declared = Map.get(document, :vars) || %{}

    Enum.reduce(declared, {%{}, %{}}, fn {name, declaration}, {state, literal} ->
      name = to_string(name)
      given = Map.fetch(settings, "vars." <> name)

      cond do
        bindable?(declaration) ->
          value = with({:ok, v} <- given, do: v, else: (_ -> Map.get(declaration, :default)))
          {Map.put(state, name, value), literal}

        match?({:ok, _}, given) ->
          {state, Map.put(literal, name, elem(given, 1))}

        true ->
          {state, literal}
      end
    end)
  end

  defp bindable?(declaration),
    do: Map.has_key?(declaration, :default) and Map.get(declaration, :type, :term) != :term

  # Each state-bound variable whose given value is not its default, applied at its paths.
  defp bind_all(compiled, document, state) do
    declared = Map.get(document, :vars) || %{}

    Enum.reduce_while(state, {:ok, compiled}, fn {name, value}, {:ok, compiled} ->
      default = declared |> Map.get(name, %{}) |> Map.get(:default)

      if value == default do
        {:cont, {:ok, compiled}}
      else
        case Compiled.bound(compiled, name, value) do
          {:ok, compiled} -> {:cont, {:ok, compiled}}
          {:error, faults} -> {:halt, {:error, faults}}
        end
      end
    end)
  end

  defp compiled_for(compiled, document, size) do
    %{
      size: size,
      digest:
        case Macaw.Base.Encoding.digest(document) do
          {:ok, digest} -> digest
          {:error, _faults} -> nil
        end,
      versions: compiled.versions
    }
  end

  # -- delivery (§3.3) ----------------------------------------------------------------------

  @doc """
  The value after one slot's delivery (§3.3): its rows held as the delivery's `Macaw.Data.Table`,
  never decoded or copied, and the drawing drawn again, each role read through the cell's
  binding (`Macaw.Frame.Columns.bound/2`). A delivery its slot cannot read
  (no such slot, rows that build no table, `{:rows, reason}`) is a fault at
  `["sources", slot]`, and one
  naming another version of the slot's schema than the value compiled for is
  `{:schema_version, slot, compiled, delivered}` there; either keeps the drawing held. A
  delivery whose table is `Macaw.Data.Table.equal?/2` to the one held answers the value as
  given, and so is one differing from it only in served facts that change no pixel
  (`stale`, `capped`, `reduced_by`, spec/05 §4.3). The next readable delivery of the
  compiled version clears the slot's fault.
  """
  @spec delivery(t(), String.t(), Delivery.t()) :: t()
  def delivery(%__MODULE__{compiled: nil} = value, _slot, _delivery), do: value

  def delivery(%__MODULE__{} = value, slot, %Delivery{} = delivery) when is_binary(slot) do
    at = ["sources", slot]

    with :ok <- contracted(value, slot),
         :ok <- declared(value, slot),
         :ok <- version(value, slot, delivery),
         {:ok, table} <- read(value, slot, delivery) do
      case Map.get(value.slots, slot) do
        %{table: held} = entry ->
          # Only the served facts that change the picture count (spec/05 §4.3): a
          # delivery differing in `stale`, `capped` or `reduced_by` alone draws nothing.
          if Read.drawn(entry.delivery) == Read.drawn(delivery) and Table.equal?(held, table) and
               not faulted?(value, at),
             do: value,
             else: received(value, slot, delivery, table)

        _other ->
          received(value, slot, delivery, table)
      end
    else
      {:error, reason} -> fault(value, at, reason)
      :held -> value
    end
  end

  def delivery(%__MODULE__{} = value, slot, _delivery) when is_binary(slot),
    do: fault(value, ["sources", slot], {:type, :delivery})

  def delivery(%__MODULE__{} = value, _slot, _delivery),
    do: fault(value, ["sources"], {:type, :slot})

  # A slot whose schema lacks a fact the document requires draws nothing (spec/05 §1.3):
  # its contract fault stands until the value is initialized with another schema.
  defp contracted(%__MODULE__{faults: faults}, slot) do
    if Enum.any?(faults, &match?({["sources", ^slot, "requires" | _], _}, &1)),
      do: :held,
      else: :ok
  end

  defp received(value, slot, delivery, table) do
    schema = Map.get(value.context.schemas, slot)
    slots = Map.put(value.slots, slot, %{delivery: delivery, table: table, schema: schema})
    %{value | slots: slots, faults: cleared(value.faults, ["sources", slot])} |> Draw.draw()
  end

  defp declared(%__MODULE__{compiled: compiled}, slot) do
    slots = Map.get(compiled.design, :slots) || %{}
    if Map.has_key?(slots, slot), do: :ok, else: {:error, {:unknown, :slot, slot}}
  end

  defp version(%__MODULE__{compiled_for: %{versions: versions}}, slot, %Delivery{schema: given}) do
    case Map.get(versions, slot) do
      nil -> :ok
      _compiled when given == nil -> :ok
      ^given -> :ok
      compiled -> {:error, {:schema_version, slot, compiled, given}}
    end
  end

  # A delivery's rows as its slot's table, never decoded or copied (spec/05 §4.2,
  # `Macaw.Frame.Read.table/3`): a delivery holding a table is used as it is; the roles
  # are read through the cell's binding when the layers draw (`Macaw.Frame.Columns.bound/2`).
  defp read(%__MODULE__{compiled: compiled, context: context}, slot, delivery) do
    node = compiled.design |> Map.get(:slots, %{}) |> Map.get(slot, %{})
    Read.table(delivery, node, Map.get(context.bindings, slot, %{}))
  end

  # -- size (§3.4) --------------------------------------------------------------------------

  @doc """
  The value at a new size `{width, height}` (§3.4): the compiled document's size-dependent
  part made again, carrying the warm layouts and the cache's parts, and the held
  deliveries drawn at once. A size equal to the held one answers the value as given; one
  that is no pair of positive numbers is a fault at `["size"]`.
  """
  @spec size(t(), {number(), number()}) :: t()
  def size(%__MODULE__{context: %Context{size: size}} = value, size), do: value

  def size(%__MODULE__{context: %Context{} = context} = value, {w, h} = size)
      when is_number(w) and is_number(h) and w > 0 and h > 0 do
    value = %{value | context: %{context | size: size}}

    case value.compiled do
      nil ->
        value

      compiled ->
        case Compiled.size(compiled, size) do
          {:ok, compiled} ->
            %{value | compiled: compiled, compiled_for: %{value.compiled_for | size: size}}
            |> Draw.draw()

          {:error, faults} ->
            %{value | faults: value.faults ++ under(["size"], faults)}
        end
    end
  end

  def size(%__MODULE__{} = value, _size), do: fault(value, ["size"], {:type, :size})

  # -- bound (§3.5) -------------------------------------------------------------------------

  @doc """
  The value after a changed bound input (§3.5): `"title"` and `"description"` are held
  and re-rendered, nothing drawn; `"vars.<name>"` re-resolves a state-bound variable at
  its paths (`Macaw.Frame.Compiled.bound/3`) and draws; `"selection"` is held and the data
  layers draw again. An unknown name answers the value as given, and a value of the wrong
  type is `{:type, type}` at `["settings", name]`, the drawing kept.
  """
  @spec bound(t(), String.t(), term()) :: t()
  def bound(%__MODULE__{} = value, name, new) when name in ["title", "description"] do
    if is_binary(new) or is_nil(new),
      do: %{value | settings: Map.put(value.settings, name, new)},
      else: fault(value, ["settings", name], {:type, :text})
  end

  # A geographic frame's moved view (spec/03 §8.4): the box redraws every geographic
  # frame in it, the tiles covered again; `nil` is the fit.
  def bound(%__MODULE__{} = value, "view", new) do
    case Macaw.Frame.Coordinates.Geographic.view_box(new) do
      {:ok, box} ->
        if box == Map.get(value.settings, "view"),
          do: value,
          else:
            Draw.draw(%{
              value
              | settings: Map.put(value.settings, "view", box),
                faults: cleared(value.faults, ["settings", "view"])
            })

      :error ->
        fault(value, ["settings", "view"], {:type, :box})
    end
  end

  def bound(%__MODULE__{} = value, "selection", selection) do
    if selection?(selection) do
      if selection == value.selection,
        do: value,
        else: Draw.draw(%{value | selection: selection})
    else
      fault(value, ["settings", "selection"], {:type, :identity})
    end
  end

  def bound(%__MODULE__{compiled: %Compiled{} = compiled} = value, "vars." <> name = key, new) do
    cond do
      not Map.has_key?(compiled.bound, name) ->
        value

      Map.get(compiled.values, name) == new ->
        value

      true ->
        case Compiled.bound(compiled, name, new) do
          {:ok, compiled} ->
            %{
              value
              | compiled: compiled,
                settings: Map.put(value.settings, key, new),
                faults: cleared(value.faults, ["settings", key])
            }
            |> Draw.draw()

          {:error, faults} ->
            %{
              value
              | faults:
                  cleared(value.faults, ["settings", key]) ++ under(["settings", key], faults)
            }
        end
    end
  end

  def bound(%__MODULE__{} = value, _name, _new), do: value

  defp selection?(nil), do: true
  defp selection?(%{} = selection) when not is_struct(selection), do: true
  defp selection?(list) when is_list(list), do: true
  defp selection?(scalar), do: is_binary(scalar) or is_number(scalar)

  # -- ticks (§3.6) -------------------------------------------------------------------------

  @doc """
  The milliseconds to the value's next step (§3.6): `16` while a force simulation of its
  drawing is still running, `nil` once every one has settled or there is none.
  """
  @spec tick_interval(t()) :: pos_integer() | nil
  def tick_interval(%__MODULE__{cache: %Pipeline{} = pipeline}),
    do: if(Pipeline.running?(pipeline), do: @tick, else: nil)

  def tick_interval(_value), do: nil

  @doc """
  The value one step on at the page's monotonic `ms` (§3.6): each running simulation steps
  once and the graph is drawn again. `ms` is given, never read; a value with nothing
  running answers itself.
  """
  @spec tick(t(), integer()) :: t()
  def tick(%__MODULE__{cache: %Pipeline{} = pipeline} = value, ms) when is_integer(ms) do
    if Pipeline.running?(pipeline),
      do: Draw.draw(%{value | cache: Pipeline.tick(pipeline)}),
      else: value
  end

  def tick(value, _ms), do: value

  # -- segments (spec/10 §6) --------------------------------------------------------------

  @doc """
  The drawing's binary segments as the runtime carries them (spec/10 §6, macaw_live
  spec/05 §9.1): `{token, [{key, token, bytes}]}`, the drawing's token and, in drawing
  order, every binary canvas's pieces and every incremental canvas's records as raw
  bytes, never Base64. A key is its canvas's prefix (`"c<i>/"`, the canvas element's
  `data-mw-segments`) and the segment's own key; a segment's token is that of the drawing
  it last changed in, so an unchanged one is not sent again. The runtime chooses each
  segment's carrier: Base64 in markup for a first render, a binary frame on a live
  stream. A value with no drawing answers `{"none", []}`; a drawing on SVG or the canvas
  commands alone, its token and no segment.

  It is the Frame module's `@impl` of macaw_component's optional `segments/1` callback
  (macaw_component spec/02 §7.6), and a socketless render carries the same drawing in its
  stream element (`Macaw.Frame.Render`).
  """
  @spec segments(t()) :: {String.t(), [{String.t(), String.t(), binary()}]}
  def segments(value), do: Macaw.Frame.Value.Segments.of(value)

  # -- faults ------------------------------------------------------------------------------

  @doc """
  The Frame's own drawn state (§4.3, `Macaw.Frame.Drawn.own/1`): `:invalid` while the
  value holds faults, `:capped` when a layer drew fewer of its rows than it was handed,
  `:live` otherwise.
  """
  @spec drawn(t()) :: :invalid | :capped | :live
  def drawn(value), do: Macaw.Frame.Drawn.own(value)

  defp fault(value, at, reason),
    do: %{value | faults: cleared(value.faults, at) ++ [{at, reason}]}

  defp faulted?(value, at), do: Enum.any?(value.faults, fn {path, _} -> path == at end)

  defp cleared(faults, at),
    do: Enum.reject(faults, fn {path, _} -> List.starts_with?(path, at) end)

  defp under(prefix, faults), do: for({path, reason} <- faults, do: {prefix ++ path, reason})
end
