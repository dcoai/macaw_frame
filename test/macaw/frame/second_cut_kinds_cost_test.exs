defmodule Macaw.Frame.SecondCutKindsCostTest do
  # The second cut's chart and map kinds (spec/04 §5.1, §5.3) each draw within a pinned
  # count (spec/12 §1.2): the draw alone, its first kit fixture's rows repeated to 2,000,
  # the model realized and the layer checked once.
  use ExUnit.Case, async: true

  alias Macaw.Data.Table
  alias Macaw.Frame.Layer
  alias Macaw.Frame.Test.{LayerDraw, SecondCutFixtures, Work}

  @moduletag :gate

  @rows 2_000

  # {measured, pinned}: each kind's draw over its first fixture repeated to 2,000 rows,
  # measured on 2026-11-17 (macaw_frame#87), the same on two runs, and the bound a tenth
  # above it.
  @draw_pins %{
    "box" => {1_040_246, 1_144_270},
    "violin" => {279_767, 307_743},
    "candle" => {288_581, 317_439},
    "interval" => {704_476, 774_923},
    "segment" => {594_832, 654_315},
    "polyline" => {141_649, 155_813},
    "flow" => {588_082, 646_890}
  }

  for name <- SecondCutFixtures.kinds() do
    @name name
    test "the #{name} kind draws its fixture's rows repeated to 2,000 within its pin" do
      [fixture | _] = SecondCutFixtures.of(@name)
      table = repeated(SecondCutFixtures.table(fixture), @rows)
      kind = LayerDraw.kind(@name)
      model = LayerDraw.model(fixture.model, fixture.layer, table)
      {:ok, layer} = Layer.checked(fixture.layer, kind: kind)
      layer = Map.put(layer, "frame", "main")
      {count, {:ok, _group}} = Work.gate(fn -> kind.draw(layer, table, model) end)
      {measured, pin} = @draw_pins[@name]
      assert count <= pin, "#{count} over the pin #{pin} (measured #{measured})"
    end
  end

  defp repeated(%Table{} = table, n) do
    columns =
      for name <- Table.names(table) do
        values = Macaw.Frame.Columns.read(table, name)
        {name, Table.column_type(table, name), values |> Stream.cycle() |> Enum.take(n)}
      end

    Table.new!(columns)
  end
end
