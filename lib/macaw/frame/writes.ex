defmodule Macaw.Frame.Writes do
  @moduledoc """
  What a model writes (spec/03 §5): a Frame changes the page only by emitting events, and
  the host applies them to the page's state.

  - **Standard writes** (§5.1): a model's `writes/1` answers `%{"selection" => :identity}`
    where a pick of a row with a declared identity is possible, and `%{"window" =>
    :window}` where a brush, a zoom or a view writes the window. `union/1` is the Frame's
    declaration over its frames.
  - **`:local` keys** (§5.2, `keys/2`): named by the cell's `sync` group, `<group>`,
    `<group>.brush`, `<group>.item` and `<group>.view`, each with its domain type; none
    without a group. They carry domain values, never pixels.
  - **Gestures as events** (§5.3): a finished gesture, already in domain units, becomes a
    `Macaw.Data.Event`: `"brush"` and `"zoom"` with `%{from, to}` ascending, `"reset"` with
    `nil`, `"pick"` with the row's declared fields as `[field, value]` pairs and its
    declared identity, `"view"` with `%{box: %{west, south, east, north}}`. The five
    names are reserved (`reserved/0`).

  A gesture is a map: `kind` (`:brush`, `:zoom`, `:pan`, `:reset`, `:pick`, `:view`),
  `instance` (the context's instance) and `time` (the holder's now), and by kind `from`
  and `to` (domain values), `served` (`%{from, to}`, the delivery's served window), `row`
  and `schema` (a pick's typed row and its slot's schema), `box` (a view's). This replaces
  visualize's `Visualize.Board.Server.brush/2` and `select/2` and the sync bus's payloads.
  """

  alias Macaw.Data.Event
  alias Macaw.Data.Schema, as: SlotSchema
  alias Macaw.Draw.Scale
  alias Macaw.Frame.Coordinates.Model

  @reserved ["brush", "zoom", "reset", "pick", "view"]

  @typedoc "An event the Frame emits."
  @type event :: Event.t()

  @doc """
  The runtime's reserved event names (§5.3): a layer's declared event may not use them.

      iex> Macaw.Frame.Writes.reserved()
      ["brush", "zoom", "reset", "pick", "view"]
  """
  @spec reserved() :: [String.t(), ...]
  def reserved, do: @reserved

  @doc "Whether a name is reserved, read by spelling."
  @spec reserved?(term()) :: boolean()
  def reserved?(name) when is_binary(name), do: name in @reserved
  def reserved?(name) when is_atom(name), do: Atom.to_string(name) in @reserved
  def reserved?(_name), do: false

  @doc """
  The Frame's `writes` declaration (§5.1): the union of its realized frames' `writes/1`.
  """
  @spec union(term()) :: %{String.t() => :identity | :window}
  def union(models) when is_list(models) or is_map(models) do
    models
    |> then(&if(is_map(&1), do: Map.values(&1), else: &1))
    |> Enum.filter(&is_struct(&1, Model))
    |> Enum.reduce(%{}, fn %Model{module: module} = model, acc ->
      Map.merge(acc, module.writes(model))
    end)
  end

  def union(_models), do: %{}

  @doc """
  The `selection` write a model declares (§5.1): `%{"selection" => :identity}` when the
  design's interaction picks on this frame and a layer reads a slot with a declared
  identity, else `%{}`.
  """
  @spec selection(Model.t()) :: %{optional(String.t()) => :identity}
  def selection(%Model{writes_from: from}) do
    if Map.get(from, :identity) == true and
         Map.get(Map.get(from, :interaction, %{}), :pick) == true,
       do: %{"selection" => :identity},
       else: %{}
  end

  @doc """
  The `:local` keys of a sync group (§5.2): each of `keys` (`:value` with its domain type,
  `:brush`, `:item`, `:view`) under the group's name; `%{}` with no group.
  """
  @spec keys(term(), term()) :: %{String.t() => atom()}
  def keys(group, keys) when is_binary(group) and group != "" and is_list(keys) do
    Map.new(keys, fn
      {:value, type} -> {group, type}
      :brush -> {group <> ".brush", :window}
      :item -> {group <> ".item", :identity}
      :view -> {group <> ".view", :box}
    end)
  end

  def keys(_group, _keys), do: %{}

  @doc """
  What a frame draws following a key of its group (§5.2): `{:value, v}` the crosshair at
  `x(v)` across the plot; `{:brush, %{from, to}}` the band between them; `{:item,
  identity}` an outline of every keyed element of `scene` whose row has the identity
  (`identities` maps `{layer, row}` to a row's identity); `{:view, box}` the geographic
  model's view moved to the box (its projection fitted to it). `nil` for a value the
  model cannot follow.
  """
  @spec follow(Model.t(), term(), keyword()) :: Macaw.Draw.IR.Element.t() | Model.t() | nil
  def follow(%Model{} = model, followed, opts \\ []) do
    alias Macaw.Draw.IR.Element

    x = Map.get(model.scales, "x")

    case followed do
      {:value, value} ->
        with %{} <- x,
             p when is_number(p) <- Scale.apply(x, value),
             do:
               Element.group([Element.line(p, 0, p, model.plot.height)],
                 attrs: %{class: "mw-crosshair"}
               ),
             else: (_ -> nil)

      {:brush, %{from: from, to: to}} ->
        with %{} <- x,
             a when is_number(a) <- Scale.apply(x, from),
             b when is_number(b) <- Scale.apply(x, to),
             do:
               Element.group([Element.rect(min(a, b), 0, abs(b - a), model.plot.height)],
                 attrs: %{class: "mw-brush"}
               ),
             else: (_ -> nil)

      {:item, identity} ->
        identities = Keyword.get(opts, :identities, %{})
        index = Macaw.Frame.Hit.index(Keyword.get(opts, :scene, Element.group([])))

        boxes =
          for %{layer: layer, items: items} <- index,
              [row, kind | shape] <- items,
              Map.get(identities, {layer, row}) == identity,
              do: outline(kind, shape)

        Element.group(boxes, attrs: %{class: "mw-outline"}, style: %{fill: :none})

      {:view, %{west: w, south: s, east: e, north: n}} when model.projection != nil ->
        box = %{west: w, south: s, east: e, north: n}
        size = {model.plot.width, model.plot.height}

        case Macaw.Draw.Geo.Viewport.fit_box(model.projection, size, box, []) do
          %Macaw.Draw.Geo.Projection{} = projection -> %{model | projection: projection}
          _refused -> nil
        end

      _other ->
        nil
    end
  end

  defp outline("r", [x, y, w, h]), do: Macaw.Draw.IR.Element.rect(x, y, w, h)

  defp outline("c", [cx, cy, r]),
    do: Macaw.Draw.IR.Element.new(:circle, attrs: %{cx: cx, cy: cy, r: r})

  defp outline("p", [x, y, w, h | _rest]), do: Macaw.Draw.IR.Element.rect(x, y, w, h)

  @doc "The domain type a scale's values have on the bus: `:time` or `:number`, `nil` for neither."
  @spec domain_type(term()) :: :time | :number | nil
  def domain_type(%Scale.Time{}), do: :time
  def domain_type(%Scale.Linear{}), do: :number
  def domain_type(_scale), do: nil

  # -- events (§5.3) -----------------------------------------------------------------------

  @doc "An event of the model's frame, `{:ok, event}`, or `:none` when it cannot be built."
  @spec event(Model.t(), map(), String.t(), term(), map() | nil) :: {:ok, event()} | :none
  def event(%Model{frame: frame}, gesture, name, value, identity) do
    attrs = %{
      name: name,
      instance: Map.get(gesture, :instance),
      time: Map.get(gesture, :time),
      initiator: :visitor,
      element: %{frame: frame, item: Map.get(gesture, :item), path: []},
      identity: identity,
      value: value
    }

    case Event.new(attrs) do
      {:ok, event} -> {:ok, event}
      {:error, _faults} -> :none
    end
  end

  @doc """
  A pick (§5.3): the row's declared fields as `[field, value]` pairs in declared order and
  its declared identity as a map of field to value; a pick of nothing (no row) is `[]` and
  `nil`. A row with no declared identity carries `nil` and its list.
  """
  @spec pick(Model.t(), map()) :: {:ok, event()} | :none
  def pick(model, gesture) do
    case {Map.get(gesture, :row), Map.get(gesture, :schema)} do
      {%{} = row, %SlotSchema{} = schema} ->
        fields = schema.fields |> Map.keys() |> Enum.sort()
        value = for field <- fields, Map.has_key?(row, field), do: [field, Map.fetch!(row, field)]

        identity =
          case SlotSchema.identity(schema) do
            [] ->
              nil

            names ->
              if Enum.all?(names, &(Map.get(row, &1) != nil)),
                do: Map.new(names, &{&1, Map.fetch!(row, &1)})
          end

        event(model, gesture, "pick", value, identity)

      {%{} = row, nil} ->
        event(
          model,
          gesture,
          "pick",
          row |> Enum.sort() |> Enum.map(fn {k, v} -> [k, v] end),
          nil
        )

      _nothing ->
        event(model, gesture, "pick", [], nil)
    end
  end

  @doc "A finished brush (§5.3): `\"brush\"` with `%{from, to}` ascending, `nil` identity."
  @spec brush(Model.t(), map()) :: {:ok, event()} | :none
  def brush(model, %{from: from, to: to} = gesture),
    do: event(model, gesture, "brush", ascending(from, to), nil)

  def brush(_model, _gesture), do: :none

  @doc """
  A finished zoom or pan of `x` (§5.3, §6.4): `"zoom"` with the extent when it needs more
  detail (it reaches outside the `served` window or spans less than half of it), else
  `:none`: the client's transform of what is drawn.
  """
  @spec zoom(Model.t(), map()) :: {:ok, event()} | :none
  def zoom(model, %{from: from, to: to} = gesture) do
    %{from: lo, to: hi} = extent = ascending(from, to)

    if needs_detail?(lo, hi, Map.get(gesture, :served)),
      do: event(model, gesture, "zoom", extent, nil),
      else: :none
  end

  def zoom(_model, _gesture), do: :none

  defp needs_detail?(lo, hi, %{from: s0, to: s1}) do
    outside? = before?(lo, s0) or before?(s1, hi)
    narrow? = units(hi) - units(lo) < (units(s1) - units(s0)) / 2
    outside? or narrow?
  end

  defp needs_detail?(_lo, _hi, _served), do: true

  @doc "A reset (§5.3): `\"reset\"` with `nil` value and identity, which clears `window`."
  @spec reset(Model.t(), map()) :: {:ok, event()} | :none
  def reset(model, gesture), do: event(model, gesture, "reset", nil, nil)

  @doc "A geographic view (§5.3): `\"view\"` with `%{box: %{west, south, east, north}}`."
  @spec view(Model.t(), map(), map()) :: {:ok, event()} | :none
  def view(model, gesture, %{west: _, south: _, east: _, north: _} = box),
    do: event(model, gesture, "view", %{box: box}, nil)

  def view(_model, _gesture, _box), do: :none

  @doc false
  # Two domain values as `%{from, to}`, ascending.
  @spec ascending(term(), term()) :: %{from: term(), to: term()}
  def ascending(a, b), do: if(before?(b, a), do: %{from: b, to: a}, else: %{from: a, to: b})

  defp before?(%DateTime{} = a, %DateTime{} = b), do: DateTime.compare(a, b) == :lt
  defp before?(a, b) when is_number(a) and is_number(b), do: a < b
  defp before?(_a, _b), do: false

  defp units(%DateTime{} = t), do: DateTime.to_unix(t, :microsecond)
  defp units(n) when is_number(n), do: n
  defp units(_other), do: 0
end
