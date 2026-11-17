defmodule Macaw.Frame.Local do
  @moduledoc """
  The Frame's `:local` keys and its adapter for their values on the client bus (spec/01
  §5.2), copied from visualize's `Visualize.Hooks.Sync`: its sync groups are these keys,
  named by the cell's `sync` setting, and its bus's domain units are the spelling below.
  No sync bus is carried over: the bus is macaw_component's (its spec/02 §8.2).

  **The keys** (`keys/3`): with a group, each frame's model names the keys it takes
  (`"<group>"` with the `x` scale's domain type, `"<group>.brush"` as `:window` and
  `"<group>.item"` as `:identity` on a cartesian frame over a `:linear` or `:time` `x`;
  `"<group>.item"` alone over any other; `"<group>.view"` as `:box` on a geographic
  frame), and the document's `interaction` gives the shape: hover unless `hover: false`,
  the brush key only with a brush, the view key only with a pan. No group declares no key.

  **The values** (`value/2`), one spelling every component sharing a key's name shares:

  | Type | Spelling |
  |---|---|
  | `:time` | milliseconds since the Unix epoch |
  | `:number` | the number |
  | `:window` | `[lo, hi]` in the `x` scale's units (a time as epoch milliseconds) |
  | `:box` | `[west, south, east, north]` in degrees |
  | `:identity` | an object of field to scalar, a time field's value as its ISO 8601 spelling in UTC |

  `nil` is `nil` for every type: the key cleared. Nothing on the bus reaches the server;
  the adapter only fixes what a hook publishes and what the server writes for it to read.
  """

  @types [:time, :number, :window, :box, :identity]

  @doc "The domain types the adapter spells, in order."
  @spec types() :: [atom(), ...]
  def types, do: @types

  @doc """
  The `:local` keys of a compiled document's realized `models` (by frame name) under the
  group `sync` (§5.2), shaped by the document's `interaction`: `%{key => domain type}`,
  `%{}` with no group.
  """
  @spec keys(map(), map(), String.t() | nil) :: %{String.t() => atom()}
  def keys(_models, _interaction, nil), do: %{}

  def keys(models, interaction, sync) when is_map(models) and is_binary(sync) do
    interaction = if is_map(interaction), do: interaction, else: %{}

    keys =
      Enum.reduce(models, %{}, fn {_name, %{module: module} = model}, acc ->
        Map.merge(acc, module.local(%{model | sync: sync}))
      end)

    dropped =
      if(Map.get(interaction, :hover, true) == false, do: [sync, sync <> ".item"], else: []) ++
        if(Map.get(interaction, :brush) == nil, do: [sync <> ".brush"], else: []) ++
        if Map.get(interaction, :pan) == true, do: [], else: [sync <> ".view"]

    Map.drop(keys, dropped)
  end

  def keys(_models, _interaction, _sync), do: %{}

  @doc """
  A key's value as the bus carries it (§5.2): `{:ok, term}` JSON holds as it is, or
  `{:error, faults}` for a value that is no value of the type (`{:type, type}` at `[1]`)
  and a type the adapter does not spell (`{:enum, types}` at `[0]`).

      iex> Macaw.Frame.Local.value(:time, ~U[1970-01-01 00:00:01Z])
      {:ok, 1000}
      iex> Macaw.Frame.Local.value(:window, %{from: 2, to: 5})
      {:ok, [2, 5]}
      iex> Macaw.Frame.Local.value(:identity, %{"host" => "a", "at" => ~U[2026-01-01 00:00:00Z]})
      {:ok, %{"at" => "2026-01-01T00:00:00Z", "host" => "a"}}
  """
  @spec value(atom(), term()) :: {:ok, term()} | {:error, [{list(), term()}, ...]}
  def value(type, nil) when type in @types, do: {:ok, nil}

  def value(:time, %DateTime{} = time), do: {:ok, DateTime.to_unix(time, :millisecond)}
  def value(:time, ms) when is_number(ms), do: {:ok, ms}
  def value(:number, n) when is_number(n), do: {:ok, n}

  def value(:window, %{from: from, to: to}), do: window(from, to)
  def value(:window, {from, to}), do: window(from, to)
  def value(:window, [from, to]), do: window(from, to)

  def value(:box, %{box: %{} = box}), do: value(:box, box)

  def value(:box, %{west: w, south: s, east: e, north: n} = box)
      when is_number(w) and is_number(s) and is_number(e) and is_number(n) and
             map_size(box) == 4,
      do: {:ok, [w, s, e, n]}

  def value(:identity, %{} = identity) when not is_struct(identity) and map_size(identity) > 0 do
    Enum.reduce_while(identity, {:ok, %{}}, fn {field, v}, {:ok, acc} ->
      case {name(field), scalar(v)} do
        {{:ok, name}, {:ok, spelled}} -> {:cont, {:ok, Map.put(acc, name, spelled)}}
        _bad -> {:halt, {:error, [{[1], {:type, :identity}}]}}
      end
    end)
  end

  def value(type, _value) when type in @types, do: {:error, [{[1], {:type, type}}]}
  def value(_type, _value), do: {:error, [{[0], {:enum, @types}}]}

  defp window(from, to) do
    with {:ok, lo} <- end_of(from), {:ok, hi} <- end_of(to) do
      {:ok, [lo, hi]}
    else
      :error -> {:error, [{[1], {:type, :window}}]}
    end
  end

  defp end_of(%DateTime{} = time), do: {:ok, DateTime.to_unix(time, :millisecond)}
  defp end_of(n) when is_number(n), do: {:ok, n}
  defp end_of(_other), do: :error

  defp name(field) when is_binary(field), do: {:ok, field}

  defp name(field) when is_atom(field) and field not in [nil, true, false],
    do: {:ok, Atom.to_string(field)}

  defp name(_field), do: :error

  defp scalar(%DateTime{} = time) do
    case DateTime.shift_zone(time, "Etc/UTC") do
      {:ok, utc} -> {:ok, DateTime.to_iso8601(utc)}
      {:error, _reason} -> :error
    end
  end

  defp scalar(v) when is_binary(v) or is_number(v) or is_boolean(v), do: {:ok, v}
  defp scalar(_v), do: :error
end
