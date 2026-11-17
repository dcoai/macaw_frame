defmodule Macaw.Draw.UtilitiesTest do
  # Text measurement, polygons, random variates and units (spec/07 §20–§23), from
  # visualize's random_test.exs and units_test.exs.
  use ExUnit.Case, async: true
  use ExUnitProperties

  import Macaw.Draw.Units

  alias Macaw.Draw.{Polygon, Random, Text, Units}

  doctest Text
  doctest Polygon
  doctest Random
  doctest Units

  # shapes-text-estimate
  @tag verifies: [
         "spec/07-draw-shapes.md#shapes-text-estimate",
         "spec/07-draw-shapes.md#shapes-text"
       ]
  test "width is 0.6 × font size × the grapheme count, 59.4 for Wednesday at 11 and 0.0 for empty; capacity is its inverse, never negative; the legend, the label fit and the raster target all call this module and no other width estimate exists in Macaw.Draw or Macaw.Frame",
    do: shapes_text_estimate()

  defp shapes_text_estimate do
    assert Text.width("Wednesday", 11) == 59.4
    assert Text.width("", 11) == 0.0
    assert Text.em() == 0.6
    # Graphemes, not bytes or code points.
    assert Text.width("é👍🏽", 10) == 12.0

    check all(text <- string(:printable, max_length: 20), size <- integer(1..40)) do
      assert Text.width(text, size) == 0.6 * size * String.length(text)
      assert Text.capacity(Text.width(text, size) + 0.001, size) >= String.length(text)
    end

    assert Text.capacity(-5, 11) == 0
    assert Text.capacity(100, 0) == 0
    assert Text.capacity(100, -3) == 0
    assert Text.width(:label, 11) == {:error, [{[], {:type, :string}}]}

    # The one estimate: no other module under lib/ multiplies a length by 0.6 em per
    # character. The legend, the label fit and the raster target are built on this module
    # (macaw_frame#7, step 2); they arrive with it. A line multiplying a length, or a font
    # size by 0.6, is an estimate; a text form's column, counted in grapheme clusters
    # (spec/02 §11.3), and a diagram's line height are none.
    for file <- Path.wildcard("lib/**/*.ex"), file != "lib/macaw/draw/text.ex" do
      refute File.read!(file) =~
               ~r/^.*(String\.length\(.*\*|\*.*String\.length\(|font_size \* 0\.6|0\.6 \* font_size).*$/m,
             "#{file} estimates a width"
    end
  end

  @square [{0, 0}, {100, 0}, {100, 100}, {0, 100}]

  # shapes-polygon-rule
  @tag verifies: [
         "spec/07-draw-shapes.md#shapes-polygon-rule",
         "spec/07-draw-shapes.md#shapes-polygon"
       ]
  test "area is the signed shoelace area, zero below three points; centroid falls back for zero, one, two points and zero area; perimeter closes and path_length does not; contains? is even-odd; hull is counter-clockwise without collinear points or duplicates; bounds is nil for []",
    do: shapes_polygon_rule()

  defp shapes_polygon_rule do
    assert Polygon.area(@square) == 10_000.0
    assert Polygon.area(Enum.reverse(@square)) == -10_000.0
    assert Polygon.area([{0, 0}, {1, 1}]) == 0.0

    assert Polygon.centroid(@square) == {50.0, 50.0}
    assert Polygon.centroid([]) == {0.0, 0.0}
    assert Polygon.centroid([{3, 4}]) == {3, 4}
    assert Polygon.centroid([{0, 0}, {4, 2}]) == {2.0, 1.0}
    assert Polygon.centroid([{0, 0}, {1, 1}, {2, 2}]) == {1.0, 1.0}

    assert Polygon.perimeter(@square) == 400.0
    assert Polygon.perimeter([{0, 0}]) == 0.0
    assert Polygon.path_length(@square) == 300.0
    assert Polygon.path_length([{0, 0}, {3, 4}]) == 5.0

    assert Polygon.contains?(@square, {50, 50})
    refute Polygon.contains?(@square, {150, 50})
    # Even-odd: the hole of a self-overlapping star is outside.
    star = [{50, 0}, {79, 90}, {2, 35}, {98, 35}, {21, 90}]
    refute Polygon.contains?(star, {50, 50})
    assert Polygon.contains?(star, {50, 10})
    refute Polygon.contains?([{0, 0}, {1, 1}], {0, 0})

    points = [{0, 0}, {50, 50}, {100, 0}, {100, 100}, {0, 100}, {50, 0}, {0, 0}, {0, 50}]
    assert Polygon.hull(points) == [{0, 0}, {100, 0}, {100, 100}, {0, 100}]
    assert Polygon.hull([{1, 1}, {0, 0}]) == [{1, 1}, {0, 0}]
    assert Polygon.area(Polygon.hull(points)) > 0

    check all(
            points <-
              list_of(tuple({integer(-50..50), integer(-50..50)}), min_length: 3, max_length: 30)
          ) do
      hull = Polygon.hull(points)
      assert hull == Enum.uniq(hull)
      # Counter-clockwise and strictly convex: every turn is to the left.
      if length(hull) >= 3 do
        for [a, b, c] <- Enum.chunk_every(hull ++ Enum.take(hull, 2), 3, 1, :discard) do
          assert cross(a, b, c) > 0
        end
      end

      for p <- points, p not in hull, length(hull) >= 3, do: assert(inside_or_on?(hull, p))
    end

    assert Polygon.bounds([]) == nil
    assert Polygon.bounds([{1, 5}, {-2, 3}, {4, -1}]) == {-2, -1, 4, 5}
    assert Polygon.area([{0, 0}, :x]) == {:error, [{[1], {:type, :point}}]}
  end

  defp cross({x1, y1}, {x2, y2}, {x3, y3}), do: (x2 - x1) * (y3 - y1) - (y2 - y1) * (x3 - x1)

  defp inside_or_on?(hull, p) do
    hull
    |> Enum.zip(tl(hull) ++ [hd(hull)])
    |> Enum.all?(fn {a, b} -> cross(a, b, p) >= 0 end)
  end

  # visualize's Visualize.Random after seed/1, over the calling process's :rand state:
  # the oracle a seed's draws are held to, value for value.
  defmodule Visualize do
    @moduledoc false
    def seed(s), do: :rand.seed(:exsss, {s, s * 2, s * 3})
    def uniform(min \\ 0, max \\ 1), do: min + :rand.uniform() * (max - min)

    def normal(mean \\ 0, stddev \\ 1) do
      u1 = :rand.uniform()
      u2 = :rand.uniform()
      mean + :math.sqrt(-2 * :math.log(u1)) * :math.cos(2 * :math.pi() * u2) * stddev
    end

    def exponential(lambda), do: -:math.log(1 - :rand.uniform()) / lambda
    def pareto(alpha), do: 1 / :math.pow(1 - :rand.uniform(), 1 / alpha)
    def bernoulli(p), do: if(:rand.uniform() < p, do: 1, else: 0)
    def binomial(n, p), do: Enum.reduce(1..n//1, 0, fn _, acc -> acc + bernoulli(p) end)
    def geometric(p), do: trunc(:math.log(1 - :rand.uniform()) / :math.log(1 - p))
    def poisson(lambda), do: poisson_loop(:math.exp(-lambda), 1.0, 0)
    defp poisson_loop(l, p, k) when p > l, do: poisson_loop(l, p * :rand.uniform(), k + 1)
    defp poisson_loop(_l, _p, k), do: k

    def cauchy(location, scale),
      do: location + scale * :math.tan(:math.pi() * (:rand.uniform() - 0.5))

    def gamma(shape, scale \\ 1) do
      if shape < 1 do
        gamma(shape + 1, scale) * :math.pow(:rand.uniform(), 1 / shape)
      else
        d = shape - 1 / 3
        gamma_loop(d, 1 / :math.sqrt(9 * d)) * scale
      end
    end

    defp gamma_loop(d, c) do
      x = normal()
      v = 1 + c * x

      if v > 0 do
        v = v * v * v
        u = :rand.uniform()

        if u < 1 - 0.0331 * x * x * x * x or
             :math.log(u) < 0.5 * x * x + d * (1 - v + :math.log(v)),
           do: d * v,
           else: gamma_loop(d, c)
      else
        gamma_loop(d, c)
      end
    end

    def beta(a, b) do
      x = gamma(a)
      y = gamma(b)
      x / (x + y)
    end

    def weibull(shape, scale), do: scale * :math.pow(-:math.log(1 - :rand.uniform()), 1 / shape)
  end

  # Twenty draws of each distribution from one seed, by visualize's process-state module and
  # by Macaw.Draw.Random over an explicit state.
  defp twenty(seed, visualize, draw) do
    Visualize.seed(seed)
    expected = for _ <- 1..20, do: visualize.()

    {drawn, _state} =
      Enum.map_reduce(1..20, Random.new(seed), fn _i, state -> draw.(state) end)

    {expected, drawn}
  end

  # shapes-random-rule
  @tag verifies: [
         "spec/07-draw-shapes.md#shapes-random-rule",
         "spec/07-draw-shapes.md#shapes-random"
       ]
  test "a seed draws the same uniforms, normals, exponentials, Paretos, Bernoullis, binomials, geometrics, Poissons, gammas, betas, Weibulls and Cauchys as visualize's Random after seed/1, value for value; the same state gives the same draw; binomial of 0 trials is 0 and samples of 0 is []; an out-of-range parameter is a fault at its name; nothing reads or writes the process's :rand state",
    do: shapes_random_rule()

  defp shapes_random_rule do
    for seed <- [1, 42, 9001],
        {visualize, draw} <- [
          {fn -> Visualize.uniform(2, 5) end, &Random.uniform(2, 5, &1)},
          {fn -> Visualize.normal(1, 3) end, &Random.normal(1, 3, &1)},
          {fn -> Visualize.exponential(2) end, &Random.exponential(2, &1)},
          {fn -> Visualize.pareto(1.5) end, &Random.pareto(1.5, &1)},
          {fn -> Visualize.bernoulli(0.3) end, &Random.bernoulli(0.3, &1)},
          {fn -> Visualize.binomial(10, 0.4) end, &Random.binomial(10, 0.4, &1)},
          {fn -> Visualize.geometric(0.2) end, &Random.geometric(0.2, &1)},
          # visualize's loop answered the multiplications, one more than Knuth's count: the
          # same uniforms drawn, the value one less (its poisson(1) was never 0).
          {fn -> Visualize.poisson(4) - 1 end, &Random.poisson(4, &1)},
          {fn -> Visualize.gamma(2.5, 2) end, &Random.gamma(2.5, 2, &1)},
          {fn -> Visualize.gamma(0.5) end, &Random.gamma(0.5, &1)},
          {fn -> Visualize.beta(2, 3) end, &Random.beta(2, 3, &1)},
          {fn -> Visualize.weibull(1.5, 2) end, &Random.weibull(1.5, 2, &1)},
          {fn -> Visualize.cauchy(0, 1) end, &Random.cauchy(0, 1, &1)}
        ] do
      {expected, drawn} = twenty(seed, visualize, draw)
      assert drawn == expected
    end

    state = Random.new(7)
    assert Random.normal(state) == Random.normal(state)
    assert Random.binomial(0, 0.5, state) == {0, state}
    assert {ln, _} = Random.log_normal(0, 0.5, state)
    assert ln > 0
    assert Random.samples(&Random.uniform/1, 0, state) == {[], state}
    assert {[_, _, _], _} = Random.samples(&Random.uniform/1, 3, state)
    assert {0, _} = Random.poisson(0, state)
    assert {0, _} = Random.geometric(1, state)

    {shuffled, _} = Random.shuffle(Enum.to_list(1..20), state)
    assert Enum.sort(shuffled) == Enum.to_list(1..20)
    assert {[_, _], _} = Random.sample([1, 2, 3], 2, state)
    assert {[_, _, _], _} = Random.sample([1, 2, 3], 9, state)
    assert Random.pick([], state) == {nil, state}
    assert {{x, y}, _} = Random.in_circle(1, 1, 2, state)
    assert (x - 1) * (x - 1) + (y - 1) * (y - 1) <= 4
    assert {{_, _}, _} = Random.on_circle(state)
    assert {{rx, ry}, _} = Random.in_rect(0, 0, 10, 5, state)
    assert rx >= 0 and rx < 10 and ry >= 0 and ry < 5
    assert {k, _} = Random.uniform_int(3, 5, state)
    assert k in 3..5

    assert Random.normal(0, -1, state) == {:error, [{[:stddev], {:out_of_range, -1}}]}
    assert Random.bernoulli(1.5, state) == {:error, [{[:p], {:out_of_range, 1.5}}]}
    assert Random.uniform_int(5, 3, state) == {:error, [{[:max], {:out_of_range, 3}}]}
    assert Random.gamma(0, state) == {:error, [{[:shape], {:out_of_range, 0}}]}
    assert Random.geometric(0, state) == {:error, [{[:p], {:out_of_range, 0}}]}
    assert Random.binomial(-1, 0.5, state) == {:error, [{[:n], {:out_of_range, -1}}]}
    assert Random.exponential("one", state) == {:error, [{[:lambda], {:type, :number}}]}
    assert Random.uniform(:no_state) == {:error, [{[:state], {:type, :state}}]}

    # The process's own :rand state is neither read nor moved.
    :rand.seed(:exsss, {5, 10, 15})
    before = :rand.export_seed()
    _ = Random.samples(&Random.normal/1, 50, Random.new(3))
    assert :rand.export_seed() == before
  end

  # shapes-units-rule
  @tag verifies: [
         "spec/07-draw-shapes.md#shapes-units-rule",
         "spec/07-draw-shapes.md#shapes-units"
       ]
  test "pt(12) is 16 user units and mm(3) about 11.34; a number is itself; em and pct resolve against the context and are faults from to_px and from resolve without their measure; world lengths convert by the meter table; an unknown unit is a fault, never a raise",
    do: shapes_units_rule()

  defp shapes_units_rule do
    assert [px(1), pt(1), pc(1), inch(1), cm(1), mm(1), em(1), pct(1)] ==
             Enum.map(Units.units(), &{1, &1})

    assert Units.to_px(pt(12)) == {:ok, 16.0}
    assert {:ok, mm3} = Units.to_px(mm(3))
    assert_in_delta mm3, 11.34, 0.01
    assert Units.to_px(inch(1)) == {:ok, 96.0}
    assert Units.to_px(pc(1)) == {:ok, 16.0}
    assert Units.to_px(7) == {:ok, 7}
    assert Units.convert(1, :pc, :pt) == {:ok, 12.0}
    assert Units.convert(1, "in", "pt") == {:ok, 72.0}

    assert Units.resolve(em(2), %{em: 10}) == {:ok, 20.0}
    assert Units.resolve(pct(25), %{box: 40}) == {:ok, 10.0}
    assert Units.resolve(pt(3), %{}) == {:ok, 4.0}
    assert Units.resolve(5, %{}) == {:ok, 5}
    assert Units.resolve(em(1), %{}) == {:error, [{[], {:no_measure, :em}}]}
    assert Units.resolve(pct(1), %{em: 3}) == {:error, [{[], {:no_measure, :pct}}]}
    assert Units.to_px(em(1)) == {:error, [{[], {:relative, :em}}]}
    assert Units.to_px(pct(10)) == {:error, [{[], {:relative, :pct}}]}

    assert Units.unit?({1.5, :em})
    refute Units.unit?({1, :furlong})
    refute Units.unit?(12)

    assert Units.length_units() == [:mm, :cm, :m, :km, :in, :ft, :yd, :mi]
    assert Units.absolute_units() == [:px, :pt, :pc, :in, :cm, :mm]
    assert Units.resolve!(em(2), %{em: 3}) == 6.0
    assert Units.convert!(1, :pc, :pt) == 12.0
    assert Units.to_meters!(2, :km) == 2000
    assert Units.convert_length!(1, :m, :cm) == 100.0
    assert Units.to_meters(1, :in) == {:ok, 0.0254}
    assert Units.to_meters(1, "mi") == {:ok, 1609.344}
    assert {:ok, feet} = Units.convert_length(1, :mi, :ft)
    assert_in_delta feet, 5280, 1.0e-9

    assert Units.convert(1, :parsec, :furlong) ==
             {:error, [{[1], {:unknown, :unit, "parsec"}}, {[2], {:unknown, :unit, "furlong"}}]}

    assert Units.to_meters(1, :league) == {:error, [{[1], {:unknown, :unit, "league"}}]}
    assert Units.to_px({1, :furlong}) == {:error, [{[], {:unknown, :unit, "furlong"}}]}
    assert Units.to_px!(pt(12)) == 16.0
    assert %Macaw.Draw.Error{reason: [{[], {:relative, :em}}]} = catch_error(Units.to_px!(em(1)))
  end
end
