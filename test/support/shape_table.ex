defmodule Macaw.Frame.Test.ShapeTable do
  @moduledoc """
  The totality table of spec/07's modules (spec/06 §1.2, spec/00 `overview-draw-pure`):
  each public function with a valid argument list and, per position, the type it takes:
  `{type, path}` where a term of another type is a fault at `path`, or `:any` for a
  position that takes every term. `Macaw.Draw.TotalityTest` runs it beside spec/06's.
  """

  alias Macaw.Draw.IR.Path
  alias Macaw.Draw.Shape
  alias Macaw.Draw.Shape.{Area, Curve, Line}
  alias Macaw.Frame.Test.Generators

  @doc "The table's rows: `{module, function, [{valid, type}]}`."
  def table do
    path = {Path.new(), {:path, []}}
    n = fn i -> {0, {:number, [i]}} end
    points = {[{0, 0}, {1, 1}], {:list, []}}

    [
      {Path, :from_commands, [{[], {:list, []}}]},
      {Path, :curve_to, [path, n.(1), n.(2), n.(3), n.(4), n.(5), n.(6)]},
      {Path, :arc_to,
       [path, n.(1), n.(2), n.(3), {0, {:flag, [4]}}, {1, {:flag, [5]}}, n.(6), n.(7)]},
      {Curve, :generate, [{:linear, :any}, {[], {:list, [1]}}]},
      {Curve, :generate, [{:linear, :any}, {[], {:list, [1]}}, {[], {:list, [2]}}]},
      {Curve, :linear, [points]},
      {Curve, :step, [points, {0.5, {:number, [1]}}]},
      {Curve, :basis, [points]},
      {Curve, :basis_closed, [points]},
      {Curve, :cardinal, [points, {0, {:number, [1]}}]},
      {Curve, :cardinal_closed, [points, {0, {:number, [1]}}]},
      {Curve, :catmull_rom, [points, {0.5, {:number, [1]}}]},
      {Curve, :monotone_x, [points]},
      {Curve, :monotone_y, [points]},
      {Curve, :natural, [points]}
    ] ++ lines() ++ facade()
  end

  defp lines do
    line = {Line.new(), {:shape, []}}
    area = {Area.new(), {:shape, []}}
    accessor = {:x, {:accessor, []}}
    predicate = {nil, {:predicate, []}}
    data = {[], {:list, []}}
    runs = {[], {:list, [1]}}

    setters =
      for {gen, module, funs} <- [
            {line, Line, [:x, :y]},
            {area, Area, [:x, :y, :x0, :x1, :y0, :y1]}
          ],
          fun <- funs,
          do: {module, fun, [gen, accessor]}

    [{Area, :parts, [area, {[], {:list, [1]}}, {&Function.identity/1, {:function, [2]}}]}] ++
      setters ++
      for {gen, module} <- [{line, Line}, {area, Area}],
          row <- [
            {:defined, [gen, predicate]},
            {:curve, [gen, {:linear, :any}]},
            {:curve, [gen, {:linear, :any}, {[], {:list, [:opts]}}]},
            {:generate, [gen, data]},
            {:generate_path, [gen, data]},
            {:runs_path, [gen, runs]}
          ],
          do: {module, elem(row, 0), elem(row, 1)}
  end

  defp facade do
    line = {Shape.line(), {:shape, []}}
    stack = {Shape.stack(), {:shape, []}}

    for {fun, args} <- [
          x: [line, {:x, :any}],
          y: [line, {:x, :any}],
          x0: [{Shape.area(), {:shape, []}}, {:x, :any}],
          x1: [{Shape.area(), {:shape, []}}, {:x, :any}],
          y0: [{Shape.area(), {:shape, []}}, {:x, :any}],
          y1: [{Shape.area(), {:shape, []}}, {:x, :any}],
          curve: [line, {:linear, :any}],
          curve: [line, {:linear, :any}, {[], :any}],
          defined: [line, {nil, :any}],
          value: [stack, {fn _d, _k -> 1 end, :any}],
          keys: [stack, {[:a], :any}],
          order: [stack, {:none, :any}],
          offset: [stack, {:none, :any}],
          generate: [line],
          generate: [line, {[], :any}],
          generate_path: [line],
          generate_path: [line, {[], :any}]
        ],
        do: {Shape, fun, args}
  end

  @doc "A generated term that is not of `kind`."
  def wrong(:shape), do: Generators.any()
  def wrong(:flag), do: StreamData.filter(Generators.any(), &(&1 not in [0, 1]))

  def wrong(:accessor),
    do:
      StreamData.filter(
        Generators.any(),
        &(not (is_function(&1, 1) or is_number(&1) or is_binary(&1) or
                 (is_atom(&1) and &1 != nil)))
      )

  def wrong(:predicate),
    do: StreamData.filter(Generators.any(), &(not (is_nil(&1) or is_function(&1, 1))))

  def wrong(:function), do: StreamData.filter(Generators.any(), &(not is_function(&1)))
end
