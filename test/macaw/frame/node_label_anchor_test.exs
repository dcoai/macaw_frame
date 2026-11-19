defmodule Macaw.Frame.NodeLabelAnchorTest do
  # A diagram `node`'s inline label at an edge anchor (spec/04 §1.8.1, macaw_frame#115):
  # the node gives the label its box, `{x, y, width, height}` as a rect does, so `y1`
  # places the text centered 4 px above the box and `x0` 4 px left of it, level with its
  # middle. The node used to give its corners, which the label read as a box.
  use ExUnit.Case, async: true

  alias Macaw.Data.Table
  alias Macaw.Frame.Summary.Layers
  alias Macaw.Frame.Test.DiagramHost
  alias Macaw.Frame.TextForms.Flowchart

  # A flowchart whose node layer labels each node `@<id>` at `anchor`, told apart from
  # the label inside its box.
  defp labeled(anchor) do
    {:ok, design, _map} = Flowchart.parse("flowchart TB\n  Alpha --> Beta\n  Alpha --> Gamma", [])

    layers =
      Enum.map(design.layers, fn
        %{kind: "node"} = layer ->
          Map.put(layer, :label, %{text: "@\#{field(id)}", anchor: anchor})

        layer ->
          layer
      end)

    %{design | layers: layers}
  end

  defp texts(svg, anchor) do
    for [x, y, text] <-
          Regex.scan(
            ~r/<text[^>]*text-anchor="#{anchor}"[^>]*x="([0-9.]+)"[^>]*y="([0-9.]+)"[^>]*>@([A-Za-z]+)</,
            svg,
            capture: :all_but_first
          ),
        into: %{},
        do: {text, {String.to_float(x), String.to_float(y)}}
  end

  # layers-label-anchors-rule
  @tag verifies: ["spec/04-layer-kinds.md#layers-label-anchors-rule"]
  test "a node's edge anchors place its label by its box: y1 centered above it, x0 left of it level with its middle" do
    for {anchor, text_anchor} <- [y1: "middle", x0: "end"] do
      value = DiagramHost.value(labeled(anchor))
      assert value.faults == []

      [nodes] =
        for e <- Layers.entries(value), "rank" in Table.names(e.table), do: e.table

      boxes =
        Enum.zip([
          Table.column(nodes, "id"),
          Table.column(nodes, "x"),
          Table.column(nodes, "y"),
          Table.column(nodes, "x0"),
          Table.column(nodes, "y0")
        ])

      drawn = texts(IO.iodata_to_binary(value.drawing.svg), text_anchor)

      for {id, x, y, x0, y0} <- boxes do
        assert {at_x, at_y} = Map.fetch!(drawn, id)

        {want_x, want_y} = if anchor == :y1, do: {x, y0 - 4}, else: {x0 - 4, y}
        assert_in_delta at_x, want_x, 0.01, "#{anchor} #{id}"
        assert_in_delta at_y, want_y, 0.01, "#{anchor} #{id}"
      end
    end
  end
end
