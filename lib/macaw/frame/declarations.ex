defmodule Macaw.Frame.Declarations do
  @moduledoc """
  The Frame's configured declarations, derived from its compiled frame document (spec/01
  §2.2), copied from visualize's `Visualize.Observation.declared/2` and
  `Visualize.Event.declared/1`.

  `of(settings, registry)` reads the `design` setting and the `sync` setting and nothing
  else that varies: the document is validated and compiled through the Frame module's
  registry, every bindable parameter and variable at its default, and every declaration
  of §2.2's table follows from the result:

    * `slots`: one per slot the document declares, each role with its requirement
      (`type`, `window`, `identity`, `many`, `optional`) from its layers' channels,
      `Macaw.Frame.Slots.of/2` (spec/05 §1.2); two readings of a role sharing no type
      refuse the document;
    * `writes`: `selection` and `window` as the coordinate models and the document's
      `interaction` write them (§5.1), `window` only over a `:time` `x` until the
      standard window is widened (§9, `Macaw.Frame.Contract`);
    * `local`: the group's keys with their domain types, `%{}` with no `sync` (§5.2);
    * `events`: the Frame's own (`pick`, `brush`, `zoom`, `reset`, `view`), then each
      layer's in document order (§5.3);
    * `announces`: `"point"` with keyboard reach (a data layer), `"selection"` beside it
      when the Frame writes `selection`;
    * `observes`: `view` and `dwell`; `focus_item` with keyboard reach; `hover_item` and
      `activate` when a layer declares an event; `select` when it writes `selection`;
      `brush` when it brushes; in the vocabulary's order;
    * `requests`: the keyboard's `"arm"`, `"disarm"` and `"key"` with keyboard reach
      (spec/11 §5.6, `Macaw.Frame.Keyboard`), answered by the value's `request/2`;
    * `reading`: `:scan` for more than one data layer, a layer with a `series` channel or
      a facet frame, `:glance` otherwise;
    * `stylesheets` and `proxy_routes`: the document's generated sheets and its layers'
      routes; `isolation` `:contained`; `actions`, `shortcuts` `[]`; `words` and `access`
      `nil`.

  A fact (spec/02 §7.3) stands as a value of its key's shape, since no schema is bound
  when declarations are made: what the design declares follows from its shape.

  It is pure: equal settings answer equal declarations. A document that does not
  validate answers its faults, each at `["design" | path]`.
  """

  alias Macaw.Frame.{Contract, Document, Slots}
  alias Macaw.Frame.Document.Compile

  @observations Macaw.Component.observations()

  @doc """
  The declarations of a Frame's settings through its module's `registry` (§2.2):
  `{:ok, keyword}` for `Macaw.Component.Declarations.new/2`, or `{:error, faults}`, each
  fault at `["design" | path]`.
  """
  @spec of(term(), term()) :: {:ok, keyword()} | {:error, [{list(), term()}, ...]}
  def of(%{"design" => design} = settings, registry)
      when is_map(design) and not is_struct(design) and is_map(registry) do
    sync = Map.get(settings, "sync")

    case Document.compile(stand_in(design), %{sync: sync}, registry: registry) do
      {:ok, compiled} ->
        with {:ok, slots} <- Slots.of(compiled, registry) do
          {:ok, derived(compiled, Compile.declarations(compiled, sync), slots)}
        end
        |> under_design()

      {:error, faults} ->
        {:error, for({path, reason} <- faults, do: {["design" | path], reason})}
    end
  end

  def of(%{"design" => _design}, registry) when is_map(registry),
    do: {:error, [{["design"], {:type, :document}}]}

  def of(settings, registry) when is_map(settings) and is_map(registry),
    do: {:error, [{["design"], :required}]}

  def of(settings, _registry) when is_map(settings),
    do: {:error, [{[:registry], {:type, :registry}}]}

  def of(_settings, _registry), do: {:error, [{[:settings], {:type, :map}}]}

  # Each fact read as a value of its shape (spec/02 §7.3): declarations follow from the
  # settings alone, before any schema is bound, so a fact stands as what no schema decides
  # — a number `0`, a flag `false`, an empty list or map — and the
  # declared shape of the design is what compiles.
  defp stand_in(%Macaw.Frame.Fact{key: key}) do
    cond do
      key in [:target, :continuity] -> 0
      key in [:window, :identity] -> false
      Macaw.Frame.Fact.shape(key) == :list -> []
      Macaw.Frame.Fact.shape(key) == :map -> %{}
      true -> nil
    end
  end

  defp stand_in(%_{} = struct), do: struct
  defp stand_in(map) when is_map(map), do: Map.new(map, fn {k, v} -> {k, stand_in(v)} end)
  defp stand_in(list) when is_list(list), do: Enum.map(list, &stand_in/1)
  defp stand_in(leaf), do: leaf

  defp under_design({:ok, _declarations} = ok), do: ok

  defp under_design({:error, faults}),
    do: {:error, for({path, reason} <- faults, do: {["design" | path], reason})}

  defp derived(compiled, declared, slots) do
    design = compiled.design
    interaction = Map.get(design, :interaction) || %{}
    writes = writes(compiled, Keyword.get(declared, :writes, %{}))
    events = Keyword.get(declared, :events, [])
    data = Enum.filter(compiled.layers, &data_layer?/1)
    reach? = data != []
    selects? = Map.has_key?(writes, "selection")
    layer_events? = Enum.any?(compiled.layers, &(&1.events != []))

    announces =
      if(reach?, do: ["point"], else: []) ++ if(selects?, do: ["selection"], else: [])

    observes =
      Enum.filter(@observations, fn
        :view -> true
        :dwell -> true
        :focus_item -> reach?
        :hover_item -> layer_events?
        :activate -> layer_events?
        :select -> selects?
        :brush -> Map.get(interaction, :brush) != nil
        _other -> false
      end)

    [
      slots: slots(slots),
      writes: writes,
      local: Keyword.get(declared, :local, %{}),
      events: events,
      actions: [],
      announces: announces,
      observes: observes,
      requests:
        if(reach?, do: Macaw.Frame.Keyboard.requests(), else: []) ++
          if(Map.get(interaction, :pan) == true, do: Macaw.Frame.Hooks.View.requests(), else: []) ++
          if(Map.get(interaction, :locate) == true, do: ["locate"], else: []),
      shortcuts: [],
      reading: reading(compiled, data),
      words: nil,
      stylesheets: Keyword.get(declared, :stylesheets, []),
      proxy_routes: Keyword.get(declared, :proxy_routes, []),
      isolation: :contained,
      access: nil
    ]
  end

  defp data_layer?(%{slot: slot, kind: kind}), do: is_binary(slot) and kind != "tiles"
  defp data_layer?(_layer), do: false

  # Each slot's roles as macaw_component's requirements (spec/01 §1.3, spec/05 §1.2).
  defp slots(slots),
    do: Map.new(slots, fn {name, %{roles: roles}} -> {name, %{requires: roles}} end)

  # The `window` write until the standard window is widened (spec/01 §9, spec/05 §6.1,
  # §6.4, `Macaw.Frame.Contract`): only a frame brushing or zooming a `:time` `x` declares
  # it; a number `x` and a geographic view emit their events for a cell action to map.
  defp writes(compiled, writes) do
    if Map.has_key?(writes, "window") and not Contract.present?(:window_widened) and
         not time_window?(compiled),
       do: Map.delete(writes, "window"),
       else: writes
  end

  defp time_window?(%{models: models}) do
    Enum.any?(List.wrap(models && Map.values(models)), fn
      %Macaw.Frame.Coordinates.Model{module: module, scales: scales} = model ->
        module.writes(model) |> Map.has_key?("window") and
          Macaw.Frame.Writes.domain_type(Map.get(scales, "x")) == :time

      _other ->
        false
    end)
  end

  defp reading(compiled, data) do
    facet? =
      Enum.any?(compiled.model, fn {_name, %{name: name}} -> to_string(name) == "facet" end)

    series? = Enum.any?(data, &Map.has_key?(&1.channels, "series"))
    if length(data) > 1 or series? or facet?, do: :scan, else: :glance
  end
end
