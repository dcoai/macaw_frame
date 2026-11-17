for {kind, module} <- [
      {"node", Macaw.Frame.Layers.Node},
      {"edge", Macaw.Frame.Layers.Edge},
      {"lane", Macaw.Frame.Layers.Lane},
      {"grid", Macaw.Frame.Layers.Grid}
    ] do
  defmodule Module.concat(Macaw.Frame.DiagramKindsKitTest, Macro.camelize(kind)) do
    # The layer kit over a diagram kind's fixtures (spec/04 §3, §5.2).
    # Synchronous: the kit traces calls, which contends with the async tests that trace.
    use ExUnit.Case, async: false

    use Macaw.Frame.LayerKit,
      kind: module,
      fixtures: Macaw.Frame.Test.DiagramFixtures.of(kind)
  end
end
