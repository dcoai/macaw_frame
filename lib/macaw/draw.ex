defmodule Macaw.Draw do
  @moduledoc """
  Macaw's drawing library: pure functions with no processes and no state.

  It holds the scales, ticks, axes and formats (spec/06), the shapes and drawing
  utilities (spec/07), the layouts (spec/08), geo (spec/09), and the scene and its
  render targets (spec/10). It depends on `macaw_layers` and `macaw_data` only, never on
  `macaw_component`, so it can move into a `macaw_draw` package without renaming a
  module (spec/00 §1.1, §3).

  Every public function answers a value, `{:ok, value}` or `{:error, faults}` for any
  input; nothing raises but a `!` twin (spec/06 §1.2).
  """
end
