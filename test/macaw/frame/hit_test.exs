defmodule Macaw.Frame.HitTest do
  # Hit-testing (spec/03 §4): keys, the hit index and the client inversion attributes.
  use ExUnit.Case, async: true

  alias Macaw.Data.Table
  alias Macaw.Draw.IR.{Element, Path, Transform}
  alias Macaw.Frame.Hit

  defp keyed(frame, layer, children) do
    children = Enum.with_index(children, fn el, i -> Hit.key_row(el, i) end)
    Element.group(children) |> Hit.key_layer(frame, layer)
  end

  # coords-hit-keys-rule
  @tag verifies: ["spec/03-coordinates.md#coords-hit-keys-rule"]
  test "every element drawn from a row carries frame, layer and row keys; resolving a key answers the typed row of the realized rows, never the attribute text; a stale key answers none and emits nothing",
    do: coords_hit_keys_rule()

  defp coords_hit_keys_rule do
    group = keyed("main", 1, [Element.rect(0, 0, 1, 1), Element.rect(1, 0, 1, 1)])
    assert group.attrs == %{"data-frame" => "main", "data-layer" => "1"}
    assert Enum.map(group.children, & &1.attrs["data-row"]) == ["0", "1"]

    t = ~U[2026-01-01 10:00:00Z]

    table =
      Table.new!([
        {"t", :time, [t, t]},
        {"v", :number, [1, 2.5]},
        {"host", :category, ["a", "b"]}
      ])

    rows = %{{"main", 1} => table}

    assert Hit.resolve(rows, %{"frame" => "main", "layer" => "1", "row" => "1"}) ==
             {:ok, %{"t" => t, "v" => 2.5, "host" => "b"}}

    # A stale key: a row, a layer or a frame the value no longer holds, or unreadable text.
    for key <- [
          %{"frame" => "main", "layer" => "1", "row" => "9"},
          %{"frame" => "main", "layer" => "0", "row" => "0"},
          %{"frame" => "old", "layer" => "1", "row" => "0"},
          %{"frame" => "main", "layer" => "1", "row" => "1.0"},
          %{"frame" => "main", "layer" => "x", "row" => "-1"},
          %{}
        ],
        do: assert(Hit.resolve(rows, key) == :none, inspect(key))

    assert {:error, _} = Hit.key_row(Element.rect(0, 0, 1, 1), -1)
    assert {:error, _} = Hit.key_layer(group, :main, 0)
  end

  # coords-hit-index-rule
  @tag verifies: ["spec/03-coordinates.md#coords-hit-index-rule"]
  test "the hit index lists exactly the keyed elements of the scene in drawing order with their shapes in frame units, composed through transforms, rectangles and discs grown by half the stroke; a bent, projected and laid-out scene index the same way; the topmost holding item wins",
    do: coords_hit_index_rule()

  defp coords_hit_index_rule do
    rect = Element.rect(10, 20, 30, 40, %{stroke: "black", stroke_width: 2})
    disc = Element.new(:circle, attrs: %{cx: 5, cy: 5, r: 4})

    path =
      Element.path(Path.from_commands([{:M, 0, 0}, {:L, 10, 0}, {:L, 10, 10}, :Z]), %{
        fill: :none,
        stroke: "red",
        stroke_width: 3
      })

    unkeyed = Element.rect(0, 0, 999, 999)

    scene =
      Element.group(
        [
          unkeyed,
          keyed("main", 0, [rect, disc]),
          %{keyed("main", 1, [path]) | transform: Transform.translate(100, 50)}
        ],
        transform: Transform.translate(40, 20)
      )

    assert Hit.index(scene) == [
             %{frame: "main", layer: 0, items: [[0, "r", 49, 39, 32, 42], [1, "c", 45, 25, 4.0]]},
             %{
               frame: "main",
               layer: 1,
               items: [
                 [0, "p", 138.5, 68.5, 13, 13, "M0,0L10,0L10,10Z", [1, 0, 0, 1, 140, 70], 0, 3]
               ]
             }
           ]

    # The same builder serves any model: a bent sector, a projected path, a laid-out node
    # are elements in plot pixels by now, indexed alike.
    sector =
      Element.path(
        Path.from_commands([{:M, 0, -10}, {:A, 10, 10, 0, 0, 1, 10, 0}, {:L, 0, 0}, :Z])
      )

    assert [%{items: [[0, "p", -10.0, -20.0, 30.0, 30.0 | _]]}] =
             Hit.index(keyed("polar", 0, [sector]))

    # The topmost item holding the point wins: the last layer, its last item.
    over = keyed("main", 2, [Element.rect(0, 0, 100, 100), Element.rect(40, 40, 10, 10)])
    index = Hit.index(Element.group([keyed("main", 0, [Element.rect(0, 0, 100, 100)]), over]))
    assert Hit.topmost(index, {45, 45}) == {2, 1}
    assert Hit.topmost(index, {5, 5}) == {2, 0}
    assert Hit.topmost(index, {500, 5}) == :none
    assert Hit.json(Element.group([])) == "[]"

    assert Hit.json(keyed("a\"b", 0, [Element.rect(0, 0, 1, 1)])) ==
             ~s([{"frame":"a\\"b","layer":0,"items":[[0,"r",0,0,1,1]]}])
  end
end
