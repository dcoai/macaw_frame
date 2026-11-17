defmodule Macaw.Frame.Layers.Bands do
  @moduledoc false
  # What the second cut's banded kinds share (spec/04 §5.1): the width a `box` or a
  # `violin` spans, its channel's band scale's bandwidth, and the width a `candle` takes on
  # a continuous axis, a share of the narrowest step between its placed positions.

  alias Macaw.Draw.Scale
  alias Macaw.Frame.Coordinates.Model

  # Without a band to span, a box or a violin is this many pixels wide.
  @unbanded 8

  @doc false
  # The bandwidth of the band scale `channel` reads, else `@unbanded` pixels.
  @spec width(map(), Model.t(), String.t(), module()) :: number()
  def width(layer, %Model{scales: scales} = model, channel, kind) do
    with name when is_binary(name) <- Map.get(kind.scales(layer, model), channel),
         %{} = scale <- Map.get(scales, name),
         w when is_number(w) and w > 0 <- Scale.bandwidth(scale) do
      w
    else
      _none -> @unbanded
    end
  end

  def width(_layer, _model, _channel, _kind), do: @unbanded

  @doc false
  # `share` of the narrowest step between distinct placed positions `xs`, at least one
  # pixel; `fallback` with fewer than two.
  @spec step([number() | nil], number(), number()) :: number()
  def step(xs, share, fallback) do
    placed = xs |> Enum.filter(&is_number/1) |> Enum.sort() |> Enum.dedup()

    case Enum.zip_with(placed, Enum.drop(placed, 1), &(&2 - &1)) do
      [] -> fallback
      steps -> max(Enum.min(steps) * share, 1)
    end
  end
end
