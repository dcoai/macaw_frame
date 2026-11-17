defmodule Macaw.Draw.Layout.ConventionsTest do
  # The conventions every layout shares (spec/08 §1): one door for options, vocabularies by
  # spelling, and output as columns.
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Macaw.Draw.IR.Path
  alias Macaw.Draw.Layout

  alias Macaw.Draw.Layout.{
    Chord,
    Cluster,
    Force,
    Gantt,
    Graph,
    Hexbin,
    Hierarchy,
    Layered,
    Pack,
    Partition,
    Radial,
    Sankey,
    Sequence,
    Swimlanes,
    Tree,
    Treemap
  }

  alias Macaw.Frame.Test.{Generators, Total}

  doctest Layout

  # Each layout with options: options every one of which is bad, the faults they answer,
  # and one option given by its string key with the value it reads as.
  defp layouts do
    [
      %{
        module: Tree,
        bad: [size: {-1, 2}, node_size: [0, 1], separation: fn _ -> 1 end],
        faults: [
          {[:node_size], {:type, :positive_size}},
          {[:separation], {:type, :function2}},
          {[:size], {:type, :size}}
        ],
        string: {"size", [4, 5], :size, {4, 5}}
      },
      %{
        module: Cluster,
        bad: %{size: :big, node_size: {1, -1}, separation: 2},
        faults: [
          {[:node_size], {:type, :positive_size}},
          {[:separation], {:type, :function2}},
          {[:size], {:type, :size}}
        ],
        string: {"node_size", {2, 3}, :node_size, {2, 3}}
      },
      %{
        module: Pack,
        bad: [size: "big", padding: -1, radius: fn _, _ -> 1 end],
        faults: [
          {[:padding], {:type, :padding}},
          {[:radius], {:type, :function1}},
          {[:size], {:type, :size}}
        ],
        string: {"padding", 2, :padding, 2}
      },
      %{
        module: Partition,
        bad: [size: {1}, padding: :wide, round: "yes"],
        faults: [
          {[:padding], {:type, :non_negative_number}},
          {[:round], {:type, :boolean}},
          {[:size], {:type, :size}}
        ],
        string: {"round", true, :round, true}
      },
      %{
        module: Treemap,
        bad: [
          size: nil,
          tile: "spiral",
          padding: -2,
          padding_top: -1,
          padding_right: :x,
          padding_bottom: "1",
          padding_left: [],
          padding_inner: -3,
          round: 1
        ],
        faults: [
          {[:padding], {:type, :non_negative_number}},
          {[:padding_bottom], {:type, :non_negative_number}},
          {[:padding_inner], {:type, :non_negative_number}},
          {[:padding_left], {:type, :non_negative_number}},
          {[:padding_right], {:type, :non_negative_number}},
          {[:padding_top], {:type, :non_negative_number}},
          {[:round], {:type, :boolean}},
          {[:size], {:type, :size}},
          {[:tile], {:unknown, :tile, "spiral"}}
        ],
        string: {"tile", "binary", :tile, :binary}
      },
      %{
        module: Chord,
        bad: [
          pad_angle: -0.1,
          sort_groups: 1,
          sort_subgroups: fn _ -> true end,
          sort_chords: "x",
          ring: 0
        ],
        faults: [
          {[:pad_angle], {:type, :non_negative_number}},
          {[:ring], {:type, :ring}},
          {[:sort_chords], {:type, :function2}},
          {[:sort_groups], {:type, :function2}},
          {[:sort_subgroups], {:type, :function2}}
        ],
        string: {"ring", 0.5, :ring, 0.5}
      },
      %{
        module: Sankey,
        bad: [
          size: [1, -1],
          node_width: -1,
          node_padding: nil,
          iterations: 2.5,
          node_align: :middle,
          link_sort: true
        ],
        faults: [
          {[:iterations], {:type, :non_negative_integer}},
          {[:link_sort], {:type, :function2}},
          {[:node_align], {:unknown, :node_align, :middle}},
          {[:node_padding], {:type, :non_negative_number}},
          {[:node_width], {:type, :non_negative_number}},
          {[:size], {:type, :size}}
        ],
        string: {"node_align", "center", :node_align, :center}
      },
      %{
        module: Force,
        bad: [
          nodes: :many,
          links: [{0, -1}],
          forces: [:center],
          alpha: "hot",
          alpha_min: -1,
          alpha_decay: 2,
          alpha_target: nil,
          velocity_decay: 1.5
        ],
        faults: [
          {[:alpha], {:type, :number}},
          {[:alpha_decay], {:type, :unit_interval}},
          {[:alpha_min], {:type, :non_negative_number}},
          {[:alpha_target], {:type, :number}},
          {[:forces, 0], {:type, :force}},
          {[:links, 0], {:type, :link}},
          {[:nodes], {:type, :nodes}},
          {[:velocity_decay], {:type, :unit_interval}}
        ],
        string: {"velocity_decay", 0.5, :velocity_decay, 0.5}
      },
      %{
        module: Layered,
        bad: [
          direction: :up,
          rank_sep: -1,
          node_sep: "x",
          edge_sep: nil,
          ranker: 3,
          crossing_passes: 0,
          align: "middle",
          rank_align: :top,
          routing: :curvy,
          margin: -2,
          simplex_pivots: 1.5
        ],
        faults: [
          {[:align], {:unknown, :align, "middle"}},
          {[:crossing_passes], {:type, :positive_integer}},
          {[:direction], {:unknown, :direction, :up}},
          {[:edge_sep], {:type, :non_negative_number}},
          {[:margin], {:type, :non_negative_number}},
          {[:node_sep], {:type, :non_negative_number}},
          {[:rank_align], {:unknown, :rank_align, :top}},
          {[:rank_sep], {:type, :non_negative_number}},
          {[:ranker], {:type, :spelling}},
          {[:routing], {:unknown, :routing, :curvy}},
          {[:simplex_pivots], {:type, :positive_integer}}
        ],
        string: {"routing", "orthogonal", :routing, :orthogonal}
      },
      %{
        module: Swimlanes,
        bad: [
          direction: :rl,
          lane_sep: -1,
          lane_pad: "x",
          lane_min: nil,
          header: -3,
          routing: "bent"
        ],
        faults: [
          {[:direction], {:unknown, :direction, :rl}},
          {[:header], {:type, :non_negative_number}},
          {[:lane_min], {:type, :non_negative_number}},
          {[:lane_pad], {:type, :non_negative_number}},
          {[:lane_sep], {:type, :non_negative_number}},
          {[:routing], {:unknown, :routing, "bent"}}
        ],
        string: {"direction", "tb", :direction, :tb}
      },
      %{
        module: Sequence,
        bad: [
          participant_sep: -1,
          message_sep: "x",
          label_pad: nil,
          self_width: -1,
          self_height: :x,
          activation_width: [],
          activation_offset: -5,
          fragment_pad: {},
          note_pad: -1,
          mirror: 1,
          margin: -1
        ],
        faults: [
          {[:activation_offset], {:type, :non_negative_number}},
          {[:activation_width], {:type, :non_negative_number}},
          {[:fragment_pad], {:type, :non_negative_number}},
          {[:label_pad], {:type, :non_negative_number}},
          {[:margin], {:type, :non_negative_number}},
          {[:message_sep], {:type, :non_negative_number}},
          {[:mirror], {:type, :boolean}},
          {[:note_pad], {:type, :non_negative_number}},
          {[:participant_sep], {:type, :non_negative_number}},
          {[:self_height], {:type, :non_negative_number}},
          {[:self_width], {:type, :non_negative_number}}
        ],
        string: {"mirror", true, :mirror, true}
      },
      %{
        module: Gantt,
        bad: [
          row_height: 0,
          row_pad: -1,
          section_header: "x",
          milestone_size: -1,
          elbow: nil,
          now: :later,
          excludes: [1, {1, 2}, {:a, 1}],
          ticks: 0
        ],
        faults: [
          {[:elbow], {:type, :non_negative_number}},
          {[:excludes, 0], {:type, :span}},
          {[:excludes, 2], {:type, :span}},
          {[:milestone_size], {:type, :non_negative_number}},
          {[:now], {:type, :instant}},
          {[:row_height], {:type, :positive_number}},
          {[:row_pad], {:type, :non_negative_number}},
          {[:section_header], {:type, :non_negative_number}},
          {[:ticks], {:type, :positive_number}}
        ],
        string: {"now", ~D[2026-01-01], :now, ~D[2026-01-01]}
      },
      %{
        module: Radial,
        bad: [
          layout: "x",
          radius: 0,
          inner_radius: -1,
          start_angle: "a",
          extent: 0,
          center: :c,
          separation: 1
        ],
        faults: [
          {[:center], {:type, :point}},
          {[:extent], {:type, :extent}},
          {[:inner_radius], {:type, :non_negative_number}},
          {[:layout], {:unknown, :layout, "x"}},
          {[:radius], {:type, :positive_number}},
          {[:separation], {:type, :function2}},
          {[:start_angle], {:type, :number}}
        ],
        string: {"center", [3, 4], :center, {3, 4}}
      }
    ]
  end

  # Each enumerated option: how a layout or a columns call takes it, its members, and what
  # the answer for a member is compared by.
  defp vocabularies do
    {:ok, root, []} = Hierarchy.stratify(~w(r a b), [nil, "r", "r"], [])
    {:ok, tree} = Tree.new(size: {10, 10})
    laid = Tree.generate(tree, root)

    [
      {:shape, Macaw.Draw.Layout.Links.shapes(), &Tree.columns(laid, :links, shape: &1)},
      {:orientation, Macaw.Draw.Layout.Links.orientations(),
       &Tree.columns(laid, :links, orientation: &1)},
      {:tile, Treemap.tiles(), &Treemap.new(tile: &1)},
      {:node_align, Sankey.alignments(), &Sankey.new(node_align: &1)},
      {:direction, Layered.directions(), &Layered.new(direction: &1)},
      {:ranker, Layered.rankers(), &Layered.new(ranker: &1)},
      {:align, Layered.aligns(), &Layered.new(align: &1)},
      {:rank_align, Layered.rank_aligns(), &Layered.new(rank_align: &1)},
      {:routing, Layered.routings(), &Layered.new(routing: &1)},
      {:direction, Swimlanes.directions(), &Swimlanes.new(direction: &1)},
      {:layout, Radial.layouts(), &Radial.new(layout: &1)},
      {:shape, Macaw.Draw.Layout.Links.shapes(), &radial_links(shape: &1)}
    ]
  end

  defp radial_links(opts) do
    {:ok, root, []} = Hierarchy.stratify(~w(r a b), [nil, "r", "r"], [])
    {:ok, radial} = Radial.new()
    Radial.columns(Radial.generate(radial, root), :links, opts)
  end

  # Every layout's columns over a fixture: the output name and the columns.
  defp outputs do
    {:ok, root, []} = Hierarchy.stratify(~w(r a b a1 a2), [nil, "r", "r", "a", "a"], [])
    root = Hierarchy.count(root)
    {:ok, tree} = Tree.new(size: {10, 10})
    {:ok, cluster} = Cluster.new(node_size: {2, 3})
    laid_tree = Tree.generate(tree, root)
    laid_cluster = Cluster.generate(cluster, root)
    {:ok, pack} = Pack.new(size: {10, 10}, padding: 1)
    {:ok, partition} = Partition.new(size: {10, 10})
    {:ok, treemap} = Treemap.new(size: {10, 10}, tile: :binary)
    {:ok, graph} = Graph.new(~w(a b c), ~w(b c a), [1, 2, 3], ~w(c b a z), 0)
    {:ok, chord} = Chord.new()
    {:ok, chords} = Chord.generate(chord, Chord.matrix(graph))
    {:ok, sankey} = Sankey.new()
    sankey = Sankey.compute(sankey, graph)
    {:ok, force} = Force.new(nodes: graph)
    force = Force.step(force, 2)
    {:ok, cells} = Hexbin.bin([{0, 0}, {nil, 1}, {30, 4}, {1, 1}], 5)

    [
      {"tree nodes", Tree.columns(laid_tree, :nodes, [])},
      {"tree links", Tree.columns(laid_tree, :links, [])},
      {"cluster nodes", Cluster.columns(laid_cluster, :nodes, [])},
      {"cluster links", Cluster.columns(laid_cluster, :links, orientation: :horizontal)},
      {"pack nodes", Pack.columns(Pack.generate(pack, root), :nodes, [])},
      {"pack links", Pack.columns(Pack.generate(pack, root), :links, [])},
      {"partition nodes", Partition.columns(Partition.generate(partition, root), :nodes, [])},
      {"treemap nodes", Treemap.columns(Treemap.generate(treemap, root), :nodes, [])},
      {"chord groups", Chord.columns(chords, :groups, radius: 10, graph: graph)},
      {"chord chords", Chord.columns(chords, :chords, radius: 10, center: {5, 5})},
      {"sankey nodes", Sankey.columns(sankey, :nodes)},
      {"sankey links", Sankey.columns(sankey, :links)},
      {"force nodes", Force.columns(force, :nodes)},
      {"force links", Force.columns(force, :links)},
      {"hexbin cells", Hexbin.columns(cells, :cells, 5)},
      {"hexbin points", Hexbin.columns(cells, :points, 5)}
    ] ++ second_cut_outputs(root, graph)
  end

  # The second cut's layouts over small fixtures, every output of each.
  defp second_cut_outputs(root, graph) do
    sizes = List.duplicate({20, 10}, length(graph.ids))
    {:ok, layered} = Layered.new(routing: :orthogonal)
    {:ok, drawn} = Layered.generate(layered, graph, sizes, labels: [{4, 4}, nil, nil])
    {:ok, swim} = Swimlanes.new()
    lanes = [%{id: "x", label: {10, 5}}, %{id: "y", label: {10, 5}}]

    {:ok, banded} =
      Swimlanes.generate(swim, graph, sizes, lanes, lane_of: ~w(x y x y))

    {:ok, sequence} = Sequence.new(mirror: true)

    {:ok, chat} =
      Sequence.generate(
        sequence,
        [%{id: "a", width: 20, height: 10}, %{id: "b", width: 20, height: 10}],
        [
          {:open, %{kind: "loop", label: {10, 5}}},
          {:message, %{from: "a", to: "b", activate: :target, label: {10, 5}}},
          {:note, %{left_of: "a", size: {10, 5}}},
          {:close, nil},
          {:destroy, "b"}
        ]
      )

    {:ok, gantt} = Gantt.new(now: 3, excludes: [{1, 2}])
    scale = Macaw.Draw.Scale.Linear.new() |> Macaw.Draw.Scale.Linear.domain!([0, 10])

    {:ok, plan} =
      Gantt.generate(
        gantt,
        [%{id: "a", row: 0, start: 0, end: 4}, %{id: "m", row: 1, after: ["a"], milestone: true}],
        scale
      )

    {:ok, radial} = Radial.new()
    laid = Radial.generate(radial, root)

    [
      {"layered nodes", Layered.columns(drawn, :nodes)},
      {"layered edges", Layered.columns(drawn, :edges)},
      {"swimlanes lanes", Swimlanes.columns(banded, :lanes)},
      {"swimlanes nodes", Swimlanes.columns(banded, :nodes)},
      {"swimlanes edges", Swimlanes.columns(banded, :edges)},
      {"radial nodes", Radial.columns(laid, :nodes)},
      {"radial links", Radial.columns(laid, :links, shape: :elbow)}
    ] ++
      for(
        output <- ~w(participants messages activations notes fragments destroys)a,
        do: {"sequence #{output}", Sequence.columns(chat, output)}
      ) ++
      for(
        output <- ~w(rows bars milestones dependencies grid shades sections now)a,
        do: {"gantt #{output}", Gantt.columns(plan, output)}
      )
  end

  # layouts-options-faults
  @tag verifies: [
         "spec/08-draw-layouts.md#layouts-options-faults",
         "spec/08-draw-layouts.md#layouts-pack-options",
         "spec/08-draw-layouts.md#layouts-treemap-options",
         "spec/08-draw-layouts.md#layouts-chord-options",
         "spec/08-draw-layouts.md#layouts-sankey-options",
         "spec/08-draw-layouts.md#layouts-layered-options",
         "spec/08-draw-layouts.md#layouts-sequence-options",
         "spec/08-draw-layouts.md#layouts-swimlanes-input",
         "spec/08-draw-layouts.md#layouts-gantt-options",
         "spec/08-draw-layouts.md#layouts-radial-options"
       ]
  test "for every layout, new/1 with every option bad answers every fault at once with its option path, an unknown key is :unknown_key, a string key is read by spelling, and no input reaches a raise",
    do: layouts_options_faults()

  defp layouts_options_faults do
    for %{module: module, bad: bad, faults: faults, string: {key, value, atom, read}} <- layouts() do
      assert module.new(bad) == {:error, faults}, inspect(module)

      assert module.new([{:wat, 1}, {"nope", 2}]) ==
               {:error, [{[:wat], :unknown_key}, {["nope"], :unknown_key}]}

      assert {:ok, layout} = module.new(%{key => value})
      assert Map.fetch!(layout, atom) == read
      assert {:ok, ^layout} = module.new([{atom, value}])
      assert {:ok, _} = module.new()
      assert module.new(42) == {:error, [{[], {:type, :options}}]}
    end

    check all(
            opts <- Generators.any(),
            entries <-
              StreamData.list_of(StreamData.tuple({Generators.any(), Generators.any()}),
                max_length: 4
              )
          ) do
      for %{module: module} <- layouts(), input <- [opts, entries, Map.new(entries)] do
        answer = Total.assert_total(&module.new/1, [input])
        assert match?({:ok, _}, answer) or match?({:error, [_ | _]}, answer)
      end
    end
  end

  # layouts-vocabulary-spelling
  @tag verifies: ["spec/08-draw-layouts.md#layouts-vocabulary-spelling"]
  @tag capture_log: true
  test "each enumerated option takes its atom or the string of its spelling, answers the same layout for both, and an unknown spelling is a fault naming the option, with no atom created",
    do: layouts_vocabulary_spelling()

  defp layouts_vocabulary_spelling do
    unheard = "layouts_never_an_atom_#{System.unique_integer([:positive])}"

    for {option, members, call} <- vocabularies() do
      for member <- members do
        assert call.(member) == call.(Atom.to_string(member)), "#{option} #{member}"
        refute match?({:error, _}, call.(member))
      end

      assert {:error, [{[^option], {:unknown, ^option, ^unheard}}]} = call.(unheard)
    end

    assert {:raised, %ArgumentError{}} = Total.answer(&String.to_existing_atom/1, [unheard])
    assert Layout.spell(unheard, [:a]) == :error
  end

  # layouts-columns-shape
  @tag verifies: ["spec/08-draw-layouts.md#layouts-columns-shape"]
  test "every columns function answers string-named lists of one length in output order, a \"row\" column of input rows or nil, and shapes as IR paths",
    do: layouts_columns_shape()

  defp layouts_columns_shape do
    for {name, columns} <- outputs() do
      assert is_map(columns), name
      assert Enum.all?(Map.keys(columns), &is_binary/1), name
      assert columns |> Map.values() |> Enum.map(&length/1) |> Enum.uniq() |> length() == 1, name
      assert Map.has_key?(columns, "row"), name
      assert Enum.all?(columns["row"], &(is_nil(&1) or (is_integer(&1) and &1 >= 0))), name

      if paths = columns["path"] do
        assert Enum.all?(paths, &match?(%Path{}, &1)), name
      end
    end
  end

  test "check/2 reads members, nil-or, either and custom checks, and refuses a malformed schema" do
    schema = [
      {:tile, :squarify, {:member, [:squarify, :slice]}},
      {:radius, nil, {:nil_or, {:function, 1}}},
      {:padding, 0, {:either, [:non_negative_number, {:function, 1}], :padding}},
      {:pair, nil,
       {:check, fn v -> if is_tuple(v), do: {:ok, v}, else: {:error, [{[0], :bad}]} end}}
    ]

    assert {:ok, %{tile: :slice, radius: nil, padding: 3, pair: {1}}} =
             Layout.check(%{"tile" => "slice", "padding" => 3, "pair" => {1}}, schema)

    assert Layout.check([tile: 3, padding: -1, pair: 1, radius: 2], schema) ==
             {:error,
              [
                {[:padding], {:type, :padding}},
                {[:pair, 0], :bad},
                {[:radius], {:type, :function1}},
                {[:tile], {:type, :spelling}}
              ]}

    assert Layout.check([], [:bad]) == {:error, [{[1], {:type, :schema}}]}
    assert Layout.check([1], schema) == {:error, [{[], {:type, :options}}]}
  end
end
