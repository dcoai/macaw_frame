defmodule Macaw.Frame.Layer.Tooltip do
  @moduledoc """
  A layer's datum attributes, declared events and hover text (spec/04 §1.9), copied from
  visualize's `Visualize.Chart.Mark` tooltip part and the server half of
  `Visualize.Hooks.Tooltip`.

  A layer's `tooltip` node (`fields`, `template`, `event`, `context_event`, `show`) asks
  it to carry each row's fields on its elements for the tooltip hook to show with no round
  trip:

    * each named field is written as a datum attribute (`Macaw.Draw.IR.Element.datum/3`,
      `_` as `-`), `to_string/1` of its value, with its declared name beside it where the
      slot's schema names the value; `[]` writes every column in sorted order
      (`element/4`);
    * the group carries `data-tooltip-template` and, when given, `data-tooltip-event` and
      `data-tooltip-context-event` (`group/1`);
    * `show: false` keeps the keys and events and shows nothing on hover; with it, only the
      named `fields` are written.

  `event` and `context_event` are names the **Frame declares as its events**: a click on
  an element emits an event of that name (`event/4`), its `identity` the row's declared
  identity (or `nil`), its `value` the row's declared fields as `[field, value]` pairs,
  never a row ordinal. The two names may not be equal (`{:same_name, :event}` at
  `context_event`), and a name the runtime reserves is `{:reserved, :event, name}`
  (`check/2`).
  """

  alias Macaw.Data.Schema
  alias Macaw.Draw.IR.Element
  alias Macaw.Base.{Fault, Names}

  @reserved ["brush", "zoom", "reset", "pick", "view", "locate"]

  @doc "The event names the runtime reserves."
  @spec reserved() :: [String.t(), ...]
  def reserved, do: @reserved

  @doc """
  The faults of a tooltip node's event names at `path` (§1.9): a reserved name at its key,
  and a `context_event` equal to `event`.

      iex> Macaw.Frame.Layer.Tooltip.check(%{"event" => "zoom", "context_event" => "zoom"}, [:tooltip])
      [{[:tooltip, :event], {:reserved, :event, "zoom"}},
       {[:tooltip, :context_event], {:reserved, :event, "zoom"}},
       {[:tooltip, :context_event], {:same_name, :event}}]
  """
  @spec check(term(), list()) :: [Fault.t()]
  def check(%{} = tooltip, path) when is_list(path) do
    event = get(tooltip, "event")
    context = get(tooltip, "context_event")

    reserved =
      for {key, name} <- [event: event, context_event: context],
          name in @reserved,
          do: {path ++ [key], {:reserved, :event, name}}

    same =
      if is_binary(event) and event == context,
        do: [{path ++ [:context_event], {:same_name, :event}}],
        else: []

    reserved ++ same
  end

  def check(_tooltip, _path), do: []

  @doc """
  The group's tooltip attributes (§1.9): `data-tooltip-template`, `data-tooltip-event`,
  `data-tooltip-context-event` where given, and `data-tooltip-show="false"`.
  """
  @spec group(map() | nil) :: %{String.t() => String.t()}
  def group(nil), do: %{}

  def group(%{} = tooltip) do
    attrs =
      for {key, attr} <- [
            {"template", "data-tooltip-template"},
            {"event", "data-tooltip-event"},
            {"context_event", "data-tooltip-context-event"}
          ],
          value = get(tooltip, key),
          value != nil,
          into: %{},
          do: {attr, to_string(value)}

    if get(tooltip, "show") == false,
      do: Map.put(attrs, "data-tooltip-show", "false"),
      else: attrs
  end

  @doc """
  Whether a tooltip node needs each element's whole row: it names no fields and shows
  them, or it has an event (whose value is the row's declared fields).
  """
  @spec whole_row?(map() | nil) :: boolean()
  def whole_row?(nil), do: false

  def whole_row?(tooltip) do
    events?(tooltip) or (get(tooltip, "fields") in [nil, []] and get(tooltip, "show") != false)
  end

  @doc """
  Whether a tooltip node writes every column of an element's row (§1.9): it names no
  fields and shows them. A declared event alone reads no row where the layer draws: the
  item's identity and value are written by column (`Macaw.Frame.Events.write/3`).
  """
  @spec every_column?(map() | nil) :: boolean()
  def every_column?(nil), do: false

  def every_column?(tooltip),
    do: get(tooltip, "fields") in [nil, []] and get(tooltip, "show") != false

  @doc "Whether the tooltip declares a click or a context event."
  @spec events?(map() | nil) :: boolean()
  def events?(nil), do: false
  def events?(tooltip), do: get(tooltip, "event") != nil or get(tooltip, "context_event") != nil

  @doc """
  An element with its row's datum attributes (§1.9): the tooltip's named fields read
  from `row`, or every column with a text form in sorted order where it names none and
  shows them; under `show: false` with no fields, none. `schema` names declared values.
  """
  @spec element(Element.t(), map(), map() | nil, Schema.t() | nil) :: Element.t()
  def element(%Element{} = element, _row, nil, _schema), do: element

  def element(%Element{} = element, row, %{} = tooltip, schema) when is_map(row) do
    fields =
      case {get(tooltip, "fields") || [], get(tooltip, "show")} do
        {[], false} ->
          []

        {[], _show} ->
          row |> Enum.sort() |> Enum.filter(fn {_field, v} -> Element.text?(v) end)

        {fields, _show} ->
          Enum.map(fields, &{&1, Map.get(row, &1)})
      end

    case fields do
      [] -> element
      fields -> Element.datum(element, fields, names(fields, schema))
    end
  end

  def element(element, _row, _tooltip, _schema), do: element

  @typedoc "What `writer/2` settles of a tooltip node, for `write/3` to apply per row."
  @type writer :: nil | :every | {:fields, String.t(), [tuple()]}

  @doc """
  A tooltip node's datum attributes settled for a whole layer (§1.9): the attribute
  names, the listing and each field's declared names, read once, so `write/3` writes a
  row's attributes from its values alone. `nil` for no tooltip or none to write, `:every`
  for a node that writes every column. `write(element, row, writer(tooltip, schema))`
  is `element(element, row, tooltip, schema)`.
  """
  @spec writer(map() | nil, Schema.t() | nil) :: writer()
  def writer(nil, _schema), do: nil

  def writer(%{} = tooltip, schema) do
    case {get(tooltip, "fields") || [], get(tooltip, "show")} do
      {[], false} ->
        nil

      {[], _show} ->
        {:every, tooltip, schema}

      {fields, _show} ->
        listed = Enum.map_join(fields, " ", &Element.field_name/1)

        hyphenated = fn field ->
          :binary.replace(Element.field_name(field), "_", "-", [:global])
        end

        {:fields, listed,
         for field <- fields do
           {field, "data-mw-datum-" <> hyphenated.(field), "data-mw-named-" <> hyphenated.(field),
            value_names(schema, field)}
         end}
    end
  end

  def writer(_tooltip, _schema), do: nil

  defp value_names(%Schema{} = schema, field), do: Schema.value_names(schema, field)
  defp value_names(_schema, _field), do: nil

  @doc "An element with its row's datum attributes, as `writer/2` settled them (§1.9)."
  @spec write(Element.t(), map(), writer() | tuple()) :: Element.t()
  def write(%Element{} = element, _row, nil), do: element

  def write(%Element{} = element, row, {:every, tooltip, schema}),
    do: element(element, row, tooltip, schema)

  def write(%Element{attrs: attrs} = element, row, {:fields, listed, fields}) when is_map(row) do
    %{element | attrs: datum(fields, row, Map.put(attrs, "data-mw-datum", listed))}
  end

  def write(element, _row, _writer), do: element

  defp datum([], _row, attrs), do: attrs

  defp datum([{field, key, named, names} | rest], row, attrs) do
    case Map.get(row, field) do
      nil ->
        datum(rest, row, attrs)

      value ->
        if Element.text?(value) do
          attrs = Map.put(attrs, key, to_string(value))

          attrs =
            case names && Names.fetch(names, value) do
              {:ok, name} when is_binary(name) -> Map.put(attrs, named, name)
              _none -> attrs
            end

          datum(rest, row, attrs)
        else
          datum(rest, row, attrs)
        end
    end
  end

  @doc """
  The event a click on an element of a layer emits (§1.9): `%{name, identity, value}`,
  `name` the tooltip's `event` (or `context_event` with `context: true`), `identity` the
  row's declared identity by `schema` (or `nil`), `value` the row's declared fields as
  `[field, value]` pairs in the schema's field order. `:none` without such an event.
  """
  @spec event(map() | nil, map(), Schema.t() | nil, keyword()) :: map() | :none
  def event(tooltip, row, schema, opts \\ [])

  def event(%{} = tooltip, row, schema, opts) when is_map(row) do
    key = if Keyword.get(opts, :context, false), do: "context_event", else: "event"

    case get(tooltip, key) do
      name when is_binary(name) ->
        %{name: name, identity: identity(schema, row), value: declared(schema, row)}

      _none ->
        :none
    end
  end

  def event(_tooltip, _row, _schema, _opts), do: :none

  defp identity(%Schema{} = schema, row) do
    case Schema.identity(schema) do
      [] -> nil
      _fields -> Schema.identity(schema, row)
    end
  end

  defp identity(_schema, _row), do: nil

  defp declared(%Schema{fields: fields}, row) when is_map(fields) do
    for field <- fields |> Map.keys() |> Enum.map(&spell/1) |> Enum.sort(),
        Map.has_key?(row, field),
        do: [field, Map.get(row, field)]
  end

  defp declared(_schema, row), do: row |> Enum.sort() |> Enum.map(fn {k, v} -> [k, v] end)

  defp names(fields, %Schema{} = schema) do
    for {field, value} <- fields,
        value != nil,
        {:ok, name} <- [Names.fetch(Schema.value_names(schema, field), value)],
        into: %{},
        do: {field, name}
  end

  defp names(_fields, _schema), do: %{}

  # A tooltip's keys by spelling, and the atom each is accepted as. The atoms are written
  # here, so they exist whatever else is loaded: an existing-atom conversion raised on a
  # key no loaded module had named yet, and which had depended on the order the tests ran
  # in (macaw_frame#85).
  @keys %{
    "template" => :template,
    "event" => :event,
    "context_event" => :context_event,
    "fields" => :fields,
    "show" => :show
  }

  defp get(map, key) do
    case Map.fetch(map, key) do
      {:ok, value} -> value
      :error -> Map.get(map, Map.fetch!(@keys, key))
    end
  end

  defp spell(key) when is_atom(key), do: Atom.to_string(key)
  defp spell(key), do: key
end
