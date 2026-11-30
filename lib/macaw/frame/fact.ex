defmodule Macaw.Frame.Fact do
  @moduledoc """
  A fact of a slot's schema in a design (spec/02 §7.3).

  `%Macaw.Frame.Fact{slot, field, key}` is the attribute `key` of `field` in the schema
  bound to `slot`: a field's `label`, its `unit`, the `order` of its states. It stands
  wherever a value can, and in a text as the hole `\#{fact(slot, field, key)}`;
  application replaces it by the attribute, as it replaces a variable by its value.
  Reading a fact is a requirement: a schema that does not give the attribute is
  `{:missing_attribute, slot, field, key}`.

  The keys are `keys/0`: the attributes of `Macaw.Data.Schema.attributes/0` and two
  derived from a field's declared values, `:names` and `:colors`. `shape/1` says what
  shape a key's value is: a `:scalar`, a `:list` or a `:map`. Only a scalar is a word
  (`word?/1`), so only a scalar key's fact stands in a text's hole.

      iex> Macaw.Frame.Fact.new("primary", "latency", :unit)
      {:ok, %Macaw.Frame.Fact{slot: "primary", field: "latency", key: :unit}}
  """

  alias Macaw.Data.Schema
  alias Macaw.Layers.Names

  @enforce_keys [:slot, :field, :key]
  defstruct [:slot, :field, :key]

  @type t :: %__MODULE__{slot: String.t(), field: String.t(), key: atom()}

  @typedoc "The shape of a fact key's value: one word, a list or a map."
  @type shape :: :scalar | :list | :map

  @derived [:names, :colors]
  @keys Schema.attributes() ++ @derived

  @shapes %{
    type: :scalar,
    unit: :scalar,
    quantity: :scalar,
    label: :scalar,
    order: :list,
    status: :map,
    polarity: :scalar,
    target: :scalar,
    continuity: :scalar,
    window: :scalar,
    metric_kind: :scalar,
    bounds: :list,
    identity: :scalar,
    values: :list,
    names: :map,
    colors: :map
  }

  if Enum.sort(Map.keys(@shapes)) != Enum.sort(@keys) do
    raise CompileError,
      description:
        "every fact key states its shape: keys #{inspect(@keys)}, shapes #{inspect(Map.keys(@shapes))}"
  end

  @doc """
  A fact: `{:ok, fact}` with the slot and the field as strings (an atom given in Elixir is
  read as its string), or every fault by the argument's name: a slot or field that is no
  name `{:type, :name}`, a key that is no fact key `{:enum, keys}`.

      iex> Macaw.Frame.Fact.new(:primary, :latency, :nope)
      {:error, [{[:key], {:enum, Macaw.Frame.Fact.keys()}}]}
  """
  @spec new(term(), term(), term()) :: {:ok, t()} | {:error, [Macaw.Layers.Fault.t(), ...]}
  def new(slot, field, key) do
    faults =
      for {name, value} <- [slot: slot, field: field],
          not Names.name?(value),
          do: {[name], {:type, :name}}

    faults = if key in @keys, do: faults, else: faults ++ [{[:key], {:enum, @keys}}]

    case faults do
      [] -> {:ok, %__MODULE__{slot: Names.name(slot), field: Names.name(field), key: key}}
      faults -> {:error, faults}
    end
  end

  @doc """
  The fact keys, in order: the description attributes, then `:names` and `:colors`.

      iex> Macaw.Frame.Fact.keys() |> Enum.take(-3)
      [:values, :names, :colors]
  """
  @spec keys() :: [atom(), ...]
  def keys, do: @keys

  @doc """
  The shape of a fact key's value, whatever schema gives it: `:scalar`, `:list` or `:map`;
  `{:error, [{[], {:enum, keys}}]}` for a term that is no fact key.

      iex> Macaw.Frame.Fact.shape(:unit)
      :scalar
      iex> Macaw.Frame.Fact.shape(:names)
      :map
  """
  @spec shape(term()) :: shape() | {:error, [Macaw.Layers.Fault.t(), ...]}
  def shape(key) when is_map_key(@shapes, key), do: Map.fetch!(@shapes, key)
  def shape(_key), do: {:error, [{[], {:enum, @keys}}]}

  @doc """
  Whether a fact of the key stands in a text's hole: its shape is `:scalar`.

      iex> Macaw.Frame.Fact.word?(:label)
      true
      iex> Macaw.Frame.Fact.word?(:order)
      false
  """
  @spec word?(term()) :: boolean()
  def word?(key), do: shape(key) == :scalar

  @doc """
  What the fact key gives `field` in `schema`: `{:ok, value}`, or `:error` when it gives
  nothing. `:values` is the bare values, `:status` each state's role as the theme's typed
  color (`{:color, "good"}`), `:names` the map of `Macaw.Data.Schema.value_names/2`, and
  `:colors` each declared value's **declared color** (spec/01 §7): the color the page or
  design declares for it in `colors`, the render context's field-keyed mapping
  (`Macaw.Component.Context`'s `colors`, `%{field => %{value => color}}`), else its
  `status` role as the theme's typed color, so a field's colors are declared once, for
  every Frame and the shared Legend alike. The schema holds no color (macaw_data#446). A
  derived key is given only when not empty.

      iex> schema = Macaw.Data.Schema.new!(%{"state" => %{type: :category, values: [
      ...>   %{value: "ok", name: "OK"}, "unknown"]}})
      iex> Macaw.Frame.Fact.fetch(schema, "state", :values)
      {:ok, ["ok", "unknown"]}
      iex> Macaw.Frame.Fact.fetch(schema, "state", :names)
      {:ok, %{"ok" => "OK"}}
      iex> Macaw.Frame.Fact.fetch(schema, "state", :unit)
      :error
      iex> schema = Macaw.Data.Schema.new!(%{"state" => %{type: :category,
      ...>   values: ["ok", "down", "unknown"],
      ...>   status: %{"ok" => :good, "down" => :bad}}})
      iex> Macaw.Frame.Fact.fetch(schema, "state", :colors)
      {:ok, %{"ok" => {:color, "good"}, "down" => {:color, "bad"}}}
      iex> Macaw.Frame.Fact.fetch(schema, "state", :colors, %{"state" => %{"down" => {:color, "info"}}})
      {:ok, %{"ok" => {:color, "good"}, "down" => {:color, "info"}}}
  """
  @spec fetch(Schema.t(), term(), term(), map()) :: {:ok, term()} | :error
  def fetch(schema, field, key, colors \\ %{})

  def fetch(%Schema{} = schema, field, key, colors)
      when (is_binary(field) or is_atom(field)) and is_map_key(@shapes, key) and is_map(colors) do
    case key do
      :values -> given(Schema.values(schema, field))
      :status -> status(schema, field)
      :names -> given(Schema.value_names(schema, field))
      :colors -> given(colors(schema, field, colors))
      key -> Schema.fetch(schema, field, key)
    end
  end

  def fetch(_schema, _field, _key, _colors), do: :error

  defp status(schema, field) do
    with {:ok, status} <- Schema.fetch(schema, field, :status),
         do: {:ok, Map.new(status, fn {state, role} -> {state, {:color, Names.name(role)}} end)}
  end

  # Each declared value's color: the page's mapping's, else its status role's (spec/01
  # §7). A value with neither is left out, for its reader to paint by its position. The
  # mapping is read by the field's spelling; a value by the term it is, else its spelling.
  defp colors(schema, field, colors) do
    case Schema.values(schema, field) do
      [_ | _] = values ->
        declared = Map.get(colors, Names.name(field), %{})

        roles =
          case status(schema, field) do
            {:ok, roles} -> roles
            :error -> %{}
          end

        values
        |> Enum.map(fn value ->
          color =
            Map.get(declared, value) || Map.get(declared, Names.name(value)) ||
              Map.get(roles, value)

          {value, color}
        end)
        |> Enum.reject(fn {_value, color} -> color == nil end)
        |> Map.new()

      _none ->
        nil
    end
  end

  defp given(nil), do: :error
  defp given(map) when map == %{}, do: :error
  defp given(value), do: {:ok, value}
end
