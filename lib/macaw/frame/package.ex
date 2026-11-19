defmodule Macaw.Frame.Package do
  @moduledoc """
  `macaw_frame`'s own package (spec/03 §1.3, spec/04 §2): the members every Frame module's
  registry holds whatever packages it lists. Its coordinate models are the five of
  spec/03, its layer kinds spec/04's (the first cut's sixteen and the second cut's
  chart, diagram and map kinds, §5.1–§5.3), its spatial steps `Macaw.Frame.Transforms.all/0`
  (spec/04 §7), and its catalog fragments `catalogs/0` (spec/13): the charts, maps and
  diagrams namespaces, members of this one package until one moves to a package of its
  own under the same module names and ids (spec/13 §2).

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
      Macaw.Frame.Layers.Tiles,
      Macaw.Frame.Layers.Box,
      Macaw.Frame.Layers.Violin,
      Macaw.Frame.Layers.Candle,
      Macaw.Frame.Layers.Interval,
      Macaw.Frame.Layers.Segment,
      Macaw.Frame.Layers.Polyline,
      Macaw.Frame.Layers.Flow,
      Macaw.Frame.Layers.Node,
      Macaw.Frame.Layers.Edge,
      Macaw.Frame.Layers.Lane,
      Macaw.Frame.Layers.Grid
    ] ++ Macaw.Frame.Transforms.all() ++ catalogs()
  end

  @doc "The package's catalog fragments (spec/13 §4–§6, §7.3's diagrams), in the spec's order."
  @spec catalogs() :: [module()]
  def catalogs do
    [
      Macaw.Frame.Charts.Line,
      Macaw.Frame.Charts.Area,
      Macaw.Frame.Charts.StackedArea,
      Macaw.Frame.Charts.PercentileBand,
      Macaw.Frame.Charts.StatusTimeline,
      Macaw.Frame.Charts.Sparkline,
      Macaw.Frame.Charts.Bar,
      Macaw.Frame.Charts.HorizontalBar,
      Macaw.Frame.Charts.StackedBar,
      Macaw.Frame.Charts.GroupedBar,
      Macaw.Frame.Charts.Pie,
      Macaw.Frame.Charts.Rose,
      Macaw.Frame.Charts.Scatter,
      Macaw.Frame.Charts.Bubble,
      Macaw.Frame.Charts.Heatmap,
      Macaw.Frame.Charts.Gauge,
      Macaw.Frame.Charts.Radar,
      Macaw.Frame.Charts.Tree,
      Macaw.Frame.Charts.Treemap,
      Macaw.Frame.Charts.Partition,
      Macaw.Frame.Charts.Pack,
      Macaw.Frame.Charts.Sankey,
      Macaw.Frame.Charts.Chord,
      Macaw.Frame.Charts.ForceGraph,
      Macaw.Frame.Maps.Map,
      Macaw.Frame.Maps.Tiles,
      Macaw.Frame.Maps.Points,
      Macaw.Frame.Maps.Hexbin,
      Macaw.Frame.Maps.Density,
      Macaw.Frame.Maps.Contour,
      Macaw.Frame.Maps.Voronoi,
      Macaw.Frame.Charts.Boxplot,
      Macaw.Frame.Charts.Violin,
      Macaw.Frame.Charts.Density,
      Macaw.Frame.Charts.Candlestick,
      Macaw.Frame.Charts.ErrorBars,
      Macaw.Frame.Charts.Waterfall,
      Macaw.Frame.Charts.Funnel,
      Macaw.Frame.Charts.Bullet,
      Macaw.Frame.Charts.CalendarHeatmap,
      Macaw.Frame.Charts.Slope,
      Macaw.Frame.Charts.Dumbbell,
      Macaw.Frame.Charts.Parallel,
      Macaw.Frame.Charts.Ridgeline,
      Macaw.Frame.Maps.Choropleth,
      Macaw.Frame.Maps.Route,
      Macaw.Frame.Maps.Flows,
      Macaw.Frame.Maps.Clusters,
      Macaw.Frame.Diagrams.Flowchart,
      Macaw.Frame.Diagrams.Sequence,
      Macaw.Frame.Diagrams.State,
      Macaw.Frame.Diagrams.Class,
      Macaw.Frame.Diagrams.Er,
      Macaw.Frame.Diagrams.Gantt,
      Macaw.Frame.Diagrams.Timeline,
      Macaw.Frame.Diagrams.PageFlow
    ]
  end
end
