defmodule Macaw.Frame.CatalogDiagramsTest do
  # The second cut's diagrams (spec/13 §7.3): each a layout frame of the diagram kinds and
  # a text form, placed from a use site's text into static rows or bound to sources; and
  # the static rows the Frame reads as a delivery (spec/02 §2.3).
  use ExUnit.Case, async: true

  alias Macaw.Data.Table
  alias Macaw.Frame.{Catalog, Fixtures, Package, Read, Summary}
  alias Macaw.Frame.Test.Host

  @size {700, 450}

  # Each diagram's layout step, and the sentences its fixture's summary walks it by.
  @diagrams %{
    "diagrams.flowchart" =>
      {"layered",
       [
         "Flowchart, 5 nodes.",
         "Entry: Start.",
         "Ready? leads to Ship (yes) and Backlog (no)",
         "Backlog leads to Ready?"
       ]},
    "diagrams.sequence" =>
      {"sequence",
       [
         "Sequence diagram, 4 messages.",
         "Messages in order: C to API, GET /orders; API to DB, select orders; DB to API, 12 rows; API to C, 200."
       ]},
    "diagrams.state" => {"layered", ["State diagram, 8 nodes.", "Idle leads to Running (start)"]},
    "diagrams.class" =>
      {"layered",
       ["Class diagram, 4 nodes.", "Entries: Animal and Pond.", "Pond leads to Duck and Frog"]},
    "diagrams.er" =>
      {"layered",
       [
         "ER diagram, 4 nodes.",
         "Entries: CUSTOMER and PRODUCT.",
         "CUSTOMER leads to ORDER (places)"
       ]},
    "diagrams.gantt" =>
      {"gantt",
       [
         "Gantt chart,",
         "Plan: Design 2026-01-05 to 2026-01-09 and Review 2026-01-09 to 2026-01-11;",
         "Build: Build 2026-01-11 to 2026-01-20, Test 2026-01-20 to 2026-01-23 and Ship 2026-01-23."
       ]},
    "diagrams.page_flow" =>
      {"layered",
       [
         "Data flow diagram, 8 nodes.",
         "Entries: services and health.filter.",
         "health.service leads to busy (input 0) and notes.service (mirror)"
       ]},
    "diagrams.timeline" =>
      {"gantt",
       [
         "Timeline, 5 events.",
         "Early: Prototype 2024-01-01, First user 2024-01-01 and Beta 2025-06-01; Now: Launch 2026-03-14 and Press 2026-03-14."
       ]}
  }

  defp store do
    {:ok, store} = Catalog.store([])
    store
  end

  defp diagrams, do: Enum.filter(Package.catalogs(), &(&1.namespace() == :diagrams))

  # A design hosted with no source: what it draws is its slots' static rows.
  defp standalone(design) do
    fixture = %{
      name: "text",
      settings: %{"design" => design},
      deliveries: %{},
      bindings: %{},
      schemas: %{},
      events: []
    }

    Host.value(fixture, context_opts: [size: @size, mode: :socketless])
  end

  defp sourced(module),
    do:
      Host.value(Fixtures.catalog_fixture(module),
        context_opts: [size: @size, mode: :socketless]
      )

  # catalogs-second-diagrams-rule
  @tag verifies: ["spec/13-catalogs.md#catalogs-second-diagrams-rule"]
  test "each diagram fragment declares its layout, slots and text form; a text form parses to static rows with positioned faults and writes back canonically; the same fragment bound to sources draws the same picture as from its text; its summary walks the diagram",
    do: catalogs_second_diagrams_rule()

  defp catalogs_second_diagrams_rule do
    assert Enum.map(diagrams(), & &1.id()) == ~w(diagrams.flowchart diagrams.sequence
             diagrams.state diagrams.class diagrams.er diagrams.gantt diagrams.timeline
             diagrams.page_flow)

    for module <- diagrams() do
      id = module.id()
      {op, walk} = Map.fetch!(@diagrams, id)
      form = module.text_form()
      [spec] = module.fixtures()

      # Its layout, slots and text form: a layout frame whose layers lay out by the step,
      # the form's own slots, and the behavior's rules.
      assert Catalog.check(module) == :ok
      fragment = module.fragment()
      assert %{"main" => %{kind: "layout"}} = fragment.frames
      assert Enum.all?(fragment.layers, fn l -> Enum.any?(l.data.steps, &(&1["op"] == op)) end)
      {:ok, read, _map} = form.parse(spec.text, [])
      assert Map.keys(module.slots()) == Map.keys(read.slots)

      for {slot, node} <- read.slots,
          do: assert(fragment.slots[slot].fields == node.fields, "#{id} #{slot}")

      # A use site's text: its static rows in the fragment's slots.
      site = %{"ref" => id, "text" => spec.text, "bind" => spec.bind}
      assert {:ok, from_text} = Catalog.place(site, store())

      for {slot, node} <- read.slots,
          do: assert(from_text.slots[slot].rows == node.rows, "#{id} #{slot}")

      # A syntax fault is positioned at the use site's text.
      bad = String.replace(spec.text, "\n", "\n  ~~ nonsense ~~\n", global: false)
      assert {:error, [_ | _] = faults} = Catalog.place(%{site | "text" => bad}, store())

      assert Enum.all?(
               faults,
               &match?({["text", line, column], {:parse, _}} when line > 0 and column > 0, &1)
             ),
             "#{id}: #{inspect(faults)}"

      # Written back canonically: the form's print reads back to the same design.
      assert {:ok, canonical} = form.print(read)
      assert {:ok, ^from_text} = Catalog.place(%{site | "text" => canonical}, store())

      # The same fragment bound to sources holding the same rows draws the same picture.
      text_value = standalone(from_text)
      source_value = sourced(module)
      assert text_value.faults == [] and source_value.faults == []
      assert text_value.drawing.svg == source_value.drawing.svg, id

      # Its summary names its kind and walks it.
      said = Summary.text(Summary.new(source_value))
      for sentence <- walk, do: assert(said =~ sentence, "#{id}: #{said}")
      refute said =~ "Highest"
    end

    # A fragment without a text form refuses a text.
    assert Catalog.place(%{"ref" => "charts.line", "text" => "flowchart"}, store()) ==
             {:error, [{["text"], {:no_text_form, "charts.line"}}]}
  end

  # document-slots: a slot's static rows (spec/02 §2.3)
  @tag verifies: ["spec/02-document.md#document-slots"]
  test "a slot's static rows are read as the delivery a source of the slot's schema would make, packed column by column with no row built, and a source bound to the slot replaces them" do
    node = %{
      fields: ["id", "n", "at"],
      types: %{"id" => :category, "n" => :number, "at" => :time},
      requires: %{"id" => [:identity]},
      rows: [
        %{"id" => "a", "n" => 1, "at" => ~D[2026-01-01]},
        %{"id" => "b", "n" => nil, "at" => ~D[2026-01-02]}
      ]
    }

    assert {:ok, delivery} = Read.static(node)
    assert %Table{} = table = delivery.rows
    assert Table.names(table) == ["id", "n", "at"]
    assert Table.column(table, "at") == [~U[2026-01-01 00:00:00Z], ~U[2026-01-02 00:00:00Z]]
    assert Table.column(table, "n") == [1, nil]
    assert {:ok, from_rows} = Table.from(node.rows, types: node.types)

    for name <- node.fields,
        do: assert(Table.column(table, name) == Table.column(from_rows, name), name)

    assert Macaw.Data.Schema.identity(Read.schema(node)) == ["id"]
    assert Read.static(Map.delete(node, :rows)) == :none
    assert {:error, {:rows, _}} = Read.static(%{node | rows: [%{"n" => "not a number"}]})

    # A Frame holds a design's static rows as its slot's delivery and draws them; a
    # source the cell binds to the slot replaces them.
    {:ok, design} =
      Catalog.place(
        %{"ref" => "diagrams.flowchart", "text" => "flowchart\n  A --> B"},
        store()
      )

    value = standalone(design)
    assert value.faults == []
    assert Table.size(value.slots["nodes"].table) == 2
    assert value.drawing.svg =~ ">A<"

    bound =
      Fixtures.catalog_fixture(Macaw.Frame.Diagrams.Flowchart)
      |> Map.put(:settings, %{"design" => design})
      |> Host.value(context_opts: [size: @size, mode: :socketless])

    assert Table.size(bound.slots["nodes"].table) == 5
    refute bound.drawing.svg =~ ">A<"
  end
end
