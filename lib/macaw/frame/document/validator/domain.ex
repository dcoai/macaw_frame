defmodule Macaw.Frame.Document.Validator.Domain do
  @moduledoc false
  # What a layer's readings owe the domains they feed, judged from the design alone
  # (spec/02 §4.3, §10.2): a constant is data to inference, so a text layer at a literal
  # position on an inferred domain is `{:feeds_domain, scale, n}`; and a declared ordinal
  # color domain that a constant, or a column of a type its members are not, can be seen
  # not to hold is `{:outside_domain, scale, what}`. A layer's `series` and `value`
  # channels read the frame's `color` scale, its `x` and `y` channels their own, each
  # renamed by the layer's `scales`.

  alias Macaw.Layers.Var

  @positions ~w(x y)
  @colored ~w(series value)

  @doc false
  @spec faults(map(), map()) :: [Macaw.Layers.Fault.t()]
  def faults(%{layers: layers} = design, ctx) when is_list(layers) and ctx.refs? do
    frames = Map.get(design, :frames, %{})

    for {%{} = layer, i} <- Enum.with_index(layers),
        not is_struct(layer),
        %{} = channels <- [Map.get(layer, :channels)],
        not is_struct(channels),
        {channel, value} <- channels,
        fault <-
          channel(
            layer,
            channel,
            value,
            frame_of(layer, frames),
            [:layers, i, :channels, channel],
            ctx
          ),
        do: fault
  end

  def faults(_design, _ctx), do: []

  defp channel(%{kind: "text"} = layer, channel, n, frame, path, _ctx)
       when channel in @positions and is_number(n) do
    scale = renamed(layer, channel)

    case scale_node(frame, scale) do
      %{} = node ->
        if inferred?(Map.get(node, :domain, :auto)),
          do: [{path, {:feeds_domain, scale, n}}],
          else: []

      _none ->
        []
    end
  end

  defp channel(layer, channel, value, frame, path, ctx) when channel in @colored do
    scale = renamed(layer, "color")

    case scale_node(frame, scale) do
      %{kind: :ordinal, domain: domain} when is_list(domain) ->
        outside(domain, value, layer, scale, path, ctx)

      _other ->
        []
    end
  end

  defp channel(_layer, _channel, _value, _frame, _path, _ctx), do: []

  defp outside(domain, n, _layer, scale, path, _ctx) when is_number(n) do
    if n in domain, do: [], else: [{path, {:outside_domain, scale, n}}]
  end

  defp outside(domain, field, layer, scale, path, ctx) when is_binary(field) do
    with slot when is_binary(slot) <- slot_of(Map.get(layer, :data)),
         %{types: %{} = types} <- Map.get(ctx.slots, slot),
         type when type in [:number, :time] <- Map.get(types, field),
         true <- domain != [] and Enum.all?(domain, &is_binary/1) do
      [{path, {:outside_domain, scale, {:column, field, type}}}]
    else
      _holds -> []
    end
  end

  defp outside(_domain, _value, _layer, _scale, _path, _ctx), do: []

  defp slot_of(slot) when is_binary(slot), do: slot
  defp slot_of(%{slot: slot, steps: []}) when is_binary(slot), do: slot

  defp slot_of(%{slot: slot} = data) when is_binary(slot) and not is_map_key(data, :steps),
    do: slot

  defp slot_of(_data), do: nil

  defp renamed(layer, family) do
    case Map.get(layer, :scales) do
      %{} = scales when not is_struct(scales) -> Map.get(scales, family, family)
      _other -> family
    end
  end

  defp frame_of(layer, frames) do
    case {Map.get(layer, :frame), frames} do
      {name, %{} = frames} when is_binary(name) -> Map.get(frames, name)
      {_none, %{} = frames} when map_size(frames) == 1 -> frames |> Map.values() |> hd()
      _other -> nil
    end
  end

  defp scale_node(%{scales: %{} = scales}, scale) when is_binary(scale),
    do: Map.get(scales, scale)

  defp scale_node(_frame, _scale), do: nil

  defp inferred?(:auto), do: true
  defp inferred?(%Var{}), do: false
  defp inferred?(domain) when is_list(domain), do: :auto in domain
  defp inferred?(_domain), do: false
end
