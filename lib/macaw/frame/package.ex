defmodule Macaw.Frame.Package do
  @moduledoc """
  `macaw_frame`'s own package (spec/03 §1.3, spec/04 §2): the members every Frame module's
  registry holds whatever packages it lists. Its coordinate models are the five of
  spec/03, its layer kinds spec/04's, and its spatial steps `Macaw.Frame.Transforms.all/0`
  (spec/04 §7); the catalog fragments join it with their proposal.

      iex> Macaw.Frame.Coordinates.Cartesian in Macaw.Frame.Package.__members__()
      true
  """

  @doc "The package's members."
  @spec __members__() :: [module()]
  def __members__ do
    [
      Macaw.Frame.Coordinates.Cartesian,
      Macaw.Frame.Coordinates.Polar,
      Macaw.Frame.Coordinates.Geographic,
      Macaw.Frame.Coordinates.Layout,
      Macaw.Frame.Coordinates.Facet,
      Macaw.Frame.Layers.Line,
      Macaw.Frame.Layers.Area,
      Macaw.Frame.Layers.Band,
      Macaw.Frame.Layers.XBand,
      Macaw.Frame.Layers.Rule,
      Macaw.Frame.Layers.PercentileBand,
      Macaw.Frame.Layers.Symbol,
      Macaw.Frame.Layers.Circle,
      Macaw.Frame.Layers.Needle,
      Macaw.Frame.Layers.Arc,
      Macaw.Frame.Layers.Rose,
      Macaw.Frame.Layers.Rect,
      Macaw.Frame.Layers.Path,
      Macaw.Frame.Layers.Text,
      Macaw.Frame.Layers.Choose,
      Macaw.Frame.Layers.Tiles
    ] ++ Macaw.Frame.Transforms.all()
  end
end
