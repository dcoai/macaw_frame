defmodule Macaw.Draw.ContourTest do
  # Marching squares (spec/09 §11) and density contours (§12). The contours golden's rings
  # are visualize's own, recorded from its `Visualize.Contour` and `Contour.Density` over
  # the grids and points below (its contour golden's), each threshold's path written as
  # `IR.Path.to_string/1` writes it; regenerate with MACAW_FRAME_GOLDEN_WRITE=1 only when the
  # tracing changes on purpose.
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Macaw.Draw.Contour
  alias Macaw.Draw.Contour.Density
  alias Macaw.Draw.IR
  alias Macaw.Frame.Test.{Golden, Total}

  doctest Macaw.Draw.Contour
  doctest Macaw.Draw.Contour.Density

  @plateau [[0, 0, 0, 0], [0, 5, 5, 0], [0, 5, 10, 5], [0, 0, 5, 0]]

  # The grids of visualize's contour golden, its seeded draws included (test data, so the
  # seed is the test's own).
  defp grids do
    :rand.seed(:exsss, {1, 2, 3})

    [
      {"plateau list", 4, 4, @plateau, [2.5, 7.5]},
      {"plateau count", 4, 4, @plateau, 4},
      {"random ints", 6, 5, for(_ <- 1..5, do: for(_ <- 1..6, do: :rand.uniform(10) + 0.25)),
       [3, 5.5, 8]},
      {"random floats", 20, 15, for(_ <- 1..15, do: for(_ <- 1..20, do: :rand.uniform() * 10)),
       6},
      {"sin cos", 30, 30,
       for(
         y <- 0..29,
         do: for(x <- 0..29, do: :math.sin(x / 3) * :math.cos(y / 4) * 10 + rem(x * y, 7))
       ), 8}
    ]
  end

  defp points,
    do: for(i <- 1..40, do: {rem(i * 37, 150) + 10, rem(i * 53, 110) + 10, rem(i, 3) + 1})

  defp densities do
    for {w, h, bw, cs, th} <- [
          {160, 120, 10, 4, 5},
          {160, 120, 8, 5, [0.001, 0.003]},
          {80, 80, 5, 2, 3}
        ] do
      {:ok, d} = Density.new(size: {w, h}, bandwidth: bw, cell_size: cs, thresholds: th)
      {"density #{w}x#{h} bw#{bw} cs#{cs}", d}
    end
  end

  defp render do
    contours =
      for {name, w, h, grid, thresholds} <- grids(), smooth <- [true, false] do
        {:ok, contour} = Contour.new(size: {w, h}, thresholds: thresholds, smooth: smooth)
        label = "#{name} smooth=#{smooth}"
        nested = Contour.compute(contour, grid)
        flat = Contour.compute(contour, List.flatten(grid))

        [
          "#{label} flat=#{if flat == nested, do: "same", else: "DIFFERS"}",
          Enum.map(nested, &result_lines(label, &1)),
          Enum.map(
            Contour.paths(nested),
            &"#{label} path #{fmt(&1.value)} #{IR.Path.to_string(&1.path)}"
          )
        ]
      end

    {xs, ys, ws} = unzip3(points())

    densities =
      for {label, d} <- densities() do
        computed = Density.compute(d, xs, ys, ws)

        [
          Enum.map(computed, &result_lines(label, &1)),
          Enum.map(
            Density.paths(computed),
            &"#{label} path #{fmt(&1.value)} #{IR.Path.to_string(&1.path)}"
          )
        ]
      end

    header = [
      "# Marching squares and density contours over fixed grids and points (spec/09 §11-§12, visualize D-72):",
      "# the rings recorded from visualize's Visualize.Contour and Visualize.Contour.Density (visualize main, 2026-11-16),",
      "# each threshold's path written as Macaw.Draw.IR.Path.to_string/1 writes it."
    ]

    [header, contours, densities] |> List.flatten() |> Enum.join("\n") |> Kernel.<>("\n")
  end

  defp unzip3(triples) do
    {Enum.map(triples, &elem(&1, 0)), Enum.map(triples, &elem(&1, 1)),
     Enum.map(triples, &elem(&1, 2))}
  end

  defp result_lines(label, %{value: value, type: "MultiPolygon", coordinates: polygons}) do
    Enum.map(polygons, fn [ring] ->
      "#{label} #{fmt(value)} " <>
        Enum.map_join(ring, " ", fn [x, y] -> "#{fmt(x)},#{fmt(y)}" end)
    end)
  end

  defp fmt(x) when is_float(x), do: :erlang.float_to_binary(x, decimals: 6)
  defp fmt(x) when is_integer(x), do: Integer.to_string(x)

  # geo-contour-rule
  @tag verifies: [
         "spec/09-draw-geo.md#geo-contour-rule",
         "spec/09-draw-geo.md#geo-contour-input",
         "spec/09-draw-geo.md#geo-contour-output"
       ]
  test "thresholds by list or count, inside-at-or-above, the padded border closing edge regions, saddles as two segments, no crossing on a corner, rings closing exactly on their start with at least four points; a grid of the wrong length is a fault; nil cells read below every threshold; columns stretch rings over the plot; an empty slot answers no rows",
    do: contour_case()

  defp contour_case do
    Golden.assert("contours.txt", render())

    # A count: n values strictly inside the range.
    {:ok, c} = Contour.new(size: {4, 4}, thresholds: 4)
    assert Enum.map(Contour.compute(c, @plateau), & &1.value) == [2.0, 4.0, 6.0, 8.0]

    # Inside at or above; the border closes a region touching the edge.
    {:ok, edge} = Contour.new(thresholds: [5])
    [%{coordinates: [[ring]]}] = Contour.compute(edge, [[5, 5], [0, 0]])
    assert hd(ring) == List.last(ring) and length(ring) >= 4
    assert Enum.any?(ring, fn [_x, y] -> y == 0 end)

    # A saddle cell (case 10) emits two separate segments, top to right and bottom to left,
    # never one across it.
    {:ok, saddle} = Contour.new(thresholds: [5])

    [%{coordinates: [[ring]]}] =
      Contour.compute(saddle, [[0, 0, 0, 0], [0, 10, 0, 0], [0, 0, 10, 0], [0, 0, 0, 0]])

    steps = Enum.zip(ring, tl(ring))
    assert {[1.5, 1], [2, 1.5]} in steps and {[1.5, 2], [1, 1.5]} in steps
    refute {[1.5, 1], [1.5, 2]} in steps or {[1, 1.5], [2, 1.5]} in steps

    # A corner on the threshold puts its crossings a hair along each edge, never on it.
    [%{coordinates: polygons}] = Contour.compute(edge, [[0, 0, 0], [0, 5, 0], [0, 0, 0]])
    for [ring] <- polygons, [x, y] <- ring, do: refute({x, y} == {1, 1})

    for [ring] <-
          Enum.flat_map(
            Contour.compute(elem(Contour.new(thresholds: 6), 1), elem(Enum.at(grids(), 4), 3)),
            & &1.coordinates
          ),
        hd(ring) == List.last(ring),
        do: assert(length(ring) >= 4)

    # The wrong length is a fault; nil cells read below every threshold.
    {:ok, flat} = Contour.new(size: {3, 2}, thresholds: [3])
    assert {:error, [{[:grid], {:length, 6}}]} = Contour.compute(flat, [1, 2, 3])
    assert {:error, [{[:grid], {:length, 2}}]} = Contour.compute(flat, [[1, 2], [3]])

    assert Contour.compute(flat, [nil, 2, nil, 2, 2, 2]) ==
             Contour.compute(flat, [0, 2, 0, 2, 2, 2])

    assert Contour.compute(flat, [nil, nil, nil, nil, nil, nil]) == []
    assert Contour.compute(flat, []) == []

    # Paths close only closed rings; columns stretch them over the plot, closed.
    {:ok, plateau} = Contour.new(size: {4, 4}, thresholds: [2.5, 7.5])
    computed = Contour.compute(plateau, @plateau)

    assert [%{value: 2.5, path: %IR.Path{commands: [{:M, 0.5, 1} | _]}} | _] =
             Contour.paths(computed)

    columns = Contour.columns(computed, {300, 150}, {4, 4})
    assert columns["value"] == [2.5, 7.5]
    assert [%IR.Path{commands: [{:M, x, y} | _] = commands} | _] = columns["path"]
    assert {x, y} == {0.5 * 100, 1 * 50.0} and List.last(commands) == :Z
    assert Contour.columns([], {300, 150}, {4, 4}) == %{"value" => [], "path" => []}

    assert {:error, faults} = Contour.new(size: {0, 2}, thresholds: "x", smooth: 1, wat: 2)

    assert faults == [
             {[:size], {:type, :size}},
             {[:smooth], {:type, :boolean}},
             {[:thresholds], {:type, :thresholds}},
             {[:wat], :unknown_key}
           ]
  end

  # geo-contour-cost
  @tag verifies: ["spec/09-draw-geo.md#geo-contour-cost"]
  test "cost counts grow linearly with the grid: four times the cells under four times the reads and four and a half times the hops" do
    grid = fn n ->
      for y <- 0..(n - 1), x <- 0..(n - 1), do: :math.sin(x / 3) * :math.cos(y / 3) * 10
    end

    {:ok, small} = Contour.new(size: {40, 40}, thresholds: 6)
    {:ok, large} = Contour.new(size: {80, 80}, thresholds: 6)
    a = Contour.cost(small, grid.(40))
    b = Contour.cost(large, grid.(80))
    assert b.reads < 4 * a.reads
    assert b.hops < 4.5 * a.hops
    assert a.hops <= a.segments and b.hops <= b.segments
  end

  # geo-density-rule
  @tag verifies: [
         "spec/09-draw-geo.md#geo-density-rule",
         "spec/09-draw-geo.md#geo-density-options",
         "spec/09-draw-geo.md#geo-density-algorithm"
       ]
  test "density over a handful of points matches visualize's contours; nil coordinates are skipped and nil weights are 1; the surface is the same whatever the point order; rings are in pixels and closed",
    do: density_case()

  defp density_case do
    # visualize's contours: the golden's density lines.
    Golden.assert("contours.txt", render())

    {xs, ys, ws} = unzip3(points())
    {_label, d} = hd(densities())
    computed = Density.compute(d, xs, ys, ws)
    assert computed == Density.compute(d, xs ++ [nil, 5], ys ++ [7, nil], ws ++ [1, 1])

    assert Density.compute(d, xs, ys, nil) ==
             Density.compute(d, xs, ys, Enum.map(xs, fn _ -> nil end))

    reversed = Density.compute(d, Enum.reverse(xs), Enum.reverse(ys), Enum.reverse(ws))
    # The same surface to rounding: a float sum in another order differs in its last bits.
    for {a, b} <- Enum.zip(reversed, computed), do: assert(abs(a.value - b.value) < 1.0e-12)

    assert Enum.map(reversed, &length(&1.coordinates)) ==
             Enum.map(computed, &length(&1.coordinates))

    for {a, b} <- Enum.zip(reversed, computed),
        {[ra], [rb]} <- Enum.zip(a.coordinates, b.coordinates),
        {[x0, y0], [x1, y1]} <- Enum.zip(ra, rb),
        do: assert(abs(x0 - x1) < 1.0e-9 and abs(y0 - y1) < 1.0e-9)

    for %{coordinates: polygons} <- computed,
        [ring] <- polygons,
        [x, y] <- ring,
        do: assert(x >= 0 and x <= 160 and y >= 0 and y <= 120)

    columns = Density.columns(computed)
    assert length(columns["value"]) == Enum.sum(Enum.map(computed, &length(&1.coordinates)))
    assert Enum.all?(columns["path"], &(List.last(&1.commands) == :Z))
    assert {:error, [{[2], {:length, 40}}]} = Density.compute(d, xs, [1], nil)

    assert {:error,
            [
              {[:bandwidth], {:type, :positive_number}},
              {[:cell_size], {:type, :positive_integer}}
            ]} =
             Density.new(%{"cell_size" => 0, "bandwidth" => -1})
  end

  property "contours and density answer values over generated grids and points" do
    check all(
            w <- integer(1..6),
            h <- integer(1..6),
            cells <-
              list_of(
                one_of([
                  constant(nil),
                  float(min: -10.0, max: 10.0),
                  integer(-5..5),
                  constant("x")
                ]),
                length: w * h
              ),
            thresholds <-
              one_of([integer(1..4), list_of(float(min: -10.0, max: 10.0), max_length: 3)]),
            xs <- list_of(one_of([constant(nil), float(min: -50.0, max: 150.0)]), max_length: 6),
            max_runs: 150
          ) do
      {:ok, c} = Contour.new(size: {w, h}, thresholds: thresholds)
      result = Total.assert_total(&Contour.compute/2, [c, cells])
      Total.assert_total(&Contour.paths/1, [result])
      Total.assert_total(&Contour.cost/2, [c, cells])
      Total.assert_total(&Contour.columns/3, [result, {100, 100}, {w, h}])

      {:ok, d} = Density.new(size: {100, 80}, cell_size: 5, bandwidth: 6, thresholds: thresholds)
      Total.assert_total(&Density.compute/4, [d, xs, Enum.reverse(xs), nil])
    end
  end
end
