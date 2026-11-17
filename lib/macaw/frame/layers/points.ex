defmodule Macaw.Frame.Layers.Points do
  @moduledoc false
  # What the point kinds share (spec/04 §4.7, §4.8, §1.12): the covered points a dense
  # opaque layer leaves out, and a point's provisional state per row.

  alias Macaw.Frame.Coordinates.Model
  alias Macaw.Frame.Layer.{Device, Draw}

  # The points kept: every point, unless an opaque cartesian layer with no label, motion or
  # transition places more than its limit, when a covered point gives way to the last.
  @spec kept([tuple()], map(), map(), Model.t(), (tuple() -> term())) :: [tuple()]
  def kept(points, ctx, layer, model, key) do
    at = Device.at(layer, model)

    leaves_out? =
      at != nil and Map.get(layer, "label") == nil and not Draw.moves?(ctx) and
        map_size(ctx.bound) == 0

    opaque? = leaves_out? and Device.opaque?(ctx.static)

    kept =
      points
      |> Enum.map(fn p -> {elem(p, 0), elem(p, 1), elem(p, 2), key.(p)} end)
      |> Device.covered(at, opaque?)
      |> MapSet.new(&elem(&1, 0))

    Enum.filter(points, &MapSet.member?(kept, elem(&1, 0)))
  end

  # A child in its row's state: provisional rows draw in the provisional look (§1.12).
  @spec stated(map(), map(), [boolean()] | nil) :: map()
  def stated(child, _ctx, nil), do: child

  def stated(%{row: row} = child, ctx, mask) do
    if Enum.at(mask, row) do
      look = Draw.provisional(ctx)

      %{child | element: %{child.element | style: Map.merge(child.element.style, look)}}
      |> Map.put(:provisional, true)
    else
      child
    end
  end

  # The per-row state mask, `nil` without a claim the layer reads.
  @spec mask(map(), Macaw.Data.Table.t(), Model.t()) :: [boolean()] | nil
  def mask(layer, table, model) do
    case Device.claim(layer, table, model) do
      %{mask: mask} -> mask
      nil -> nil
    end
  end
end
