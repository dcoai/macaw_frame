defmodule Macaw.Draw.Shape.FacadeTest do
  # The shape facade (spec/07 §2): every constructor, and every setter dispatched on the
  # generator's struct, as visualize's facade tests drove it.
  use ExUnit.Case, async: true

  alias Macaw.Data.Stack
  alias Macaw.Draw.Shape

  alias Macaw.Draw.Shape.{
    Arc,
    Area,
    Band,
    Line,
    Needle,
    PercentileBand,
    Pie,
    Rose,
    Rule,
    Symbol,
    XBand
  }

  @constructors [
    line: Line,
    area: Area,
    arc: Arc,
    pie: Pie,
    symbol: Symbol,
    band: Band,
    rule: Rule,
    x_band: XBand,
    percentile_band: PercentileBand,
    rose: Rose,
    needle: Needle
  ]

  # spec/07 §2's table: each setting, the generators it dispatches to, and a value each
  # takes.
  @settings [
    x: {[:line, :area, :rule, :percentile_band], 1},
    y: {[:line, :area, :band], 1},
    x0: {[:area, :band, :x_band], 1},
    x1: {[:area, :band, :x_band], 1},
    y0: {[:area, :rule, :x_band], 1},
    y1: {[:area, :rule, :x_band], 1},
    height: {[:band], 1},
    fill: {[:band, :x_band], :color},
    scale: {[:rule, :x_band, :rose, :needle], nil},
    angle: {[:rose, :needle], 1},
    width: {[:rose, :needle], 1},
    label: {[:rule, :x_band], "a"},
    median: {[:percentile_band], 1},
    inner: {[:percentile_band], {1, 2}},
    outer: {[:percentile_band], {1, 2}},
    defined: {[:line, :area, :percentile_band], nil},
    inner_radius: {[:arc, :rose], 1},
    outer_radius: {[:arc, :rose], 1},
    corner_radius: {[:arc], 1},
    pad_radius: {[:arc], 1},
    start_angle: {[:arc, :pie], 1},
    end_angle: {[:arc, :pie], 1},
    pad_angle: {[:arc, :pie, :rose], 1},
    sort: {[:pie], nil},
    sort_values: {[:pie], nil},
    type: {[:symbol], :square},
    size: {[:symbol], 1}
  ]

  defp generators, do: Enum.map(@constructors, fn {name, _} -> {name, apply(Shape, name, [])} end)

  # shapes-facade
  @tag verifies: ["spec/07-draw-shapes.md#shapes-facade"]
  test "the facade constructs every generator with its new/0, dispatches each setting to the generators that have it and refuses it on the rest as a type fault naming them, refusable setters answering as their module's do; generate and generate_path dispatch, a stack's generate is Macaw.Data.Stack's",
    do: shapes_facade()

  defp shapes_facade do
    for {name, module} <- @constructors, do: assert(apply(Shape, name, []) == module.new())
    assert Shape.stack() == Stack.new()

    for {setting, {owners, value}} <- @settings, {name, shape} <- generators() do
      answer = apply(Shape, setting, [shape, value])

      if name in owners do
        assert answer == apply(shape.__struct__, setting, [shape, value]),
               "#{setting} on #{name}"
      else
        assert answer == {:error, [{[], {:type, owners}}]}, "#{setting} on #{name}"
      end
    end

    assert {:ok, %Symbol{type: :wye}} = Shape.type(Shape.symbol(), "wye")
    assert Shape.type(Shape.symbol(), "blob") == {:error, [{[], {:unknown, :symbol, "blob"}}]}

    for {name, shape} <- generators() do
      curved = Shape.curve(shape, "basis")

      if name in [:line, :area, :percentile_band],
        do: assert({:ok, %{curve: :basis}} = curved),
        else: assert(curved == {:error, [{[], {:type, [:line, :area, :percentile_band]}}]})

      assert Shape.curve(shape, :basis, tension: 1) == Shape.curve(shape, :basis, tension: 1)
    end

    stack = Shape.stack() |> Shape.keys([:a]) |> Shape.order(:none) |> Shape.offset(:expand)
    stack = Shape.value(stack, fn d, _k -> d end)
    assert Shape.generate(stack, [1, 2]) == Stack.generate(stack, [1, 2])
    assert Shape.value(Shape.pie(), :v) == Pie.value(Pie.new(), :v)
    assert Shape.keys(Shape.line(), [:a]) == {:error, [{[], {:type, [:stack]}}]}
    assert Shape.value(Shape.line(), :v) == {:error, [{[], {:type, [:pie, :stack]}}]}

    # generate/1 and generate_path/1 pass nil, as a symbol is drawn.
    assert Shape.generate(Shape.symbol()) == Symbol.generate(Symbol.new(), nil)
    assert Shape.generate_path(Shape.symbol()) == Symbol.generate_path(Symbol.new(), nil)

    for {name, shape} <- generators() do
      data = if name in [:arc, :symbol], do: %{}, else: [{1, 2}]
      assert Shape.generate(shape, data) == shape.__struct__.generate(shape, data)

      if name in [:pie, :rule, :x_band] do
        assert {:error, [{[], {:type, pathed}}]} = Shape.generate_path(shape, data)
        refute name in pathed
      else
        assert Shape.generate_path(shape, data) == shape.__struct__.generate_path(shape, data)
      end
    end

    assert {:error, [{[], {:type, _}}]} = Shape.generate_path(Shape.stack(), [])
    assert {:error, [{[], {:type, _}}]} = Shape.generate(:no_shape, [])
  end
end
