defmodule Macaw.Draw.Shape.ArcPieTest do
  # Arcs, pies and symbols (spec/07 §6, §7, §9), from visualize's arc_stack_test.exs.
  use ExUnit.Case, async: true

  alias Macaw.Draw.IR.Path
  alias Macaw.Draw.Shape.{Arc, Pie, Symbol}

  doctest Arc
  doctest Pie
  doctest Symbol

  @pi :math.pi()
  @quarter %{start_angle: 0, end_angle: @pi / 2}

  defp ring, do: Arc.new() |> Arc.inner_radius(50) |> Arc.outer_radius(100)

  defp arcs(%Path{commands: commands}, radius),
    do: Enum.filter(commands, &match?({:A, ^radius, ^radius, _, _, _, _, _}, &1))

  # shapes-arc-rule
  @tag verifies: [
         "spec/07-draw-shapes.md#shapes-arc-rule",
         "spec/07-draw-shapes.md#shapes-arc-struct",
         "spec/07-draw-shapes.md#shapes-arc-geometry",
         "spec/07-draw-shapes.md#shapes-arc-functions"
       ]
  test "the arc paths of visualize's arc reference strings match byte for byte: full rings with and without a hole, sectors with padding collapsing a ring, corner radii limited and merged, implicit L before an A; a zero radius or extent and a non-number accessor are the empty path; centroid ignores padding and corners",
    do: shapes_arc_rule()

  defp shapes_arc_rule do
    assert Arc.generate(ring(), @quarter) ==
             "M0,-100A100,100,0,0,1,100,0L50,0A50,50,0,0,0,0,-50Z"

    assert Arc.generate(Arc.new(), @quarter) == "M0,-100A100,100,0,0,1,100,0L0,0Z"

    # Full rings: two half circles round the outer radius, then (with a hole) the inner one
    # reversed.
    full = %{start_angle: 0, end_angle: 2 * @pi}
    %Path{commands: commands} = Arc.generate_path(ring(), full)

    assert [
             {:M, _, _},
             {:A, 100, _, _, 1, 1, _, _},
             {:A, 100, _, _, 1, 1, _, _},
             {:M, _, _},
             {:A, 50, _, _, 1, 0, _, _},
             {:A, 50, _, _, 1, 0, _, _},
             :Z
           ] = commands

    assert [{:M, _, _}, {:A, 100, _, _, 1, 1, _, _}, {:A, 100, _, _, 1, 1, _, _}, :Z] =
             Arc.generate_path(Arc.new(), full).commands

    # A pad wider than the sector collapses both rings to its mid-angle.
    assert Arc.generate(Arc.pad_angle(ring(), 3), @quarter) ==
             "M70.7107,-70.7107L35.3553,-35.3553Z"

    %Path{commands: [{:M, x, _} | _]} =
      ring() |> Arc.pad_angle(0.1) |> Arc.pad_radius(100) |> Arc.generate_path(@quarter)

    assert_in_delta x, 100 * :math.sin(0.05), 1.0e-9

    # Corners: d3's exact path, each corner joined by an implicit L before its A.
    assert Arc.generate(Arc.corner_radius(ring(), 10), @quarter) ==
             "M0,-89.4427A10,10,0,0,1,11.1111,-99.3808A100,100,0,0,1,99.3808,-11.1111A10,10,0,0,1,89.4427,0" <>
               "L59.1608,0A10,10,0,0,1,49.3007,-8.3333A50,50,0,0,0,8.3333,-49.3007A10,10,0,0,1,0,-59.1608Z"

    # Limited to half the ring's thickness.
    assert length(arcs(Arc.generate_path(Arc.corner_radius(ring(), 100), @quarter), 25.0)) == 4

    # A thin sector merges each pair of corners into one arc.
    thin =
      ring() |> Arc.corner_radius(10) |> Arc.generate_path(%{start_angle: 0, end_angle: 0.05})

    assert Enum.count(thin.commands, &match?({:A, r, r, _, _, _, _, _} when r < 10, &1)) == 2
    assert arcs(thin, 100) == []

    # Swapped radii draw the same sector.
    swapped = Arc.new() |> Arc.inner_radius(100) |> Arc.outer_radius(50)
    assert Arc.generate(swapped, @quarter) == Arc.generate(ring(), @quarter)

    # Nothing to draw.
    assert Arc.generate_path(ring(), %{start_angle: 1, end_angle: 1}) == Path.new()
    assert Arc.generate_path(Arc.outer_radius(Arc.new(), 0), @quarter) == Path.new()
    assert Arc.generate_path(Arc.outer_radius(Arc.new(), :r), @quarter) == Path.new()
    assert Arc.generate_path(ring(), %{start_angle: "0", end_angle: 1}) == Path.new()

    plain = Arc.centroid(ring(), @quarter)
    fancy = ring() |> Arc.corner_radius(10) |> Arc.pad_angle(0.1) |> Arc.centroid(@quarter)
    assert plain == fancy
    assert Arc.radii(ring(), @quarter) == {50, 100}
    assert Arc.angles(ring(), @quarter) == {0, @pi / 2}
    assert Arc.angles(Arc.new(), nil) == {0, 2 * @pi}

    turned = Arc.new() |> Arc.start_angle(:a) |> Arc.end_angle(fn d -> d.a + @pi / 2 end)
    assert Arc.generate(turned, %{a: 0}) == Arc.generate(Arc.new(), @quarter)
  end

  # shapes-pie-rule
  @tag verifies: ["spec/07-draw-shapes.md#shapes-pie-rule", "spec/07-draw-shapes.md#shapes-pie"]
  test "pie angles follow the arc-datum formula with padding only after positive values, negatives and non-numbers as zero, a zero total giving zero spans; sorting changes the angles and never the order of the answer",
    do: shapes_pie_rule()

  defp shapes_pie_rule do
    pie = Pie.pad_angle(Pie.new(), 0.1)
    [a, b, c, d] = Pie.generate(pie, [3, -2, "x", 1])
    k = (2 * @pi - 4 * 0.1) / 4
    assert {a.value, b.value, c.value, d.value} == {3, 0, 0, 1}
    assert a.start_angle == 0
    assert_in_delta a.end_angle, 3 * k, 1.0e-12
    assert {a.pad_angle, b.pad_angle, c.pad_angle, d.pad_angle} == {0.1, 0, 0, 0.1}
    assert_in_delta b.start_angle, 3 * k + 0.1, 1.0e-12
    assert_in_delta d.start_angle, 3 * k + 0.1, 1.0e-12
    assert Enum.map([a, b, c, d], & &1.index) == [0, 1, 2, 3]

    zero = Pie.generate(Pie.new(), [0, nil, %{}])
    assert Enum.all?(zero, &(&1.start_angle == &1.end_angle))

    rows = [%{"value" => 1}, %{value: nil}, %{v: 2}]
    assert Enum.map(Pie.generate(Pie.new(), rows), & &1.value) == [1, 0, 0]
    assert Enum.map(Pie.generate(Pie.value(Pie.new(), :v), rows), & &1.value) == [0, 0, 2]

    sorted = Pie.generate(Pie.sort_values(Pie.new(), &>=/2), [1, 3])
    assert Enum.map(sorted, & &1.value) == [1, 3]
    [small, large] = sorted
    assert large.start_angle == 0
    assert_in_delta small.start_angle, large.end_angle, 1.0e-12
    assert Pie.generate(Pie.new(), []) == []

    halved = Pie.end_angle(Pie.new(), fn data -> length(data) * @pi / 2 end)
    [_x, y] = Pie.generate(halved, [1, 1])
    assert_in_delta y.end_angle, @pi, 1.0e-12

    assert Pie.generate(Pie.start_angle(Pie.new(), fn _ -> :no end), [1]) ==
             {:error, [{[:start_angle], {:type, :number}}]}

    assert %Pie{sort: nil} = Pie.new() |> Pie.sort(&<=/2) |> Pie.sort_values(&<=/2)
  end

  # shapes-symbol-rule
  @tag verifies: [
         "spec/07-draw-shapes.md#shapes-symbol-rule",
         "spec/07-draw-shapes.md#shapes-symbol"
       ]
  test "each type's path follows its construction, a circle and a square of area exactly s; a string type reads by spelling; an unknown name is a fault from type/2 and the empty path from a function accessor; a negative or non-number size is the empty path",
    do: shapes_symbol_rule()

  defp shapes_symbol_rule do
    s = 100
    r = :math.sqrt(s / @pi)

    assert Symbol.generate_path(Symbol.size(Symbol.new(), s), nil).commands ==
             [{:M, r, 0}, {:A, r, r, 0, 1, 1, -r, 0}, {:A, r, r, 0, 1, 1, r, 0}, :Z]

    # π r² is the area exactly.
    assert_in_delta @pi * r * r, s, 1.0e-9

    {:ok, square} = Symbol.type(Symbol.size(Symbol.new(), s), "square")
    assert Symbol.generate(square) == "M-5,-5L5,-5L5,5L-5,5Z"

    for type <- Symbol.types() do
      %Path{commands: commands} = Symbol.type!(Symbol.new(), type) |> Symbol.generate_path(nil)
      assert {:M, _, _} = hd(commands)
      assert List.last(commands) == :Z

      vertices = %{cross: 12, diamond: 4, square: 4, star: 10, triangle: 3, wye: 12, circle: 1}
      assert Enum.count(commands, &match?({c, _, _} when c in [:M, :L], &1)) == vertices[type]
    end

    {:ok, triangle} = Symbol.type(Symbol.size(Symbol.new(), 3 * :math.sqrt(3)), :triangle)
    # h = √(s/√3) = √3, w = h√3/2 = 1.5.
    assert Symbol.generate(triangle) == "M0,-1.1547L1.5,0.5774L-1.5,0.5774Z"

    assert Symbol.type(Symbol.new(), :hexagon) == {:error, [{[], {:unknown, :symbol, "hexagon"}}]}
    assert Symbol.type(Symbol.new(), "blob") == {:error, [{[], {:unknown, :symbol, "blob"}}]}

    {:ok, by_datum} = Symbol.type(Symbol.new(), fn d -> d end)
    assert Symbol.generate_path(by_datum, :hexagon) == Path.new()
    assert Symbol.generate(by_datum, "star") =~ ~r/^M/
    assert Symbol.generate_path(Symbol.size(Symbol.new(), -1), nil) == Path.new()
    assert Symbol.generate_path(Symbol.size(Symbol.new(), fn _ -> "big" end), nil) == Path.new()

    assert %Macaw.Draw.Error{reason: [{[], {:unknown, :symbol, "x"}}]} =
             catch_error(Symbol.type!(Symbol.new(), "x"))
  end
end
