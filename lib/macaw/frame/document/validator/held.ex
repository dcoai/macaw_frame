defmodule Macaw.Frame.Document.Validator.Held do
  @moduledoc false
  # What a node's keys owe each other (spec/02 §2–§6, §10.1), after each key is typed: a
  # slot's names among its fields, a declared paint's type and stops, a legend's scale or
  # values, an axis's measure, a fit's fields, a tooltip's events, a scale's range for its
  # kind and its zone, the untrusted strings a style sends to CSS and SVG. Each part of the
  # validator that judges one concern is called from here, node by node.

  alias Macaw.Frame.Document.Validator.{
    Bindings,
    Frames,
    Generators,
    Kinds,
    Motion,
    Palette,
    Units
  }

  alias Macaw.Layers.{Untrusted, Var}

  @reserved ~w(brush zoom reset pick view)
  @ordinal_colors [:ordinal]
  @color_kinds [:sequential, :diverging, :threshold, :quantize, :quantile]
  @no_ramp [:quantize, :quantile, :linear, :log, :power, :sqrt, :symlog, :time, :band, :radial]

  @doc false
  @spec held(atom(), map(), list(), map()) :: [Macaw.Layers.Fault.t()]
  def held(kind, map, path, ctx) do
    own(kind, map, path, ctx) ++
      Units.faults(kind, map, path) ++
      Motion.faults(kind, map, path) ++
      Bindings.faults(kind, map, path, ctx) ++
      Generators.faults(kind, map, path, ctx) ++
      Frames.held(kind, map, path, ctx) ++
      Kinds.held(kind, map, path, ctx) ++
      Palette.held(kind, map, path, ctx)
  end

  # A slot's types, requires, optional and many name only its fields (§2.3), and so do its
  # static rows, each a map: the rows a text form fills a diagram's slots with (spec/13
  # §7.3), which a source bound to the slot replaces.
  defp own(:slot, %{fields: fields} = slot, path, _ctx) when is_list(fields) do
    named =
      for key <- [:types, :requires, :optional, :many],
          name <- names(Map.get(slot, key)),
          name not in fields,
          do: {path ++ [key, name], {:undeclared, :field, name}}

    named ++ rows(Map.get(slot, :rows), fields, path ++ [:rows])
  end

  # A legend of declared values needs no scale; one without either needs its scale (§4.5);
  # a count of entries or characters is at least 1.
  defp own(:legend, legend, path, _ctx) do
    for key <- [:max_label, :min_entries],
        n <- [Map.get(legend, key)],
        is_integer(n) and n < 1,
        do: {path ++ [key], {:type, :pos_integer}}
  end

  # An axis's measure reads as a unit, of its quantity's dimension (§4.4).
  defp own(:measure, measure, path, _ctx) do
    case {Map.get(measure, :unit), Map.get(measure, :quantity)} do
      {unit, quantity} when is_binary(unit) ->
        case Macaw.Data.Quantity.resolve(%{unit: unit, quantity: quantity}) do
          {:ok, _measure} -> []
          {:error, {:unit, code, reason}} -> [{path ++ [:unit], {:unit, code, reason}}]
          {:error, {:quantity, q, code}} -> [{path ++ [:unit], {:quantity, q, code}}]
          {:error, _other} -> []
        end

      _none ->
        []
    end
  end

  # A fit reads points through `fields` or geometries through `field`: one of them (§4.6).
  defp own(:fit, fit, path, ctx) do
    case {Map.has_key?(fit, :fields), Map.has_key?(fit, :field)} do
      {true, true} -> [{path ++ [:field], {:invalid_for, :fit}}]
      {false, false} when not ctx.partial? -> [{path ++ [:fields], :required}]
      _one -> []
    end
  end

  # A layer's events are the Frame's to declare, its own names never the Frame's (§5.6).
  defp own(:tooltip, tooltip, path, _ctx) do
    event = Map.get(tooltip, :event)
    context = Map.get(tooltip, :context_event)

    reserved =
      for key <- [:event, :context_event],
          name <- [Map.get(tooltip, key)],
          name in @reserved,
          do: {path ++ [key], {:reserved, :event, name}}

    same =
      if is_binary(event) and event == context,
        do: [{path ++ [:context_event], {:same_name, :event}}],
        else: []

    reserved ++ same
  end

  # A declared paint is a gradient or a hatch: a type, and a gradient's stops, two at least
  # (§2.7).
  defp own(:design, %{defs: defs}, path, ctx) when is_map(defs) and not is_struct(defs) do
    for {name, %{} = paint} <- defs,
        not is_struct(paint),
        fault <- declared_paint(paint, path ++ [:defs, name], ctx),
        do: fault
  end

  # A scale's range for its kind (§4.3) and its display zone.
  defp own(:scale, scale, path, _ctx) do
    kind = Map.get(scale, :kind)
    range = Map.get(scale, :range)

    range_faults(kind, range, path ++ [:range]) ++
      polarity(scale, range, path) ++ zone(Map.get(scale, :zone), path ++ [:zone])
  end

  # Strings a style sends to CSS and SVG are untrusted (§10.3).
  defp own(:font, %{family: family}, path, _ctx) when is_binary(family),
    do: Untrusted.check(:font_family, family, path ++ [:family])

  defp own(:style, %{class: class}, path, _ctx) when is_binary(class),
    do: Untrusted.check(:class, class, path ++ [:class])

  defp own(_kind, _map, _path, _ctx), do: []

  defp rows(rows, fields, path) when is_list(rows) do
    rows
    |> Enum.with_index()
    |> Enum.flat_map(fn
      {%{} = row, i} when not is_struct(row) ->
        for key <- Map.keys(row),
            name = names_of(key),
            name not in fields,
            do: {path ++ [i, name], {:undeclared, :field, name}}

      {_row, i} ->
        [{path ++ [i], {:type, :row}}]
    end)
  end

  defp rows(_rows, _fields, _path), do: []

  defp names_of(key) when is_binary(key), do: key
  defp names_of(key) when is_atom(key), do: Atom.to_string(key)
  defp names_of(key), do: inspect(key)

  defp names(nil), do: []
  defp names(%Var{}), do: []
  defp names(map) when is_map(map), do: Enum.filter(Map.keys(map), &is_binary/1)
  defp names(list) when is_list(list), do: Enum.filter(list, &is_binary/1)
  defp names(_other), do: []

  defp declared_paint(paint, path, ctx) do
    type = Map.get(paint, :type)

    type_faults =
      cond do
        is_struct(type, Var) -> []
        type == nil and not ctx.partial? -> [{path ++ [:type], :required}]
        type == nil or type in [:linear, :radial, :hatch] -> []
        true -> [{path ++ [:type], {:enum, [:linear, :radial, :hatch]}}]
      end

    stops =
      case {type, Map.get(paint, :stops)} do
        {gradient, nil} when gradient in [:linear, :radial] ->
          [{path ++ [:stops], :required}]

        {gradient, stops}
        when gradient in [:linear, :radial] and is_list(stops) and length(stops) < 2 ->
          [{path ++ [:stops], {:type, :stops}}]

        _other ->
          []
      end

    type_faults ++ stops
  end

  # A ring range, `%{ring: inner}` (spec/03 §7.5), is no color map.
  defp range_faults(_kind, %{ring: _inner} = range, _path) when map_size(range) == 1, do: []

  defp range_faults(kind, range, path) when is_map(range) and not is_struct(range) do
    if kind in @ordinal_colors, do: [], else: [{path, {:color_map, kind}}]
  end

  defp range_faults(kind, {:ramp, _name}, path) when kind in @no_ramp,
    do: [{path, {:ramp, :kind}}]

  defp range_faults(_kind, _range, _path), do: []

  defp polarity(%{polarity: polarity}, range, path) when polarity != nil do
    if match?({:ramp, _}, range), do: [], else: [{path ++ [:polarity], {:polarity, :range}}]
  end

  defp polarity(_scale, _range, _path), do: []

  defp zone(zone, path) when is_binary(zone) do
    case Macaw.Draw.Scale.Time.check_zone(zone) do
      :ok -> []
      {:error, reason} -> [{path, {:zone, zone, reason}}]
    end
  end

  defp zone(_zone, _path), do: []

  @doc false
  # The scale kinds a color range belongs to (§4.3).
  @spec color_kinds() :: [atom()]
  def color_kinds, do: @ordinal_colors ++ @color_kinds
end
