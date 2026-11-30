defmodule Macaw.Frame.Document.Validator.Types do
  @moduledoc false
  # The type check of one value at its path (spec/02 §1.4, §10.1): each type of §1.4's
  # table accepts its examples and refuses another with `{:type, type}`, recursing into
  # nodes, lists and name maps; a reference is checked against what the design declares
  # (§10.1's references), unless the walk is a fragment's, which looks nothing up (§16.1).
  # A variable and a fact are accepted at every position (§1.4), their own declarations
  # checked.

  alias Macaw.Frame.Document.{Schema, Validator, Words}
  alias Macaw.Frame.Fact
  alias Macaw.Base.Names
  alias Macaw.Layers.{Color, Var}
  alias Macaw.Layers.Color.Typed

  @not_names [nil, true, false]
  @units Words.units()
  @anchors Words.anchors()
  @frame_points Words.frame_points()

  @doc false
  @spec check(Schema.type(), term(), list(), map()) :: [Macaw.Base.Fault.t()]
  def check(_type, %Var{name: name}, path, ctx), do: var(name, path, ctx)
  def check(_type, %Fact{} = fact, path, ctx), do: fact(fact, path, ctx)

  def check({:node, kind}, v, path, ctx) when is_map(v) and not is_struct(v),
    do: Validator.node(kind, v, path, ctx)

  def check({:list, t}, v, path, ctx) when is_list(v) do
    if proper?(v) do
      v |> Enum.with_index() |> Enum.flat_map(fn {e, i} -> check(t, e, path ++ [i], ctx) end)
    else
      [{path, {:type, {:list, t}}}]
    end
  end

  def check({:map, t}, v, path, ctx) when is_map(v) and not is_struct(v) do
    Enum.flat_map(v, fn {k, e} ->
      if Names.name?(k), do: check(t, e, path ++ [k], ctx), else: [{path ++ [k], {:type, :name}}]
    end)
  end

  def check({:one_of, types} = t, v, path, ctx) do
    case Schema.select(types, v) do
      nil -> [{path, {:type, t}}]
      type -> check(type, v, path, ctx)
    end
  end

  def check({:enum, allowed}, v, path, _ctx) do
    if v in allowed, do: [], else: [{path, {:enum, allowed}}]
  end

  def check({:ref, kind}, v, path, ctx) when is_binary(v) and v != "", do: ref(kind, v, path, ctx)

  def check({:ref, kind}, {kind, n}, _path, _ctx) when is_integer(n) and n > 0, do: []

  def check({:ref, kind}, {other, n}, path, _ctx) when is_atom(other) and is_integer(n) and n > 0,
    do: [{path, {:ref_kind, kind, other}}]

  def check(:field, v, path, ctx) when is_binary(v) and v != "", do: field(v, path, ctx)

  def check(:field_ref, {:field, f}, path, ctx) when is_binary(f) and f != "",
    do: field(f, path, ctx)

  def check(:generator, {:generate, n, args} = call, path, ctx)
      when is_binary(n) and is_list(args),
      do: Macaw.Frame.Document.Validator.Generators.call(call, path, ctx)

  def check(:channel, v, _path, _ctx) when is_number(v), do: []
  def check(:channel, v, path, ctx) when is_binary(v) and v != "", do: field(v, path, ctx)

  def check(:channel, {:field, f}, path, ctx) when is_binary(f) and f != "",
    do: field(f, path, ctx)

  def check(:channel, {:scale, which}, _path, _ctx) when which in [:min, :max, :boundary], do: []

  def check(:layer_kind, v, _path, _ctx) when is_binary(v) and v != "", do: []
  def check(:model, v, _path, _ctx) when is_binary(v) and v != "", do: []

  def check(:adopted, {:frame, f, s}, _path, _ctx) when is_binary(f) and is_binary(s), do: []

  def check(:budget, nil, _path, _ctx), do: []
  def check(:budget, n, _path, _ctx) when is_integer(n) and n > 0, do: []
  def check(:budget, {:per_px, k}, _path, _ctx) when is_number(k) and k > 0, do: []

  def check(:key_order, {:keys, keys}, path, _ctx) when is_list(keys) do
    if Enum.all?(keys, &Names.name?/1), do: [], else: [{path, {:type, :key_order}}]
  end

  def check(:extent, :auto, _path, _ctx), do: []
  def check(:extent, :window, _path, _ctx), do: []

  def check(:extent, v, path, ctx) when is_list(v) do
    v
    |> Enum.with_index()
    |> Enum.flat_map(fn
      {%Var{} = var, i} -> check(:term, var, path ++ [i], ctx)
      {%Fact{} = fact, i} -> check(:term, fact, path ++ [i], ctx)
      {_member, _i} -> []
    end)
  end

  def check(:range, :auto, _path, _ctx), do: []

  def check(:range, v, path, ctx) when is_list(v) do
    v
    |> Enum.with_index()
    |> Enum.flat_map(fn
      {n, _i} when is_number(n) -> []
      {%DateTime{}, _i} -> []
      {member, i} -> check(:color, member, path ++ [i], ctx)
    end)
  end

  def check(:text, v, path, ctx) when is_binary(v) do
    case Macaw.Frame.Text.parse(v) do
      {:ok, parts} -> Enum.flat_map(parts, &part(&1, path, ctx))
      {:error, reason} -> [{path, {:template, reason}}]
    end
  end

  def check(:anchor, v, _path, _ctx) when v in @anchors, do: []

  def check(:anchor, {:axis, s}, path, ctx) when is_binary(s),
    do: ref(:scale, s, path ++ [:axis], ctx)

  def check(:anchor, {:frame, c}, _path, _ctx) when c in @frame_points, do: []

  def check(:anchor, {:data, [x, y]}, _path, _ctx)
      when (is_number(x) or is_struct(x)) and (is_number(y) or is_struct(y)),
      do: []

  def check(:color, v, path, ctx), do: Validator.Colors.check(v, path, ctx)

  def check(:ramp, {:ramp, name}, path, ctx) when is_binary(name),
    do: Validator.Colors.ramp(name, path, ctx)

  # A ring range's inner radius (spec/03 §7.5) where a color map could stand.
  def check(:color_map, %{ring: inner} = map, path, ctx) when map_size(map) == 1,
    do: check(:number, inner, path ++ [:ring], ctx)

  def check(:color_map, map, path, ctx) when is_map(map) and not is_struct(map) do
    Enum.flat_map(map, fn {k, c} -> check(:color, c, path ++ [k], ctx) end)
  end

  def check(:size, {n, unit}, path, _ctx) when is_number(n) and is_atom(unit),
    do: if(unit in @units, do: [], else: [{path, {:type, :size}}])

  def check(:size, v, _path, _ctx) when is_number(v), do: []
  def check(:size, v, path, ctx) when is_atom(v) and v not in @not_names, do: slot(v, path, ctx)

  def check(:length, {n, unit}, path, _ctx) when is_number(n) and is_atom(unit),
    do: if(unit in @units, do: [], else: [{path, {:type, :length}}])

  def check(:length, v, _path, _ctx) when is_number(v), do: []

  def check(:font, v, _path, _ctx) when is_binary(v), do: []
  def check(:font, v, path, ctx) when is_atom(v) and v not in @not_names, do: slot(v, path, ctx)
  def check(:slot, {:series, i}, _path, _ctx) when is_integer(i) and i > 0, do: []
  def check(:slot, v, path, ctx) when is_atom(v) and v not in @not_names, do: slot(v, path, ctx)
  def check(:url, %Macaw.Layers.Url{}, _path, _ctx), do: []

  def check(:term, v, path, ctx), do: term(v, path, ctx)

  def check(:name, v, _path, _ctx) when is_binary(v) and v != "", do: []
  def check(:integer, v, _path, _ctx) when is_integer(v), do: []
  def check(:number, v, _path, _ctx) when is_number(v), do: []
  def check(:boolean, v, _path, _ctx) when is_boolean(v), do: []
  def check(:string, v, _path, _ctx) when is_binary(v), do: []

  def check(type, _v, path, _ctx), do: [{path, {:type, type}}]

  # -- a text's parts (§7.4) ----------------------------------------------------------------

  defp part(part, _path, _ctx) when is_binary(part), do: []
  defp part(%Var{name: name}, path, ctx), do: var(name, path, ctx)

  defp part({:field, f}, path, %{site: site} = ctx) do
    if site in [:layer_label, :tooltip, :layer],
      do: field(f, path, ctx),
      else: [{path, {:invalid_for, site || :text}}]
  end

  defp part(%Fact{key: key} = fact, path, ctx) do
    if Fact.word?(key), do: fact(fact, path, ctx), else: [{path, {:invalid_for, :text}}]
  end

  defp part(_other, path, _ctx), do: [{path, {:type, :text}}]

  # -- references ---------------------------------------------------------------------------

  @doc false
  # A name declared under its kind's map (§10.1), checked against an empty set when the
  # declaring map is absent; a fragment's walk looks nothing up.
  @spec ref(atom(), String.t(), list(), map()) :: [Macaw.Base.Fault.t()]
  def ref(_kind, _name, _path, %{refs?: false}), do: []

  def ref(:scale, name, path, ctx) do
    case ctx.frame do
      {_frame, %{scales: scales}} when is_map(scales) ->
        if Map.has_key?(scales, name), do: [], else: [{path, {:undeclared, :scale, name}}]

      _no_scales ->
        [{path, {:undeclared, :scale, name}}]
    end
  end

  def ref(:style, name, path, ctx) do
    if Map.has_key?(ctx.styles, name) or name in Schema.furniture() or
         name in Macaw.Layers.Theme.style_names(ctx.theme),
       do: [],
       else: [{path, {:undeclared, :style, name}}]
  end

  def ref(:slot, name, path, ctx), do: declared(ctx.slots, :slot, name, path)
  def ref(:var, name, path, ctx), do: declared(ctx.vars, :var, name, path)
  def ref(:paint, name, path, ctx), do: declared(ctx.defs, :paint, name, path)
  def ref(:frame, name, path, ctx), do: declared(ctx.frames, :frame, name, path)
  def ref(_kind, _name, _path, _ctx), do: []

  defp declared(map, kind, name, path),
    do: if(Map.has_key?(map, name), do: [], else: [{path, {:undeclared, kind, name}}])

  defp var(name, path, ctx) when is_binary(name), do: ref(:var, name, path, ctx)
  defp var(_name, path, _ctx), do: [{path, {:type, :name}}]

  # A field of the layer's slot, or of its steps' outputs (§5.4); a layer that reads no
  # declared slot reads every field.
  defp field(_name, _path, %{refs?: false}), do: []

  defp field(name, path, %{layer: %{fields: fields}}) when is_list(fields) do
    if name in fields, do: [], else: [{path, {:undeclared, :field, name}}]
  end

  defp field(_name, _path, _ctx), do: []

  # A fact checked before application (§7.3): its slot declared, its field one of the
  # slot's, its key a fact key.
  defp fact(%Fact{key: key} = fact, path, ctx) do
    key_faults = if key in Fact.keys(), do: [], else: [{path, {:enum, Fact.keys()}}]
    key_faults ++ fact_slot(fact, path, ctx)
  end

  defp fact_slot(_fact, _path, %{refs?: false}), do: []

  defp fact_slot(%Fact{slot: slot, field: field}, path, ctx) do
    case Map.fetch(ctx.slots, slot) do
      {:ok, %{fields: fields}} when is_list(fields) ->
        if field in fields, do: [], else: [{path, {:undeclared_field, slot, field}}]

      {:ok, _node} ->
        []

      :error ->
        [{path, {:undeclared, :slot, slot}}]
    end
  end

  # A theme slot (§1.4, §3.2): one of the theme's slots or a role.
  defp slot(v, path, ctx) do
    spelling = Atom.to_string(v)

    if v in Words.slots() or spelling in Macaw.Layers.Theme.slots(ctx.theme),
      do: [],
      else: [{path, {:undeclared, :slot, spelling}}]
  end

  # Any value with a document form (§1.4): a variable or a fact inside it still checked.
  defp term(%Var{name: name}, path, ctx), do: var(name, path, ctx)
  defp term(%Fact{} = fact, path, ctx), do: fact(fact, path, ctx)
  defp term(%_{}, _path, _ctx), do: []

  defp term(list, path, ctx) when is_list(list) do
    list |> Enum.with_index() |> Enum.flat_map(fn {e, i} -> term(e, path ++ [i], ctx) end)
  end

  defp term(map, path, ctx) when is_map(map),
    do: Enum.flat_map(map, fn {k, v} -> term(v, path ++ [k], ctx) end)

  defp term(_leaf, _path, _ctx), do: []

  defp proper?([]), do: true
  defp proper?([_ | tail]), do: proper?(tail)
  defp proper?(_improper), do: false

  @doc false
  # Whether a value is a color the theme's forms read (§3.2), for a caller that sorts
  # alternatives.
  @spec color?(term()) :: boolean()
  def color?(%Color{}), do: true
  def color?(v), do: Typed.value?(v)
end
