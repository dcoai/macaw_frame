defmodule Macaw.Frame.Document.Facts do
  @moduledoc ~S"""
  A design's contract with its slots' schemas, and the facts it reads from them
  (spec/02 §7.3).

  A design does not carry a source's facts as variables: it **states a contract** (a
  slot's `requires`) and **reads facts** (`%Macaw.Frame.Fact{}`) from the schema bound to
  the slot. Reading a fact is a requirement, so `contract/1` is the slot's `requires`
  together with every attribute a fact of it reads. `resolve/2` replaces every fact by
  its value from the schemas given, and `check/2` holds the contract to them, every fault
  of every slot at once.

      iex> design = %{slots: %{"p" => %{fields: ["lat"], requires: %{"lat" => [:unit]}}},
      ...>   labels: [%{anchor: :title, text: "\#{fact(p, lat, label)}"}]}
      iex> Macaw.Frame.Document.Facts.contract(design)
      %{"p" => %{"lat" => [:unit, :label]}}
  """

  alias Macaw.Data.Schema
  alias Macaw.Frame.{Fact, Text}
  alias Macaw.Layers.Var

  @doc """
  The contract of a design (§7.3): `%{slot => %{field => [key, …]}}`, each slot's
  `requires` and every attribute a fact of it reads, keys in `Macaw.Frame.Fact.keys/0`
  order. Any term that is no design answers `%{}`.
  """
  @spec contract(term()) :: %{String.t() => %{String.t() => [atom()]}}
  def contract(design) when is_map(design) and not is_struct(design) do
    required =
      for {slot, %{requires: %{} = requires}} <- map(Map.get(design, :slots)),
          {field, keys} <- requires,
          is_list(keys),
          key <- keys,
          do: {slot, field, key}

    read = for %Fact{slot: s, field: f, key: k} <- facts(design), do: {s, f, k}

    (required ++ read)
    |> Enum.filter(fn {s, f, k} -> is_binary(s) and is_binary(f) and k in Fact.keys() end)
    |> Enum.group_by(&elem(&1, 0), &{elem(&1, 1), elem(&1, 2)})
    |> Map.new(fn {slot, pairs} ->
      {slot,
       pairs
       |> Enum.group_by(&elem(&1, 0), &elem(&1, 1))
       |> Map.new(fn {field, keys} -> {field, Enum.filter(Fact.keys(), &(&1 in keys))} end)}
    end)
  end

  def contract(_design), do: %{}

  @doc """
  Every fact a design reads, at any position and in any text's holes.
  """
  @spec facts(term()) :: [Fact.t()]
  def facts(%Fact{} = fact), do: [fact]
  def facts(%_{}), do: []

  def facts(text) when is_binary(text) do
    if Text.template?(text) do
      case Text.parse(text) do
        {:ok, parts} -> Enum.filter(parts, &is_struct(&1, Fact))
        {:error, _reason} -> []
      end
    else
      []
    end
  end

  def facts(list) when is_list(list), do: Enum.flat_map(list, &facts/1)
  def facts(map) when is_map(map), do: map |> Map.values() |> Enum.flat_map(&facts/1)
  def facts(_leaf), do: []

  @doc """
  The contract held to the schemas bound to the slots (§7.3): `:ok`, or every fault. A
  slot the contract names with no schema is `{:no_schema, slot}` at `[:slots, slot]`; an
  attribute a schema does not give is `{:missing_attribute, slot, field, key}`; a type the
  slot's `types` disagrees with is `{:schema_type, field, declared, described}` at
  `[:slots, slot, :types, field]`. `colors` is the page's colors, as `resolve/3` reads them.
  """
  @spec check(term(), term(), map()) :: :ok | {:error, [Macaw.Layers.Fault.t(), ...]}
  def check(design, schemas, colors \\ %{})

  def check(design, schemas, colors) when is_map(design) and is_map(schemas) and is_map(colors) do
    contract = contract(design)

    missing =
      for {slot, fields} <- Enum.sort(contract),
          fault <- slot_faults(slot, fields, Map.get(schemas, slot), colors),
          do: fault

    types =
      for {slot, %{types: %{} = types}} <- map(Map.get(design, :slots)),
          %Schema{} = schema <- [Map.get(schemas, slot)],
          {field, declared} <- types,
          {:ok, described} <- [Schema.fetch(schema, field, :type)],
          declared != described,
          do: {[:slots, slot, :types, field], {:schema_type, field, declared, described}}

    case missing ++ types do
      [] -> :ok
      faults -> {:error, Macaw.Layers.Fault.sort(faults)}
    end
  end

  def check(_design, _schemas, _colors), do: {:error, [{[:schemas], {:type, :map}}]}

  defp slot_faults(slot, _fields, nil, _colors), do: [{[:slots, slot], {:no_schema, slot}}]

  defp slot_faults(slot, fields, %Schema{} = schema, colors) do
    for {field, keys} <- Enum.sort(fields),
        key <- keys,
        Fact.fetch(schema, field, key, colors) == :error,
        do: {[:slots, slot, :requires, field], {:missing_attribute, slot, field, key}}
  end

  defp slot_faults(slot, _fields, _other, _colors), do: [{[:slots, slot], {:no_schema, slot}}]

  @doc """
  The design with every fact replaced by its value from the schemas (§7.3): at a position
  the value as it is, in a text's hole its words. A fact no schema gives is
  `{:missing_attribute, slot, field, key}` at its path, a slot with no schema
  `{:no_schema, slot}`; every fault at once. `colors` is the page's colors for a field's
  values, the render context's (`%{field => %{value => color}}`), which a `:colors` fact
  reads first (`Macaw.Frame.Fact`).
  """
  @spec resolve(term(), term(), map()) ::
          {:ok, term()} | {:error, [Macaw.Layers.Fault.t(), ...]}
  def resolve(design, schemas, colors \\ %{})

  def resolve(design, schemas, colors) when is_map(schemas) and is_map(colors) do
    # The walk carries the schemas and the colors as one value, which only a fact reads.
    case walk(design, [], {schemas, colors}) do
      {value, []} -> {:ok, value}
      {_value, faults} -> {:error, Macaw.Layers.Fault.sort(faults)}
    end
  end

  def resolve(_design, _schemas, _colors), do: {:error, [{[:schemas], {:type, :map}}]}

  defp walk(%Fact{} = fact, path, schemas) do
    case value(fact, schemas) do
      {:ok, value} -> {value, []}
      {:error, reason} -> {fact, [{path, reason}]}
    end
  end

  defp walk(%_{} = struct, _path, _schemas), do: {struct, []}

  defp walk(text, path, schemas) when is_binary(text) do
    case facts(text) do
      [] -> {text, []}
      _facts -> hole_text(text, path, schemas)
    end
  end

  defp walk(list, path, schemas) when is_list(list) do
    {values, faults} =
      list
      |> Enum.with_index()
      |> Enum.map(fn {v, i} -> walk(v, path ++ [i], schemas) end)
      |> Enum.unzip()

    {values, List.flatten(faults)}
  end

  defp walk(map, path, schemas) when is_map(map) do
    {pairs, faults} =
      map
      |> Enum.map(fn {k, v} -> {k, walk(v, path ++ [k], schemas)} end)
      |> Enum.map(fn {k, {v, f}} -> {{k, v}, f} end)
      |> Enum.unzip()

    {Map.new(pairs), List.flatten(faults)}
  end

  defp walk(leaf, _path, _schemas), do: {leaf, []}

  defp hole_text(text, path, schemas) do
    {:ok, parts} = Text.parse(text)

    {parts, faults} =
      parts
      |> Enum.map(fn
        %Fact{} = fact ->
          case value(fact, schemas) do
            {:ok, value} -> {words(value), []}
            {:error, reason} -> {fact, [{path, reason}]}
          end

        part ->
          {part, []}
      end)
      |> Enum.unzip()

    {Text.unparse(parts), List.flatten(faults)}
  end

  defp words(value) when is_binary(value), do: value
  defp words(value) when is_number(value) or is_atom(value), do: to_string(value)
  defp words(value), do: inspect(value)

  defp value(%Fact{slot: slot, field: field, key: key}, {schemas, colors}) do
    case Map.get(schemas, slot) do
      %Schema{} = schema ->
        case Fact.fetch(schema, field, key, colors) do
          {:ok, value} -> {:ok, value}
          :error -> {:error, {:missing_attribute, slot, field, key}}
        end

      _none ->
        {:error, {:no_schema, slot}}
    end
  end

  defp map(%{} = map) when not is_struct(map), do: map
  defp map(%Var{}), do: %{}
  defp map(_other), do: %{}
end
