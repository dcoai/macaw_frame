defmodule Macaw.Frame.DiagramKindsCostTest do
  # The second cut's diagram kinds and text forms (spec/04 §5.2, spec/02 §11.3) each cost
  # within a pinned count (spec/12 §1.2): a kind's draw alone over its first kit fixture's
  # rows repeated to 2,000, the model realized and the layer checked once; a text form's
  # read of its example (parse and the design's check); and the example's still render as
  # a Frame at 700 x 450 (init, every slot's delivery and a socketless render, spec/12
  # §5.3), each under the catalog's 4,000,000.
  use ExUnit.Case, async: true

  alias Macaw.Data.Table
  alias Macaw.Frame.{Layer, TextForm, TextForms}
  alias Macaw.Frame.Test.{DiagramFixtures, DiagramHost, Host, LayerDraw, Work}

  @moduletag :gate

  @rows 2_000

  # {measured, pinned}: each kind's draw over its first fixture repeated to 2,000 rows,
  # measured on 2026-11-17 (macaw_frame#88), and the bound a tenth above it.
  @draw_pins %{
    "node" => {727_540, 800_294},
    "edge" => {1_587_873, 1_746_660},
    "lane" => {460_887, 506_976},
    "grid" => {523_955, 576_350}
  }

  # {measured, pinned}: each form's read of its example, measured on 2026-11-17
  # (macaw_frame#88), the bound a tenth above it.
  @read_pins %{
    "flowchart" => {18_318, 20_150},
    "sequenceDiagram" => {22_171, 24_388},
    "stateDiagram" => {18_434, 20_277},
    "classDiagram" => {17_567, 19_324},
    "erDiagram" => {16_270, 17_897},
    "gantt" => {24_427, 26_870},
    "timeline" => {18_776, 20_654}
  }

  # {measured, pinned}: each form's example rendered still at 700 x 450, measured on
  # 2026-11-17 (macaw_frame#88), the bound a tenth above it.
  @still_pins %{
    "flowchart" => {259_932, 285_925},
    "sequenceDiagram" => {282_060, 310_266},
    "stateDiagram" => {294_406, 323_847},
    "classDiagram" => {237_049, 260_754},
    "erDiagram" => {227_635, 250_399},
    "gantt" => {349_044, 383_948},
    "timeline" => {253_463, 278_809}
  }

  @examples %{
    "flowchart" =>
      "flowchart LR\n  A([Start]) --> B{Ready?}\n  B -->|yes| C[Ship]\n  B -.->|no| D[(Backlog)]\n  C --> E((Done))",
    "sequenceDiagram" =>
      "sequenceDiagram\n  participant C as Client\n  C->>+API: GET /orders\n  API->>DB: select\n  DB-->>API: rows\n  API-->>-C: 200\n  Note over C,API: cached",
    "stateDiagram" =>
      "stateDiagram\n  [*] --> Idle\n  Idle --> Running : start\n  Running --> Waiting\n  Waiting --> Idle\n  Running --> [*]",
    "classDiagram" =>
      "classDiagram\n  class Animal {\n    +String name\n    +move() void\n  }\n  Animal <|-- Duck\n  Animal <|-- Fish\n  Pond o-- Duck",
    "erDiagram" =>
      "erDiagram\n  CUSTOMER ||--o{ ORDER : places\n  ORDER ||--|{ ITEM : contains\n  CUSTOMER {\n    string name PK\n  }",
    "gantt" =>
      "gantt\n  section Plan\n    Design :a1, 2026-01-05, 4d\n    Review :a2, after a1, 2d\n  section Build\n    Build :b1, after a2, 5d\n    Ship :milestone, m1, after b1, 0d",
    "timeline" =>
      "timeline\n  section Early\n    2024 : Prototype\n    2025-06 : Beta\n  section Now\n    2026 : Launch"
  }

  for name <- DiagramFixtures.kinds() do
    @name name
    test "the #{name} kind draws its fixture's rows repeated to 2,000 within its pin" do
      [fixture | _] = DiagramFixtures.of(@name)
      table = repeated(DiagramFixtures.table(fixture), @rows)
      kind = LayerDraw.kind(@name)
      model = LayerDraw.model(fixture.model, fixture.layer, table)
      {:ok, layer} = Layer.checked(fixture.layer, kind: kind)
      layer = Map.put(layer, "frame", "main")
      {count, {:ok, _group}} = Work.gate(fn -> kind.draw(layer, table, model) end)
      {measured, pin} = @draw_pins[@name]
      assert count <= pin, "#{count} over the pin #{pin} (measured #{measured})"
    end
  end

  for name <- Map.keys(@examples) |> Enum.sort() do
    @name name
    test "the #{name} text form reads its example and the Frame renders it still within their pins" do
      {:ok, forms} = TextForms.registry()
      registry = registry()
      text = @examples[@name]
      {read, {:ok, _design}} = Work.gate(fn -> TextForm.read(text, forms, registry: registry) end)
      {:ok, design, _map} = forms[@name].parse(text, [])
      fixture = DiagramHost.fixture(design)

      {still, svg} =
        Work.gate(fn ->
          value = Host.value(fixture, context_opts: [size: {700, 450}, mode: :socketless])
          Host.render(value, fixture)
        end)

      assert svg =~ "mw-layer"
      {read_measured, read_pin} = @read_pins[@name]
      {still_measured, still_pin} = @still_pins[@name]
      assert read <= read_pin, "read #{read} over the pin #{read_pin} (measured #{read_measured})"

      assert still <= still_pin and still <= 4_000_000,
             "still #{still} over the pin #{still_pin} (measured #{still_measured})"
    end
  end

  defp registry do
    {:ok, registry} = Macaw.Frame.Layers.document([])
    Map.put(registry, :step_context, %{frame: %{width: 700, height: 450, center: [350, 225]}})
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
