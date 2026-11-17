defmodule Macaw.Draw.Layout.TotalityTest do
  # Errors are values for the layouts (spec/08 §1.1, spec/06 §1.2): every public function
  # of every Macaw.Draw.Layout module, given a term of the wrong type in each argument
  # position, answers {:error, faults} with a type fault at that position and never
  # raises; and over generated hierarchies and graphs, cyclic, rootless and dangling, the
  # layouts answer a value or faults, never a raise (spec/08 §17's "raising on data").
  use ExUnit.Case, async: true
  use ExUnitProperties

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
    Links,
    Pack,
    Partition,
    Radial,
    Sankey,
    Sequence,
    Swimlanes,
    Tree,
    Treemap
  }

  alias Macaw.Draw.Scale.Linear

  alias Macaw.Draw.Layout.Force.Forces
  alias Macaw.Frame.Test.{Generators, Total}

  # Each public function with a valid argument list and, per position, `{valid, {kind,
  # path}}`: a term of another kind is a fault at `path`; `{valid, :any}` takes every term.
  defp table do
    {:ok, root, []} = Hierarchy.stratify(~w(r a b), [nil, "r", "r"], [])
    {:ok, tree} = Tree.new()
    {:ok, cluster} = Cluster.new()
    {:ok, pack} = Pack.new()
    {:ok, partition} = Partition.new()
    {:ok, treemap} = Treemap.new()
    {:ok, graph} = Graph.new(["a"], ["b"], [1], nil, 0)
    {:ok, chord} = Chord.new()
    {:ok, result} = Chord.generate(chord, [[0, 1], [1, 0]])
    [group | _] = result.groups
    [a_chord | _] = result.chords
    {:ok, sankey} = Sankey.new()
    laid_sankey = Sankey.compute(sankey, graph)
    {:ok, sim} = Force.new(nodes: graph)
    laid = Tree.generate(tree, root)
    schema = [{:a, 0, :number}]
    {:ok, layered} = Layered.new()
    {:ok, drawn} = Layered.generate(layered, graph, [{1, 1}, {1, 1}], [])
    {:ok, swimlanes} = Swimlanes.new()
    lanes = [%{id: "l", label: {1, 1}}]

    {:ok, banded} =
      Swimlanes.generate(swimlanes, graph, [{1, 1}, {1, 1}], lanes, lane_of: ~w(l l))

    {:ok, sequence} = Sequence.new()
    {:ok, chat} = Sequence.generate(sequence, [], [])
    {:ok, gantt} = Gantt.new()
    scale = Linear.new()
    {:ok, plan} = Gantt.generate(gantt, [], scale)
    {:ok, radial} = Radial.new()
    rooted = Radial.generate(radial, root)

    [
      {Layout, :check, [{[], {:options, []}}, {schema, {:list, [1]}}]},
      {Layout, :spell, [{:a, :any}, {[:a], {:list, [1]}}]},
      {Layout, :columns, [{[], {:list, []}}, {[], {:list, [1]}}]},
      {Graph, :new,
       [
         {["a"], {:list, []}},
         {["b"], {:list, [1]}},
         {nil, {:list_or_nil, [2]}},
         {nil, {:list_or_nil, [3]}},
         {1, {:number, [4]}}
       ]},
      {Hierarchy, :stratify, [{["r"], {:list, []}}, {[nil], {:list, [1]}}, {[], {:list, [2]}}]},
      {Hierarchy, :new, [{%{}, {:map, []}}]},
      {Hierarchy, :new, [{%{}, {:map, []}}, {[], {:options, [1]}}]},
      {Hierarchy, :sum, [{root, {:node, []}}, {fn _ -> 1 end, {:function1, [1]}}]},
      {Hierarchy, :count, [{root, {:node, []}}]},
      {Hierarchy, :sort, [{root, {:node, []}}, {fn _, _ -> true end, {:function2, [1]}}]},
      {Hierarchy, :copy, [{root, {:node, []}}]},
      {Hierarchy, :copy, [{root, {:node, []}}, {nil, {:function1_or_nil, [1]}}]},
      {Hierarchy, :each, [{root, {:node, []}}, {fn _ -> 1 end, {:function1, [1]}}]},
      {Hierarchy, :each_after, [{root, {:node, []}}, {fn _ -> 1 end, {:function1, [1]}}]},
      {Hierarchy, :descendants, [{root, {:node, []}}]},
      {Hierarchy, :ancestors, [{root, {:node, []}}]},
      {Hierarchy, :leaves, [{root, {:node, []}}]},
      {Hierarchy, :links, [{root, {:node, []}}]},
      {Hierarchy, :path, [{root, {:node, []}}, {root, {:node, [1]}}]},
      {Tree, :new, [{[], {:options, []}}]},
      {Tree, :generate, [{tree, {:struct, []}}, {root, {:node, [1]}}]},
      {Tree, :columns, [{laid, {:node, []}}, {:nodes, {:spelling, [1]}}, {[], {:options, [2]}}]},
      {Cluster, :new, [{[], {:options, []}}]},
      {Cluster, :generate, [{cluster, {:struct, []}}, {root, {:node, [1]}}]},
      {Cluster, :columns,
       [{laid, {:node, []}}, {:nodes, {:spelling, [1]}}, {[], {:options, [2]}}]},
      {Pack, :new, [{[], {:options, []}}]},
      {Pack, :generate, [{pack, {:struct, []}}, {root, {:node, [1]}}]},
      {Pack, :columns, [{laid, {:node, []}}, {:nodes, {:spelling, [1]}}, {[], {:options, [2]}}]},
      {Pack, :enclose, [{[], {:list, []}}]},
      {Partition, :new, [{[], {:options, []}}]},
      {Partition, :generate, [{partition, {:struct, []}}, {root, {:node, [1]}}]},
      {Partition, :columns,
       [{laid, {:node, []}}, {:nodes, {:spelling, [1]}}, {[], {:options, [2]}}]},
      {Treemap, :new, [{[], {:options, []}}]},
      {Treemap, :generate, [{treemap, {:struct, []}}, {root, {:node, [1]}}]},
      {Treemap, :columns,
       [{laid, {:node, []}}, {:nodes, {:spelling, [1]}}, {[], {:options, [2]}}]},
      {Chord, :new, [{[], {:options, []}}]},
      {Chord, :matrix, [{graph, {:graph, []}}]},
      {Chord, :generate, [{chord, {:struct, []}}, {[], {:list, [1]}}]},
      {Chord, :arc_path, [{group, {:arc, []}}, {1, {:number, [1]}}, {2, {:number, [2]}}]},
      {Chord, :ribbon_path, [{a_chord, {:chord, []}}, {1, {:number, [1]}}]},
      {Chord, :columns,
       [{result, {:result, []}}, {:groups, {:spelling, [1]}}, {[], {:list, [2]}}]},
      {Sankey, :new, [{[], {:options, []}}]},
      {Sankey, :compute, [{sankey, {:struct, []}}, {graph, {:graph, [1]}}]},
      {Sankey, :cyclic?, [{laid_sankey, {:struct, []}}]},
      {Sankey, :nodes_by_layer, [{laid_sankey, {:struct, []}}]},
      {Sankey, :link_path, [{hd(laid_sankey.links), {:link, []}}]},
      {Sankey, :columns, [{laid_sankey, {:struct, []}}, {:nodes, {:spelling, [1]}}]},
      {Force, :new, [{[], {:options, []}}]},
      {Force, :step, [{sim, {:struct, []}}, {1, {:non_negative_integer, [1]}}]},
      {Force, :run, [{sim, {:struct, []}}]},
      {Force, :run, [{sim, {:struct, []}}, {3, {:non_negative_integer, [1]}}]},
      {Force, :running?, [{sim, {:struct, []}}]},
      {Force, :tick_interval, [{sim, {:struct, []}}]},
      {Force, :reheat, [{sim, {:struct, []}}, {0.5, {:number, [1]}}]},
      {Force, :target, [{sim, {:struct, []}}, {0.5, {:number, [1]}}]},
      {Force, :pin,
       [{sim, {:struct, []}}, {"a", :any}, {1, {:number, [2]}}, {2, {:number, [3]}}]},
      {Force, :unpin, [{sim, {:struct, []}}, {"a", :any}]},
      {Force, :nodes, [{sim, {:struct, []}}]},
      {Force, :columns, [{sim, {:struct, []}}, {:nodes, {:spelling, [1]}}]},
      {Force, :warm, [{sim, {:struct, []}}, {graph, {:graph, [1]}}, {[], {:list, [2]}}]},
      {Force, :rescale, [{sim, {:struct, []}}, {{1, 1}, {:point, [1]}}, {{2, 2}, {:point, [2]}}]},
      {Forces, :apply,
       [
         {:center, {:spelling, []}},
         {sim.nodes, {:list, [1]}},
         {[], {:list, [2]}},
         {1, {:number, [3]}},
         {[], {:options, [4]}}
       ]},
      {Hexbin, :bin, [{[], {:list, []}}, {1, {:positive_number, [:radius]}}]},
      {Hexbin, :hexagon, [{0, {:number, []}}, {0, {:number, [1]}}, {1, {:number, [2]}}]},
      {Hexbin, :columns, [{[], {:list, []}}, {:cells, {:spelling, [1]}}, {1, {:number, [2]}}]},
      {Links, :path,
       [
         {:curve, {:spelling, []}},
         {:vertical, {:spelling, [1]}},
         {{0, 0}, {:point, [2]}},
         {{1, 1}, {:point, [3]}}
       ]},
      {Links, :radial,
       [
         {:curve, {:spelling, []}},
         {{0, 0}, {:point, [1]}},
         {{1, 1}, {:point, [2]}},
         {{0, 0}, {:point, [3]}}
       ]},
      {Layered, :new, [{[], {:options, []}}]},
      {Layered, :generate,
       [
         {layered, {:struct, []}},
         {graph, {:graph, [1]}},
         {[{1, 1}, {1, 1}], {:list, [2]}},
         {[], {:options, [3]}}
       ]},
      {Layered, :columns, [{drawn, {:result, []}}, {:nodes, {:spelling, [1]}}]},
      {Swimlanes, :new, [{[], {:options, []}}]},
      {Swimlanes, :generate,
       [
         {swimlanes, {:struct, []}},
         {graph, {:graph, [1]}},
         {[{1, 1}, {1, 1}], {:list, [2]}},
         {lanes, {:list, [3]}},
         {[lane_of: ~w(l l)], {:options, [4]}}
       ]},
      {Swimlanes, :columns, [{banded, {:result, []}}, {:lanes, {:spelling, [1]}}]},
      {Sequence, :new, [{[], {:options, []}}]},
      {Sequence, :generate, [{sequence, {:struct, []}}, {[], {:list, [1]}}, {[], {:list, [2]}}]},
      {Sequence, :columns, [{chat, {:result, []}}, {:messages, {:spelling, [1]}}]},
      {Gantt, :new, [{[], {:options, []}}]},
      {Gantt, :generate, [{gantt, {:struct, []}}, {[], {:list, [1]}}, {scale, {:scale, [2]}}]},
      {Gantt, :columns, [{plan, {:result, []}}, {:bars, {:spelling, [1]}}]},
      {Radial, :new, [{[], {:options, []}}]},
      {Radial, :separation, [{root, {:node, []}}, {root, {:node, [1]}}]},
      {Radial, :generate, [{radial, {:struct, []}}, {root, {:node, [1]}}]},
      {Radial, :columns, [{rooted, {:node, []}}, {:nodes, {:spelling, [1]}}]},
      {Radial, :columns,
       [{rooted, {:node, []}}, {:links, {:spelling, [1]}}, {[], {:options, [2]}}]}
    ]
  end

  defp wrong(:list), do: StreamData.filter(Generators.any(), &(not is_list(&1)))

  defp wrong(:list_or_nil),
    do: StreamData.filter(Generators.any(), &(not (is_list(&1) or is_nil(&1))))

  defp wrong(:map), do: StreamData.filter(Generators.any(), &(not is_map(&1)))

  defp wrong(:non_negative_integer),
    do: StreamData.filter(Generators.any(), &(not (is_integer(&1) and &1 >= 0)))

  defp wrong(:positive_number),
    do: StreamData.filter(Generators.any(), &(not (is_number(&1) and &1 > 0)))

  defp wrong(:number), do: StreamData.filter(Generators.any(), &(not is_number(&1)))

  defp wrong(:options),
    do: StreamData.filter(Generators.any(), &(not (is_list(&1) or is_map(&1))))

  defp wrong(:node), do: Generators.any()
  defp wrong(:graph), do: Generators.any()
  defp wrong(:result), do: StreamData.filter(Generators.any(), &(not is_map(&1)))
  defp wrong(:link), do: StreamData.filter(Generators.any(), &(not is_map(&1)))

  defp wrong(:arc),
    do: StreamData.filter(Generators.any(), &(not match?(%{start_angle: _, end_angle: _}, &1)))

  defp wrong(:chord),
    do: StreamData.filter(Generators.any(), &(not match?(%{source: _, target: _}, &1)))

  defp wrong(:struct), do: Generators.any()
  defp wrong(:scale), do: Generators.any()
  defp wrong(:function1), do: StreamData.filter(Generators.any(), &(not is_function(&1, 1)))

  defp wrong(:function1_or_nil),
    do: StreamData.filter(Generators.any(), &(not (is_nil(&1) or is_function(&1, 1))))

  defp wrong(:function2), do: StreamData.filter(Generators.any(), &(not is_function(&1, 2)))

  defp wrong(:spelling),
    do: StreamData.filter(Generators.any(), &(not (is_atom(&1) or is_binary(&1))))

  defp wrong(:point),
    do:
      StreamData.filter(
        Generators.any(),
        &(not match?({x, y} when is_number(x) and is_number(y), &1))
      )

  defp layout_modules do
    {:ok, modules} = :application.get_key(:macaw_frame, :modules)
    Enum.filter(modules, &String.starts_with?(inspect(&1), "Macaw.Draw.Layout"))
  end

  defp documented?(module, fun, arity) do
    case Code.fetch_docs(module) do
      {:docs_v1, _, _, _, :hidden, _, _docs} ->
        false

      {:docs_v1, _, _, _, _, _, docs} ->
        Enum.any?(docs, fn
          {{:function, ^fun, ^arity}, _, _, doc, _} -> doc != :hidden
          _ -> false
        end)

      _ ->
        false
    end
  end

  test "the table holds every public function of every Macaw.Draw.Layout module" do
    listed = MapSet.new(table(), fn {m, f, args} -> {m, f, length(args)} end)

    missing =
      for module <- layout_modules(),
          {fun, arity} <- module.__info__(:functions),
          arity > 0,
          not String.ends_with?(Atom.to_string(fun), "!"),
          not String.starts_with?(Atom.to_string(fun), "_"),
          documented?(module, fun, arity),
          not MapSet.member?(listed, {module, fun, arity}),
          do: {module, fun, arity}

    assert missing == []
  end

  # A function-list section, and a section holding a layout's subsections, is verified by
  # the property that drives every function it holds.
  @tag verifies: [
         "spec/08-draw-layouts.md#layouts-conventions",
         "spec/08-draw-layouts.md#layouts-hierarchy",
         "spec/08-draw-layouts.md#layouts-hierarchy-functions",
         "spec/08-draw-layouts.md#layouts-tree",
         "spec/08-draw-layouts.md#layouts-pack",
         "spec/08-draw-layouts.md#layouts-treemap",
         "spec/08-draw-layouts.md#layouts-chord",
         "spec/08-draw-layouts.md#layouts-sankey",
         "spec/08-draw-layouts.md#layouts-force",
         "spec/08-draw-layouts.md#layouts-layered",
         "spec/08-draw-layouts.md#layouts-sequence",
         "spec/08-draw-layouts.md#layouts-swimlanes",
         "spec/08-draw-layouts.md#layouts-gantt",
         "spec/08-draw-layouts.md#layouts-radial"
       ]
  test "every public layout function given a term of the wrong type in any position answers a type fault at that position" do
    positions =
      for {module, fun, args} <- table(),
          {{_valid, type}, position} <- Enum.with_index(args),
          type != :any,
          do: {module, fun, args, position, type}

    check all(
            {module, fun, args, position, {kind, path}} <- StreamData.member_of(positions),
            term <- StreamData.resize(wrong(kind), 12),
            max_runs: 1_000
          ) do
      call = List.replace_at(Enum.map(args, &elem(&1, 0)), position, term)
      answer = Total.assert_total(Function.capture(module, fun, length(call)), call)

      assert {:error, faults} = answer,
             "#{inspect(module)}.#{fun} #{inspect(call)}: #{inspect(answer)}"

      assert Enum.any?(faults, &match?({^path, _}, &1)),
             "#{inspect(module)}.#{fun}: #{inspect(faults)}"
    end
  end

  # Ids and parents over a few names, so rows collide, loop and dangle: cyclic, rootless
  # and dangling hierarchies.
  defp rows do
    names = StreamData.member_of([nil, "", "a", "b", "c", "d", 1, 2])

    gen all(pairs <- StreamData.list_of(StreamData.tuple({names, names}), max_length: 12)) do
      Enum.unzip(pairs)
    end
  end

  # Links over a few names, with values that are numbers, nil or not numbers, and nodes
  # that may lack an endpoint: dangling and cyclic graphs.
  defp links do
    names = StreamData.member_of(["a", "b", "c", "d", 1])

    values =
      StreamData.one_of([StreamData.constant(nil), Generators.number(), StreamData.constant("x")])

    gen all(
          triples <- StreamData.list_of(StreamData.tuple({names, names, values}), max_length: 10),
          nodes <-
            StreamData.one_of([
              StreamData.constant(nil),
              StreamData.list_of(names, max_length: 5)
            ])
        ) do
      {sources, targets, values} =
        Enum.reduce(triples, {[], [], []}, fn {s, t, v}, {ss, ts, vs} ->
          {[s | ss], [t | ts], [v | vs]}
        end)

      {Enum.reverse(sources), Enum.reverse(targets), Enum.reverse(values), nodes}
    end
  end

  # The hierarchical layouts over one generated root: each answers its columns.
  defp hierarchy_layouts(root) do
    {:ok, tree} = Tree.new(size: {100, 50})
    {:ok, cluster} = Cluster.new(node_size: {3, 4})

    {:ok, pack} = Pack.new(size: {100, 50}, padding: 2)
    {:ok, partition} = Partition.new(size: {100, 50}, padding: 1, round: true)

    treemaps =
      for tile <- Treemap.tiles() do
        {:ok, treemap} = Treemap.new(size: {100, 50}, tile: tile, padding: 1, padding_inner: 2)
        fn -> Treemap.columns(Treemap.generate(treemap, root), :nodes, []) end
      end

    [
      fn -> Tree.columns(Tree.generate(tree, root), :links, []) end,
      fn -> Cluster.columns(Cluster.generate(cluster, root), :nodes, []) end,
      fn -> Pack.columns(Pack.generate(pack, root), :links, []) end,
      fn -> Pack.columns(Pack.generate(pack, Hierarchy.count(root)), :nodes, []) end,
      fn -> Partition.columns(Partition.generate(partition, root), :nodes, []) end,
      fn ->
        {:ok, radial} = Radial.new(layout: :cluster, extent: 3, inner_radius: 0.5)
        Radial.columns(Radial.generate(radial, root), :links, shape: :elbow)
      end
    ] ++ treemaps
  end

  # The network layouts over one generated graph.
  defp graph_layouts(graph) do
    {:ok, chord} = Chord.new(pad_angle: 0.01)
    {:ok, sankey} = Sankey.new(size: {100, 50})

    [
      fn ->
        case Chord.generate(chord, Chord.matrix(graph)) do
          {:ok, result} -> Chord.columns(result, :chords, radius: 10, graph: graph)
          {:error, faults} -> {:error, faults}
        end
      end,
      fn -> Sankey.columns(Sankey.compute(sankey, graph), :links) end,
      fn ->
        {:ok, sim} = Force.new(nodes: graph, forces: [{:collision, radius: 3}, {:link, []}])
        Force.columns(Force.step(sim, 3), :links)
      end
    ] ++
      for routing <- Layered.routings(), direction <- [:tb, :rl] do
        fn -> diagram(graph, routing, direction) end
      end
  end

  # A layered and a swimlane drawing of a generated graph, with labels on every other
  # edge and lanes alternating, answering their columns.
  defp diagram(graph, routing, direction) do
    n = length(graph.ids)
    m = length(graph.links)
    sizes = for i <- 0..(n - 1)//1, do: {rem(i, 3) * 10, rem(i, 2) * 8}
    labels = for i <- 0..(m - 1)//1, do: if(rem(i, 2) == 0, do: {6, 4})
    {:ok, layered} = Layered.new(routing: routing, direction: direction, simplex_pivots: 5)

    with {:ok, drawn} <- Layered.generate(layered, graph, sizes, labels: labels),
         {:ok, swim} <- Swimlanes.new(routing: routing),
         lanes = [%{id: 0, label: {5, 5}}, %{id: 1, label: {5, 5}}],
         lane_of = for(i <- 0..(n - 1)//1, do: rem(i, 2)),
         {:ok, banded} <- Swimlanes.generate(swim, graph, sizes, lanes, lane_of: lane_of) do
      {Layered.columns(drawn, :edges), Swimlanes.columns(banded, :edges)}
    end
  end

  test "over generated hierarchies and graphs, cyclic, rootless and dangling, every layout answers a value or faults and never raises" do
    check all({ids, parents} <- rows(), {sources, targets, values, nodes} <- links()) do
      case Total.assert_total(&Hierarchy.stratify/3, [ids, parents, []]) do
        {:ok, root, unreached} ->
          assert unreached == Enum.sort(unreached)
          assert length(Hierarchy.descendants(root)) + length(unreached) == length(ids)
          root = Hierarchy.sum(root, & &1.data)

          for layout <- hierarchy_layouts(root) do
            assert is_map(Total.assert_total(layout, []))
          end

        {:error, [_ | _]} ->
          :ok
      end

      case Total.assert_total(&Graph.new/5, [sources, targets, values, nodes, 0]) do
        {:ok, graph} ->
          for layout <- graph_layouts(graph), do: Total.assert_total(layout, [])

        {:error, [_ | _]} ->
          :ok
      end
    end
  end
end
