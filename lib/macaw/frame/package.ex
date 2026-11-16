defmodule Macaw.Frame.Package do
  @moduledoc """
  `macaw_frame`'s own package (spec/03 §1.3, spec/04 §2): the members every Frame module's
  registry holds whatever packages it lists. Its coordinate models are the five of
  spec/03; the layer kinds, spatial transforms and catalog fragments join it with their
  proposals.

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
      Macaw.Frame.Coordinates.Facet
    ]
  end
end
