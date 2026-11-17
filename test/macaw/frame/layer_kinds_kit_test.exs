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

defmodule Macaw.Frame.LayerKindsKitTest.Symbol do
  # The layer kit over the `symbol` kind's fixtures (spec/04 §3).
  use ExUnit.Case, async: true

  use Macaw.Frame.LayerKit,
    kind: Macaw.Frame.Layers.Symbol,
    fixtures: Macaw.Frame.Test.LayerFixtures.of("symbol")
end

defmodule Macaw.Frame.LayerKindsKitTest.Circle do
  # The layer kit over the `circle` kind's fixtures (spec/04 §3).
  use ExUnit.Case, async: true

  use Macaw.Frame.LayerKit,
    kind: Macaw.Frame.Layers.Circle,
    fixtures: Macaw.Frame.Test.LayerFixtures.of("circle")
end

defmodule Macaw.Frame.LayerKindsKitTest.Needle do
  # The layer kit over the `needle` kind's fixtures (spec/04 §3).
  use ExUnit.Case, async: true

  use Macaw.Frame.LayerKit,
    kind: Macaw.Frame.Layers.Needle,
    fixtures: Macaw.Frame.Test.LayerFixtures.of("needle")
end

defmodule Macaw.Frame.LayerKindsKitTest.Arc do
  # The layer kit over the `arc` kind's fixtures (spec/04 §3).
  use ExUnit.Case, async: true

  use Macaw.Frame.LayerKit,
    kind: Macaw.Frame.Layers.Arc,
    fixtures: Macaw.Frame.Test.LayerFixtures.of("arc")
end

defmodule Macaw.Frame.LayerKindsKitTest.Rose do
  # The layer kit over the `rose` kind's fixtures (spec/04 §3).
  use ExUnit.Case, async: true

  use Macaw.Frame.LayerKit,
    kind: Macaw.Frame.Layers.Rose,
    fixtures: Macaw.Frame.Test.LayerFixtures.of("rose")
end

defmodule Macaw.Frame.LayerKindsKitTest.Rect do
  # The layer kit over the `rect` kind's fixtures (spec/04 §3).
  use ExUnit.Case, async: true

  use Macaw.Frame.LayerKit,
    kind: Macaw.Frame.Layers.Rect,
    fixtures: Macaw.Frame.Test.LayerFixtures.of("rect")
end

defmodule Macaw.Frame.LayerKindsKitTest.Path do
  # The layer kit over the `path` kind's fixtures (spec/04 §3).
  use ExUnit.Case, async: true

  use Macaw.Frame.LayerKit,
    kind: Macaw.Frame.Layers.Path,
    fixtures: Macaw.Frame.Test.LayerFixtures.of("path")
end

defmodule Macaw.Frame.LayerKindsKitTest.Text do
  # The layer kit over the `text` kind's fixtures (spec/04 §3).
  use ExUnit.Case, async: true

  use Macaw.Frame.LayerKit,
    kind: Macaw.Frame.Layers.Text,
    fixtures: Macaw.Frame.Test.LayerFixtures.of("text")
end

defmodule Macaw.Frame.LayerKindsKitTest.Choose do
  # The layer kit over the `choose` kind's fixtures (spec/04 §3).
  use ExUnit.Case, async: true

  use Macaw.Frame.LayerKit,
    kind: Macaw.Frame.Layers.Choose,
    fixtures: Macaw.Frame.Test.LayerFixtures.of("choose")
end

defmodule Macaw.Frame.LayerKindsKitTest.Tiles do
  # The layer kit over the `tiles` kind's fixtures (spec/04 §3).
  use ExUnit.Case, async: true

  use Macaw.Frame.LayerKit,
    kind: Macaw.Frame.Layers.Tiles,
    fixtures: Macaw.Frame.Test.LayerFixtures.of("tiles")
end
