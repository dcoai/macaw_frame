defmodule Macaw.Frame.Placements do
  @moduledoc """
  Each item placed once, shared by the drawing and the keyboard (spec/11 §5.5), copied
  from visualize's `Visualize.Chart.Placements` (#811, #1064, D-202).

  A realization that draws the Frame places every layer of a cartesian model once
  (`Macaw.Frame.Layer.Read.pixels/3`, the layer's pixel columns by channel) as the layer
  is drawn, and the drawing holds that placement: the kind draws from it, the summary's
  contribution reads it, and the keyboard's points read their positions from it by index.
  `new/1` answers it, `%{layer index => %{layer, table, read}}`: the checked layer, the
  rows it was placed over, and their pixels, never transposed to a row each.

  **A reader uses an entry only for the same layer over the same rows** (`fetch/2`, a
  term compared with itself is one comparison, not a walk), and places anything else
  itself: a facet's panels, a polar or geographic model, a layer of another realization.
  So a placement is a saving and never a different answer.
  """

  alias Macaw.Frame.Layer.Read
  alias Macaw.Frame.Value

  @type entry :: %{layer: map(), table: Macaw.Data.Table.t(), read: Read.t()}
  @type t :: %{optional(non_neg_integer()) => entry()}

  @doc """
  Each data layer's items of a realized Frame placed once (§5.5): the placements its
  drawing made, by layer index. A value with no drawing places nothing: `%{}`.
  """
  @spec new(term()) :: t()
  def new(%Value{drawing: %{layers: layers}}) when is_list(layers) do
    for %{index: index, layer: layer, table: table} <- layers,
        {^table, %Read{} = read} <- [placed(layer)],
        into: %{},
        do: {index, %{layer: layer, table: table, read: read}}
  end

  def new(_value), do: %{}

  @doc """
  The pixels of `entry`'s layer when `placements` placed that same layer over those same
  rows (a drawn layer's `%{index, layer, table}`), else `nil`.
  """
  @spec fetch(t() | nil, map()) :: Read.t() | nil
  def fetch(placements, %{index: index, layer: layer, table: table}) when is_map(placements) do
    case Map.get(placements, index) do
      %{layer: ^layer, table: ^table, read: read} -> read
      _other -> nil
    end
  end

  def fetch(_placements, _entry), do: nil

  @doc false
  # A checked layer with its placement over `table` (`Read.pixels/3` reads it back): what
  # the realization places once and draws from.
  @spec place(map(), Macaw.Data.Table.t(), Macaw.Frame.Coordinates.Model.t()) :: map()
  def place(%{} = layer, table, model) do
    read = Read.place_layer(layer, table, model)
    Map.update(layer, "context", %{placed: {table, read}}, &Map.put(&1, :placed, {table, read}))
  end

  defp placed(%{"context" => %{placed: placed}}), do: placed
  defp placed(_layer), do: nil
end
