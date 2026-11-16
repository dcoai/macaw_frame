defmodule Macaw.Draw.Layout.PackTest do
  # Circle packing (spec/08 §4), adapted from visualize's
  # test/visualize/layout/pack_golden_test.exs. The golden test/support/golden/layouts/pack.txt
  # is visualize's test/support/pack_golden.txt as it is: a five-leaf hierarchy packed
  # with and without padding.
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Macaw.Draw.Layout.{Hierarchy, Pack}
  alias Macaw.Frame.Test.Golden

  doctest Pack

  defp hierarchy(data) do
    {:ok, root} = Hierarchy.new(data)
    Hierarchy.sum(root, &(&1.data[:value] || 0))
  end

  defp root do
    hierarchy(%{
      name: "root",
      children: [
        %{name: "A", value: 100},
        %{name: "B", value: 400},
        %{name: "C", children: [%{name: "C1", value: 50}, %{name: "C2", value: 150}]},
        %{name: "D", value: 64}
      ]
    })
  end

  defp pack!(opts) do
    {:ok, pack} = Pack.new(opts)
    pack
  end

  defp render do
    for {label, opts} <- [plain: [size: [400, 400]], padded: [size: [400, 400], padding: 3]] do
      opts
      |> pack!()
      |> Pack.generate(root())
      |> Hierarchy.descendants()
      |> Enum.map(&"#{label} #{&1.id} #{fmt(&1.x)} #{fmt(&1.y)} #{fmt(&1.r)}\n")
    end
  end

  defp fmt(x) when is_float(x), do: :erlang.float_to_binary(x, decimals: 9)
  defp fmt(x) when is_integer(x), do: fmt(x * 1.0)

  defp distance(a, b), do: :math.sqrt((a.x - b.x) * (a.x - b.x) + (a.y - b.y) * (a.y - b.y))

  defp assert_packed(root) do
    for node <- Hierarchy.descendants(root), node.children do
      for a <- node.children, b <- node.children, a.data != b.data, a.id < b.id do
        assert distance(a, b) >= a.r + b.r - 1.0e-6, "#{a.id} and #{b.id} overlap"
      end

      for c <- node.children do
        assert distance(c, node) + c.r <= node.r + 1.0e-6, "#{c.id} leaves #{node.id}"
      end
    end
  end

  # layouts-pack-golden
  @tag verifies: ["spec/08-draw-layouts.md#layouts-pack-golden"]
  test "pack matches visualize's five-leaf golden with and without padding, is the same on every run, clamps negative radii to 0, keeps padding as stated, and answers a zero root unscaled",
    do: layouts_pack_golden()

  defp layouts_pack_golden do
    Golden.assert("layouts/pack.txt", render())
    assert render() == render()

    # Negative radii clamp to 0, by value or by the radius function.
    negative =
      hierarchy(%{name: "r", children: [%{name: "a", value: -4}, %{name: "b", value: 9}]})

    laid = Pack.generate(pack!(size: {10, 10}), negative)
    assert hd(laid.children).r == 0
    by_fun = Pack.generate(pack!(size: {10, 10}, radius: fn _ -> -2 end), negative)
    assert by_fun.r == 0

    # The gap between tangent siblings is padding · r0 / r1 output units.
    unpadded = Pack.generate(pack!(size: [400, 400]), root())
    padded = Pack.generate(pack!(size: [400, 400], padding: 3), root())
    [a, b | _] = padded.children
    ratio = hd(unpadded.children).r / hd(padded.children).r
    assert_in_delta distance(a, b) - a.r - b.r, 3 / ratio, 1.0e-6
    assert_packed(Pack.generate(pack!(size: {400, 300}, padding: 3), root()))
    by_node = Pack.generate(pack!(size: [400, 400], padding: fn _ -> 3 end), root())
    assert by_node == padded

    # A zero root is answered unscaled, leaf positions unset.
    zero = hierarchy(%{name: "z", children: [%{name: "a"}]}) |> Hierarchy.sum(fn _ -> 0 end)
    assert %{x: 0, y: 0, r: 0} = laid_zero = Pack.generate(pack!([]), zero)
    assert hd(laid_zero.children).x == nil

    solo = Pack.generate(pack!([]), Hierarchy.sum(hierarchy(%{name: "s"}), fn _ -> 4 end))
    assert {solo.x, solo.y, solo.r} == {0.5, 0.5, 0.5}
  end

  test "siblings never overlap and stay inside their parent; the enclosing circle touches two children; a radius function sizes the leaves" do
    root = Pack.generate(pack!(size: [400, 300], padding: 3), root())
    assert_packed(root)
    assert {root.x, root.y, root.r} == {200.0, 150.0, 150.0}

    plain = Pack.generate(pack!(size: [400, 400]), root())
    touching = Enum.count(plain.children, &(abs(distance(&1, plain) + &1.r - plain.r) < 1.0e-6))
    assert touching >= 2

    two = hierarchy(%{name: "r", children: [%{name: "a"}, %{name: "b"}]})
    sized = Pack.generate(pack!(size: [100, 100], radius: fn _ -> 5 end), two)
    assert Enum.map(sized.children, & &1.r) == [25.0, 25.0]

    assert Pack.enclose([]) == {0, 0, 0}
    assert Pack.enclose([{1, 2, 3}]) == {1, 2, 3}
    assert Pack.enclose([:a]) == {:error, [{[], {:type, :circles}}]}
  end

  property "random sibling sets pack without overlap, inside the parent, deterministically" do
    check all(radii <- list_of(float(min: 0.5, max: 20.0), min_length: 1, max_length: 30)) do
      data = %{
        name: "r",
        children: Enum.with_index(radii, fn r, i -> %{name: "n#{i}", value: r * r} end)
      }

      root = hierarchy(data)
      pack = pack!(size: [200, 200], padding: 1)
      first = Pack.generate(pack, root)
      assert_packed(first)
      assert first == Pack.generate(pack, root)
    end
  end
end
