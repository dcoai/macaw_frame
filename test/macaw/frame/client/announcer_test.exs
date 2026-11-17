defmodule Macaw.Frame.Client.AnnouncerTest do
  # The announcer's frame side (spec/11 §6, spec/10 §7.12): the Frame declares what it
  # announces and asks the page's one announcer through the client module, rendering no
  # live region. The hook's run is macaw#355's; it is read here.
  use ExUnit.Case, async: true

  alias Macaw.Frame.Test.A11y

  # a11y-announcer-rule
  @tag verifies: ["spec/11-accessibility.md#a11y-announcer-rule"]
  test "a11y-announcer-rule", do: a11y_announcer_rule()

  defp a11y_announcer_rule do
    value = A11y.value(A11y.line_design(), %{"s" => A11y.line_rows()})
    {:ok, declarations} = Macaw.Component.declarations(Macaw.Frame, value.settings)
    assert declarations.announces == ["point"]

    html = A11y.render(value, mode: :live)
    assert html =~ ~s(data-mw-announces="[&quot;point&quot;]")
    refute html =~ "aria-live"

    keyboard = File.read!("priv/static/macaw_frame/keyboard.js")
    assert keyboard =~ "import { announce, onAnswer } from '/macaw_component/client.js'"
    assert keyboard =~ ~r/announce\(this\.el, \{ name: 'point'/
    assert keyboard =~ "politeness: 'polite'"
    # Focusing requests the counts; a move the readout.
    assert keyboard =~ "'intro'" and keyboard =~ "'read'"
    refute keyboard =~ "aria-live"
  end
end
