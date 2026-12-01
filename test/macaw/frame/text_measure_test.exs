defmodule Macaw.Frame.TextMeasureTest do
  # The Frame's measurer (spec/01 §2.4, macaw_frame#107): the measurer its module names as
  # `metrics:`, the estimate without one, laying its legend and its labels out, through
  # macaw_draw's `Macaw.Draw.Text` on macaw_layers' seam.
  use ExUnit.Case, async: true

  alias Macaw.Draw.Text
  alias Macaw.Frame.Test.Host

  defmodule Wide do
    @moduledoc false
    # Three times the estimate: every text measures wider than the estimate says.
    @behaviour Macaw.Layers.Text.Metrics
    @impl true
    def width(text, _font, size), do: 1.8 * size * String.length(text)
    @impl true
    def lines(text, _font, _size, _max_width), do: String.split(text, "\n")
  end

  defmodule NoMeasurer do
    @moduledoc false
  end

  defmodule WideFrame do
    @moduledoc false
    use Macaw.Frame.Component, name: "test.wide_frame", metrics: Macaw.Frame.TextMeasureTest.Wide
  end

  defmodule EstimateFrame do
    @moduledoc false
    use Macaw.Frame.Component, name: "test.estimate_frame", metrics: Macaw.Layers.Text.Estimate
  end

  defmodule BadFrame do
    @moduledoc false
    use Macaw.Frame.Component,
      name: "test.bad_frame",
      metrics: Macaw.Frame.TextMeasureTest.NoMeasurer
  end

  defp drawn(name, module) do
    fixture = Host.fixture(name)
    fixture |> Host.value(module: module) |> Host.render(fixture, module: module)
  end

  defp labels(html), do: length(Regex.scan(~r/class="mw-layer-label"/, html))
  defp legend(html), do: Regex.run(~r/<g[^>]*class="mw-legend"[^>]*>/, html)

  # components-measurer-rule (macaw_draw holds width/3 and measurer/1 themselves, its
  # spec/07 §20)
  @tag verifies: [
         "spec/01-components.md#components-measurer-rule",
         "spec/01-components.md#components-measurer"
       ]
  test "a Frame built with a measurer lays its legend and its labels' fit out by it, so a wider measurer changes its label layout where the estimate's is unchanged; the estimate named outright draws what the Frame draws without a measurer; a module that is no measurer is a fault at the context's metrics",
    do: components_measurer()

  defp components_measurer do
    # The measurer the Frame resolves is the one Draw measures on.
    {:ok, wide} = Text.measurer(metrics: Wide, font: "serif")
    assert Text.width("Wednesday", 11, wide) == 1.8 * 11 * 9

    # The estimate named outright draws what the Frame draws without a measurer.
    for name <- ["charts.line", "charts.pie"] do
      assert drawn(name, EstimateFrame) == drawn(name, Macaw.Frame), name
    end

    # A wider measurer moves a top legend's row (its entries measured wider)...
    estimate = drawn("charts.line", Macaw.Frame)
    wide = drawn("charts.line", WideFrame)
    assert [_] = legend(estimate)
    refute legend(wide) == legend(estimate)

    # ...and fits fewer of a pie's labels into their sectors.
    assert labels(drawn("charts.pie", WideFrame)) < labels(drawn("charts.pie", Macaw.Frame))

    # A module that is no measurer is the Frame's fault, never a raise.
    fixture = Host.fixture("charts.line")

    assert {["design", :context, :metrics], {:type, :metrics}} in Host.value(fixture,
             module: BadFrame
           ).faults
  end
end
