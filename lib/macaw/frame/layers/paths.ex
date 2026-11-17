defmodule Macaw.Frame.Layers.Paths do
  @moduledoc false
  # What the path kinds share (spec/04 §4.1, §4.2, §4.6, §6, §1.12), copied from visualize's
  # `Visualize.Chart.Mark.Shapes`: rows in window order split by series, runs broken at
  # unplaced rows and at gaps, the polar closure, the curve from the style, M4 at device
  # pixels and the provisional cut. Points are tuples `{index, value…}` zipped from the
  # pixel columns in one pass.

  alias Macaw.Draw.Shape.{Area, Line}
  alias Macaw.Draw.Scale.Band
  alias Macaw.Frame.Coordinates.Model
  alias Macaw.Frame.Gaps
  alias Macaw.Frame.Layer.{Device, Read}

  @straight [:linear, :step, :step_before, :step_after]

  # The layer's points in drawing order, `{index, columns…}`, split by series in order of
  # first appearance, a series none of whose points is placed left out; each series with
  # its runs broken at unplaced points and gaps.
  @spec series(map(), Read.t(), Gaps.t(), [String.t()], (tuple() -> boolean())) ::
          [{term(), [tuple()], [[tuple()]]}]
  def series(_layer, %Read{count: count} = read, gaps, names, placed?) do
    columns = Enum.map(names, &Read.get(read, &1))
    rows = columns |> transpose(count) |> List.to_tuple()
    raw = if Read.has?(read, "series"), do: List.to_tuple(Read.get(read, "series"))
    order = Gaps.order(gaps, count)
    values = if raw, do: raw |> Tuple.to_list() |> Enum.uniq(), else: [nil]

    by_series =
      Enum.group_by(order, fn i -> if raw, do: elem(raw, i), else: nil end, fn i ->
        List.to_tuple([i | elem(rows, i)])
      end)

    for value <- values,
        points = Map.get(by_series, value, []),
        Enum.any?(points, placed?),
        do: {value, points, runs(points, gaps, placed?)}
  end

  defp transpose(_columns, 0), do: []
  defp transpose([], count), do: List.duplicate([], count)
  defp transpose(columns, _count), do: Enum.zip_with(columns, & &1)

  # Runs of placed points, broken at an unplaced point and before a point a gap precedes.
  defp runs(points, gaps, placed?) do
    {runs, run} =
      Enum.reduce(points, {[], []}, fn point, {runs, run} ->
        cond do
          not placed?.(point) -> {ended(run, runs), []}
          Gaps.gap?(gaps, elem(point, 0)) -> {ended(run, runs), [point]}
          true -> {runs, [point | run]}
        end
      end)

    :lists.reverse(ended(run, runs))
  end

  defp ended([], runs), do: runs
  defp ended(run, runs), do: [:lists.reverse(run) | runs]

  # A series' runs with its first point appended at its angle plus the sweep, in a polar
  # frame over a full categorical turn or with `closed`, unless the curve closes itself.
  @spec closed([[tuple()]], [tuple()], map(), Model.t(), (tuple() -> tuple())) :: [[tuple()]]
  def closed(runs, points, layer, model, advance) do
    if closed?(layer, model) and not closed_curve?(layer) and runs != [] do
      first = Enum.find(points, fn p -> p in List.flatten(runs) end)
      turned = advance.({first, turn(model)})
      List.update_at(runs, -1, &(&1 ++ [turned]))
    else
      runs
    end
  end

  defp closed?(layer, %Model{name: name, scales: scales}) do
    case layer |> Map.get("options", %{}) |> Map.get("closed") do
      true -> true
      false -> false
      nil -> name == :polar and is_struct(Map.get(scales, "angle"), Band) and full_turn?(scales)
    end
  end

  defp closed_curve?(layer), do: curve(layer) in [:cardinal_closed, :basis_closed]

  defp full_turn?(scales) do
    case Map.get(scales, "angle") do
      %{range: [a0, a1]} -> abs(a1 - a0) >= 2 * :math.pi() - 1.0e-9
      _none -> false
    end
  end

  @doc false
  @spec turn(Model.t()) :: number()
  def turn(%Model{name: :polar, scales: scales}) do
    case Map.get(scales, "angle") do
      %{range: [a0, a1]} -> a1 - a0
      _none -> 2 * :math.pi()
    end
  end

  def turn(_model), do: 0

  # The style's curve and its options.
  @spec curve(map()) :: atom()
  def curve(layer) do
    case layer |> Map.get("style", %{}) |> Map.get(:curve) do
      %{type: type} when is_atom(type) -> type
      type when is_atom(type) and type != nil -> type
      _none -> :linear
    end
  end

  defp curve_opts(layer) do
    case layer |> Map.get("style", %{}) |> Map.get(:curve) do
      %{} = curve -> curve |> Map.take([:tension, :alpha]) |> Map.to_list()
      _none -> []
    end
  end

  @spec line(map()) :: Line.t()
  def line(layer) do
    case Line.curve(Line.new(), curve(layer), curve_opts(layer)) do
      {:ok, line} -> line
      _refused -> Line.new()
    end
  end

  @spec area(map()) :: Area.t()
  def area(layer) do
    case Area.curve(Area.new(), curve(layer), curve_opts(layer)) do
      {:ok, area} -> area
      _refused -> Area.new()
    end
  end

  # Whether a layer's line reduces at its device pixels (§1.12): a linear, undashed line in
  # a cartesian frame.
  @spec reduces?(map(), Model.t()) :: boolean()
  def reduces?(layer, %Model{name: :cartesian} = model) do
    style = Map.get(layer, "style", %{})

    curve(layer) == :linear and Map.get(style, :stroke_dasharray) in [nil, :none, "none", "", []] and
      not Device.reduced?(layer, model)
  end

  def reduces?(_layer, _model), do: false

  @spec straight?(map()) :: boolean()
  def straight?(layer), do: curve(layer) in @straight

  # The claim's cut point in a cartesian or facet frame, `nil` without one (§1.12).
  @spec cut_at(map(), Macaw.Data.Table.t(), Model.t()) :: {number(), 1 | -1} | nil
  def cut_at(layer, table, %Model{name: name} = model) when name in [:cartesian, :facet] do
    case Device.claim(layer, table, model) do
      %{x: x, sign: sign} -> {x, sign}
      nil -> nil
    end
  end

  def cut_at(_layer, _table, _model), do: nil

  # The last placed point of a series, the label's anchor.
  @spec last([[tuple()]], (tuple() -> term())) :: term()
  def last(runs, anchor) do
    case List.last(runs) do
      nil -> nil
      run -> run |> List.last() |> anchor.()
    end
  end

  # The children of a path that may be cut: settled then provisional, sharing the series'
  # first row and its series.
  @spec parts(map(), {Macaw.Draw.IR.Path.t(), Macaw.Draw.IR.Path.t() | nil}, map()) :: [map()]
  def parts(base, {settled, nil}, _provisional), do: [Map.put(base, :element, element(settled))]

  def parts(base, {settled, tail}, provisional) do
    settled_child =
      if empty?(settled), do: nil, else: %{base | element: element(settled), anchor: nil}

    tail_child =
      if empty?(tail),
        do: nil,
        else: Map.merge(base, %{element: element(tail, provisional), tail: true})

    case {settled_child, tail_child} do
      {nil, nil} -> []
      {s, nil} -> [%{s | anchor: base.anchor}]
      {nil, t} -> [t]
      {s, t} -> [s, t]
    end
  end

  defp empty?(%{commands: []}), do: true
  defp empty?(_path), do: false

  defp element(path, style \\ %{}), do: Macaw.Draw.IR.Element.path(path, style)
end
