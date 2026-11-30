defmodule Macaw.Draw.Shape.StackTest do
  # One stacking implementation in the family, macaw_data's, which the Frame calls and Draw
  # does not (spec/07 §8, macaw_frame#124).
  use ExUnit.Case, async: true

  alias Macaw.Data.Stack
  alias Macaw.Draw.Shape
  alias Macaw.Draw.Shape.Area

  @rows [%{a: 1, b: 2}, %{a: 3, b: 1}, %{a: 2, b: 4}]

  defp beams(module) do
    {:ok, modules} = :application.get_key(:macaw_frame, :modules)
    Enum.filter(modules, &String.starts_with?(inspect(&1), module))
  end

  # shapes-stack-one-implementation
  @tag verifies: [
         "spec/07-draw-shapes.md#shapes-stack-one-implementation",
         "spec/07-draw-shapes.md#shapes-stack"
       ]
  test "the shape facade has no stack; no Macaw.Draw or Macaw.Frame module defines a stack order or offset; a stacked area drawn from a frame-side stack and from a derived source's stack step over the same rows draws the same path",
    do: shapes_stack_one_implementation()

  defp shapes_stack_one_implementation do
    for {f, arity} <- [stack: 0, keys: 2, order: 2, offset: 2],
        do: refute(function_exported?(Shape, f, arity), "Shape.#{f}/#{arity}")

    stack = Stack.new() |> Stack.keys([:a, :b]) |> Stack.offset(:wiggle)
    assert {:error, [{[], {:type, generators}}]} = Shape.generate(stack, @rows)
    refute :stack in generators

    # No Macaw.Draw or Macaw.Frame module defines a stack, an order or an offset of its own.
    # The catalog's stacked charts (spec/13 §4.3, §4.4) are fragments over macaw_data's
    # stack step, so their names say what they draw, not an implementation.
    for module <- beams("Macaw.Draw") ++ beams("Macaw.Frame") do
      catalog? = String.starts_with?(inspect(module), "Macaw.Frame.Charts.")
      refute inspect(module) =~ ~r/Stack/ and not catalog?, "#{inspect(module)} names a stack"
      functions = module.__info__(:functions)

      refute Enum.any?(functions, fn {f, _} ->
               f in [:stack_order, :stack_offset, :insideout, :wiggle]
             end)
    end

    # The frame side stacks the rows it draws with stacked/2; a derived source's stack step
    # calls generate/2. One implementation, one path, and Draw draws the plain series.
    {:ok, frame_side} = Stack.stacked(stack, @rows)
    {:ok, derived} = Stack.generate(stack, @rows)
    assert frame_side == derived

    area = fn [series | _] ->
      runs = [for(p <- series.points, do: {{p.data.a, p.y1}, {p.data.a, p.y0}})]
      Area.runs_path(Area.new(), runs)
    end

    assert area.(frame_side) == area.(derived)
  end
end
