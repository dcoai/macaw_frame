defmodule Macaw.Frame.Document.Validator.Frames do
  @moduledoc false
  # The frames of a design (spec/02 §2.1, §2.8, §4.1, §4.3): the layout grid's weights, a
  # frame's placement by box or cell, the coordinate model it names (looked up in the
  # registry the reader gives, by spelling) and the keys that model owns, adopted scales
  # and their cycles, and the gestures the interaction node asks of its frame.

  alias Macaw.Layers.Var

  @model_keys [:projection, :fit, :layout, :facet, :viewport]

  @doc false
  @spec held(atom(), map(), list(), map()) :: [Macaw.Base.Fault.t()]
  def held(:design, design, path, ctx) do
    grid(Map.get(design, :layout), path ++ [:layout]) ++
      placements(design, path) ++
      adoptions(ctx.frames, path ++ [:frames], ctx) ++
      interaction(Map.get(design, :interaction), path ++ [:interaction], ctx)
  end

  def held(:frame, frame, path, ctx), do: model(frame, path, ctx)
  def held(_kind, _map, _path, _ctx), do: []

  # -- the layout grid ----------------------------------------------------------------------

  defp grid(%{} = grid, path) when not is_struct(grid) do
    for key <- [:columns, :rows],
        weights <- [Map.get(grid, key)],
        is_list(weights),
        Enum.any?(weights, &(is_number(&1) and &1 <= 0)),
        do: {path, {:weight, key}}
  end

  defp grid(_grid, _path), do: []

  defp placements(design, path) do
    {columns, rows} = dimensions(Map.get(design, :layout))

    for {name, %{} = frame} <- Map.get(design, :frames, %{}) |> as_map(),
        not is_struct(frame),
        fault <- placement(frame, columns, rows, path ++ [:frames, name]),
        do: fault
  end

  defp placement(frame, columns, rows, path) do
    cell = Map.get(frame, :cell)
    span = Map.get(frame, :span) || [1, 1]

    cond do
      Map.has_key?(frame, :box) and Map.has_key?(frame, :cell) -> [{path, :both}]
      not match?([c, r] when is_integer(c) and is_integer(r), cell) -> []
      not match?([w, h] when is_integer(w) and is_integer(h), span) -> []
      outside?(cell, span, columns, rows) -> [{path, :outside}]
      true -> []
    end
  end

  defp outside?([c, r], [w, h], columns, rows),
    do: c < 0 or r < 0 or w < 1 or h < 1 or c + w > columns or r + h > rows

  defp dimensions(%{} = grid) when not is_struct(grid),
    do: {count(Map.get(grid, :columns)), count(Map.get(grid, :rows))}

  defp dimensions(_grid), do: {1, 1}

  defp count(weights) when is_list(weights), do: length(weights)
  defp count(_weights), do: 1

  # -- the model ----------------------------------------------------------------------------

  defp model(frame, path, %{models: models} = ctx) when is_map(models) do
    case Map.get(frame, :kind) do
      name when is_binary(name) ->
        case Map.fetch(models, name) do
          {:ok, module} -> owned(module, name, frame, path, ctx)
          :error -> [{path ++ [:kind], {:unknown, :coordinates, name}}]
        end

      _var_or_fault ->
        []
    end
  end

  defp model(_frame, _path, _ctx), do: []

  # The keys a model owns: another model's is `{:invalid_for, model}`, one this model
  # requires is `:required`; then the model's own checks.
  defp owned(module, name, frame, path, ctx) do
    keys = module.keys()
    own = Enum.map(keys, &elem(&1, 0))

    foreign =
      for key <- @model_keys,
          Map.has_key?(frame, key),
          Atom.to_string(key) not in own,
          do: {path ++ [key], {:invalid_for, name}}

    required =
      for {key, %{required: true}} <- keys,
          not ctx.partial?,
          not Enum.any?(Map.keys(frame), &(spell(&1) == key)),
          do: {path ++ [key], :required}

    # A model's own faults are marked, so the validator drops one the document's own
    # checks already report at its path or under it (`Validator.settled/1`). The models
    # are handed on, so a facet resolves its inner model in the Frame module's registry.
    modeled =
      for {at, reason} <- module.validate(frame, model_context(path, ctx)),
          do: {at, {:__model__, reason}}

    foreign ++ required ++ modeled
  end

  # What a model validates in: the frame's path, the design and, where the Frame passes
  # one, the models' registry, so a facet resolves its inner model without building one.
  defp model_context(path, %{models: models} = ctx) when is_map(models),
    do: %{path: path, design: ctx.design, registry: models}

  defp model_context(path, ctx), do: %{path: path, design: ctx.design}

  # -- adopted scales (§4.3) ----------------------------------------------------------------

  defp adoptions(frames, path, ctx) when ctx.refs? do
    for {name, %{scales: %{} = scales}} <- frames,
        {scale, {:frame, owner, adopted}} <- scales,
        fault <- adoption(frames, {name, scale}, {owner, adopted}, path ++ [name, :scales, scale]),
        do: fault
  end

  defp adoptions(_frames, _path, _ctx), do: []

  defp adoption(frames, start, {owner, adopted}, path) do
    case Map.fetch(frames, owner) do
      :error ->
        [{path, {:undeclared, :frame, owner}}]

      {:ok, %{scales: %{} = scales}} when is_map_key(scales, adopted) ->
        if cycle?(frames, start, {owner, adopted}, MapSet.new([start])),
          do: [{path, {:cycle, :scale, elem(start, 1)}}],
          else: []

      {:ok, _frame} ->
        [{path, {:undeclared, :scale, adopted}}]
    end
  end

  defp cycle?(_frames, start, start, _seen), do: true

  defp cycle?(frames, start, {frame, scale} = at, seen) do
    case scale_of(frames, frame, scale) do
      {:frame, owner, adopted} ->
        next = {owner, adopted}

        if MapSet.member?(seen, next) and next != start,
          do: false,
          else: cycle?(frames, start, next, MapSet.put(seen, at))

      _node ->
        false
    end
  end

  # -- interaction (§2.8) -------------------------------------------------------------------

  defp interaction(%{} = node, path, ctx) when not is_struct(node) and ctx.refs? do
    {name, frame} = acting(node, ctx.frames)

    undeclared =
      case Map.get(node, :frame) do
        named when is_binary(named) and not is_map_key(ctx.frames, named) ->
          [{path ++ [:frame], {:undeclared, :frame, named}}]

        _other ->
          []
      end

    undeclared ++ gestures(node, name, frame, path, ctx)
  end

  defp interaction(_node, _path, _ctx), do: []

  defp acting(node, frames) do
    case Map.get(node, :frame) do
      name when is_binary(name) and is_map_key(frames, name) -> {name, Map.fetch!(frames, name)}
      _first -> frames |> Enum.sort_by(&elem(&1, 0)) |> List.first({nil, nil})
    end
  end

  defp gestures(node, name, frame, path, ctx) do
    kind = model_name(frame)

    inverting =
      for gesture <- [:brush, :zoom], Map.get(node, gesture) == :x do
        x = x_kind(name, frame, ctx.frames)

        cond do
          kind != "cartesian" -> {path ++ [gesture], {gesture, :model, kind}}
          x not in [:linear, :time] -> {path ++ [gesture], {gesture, :x_scale, x}}
          true -> nil
        end
      end

    geographic_only =
      for gesture <- [:pan, :locate],
          Map.get(node, gesture) == true and kind != "geographic",
          do: {path ++ [gesture], {gesture, :model, kind}}

    Enum.reject(inverting, &is_nil/1) ++ geographic_only
  end

  defp model_name(%{kind: kind}) when is_binary(kind), do: kind
  defp model_name(_frame), do: nil

  # The kind of a frame's `x` through any adoption, `nil` when it declares none.
  defp x_kind(name, _frame, frames), do: scale_kind(scale_of(frames, name, "x"), frames, 0)

  defp scale_of(frames, frame, scale) do
    with %{scales: %{} = scales} <- as_map(Map.get(frames, frame)),
         do: Map.get(scales, scale),
         else: (_ -> nil)
  end

  defp spell(key) when is_atom(key), do: Atom.to_string(key)
  defp spell(key), do: key

  defp scale_kind(%{kind: kind}, _frames, _depth), do: kind

  defp scale_kind({:frame, owner, scale}, frames, depth) when depth < 16,
    do: scale_kind(scale_of(frames, owner, scale), frames, depth + 1)

  defp scale_kind(_other, _frames, _depth), do: nil

  defp as_map(%Var{}), do: %{}
  defp as_map(map) when is_map(map), do: map
  defp as_map(_other), do: %{}
end
