defmodule Macaw.Frame.Draw.StackTest do
  # One stacking implementation in the family, macaw_data's, which the Frame calls and Draw
  # does not (spec/04 §1.13.2, macaw_frame#124; macaw_draw holds the facade's half, its
  # spec/07 §8).
  use ExUnit.Case, async: true

  alias Macaw.Data.Stack
  alias Macaw.Draw.Shape.Area

  @rows [%{a: 1, b: 2}, %{a: 3, b: 1}, %{a: 2, b: 4}]

  # The Frame's modules, the suite's own helpers (`Macaw.Frame.Test.*`) left out.
  defp beams do
    {:ok, modules} = :application.get_key(:macaw_frame, :modules)

    Enum.filter(
      modules,
      &(String.starts_with?(inspect(&1), "Macaw.Frame") and
          not String.starts_with?(inspect(&1), "Macaw.Frame.Test."))
    )
  end

  # kinds-stack-one-implementation
  @tag verifies: [
         "spec/04-layer-kinds.md#kinds-stack-one-implementation",
         "spec/04-layer-kinds.md#kinds-stack"
       ]
  test "no Macaw.Frame module defines a stack order or offset of its own; a stacked area drawn from a frame-side stack and from a derived source's stack step over the same rows draws the same path",
    do: stack_one_implementation()

  defp stack_one_implementation do
    # The catalog's stacked charts (spec/13 §4.3, §4.4) are fragments over macaw_data's
    # stack step, so their names say what they draw, not an implementation.
    for module <- beams() do
      catalog? = String.starts_with?(inspect(module), "Macaw.Frame.Charts.")
      refute inspect(module) =~ ~r/Stack/ and not catalog?, "#{inspect(module)} names a stack"
      functions = module.__info__(:functions)

      refute Enum.any?(functions, fn {f, _} ->
               f in [:stack_order, :stack_offset, :insideout, :wiggle]
             end)
    end

    # The frame side stacks the rows it draws with stacked/2; a derived source's stack step
    # calls generate/2. One implementation, one path, and Draw draws the plain series.
    stack = Stack.new() |> Stack.keys([:a, :b]) |> Stack.offset(:wiggle)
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
