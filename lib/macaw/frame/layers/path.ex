defmodule Macaw.Frame.Layers.Path do
  @moduledoc """
  The `path` kind (spec/04 §4.13), copied from visualize's `Visualize.Chart.Mark.Generic`
  path: a layout's link, a chord's ribbon, a contour ring, a hexagon, a Voronoi cell, a
  projected region.

  | Channel | Role, family | Types | |
  |---|---|---|---|
  | `path` | geometry, `:pixels` | term (a `Macaw.Draw.IR.Path`) | req |
  | `series` | series | category, text, number | |

  Parts: `fill`, `stroke`. Paint: `fill`. Not bent. One path element per row, the row's
  path in plot pixels as it is. A `nil` path draws nothing (a clipped region, visualize
  D-130), and so does any term that is no path: never a raise. A path is a filled kind, so
  an open link sets `fill: none` in its style. Anchor: the path's first point. Budget: `w`.
  Names nothing: its frame's layout or its step names the chart.
  """

  use Macaw.Frame.Layer

  alias Macaw.Draw.IR.{Element, Path}
  alias Macaw.Frame.Layer.{Channel, Draw, Read, Summary}

  @impl true
  def name, do: :path

  @impl true
  def channels,
    do: [
      Channel.new("path", required: true, role: :geometry),
      Channel.new("series", role: :series)
    ]

  @impl true
  def options, do: []

  @impl true
  def models, do: :any

  @impl true
  def paint, do: :fill

  @impl true
  def closed?, do: true

  @impl true
  def bend?, do: false

  @impl true
  def summary(layer, table, model) do
    summary = Summary.of(layer, table, model, nil, nil, [])
    read = Read.pixels(layer, table, model)
    drawn = for {i, %Path{}} <- Read.zip(read, ["path"], []), do: i
    %{summary | count: length(drawn), reach: drawn}
  end

  @impl true
  def draw(%{} = layer, %Macaw.Data.Table{} = table, model) do
    ctx = Draw.context(layer, table, model)
    read = Read.pixels(layer, table, model)

    children =
      for {i, %Path{} = path, s} <- Read.zip(read, ["path", "series"], []),
          do: %{element: Element.path(path), row: i, series: s, anchor: first(path)}

    Draw.group(ctx, children)
  end

  def draw(_layer, _table, _model), do: {:error, [{[], {:type, :layer}}]}

  defp first(%Path{commands: [{:M, x, y} | _]}), do: {x, y}
  defp first(_path), do: nil
end
