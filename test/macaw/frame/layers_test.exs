defmodule Macaw.Frame.LayersTest do
  # The layer registry (spec/04 §2): packages, lookup by spelling, the digest, and the one
  # package list that builds the layer and operations registries.
  use ExUnit.Case, async: true

  alias Macaw.Data.Operations
  alias Macaw.Frame.Layers
  alias Macaw.Frame.Test.LayerKinds
  alias Macaw.Frame.Test.LayerKinds.{Behaviorless, Dot, Gauge, More, Twins}

  # layers-registry-rule
  @tag verifies: ["spec/04-layer-kinds.md#layers-registry-rule"]
  test "the registry holds macaw_frame's package and exactly the packages listed; duplicates, behaviorless members and non-packages are faults at build, all at once; fetch resolves by spelling; the digest ignores registration order and changes with membership; one package list builds the layer and operations registries",
    do: layers_registry_rule()

  defp layers_registry_rule do
    {:ok, own} = Layers.registry([])
    assert own.packages == [Macaw.Frame.Package]
    assert Layers.fetch(own, "dot") == :error

    {:ok, listed} = Layers.registry([LayerKinds])
    assert listed.packages == [Macaw.Frame.Package, LayerKinds]
    assert Layers.kinds(listed) -- Layers.kinds(own) == ["dot", "gauge"]

    # By spelling: a string, or an atom read as its string; anything else is no name.
    assert Layers.fetch(listed, "dot") == {:ok, Dot}
    assert Layers.fetch(listed, :gauge) == {:ok, Gauge}
    assert Layers.fetch(listed, 3) == :error

    # Every build fault at once.
    assert Layers.registry([LayerKinds, Twins, Behaviorless, Enum]) ==
             {:error,
              [
                {[Enum], :not_a_package},
                {[:layer, "dot"], {:named_twice, Macaw.Frame.Test.LayerKinds.Twin, Dot}},
                {[Behaviorless, Enum], :no_behavior}
              ]
              |> Macaw.Layers.Fault.sort()}

    # The digest ignores registration order and changes with membership.
    {:ok, ab} = Layers.registry([LayerKinds, More])
    {:ok, ba} = Layers.registry([More, LayerKinds])
    assert Layers.digest(ab) == Layers.digest(ba)
    refute Layers.digest(ab) == Layers.digest(listed)

    # One list builds both registries, the package's spatial steps among the operations.
    {:ok, document} = Layers.document([LayerKinds])
    assert document.layers["dot"] == Dot
    assert "treemap" in Operations.transforms(document.operations)
    assert Map.has_key?(document.models, "cartesian")
  end
end
