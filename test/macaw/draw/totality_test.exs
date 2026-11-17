defmodule Macaw.Draw.TotalityTest do
  # Errors are values (spec/06 §1.2): every public function of every Macaw.Draw module,
  # given a term of the wrong type in each argument position, answers {:error, faults}
  # with a type fault at that position and never raises; every refusable setter answers
  # {:ok, _} or {:error, faults} over generated arguments of the right types, its ! twin
  # raising exactly those faults; apply/2 never raises.
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Macaw.Draw.{Axis, Format, Quantity, Render, Scale, Ticks}
  alias Macaw.Draw.IR.{Element, Path, Transform}

  alias Macaw.Draw.Scale.{
    Band,
    Color,
    Linear,
    Log,
    Ordinal,
    Power,
    Quantile,
    Quantize,
    Radial,
    Symlog,
    Threshold,
    Time
  }

  alias Macaw.Frame.Test.{Generators, SceneTable, ShapeTable, Total}

  # Each public function with a valid argument list and, per position, the type it takes:
  # `{type, path}` where a term of another type is a fault at `path`, or `:any` for a
  # position that takes every term (apply/2's value, which answers nil when it can't place
  # it). A setter's value is its one argument, at `[]` (spec/06 §1.2).
  @setter []
  defp table do
    lin = Scale.new!(:linear, domain: [0, 10], range: [0, 100])
    axis = Axis.bottom!(lin)
    t = Time.domain!(Time.new(), [~D[2024-01-01], ~D[2024-02-01]])

    continuous = [
      {Linear, Linear.new()},
      {Log, Log.new()},
      {Power, Power.new()},
      {Symlog, Symlog.new()},
      {Time, t},
      {Radial, Radial.new()},
      {Ordinal, Ordinal.new()},
      {Band, Band.new()},
      {Quantile, Quantile.new()},
      {Quantize, Quantize.new()},
      {Threshold, Threshold.new()},
      {Color, Color.sequential!(:blues)}
    ]

    protocol =
      for {module, scale} <- continuous,
          {fun, args} <- [
            domain: [{scale, :scale}, {domain_of(module), {:list, @setter}}],
            range: [{scale, :scale}, {range_of(module), {range_type(module), @setter}}],
            apply: [{scale, :scale}, {1, :any}],
            invert: [{scale, :scale}, {1, :any}],
            ticks: [{scale, :scale}, {10, {:number, [1]}}],
            nice: [{scale, :scale}],
            padding: [{scale, :scale}, {0.1, {:number, @setter}}],
            bandwidth: [{scale, :scale}],
            clamp: [{scale, :scale}, {true, {:boolean, @setter}}]
          ],
          do: {module, fun, args}

    protocol ++
      [
        {Log, :new, [{10, {:number, []}}]},
        {Power, :exponent, [{Power.new(), :scale}, {2, {:number, @setter}}]},
        {Symlog, :constant, [{Symlog.new(), :scale}, {2, {:number, @setter}}]},
        {Time, :zone, [{t, :scale}, {"Etc/UTC", {:string, @setter}}]},
        {Time, :apply_instants, [{t, :scale}, {[1, nil], {:list, [1]}}]},
        {Time, :interval, [{86_400, {:number, []}}, {10, {:number, [1]}}]},
        {Time, :local, [{t, :scale}, {~D[2024-01-02], :any}]},
        {Time, :check_zone, [{"Etc/UTC", :any}]},
        {Ordinal, :unknown, [{Ordinal.new(), :scale}, {:none, :any}]},
        {Band, :padding_inner, [{Band.new(), :scale}, {0.1, {:number, @setter}}]},
        {Band, :padding_outer, [{Band.new(), :scale}, {0.1, {:number, @setter}}]},
        {Band, :align, [{Band.new(), :scale}, {0.1, {:number, @setter}}]},
        {Band, :round, [{Band.new(), :scale}, {true, {:boolean, @setter}}]},
        {Band, :step, [{Band.new(), :scale}]},
        {Quantile, :invert_extent, [{Quantile.new(), :scale}, {:a, :any}]},
        {Quantile, :quantiles, [{Quantile.new(), :scale}]},
        {Quantize, :invert_extent, [{Quantize.new(), :scale}, {:a, :any}]},
        {Quantize, :thresholds, [{Quantize.new(), :scale}]},
        {Quantize, :bucket_count, [{Quantize.new(), :scale}]},
        {Threshold, :invert_extent, [{Threshold.new(), :scale}, {:a, :any}]},
        {Threshold, :thresholds, [{Threshold.new(), :scale}]},
        {Threshold, :copy_with_domain,
         [{Threshold.new(), :scale}, {[1, 2], {:list, [1]}}, {2, {:number, [2]}}]},
        {Color, :sequential, [{:blues, {:interpolator, []}}]},
        {Color, :diverging, [{:rdbu, {:interpolator, []}}]},
        {Color, :scheme, [{:blues, :any}]},
        {Ticks, :tick_count, [{600, {:number, []}}, {:bottom, {:orientation, [1]}}]},
        {Axis, :top, [{lin, :scale}]},
        {Axis, :right, [{lin, :scale}]},
        {Axis, :bottom, [{lin, :scale}]},
        {Axis, :left, [{lin, :scale}]},
        {Axis, :new, [{lin, :scale}, {:left, {:orientation, [1]}}]},
        {Axis, :ticks, [{axis, :axis}, {5, {:number, []}}]},
        {Axis, :tick_values, [{axis, :axis}, {[1], {:values, []}}]},
        {Axis, :tick_format, [{axis, :axis}, {nil, {:format, []}}]},
        {Axis, :tick_size_inner, [{axis, :axis}, {5, {:number, []}}]},
        {Axis, :tick_size_outer, [{axis, :axis}, {5, {:number, []}}]},
        {Axis, :tick_size, [{axis, :axis}, {5, {:number, []}}]},
        {Axis, :tick_padding, [{axis, :axis}, {5, {:number, []}}]},
        {Axis, :offset, [{axis, :axis}, {5, {:number, []}}]},
        {Axis, :theme, [{axis, :axis}, {nil, {:theme, []}}]},
        {Axis, :generate, [{axis, :axis}]},
        {Axis, :generate, [{axis, :axis}, {[], {:list, [1]}}]},
        {Axis, :render, [{axis, :axis}]},
        {Axis, :render, [{axis, :axis}, {[], {:list, [1]}}]},
        {Axis, :tick_position, [{axis, :axis}, {1, :any}]},
        {Axis, :default_label, [{1.5, :any}]},
        {Format, :for_scale, [{lin, :scale}]},
        {Format, :for_scale, [{lin, :scale}, {[], {:list, [1]}}]},
        {Format, :notation, [{[0, 1], {:list, []}}]},
        {Format, :time_pattern, [{[1, 2], {:list, []}}]},
        {Format, :time_pattern, [{[1, 2], {:list, []}}, {[], {:list, [1]}}]},
        {Format, :write, [{Format.for_scale!(lin), :any}, {1, :any}]},
        {Element, :new, [{:group, {:atom, []}}, {[], {:list, [1]}}]},
        {Element, :path, [{Path.new(), {:path, []}}, {%{}, {:map, [1]}}]},
        {Element, :group, [{[], {:list, []}}, {[], {:list, [1]}}]},
        {Element, :line,
         [
           {0, {:number, []}},
           {0, {:number, [1]}},
           {1, {:number, [2]}},
           {1, {:number, [3]}},
           {%{}, {:map, [4]}}
         ]},
        {Element, :text, [{"a", {:string, []}}, {[], {:list, [1]}}]},
        {Element, :append, [{Element.group(), {:element, []}}, {[], {:list, [1]}}]},
        {Path, :move_to, [{Path.new(), {:path, []}}, {0, {:number, [1]}}, {0, {:number, [2]}}]},
        {Path, :line_to, [{Path.new(), {:path, []}}, {0, {:number, [1]}}, {0, {:number, [2]}}]},
        {Path, :horizontal_to, [{Path.new(), {:path, []}}, {0, {:number, [1]}}]},
        {Path, :vertical_to, [{Path.new(), {:path, []}}, {0, {:number, [1]}}]},
        {Path, :close, [{Path.new(), {:path, []}}]},
        {Path, :arc_to,
         [
           {Path.new(), {:path, []}},
           {1, {:number, [1]}},
           {1, {:number, [2]}},
           {0, {:number, [3]}},
           {1, {:flag, [4]}},
           {1, {:flag, [5]}},
           {0, {:number, [6]}},
           {0, {:number, [7]}}
         ]},
        {Path, :to_string, [{Path.new(), {:path, []}}]},
        {Path, :format_number, [{1, :any}]},
        {Transform, :translate, [{0, {:number, []}}, {0, {:number, [1]}}]},
        {Transform, :to_string, [{Transform.translate(1, 2), {:path, []}}]},
        {Quantity, :display_unit, [{[0, 1], {:list, []}}, {%{unit: "s"}, {:map, [:measure]}}]},
        {Quantity, :display_unit,
         [{[0, 1], {:list, []}}, {%{unit: "s"}, {:map, [:measure]}}, {[], {:list, [2]}}]},
        {Quantity, :ticks, [{lin, :scale}, {%{unit: "s"}, {:map, [:measure]}}]},
        {Quantity, :ticks,
         [{lin, :scale}, {%{unit: "s"}, {:map, [:measure]}}, {[], {:list, [2]}}]},
        {Quantity, :formatter, [{lin, :scale}, {%{unit: "s"}, {:map, [:measure]}}]},
        {Quantity, :formatter,
         [{lin, :scale}, {%{unit: "s"}, {:map, [:measure]}}, {[], {:list, [2]}}]},
        {Quantity, :suffix, [{"s", {:string, []}}]},
        {Render, :mode, [{:svg, :any}]},
        {Render, :to_string, [{Element.group(), {:scene, []}}, {[], :any}]},
        {Ticks, :ticks, [{0, {:number, []}}, {1, {:number, [1]}}, {10, {:number, [2]}}]},
        {Ticks, :step, [{0, {:number, []}}, {1, {:number, [1]}}, {10, {:number, [2]}}]},
        {Ticks, :nice, [{0, {:number, []}}, {1, {:number, [1]}}, {10, {:number, [2]}}]},
        {Macaw.Draw.Scale.Behaviour, :normalize,
         [{1, {:number, []}}, {0, {:number, [1]}}, {2, {:number, [2]}}]}
      ] ++ facade() ++ geo() ++ ShapeTable.table() ++ SceneTable.table()
  end

  defp geo do
    alias Macaw.Draw.Geo.{Graticule, Projection}
    {:ok, p} = Projection.new()
    {:ok, g} = Macaw.Draw.Geo.Path.new(projection: p)
    {:ok, grat} = Graticule.new()

    [
      {Projection, :new, [{:mercator, :any}]},
      {Projection, :new, [{:mercator, :any}, {[], {:options, []}}]},
      {Projection, :family, [{:mercator, :any}]},
      {Projection, :scale, [{p, :projection}, {2, {:number, []}}]},
      {Projection, :translate, [{p, :projection}, {1, {:number, [1]}}, {2, {:number, [2]}}]},
      {Projection, :center, [{p, :projection}, {1, {:number, [1]}}, {2, {:number, [2]}}]},
      {Projection, :rotate, [{p, :projection}, {1, {:number, [1]}}, {2, {:number, [2]}}]},
      {Projection, :rotate,
       [{p, :projection}, {1, {:number, [1]}}, {2, {:number, [2]}}, {3, {:number, [3]}}]},
      {Projection, :clip_angle, [{p, :projection}, {45, {:clip, []}}]},
      {Projection, :precision, [{p, :projection}, {1, {:number, []}}]},
      {Projection, :parallels, [{p, :projection}, {1, {:number, [1]}}, {2, {:number, [2]}}]},
      {Projection, :project, [{p, :projection}, {1, {:number, [1]}}, {2, {:number, [2]}}]},
      {Projection, :invert, [{p, :projection}, {1, {:number, [1]}}, {2, {:number, [2]}}]},
      {Projection, :bounds, [{p, :projection}]},
      {Projection, :sphere, [{p, :projection}]},
      {Projection, :fit_extent,
       [{p, :projection}, {[[0, 0], [1, 1]], {:extent, [1]}}, {[[0, 0], [1, 1]], {:extent, [2]}}]},
      {Projection, :fit,
       [{p, :projection}, {[[0, 0], [1, 1]], {:extent, [1]}}, {[], {:list, [2]}}]},
      {Projection, :fit,
       [
         {p, :projection},
         {[[0, 0], [1, 1]], {:extent, [1]}},
         {[], {:list, [2]}},
         {[], {:options, [3]}}
       ]}
    ] ++ geo_paths(g, p, grat)
  end

  defp geo_paths(g, p, grat) do
    alias Macaw.Draw.Geo.{Circle, Graticule, Path}

    [
      {Path, :new, [{[], {:options, []}}]},
      {Path, :path, [{g, {:geo_path, []}}, {%{}, :any}]},
      {Path, :path_and_centroid, [{g, {:geo_path, []}}, {%{}, :any}]},
      {Path, :area, [{g, {:geo_path, []}}, {%{}, :any}]},
      {Path, :bounds, [{g, {:geo_path, []}}, {%{}, :any}]},
      {Path, :centroid, [{g, {:geo_path, []}}, {%{}, :any}]},
      {Path, :positions, [{%{}, :any}]},
      {Path, :check, [{%{}, :any}]},
      {Path, :project_points,
       [{p, {:projection_or_nil, []}}, {[], {:list, [1]}}, {[], {:list, [2]}}]},
      {Path, :project_geometries, [{p, {:projection_or_nil, []}}, {[], {:list, [1]}}]},
      {Circle, :polygon, [{[], {:options, []}}]},
      {Graticule, :new, [{[], {:options, []}}]},
      {Graticule, :lines, [{grat, {:graticule, []}}]},
      {Graticule, :multi_line, [{grat, {:graticule, []}}]},
      {Graticule, :outline, [{grat, {:graticule, []}}]}
    ] ++ geo_views(p) ++ geometry()
  end

  defp geometry do
    alias Macaw.Draw.Contour
    alias Macaw.Draw.Contour.Density
    alias Macaw.Draw.Geo.{Delaunay, Voronoi}

    pts = [{0, 0}, {10, 0}, {0, 10}]
    d = Delaunay.new(pts)
    {:ok, v} = Voronoi.new(pts, {-5, -5, 15, 15})
    {:ok, c} = Contour.new(size: {2, 2}, thresholds: [1])
    {:ok, k} = Density.new()

    [
      {Delaunay, :new, [{pts, {:list, []}}]},
      {Delaunay, :triangles, [{d, {:delaunay, []}}]},
      {Delaunay, :points, [{d, {:delaunay, []}}]},
      {Delaunay, :hull, [{d, {:delaunay, []}}]},
      {Delaunay, :triangles_path, [{d, {:delaunay, []}}]},
      {Delaunay, :hull_path, [{d, {:delaunay, []}}]},
      {Delaunay, :find, [{d, {:delaunay, []}}, {{1, 1}, {:size, [1]}}]},
      {Delaunay, :neighbors, [{d, {:delaunay, []}}, {0, {:int, [1]}}]},
      {Delaunay, :columns, [{d, {:delaunay, []}}, {:hull, :any}, {[1, 2, 3], {:list, [2]}}]},
      {Voronoi, :new, [{pts, {:list, []}}, {{0, 0, 1, 1}, {:bounds, [:bounds]}}]},
      {Voronoi, :cell, [{v, {:voronoi, []}}, {0, {:index, [1]}}]},
      {Voronoi, :cell_unclipped, [{v, {:voronoi, []}}, {0, {:index, [1]}}]},
      {Voronoi, :cell_path, [{v, {:voronoi, []}}, {0, {:index, [1]}}]},
      {Voronoi, :cells, [{v, {:voronoi, []}}]},
      {Voronoi, :edges, [{v, {:voronoi, []}}]},
      {Voronoi, :cells_path, [{v, {:voronoi, []}}]},
      {Voronoi, :edges_path, [{v, {:voronoi, []}}]},
      {Voronoi, :find, [{v, {:voronoi, []}}, {{1, 1}, {:size, [1]}}]},
      {Voronoi, :columns, [{v, {:voronoi, []}}, {:cells, :any}, {[1, 2, 3], {:list, [2]}}]},
      {Contour, :new, [{[], {:options, []}}]},
      {Contour, :compute, [{c, {:contour, []}}, {[1, 2, 3, 4], {:list, [1]}}]},
      {Contour, :cost, [{c, {:contour, []}}, {[1, 2, 3, 4], {:list, [1]}}]},
      {Contour, :paths, [{[], {:list, []}}]},
      {Contour, :columns, [{[], {:list, []}}, {{1, 1}, {:size, [1]}}, {{2, 2}, {:size, [2]}}]},
      {Density, :new, [{[], {:options, []}}]},
      {Density, :compute,
       [{k, {:density, []}}, {[], {:list, [1]}}, {[], {:list, [2]}}, {nil, :any}]},
      {Density, :paths, [{[], {:list, []}}]},
      {Density, :columns, [{[], {:list, []}}]}
    ]
  end

  defp geo_views(p) do
    alias Macaw.Draw.Geo.{Tiles, Viewport}
    size = {{100, 100}, {:size, [1]}}
    box = %{west: 0, south: 0, east: 1, north: 1}

    [
      {Tiles, :aligned, [{p, :projection}]},
      {Tiles, :zoom, [{p, :projection}]},
      {Tiles, :zoom, [{p, :projection}, {[], {:options, []}}]},
      {Tiles, :cover, [{p, :projection}, size]},
      {Tiles, :cover, [{p, :projection}, size, {[], {:options, []}}]},
      {Tiles, :values, [{%{z: 0, x: 0, y: 0}, {:tile, []}}, {[], {:list, [1]}}]},
      {Tiles, :check_template, [{"/{z}", {:string, []}}, {[], {:list, [1]}}]},
      {Viewport, :box, [{p, :projection}, size]},
      {Viewport, :box, [{p, :projection}, size, {[], {:options, []}}]},
      {Viewport, :fit_box, [{p, :projection}, size, {box, {:box, [2]}}]},
      {Viewport, :fit_box, [{p, :projection}, size, {box, {:box, [2]}}, {[], {:options, [3]}}]},
      {Viewport, :pan, [{p, :projection}, {{1, 2}, {:size, [1]}}]},
      {Viewport, :zoom, [{p, :projection}, {2, {:positive, [1]}}, {{1, 2}, {:size, [2]}}]},
      {Viewport, :zoom,
       [{p, :projection}, {2, {:positive, [1]}}, {{1, 2}, {:size, [2]}}, {[], {:options, []}}]}
    ]
  end

  defp facade do
    s = Linear.new()

    [
      {Scale, :domain, [{s, :scale}, {[0, 1], {:list, @setter}}]},
      {Scale, :range, [{s, :scale}, {[0, 1], {:list, @setter}}]},
      {Scale, :padding, [{s, :scale}, {0.1, :any}]},
      {Scale, :apply, [{s, :scale}, {1, :any}]},
      {Scale, :apply_column, [{s, :scale}, {{:int64, <<1::signed-little-64>>}, {:column, [1]}}]},
      {Scale, :invert, [{s, :scale}, {1, :any}]},
      {Scale, :ticks, [{s, :scale}]},
      {Scale, :ticks, [{s, :scale}, {10, {:number, [1]}}]},
      {Scale, :nice, [{s, :scale}]},
      {Scale, :bandwidth, [{s, :scale}]},
      {Scale, :clamp, [{s, :scale}, {true, {:boolean, @setter}}]},
      {Scale, :zone, [{Time.new(), :scale}, {nil, :any}]},
      {Scale, :kind, [{s, :scale}]},
      {Scale, :log, [{10, {:number, []}}]},
      {Scale, :sequential, [{:blues, {:interpolator, []}}]},
      {Scale, :diverging, [{:rdbu, {:interpolator, []}}]},
      {Scale, :new, [{:linear, :any}]},
      {Scale, :new, [{:linear, :any}, {[], {:options, []}}]}
    ]
  end

  # Functions that take no argument, or are the exception's own.
  @exempt [
    {Macaw.Draw.Error, :exception, 1},
    {Macaw.Draw.Error, :message, 1}
  ]

  defp domain_of(Log), do: [1, 10]
  defp domain_of(Time), do: [~D[2024-01-01], ~D[2024-02-01]]
  defp domain_of(_module), do: [0, 1]

  defp range_of(Color), do: :blues
  defp range_of(_module), do: [0, 1]

  defp range_type(Color), do: :interpolator
  defp range_type(_module), do: :list

  defp wrong(:scale), do: Generators.any()
  defp wrong(:axis), do: Generators.any()

  defp wrong(:values),
    do: StreamData.filter(Generators.any(), &(not (is_nil(&1) or is_list(&1) or is_tuple(&1))))

  defp wrong(:path), do: Generators.any()
  defp wrong(:projection), do: Generators.any()
  defp wrong(:geo_path), do: Generators.any()
  defp wrong(:delaunay), do: Generators.any()
  defp wrong(:int), do: StreamData.filter(Generators.any(), &(not is_integer(&1)))
  defp wrong(:voronoi), do: Generators.any()
  defp wrong(:contour), do: Generators.any()
  defp wrong(:density), do: Generators.any()

  defp wrong(:column),
    do: StreamData.filter(Generators.any(), &(Macaw.Draw.Scale.Column.read(&1) == :error))

  defp wrong(:index), do: StreamData.filter(Generators.any(), &(not (is_integer(&1) and &1 >= 0)))

  defp wrong(:bounds),
    do: StreamData.filter(Generators.any(), &(not (is_tuple(&1) and tuple_size(&1) == 4)))

  defp wrong(:box), do: StreamData.filter(Generators.any(), &(not is_map(&1)))
  defp wrong(:tile), do: StreamData.filter(Generators.any(), &(not is_map(&1)))

  defp wrong(:size),
    do:
      StreamData.filter(
        Generators.any(),
        &(not match?({a, b} when is_number(a) and is_number(b), &1))
      )

  defp wrong(:positive),
    do: StreamData.filter(Generators.any(), &(not (is_number(&1) and &1 > 0)))

  defp wrong(:flag), do: StreamData.filter(Generators.any(), &(&1 not in [0, 1]))
  defp wrong(:graticule), do: Generators.any()
  defp wrong(:projection_or_nil), do: StreamData.filter(Generators.any(), &(not is_nil(&1)))
  defp wrong(:extent), do: Generators.any()
  defp wrong(:clip), do: StreamData.filter(Generators.any(), &(not (is_number(&1) or is_nil(&1))))
  defp wrong(:element), do: Generators.any()
  defp wrong(:atom), do: StreamData.filter(Generators.any(), &(not is_atom(&1)))
  defp wrong(:map), do: StreamData.filter(Generators.any(), &(not is_map(&1)))

  defp wrong(:orientation),
    do: StreamData.filter(Generators.any(), &(not (is_atom(&1) or is_binary(&1))))

  defp wrong(:format),
    do:
      StreamData.filter(Generators.any(), &(not (is_nil(&1) or is_struct(&1) or is_function(&1))))

  defp wrong(:theme),
    do: StreamData.filter(Generators.any(), &(not (is_nil(&1) or is_struct(&1))))

  defp wrong(:number), do: StreamData.filter(Generators.any(), &(not is_number(&1)))
  defp wrong(:boolean), do: StreamData.filter(Generators.any(), &(not is_boolean(&1)))

  defp wrong(:string),
    do: StreamData.filter(Generators.any(), &(not (is_binary(&1) or is_nil(&1))))

  defp wrong(:options),
    do: StreamData.filter(Generators.any(), &(not (is_list(&1) or is_map(&1))))

  defp wrong(:interpolator),
    do:
      StreamData.filter(
        Generators.any(),
        &(not (is_list(&1) or is_binary(&1) or is_atom(&1) or is_function(&1)))
      )

  defp wrong(:list),
    do: StreamData.filter(Generators.any(), &(not (is_list(&1) or is_tuple(&1))))

  defp wrong(kind), do: SceneTable.wrong(kind) || ShapeTable.wrong(kind)

  defp draw_modules do
    {:ok, modules} = :application.get_key(:macaw_frame, :modules)
    # The layouts keep their own table (test/macaw/draw/layout/totality_test.exs).
    Enum.filter(
      modules,
      &(String.starts_with?(inspect(&1), "Macaw.Draw") and
          not String.starts_with?(inspect(&1), "Macaw.Draw.Layout"))
    )
  end

  defp documented?(module, fun, arity) do
    case Code.fetch_docs(module) do
      {:docs_v1, _, _, _, :hidden, _, _docs} ->
        false

      {:docs_v1, _, _, _, _, _, docs} ->
        Enum.any?(docs, fn
          {{:function, ^fun, ^arity}, _, _, doc, _} -> doc != :hidden
          _ -> false
        end)

      _ ->
        false
    end
  end

  test "the table holds every public function of every Macaw.Draw module but the ! twins" do
    listed = MapSet.new(table(), fn {m, f, args} -> {m, f, length(args)} end)

    missing =
      for module <- draw_modules(),
          {fun, arity} <- module.__info__(:functions),
          arity > 0,
          not String.ends_with?(Atom.to_string(fun), "!"),
          not String.starts_with?(Atom.to_string(fun), "_"),
          {module, fun, arity} not in @exempt,
          documented?(module, fun, arity),
          not MapSet.member?(listed, {module, fun, arity}),
          do: {module, fun, arity}

    assert missing == []
  end

  # scales-errors-values
  @tag verifies: [
         "spec/06-draw-scales.md#scales-errors-values",
         "spec/06-draw-scales.md#scales-axis-render",
         "spec/06-draw-scales.md#scales-axis-setters",
         "spec/06-draw-scales.md#scales-facade-functions",
         "spec/06-draw-scales.md#scales-families",
         "spec/06-draw-scales.md#scales-formats-functions",
         "spec/06-draw-scales.md#scales-quantity-functions",
         "spec/06-draw-scales.md#scales-band",
         "spec/06-draw-scales.md#scales-linear",
         "spec/06-draw-scales.md#scales-log",
         "spec/06-draw-scales.md#scales-ordinal",
         "spec/06-draw-scales.md#scales-power",
         "spec/06-draw-scales.md#scales-quantile",
         "spec/06-draw-scales.md#scales-quantity",
         "spec/06-draw-scales.md#scales-quantize",
         "spec/06-draw-scales.md#scales-radial",
         "spec/06-draw-scales.md#scales-symlog",
         "spec/06-draw-scales.md#scales-threshold",
         "spec/06-draw-scales.md#scales-time"
       ]
  test "over generated arguments of the right types, every refusable setter and constructor of every scale answers {:ok, scale} or {:error, faults} and never raises, its ! twin raising Macaw.Draw.Error with exactly those faults; apply/2 of every scale over generated terms answers a number, a range element or nil and never raises; every public function of every Macaw.Draw module, given a generated term of the wrong type in each argument position, answers {:error, faults} with a type fault at that position and never raises",
    do: scales_errors_values()

  defp scales_errors_values do
    positions =
      for {module, fun, args} <- table(),
          {{_valid, type}, position} <- Enum.with_index(args),
          type != :any,
          do: {module, fun, args, position, expectation(type)}

    check all(
            {module, fun, args, position, {kind, path}} <- StreamData.member_of(positions),
            term <- StreamData.resize(wrong(kind), 12),
            max_runs: 1_000
          ) do
      call = List.replace_at(Enum.map(args, &elem(&1, 0)), position, term)
      answer = Total.assert_total(Function.capture(module, fun, length(call)), call)

      assert {:error, faults} = answer,
             "#{inspect(module)}.#{fun} #{inspect(call)}: #{inspect(answer)}"

      assert Enum.any?(faults, &match?({^path, _}, &1)),
             "#{inspect(module)}.#{fun}: #{inspect(faults)}"
    end

    check all(
            domain <- Generators.domain(),
            range <- Generators.range(),
            positive <- Generators.positive_domain(),
            base <- Generators.number(),
            c <- Generators.number(),
            value <- Generators.any(),
            samples <- StreamData.list_of(Generators.any(), max_length: 4)
          ) do
      for {setter, scale, arg} <- [
            {&Linear.domain/2, Linear.new(), domain},
            {&Linear.range/2, Linear.new(), range},
            {&Log.domain/2, Log.new(), domain},
            {&Log.domain/2, Log.new(), positive},
            {&Power.domain/2, Power.new(), List.to_tuple(domain)},
            {&Symlog.constant/2, Symlog.new(), c},
            {&Radial.range/2, Radial.new(), range},
            {&Band.range/2, Band.new(), range},
            {&Band.padding/2, Band.new(), c},
            {&Band.padding_inner/2, Band.new(), c},
            {&Band.padding_outer/2, Band.new(), c},
            {&Band.align/2, Band.new(), c},
            {&Quantile.domain/2, Quantile.new(), samples},
            {&Quantize.domain/2, Quantize.new(), domain},
            {&Threshold.domain/2, Threshold.new(), samples},
            {&Color.domain/2, Color.sequential!(:blues), samples},
            {&Color.range/2, Color.sequential!(:blues), value}
          ] do
        answer = Total.assert_total(setter, [scale, arg])
        assert match?({:ok, _}, answer) or match?({:error, [_ | _]}, answer)
        {:name, name} = Function.info(setter, :name)
        {:module, module} = Function.info(setter, :module)
        bang = Function.capture(module, String.to_existing_atom("#{name}!"), 2)

        case answer do
          {:ok, built} ->
            assert bang.(scale, arg) == built

          {:error, faults} ->
            assert %Macaw.Draw.Error{reason: ^faults} = catch_error(bang.(scale, arg))
        end
      end

      log = Total.assert_total(&Log.new/1, [base])
      assert match?({:ok, _}, log) or match?({:error, [{[], {:log_base, _}}]}, log)

      for {kind, d} <- [
            linear: domain,
            log: positive,
            power: domain,
            symlog: domain,
            radial: domain
          ] do
        scale = Scale.new!(kind, domain: d, range: range)
        answer = Total.assert_total(&Scale.apply/2, [scale, value])
        assert is_float(answer) or is_nil(answer)
        answer = Total.assert_total(&Scale.apply/2, [scale, base])
        assert is_float(answer) or is_nil(answer) or is_number(answer)
      end

      for {kind, opts} <- [
            ordinal: [domain: samples, range: [:a, :b]],
            band: [domain: samples, range: range],
            quantile: [domain: domain, range: [:a, :b, :c]],
            quantize: [domain: domain, range: [:a, :b]],
            threshold: [domain: domain, range: [:a, :b, :c]],
            sequential: [interpolator: :viridis, domain: domain],
            diverging: [interpolator: :rdbu, domain: [c | domain]]
          ] do
        scale = Scale.new!(kind, opts)

        for v <- [value, base, c] do
          answer = Total.assert_total(&Scale.apply/2, [scale, v])

          assert is_nil(answer) or is_number(answer) or answer in [:a, :b, :c] or
                   Macaw.Layers.Color.literal?(answer)
        end
      end
    end
  end

  defp expectation(:scale), do: {:scale, []}
  defp expectation(:axis), do: {:axis, []}
  defp expectation(:projection), do: {:projection, []}
  defp expectation({kind, path}), do: {kind, path}
end
