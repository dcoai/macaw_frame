defmodule Macaw.Draw.Geo.OptionsTest do
  # Options and faults across the geo modules (spec/09 §1): each `new` checks every option
  # at once, reads string keys and enumerated values by spelling, and makes no atom.
  use ExUnit.Case, async: true

  alias Macaw.Draw.Contour
  alias Macaw.Draw.Contour.Density
  alias Macaw.Draw.Geo.{Circle, Graticule, Path, Projection, Tiles, Viewport}
  alias Macaw.Frame.Test.Total

  # Each module's constructor, good options as a string-keyed map, and bad options with
  # the faults they answer.
  defp constructors do
    [
      {&Projection.new(:mercator, &1), %{"scale" => 300, "rotate" => [10, 0], "precision" => 0},
       [scale: -1, rotate: :x, wat: 1],
       [
         {[:rotate], {:type, :rotation}},
         {[:scale], {:type, :positive_number}},
         {[:wat], :unknown_key}
       ]},
      {&Path.new/1, %{"point_radius" => 2}, [projection: 1, point_radius: -1],
       [{[:point_radius], {:type, :non_negative_number}}, {[:projection], {:type, :projection}}]},
      {&Circle.polygon/1, %{"center" => [10, 20], "radius" => 5}, [center: :x, precision: -1],
       [{[:center], {:type, :pair}}, {[:precision], {:type, :non_negative_number}}]},
      {&Graticule.new/1, %{"step" => [5, 5], "precision" => 1},
       [extent: [[1, 1], [0, 0]], precision: 0],
       [{[:extent], :inverted}, {[:precision], {:type, :positive_number}}]},
      {&Contour.new/1, %{"size" => [3, 3], "thresholds" => 4, "smooth" => false},
       [size: {0, 1}, smooth: "no"], [{[:size], {:type, :size}}, {[:smooth], {:type, :boolean}}]},
      {&Density.new/1, %{"size" => [100, 50], "cell_size" => 2},
       [size: nil, bandwidth: 0, thresholds: [:a]],
       [
         {[:bandwidth], {:type, :positive_number}},
         {[:size], {:type, :positive_pair}},
         {[:thresholds], {:type, :thresholds}}
       ]}
    ]
  end

  # geo-options-faults
  @tag verifies: ["spec/09-draw-geo.md#geo-options-faults", "spec/09-draw-geo.md#geo-conventions"]
  test "every geo module's new answers every option fault at once with its path, reads string keys and enumerated values by spelling, makes no atom, and no data input raises",
    do: options_case()

  defp options_case do
    for {new, good, bad, faults} <- constructors() do
      # Built first, so the module is loaded and its option atoms exist to be looked up.
      assert {:ok, built} = new.(good)
      atom_keys = Map.new(good, fn {k, v} -> {String.to_existing_atom(k), v} end)
      assert {:ok, ^built} = new.(atom_keys)
      assert new.(bad) == {:error, faults}

      assert {:error, [{["no_such_option_" <> _], :unknown_key}]} =
               new.(%{"no_such_option_x9q" => 1})

      assert {:error, [{[], {:type, :options}}]} = new.(:not_options)
    end

    # Enumerated values by spelling, an unknown spelling a fault naming the option.
    {:ok, p} = Projection.new("orthographic", %{"clip_angle" => nil})
    assert p.type == :orthographic and p.clip_angle == nil

    assert Projection.new("not_a_projection_zq7") ==
             {:error, [{[:type], {:unknown, :projection, "not_a_projection_zq7"}}]}

    # No atom is made from document text: names are read through Macaw.Layers.Vocabulary,
    # and no geo or contour module converts a string to an atom.
    makers = ~r/String\.to_(existing_)?atom|binary_to_(existing_)?atom|List\.to_(existing_)?atom/

    offenders =
      for path <-
            Elixir.Path.wildcard("lib/macaw/draw/{geo,contour}/**/*.ex") ++
              ["lib/macaw/draw/contour.ex"],
          {line, n} <- Enum.with_index(File.stream!(path), 1),
          line =~ makers,
          do: "#{path}:#{n}"

    assert offenders == []
    assert {:error, [{["fresh_key_wq4"], :unknown_key}]} = Contour.new(%{"fresh_key_wq4" => 1})

    # No data input raises: bad data has a defined result.
    {:ok, merc} = Projection.new()

    for {fun, args} <- [
          {&Projection.project/3, [merc, 1.0e300, -1.0e300]},
          {&Projection.invert/3, [merc, 1.0e300, 7.0e12]},
          {&Path.path/2,
           [%Path{projection: merc}, %{"type" => "Polygon", "coordinates" => [[[1, "x"]]]}]},
          {&Path.project_points/3, [merc, [nil, "a", 1], [1, 2, nil]]},
          {&Tiles.cover/3, [merc, {1.0e9, 1.0e9}, []]},
          {&Viewport.box/3, [merc, {0, 0}, []]},
          {&Contour.compute/2, [elem(Contour.new(thresholds: 3), 1), [[nil, "x"], [1, 2]]]},
          {&Density.compute/4, [elem(Density.new(), 1), [nil, 1.0e9], [3, nil], [nil, "w"]]}
        ],
        do: Total.assert_total(fun, args)
  end
end
