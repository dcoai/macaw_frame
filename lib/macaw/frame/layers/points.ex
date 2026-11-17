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
  @spec stated(map(), {tuple(), map()} | nil) :: map()
  def stated(child, nil), do: child

  def stated(%{row: row} = child, {mask, look}) do
    if elem(mask, row) do
      %{child | element: %{child.element | style: Map.merge(child.element.style, look)}}
      |> Map.put(:provisional, true)
    else
      child
    end
  end

  # The rows' states, `nil` without a claim the layer reads: the mask as a tuple indexed by
  # row, read in constant time, and the provisional look resolved once, so a claim costs
  # the layer its mask and its provisional rows' styles, not its rows squared nor a style
  # resolution a row (spec/12 §5.7).
  @spec states(map(), Macaw.Data.Table.t(), Model.t(), map()) :: {tuple(), map()} | nil
  def states(layer, table, model, ctx) do
    case Device.claim(layer, table, model) do
      %{mask: mask} -> {List.to_tuple(mask), Draw.provisional(ctx)}
      nil -> nil
    end
  end
end
