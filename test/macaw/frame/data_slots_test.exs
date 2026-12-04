defmodule Macaw.Frame.DataSlotsTest do
  # Slots bound to sources (spec/05 §1): Macaw.Frame.Slots through the Frame's
  # declarations, the binding check on a test surface (Macaw.Frame.Test.Page, a restated
  # host) and graph-shaped data as slots.
  use ExUnit.Case, async: true

  import Macaw.Frame.Test.Host

  alias Macaw.Component
  alias Macaw.Data.{Delivery, Schema}
  alias Macaw.Frame.{Columns, Events, Fixtures, Value}
  alias Macaw.Frame.Test.Page

  @t0 ~U[2026-01-01 00:00:00Z]
  @all [:time, :number, :category, :text, :point, :term]

  defp declarations!(settings) do
    {:ok, declarations} = Component.declarations(Macaw.Frame, settings)
    declarations
  end

  defp roles(design, slot) do
    declarations!(%{"design" => design}).slots[slot].requires
    |> Map.new(fn {role, r} ->
      {role, Map.take(r, [:type, :window, :identity, :many, :optional])}
    end)
  end

  defp req(type, flags \\ []) do
    %{
      type: type,
      window: Keyword.get(flags, :window, false),
      identity: Keyword.get(flags, :identity, false),
      many: Keyword.get(flags, :many, false),
      optional: Keyword.get(flags, :optional, false)
    }
  end

  # data-slot-per-source
  @tag verifies: ["spec/05-data-and-state.md#data-slot-per-source"]
  test "each slot a fixture's document declares is a slot of the Frame's declarations, and the cell's binding of it reaches the value through the context; one document in two cells over two sources draws each cell from its own source",
    do: data_slot_per_source()

  defp data_slot_per_source do
    for fixture <- Fixtures.frame() do
      declared = fixture.settings["design"].slots |> Map.keys() |> Enum.sort()
      assert declarations!(fixture.settings).slots |> Map.keys() |> Enum.sort() == declared

      value = value(fixture)
      assert value.context.bindings == fixture.bindings
    end

    # One document in two cells, each bound to its own source under its own field names.
    design = fixture("line").settings["design"]

    source = fn name, k ->
      rows = for i <- 0..9, do: %{"at" => DateTime.add(@t0, i * 60), name => i * k}
      Page.source(%{"at" => %{type: :time}, name => %{type: :number}}, rows)
    end

    cell = fn src, field ->
      %{
        module: Macaw.Frame,
        settings: %{"design" => design},
        slots: %{"series" => %{source: src, fields: %{"t" => "at", "v" => field}}}
      }
    end

    page =
      Page.new(
        sources: %{"abc" => source.("cpu", 1), "def" => source.("mem", 3)},
        cells: %{"one" => cell.("abc", "cpu"), "two" => cell.("def", "mem")}
      )
      |> Page.start()

    one = page.values["one"]
    two = page.values["two"]
    assert one.context.bindings["series"] == %{"t" => "at", "v" => "cpu"}
    assert two.context.bindings["series"] == %{"t" => "at", "v" => "mem"}
    assert Columns.read(one.slots["series"].table, "cpu") == Enum.map(0..9, & &1)
    assert Columns.read(two.slots["series"].table, "mem") == Enum.map(0..9, &(&1 * 3))
    assert one.faults == [] and two.faults == []
    refute Macaw.Frame.Render.svg(one.drawing) == Macaw.Frame.Render.svg(two.drawing)
  end

  defp frame(kind, scales), do: %{kind: kind, scales: scales}

  # data-slot-roles-rule
  @tag verifies: ["spec/05-data-and-state.md#data-slot-roles-rule"]
  test "for each first-cut layer kind, a fixture's slot declares exactly the roles its channels read with the requirements of this table; two layers requiring different types of one role are refused at the second's channel; a field only a step produces is no role; a channel through an adopted scale requires the owner's type",
    do: data_slot_roles_rule()

  defp data_slot_roles_rule do
    time = frame("cartesian", %{"x" => %{kind: :time}, "y" => %{kind: :linear}})
    band = frame("cartesian", %{"x" => %{kind: :band}, "y" => %{kind: :linear}})
    linear = frame("cartesian", %{"x" => %{kind: :linear}, "y" => %{kind: :log}})

    one = fn frame, layer, fields ->
      %{
        slots: %{"s" => %{fields: fields}},
        frames: %{"main" => frame},
        layers: [Map.put(layer, :data, "s")]
      }
    end

    cases = [
      # a time scale, a numeric scale, a series channel optional as the channel is
      {one.(time, %{kind: "line", channels: %{"x" => "t", "y" => "v", "series" => "h"}}, [
         "t",
         "v",
         "h"
       ]),
       %{
         "t" => req([:time]),
         "v" => req([:number]),
         "h" => req([:category, :text], optional: true)
       }},
      {one.(time, %{kind: "area", channels: %{"x" => "t", "y" => "v"}}, ["t", "v"]),
       %{"t" => req([:time]), "v" => req([:number])}},
      {one.(time, %{kind: "percentile_band", channels: %{"x" => "t", "median" => "m"}}, ["t", "m"]),
       %{"t" => req([:time]), "m" => req([:number])}},
      # a band scale, a constant no role
      {one.(
         band,
         %{kind: "rect", channels: %{"x0" => "k", "x1" => "k", "y0" => 0, "y1" => "n"}},
         ["k", "n"]
       ), %{"k" => req([:category, :text]), "n" => req([:number])}},
      {one.(time, %{kind: "rule", channels: %{"x" => "t"}}, ["t"]), %{"t" => req([:time])}},
      {one.(time, %{kind: "x_band", channels: %{"x0" => "a", "x1" => "b"}}, ["a", "b"]),
       %{"a" => req([:time]), "b" => req([:time])}},
      # a size read with no scale between is a number
      {one.(linear, %{kind: "symbol", channels: %{"x" => "x", "y" => "y", "value" => "s"}}, [
         "x",
         "y",
         "s"
       ]),
       %{"x" => req([:number]), "y" => req([:number]), "s" => req([:number], optional: true)}},
      {one.(linear, %{kind: "text", channels: %{"x" => "x", "y" => "y"}}, ["x", "y"]),
       %{"x" => req([:number]), "y" => req([:number])}},
      # a polar frame's band angle and linear radius
      {one.(
         frame("polar", %{"angle" => %{kind: :band}, "r" => %{kind: :linear}}),
         %{kind: "rose", channels: %{"angle" => "k", "value" => "n"}},
         ["k", "n"]
       ), %{"k" => req([:category, :text]), "n" => req([:number], optional: true)}},
      # a geographic frame's positions, with no position scale between
      {one.(
         %{kind: "geographic", projection: %{type: "mercator"}},
         %{kind: "circle", channels: %{"x" => "lon", "y" => "lat"}},
         ["lon", "lat"]
       ), %{"lon" => req([:number]), "lat" => req([:number])}},
      # the document's own requires: a window role is a time or number, a window
      {%{
         one.(time, %{kind: "line", channels: %{"x" => "t", "y" => "v"}}, ["t", "v"])
         | slots: %{"s" => %{fields: ["t", "v"], requires: %{"t" => [:window]}}}
       }, %{"t" => req([:time], window: true), "v" => req([:number])}}
    ]

    for {design, expected} <- cases do
      assert roles(design, "s") == expected, inspect(design.layers)
    end

    # Two layers requiring different types of one role are refused at the second's channel.
    clash = %{
      slots: %{"s" => %{fields: ["k", "v"]}},
      frames: %{"main" => frame("cartesian", %{"x" => %{kind: :band}, "y" => %{kind: :linear}})},
      layers: [
        %{kind: "rect", data: "s", channels: %{"x0" => "k", "x1" => "k", "y0" => 0, "y1" => "v"}},
        %{kind: "symbol", data: "s", channels: %{"x" => "v", "y" => "k"}}
      ]
    }

    assert {:error, faults} = Component.declarations(Macaw.Frame, %{"design" => clash})

    assert {["design", :layers, 1, :channels, "x"],
            {:role_type, "s", "v", [:number], [:category, :text]}} in faults

    value = Macaw.Frame.init(%{"design" => clash}, context(fixture("bar"), []))

    assert Enum.any?(
             value.faults,
             &match?({["design", :layers, 1, :channels, _], {:role_type, _, _, _, _}}, &1)
           )

    # A field only a step produces is no role: a sum's column is the step's output.
    summed = %{
      slots: %{"s" => %{fields: ["t", "v"]}},
      frames: %{"main" => time},
      layers: [
        %{
          kind: "line",
          data: %{slot: "s", steps: [%{op: "sum", field: "v", by: "t"}]},
          channels: %{"x" => "t", "y" => "sum"}
        }
      ]
    }

    assert roles(summed, "s") |> Map.keys() |> Enum.sort() == ["t", "v"]
    assert roles(summed, "s")["v"].type == @all

    # A channel through an adopted scale requires the owner's type (spec/03 §2.5, #141).
    adopted = %{
      slots: %{"s" => %{fields: ["t", "v"]}},
      frames: %{
        "main" => Map.put(time, :box, [0, 0, 1, 0.5]),
        "lower" =>
          frame("cartesian", %{"x" => {:frame, "main", "x"}, "y" => %{kind: :linear}})
          |> Map.put(:box, [0, 0.5, 1, 0.5])
      },
      layers: [%{kind: "line", data: "s", frame: "lower", channels: %{"x" => "t", "y" => "v"}}]
    }

    assert roles(adopted, "s") == %{"t" => req([:time]), "v" => req([:number])}
  end

  defp series_design(requires) do
    %{
      slots: %{"s" => %{fields: ["t", "v"], requires: requires}},
      frames: %{"main" => frame("cartesian", %{"x" => %{kind: :time}, "y" => %{kind: :linear}})},
      layers: [%{kind: "line", data: "s", channels: %{"x" => "t", "y" => "v"}}]
    }
  end

  # data-binding-rule
  @tag verifies: ["spec/05-data-and-state.md#data-binding-rule"]
  test "on a test surface, binding a fixture's slot to a source whose schema lacks a role's field, gives it another type or misses its window field is each a validation fault at the cell's slot and role, all at once, and the cell renders invalid with nothing fetched; an unbound window role reads the window field; a document requiring a fact the schema lacks is the Frame's invalid at the slot",
    do: data_binding_rule()

  defp data_binding_rule do
    design = series_design(%{"t" => [:window]})

    rows =
      for i <- 0..4,
          do: %{
            "at" => DateTime.add(@t0, i * 60),
            "other" => DateTime.add(@t0, i),
            "v" => i,
            "label" => "x"
          }

    sources = %{
      "good" =>
        Page.source(
          %{
            "at" => %{type: :time, window: true},
            "other" => %{type: :time},
            "v" => %{type: :number, unit: "ms"},
            "label" => %{type: :category}
          },
          rows
        )
    }

    cell = fn fields ->
      %{
        module: Macaw.Frame,
        settings: %{"design" => design},
        slots: %{"s" => %{source: "good", fields: fields}}
      }
    end

    # A missing field, another type and a field that is not the window field: every
    # fault at once, at the cell's slot and role, and nothing fetched for the cell.
    page =
      Page.new(
        sources: sources,
        cells: %{
          "bad" => cell.(%{"t" => "other", "v" => "label"}),
          "worse" => cell.(%{"t" => "at", "v" => "gone"})
        }
      )
      |> Page.start()

    assert {["bad", "s", "t"], :not_window} in page.faults
    assert {["bad", "s", "v"], {:type, [:number], :category}} in page.faults
    assert {["worse", "s", "v"], {:missing, "gone"}} in page.faults
    assert page.fetches == []
    assert page.values == %{}

    # The cell renders invalid: a value given no delivery, under the host's own drawn
    # state, draws the notice in place of a drawing.
    held = Value.init(%{"design" => design}, Page.context(page, page.cells["bad"]))
    html = render(held, %{settings: %{"design" => design}}, drawn: :invalid)
    assert html =~ ~s(data-mw-drawn="invalid")

    # An unbound window role reads the window field.
    good = Page.new(sources: sources, cells: %{"ok" => cell.(%{"v" => "v"})}) |> Page.start()
    assert good.faults == []
    assert good.values["ok"].context.bindings["s"] == %{"t" => "at", "v" => "v"}
    assert good.values["ok"].faults == []
    assert good.values["ok"].drawing != nil

    # A document requiring a fact the schema lacks is the Frame's invalid at the slot.
    labeled = series_design(%{"t" => [:window], "v" => [:label]})
    schema = sources["good"].schema

    context =
      context(%{bindings: %{"s" => %{"t" => "at", "v" => "v"}}, schemas: %{"s" => schema}}, [])

    value = Macaw.Frame.init(%{"design" => labeled}, context)

    assert value.faults == [
             {["sources", "s", "requires", "v"], {:missing_attribute, "s", "v", :label}}
           ]

    delivered = Macaw.Frame.delivery(value, "s", Delivery.new!(sources["good"].table))
    assert delivered.drawing == nil
    assert Macaw.Frame.Value.drawn(delivered) == :invalid
  end

  # data-graphs-rule
  @tag verifies: ["spec/05-data-and-state.md#data-graphs-rule"]
  test "a hierarchy fixture binds one slot with id and parent roles and draws its tree; a network fixture binds links with source, target and value and an optional nodes slot; without nodes the nodes are the links' distinct ends; a link to a missing node draws no edge and is counted, never raised; a pick on a node carries the node slot's declared identity",
    do: data_graphs_rule()

  defp data_graphs_rule do
    plot = frame("cartesian", %{"x" => %{kind: :linear}, "y" => %{kind: :linear}})

    hierarchy = %{
      slots: %{"tree" => %{fields: ["id", "parent", "size"]}},
      frames: %{"main" => plot},
      layers: [
        %{
          kind: "rect",
          data: %{slot: "tree", steps: [%{op: "treemap", id: "id", by: "parent", field: "size"}]},
          channels: %{"x0" => "x0", "x1" => "x1", "y0" => "y0", "y1" => "y1"}
        }
      ]
    }

    assert %{"id" => %{identity: true}, "parent" => %{optional: true}} = roles(hierarchy, "tree")

    tree_rows = [
      %{"id" => "root", "parent" => nil, "size" => nil},
      %{"id" => "a", "parent" => "root", "size" => 3},
      %{"id" => "b", "parent" => "root", "size" => 5}
    ]

    tree_schema =
      Schema.new!(%{
        "id" => %{type: :category, identity: true},
        "parent" => %{type: :category},
        "size" => %{type: :number}
      })

    tree = drawn(hierarchy, %{"tree" => {tree_schema, tree_rows}})
    assert tree.faults == []
    assert [%{kind: "rect", table: laid}] = tree.drawing.layers
    assert Macaw.Data.Table.size(laid) == 3

    network = fn nodes? ->
      step = %{op: "force", fields: ["source", "target"], field: "value"}
      step = if nodes?, do: Map.put(step, :nodes, "nodes"), else: step

      %{
        slots:
          Map.merge(
            %{"links" => %{fields: ["source", "target", "value"]}},
            if(nodes?, do: %{"nodes" => %{fields: ["id", "label"]}}, else: %{})
          ),
        interaction: %{pick: true},
        frames: %{"main" => plot},
        layers: [
          %{
            kind: "circle",
            data: %{slot: "links", steps: [step]},
            channels: %{"x" => "x", "y" => "y"}
          }
        ]
      }
    end

    links = roles(network.(true), "links")
    assert %{"source" => _, "target" => _, "value" => %{type: [:number], optional: true}} = links
    assert %{"id" => %{identity: true}} = roles(network.(true), "nodes")

    link_schema =
      Schema.new!(%{
        "source" => %{type: :category},
        "target" => %{type: :category},
        "value" => %{type: :number}
      })

    node_schema =
      Schema.new!(%{"id" => %{type: :category, identity: true}, "label" => %{type: :text}})

    link_rows = [
      %{"source" => "a", "target" => "b", "value" => 1},
      %{"source" => "b", "target" => "c", "value" => 2}
    ]

    # Without nodes the nodes are the links' distinct ends.
    bare = drawn(network.(false), %{"links" => {link_schema, link_rows}})
    assert bare.faults == []
    [%{table: nodes}] = bare.drawing.layers
    assert Columns.read(nodes, "id") |> Enum.sort() == ["a", "b", "c"]

    # With a nodes slot: a pick on a node carries the nodes slot's declared identity.
    node_rows = [
      %{"id" => "a", "label" => "A"},
      %{"id" => "b", "label" => "B"},
      %{"id" => "c", "label" => "C"}
    ]

    full =
      drawn(network.(true), %{
        "links" => {link_schema, link_rows},
        "nodes" => {node_schema, node_rows}
      })

    assert full.faults == []
    [first | _] = Events.items(full.drawing)
    assert %{"id" => _} = first.identity
    assert {:ok, %{name: "pick", identity: %{"id" => _}}} = Events.click(full, first.item)

    # A link to a missing node is never raised: the layer's step answers it as a value
    # at its path (spec/04 §7.2, `{:unknown_node, id}`), and the drawing is kept.
    missing = [%{"id" => "a", "label" => "A"}, %{"id" => "b", "label" => "B"}]

    lost =
      drawn(network.(true), %{
        "links" => {link_schema, link_rows},
        "nodes" => {node_schema, missing}
      })

    assert Enum.any?(lost.faults, &match?({["design", :layers, 0 | _], {:unknown_node, "c"}}, &1)) or
             Enum.any?(lost.faults, fn {_path, reason} -> inspect(reason) =~ "unknown_node" end)
  end

  defp drawn(design, slots) do
    schemas = Map.new(slots, fn {slot, {schema, _rows}} -> {slot, schema} end)

    bindings =
      Map.new(design.slots, fn {slot, %{fields: fields}} -> {slot, Map.new(fields, &{&1, &1})} end)

    context = context(%{bindings: bindings, schemas: schemas}, size: {400, 300})

    Enum.reduce(Enum.sort(slots), Macaw.Frame.init(%{"design" => design}, context), fn {slot,
                                                                                        {_s, rows}},
                                                                                       value ->
      Macaw.Frame.delivery(value, slot, Delivery.new!(rows))
    end)
  end
end
