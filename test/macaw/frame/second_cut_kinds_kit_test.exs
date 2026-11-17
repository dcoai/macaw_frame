for {kind, module} <- [
      {"box", Macaw.Frame.Layers.Box},
      {"violin", Macaw.Frame.Layers.Violin},
      {"candle", Macaw.Frame.Layers.Candle},
      {"interval", Macaw.Frame.Layers.Interval},
      {"segment", Macaw.Frame.Layers.Segment},
      {"polyline", Macaw.Frame.Layers.Polyline},
      {"flow", Macaw.Frame.Layers.Flow}
    ] do
  defmodule Module.concat(Macaw.Frame.SecondCutKindsKitTest, Macro.camelize(kind)) do
    # The layer kit over a second-cut kind's fixtures (spec/04 §3, §5.1, §5.3).
    # Synchronous: the kit traces calls, which contends with the async tests that trace.
    use ExUnit.Case, async: false

    use Macaw.Frame.LayerKit,
      kind: module,
      fixtures: Macaw.Frame.Test.SecondCutFixtures.of(kind)
  end
end
