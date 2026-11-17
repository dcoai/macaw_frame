defmodule Macaw.Draw.Shape.CurveTest do
  # The curve interpolators (spec/07 §5), from visualize's curve_golden_test.exs,
  # curve_basis_test.exs, curve_closed_test.exs and line_area_test.exs.
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Macaw.Draw.IR.Path
  alias Macaw.Draw.Shape.{Area, Curve, Line}
  alias Macaw.Frame.Test.{Golden, Work}

  doctest Curve

  # visualize's golden point set: a repeated x (the dx = 0 case of the monotone tangents)
  # and a reversal in both axes, so every branch of every curve runs.
  @points [{0, 80}, {30, 20}, {60, 50}, {60, 90}, {100, 10}, {130, 60}, {160, 40}]

  # The first ten lines are visualize's test/support/curve_golden.txt byte for byte; the
  # closed loops follow. Regenerate with MACAW_FRAME_GOLDEN_WRITE=1.
  def render do
    Enum.map_join(Curve.types(), "\n", fn type ->
      "#{type} #{Path.to_string(Curve.generate(type, @points))}"
    end) <> "\n"
  end

  defp d(path), do: Path.to_string(path)

  # shapes-curve-goldens
  @tag verifies: [
         "spec/07-draw-shapes.md#shapes-curve-goldens",
         "spec/07-draw-shapes.md#shapes-curve-step",
         "spec/07-draw-shapes.md#shapes-curve-basis",
         "spec/07-draw-shapes.md#shapes-curve-cardinal",
         "spec/07-draw-shapes.md#shapes-curve-monotone",
         "spec/07-draw-shapes.md#shapes-curve-natural"
       ]
  test "every curve type's d string over visualize's golden point set matches visualize's curve golden byte for byte, the natural spline's three-point case included; steps merge horizontals and keep every vertical; closed loops end in Z and are smooth through the seam",
    do: shapes_curve_goldens()

  defp shapes_curve_goldens do
    Golden.assert("curves.txt", render())

    recorded =
      "curves.txt"
      |> Golden.path()
      |> File.read!()
      |> String.split("\n", trim: true)
      |> Enum.map(&hd(String.split(&1)))

    assert recorded == Enum.map(Curve.types(), &Atom.to_string/1)

    # The natural spline's three-point case (§5.6): x = [0, 1, 2] gives a = [1/3, 4/3],
    # b = [2/3, 5/3]; y = [0, 1, 0] gives a = [1/2, 1], b = [1, 1/2].
    assert d(Curve.natural([{0, 0}, {1, 1}, {2, 0}])) ==
             "M0,0C0.3333,0.5,0.6667,1,1,1C1.3333,1,1.6667,0.5,2,0"

    # Steps: a repeated x merges its horizontals; a vertical per point, unchanged y too.
    assert d(Curve.step([{0, 0}, {10, 0}, {10, 5}], 1)) == "M0,0H10V0V5"
    assert d(Curve.step([{0, 0}, {10, 0}, {20, 0}], 0.5)) == "M0,0H5V0H15V0H20"

    # The closed loops: a square, clockwise from the top-left.
    square = [{0, 0}, {12, 0}, {12, 12}, {0, 12}]
    # The first knot is (p2 + 4p3 + p0)/6 = (2, 10).
    assert d(Curve.basis_closed(square)) ==
             "M2,10C0,8,0,4,2,2C4,0,8,0,10,2C12,4,12,8,10,10C8,12,4,12,2,10Z"

    %Path{commands: commands} = Curve.cardinal_closed(square, 0)
    assert hd(commands) == {:M, 0, 0}
    assert Enum.count(commands, &match?({:C, _, _, _, _, _, _}, &1)) == 4
    assert {:C, _, _, _, _, 0, 0} = Enum.at(commands, 4)
    assert List.last(commands) == :Z

    # Tension 1 makes k = 0: the control points sit on the points, the polygon.
    assert d(Curve.cardinal_closed(square, 1)) ==
             "M0,0C0,0,12,0,12,0C12,0,12,12,12,12C12,12,0,12,0,12C0,12,0,0,0,0Z"

    # Smooth through the seam: the controls either side of each closed loop's first knot
    # mirror across it.
    for type <- [:basis_closed, :cardinal_closed] do
      %Path{commands: [{:M, mx, my} | curves]} = Curve.generate(type, @points)
      curves = Enum.reject(curves, &(&1 == :Z))
      {:C, _, _, x2, y2, ex, ey} = List.last(curves)
      {:C, x1, y1, _, _, _, _} = hd(curves)
      assert_in_delta ex, mx, 1.0e-9
      assert_in_delta ey, my, 1.0e-9
      assert_in_delta ex - x2, x1 - ex, 1.0e-9
      assert_in_delta ey - y2, y1 - ey, 1.0e-9
    end

    assert d(Curve.basis_closed([{0, 0}, {4, 4}])) == "M0,0L4,4Z"
    assert d(Curve.cardinal_closed([{0, 0}, {4, 4}], 0)) == "M0,0L4,4Z"
  end

  # shapes-curve-linear-work
  @tag verifies: [
         "spec/07-draw-shapes.md#shapes-curve-linear-work",
         "spec/07-draw-shapes.md#shapes-curve-types",
         "spec/07-draw-shapes.md#shapes-curve-functions"
       ]
  @tag :gate
  test "every curve type over ten times the points costs at most eleven times the reductions; [] and one point are empty; the spline types fall back to linear for two points; an unknown type is the empty path from generate/3 and a fault from each curve setter",
    do: shapes_curve_linear_work()

  defp shapes_curve_linear_work do
    small = wave(1_000)
    large = wave(10_000)

    for type <- Curve.types() do
      {a, _} = Work.gate(fn -> Curve.generate(type, small) end)
      {b, _} = Work.gate(fn -> Curve.generate(type, large) end)
      assert b <= 11 * a, "#{type}: 10,000 points #{b}, 1,000 points #{a}"

      assert Curve.generate(type, []) == Path.new()
      assert Curve.generate(Atom.to_string(type), [{1, 2}]) == Path.new()
    end

    two = [{0, 0}, {10, 5}]

    for type <- [:basis, :cardinal, :catmull_rom, :monotone_x, :monotone_y, :natural] do
      assert Curve.generate(type, two) == Curve.linear(two)
    end

    assert Curve.generate(:wobbly, two) == Path.new()
    assert Curve.generate("wobbly", two, tension: 2) == Path.new()

    for set <- [&Line.curve(Line.new(), &1), &Area.curve(Area.new(), &1, [])] do
      assert set.(:wobbly) == {:error, [{[], {:unknown, :curve, "wobbly"}}]}
      assert set.("wobbly") == {:error, [{[], {:unknown, :curve, "wobbly"}}]}
      assert {:ok, _} = set.("natural")
    end

    assert Line.curve(Line.new(), :cardinal, tension: "tight") ==
             {:error, [{[:tension], {:type, :number}}]}

    assert Line.curve(Line.new(), :catmull_rom, alpha: nil) ==
             {:error, [{[:alpha], {:type, :number}}]}

    assert Curve.generate(:linear, [{0, 0}, :no]) == {:error, [{[1, 1], {:type, :point}}]}
    assert Curve.types() |> length() == 12

    # Each type's own function draws what generate/3 draws for it.
    pts = Enum.take(wave(20), 9)
    assert Curve.linear(pts) == Curve.generate(:linear, pts)
    assert Curve.basis(pts) == Curve.generate(:basis, pts)
    assert Curve.cardinal(pts, 0.3) == Curve.generate(:cardinal, pts, tension: 0.3)
    assert Curve.catmull_rom(pts, 0) == Curve.generate(:catmull_rom, pts, alpha: 0)
    assert Curve.monotone_x(pts) == Curve.generate(:monotone_x, pts)
    assert Curve.monotone_y(pts) == Curve.generate(:monotone_y, pts)
    assert Curve.natural(pts) == Curve.generate(:natural, pts)
    assert Curve.basis_closed(pts) == Curve.generate(:basis_closed, pts)
    assert Curve.cardinal_closed(pts, 0) == Curve.generate(:cardinal_closed, pts)
    assert Curve.step(pts, 0) == Curve.generate(:step_before, pts)

    # The ! twins raise exactly the faults their value twins answer.
    assert %Macaw.Draw.Error{reason: [{[], {:unknown, :curve, "wobbly"}}]} =
             catch_error(Line.curve!(Line.new(), :wobbly))

    assert %Area{curve: :step} = Area.curve!(Area.new(), "step")
  end

  defp wave(n), do: for(i <- 0..(n - 1), do: {i * 1.0, :math.sin(i / 10) * 100})

  test "basis: n points give n − 1 curves between two lines, each continuing the last (D-33)" do
    assert d(Curve.basis([{0, 0}, {6, 6}, {12, 0}])) == "M0,0L1,1C2,2,4,4,6,4C8,4,10,2,11,1L12,0"

    check all(
            points <-
              uniq_list_of(tuple({integer(0..1000), integer(0..1000)}),
                min_length: 3,
                max_length: 12
              )
          ) do
      %Path{commands: commands} = Curve.basis(points)
      kinds = Enum.map(commands, &elem(&1, 0))
      assert kinds == [:M, :L] ++ List.duplicate(:C, length(points) - 1) ++ [:L]
      {lx, ly} = List.last(points)
      assert List.last(commands) == {:L, lx, ly}
    end
  end

  test "natural is C1-continuous: control points mirror across every interior knot (D-19)" do
    %Path{commands: [{:M, _, _} | curves]} =
      Curve.natural([{0, 0}, {1, 1}, {2, 0}, {3, 3}, {4, 1}])

    curves
    |> Enum.chunk_every(2, 1, :discard)
    |> Enum.each(fn [{:C, _, _, x2, y2, x, y}, {:C, x1, y1, _, _, _, _}] ->
      assert_in_delta x - x2, x1 - x, 1.0e-9
      assert_in_delta y - y2, y1 - y, 1.0e-9
    end)
  end

  property "every curve over generated points answers a path and never raises" do
    check all(
            type <- member_of(Curve.types()),
            points <-
              list_of(tuple({float(min: -1.0e4, max: 1.0e4), float(min: -1.0e4, max: 1.0e4)}),
                max_length: 20
              ),
            tension <- float(min: -2.0, max: 2.0)
          ) do
      answer =
        Macaw.Frame.Test.Total.assert_total(&Curve.generate/3, [
          type,
          points,
          [tension: tension, alpha: abs(tension)]
        ])

      assert %Path{} = answer
    end
  end
end
