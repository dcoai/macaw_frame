defmodule Macaw.Draw.Shape.LineAreaTest do
  # Lines and areas (spec/07 §1–§4), from visualize's line_area_test.exs.
  use ExUnit.Case, async: false

  alias Macaw.Draw.IR.Path
  alias Macaw.Draw.Shape
  alias Macaw.Draw.Shape.{Area, Curve, Line}

  doctest Line
  doctest Area
  doctest Shape

  @data [{0, 0}, {10, 5}, {20, 2}, {30, 8}, {40, 3}, {50, 6}]

  # shapes-defined-runs
  @tag verifies: [
         "spec/07-draw-shapes.md#shapes-defined-runs",
         "spec/07-draw-shapes.md#shapes-accessors"
       ]
  test "a falsy defined, a nil and a non-number coordinate each break a line and an area into runs drawn as separate subpaths and rings in data order; a run of one point draws nothing; with no predicate and numeric coordinates the data are one run",
    do: shapes_defined_runs()

  defp shapes_defined_runs do
    falsy = Line.defined(Line.new(), fn {x, _} -> if x != 20, do: true, else: nil end)
    assert Line.generate(falsy, @data) == "M0,0L10,5M30,8L40,3L50,6"

    with_nil = List.replace_at(@data, 2, {20, nil})
    with_text = List.replace_at(@data, 2, {"20", 2})
    assert Line.generate(Line.new(), with_nil) == "M0,0L10,5M30,8L40,3L50,6"
    assert Line.generate(Line.new(), with_text) == "M0,0L10,5M30,8L40,3L50,6"

    rings = "M0,0L10,5L10,0L0,0ZM30,8L40,3L50,6L50,0L40,0L30,0Z"
    assert Area.generate(Area.defined(Area.new(), fn {x, _} -> x != 20 end), @data) == rings
    assert Area.generate(Area.new(), with_nil) == rings
    assert Area.generate(Area.new(), with_text) == rings

    # Data 2 and 4 undefined: runs [0, 1], [3], [5]; only the first draws.
    gaps = fn {x, _} -> x not in [20, 40] end
    assert Line.generate(Line.defined(Line.new(), gaps), @data) == "M0,0L10,5"
    assert Area.generate(Area.defined(Area.new(), gaps), @data) == "M0,0L10,5L10,0L0,0Z"

    # Each run goes through the curve.
    {:ok, stepped} = Line.curve(Line.defined(Line.new(), &(elem(&1, 0) != 20)), :step_after)
    assert Line.generate(stepped, @data) == "M0,0H10V5M30,8H40V3H50V6"

    assert Line.generate(Line.new(), @data) == "M0,0L10,5L20,2L30,8L40,3L50,6"
    assert Line.generate(Line.new(), [%{}, :atom, {1}]) == ""
  end

  # shapes-line-rule
  @tag verifies: [
         "spec/07-draw-shapes.md#shapes-line-rule",
         "spec/07-draw-shapes.md#shapes-generate"
       ]
  test "a line draws each defined run through its curve as its own subpath; tuple data need no accessors; a constant accessor draws a level line; no run of two points is the empty path",
    do: shapes_line_rule()

  defp shapes_line_rule do
    {:ok, natural} = Line.curve(Line.defined(Line.new(), &(elem(&1, 0) != 20)), "natural")

    assert Line.generate_path(natural, @data).commands ==
             Curve.generate(:natural, Enum.take(@data, 2)).commands ++
               Curve.generate(:natural, Enum.drop(@data, 3)).commands

    assert Line.generate(Line.new(), [{0, 1}, {10, 2}]) == "M0,1L10,2"
    assert Line.new() |> Line.x(5) |> Line.generate(@data) |> String.starts_with?("M5,0L5,5")
    assert Shape.line() |> Shape.y(7) |> Shape.generate([{0, 1}, {10, 2}]) == "M0,7L10,7"

    sparse = Line.defined(Line.new(), fn {x, _} -> rem(x, 20) == 0 end)
    assert Line.generate_path(sparse, @data) == Path.new()
    assert Line.generate_path(Line.new(), [{1, 2}]) == Path.new()
    assert Line.generate(Line.new(), []) == ""

    # generate/2 is generate_path/2 written by IR.Path.to_string/1.
    assert Line.generate(natural, @data) == Path.to_string(Line.generate_path(natural, @data))

    # Fields read either spelling through Macaw.Data.Table.get/2.
    rows = [%{"t" => 1, "v" => 10}, %{"t" => 2, "v" => 20}]
    assert Line.new() |> Line.x(:t) |> Line.y("v") |> Line.generate(rows) == "M1,10L2,20"
    assert Line.generate_path(Line.new(), %{}) == {:error, [{[], {:type, :list}}]}
    assert Line.x(Line.new(), [:no]) == {:error, [{[], {:type, :accessor}}]}
  end

  # shapes-area-rule
  @tag verifies: ["spec/07-draw-shapes.md#shapes-area-rule"]
  test "an area closes each defined run as a ring of its top edge forward and bottom edge reversed through one curve; y/2 alone makes it zero-height; a run of one point draws nothing",
    do: shapes_area_rule()

  defp shapes_area_rule do
    {:ok, area} = Area.curve(Area.new(), :monotone_x)
    %Path{commands: commands} = Area.generate_path(area, @data)
    top = Curve.generate(:monotone_x, @data).commands

    [{:M, bx, by} | bottom] =
      Curve.generate(:monotone_x, Enum.reverse(for {x, _} <- @data, do: {x, 0})).commands

    assert commands == top ++ [{:L, bx, by} | bottom] ++ [:Z]

    flat = Area.y(Area.new(), 3)
    assert Area.generate(flat, [{0, 1}, {10, 2}]) == "M0,3L10,3L10,3L0,3Z"

    banded = Area.new() |> Area.y0(fn {_, y} -> y - 1 end) |> Area.x1(fn {x, _} -> x + 1 end)
    assert Area.generate(banded, [{0, 5}, {10, 6}]) == "M1,5L11,6L10,5L0,4Z"

    assert Area.generate_path(Area.new(), [{1, 2}]) == Path.new()
    assert Area.generate(Area.new(), []) == ""
  end

  # A cut at x = 25 by each command's end point: the settled part those at or left of it.
  defp cut(commands) do
    Enum.split_with(commands, fn
      :Z -> true
      command -> elem(command, tuple_size(command) - 2) <= 25
    end)
  end

  defp run, do: for({x, y} <- @data, do: {{x, y + 10}, {x, y}})

  # shapes-area-parts
  @tag verifies: ["spec/07-draw-shapes.md#shapes-area-parts"]
  test "parts/3 with a cut that keeps everything settled equals runs_path/2 and an empty provisional path; with a cut crossing both edges, the two rings close along the boundary and the settled ring's commands are the whole curve's up to the crossing; a run whose edges are wholly provisional is one provisional ring; a run crossing on one edge only stays settled",
    do: shapes_area_parts()

  defp shapes_area_parts do
    {:ok, area} = Area.curve(Area.new(), :basis)
    whole = Area.runs_path(area, [run()])

    assert Area.parts(area, [run()], &{&1, []}) == {whole, Path.new()}
    assert Area.parts(area, [run()], &{[], &1}) == {Path.new(), whole}

    {settled, provisional} = Area.parts(area, [run()], &cut/1)
    {tops, _bottoms} = Enum.unzip(run())
    top = Curve.generate(:basis, tops).commands
    {top_head, _tail} = cut(top)
    assert Enum.take(settled.commands, length(top_head)) == top_head
    assert List.last(settled.commands) == :Z
    assert List.last(provisional.commands) == :Z
    assert settled != whole and provisional != Path.new()

    # Only the top crosses: the bottom is kept whole, so the ring stays settled.
    one_edge = fn commands ->
      if commands == top, do: cut(commands), else: {commands, []}
    end

    assert Area.parts(area, [run()], one_edge) == {whole, Path.new()}
  end

  # shapes-runs-path
  @tag verifies: ["spec/07-draw-shapes.md#shapes-runs-path"]
  test "Line.runs_path/2 and Area.runs_path/2 over runs of point tuples equal generate_path/2 over data whose defined runs map to the same points, for every curve type; an empty run list is the empty path",
    do: shapes_runs_path()

  defp shapes_runs_path do
    data = [{0, 4}, {10, 5}, {20, nil}, {30, 8}, {40, 3}, {50, 6}, {60, 1}]
    runs = [[{0, 4}, {10, 5}], [{30, 8}, {40, 3}, {50, 6}, {60, 1}]]
    pairs = Enum.map(runs, fn run -> for {x, y} <- run, do: {{x, y}, {x, 0}} end)

    for type <- Curve.types() do
      {:ok, line} = Line.curve(Line.new(), type)
      {:ok, area} = Area.curve(Area.new(), type)
      assert Line.runs_path(line, runs) == Line.generate_path(line, data)
      assert Area.runs_path(area, pairs) == Area.generate_path(area, data)
      assert Line.runs_path(line, []) == Path.new()
      assert Area.runs_path(area, []) == Path.new()
    end

    assert Line.runs_path(Line.new(), [[{0, :x}]]) == {:error, [{[1, 0, 0], {:type, :point}}]}
    assert Area.runs_path(Area.new(), :none) == {:error, [{[1], {:type, :list}}]}
  end

  # shapes-points-from-columns
  @tag verifies: [
         "spec/07-draw-shapes.md#shapes-points-from-columns",
         "spec/07-draw-shapes.md#shapes-data"
       ]
  test "a line, an area and a band built from point tuples of mapped packed columns equal the same shapes built through field accessors over the equivalent rows; a trace of a layer drawing them shows no call to Macaw.Data.Table.get/2",
    do: shapes_points_from_columns()

  defp shapes_points_from_columns do
    scale = Macaw.Draw.Scale.new!(:linear, domain: [0, 100], range: [0, 500])
    xs = [0, 25, 50, 75, 100]
    ys = [3.0, 7.5, 1.25, 9.0, 4.0]
    rows = Enum.zip_with(xs, ys, &%{"x" => &1, "y" => &2})
    map = &Macaw.Draw.Scale.apply(scale, &1)
    tuples = Enum.zip_with(xs, ys, &{map.(&1), &2})

    by_field = fn shape, set_x, set_y ->
      shape |> set_x.(fn d -> map.(Macaw.Data.Table.get(d, :x)) end) |> set_y.(:y)
    end

    line = by_field.(Line.new(), &Line.x/2, &Line.y/2)
    area = by_field.(Area.new(), &Area.x/2, &Area.y1/2)

    {from_tuples, calls} =
      traced(fn -> {Line.generate(Line.new(), tuples), Area.generate(Area.new(), tuples)} end)

    assert from_tuples == {Line.generate(line, rows), Area.generate(area, rows)}
    assert calls == 0
  end

  # The calls to Macaw.Data.Table.get/2 that `fun` makes, counted by a call trace of this
  # process.
  defp traced(fun) do
    :erlang.trace_pattern({Macaw.Data.Table, :get, 2}, true, [:local])
    :erlang.trace(self(), true, [:call])
    result = fun.()
    :erlang.trace(self(), false, [:call])
    :erlang.trace_pattern({Macaw.Data.Table, :get, 2}, false, [:local])
    {result, drain(0)}
  end

  defp drain(n) do
    receive do
      {:trace, _pid, :call, {Macaw.Data.Table, :get, _args}} -> drain(n + 1)
    after
      0 -> n
    end
  end

  # shapes-facade
  @tag verifies: ["spec/07-draw-shapes.md#shapes-facade"]
  test "the facade constructs and dispatches every line, area and stack setting, and a generator lacking a setting answers a type fault naming those that have it" do
    assert Shape.line() == Line.new()
    assert Shape.area() == Area.new()
    assert Shape.x0(Shape.line(), 1) == {:error, [{[], {:type, [:area]}}]}
    assert Shape.keys(Shape.line(), [:a]) == {:error, [{[], {:type, [:stack]}}]}
    assert {:ok, %Line{curve: :basis}} = Shape.curve(Shape.line(), "basis")
    assert {:error, [{[], {:unknown, :curve, "nope"}}]} = Shape.curve(Shape.area(), :nope)
    assert Shape.generate_path(Shape.stack()) == {:error, [{[], {:type, [:line, :area]}}]}
    assert Shape.generate(Shape.line()) == {:error, [{[], {:type, :list}}]}
  end
end
