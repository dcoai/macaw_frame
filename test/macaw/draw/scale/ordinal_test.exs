defmodule Macaw.Draw.Scale.OrdinalTest do
  # The ordinal scale (spec/06 §9).
  use ExUnit.Case, async: true

  alias Macaw.Draw.Scale.Ordinal
  alias Macaw.Frame.Test.Work

  defp built(domain, range), do: Ordinal.new() |> Ordinal.domain(domain) |> Ordinal.range(range)

  defp work(n) do
    scale = built(Enum.to_list(1..n), [:a, :b, :c])
    # The last category, which a linear search reaches last.
    {count, _} = Work.gate(fn -> for _ <- 1..100, do: Ordinal.apply(scale, n) end)
    count
  end

  # scales-ordinal
  @tag verifies: ["spec/06-draw-scales.md#scales-ordinal-rule"]
  @tag :gate
  test "apply finds the first equal domain element and cycles the range; an absent value and an empty range give unknown; ticks are the domain; 1 finds 1.0; apply over a 1,000-category domain costs the reductions of one over 10",
    do: scales_ordinal()

  defp scales_ordinal do
    scale = built([:x, :y, :z, :w, :x], [1, 2, 3])
    assert Enum.map([:x, :y, :z, :w], &Ordinal.apply(scale, &1)) == [1, 2, 3, 1]
    assert Ordinal.apply(scale, :v) == nil
    assert scale |> Ordinal.unknown(:other) |> Ordinal.apply(:v) == :other
    assert Ordinal.apply(Ordinal.domain(Ordinal.new(), [:a]), :a) == nil

    assert Ordinal.new() |> Ordinal.domain([:a]) |> Ordinal.unknown(:none) |> Ordinal.apply(:a) ==
             :none

    assert Ordinal.ticks(scale, 3) == [:x, :y, :z, :w, :x]
    numbers = built([1.0, 2, -0.0], [:one, :two, :zero])
    assert Ordinal.apply(numbers, 1) == :one
    assert Ordinal.apply(numbers, 2.0) == :two
    assert Ordinal.apply(numbers, 0) == :zero
    assert Ordinal.invert(scale, 1) == nil
    assert Ordinal.bandwidth(scale) == 0

    small = work(10)
    large = work(1000)
    assert large <= small * 1.05, "1,000 categories: #{large}; 10: #{small}"
  end

  # scales-ordinal-spelling
  @tag verifies: ["spec/06-draw-scales.md#scales-ordinal-spelling"]
  test "over a domain of strings, an atom of the same name applies as the string does, and over a domain of atoms a string does; an exact match wins over a spelling match when both are in the domain; nil, true and false match only themselves",
    do: scales_ordinal_spelling()

  defp scales_ordinal_spelling do
    strings = built(["ok", "warn"], [:green, :amber])
    assert Ordinal.apply(strings, :ok) == :green
    assert Ordinal.apply(strings, :warn) == :amber

    atoms = built([:ok, :warn], [:green, :amber])
    assert Ordinal.apply(atoms, "ok") == :green

    both = built([:ok, "ok"], [:atom, :string])
    assert Ordinal.apply(both, "ok") == :string
    assert Ordinal.apply(both, :ok) == :atom

    special = built([nil, true, false], [:n, :t, :f])
    assert Ordinal.apply(special, nil) == :n
    assert Ordinal.apply(special, true) == :t
    assert Ordinal.apply(special, "nil") == nil
    assert Ordinal.apply(special, "true") == nil
    assert Ordinal.apply(built(["nil", "false"], [:a, :b]), nil) == nil
    assert Ordinal.apply(built(["nil", "false"], [:a, :b]), false) == nil
  end
end
