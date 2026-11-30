defmodule Macaw.Frame.Document.Form do
  @moduledoc false
  # The frame document's values in `Macaw.Layers.Form`'s map form (spec/02 §11): what
  # `Macaw.Frame.Document` answers as a `Macaw.Layers.Form` type. The kernel writes what
  # JSON has a form for (atom keys from `keys/0`, strings, every other atom as `$atom`,
  # times, URLs); this module writes the rest under the live tags of
  # `Macaw.Frame.Document.Tags`: a variable, an id and a use site by
  # `Macaw.Layers.Fragment`, a typed or literal color by `Macaw.Layers.Color.Form`, and the
  # design's own tuples. Every value written reads back as itself. Nothing here makes an
  # atom: a spelling is looked up in a closed table, and a payload this reader does not
  # read is `:default`, which the kernel refuses at its path.

  alias Macaw.Frame.Document.{Schema, Words}
  alias Macaw.Frame.Fact
  alias Macaw.Layers.Color.Form, as: ColorForm
  alias Macaw.Base.Vocabulary
  alias Macaw.Layers.{Fragment, Use, Var}

  @type_module Macaw.Frame.Document
  @units Vocabulary.table(Words.units())
  @fact_keys Vocabulary.table(Fact.keys())
  @frame_points Vocabulary.table(Words.frame_points())
  @color_tags ColorForm.tags()

  defguardp is_name(v) when is_binary(v) and v != ""

  # -- encode -------------------------------------------------------------------------------

  @spec encode_value(term()) :: {:ok, term()} | :default
  def encode_value(%Var{} = var), do: Fragment.encode_value(@type_module, var)
  def encode_value(%Use{} = use), do: Fragment.encode_value(@type_module, use)
  def encode_value(%Macaw.Layers.Color{} = color), do: ColorForm.encode_value(color)

  def encode_value(%Fact{slot: s, field: f, key: k})
      when is_name(s) and is_name(f) and is_atom(k),
      do: {:ok, %{"$fact" => [s, f, Atom.to_string(k)]}}

  def encode_value({:field, f}) when is_name(f), do: {:ok, %{"$field" => f}}

  def encode_value({:generate, name, args}) when is_name(name) and is_list(args),
    do: tagged("$generate", [name, args])

  def encode_value({:paint, name}) when is_name(name), do: {:ok, %{"$paint" => name}}
  def encode_value({:ramp, name}) when is_name(name), do: {:ok, %{"$ramp" => name}}

  def encode_value({:scale, which}) when which in [:min, :max, :boundary],
    do: {:ok, %{"$scale" => Atom.to_string(which)}}

  def encode_value({:axis, s}) when is_name(s), do: {:ok, %{"$axis" => s}}

  def encode_value({:frame, c}) when is_atom(c) and c not in [nil, true, false],
    do: {:ok, %{"$frame" => Atom.to_string(c)}}

  def encode_value({:frame, f, s}) when is_name(f) and is_name(s),
    do: {:ok, %{"$adopted" => [f, s]}}

  def encode_value({:data, [x, y]}), do: tagged("$data", [x, y])
  def encode_value({:per_px, k}) when is_number(k), do: {:ok, %{"$per_px" => k}}
  def encode_value({:keys, keys}) when is_list(keys), do: tagged("$keys", keys)
  def encode_value({:state, name}) when is_name(name), do: {:ok, %{"$state" => name}}

  # A ring range (spec/03 §7.5), its inner radius as a value.
  def encode_value(%{ring: inner} = ring) when map_size(ring) == 1, do: tagged("$ring", inner)

  # A choice (§7.5): the value it is on, its cases as pairs in term order, and its `:else`
  # case last when it has one.
  def encode_value({:case, on, cases}) when is_map(cases) and not is_struct(cases) do
    {otherwise, named} = Map.pop(cases, :else, :none)
    pairs = named |> Enum.sort() |> Enum.map(fn {k, v} -> [k, v] end)
    tagged("$case", if(otherwise == :none, do: [on, pairs], else: [on, pairs, otherwise]))
  end

  def encode_value({n, unit}) when is_number(n) and is_atom(unit) do
    if Map.has_key?(@units, Atom.to_string(unit)),
      do: {:ok, %{"$unit" => [n, Atom.to_string(unit)]}},
      else: :default
  end

  def encode_value({:series, i} = slot) when is_integer(i), do: ColorForm.encode_value(slot)

  def encode_value({:ramp, name, t}) when is_name(name) and is_number(t),
    do: {:ok, %{"$ramp" => [name, t]}}

  def encode_value({kind, n} = id) when is_atom(kind) and is_integer(n),
    do: Fragment.encode_value(@type_module, id)

  # A theme color, a series slot, a ramp position or a transform: the theme's own tags. A
  # transform's operands are written in the same way.
  def encode_value(value) when is_tuple(value) do
    if Macaw.Layers.Color.Typed.tagged?(value) or Macaw.Layers.Color.Typed.transform?(value),
      do: color(value),
      else: :default
  end

  # A map no key table keys (a color map by categories that are no names): its pairs, in
  # term order (§11.2).
  def encode_value(map) when is_map(map) and not is_struct(map) do
    classes = Enum.map(Map.keys(map), &key_class/1)

    if :unknown not in classes and :pair in classes,
      do: tagged("$pairs", map |> Enum.sort() |> Enum.map(fn {k, v} -> [k, v] end)),
      else: :default
  end

  def encode_value(_term), do: :default

  # A key the kernel writes (a string, a key word), one only pairs carry (the library's
  # word that is no key, a number, a boolean), or an atom no table has, which the kernel
  # refuses at its path.
  defp key_class(k) when is_binary(k), do: :key
  defp key_class(k) when is_boolean(k) or is_nil(k), do: :pair

  defp key_class(k) when is_atom(k) do
    spelling = Atom.to_string(k)

    cond do
      Map.has_key?(Words.keys(), spelling) -> :key
      Map.has_key?(Words.atoms(), spelling) -> :pair
      true -> :unknown
    end
  end

  defp key_class(_k), do: :pair

  defp color({:blend, list}) when is_list(list), do: operands("$blend", list)
  defp color({:contrast, :under}), do: {:ok, %{"$contrast" => "under"}}
  defp color({:contrast, c}), do: with({:ok, c} <- form(c), do: {:ok, %{"$contrast" => c}})

  defp color({op, c, t})
       when is_number(t) and op in [:intensity, :alpha, :lighten, :darken, :saturate] do
    with {:ok, c} <- form(c), do: {:ok, %{"$#{op}" => [c, t]}}
  end

  defp color({:shade, c, n}) when is_number(n),
    do: with({:ok, c} <- form(c), do: {:ok, %{"$shade" => [c, n]}})

  defp color(value), do: ColorForm.encode_value(value)

  defp operands(tag, list) do
    Enum.reduce_while(list, {:ok, []}, fn c, {:ok, acc} ->
      case form(c) do
        {:ok, form} -> {:cont, {:ok, acc ++ [form]}}
        :default -> {:halt, :default}
      end
    end)
    |> case do
      {:ok, forms} -> {:ok, %{tag => forms}}
      :default -> :default
    end
  end

  defp form(value) do
    case encode_value(value) do
      {:ok, form} -> {:ok, form}
      :default -> :default
    end
  end

  # A tag whose payload holds values: the payload in its own map form.
  defp tagged(tag, payload) do
    case Macaw.Layers.Form.encode_term(payload, @type_module) do
      {:ok, form} -> {:ok, %{tag => form}}
      {:error, _faults} -> :default
    end
  end

  # -- decode -------------------------------------------------------------------------------

  @spec decode_value(String.t(), term()) :: {:ok, term()} | :default
  def decode_value(tag, payload) when tag in ["$var", "$id", "$use"],
    do: Fragment.decode_value(@type_module, tag, payload)

  def decode_value("$fact", [s, f, k]) when is_name(s) and is_name(f),
    do: lookup(@fact_keys, k, &%Fact{slot: s, field: f, key: &1})

  def decode_value("$field", f) when is_name(f), do: {:ok, {:field, f}}

  def decode_value("$generate", [name, args]) when is_name(name) and is_list(args),
    do: {:ok, {:generate, name, args}}

  def decode_value("$paint", name) when is_name(name), do: {:ok, {:paint, name}}
  def decode_value("$ramp", name) when is_name(name), do: {:ok, {:ramp, name}}
  def decode_value("$scale", "min"), do: {:ok, {:scale, :min}}
  def decode_value("$scale", "max"), do: {:ok, {:scale, :max}}
  def decode_value("$scale", "boundary"), do: {:ok, {:scale, :boundary}}
  def decode_value("$axis", s) when is_name(s), do: {:ok, {:axis, s}}
  def decode_value("$frame", c), do: lookup(@frame_points, c, &{:frame, &1})

  def decode_value("$adopted", [f, s]) when is_name(f) and is_name(s),
    do: {:ok, {:frame, f, s}}

  def decode_value("$data", [x, y]), do: {:ok, {:data, [x, y]}}
  def decode_value("$per_px", k) when is_number(k), do: {:ok, {:per_px, k}}
  def decode_value("$keys", keys) when is_list(keys), do: {:ok, {:keys, keys}}
  def decode_value("$state", name) when is_name(name), do: {:ok, {:state, name}}
  def decode_value("$ring", inner), do: {:ok, %{ring: inner}}
  def decode_value("$case", [on, pairs]) when is_list(pairs), do: choice(on, pairs, %{})

  def decode_value("$case", [on, pairs, otherwise]) when is_list(pairs),
    do: choice(on, pairs, %{else: otherwise})

  def decode_value("$unit", [n, unit]) when is_number(n), do: lookup(@units, unit, &{n, &1})

  def decode_value("$slot", spelling) when is_binary(spelling),
    do: lookup(Words.atoms(), spelling, & &1)

  def decode_value("$pairs", pairs) when is_list(pairs) do
    if Enum.all?(pairs, &match?([_k, _v], &1)),
      do: {:ok, Map.new(pairs, fn [k, v] -> {k, v} end)},
      else: :default
  end

  def decode_value(tag, payload) when tag in @color_tags, do: ColorForm.decode_value(tag, payload)
  def decode_value(_tag, _payload), do: :default

  defp choice(on, pairs, otherwise) do
    if Enum.all?(pairs, &match?([_k, _v], &1)),
      do: {:ok, {:case, on, Map.merge(Map.new(pairs, fn [k, v] -> {k, v} end), otherwise)}},
      else: :default
  end

  defp lookup(table, spelling, build) do
    case Vocabulary.fetch(table, spelling) do
      {:ok, found} -> {:ok, build.(found)}
      :error -> :default
    end
  end

  # -- name maps ----------------------------------------------------------------------------

  # Whether the map at `path` is keyed by names (§11.1): a `:union` or `:deep` key's map, as
  # the kernel walks the type's specs, and every other map the schema types as names to
  # values or keys by its owner's strings: a slot's types and requires, a color map's
  # categories, a layer's channels, options and scale renames, a step, a defaults node's
  # kind entries.
  @spec name_map?([term()]) :: boolean()
  def name_map?(path) do
    Fragment.name_map?(@type_module, path) or match?({:names, _}, position(path))
  end

  defp position([{:tag, "$use"}, local | path]) when local in ["local", :local],
    do: position(path)

  defp position([{:tag, _} | _path]), do: :leaf
  defp position(path), do: Enum.reduce(path, {:node, :design}, &step/2)

  defp step(key, {:node, kind}) do
    cond do
      Schema.open?(kind) or kind == :layer_scales -> :leaf
      true -> typed(node_type(kind, key))
    end
  end

  defp step(_name, {:names, type}), do: typed(type)
  defp step(i, {:list, type}) when is_integer(i), do: typed(type)
  defp step(_key, _position), do: :leaf

  # A key of a node, the singular wrappers of a fragment's root among them.
  defp node_type(:design, key) do
    if key in Words.wrappers() and Schema.key(:design, key) == nil,
      do: {:node, wrapped(key)},
      else: schema_type(:design, key)
  end

  defp node_type(kind, key), do: schema_type(kind, key)

  defp wrapped(:layer), do: :layer
  defp wrapped(key), do: key

  defp schema_type(kind, key) do
    case Schema.key(kind, key) do
      %{type: type} -> type
      nil -> nil
    end
  end

  defp typed({:node, kind}) when kind in [:channels, :options, :layer_scales],
    do: {:names, :term}

  defp typed({:list, {:node, :step}}), do: {:list, {:open, :step}}
  defp typed({:open, _kind}), do: {:names, :term}
  defp typed({:node, kind}), do: {:node, kind}
  defp typed({:map, type}), do: {:names, type}
  defp typed(:color_map), do: {:names, :color}
  defp typed({:list, type}), do: {:list, type}

  defp typed({:one_of, types}) do
    Enum.find_value(types, :leaf, fn
      {:node, _} = t -> typed(t)
      _t -> nil
    end)
    |> case do
      :leaf -> Enum.find_value(types, :leaf, &mapped/1)
      found -> found
    end
  end

  defp typed(_type), do: :leaf

  defp mapped({:map, _} = t), do: typed(t)
  defp mapped(:color_map), do: typed(:color_map)
  defp mapped(_t), do: nil
end
