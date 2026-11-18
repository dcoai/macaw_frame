defmodule Macaw.Frame.TextMeasureTest do
  # Text measured through macaw_layers' seam (spec/07 §20, macaw_frame#107): the measurer
  # passed as `metrics:`, the estimate without one, and a Frame's measurer laying its
  # legend and its labels out.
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

  # shapes-text-measurer
  @tag verifies: ["spec/07-draw-shapes.md#shapes-text-measurer"]
  test "width/3 measures by the measurer metrics names and by the estimate without one, refusing a module that is no measurer as a fault; a Frame built with a measurer lays its legend and its labels' fit out by it, so a wider measurer changes its label layout where the estimate's is unchanged",
    do: shapes_text_measurer()

  defp shapes_text_measurer do
    # width/3: the measurer named, else the estimate.
    assert Text.width("Wednesday", 11, metrics: Wide) == 1.8 * 11 * 9
    assert Text.width("Wednesday", 11, []) == 59.4
    assert Text.width("Wednesday", 11, metrics: nil, font: "serif") == 59.4
    assert Text.width("Wednesday", 11, metrics: Macaw.Layers.Text.Estimate) == 59.4

    assert Text.width("Wednesday", 11, metrics: NoMeasurer) ==
             {:error, [{[:metrics], {:type, :metrics}}]}

    # ...the same widths on a measurer resolved once (macaw_layers#63), the estimate's
    # included, whose options can fault only when it resolves.
    {:ok, wide} = Text.measurer(metrics: Wide, font: "serif")
    assert Text.width("Wednesday", 11, wide) == 1.8 * 11 * 9
    assert Text.width("Wednesday", 11, Text.estimate()) == 59.4
    assert Text.measurer(metrics: NoMeasurer) == {:error, [{[:metrics], {:type, :metrics}}]}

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
