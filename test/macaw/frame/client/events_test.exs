defmodule Macaw.Frame.Client.EventsTest do
  # The event wire from the hooks (spec/01 §5.3, spec/10 §7.1): what the server writes for
  # an item is what a click sends, through the client module's emit. With no node on this
  # host the JS harness's run is macaw#355's (spec/14 §5); the wire is held here by what the
  # server writes and by a reading of the hooks' and the client module's sources.
  use ExUnit.Case, async: true

  alias Macaw.Frame.Test.Grid

  @client "deps/macaw_component/priv/static/macaw_component/client.js"

  # components-events-wire
  @tag verifies: ["spec/01-components.md#components-events-wire"]
  test "components-events-wire", do: components_events_wire()

  defp components_events_wire do
    # A click on a drawn item emits on the mw-event wire with the identity the server
    # wrote for that item.
    {value, _now} = Grid.before(4, 4, render: :svg)
    html = Grid.render(value)
    [identity | _] = Regex.scan(~r/data-mw-identity="([^"]+)"/, html, capture: :all_but_first)

    assert JSON.decode!(String.replace(hd(identity), "&quot;", ~s("))) == %{
             "col" => "0",
             "row" => "0"
           }

    items = File.read!("priv/static/macaw_frame/items.js")
    assert items =~ "identity: item.identity"
    client = File.read!(@client)
    assert client =~ "const EVENT_NAME = 'mw-event'"
    assert client =~ "hook.pushEvent(EVENT_NAME"

    # A brush emits brush with its band in domain units.
    brush = File.read!("priv/static/macaw_frame/brush.js")

    assert brush =~
             "emitDeclared(this, 'brush', { value: { from: eventValue(m, lo), to: eventValue(m, hi) } })"

    # A zoom inside half the served span emits nothing.
    zoom = File.read!("priv/static/macaw_frame/zoom.js")
    assert zoom =~ "const narrow = to - from < (dmax - dmin) / 2"

    # An undeclared name is refused by the client module, which the hooks check first.
    assert client =~ "is not declared in events by this component"
    assert File.read!("priv/static/macaw_frame/sync.js") =~ "declaresEvent"
  end
end
