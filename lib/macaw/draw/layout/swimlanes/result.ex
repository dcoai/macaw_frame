defmodule Macaw.Draw.Layout.Swimlanes.Result do
  @moduledoc """
  A swimlane drawing (spec/08 §13.3): `Macaw.Draw.Layout.Layered.Result`'s fields, `nodes`,
  `edges`, `width`, `height`, `crossings` and `bounded`, with `lanes`, one per lane in
  order, `%{id, x0, y0, x1, y1, label_x, label_y}`: the lane's band and its label's center
  in the header.
  """

  defstruct nodes: [], edges: [], lanes: [], width: 0, height: 0, crossings: 0, bounded: false

  @type t :: %__MODULE__{
          nodes: [map()],
          edges: [map()],
          lanes: [map()],
          width: number(),
          height: number(),
          crossings: number(),
          bounded: boolean()
        }
end
