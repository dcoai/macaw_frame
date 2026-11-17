defmodule Macaw.Frame.Document.Validator.Kinds do
  @moduledoc false
  # A layer as its kind judges it (spec/02 §5.2–§5.4; 04-layer-kinds §1.5): the kind
  # registered under its name, read by spelling in the registry the reader gives; its
  # frame's model among the kind's; its channels required and declared; its options of
  # their declared types; its data required unless the kind reads no rows; its steps
  # through the operations registry, every fault re-rooted under the layer; then the
  # kind's own check. A layer kind module answers `channels/0` (each `%{name, required}`,
  # `required` `true`, `false`, `{:unless, names}` or `{:one_of, names}`, `constant`
  # optional), `options/0` (`[{name, %Macaw.Data.Operations.Option{}}]`), `models/0`,
  # `budget/2` (`nil` for a kind that reads no rows) and `validate/2`, and may answer
  # `keys/0`, its own keys of the layer node as key specs.

  alias Macaw.Data.Operations
  alias Macaw.Data.Operations.Option
  alias Macaw.Layers.Var

  @doc false
  # The kind module a layer names, or `nil`: none when the reader gives no registry, the
  # name is no string, or the registry lacks it.
  @spec module(map(), map()) :: module() | nil
  def module(layer, %{layers: layers}) when is_map(layers) do
    case Map.get(layer, :kind) do
      name when is_binary(name) -> Map.get(layers, name)
      _other -> nil
    end
  end

  def module(_layer, _ctx), do: nil

  @doc false
  # A kind's own keys of the layer node (§5.3), each spec keyed as the layer spells it.
  @spec own_specs(map(), map()) :: [map()]
  def own_specs(layer, ctx) do
    with module when module != nil <- module(layer, ctx),
         true <- Code.ensure_loaded?(module) and function_exported?(module, :keys, 0) do
      spellings = Map.new(Map.keys(layer), &{spell(&1), &1})
      for spec <- module.keys(), do: %{spec | key: Map.get(spellings, spell(spec.key), spec.key)}
    else
      _none -> []
    end
  end

  @doc false
  @spec held(atom(), map(), list(), map()) :: [Macaw.Layers.Fault.t()]
  def held(:layer, layer, path, ctx) do
    kind(layer, path, ctx) ++ steps(Map.get(layer, :data), path ++ [:data], ctx)
  end

  def held(:defaults, defaults, path, %{layers: layers}) when is_map(layers) do
    for key <- Map.keys(defaults),
        is_binary(key),
        not Map.has_key?(layers, key),
        do: {path ++ [key], :unknown_key}
  end

  def held(_kind, _map, _path, _ctx), do: []

  # -- the kind -----------------------------------------------------------------------------

  defp kind(layer, path, %{layers: layers} = ctx) when is_map(layers) do
    case Map.get(layer, :kind) do
      name when is_binary(name) ->
        case Map.fetch(layers, name) do
          {:ok, module} -> judged(module, name, layer, path, ctx)
          :error -> [{path ++ [:kind], {:unknown, :layer, name}}]
        end

      _other ->
        []
    end
  end

  defp kind(_layer, _path, _ctx), do: []

  defp judged(module, name, layer, path, ctx) do
    {_frame_name, frame} = ctx.frame || {nil, nil}
    model = model_of(frame)

    model_fault =
      case module.models() do
        :any ->
          []

        _models when model == nil ->
          []

        models ->
          if model in Enum.map(models, &spell/1),
            do: [],
            else: [{path ++ [:kind], {:invalid_for, name}}]
      end

    data =
      if not ctx.partial? and not Map.has_key?(layer, :data) and module.budget(layer, 1) != nil,
        do: [{path ++ [:data], :required}],
        else: []

    model_fault ++
      data ++
      channels(module, name, Map.get(layer, :channels, %{}), path ++ [:channels], ctx) ++
      options(module, name, Map.get(layer, :options, %{}), path ++ [:options], ctx) ++
      module.validate(layer, %{path: path, frame: frame, model: model, design: ctx.design})
  end

  defp model_of(%{kind: kind}) when is_binary(kind), do: kind
  defp model_of(_frame), do: nil

  defp channels(_module, _name, %Var{}, _path, _ctx), do: []

  defp channels(module, name, given, path, ctx) when is_map(given) do
    declared = module.channels()
    names = Enum.map(declared, &spell(&1.name))
    keys = given |> Map.keys() |> Enum.map(&spell/1)

    undeclared =
      for key <- Map.keys(given),
          spell(key) not in names,
          do: {path ++ [key], {:invalid_for, name}}

    missing =
      if ctx.partial?,
        do: [],
        else:
          for(
            channel <- declared,
            missing?(channel, keys),
            do: {path ++ [spell(channel.name)], :required}
          )
          |> Enum.uniq()

    constants =
      for channel <- declared,
          Map.get(channel, :constant, true) == false,
          value <- [Map.get(given, spell(channel.name))],
          is_number(value),
          do: {path ++ [spell(channel.name)], {:invalid_for, name}}

    # A scale end on a channel that takes none (04 §1.2).
    scale_ends =
      for channel <- declared,
          Map.get(channel, :scale_end, true) == false,
          {:scale, _at} <- [Map.get(given, spell(channel.name))],
          do: {path ++ [spell(channel.name)], {:invalid_for, name}}

    undeclared ++ missing ++ constants ++ scale_ends
  end

  defp channels(_module, _name, _given, _path, _ctx), do: []

  defp missing?(%{name: name, required: true}, keys), do: spell(name) not in keys

  defp missing?(%{name: name, required: {:unless, others}}, keys),
    do: spell(name) not in keys and not Enum.all?(others, &(spell(&1) in keys))

  # A group of which one is required reports its first member alone.
  defp missing?(%{name: name, required: {:one_of, [first | _] = group}}, keys),
    do: spell(name) == spell(first) and not Enum.any?(group, &(spell(&1) in keys))

  defp missing?(_channel, _keys), do: false

  defp options(_module, _name, %Var{}, _path, _ctx), do: []

  defp options(module, name, given, path, ctx) when is_map(given) do
    declared = Map.new(module.options(), fn {key, option} -> {spell(key), option} end)

    Enum.flat_map(given, fn {key, value} ->
      case Map.fetch(declared, spell(key)) do
        :error -> [{path ++ [key], {:invalid_for, name}}]
        {:ok, _option} when is_struct(value, Var) -> []
        {:ok, option} -> option_faults(option, value, path ++ [key], ctx)
      end
    end)
  end

  defp options(_module, _name, _given, _path, _ctx), do: []

  defp option_faults(%Option{} = option, value, path, ctx) do
    case Option.check(operations(ctx), option, value) do
      {:ok, _value} -> []
      {:error, reason} -> [{path, reason}]
    end
  end

  # -- the data steps (§5.4) ----------------------------------------------------------------

  defp steps(%{steps: steps}, path, ctx) when is_list(steps) and steps != [] do
    if Enum.any?(steps, &is_struct(&1, Var)) do
      []
    else
      {open, held} = steps |> Enum.map(&unbound/1) |> Enum.unzip()

      case Operations.validate(operations(ctx), open, Map.get(ctx, :step_context, %{})) do
        {:ok, _checked} ->
          []

        {:error, faults} ->
          for {[i | at] = where, reason} <- faults,
              not (reason == :required and match?([_key], at) and
                     spell(hd(at)) in Enum.at(held, i, [])),
              do: {path ++ [:steps | where], reason}
      end
    end
  end

  defp steps(_data, _path, _ctx), do: []

  # A step without the options a variable stands at, in the option or among its list's
  # members (`fields: [var("total")]`), and those options' names: a variable is typed once
  # it is resolved (§7.1), so the operation judges the rest now and a requirement the
  # variable meets is no fault.
  defp unbound(%{} = step) when not is_struct(step) do
    held = for {key, value} <- step, held?(value), do: spell(key)
    {Map.reject(step, fn {_key, value} -> held?(value) end), held}
  end

  defp unbound(step), do: {step, []}

  defp held?(%Var{}), do: true
  defp held?(list) when is_list(list), do: Enum.any?(list, &held?/1)
  defp held?(_value), do: false

  @doc false
  # The columns a layer reads (§5.4): its slot's fields, or the outputs of its steps over
  # them; `nil` when they cannot be known before data (an undeclared slot, a step that
  # does not validate, a variable).
  @spec fields(term(), map()) :: [String.t()] | nil
  def fields(slot, ctx) when is_binary(slot), do: slot_fields(slot, ctx)

  def fields(%{slot: slot} = data, ctx) when is_binary(slot) do
    case {Map.get(data, :steps, []), slot_fields(slot, ctx)} do
      {_steps, nil} -> nil
      {[], fields} -> fields
      {steps, fields} when is_list(steps) -> outputs(steps, slot, fields, ctx)
      _other -> nil
    end
  end

  def fields(_data, _ctx), do: nil

  defp outputs(steps, slot, fields, ctx) do
    types =
      case Map.get(ctx.slots, slot) do
        %{types: %{} = types} when not is_struct(types) -> types
        _other -> %{}
      end

    columns = for f <- fields, do: {f, column_type(Map.get(types, f))}

    if Enum.any?(steps, &is_struct(&1, Var)) do
      nil
    else
      case Operations.outputs(operations(ctx), steps, columns, Map.get(ctx, :step_context, %{})) do
        {:ok, columns} -> Enum.map(columns, &elem(&1, 0))
        {:error, _faults} -> nil
      end
    end
  end

  defp column_type(type) when type in [:time, :number, :category, :text, :color, :point], do: type
  defp column_type(_type), do: :text

  defp slot_fields(slot, ctx) do
    case Map.get(ctx.slots, slot) do
      %{fields: fields} when is_list(fields) -> Enum.filter(fields, &is_binary/1)
      _other -> nil
    end
  end

  defp operations(ctx), do: Map.get(ctx, :operations) || Operations.registry()

  defp spell(key) when is_atom(key), do: Atom.to_string(key)
  defp spell(key), do: key
end
