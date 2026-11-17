defmodule Macaw.Frame.Events do
  @moduledoc """
  The Frame's events: each built as one `Macaw.Data.Event` with its element, identity and
  value (spec/01 §5.3), and what the server writes into the drawing so a hook can send a
  pick-like event with no resolution against rows (§4.4, §5.3; spec/10 §7.1, §7.3).
  Copied from visualize's `Visualize.Event` (`element/2`, `declared_identity/2`, the
  declared names); its click decoding and `resolve/3` against a drawing token are not
  carried over, because a Macaw event names its item by identity.

  | Event | `element` | `identity` | `value` |
  |---|---|---|---|
  | `"pick"` | the item's frame and its layer's id (else its kind) | the row's declared identity, else `nil` | the row's declared fields as `[field, value]` pairs, `[]` with none |
  | `"pick"` of nothing | the frame | `nil` | `[]` |
  | `"brush"`, `"zoom"` | the frame | `nil` | `%{from: from, to: to}` |
  | `"reset"` | the frame | `nil` | `nil` |
  | `"view"` | the geographic frame | `nil` | `%{box: %{west, south, east, north}}` |
  | a layer's declared event | as `"pick"` | as `"pick"` | as `"pick"` |

  Every event is built through `Macaw.Data.Event.new/1` with the context's instance, its
  `now` (the holder's) and `initiator: :visitor`. **Every event but `"brush"`, `"zoom"`,
  `"reset"` and `"view"` carries a list value**, so the core's rule (an event with no
  identity and a `nil` or map value writes `window`) never reads a pick as a window.

  **Identities are written into the drawing** (`write/3`): each element a pickable layer
  draws from a row carries `data-mw-item` (its key in the drawing, the hooks' own, never
  sent), `data-mw-value` (the row's declared fields, JSON pairs) and `data-mw-identity`
  (the row's declared identity as JSON, absent where the slot declares none). A layer is
  pickable when the Frame picks (`interaction` enables `pick`) or it declares an event.
  `items/1` reads them back from a drawing, and `click/3` builds the event a click on one
  emits, as the hook sends it on the event wire (macaw_component spec/02 §8.3).

  A row's fields are named by the source's fields, read through the cell's binding of the
  slot's roles, so a selection names the fields every component sharing it reads.
  """

  alias Macaw.Component.Context
  alias Macaw.Data.{Event, Schema}
  alias Macaw.Draw.IR.Element
  alias Macaw.Frame.Columns
  alias Macaw.Layers.Color

  @window_writers ["brush", "zoom", "reset", "view"]

  @typedoc "A drawn item, as `items/1` reads it from a drawing."
  @type item :: %{
          item: String.t(),
          frame: String.t(),
          layer: non_neg_integer(),
          identity: map() | nil,
          value: list()
        }

  @doc "The Frame's events whose value may be a window, never a list: brush, zoom, reset and view."
  @spec window_writers() :: [String.t(), ...]
  def window_writers, do: @window_writers

  # -- building (§5.3) ----------------------------------------------------------------------

  @doc """
  One event named `name` in `context` (§5.3): `{:ok, %Macaw.Data.Event{}}` with the
  context's instance, its `now` and `initiator: :visitor`, or the faults
  `Macaw.Data.Event.new/1` answers. Options: `element:` (`%{frame, item, path}`),
  `identity:`, `value:`, `point:`, `modifiers:` and `row:`.
  """
  @spec build(Context.t(), String.t(), keyword()) :: {:ok, Event.t()} | {:error, list()}
  def build(%Context{} = context, name, opts \\ []) when is_list(opts) do
    Event.new(
      [name: name, instance: context.instance, time: context.now, initiator: :visitor] ++
        Keyword.take(opts, [:element, :identity, :value, :point, :modifiers, :row])
    )
  end

  @doc """
  The pick of an item (§5.3), or the event its layer declares under `name:`: its element
  the item's frame and layer, its identity and value as the drawing wrote them.
  """
  @spec pick(Context.t(), map(), keyword()) :: {:ok, Event.t()} | {:error, list()}
  def pick(%Context{} = context, %{frame: frame} = item, opts \\ []) do
    build(context, Keyword.get(opts, :name, "pick"),
      element: element(frame, Map.get(item, :node, %{})),
      identity: Map.get(item, :identity),
      value: Map.get(item, :value) || []
    )
  end

  @doc "A pick of nothing in `frame` (§5.3): identity `nil`, value `[]`."
  @spec nothing(Context.t(), String.t()) :: {:ok, Event.t()} | {:error, list()}
  def nothing(%Context{} = context, frame),
    do: build(context, "pick", element: frame_element(frame), identity: nil, value: [])

  @doc "A finished brush over `frame` (§5.3): the band `%{from, to}` in the `x` scale's domain."
  @spec brush(Context.t(), String.t(), term(), term()) :: {:ok, Event.t()} | {:error, list()}
  def brush(%Context{} = context, frame, from, to),
    do: build(context, "brush", element: frame_element(frame), value: %{from: from, to: to})

  @doc "A zoom of `frame` that needs more detail (§5.3): the zoomed `%{from, to}`."
  @spec zoom(Context.t(), String.t(), term(), term()) :: {:ok, Event.t()} | {:error, list()}
  def zoom(%Context{} = context, frame, from, to),
    do: build(context, "zoom", element: frame_element(frame), value: %{from: from, to: to})

  @doc "A double-click on `frame`'s plot (§5.3): value `nil`, which clears `window`."
  @spec reset(Context.t(), String.t()) :: {:ok, Event.t()} | {:error, list()}
  def reset(%Context{} = context, frame),
    do: build(context, "reset", element: frame_element(frame), value: nil)

  @doc "A finished geographic pan or zoom of `frame` (§5.3): `%{box: box}` in degrees."
  @spec view(Context.t(), String.t(), map()) :: {:ok, Event.t()} | {:error, list()}
  def view(%Context{} = context, frame, %{} = box),
    do: build(context, "view", element: frame_element(frame), value: %{box: box})

  @doc """
  An event's `element` (§5.3): `%{frame, item, path}`, the frame's name and the layer's
  `id`, else its kind, and `path` the item out to the frame, `[item]`, or `[]` for none.

      iex> Macaw.Frame.Events.element("main", %{"kind" => "symbol", "id" => "points"})
      %{frame: "main", item: "points", path: ["points"]}
      iex> Macaw.Frame.Events.element("main", %{kind: "line"})
      %{frame: "main", item: "line", path: ["line"]}
  """
  @spec element(String.t() | nil, map()) :: Event.element()
  def element(frame, layer) when is_map(layer) do
    item =
      case get(layer, :id) || get(layer, :kind) do
        nil -> nil
        name -> to_string(name)
      end

    %{frame: frame && to_string(frame), item: item, path: List.wrap(item)}
  end

  defp frame_element(frame), do: %{frame: to_string(frame), item: nil, path: []}

  defp get(map, key), do: Map.get(map, key) || Map.get(map, Atom.to_string(key))

  # -- a row's identity and fields ----------------------------------------------------------

  @doc """
  A row's declared identity (§5.3, macaw_data spec/01 §8.1): `%{field => value}` of the
  fields `schema` declares `identity`, or `nil` when it declares none, there is no schema,
  or the row lacks one. It never infers one.

      iex> schema = Macaw.Data.Schema.new!(%{"host" => %{type: :category, identity: true}, "v" => %{type: :number}})
      iex> Macaw.Frame.Events.identity(%{"host" => "h1", "v" => 3}, schema)
      %{"host" => "h1"}
      iex> Macaw.Frame.Events.identity(%{"v" => 3}, Macaw.Data.Schema.new!(%{"v" => %{type: :number}}))
      nil
  """
  @spec identity(map(), Schema.t() | nil) :: map() | nil
  def identity(row, %Schema{} = schema) when is_map(row) do
    case Schema.identity(schema) do
      [] ->
        nil

      fields ->
        Enum.reduce_while(fields, %{}, fn field, acc ->
          case Map.get(row, to_string(field)) do
            nil -> {:halt, nil}
            value -> {:cont, Map.put(acc, to_string(field), value)}
          end
        end)
    end
  end

  def identity(_row, _schema), do: nil

  @doc """
  A row's declared fields as `[field, value]` pairs (§5.3), in the schema's field order
  (sorted by name), each field the row holds; `[]` with no schema.
  """
  @spec fields(map(), Schema.t() | nil) :: [[term()]]
  def fields(row, %Schema{fields: fields}) when is_map(row) and is_map(fields) do
    for field <- fields |> Map.keys() |> Enum.map(&to_string/1) |> Enum.sort(),
        Map.has_key?(row, field),
        do: [field, Map.get(row, field)]
  end

  def fields(_row, _schema), do: []

  @doc """
  A row read through a cell's binding of its slot's roles (`%{role => field}`), keyed by
  the source's fields: each bound role's value under its field, every other key as it is.
  """
  @spec source(map(), map()) :: map()
  def source(row, bindings) when is_map(row) and is_map(bindings) do
    Map.new(row, fn {key, value} ->
      case Map.get(bindings, key) do
        field when is_binary(field) -> {field, value}
        _unbound -> {key, value}
      end
    end)
  end

  # -- written into the drawing (§5.3; spec/10 §7.1) -----------------------------------------

  @doc """
  A pickable layer's drawn `group` with its items' identities written (§5.3): every
  element carrying `data-row` gains `data-mw-item` (`<frame>.<layer>.<row>`),
  `data-mw-value` and, where the slot declares one, `data-mw-identity`, read from the row
  of `table` (the rows it was drawn from) at that index. `about` holds `frame`, `layer`
  (the layer's index), `schema` and `bindings` (the slot's).

  **It is written by column** (spec/12 §5.1): each declared field's column is read once
  (`Macaw.Frame.Columns.read/3`), each distinct value of it spelled for the wire once, and
  a row's two texts are put together from those spellings, so the cost per item is a
  join, never a row map, a sort of its fields and an encoding of each of them. The
  texts are those `fields/2`, `identity/2` and `json/1` give the row, byte for byte.
  """
  @spec write(Element.t(), Macaw.Data.Table.t(), map()) :: Element.t()
  def write(%Element{} = group, table, %{frame: frame, layer: index} = about) do
    rows = group |> row_indices([]) |> Enum.uniq()
    schema = Map.get(about, :schema)
    bindings = Map.get(about, :bindings) || %{}
    prefix = "#{frame}.#{index}."

    # Each source field the table holds a column for, by the column's name.
    columns =
      Map.new(Columns.names(table), fn name ->
        case Map.get(bindings, name) do
          field when is_binary(field) -> {field, name}
          _unbound -> {name, name}
        end
      end)

    values = spelled_fields(table, schema, columns, rows)
    identities = spelled_identity(table, schema, columns, rows)

    written =
      rows
      |> Enum.with_index()
      |> Map.new(fn {i, at} ->
        base = %{
          "data-mw-item" => prefix <> Integer.to_string(i),
          "data-mw-value" => joined(values, at, "[", "]")
        }

        case identity_text(identities, at) do
          nil -> {i, base}
          text -> {i, Map.put(base, "data-mw-identity", text)}
        end
      end)

    stamp(group, written)
  end

  def write(group, _table, _about), do: group

  # The declared fields' columns at the rows written, each `{prefix, spellings}`: the
  # pair's opening (`["field",`) and each row's value as the wire spells it, a tuple by the
  # row's place in `rows`. `fields/2`'s order: the schema's fields by name, those held.
  defp spelled_fields(table, %Schema{fields: fields}, columns, rows) when is_map(fields) do
    for field <- fields |> Map.keys() |> Enum.map(&to_string/1) |> Enum.sort(),
        name = Map.get(columns, field),
        name != nil,
        do: {["[", json(field), ","], spelled(table, name, rows)}
  end

  defp spelled_fields(_table, _schema, _columns, _rows), do: []

  # The declared identity's columns at the rows written, `identity/2`'s fields as a map
  # keyed by name, JSON's order; `nil` where the schema declares none.
  defp spelled_identity(table, %Schema{} = schema, columns, rows) do
    case Schema.identity(schema) do
      [] ->
        nil

      fields ->
        fields
        |> Enum.map(&to_string/1)
        |> Enum.uniq()
        |> Enum.sort()
        |> Enum.map(fn field ->
          case Map.get(columns, field) do
            nil -> {[json(field), ":"], nil}
            name -> {[json(field), ":"], spelled(table, name, rows)}
          end
        end)
    end
  end

  defp spelled_identity(_table, _schema, _columns, _rows), do: nil

  # A column's values at `rows`, each spelled once per distinct value: a tuple by place,
  # `nil` standing for a `nil` value.
  defp spelled(table, name, rows) do
    column = table |> Columns.read(name) |> List.to_tuple()
    size = tuple_size(column)

    {spellings, _memo} =
      Enum.map_reduce(rows, %{}, fn row, memo ->
        value = if row < size, do: elem(column, row), else: nil

        case memo do
          %{^value => text} ->
            {{value, text}, memo}

          _new ->
            text = json(value)
            {{value, text}, Map.put(memo, value, text)}
        end
      end)

    List.to_tuple(spellings)
  end

  defp joined(columns, at, open, close) do
    pairs = for {prefix, spellings} <- columns, do: [prefix, elem(elem(spellings, at), 1), "]"]
    IO.iodata_to_binary([open, Enum.intersperse(pairs, ","), close])
  end

  # The identity's text at a row, `nil` where a field is missing or `nil` (`identity/2`).
  defp identity_text(nil, _at), do: nil

  defp identity_text(fields, at) do
    pairs =
      Enum.reduce_while(fields, [], fn
        {_prefix, nil}, _acc ->
          {:halt, nil}

        {prefix, spellings}, acc ->
          case elem(spellings, at) do
            {nil, _text} -> {:halt, nil}
            {_value, text} -> {:cont, [[prefix, text] | acc]}
          end
      end)

    case pairs do
      nil -> nil
      pairs -> IO.iodata_to_binary(["{", pairs |> Enum.reverse() |> Enum.intersperse(","), "}"])
    end
  end

  defp row_indices(%Element{attrs: attrs, children: children}, acc) do
    acc =
      case Map.get(attrs, "data-row") do
        text when is_binary(text) -> [index(text) | acc]
        _none -> acc
      end

    Enum.reduce(children || [], acc, fn
      %Element{} = child, acc -> row_indices(child, acc)
      _other, acc -> acc
    end)
  end

  # A `data-row` or `data-layer` the drawing wrote: always an index's decimal text.
  defp index(text) do
    case Integer.parse(text) do
      {n, ""} -> n
      _other -> -1
    end
  end

  defp stamp(%Element{attrs: attrs, children: children} = node, written) do
    node =
      case Map.get(attrs, "data-row") do
        text when is_binary(text) ->
          %{node | attrs: Map.merge(attrs, Map.get(written, index(text), %{}))}

        _none ->
          node
      end

    %{
      node
      | children:
          Enum.map(children || [], fn
            %Element{} = child -> stamp(child, written)
            other -> other
          end)
    }
  end

  @doc """
  The items a drawing's scene carries (§5.3), as `write/3` wrote them, in drawing order:
  each `%{item, frame, layer, identity, value}`, its identity and value as the wire
  carries them (a time as its UTC ISO 8601 spelling). A drawing's canvases are drawn
  beneath its SVG (spec/10 §2.6), so their items come first.
  """
  @spec items(map() | nil) :: [item()]
  def items(%{scene: %Element{} = scene} = drawing) do
    canvases = for %{scene: %Element{} = canvas} <- Map.get(drawing, :canvases) || [], do: canvas
    Enum.reduce(canvases ++ [scene], [], &collect(&1, %{}, &2)) |> Enum.reverse()
  end

  def items(_drawing), do: []

  defp collect(%Element{attrs: attrs, children: children}, at, acc) do
    at =
      Enum.reduce([{"data-frame", :frame}, {"data-layer", :layer}], at, fn {attr, key}, at ->
        case Map.get(attrs, attr) do
          text when is_binary(text) -> Map.put(at, key, text)
          _none -> at
        end
      end)

    acc =
      case Map.get(attrs, "data-mw-item") do
        item when is_binary(item) ->
          [
            %{
              item: item,
              frame: Map.get(at, :frame),
              layer: at |> Map.get(:layer, "0") |> index(),
              identity: decoded(Map.get(attrs, "data-mw-identity")),
              value: decoded(Map.get(attrs, "data-mw-value")) || []
            }
            | acc
          ]

        _none ->
          acc
      end

    Enum.reduce(children || [], acc, fn
      %Element{} = child, acc -> collect(child, at, acc)
      _other, acc -> acc
    end)
  end

  defp decoded(nil), do: nil

  defp decoded(text) do
    case JSON.decode(text) do
      {:ok, term} -> term
      {:error, _reason} -> nil
    end
  end

  @doc """
  The event a click on the drawn item `key` of `value`'s drawing emits (§5.3), as its hook
  sends it: the layer's declared event, else `"pick"` where the Frame picks, with the
  item's element, identity and value. `:error` for a key the drawing does not hold or an
  item no declared event names. `opts` are `build/3`'s (`modifiers:`, `point:`).
  """
  @spec click(map(), String.t(), keyword()) :: {:ok, Event.t()} | {:error, list()} | :error
  def click(%{drawing: drawing, compiled: %{} = compiled, context: context}, key, opts \\ [])
      when is_binary(key) do
    with %{} = item <- Enum.find(items(drawing), :error, &(&1.item == key)),
         %{} = layer <- Enum.find(compiled.layers, :error, &(&1.index == item.layer)),
         name when is_binary(name) <- event_name(compiled, layer) do
      build(
        context,
        name,
        [
          element: element(item.frame, layer.node),
          identity: item.identity,
          value: item.value
        ] ++ Keyword.take(opts, [:point, :modifiers])
      )
    else
      _none -> :error
    end
  end

  @doc """
  What a finished gesture on `frame` of `value`'s drawing emits (spec/05 §6), as its hook
  decides it on the client: `{:ok, event}` or `:none`. The gesture is the frame model's
  (`Macaw.Frame.Writes`): `kind` (`:brush`, `:zoom`, `:pan`, `:reset`, `:pick`, `:view`)
  and its domain values (`from`, `to`) or a view's projection (`scale`, `translate`); the
  context's instance and now, and the served window of the frame's slot (`served`, what
  a zoom compares with), are given here. A frame the drawing does not hold is `:none`.

  - a brush under five pixels emits nothing, so a click on the plot keeps the window
    (§6.1); a zoom within the served window at half its span or more emits nothing, the
    client's transform of what is drawn (§6.3); a pan or zoom of a geographic frame emits
    `"view"` with its box (§6.4).
  """
  @spec gesture(map(), String.t(), map()) :: {:ok, Event.t()} | :none
  def gesture(
        %{drawing: %{models: models}, context: %Context{} = context} = value,
        frame,
        gesture
      )
      when is_binary(frame) and is_map(gesture) do
    case Map.get(models, frame) do
      %{module: module} = model ->
        gesture =
          gesture
          |> Map.put_new(:instance, context.instance)
          |> Map.put_new(:time, context.now)
          |> Map.put_new(:served, served(value, frame))

        module.gesture(model, gesture)

      nil ->
        :none
    end
  end

  def gesture(_value, _frame, _gesture), do: :none

  # The served window of the first slot a frame's layers read, as `%{from, to}`.
  defp served(%{compiled: %{layers: layers}, slots: slots}, frame) do
    Enum.find_value(layers, fn layer ->
      with ^frame <- layer.frame,
           %{delivery: %{served: %{window: [from, to]}}} when from != nil and to != nil <-
             Map.get(slots, layer.slot) do
        %{from: from, to: to}
      else
        _other -> nil
      end
    end)
  end

  defp served(_value, _frame), do: nil

  @doc "Whether a compiled layer's items are pickable: the Frame picks, or the layer declares an event."
  @spec pickable?(map(), map()) :: boolean()
  def pickable?(compiled, layer), do: event_name(compiled, layer) != nil

  @doc """
  The event a click on a compiled layer's item emits: its declared event, else `"pick"`
  where the Frame picks, else `nil`.
  """
  @spec event(map(), map()) :: String.t() | nil
  def event(compiled, layer), do: event_name(compiled, layer)

  defp event_name(compiled, layer) do
    case Map.get(layer, :events) || [] do
      [name | _] ->
        name

      [] ->
        interaction = Map.get(compiled.design, :interaction) || %{}
        if Map.get(interaction, :pick) == true, do: "pick", else: nil
    end
  end

  # -- the wire's spelling -------------------------------------------------------------------

  @doc """
  A term as the event wire spells it (macaw_component spec/02 §8.3), JSON: a `DateTime`
  as its ISO 8601 spelling in UTC, a `Date` or `NaiveDateTime` as its ISO 8601, a point
  `{lon, lat}` as `[lon, lat]`, a literal color as its CSS hex, an atom as its name, and a
  term with no wire form as `null`.

      iex> Macaw.Frame.Events.json([["at", ~U[2026-01-01 00:00:00Z]], ["v", 2]])
      ~s([["at","2026-01-01T00:00:00Z"],["v",2]])
  """
  @spec json(term()) :: String.t()
  def json(term), do: term |> wire() |> JSON.encode!()

  defp wire(%DateTime{} = time) do
    case DateTime.shift_zone(time, "Etc/UTC") do
      {:ok, utc} -> DateTime.to_iso8601(utc)
      {:error, _reason} -> nil
    end
  end

  defp wire(%Date{} = date), do: Date.to_iso8601(date)
  defp wire(%NaiveDateTime{} = time), do: NaiveDateTime.to_iso8601(time)
  defp wire(%Color{} = color), do: Color.to_css(color)
  defp wire(%_{}), do: nil
  defp wire({lon, lat}) when is_number(lon) and is_number(lat), do: [lon, lat]
  defp wire(list) when is_list(list), do: Enum.map(list, &wire/1)

  defp wire(%{} = map),
    do: Map.new(map, fn {k, v} -> {to_string(k), wire(v)} end)

  defp wire(v) when is_binary(v) or is_number(v) or is_boolean(v) or is_nil(v), do: v

  defp wire(v) when is_atom(v), do: Atom.to_string(v)
  defp wire(_v), do: nil
end
