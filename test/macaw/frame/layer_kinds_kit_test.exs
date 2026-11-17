defmodule Macaw.Frame.LayerKindsKitTest.Line do
  # The layer kit over the `line` kind's fixtures (spec/04 §3).
  use ExUnit.Case, async: true

  use Macaw.Frame.LayerKit,
    kind: Macaw.Frame.Layers.Line,
    fixtures: Macaw.Frame.Test.LayerFixtures.of("line")
end

defmodule Macaw.Frame.LayerKindsKitTest.Area do
  # The layer kit over the `area` kind's fixtures (spec/04 §3).
  use ExUnit.Case, async: true

  use Macaw.Frame.LayerKit,
    kind: Macaw.Frame.Layers.Area,
    fixtures: Macaw.Frame.Test.LayerFixtures.of("area")
end

defmodule Macaw.Frame.LayerKindsKitTest.Band do
  # The layer kit over the `band` kind's fixtures (spec/04 §3).
  use ExUnit.Case, async: true

  use Macaw.Frame.LayerKit,
    kind: Macaw.Frame.Layers.Band,
    fixtures: Macaw.Frame.Test.LayerFixtures.of("band")
end

defmodule Macaw.Frame.LayerKindsKitTest.XBand do
  # The layer kit over the `x_band` kind's fixtures (spec/04 §3).
  use ExUnit.Case, async: true

  use Macaw.Frame.LayerKit,
    kind: Macaw.Frame.Layers.XBand,
    fixtures: Macaw.Frame.Test.LayerFixtures.of("x_band")
end

defmodule Macaw.Frame.LayerKindsKitTest.Rule do
  # The layer kit over the `rule` kind's fixtures (spec/04 §3).
  use ExUnit.Case, async: true

  use Macaw.Frame.LayerKit,
    kind: Macaw.Frame.Layers.Rule,
    fixtures: Macaw.Frame.Test.LayerFixtures.of("rule")
end

defmodule Macaw.Frame.LayerKindsKitTest.PercentileBand do
  # The layer kit over the `percentile_band` kind's fixtures (spec/04 §3).
  use ExUnit.Case, async: true

  use Macaw.Frame.LayerKit,
    kind: Macaw.Frame.Layers.PercentileBand,
    fixtures: Macaw.Frame.Test.LayerFixtures.of("percentile_band")
end
