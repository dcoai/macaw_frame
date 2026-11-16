defmodule Macaw.Draw.Layout.ChordTest do
  # Chord groups, chords, their shapes and columns (spec/08 §7). The golden
  # test/support/golden/layouts/chord.txt was recorded from visualize's own
  # Visualize.Layout.Chord (main): generate/2 over d3's example matrix with a pad angle and
  # over a matrix whose first group spans more than π and whose last is a self-loop alone,
  # with arc_path/3 at radii 90 and 100 and ribbon_path/2 at 90, as visualize's path text.
  # Each IR path here is written in that text to compare.
  use ExUnit.Case, async: true

  alias Macaw.Draw.Layout.{Chord, Graph}
  alias Macaw.Frame.Test.Golden

  doctest Chord

  defp fixtures do
    [
      {"d3",
       [
         [11_975, 5871, 8916, 2868],
         [1951, 10_048, 2060, 6171],
         [8010, 16_145, 8090, 8045],
         [1013, 990, 940, 6907]
       ], 0.05},
      {"wide", [[50, 10, 0], [5, 0, 0], [0, 0, 7]], 0}
    ]
  end

  # A path as visualize's chord wrote it: every number by string interpolation.
  defp text(%{commands: commands}), do: Enum.map_join(commands, &command/1)

  defp command({:M, x, y}), do: "M#{x},#{y}"
  defp command({:L, x, y}), do: "L#{x},#{y}"
  defp command({:Q, x1, y1, x, y}), do: "Q#{x1},#{y1} #{x},#{y}"

  defp command({:A, rx, ry, rot, large, sweep, x, y}),
    do: "A#{rx},#{ry} #{rot} #{large},#{sweep} #{x},#{y}"

  defp command(:Z), do: "Z"

  defp render do
    for {name, matrix, pad} <- fixtures() do
      {:ok, chord} = Chord.new(pad_angle: pad)
      {:ok, %{groups: groups, chords: chords}} = Chord.generate(chord, matrix)

      Enum.map(groups, fn g ->
        "#{name} group #{g.index} #{g.start_angle} #{g.end_angle} #{g.value} #{text(Chord.arc_path(g, 90, 100))}\n"
      end) ++
        Enum.map(chords, fn c ->
          "#{name} chord #{c.source.index} #{c.source.start_angle} #{c.source.end_angle} #{c.source.value} " <>
            "#{c.target.index} #{c.target.start_angle} #{c.target.end_angle} #{c.target.value} #{text(Chord.ribbon_path(c, 90))}\n"
        end)
    end
  end

  # layouts-chord-generate-rule
  @tag verifies: ["spec/08-draw-layouts.md#layouts-chord-generate-rule"]
  test "groups span their row sums at k radians per unit with pad angles between, subgroups follow column or sort order, one chord per pair with any flow in row-major order, a self-loop when i == j, and a ragged or negative matrix is a fault",
    do: layouts_chord_generate_rule()

  defp layouts_chord_generate_rule do
    matrix = [[0, 2, 1], [3, 0, 0], [0, 0, 4]]
    {:ok, chord} = Chord.new(pad_angle: 0.1)
    {:ok, %{groups: groups, chords: chords}} = Chord.generate(chord, matrix)
    k = (2 * :math.pi() - 3 * 0.1) / 10

    assert Enum.map(groups, & &1.value) == [3, 3, 4]

    for {g, start} <- Enum.zip(groups, [0, 3 * k + 0.1, 6 * k + 0.2]) do
      assert_in_delta g.start_angle, start, 1.0e-12
      assert_in_delta g.end_angle - g.start_angle, g.value * k, 1.0e-12
    end

    # Row-major pairs i <= j with any flow: (0,1), (0,2), (2,2).
    assert Enum.map(chords, &{&1.source.index, &1.target.index}) == [{0, 1}, {0, 2}, {2, 2}]
    [c01, c02, c22] = chords
    assert {c01.source.value, c01.target.value} == {2, 3}
    assert {c02.source.value, c02.target.value} == {1, 0}
    assert c22.source == c22.target

    # Subgroups in column order: within group 0, entry 1 then entry 2.
    assert_in_delta c01.source.start_angle, 0, 1.0e-12
    assert_in_delta c02.source.start_angle, 2 * k, 1.0e-12

    # Sorted subgroups: descending values put entry 1 (2) before entry 2 (1) whatever the
    # column order; ascending puts entry 2 first.
    {:ok, ascending} = Chord.new(sort_subgroups: &(&1 < &2))
    {:ok, %{chords: [a01, a02, _]}} = Chord.generate(ascending, [[0, 2, 1], [3, 0, 0], [0, 0, 4]])
    assert a02.source.start_angle < a01.source.start_angle

    {:ok, by_value} = Chord.new(sort_groups: &(&1.value > &2.value))
    {:ok, %{groups: sorted}} = Chord.generate(by_value, matrix)
    # Row plus column sums: 3 + 3, 3 + 2, 4 + 5.
    assert Enum.map(sorted, & &1.index) == [2, 0, 1]

    {:ok, by_target} = Chord.new(sort_chords: &(&1.target.value >= &2.target.value))
    {:ok, %{chords: resorted}} = Chord.generate(by_target, matrix)
    assert hd(resorted).target.value == 4

    assert Chord.generate(chord, []) == {:ok, %{groups: [], chords: []}}
    assert Chord.generate(chord, [[1, 2], [3]]) == {:error, [{[:matrix, 1], {:length, 2}}]}

    assert Chord.generate(chord, [[1, -2], [:x, 0]]) ==
             {:error,
              [
                {[:matrix, 0, 1], {:type, :non_negative_number}},
                {[:matrix, 1, 0], {:type, :non_negative_number}}
              ]}

    {:ok, graph} = Graph.new(~w(a b a a), ~w(b a b c), [1, 2, 3, 4], nil, 0)
    assert Chord.matrix(graph) == [[0, 4, 4], [2, 0, 0], [0, 0, 0]]
    assert Chord.new(ring: 1.5) == {:error, [{[:ring], {:type, :ring}}]}
  end

  # layouts-chord-shapes-rule
  @tag verifies: ["spec/08-draw-layouts.md#layouts-chord-shapes-rule"]
  test "arc and ribbon paths match visualize's for every group and chord including a self-loop and a span over π; a ribbon's ends at ring times r lie on the group sector's inner arc at the group's angles whatever radius the columns are given, about one center",
    do: layouts_chord_shapes_rule()

  defp layouts_chord_shapes_rule do
    Golden.assert("layouts/chord.txt", render())

    {:ok, chord} = Chord.new()
    {:ok, graph} = Graph.new(~w(a b c), ~w(b c a), [5, 3, 2], ~w(a b c), 0)
    {:ok, result} = Chord.generate(chord, Chord.matrix(graph))
    center = {300, 200}

    for radius <- [50, 120] do
      groups = Chord.columns(result, :groups, radius: radius, center: center, graph: graph)
      chords = Chord.columns(result, :chords, radius: radius, center: center, graph: graph)
      assert groups["id"] == ~w(a b c)
      assert groups["row"] == [0, 1, 2]
      assert chords["source"] == ~w(a a b)
      assert chords["target"] == ~w(b c c)

      inner = 0.9 * radius

      starts =
        Map.new(Enum.zip(groups["index"], groups["path"]), fn {i, %{commands: [{:M, x, y} | _]}} ->
          {i, {x, y}}
        end)

      for {path, c} <- Enum.zip(chords["path"], result.chords) do
        [{:M, x, y} | _] = path.commands
        # On the inner circle about the center, at the source end's start angle.
        assert_in_delta :math.sqrt((x - 300) ** 2 + (y - 200) ** 2), inner, 1.0e-9
        assert_in_delta x, 300 + inner * :math.sin(c.source.start_angle), 1.0e-9
        # A source end that starts its group starts where the group's sector does.
        if c.source.start_angle == Enum.at(result.groups, c.source.index).start_angle do
          {gx, gy} = starts[c.source.index]
          assert_in_delta x, gx, 1.0e-9
          assert_in_delta y, gy, 1.0e-9
        end
      end
    end

    assert Chord.columns(result, :ribbons, []) ==
             {:error, [{[:output], {:unknown, :output, :ribbons}}]}
  end
end
