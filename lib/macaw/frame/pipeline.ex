defmodule Macaw.Frame.Pipeline do
  @moduledoc """
  Running the layers' steps (spec/04 §7.3, spec/05 §5.2): each layer's steps are one list,
  data and spatial steps in any order, validated together by
  `Macaw.Data.Operations.validate/3` against the Frame's operations registry with the
  frame's context, and run in order through `Macaw.Data.Operations`: a column-native step
  through the held `Macaw.Data.Operations.Cache`, so a delivery of a chunked table re-runs
  only the chunks that changed, any other by its `run/3`.

  **A plain value the Frame holds** (`t:t/0`), passed back each time, with no process,
  ETS or clock. `new/1` makes one from the registry; `run/3` runs every layer and answers
  each layer's table, or its faults, with the value to hold next:

      pipeline = Pipeline.new(registry)
      {[{:ok, table}], pipeline} = Pipeline.run(pipeline, [%{steps: steps, table: slot}], context)

  The context is the model's `context/1` (spec/03): `frame: %{width, height, center}`,
  `projection` and `prepared` where the model has them, with `now`, `schema` and `sources`
  as the Frame gives them. A layer's own `context:` (its slot's `schema`) is merged over it.

  - **Once per delivery.** A step's result is held under its key: the key of what it
    reads (its input table's chunks by version, or the step before it), the step's
    identity (`Macaw.Data.Operations.step_digest/2` of the checked node, a frame-bound
    `"plot"` already the width), and the parts of the context the step reads: its
    `needs/0` (`frame`, `projection`) and the keys its `reads/0` names (`now`, `schema`,
    `scale`, `level`, `sources`). So a second run over one delivery runs no step, a resize
    re-runs only the steps that read the frame and what follows them, and a render never
    runs one: `now` is the context's, never a clock read.
  - **Shared prefixes.** Two layers whose step lists are identical up to some step have
    one key up to it, so the prefix runs once: two layers over `stack(fields)` of one slot
    run the stack once.
  - **Prepared once.** A step with `prepare/3` (the `force` layout) is prepared once per
    graph, under its `key/1` where it has one (the node without `output`), so every layer
    reading one graph reads one layout, and the next delivery's preparation is given the
    last as `warm`.
  - **Faults are values.** A step's fault stops its own layer, answered as
    `{:error, faults}` at `[:layers, i, :data, :steps, j | key]`; every other layer's
    table is answered.

  `last/1` says what the last run did: the steps it ran and the steps it reused.
  """

  alias Macaw.Data.Operations
  alias Macaw.Data.Operations.{Cache, Registry, Step}
  alias Macaw.Data.Table
  alias Macaw.Data.Table.Chunk
  alias Macaw.Draw.Layout.Force, as: Simulation

  defstruct registry: nil,
            memo: %{},
            checked: %{},
            prepared: %{},
            cache: %Cache{},
            last: %{ran: 0, reused: 0}

  @typedoc "The value the Frame holds from delivery to delivery."
  @type t :: %__MODULE__{
          registry: Registry.t(),
          memo: %{term() => {:ok, Table.t()} | {:error, {term(), term()}}},
          checked: %{term() => {:ok, [map()]} | {:error, list()}},
          prepared: %{term() => term()},
          cache: Cache.t(),
          last: %{ran: non_neg_integer(), reused: non_neg_integer()}
        }

  @typedoc "A layer's steps and the table of its slot, with its own context."
  @type layer :: %{
          required(:steps) => [map()],
          required(:table) => Table.t(),
          optional(:context) => map()
        }

  @typedoc "A layer's answer: its table after every step, or its faults at its path."
  @type answer :: {:ok, Table.t()} | {:error, [{list(), term()}, ...]}

  @doc "A pipeline over the operations `registry` (`Macaw.Frame.Layers.operations/1`)."
  @spec new(Registry.t()) :: t() | {:error, [{list(), term()}, ...]}
  def new(%Registry{} = registry), do: %__MODULE__{registry: registry}
  def new(_registry), do: {:error, [{[:registry], {:type, :registry}}]}

  @doc "What the last `run/3` did: `%{ran: steps run, reused: steps whose result was held}`."
  @spec last(t()) :: %{ran: non_neg_integer(), reused: non_neg_integer()}
  def last(%__MODULE__{last: last}), do: last

  @doc """
  Every layer's steps run over its table with `context` (spec/04 §7.3): `{answers,
  pipeline}`, one answer per layer in order, and the value to hold for the next run, which
  keeps only what this run read.
  """
  @spec run(t(), [layer()], map()) :: {[answer()], t()} | {:error, [{list(), term()}, ...]}
  def run(%__MODULE__{} = pipeline, layers, context) when is_list(layers) and is_map(context) do
    state = %{
      pipeline: pipeline,
      memo: %{},
      checked: %{},
      prepared: %{},
      cache: pipeline.cache,
      tables: [],
      ran: 0,
      reused: 0
    }

    {answers, state} =
      layers
      |> Enum.with_index()
      |> Enum.map_reduce(state, fn {layer, i}, state -> layer(layer, i, context, state) end)

    {answers,
     %{
       pipeline
       | memo: state.memo,
         checked: state.checked,
         prepared: state.prepared,
         cache: Cache.prune(state.cache, state.tables),
         last: %{ran: state.ran, reused: state.reused}
     }}
  end

  def run(%__MODULE__{}, layers, context) do
    {:error,
     if(is_list(layers), do: [], else: [{[:layers], {:type, :list}}]) ++
       if(is_map(context), do: [], else: [{[:context], {:type, :map}}])}
  end

  def run(_pipeline, _layers, _context), do: {:error, [{[:pipeline], {:type, :pipeline}}]}

  @doc """
  The pipeline with every layer's steps checked in `context` and held (spec/05 §5.2): what
  `run/3` would check first, done once when the value is made, so a delivery under the
  same context runs no check. Each layer is `%{steps, context}`; a table is not read.
  """
  @spec check(t(), [map()], map()) :: t()
  def check(%__MODULE__{} = pipeline, layers, context) when is_list(layers) and is_map(context) do
    state = %{pipeline: pipeline, checked: %{}}

    state =
      Enum.reduce(layers, state, fn
        %{steps: steps} = layer, state when is_list(steps) ->
          {_checked, state} =
            checked(steps, Map.merge(context, Map.get(layer, :context) || %{}), state)

          state

        _layer, state ->
          state
      end)

    %{pipeline | checked: Map.merge(pipeline.checked, state.checked)}
  end

  def check(pipeline, _layers, _context), do: pipeline

  @doc """
  Whether a prepared layout of the last run is still settling (spec/01 §3.6): a force
  simulation `Macaw.Draw.Layout.Force.running?/1` holds for.
  """
  @spec running?(t()) :: boolean()
  def running?(%__MODULE__{prepared: prepared}),
    do: Enum.any?(simulations(prepared), &Simulation.running?/1)

  def running?(_pipeline), do: false

  @doc """
  One step of every running layout (spec/01 §3.6): each prepared simulation that is still
  `running?/1` steps once, held as the preparation of its graph, and every step result is
  let go so the next `run/3` draws from the stepped positions; a settled simulation and
  every chunk part of the cache are kept. A pipeline with nothing running answers itself.
  """
  @spec tick(t()) :: t()
  def tick(%__MODULE__{prepared: prepared, memo: memo} = pipeline) do
    if running?(pipeline) do
      stepped = Map.new(prepared, fn {group, graphs} -> {group, stepped(graphs)} end)

      memo =
        for {{:prepared, _before, group, _reads} = key, value} <- memo, into: %{} do
          {key, if(Map.has_key?(stepped, group), do: Map.fetch!(stepped, group), else: value)}
        end

      %{pipeline | prepared: stepped, memo: memo}
    else
      pipeline
    end
  end

  def tick(pipeline), do: pipeline

  defp simulations(prepared) do
    for {_group, %{} = graphs} <- prepared,
        not is_struct(graphs),
        {_key, %{simulation: %Simulation{} = sim}} <- graphs,
        do: sim
  end

  defp stepped(%{} = graphs) when not is_struct(graphs) do
    Map.new(graphs, fn
      {key, %{simulation: %Simulation{} = sim} = layout} ->
        if Simulation.running?(sim),
          do: {key, %{layout | simulation: Simulation.step(sim, 1)}},
          else: {key, layout}

      other ->
        other
    end)
  end

  defp stepped(other), do: other

  # -- one layer ---------------------------------------------------------------------------

  defp layer(%{steps: steps, table: %Table{} = table} = layer, i, context, state)
       when is_list(steps) do
    context = Map.merge(context, Map.get(layer, :context) || %{})
    {checked, state} = checked(steps, context, state)

    case checked do
      {:ok, nodes} ->
        steps(nodes, table, context, i, state)

      {:error, faults} ->
        {{:error,
          for({path, reason} <- faults, do: {[:layers, i, :data, :steps | path], reason})}, state}
    end
  end

  defp layer(_layer, i, _context, state),
    do: {{:error, [{[:layers, i], {:type, :layer}}]}, state}

  # The steps checked once per shape of the context: what validation reads of it is which
  # needs it holds and the frame's width.
  defp checked(steps, context, state) do
    width = get_in(context, [Access.key(:frame, %{}), Access.key(:width)])
    key = {steps, context |> Map.keys() |> Enum.sort(), width}

    case held(state, :checked, key) do
      {:ok, checked} ->
        {checked, put_in(state, [:checked, key], checked)}

      :error ->
        checked = Operations.validate(state.pipeline.registry, steps, context)
        {checked, put_in(state, [:checked, key], checked)}
    end
  end

  defp steps(nodes, table, context, i, state) do
    start = {:input, identity(table)}

    nodes
    |> Enum.with_index()
    |> Enum.reduce_while({{:ok, table}, start, state}, fn {node, j},
                                                          {{:ok, input}, before, state} ->
      {:ok, module} = Operations.transform(state.pipeline.registry, node["op"])
      key = {before, digest(state, node), reads(module, context)}
      {answer, state} = step(module, node, input, context, before, key, state)

      case answer do
        {:ok, output} ->
          {:cont, {{:ok, output}, key, state}}

        {:error, {at, reason}} ->
          {:halt, {{:error, [{[:layers, i, :data, :steps, j, at], reason}]}, key, state}}
      end
    end)
    |> then(fn {answer, _key, state} -> {answer, state} end)
  end

  # One step: its held result, or the step run and held.
  defp step(module, node, input, context, before, key, state) do
    case held(state, :memo, key) do
      {:ok, answer} ->
        state = carried(module, node, state)

        {answer,
         %{
           state
           | memo: Map.put(state.memo, key, answer),
             reused: state.reused + 1,
             tables: tables(input, answer) ++ state.tables
         }}

      :error ->
        {context, state} = prepared(module, node, input, context, before, state)
        {answer, state} = ran(module, node, input, context, state)

        {answer,
         %{
           state
           | memo: Map.put(state.memo, key, answer),
             ran: state.ran + 1,
             tables: tables(input, answer) ++ state.tables
         }}
    end
  end

  # The tables a step read and answered: the cache keeps their chunks' parts.
  defp tables(input, {:ok, output}), do: [input, output]
  defp tables(input, _fault), do: [input]

  # A held step's preparation carried to the next run, so its graph stays warm.
  defp carried(module, node, state) do
    case group(module, node) do
      nil ->
        state

      group ->
        case Map.fetch(state.pipeline.prepared, group) do
          {:ok, prepared} -> %{state | prepared: Map.put_new(state.prepared, group, prepared)}
          :error -> state
        end
    end
  end

  # What a step with `prepare/3` is prepared under across deliveries: its `key/1` where it
  # has one, else its node; `nil` for a step without.
  defp group(module, node) do
    cond do
      not function_exported?(module, :prepare, 3) -> nil
      function_exported?(module, :key, 1) -> {module, module.key(node)}
      true -> {module, node}
    end
  end

  defp ran(module, node, input, context, state) do
    if Step.step?(module) do
      case Cache.run(state.cache, module, node, input, context) do
        {:ok, output, cache} -> {{:ok, output}, %{state | cache: cache}}
        {:error, fault} -> {{:error, fault}, state}
      end
    else
      case module.run(node, input, context) do
        %Table{} = output -> {{:ok, output}, state}
        {:error, {key, reason}} when is_binary(key) -> {{:error, {key, reason}}, state}
        _other -> {{:error, {"op", :not_a_table}}, state}
      end
    end
  end

  # A step with `prepare/3` reads its preparation from the context's `prepared`: made
  # once per graph over the same input, and given the last delivery's as `warm`.
  defp prepared(module, node, input, context, before, state) do
    case group(module, node) do
      nil ->
        {context, state}

      group ->
        key = {:prepared, before, group, reads(module, context)}

        prepared =
          case held(state, :memo, key) do
            {:ok, prepared} ->
              prepared

            :error ->
              warm = Map.get(state.prepared, group) || Map.get(state.pipeline.prepared, group)
              module.prepare([node], input, Map.put(context, :warm, warm))
          end

        state = %{state | memo: Map.put(state.memo, key, prepared)}
        state = if is_map(prepared), do: put_in(state, [:prepared, group], prepared), else: state
        {Map.put(context, :prepared, prepared), state}
    end
  end

  # What this run already holds, else what the last run left.
  defp held(state, field, key) do
    case Map.fetch(Map.fetch!(state, field), key) do
      {:ok, value} -> {:ok, value}
      :error -> Map.fetch(Map.fetch!(state.pipeline, field), key)
    end
  end

  # The step's identity: its checked node's digest, or the node itself where it holds a
  # term with none.
  defp digest(state, node) do
    case Operations.step_digest(state.pipeline.registry, node) do
      {:ok, digest} -> digest
      {:error, _fault} -> node
    end
  end

  # The parts of the context a step reads: its needs, and the keys its `reads/0` names.
  defp reads(module, context) do
    keys =
      module.needs() ++ if(function_exported?(module, :reads, 0), do: module.reads(), else: [])

    keys |> Enum.uniq() |> Enum.sort() |> Enum.map(&{&1, Map.get(context, &1)})
  end

  # A delivery's identity: its columns and each chunk's id and version where every chunk
  # has one (no hashing on lookup), else its content digest.
  defp identity(%Table{} = table) do
    views =
      for {chunk, first, count} <- Table.chunks(table),
          do: {Chunk.id(chunk), Chunk.version(chunk), first, count}

    if Enum.any?(views, fn {_id, version, _first, _count} -> is_nil(version) end),
      do: {:digest, Table.digest(table)},
      else: {Operations.columns(table), views}
  end
end
