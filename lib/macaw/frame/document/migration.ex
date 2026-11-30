defmodule Macaw.Frame.Document.Migration do
  @moduledoc """
  The frame document's version line and its canonical value (spec/02 §9.1).

  **The line starts at 1.** visualize's line and its migrations (its singular `frame`,
  its flat style keys, its filled lines) are not carried over: a frame document is never
  in visualize's shapes. `current/0` is `1` until a change needs a migration, and `step/2`
  holds the pure steps, one per version, each producing a value that validates at its
  target; there is none yet.

  **Within a version a read value is canonical** (`canonical/1`): names as strings (an
  atom given in Elixir is read as its string), a member of an enumeration spelled as a
  string as the member, a style's shorthands as its parts, a text given as parts as its
  string, a bare color atom as its typed color. The walk reads every
  value by the schema's type at its position, so only a name is rewritten into a string
  and only a color position's atom into a color; it stops at a struct, as every walk over
  a design does (§1.7), but for a variable's and a fact's names. It is idempotent.

      iex> Macaw.Frame.Document.Migration.canonical(%{frames: %{main: %{kind: :cartesian}},
      ...>   styles: %{bad: %{fill: :red}}})
      %{frames: %{"main" => %{kind: "cartesian"}},
        styles: %{"bad" => %{fill: %{type: :solid, color: {:color, "red"}}}}}
  """

  alias Macaw.Frame.{Fact, Text}
  alias Macaw.Frame.Document.Schema
  alias Macaw.Frame.Style.Parts
  alias Macaw.Base.Names
  alias Macaw.Layers.Var

  @style_kinds [:style, :defaults, :kind_defaults]
  @not_names [nil, true, false]

  @doc "The type's current version (§9.1): `1`."
  @spec current() :: pos_integer()
  def current, do: 1

  @doc """
  The document at `from` migrated to `from + 1`. The line has no step yet, so every
  version asked for is `{:error, [{[], {:no_step, from}}]}`; the kernel never asks for one
  while `current/0` is `1`.
  """
  @spec step(term(), term()) :: {:ok, map()} | {:error, [Macaw.Base.Fault.t(), ...]}
  def step(_document, from), do: {:error, [{[], {:no_step, from}}]}

  @doc """
  A design in its canonical shape (§9.1); any term that is no map as it is.
  """
  @spec canonical(term()) :: term()
  def canonical(design), do: canonical(design, :design)

  @doc """
  A node of `kind` alone in its canonical shape: a fragment's body. A kind the schema does
  not have reads its value's names only.

      iex> Macaw.Frame.Document.Migration.canonical(%{stroke: :blue}, :style)
      %{stroke: %{type: :solid, color: {:color, "blue"}}}
  """
  @spec canonical(term(), term()) :: term()
  def canonical(map, kind) when is_map(map) and not is_struct(map) do
    if kind in Schema.kinds(), do: node(kind, map), else: names(map)
  end

  def canonical(value, _kind), do: leaf(value)

  # -- nodes --------------------------------------------------------------------------------

  defp node(kind, map) do
    map =
      cond do
        kind in @style_kinds -> Parts.normalize(map)
        kind in [:paint, :stroke] -> Parts.paint(map)
        true -> map
      end

    Map.new(map, fn {key, value} ->
      case Schema.key(kind, key) do
        %{} when kind == :var and key == :legal_for -> {key, legal_for(value)}
        %{type: type} -> {key, value(type, value)}
        nil -> open(kind, key, value)
      end
    end)
  end

  # A key the table does not list: an open node's own (a channel, an option, a step's
  # option, a defaults node's kind entry) under its string, or an unknown key left as it
  # is for the validator to name.
  defp open(:step, :op, value), do: {"op", name(value)}

  defp open(kind, key, value) when kind in [:channels, :options, :step, :layer_scales],
    do: {name(key), open_value(kind, value)}

  defp open(kind, key, value) when kind in [:defaults] and is_atom(key) and key not in @not_names,
    do: {Atom.to_string(key), node_value(:kind_defaults, value)}

  defp open(:defaults, key, value) when is_binary(key),
    do: {key, node_value(:kind_defaults, value)}

  defp open(_kind, key, value), do: {key, leaf(value)}

  defp open_value(:channels, value), do: value(:channel, value)
  defp open_value(:layer_scales, value), do: value({:ref, :scale}, value)
  defp open_value(_kind, value), do: leaf(value)

  # A variable's `legal_for`, `{slot, field, fact}` (§2.4).
  defp legal_for({slot, field, fact}), do: {name(slot), name(field), fact}
  defp legal_for(value), do: leaf(value)

  defp node_value(kind, map) when is_map(map) and not is_struct(map), do: node(kind, map)
  defp node_value(_kind, value), do: leaf(value)

  # -- values by type -----------------------------------------------------------------------

  defp value(_type, %Var{} = var), do: leaf(var)
  defp value(_type, %Fact{} = fact), do: leaf(fact)
  defp value({:node, kind}, value), do: node_value(kind, value)
  defp value({:list, type}, list) when is_list(list), do: Enum.map(list, &value(type, &1))

  defp value({:map, type}, map) when is_map(map) and not is_struct(map),
    do: Map.new(map, fn {k, v} -> {name(k), value(type, v)} end)

  defp value({:one_of, types}, v) do
    case Schema.select(types, v) do
      nil -> leaf(v)
      type -> value(type, v)
    end
  end

  defp value(type, v) when type in [:name, :layer_kind, :model, :field], do: name(v)

  # A member of an enumeration spelled as a string, as a variable of a `:category` type
  # stands for one (spec/02 §7.1): the member it spells, so no atom is made.
  defp value({:enum, members}, v) when is_binary(v),
    do: Enum.find(members, v, &(is_atom(&1) and Atom.to_string(&1) == v))

  defp value({:ref, _kind}, v), do: name(v)
  defp value(:field_ref, {:field, f}), do: {:field, name(f)}

  defp value(:generator, {:generate, n, args}) when is_list(args),
    do: {:generate, name(n), Enum.map(args, &leaf/1)}

  defp value(:adopted, {:frame, f, s}), do: {:frame, name(f), name(s)}
  defp value(:ramp, {:ramp, n}), do: {:ramp, name(n)}
  defp value(:color, v), do: color(v)

  defp value(:color_map, map) when is_map(map) and not is_struct(map),
    do: Map.new(map, fn {k, v} -> {k, color(v)} end)

  defp value(:range, list) when is_list(list), do: Enum.map(list, &position/1)
  defp value(:text, parts) when is_list(parts), do: parts |> Enum.map(&leaf/1) |> Text.unparse()
  defp value(:anchor, {:axis, s}), do: {:axis, name(s)}
  defp value(:anchor, {:data, point}) when is_list(point), do: {:data, Enum.map(point, &leaf/1)}
  defp value(:channel, {:field, f}), do: {:field, name(f)}
  defp value(:channel, f) when is_atom(f) and f not in @not_names, do: name(f)
  defp value(:extent, list) when is_list(list), do: Enum.map(list, &leaf/1)
  defp value(_type, v), do: leaf(v)

  # A range member: a position stays, a color position is typed.
  defp position(v) when is_number(v), do: v
  defp position(v), do: color(v)

  # A color position (§3.2): a bare atom but `:none` is the theme color it names, and the
  # names inside a typed color or a transform are strings.
  defp color(:none), do: :none
  defp color(a) when is_atom(a) and a not in @not_names, do: {:color, Atom.to_string(a)}
  defp color(s) when is_binary(s) and s != "", do: {:color, s}
  defp color({:color, n}), do: {:color, name(n)}
  defp color({:ramp, n, t}), do: {:ramp, name(n), t}
  defp color({:blend, list}) when is_list(list), do: {:blend, Enum.map(list, &color/1)}
  defp color({:contrast, :under}), do: {:contrast, :under}
  defp color({:contrast, c}), do: {:contrast, color(c)}
  defp color({:field, f}), do: {:field, name(f)}
  defp color({:generate, n, args}) when is_list(args), do: {:generate, name(n), args}

  defp color({op, c, t}) when is_atom(op) and is_number(t) do
    if op in Macaw.Layers.Color.Typed.ops(), do: {op, color(c), t}, else: {op, c, t}
  end

  defp color(v), do: leaf(v)

  # A value no type reads further: a variable's and a fact's names as strings, every
  # other struct as it is, a list and a map's values walked for those two alone.
  defp leaf(%Var{name: n} = var), do: %{var | name: name(n)}
  defp leaf(%Fact{slot: s, field: f} = fact), do: %{fact | slot: name(s), field: name(f)}
  defp leaf(%_{} = struct), do: struct
  defp leaf(list) when is_list(list), do: Enum.map(list, &leaf/1)
  defp leaf(map) when is_map(map), do: Map.new(map, fn {k, v} -> {k, leaf(v)} end)
  defp leaf(v), do: v

  defp names(map), do: leaf(map)

  defp name(n) when is_atom(n) and n not in @not_names, do: Names.name(n)
  defp name(n), do: n
end
