defmodule Macaw.Frame.LayerKitTest.DotKit do
  # The kit's `use`, run over the test kind `Dot`: one test per check.
  use ExUnit.Case, async: true
  use Macaw.Frame.LayerKit, kind: Macaw.Frame.Test.LayerKinds.Dot
end

defmodule Macaw.Frame.LayerKitTest do
  # The layer kit (spec/04 §3) as a package author uses it.
  use ExUnit.Case, async: true

  alias Macaw.Frame.LayerKit
  alias Macaw.Frame.LayerKitTest.DotKit
  alias Macaw.Frame.Test.Trace
  alias Macaw.Frame.Test.LayerKinds.{Decoding, Dot, Rowwise}

  # layers-kit-use
  @tag verifies: ["spec/04-layer-kinds.md#layers-kit-use"]
  test "use writes one test per check; check/3 answers one check and check/2 all; an unknown check, a module that is not a kind and bad fixtures are kit findings by path, never a raise; findings format as lines",
    do: layers_kit_use()

  defp layers_kit_use do
    tests = DotKit.__ex_unit__().tests
    assert length(tests) == length(LayerKit.checks())
    assert Enum.map(tests, & &1.tags.layer_kit) |> Enum.sort() == Enum.sort(LayerKit.checks())

    assert LayerKit.check(Dot, []) == []
    assert LayerKit.check(:columns, Dot, []) == []

    assert [{:columns, {{"dots", :cartesian, :svg, :default}, {:row_read, :rows, 1}}} | _] =
             LayerKit.check(:columns, Rowwise, [])

    # A row read decodes every column: it breaks :no_decode as well (#62).
    assert Enum.all?(
             LayerKit.check(Rowwise, []),
             &match?({check, _} when check in [:columns, :no_decode], &1)
           )

    assert LayerKit.check(:no_decode, Dot, []) == []

    assert [{:no_decode, {{"dots", :cartesian, :svg, :default}, {:decoded, "v", 1}}}] =
             LayerKit.check(:no_decode, Decoding, [])

    # A traced check opens one trace session for all its draws, not one per draw: setting
    # a pattern waits on every scheduler, which under load passed the suite's timeout
    # (#93). Dot's fixture draws twice, over its table and its chunked table.
    for check <- [:columns, :no_decode] do
      assert {%{{:trace, :session_create, 3} => 1}, []} =
               Trace.count(fn -> LayerKit.check(check, Dot, []) end, [
                 {:trace, :session_create, 3}
               ]),
             "#{check}"
    end

    assert LayerKit.check(:nope, Dot, []) == [{:kit, {[:check], {:unknown, :check, :nope}}}]
    assert LayerKit.check(Enum, []) == [{:kit, {[:kind], {:not_a_kind, Enum}}}]

    assert LayerKit.check(Dot, fixtures: [%{name: 3}]) == [
             {:kit, {[:fixtures, 0], {:type, :fixture}}}
           ]

    assert LayerKit.check(Dot, fixtures: []) == [{:kit, {[:fixtures], :empty}}]

    assert LayerKit.check(:golden, Dot, fixtures: :none) == [
             {:kit, {[:fixtures], {:type, :list}}}
           ]

    lines = Enum.map(LayerKit.check(Rowwise, []), &LayerKit.format/1)
    assert Enum.all?(lines, &(is_binary(&1) and not String.contains?(&1, "\n")))
    assert hd(lines) == "columns: dots (cartesian, svg, default): {:row_read, :rows, 1}"
  end
end
