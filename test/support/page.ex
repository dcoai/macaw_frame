defmodule Macaw.Frame.Test.Page do
  @moduledoc """
  A minimal test host of a surface (spec/05 §1.3, §2.4, §3, §6, §7): the core's and
  macaw_data's host rules restated over this package's dependencies, since macaw's core
  is no dependency of it. It holds sources (a table and its schema each), cells (a
  component, its settings, its slot bindings and its params bound to state), the
  surface's state and a ceiling, and it does what a host does around a Frame:

  - **checks every binding** through `Macaw.Component.Slot.check/3` against the
    component's declared slots, every fault at `[cell, slot, role]` at once, and fetches
    nothing for a cell that has one (`validate/1`);
  - **builds each slot's request** from the component's `order/2` (resolved in fields by
    `Macaw.Component.resolve_order/4`), `budget/4` and `reducer/4` in the cell's context,
    the surface's `window` for a source with a `:time` window field
    (`Macaw.Frame.Requests.windowed?/1`), and the params bound to state (a `box`);
  - **clamps** each budget to the ceiling (`Macaw.Data.Source.Finish.ceiling/2`) and
    **pools** the readers of one source and request into one fetch at the largest budget
    (`Finish.pooled/1`), each reader then reduced its own way (`Finish.reduce/5`), every
    fetch logged;
  - **applies events** to its state as the core's one rule writes them
    (`Macaw.Frame.Test.Surface.apply/3`), and a cell's actions (`set:` a state from an
    event's value), then re-fetches exactly the slots the change affects;
  - **hands the selection** to the cells reading it in their fields, links applied,
    only with the `:selection_fields` stand-in for macaw#340; without it, none.

  Sources finish everything a request asks (no capability is honored, so
  `Finish.finish/4` does it), so a window, a box and an order behave as macaw_data's.
  """

  alias Macaw.Component
  alias Macaw.Component.{Context, Slot}
  alias Macaw.Data.{Delivery, Schema, Table}
  alias Macaw.Data.Source.{Description, Finish, Request}
  alias Macaw.Frame.Requests
  alias Macaw.Frame.Test.Surface

  @now ~U[2026-01-01 12:00:00Z]

  defstruct sources: %{},
            cells: %{},
            state: %{},
            ceiling: 10_000,
            size: {400, 240},
            ratio: 1,
            links: [],
            stand_ins: [],
            values: %{},
            fetches: [],
            faults: [],
            now: @now,
            mode: :live

  @doc """
  A page: `sources:` `%{name => %{schema, table}}`; `cells:` `%{cell => %{module,
  settings, slots: %{slot => %{source, fields: %{role => field}}}, params: %{slot =>
  %{key => {:state, name}}}, vars: %{var => {:state, name}}, actions: %{event => {:set,
  state}}}}`; `state:` the declared
  state sources beside `selection` and `window`; `ceiling:`, `size:`, `ratio:`, `mode:`,
  `links:` (lists of fields the surface makes the same) and `stand_ins:`.
  """
  def new(opts) do
    page = struct(__MODULE__, opts)
    %{page | state: Map.merge(Surface.new(), page.state)}
  end

  @doc "Every cell's binding faults, `{[cell, slot, role], reason}`, at once."
  def validate(%__MODULE__{} = page) do
    for {cell, spec} <- Enum.sort(page.cells),
        fault <- binding_faults(page, spec, cell),
        do: fault
  end

  defp binding_faults(page, spec, cell) do
    {:ok, declarations} = Component.declarations(spec.module, spec.settings)

    for {slot, declared} <- declarations.slots,
        bound = Map.get(spec.slots, slot),
        bound != nil,
        %{schema: schema} = Map.fetch!(page.sources, bound.source),
        {:ok, built} = Slot.new(declared),
        {:error, faults} <- [Slot.check(built, schema, bound.fields)],
        {[role], reason} <- faults,
        do: {[cell, slot, role], reason}
  end

  @doc "The page started: every valid cell initialized and every slot fetched and delivered."
  def start(%__MODULE__{} = page) do
    faults = validate(page)
    invalid = faults |> Enum.map(fn {[cell | _], _} -> cell end) |> MapSet.new()

    page = %{page | faults: faults}

    values =
      for {cell, spec} <- page.cells, not MapSet.member?(invalid, cell), into: %{} do
        {cell, spec.module.init(settings(spec), context(page, spec))}
      end

    fetch(%{page | values: values}, all_slots(page, Map.keys(values)))
  end

  @doc "A cell's context on this page."
  def context(%__MODULE__{} = page, spec) do
    {:ok, context} =
      Context.new(
        mode: page.mode,
        instance: "cell",
        size: page.size,
        ratio: page.ratio,
        now: page.now,
        bindings: resolved(page, spec),
        schemas:
          Map.new(spec.slots, fn {slot, %{source: s}} -> {slot, page.sources[s].schema} end)
      )

    context
  end

  defp settings(spec) do
    {:ok, settings} = Component.settings(spec.module, spec.settings)
    settings
  end

  # Each slot's binding as `Slot.resolve/3` resolves it, an unbound window role reading
  # the window field.
  defp resolved(page, spec) do
    {:ok, declarations} = Component.declarations(spec.module, spec.settings)

    Map.new(spec.slots, fn {slot, bound} ->
      schema = page.sources[bound.source].schema

      fields =
        with %{} = declared <- Map.get(declarations.slots, slot),
             {:ok, built} <- Slot.new(declared),
             {:ok, fields} <- Slot.resolve(built, schema, bound.fields) do
          fields
        else
          _other -> bound.fields
        end

      {slot, fields}
    end)
  end

  defp all_slots(page, cells) do
    for cell <- cells, slot <- Map.keys(page.cells[cell].slots), do: {cell, slot}
  end

  @doc "The request a cell's slot asks, before the ceiling: `%Request{}` and the budget."
  def request(%__MODULE__{} = page, cell, slot) do
    spec = page.cells[cell]
    bound = spec.slots[slot]
    source = page.sources[bound.source]
    context = context(page, spec)
    settings = settings(spec)

    {:ok, budget} = Component.budget(spec.module, slot, settings, context)
    {:ok, reducer} = Component.reducer(spec.module, slot, settings, context)

    {:ok, order} =
      Component.resolve_order(spec.module, slot, settings, Map.get(context.bindings, slot, %{}))

    params = Map.get(Map.get(spec, :params, %{}), slot, %{})

    window =
      if Requests.windowed?(source.schema) do
        case page.state["window"] do
          %{from: from, to: to} -> [from, to]
          _none -> nil
        end
      end

    box =
      case Map.get(params, :box) do
        {:state, name} -> page.state[name]
        _none -> nil
      end

    {:ok, request} =
      Request.new(now: page.now, window: window, box: box, order: order, reduce: reducer)

    {request, budget}
  end

  @doc """
  The page after fetching `slots` (`{cell, slot}` pairs): each pool of one source and
  request fetched once at its readers' largest clamped budget and logged, each reader
  reduced to its own and handed its delivery.
  """
  def fetch(%__MODULE__{} = page, slots) do
    asked =
      for {cell, slot} <- slots, Map.has_key?(page.values, cell) do
        {request, budget} = request(page, cell, slot)
        {:ok, {clamped, cut?}} = Finish.ceiling(budget, host: page.ceiling)
        source = page.cells[cell].slots[slot].source

        %{
          cell: cell,
          slot: slot,
          source: source,
          request: %{request | budget: clamped},
          cut: cut?
        }
      end

    pools = Enum.group_by(asked, fn a -> {a.source, %{a.request | budget: nil, reduce: nil}} end)

    Enum.reduce(pools, page, fn {{name, shared}, readers}, page ->
      source = page.sources[name]
      pooled = Finish.pooled(Enum.map(readers, & &1.request))
      {:ok, description} = Description.new(schema: source.schema)
      fetched = Finish.finish(Delivery.new!(source.table), description, shared)
      log = %{source: name, budget: pooled, request: shared, readers: length(readers)}
      page = %{page | fetches: page.fetches ++ [log]}

      Enum.reduce(readers, page, fn reader, page ->
        delivery =
          with {:ok, fetched} <- fetched,
               {:ok, reduced} <- Finish.reduce(fetched, source.schema, reader.request) do
            {:ok, reduced}
          end

        case delivery do
          {:ok, delivery} ->
            spec = page.cells[reader.cell]
            value = spec.module.delivery(page.values[reader.cell], reader.slot, delivery)
            %{page | values: Map.put(page.values, reader.cell, value)}

          {:error, faults} ->
            %{page | faults: page.faults ++ [{[reader.cell, reader.slot], faults}]}
        end
      end)
    end)
  end

  @doc """
  The page after `event` from `cell`: the state the core's rule and the cell's actions
  write, then exactly the affected slots fetched, and the selection handed where the
  stand-in is given.
  """
  def event(%__MODULE__{} = page, cell, {:ok, event}), do: event(page, cell, event)

  def event(%__MODULE__{} = page, cell, %Macaw.Data.Event{} = event) do
    spec = page.cells[cell]
    {:ok, declarations} = Component.declarations(spec.module, spec.settings)
    {:ok, state} = Surface.apply(page.state, declarations, event)

    state =
      case Map.get(Map.get(spec, :actions, %{}), event.name) do
        {:set, name} -> Map.put(state, name, action_value(event))
        nil -> state
      end

    changed(page, state)
  end

  @doc """
  The page after a control's event sets a state source to `value` (macaw spec/03 §1.7):
  the affected slots fetched, and each cell's variable bound to it handed the new value
  through `bound/3` (`vars: %{name => {:state, state}}`).
  """
  def set_state(%__MODULE__{} = page, name, value),
    do: changed(page, Map.put(page.state, name, value))

  defp changed(page, state) do
    changed = for {k, v} <- state, Map.get(page.state, k) != v, do: k
    page = %{page | state: state}
    page = fetch(page, affected(page, changed))
    page = rebind(page, changed)
    if "selection" in changed, do: hand_selection(page), else: page
  end

  defp rebind(page, changed) do
    values =
      Map.new(page.values, fn {cell, value} ->
        spec = page.cells[cell]

        value =
          for {var, {:state, name}} <- Map.get(spec, :vars, %{}),
              name in changed,
              reduce: value do
            value -> spec.module.bound(value, "vars." <> var, page.state[name])
          end

        {cell, value}
      end)

    %{page | values: values}
  end

  defp action_value(%{value: %{box: box}}), do: box
  defp action_value(%{identity: identity}) when identity != nil, do: identity
  defp action_value(%{value: []}), do: nil
  defp action_value(%{value: value}), do: value

  @doc """
  The slots a change of state keys affects (macaw spec/03 §1.5): for `window`, every slot
  whose source has a `:time` window field; for a declared state, every slot whose params
  bind it.
  """
  def affected(%__MODULE__{} = page, keys) do
    for {cell, spec} <- Enum.sort(page.cells),
        Map.has_key?(page.values, cell),
        {slot, bound} <- Enum.sort(spec.slots),
        Enum.any?(keys, fn
          "window" -> Requests.windowed?(page.sources[bound.source].schema)
          "selection" -> false
          key -> {:state, key} in Map.values(Map.get(Map.get(spec, :params, %{}), slot, %{}))
        end),
        do: {cell, slot}
  end

  defp hand_selection(page) do
    if :selection_fields in page.stand_ins do
      selection = fields(page.state["selection"], page.links)

      values =
        Map.new(page.values, fn {cell, value} ->
          {cell, page.cells[cell].module.bound(value, "selection", selection)}
        end)

      %{page | values: values}
    else
      page
    end
  end

  @doc "A selection's identity in a cell's fields (spec/05 §7.1), each linked field beside."
  def fields(nil, _links), do: nil

  def fields(identity, links) when is_map(identity) do
    identity
    |> Enum.sort()
    |> Enum.map(fn {field, value} ->
      linked = Enum.find(links, [field], &(field in &1))
      %{fields: Enum.uniq([field | linked]), value: value}
    end)
  end

  @doc "The fetches logged for a source."
  def fetches(%__MODULE__{fetches: fetches}, source),
    do: for(f <- fetches, f.source == source, do: f)

  @doc """
  The built-in table of the core, restated (macaw spec/05): a `<table>` of a cell's
  delivered rows, a row holding the surface's selection `aria-selected="true"`.
  """
  def table(%__MODULE__{} = page, rows) when is_list(rows) do
    selection = page.state["selection"]

    body =
      Enum.map_join(rows, "", fn row ->
        selected? =
          is_map(selection) and Enum.all?(selection, fn {f, v} -> Table.get(row, f) == v end)

        cells = row |> Enum.sort() |> Enum.map_join("", fn {_k, v} -> "<td>#{v}</td>" end)
        ~s(<tr aria-selected="#{selected?}">#{cells}</tr>)
      end)

    "<table>#{body}</table>"
  end

  @doc "A source: a schema of `fields` and a table of `rows`."
  def source(fields, rows) do
    schema = Schema.new!(fields)
    {:ok, table} = Table.from(rows)
    %{schema: schema, table: table}
  end
end
