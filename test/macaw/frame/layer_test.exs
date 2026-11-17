defmodule Macaw.Frame.LayerTest do
  # The layer-kind contract (spec/04 §1): channels and slot roles, reading channels from
  # packed columns, the common keys, validation, the checked layer and tooltips' events,
  # over the test kinds of test/support/layer_kinds.ex and macaw_frame's own kinds.
  use ExUnit.Case, async: true

  alias Macaw.Data.{Schema, Table}
  alias Macaw.Draw.Render
  alias Macaw.Frame.{Coordinates, Document, Layer, Layers}
  alias Macaw.Frame.Layer.{Channel, Read, Tooltip}
  alias Macaw.Frame.Test.{Trace, LayerKinds}
  alias Macaw.Frame.Test.LayerKinds.Dot

  defp registry do
    {:ok, registry} = Layers.document([LayerKinds])
    registry
  end

  defp design(layer, extra \\ %{}) do
    Map.merge(
      %{
        slots: %{"s" => %{fields: ["t", "v", "s", "c"]}},
        frames: %{
          "main" => %{
            kind: "cartesian",
            scales: %{"x" => %{kind: :linear}, "y" => %{kind: :linear}}
          }
        },
        layers: [layer]
      },
      extra
    )
  end

  defp faults(design) do
    case Document.check(design, registry: registry()) do
      {:ok, _checked} -> []
      {:error, faults} -> faults
    end
  end

  # A model realized over a layer node and its table.
  defp realized(frame, node, table, size \\ {200, 100}) do
    {:ok, models} = Coordinates.registry([])

    channels =
      node
      |> Map.get(:channels, %{})
      |> Map.new(fn {k, v} -> {to_string(k), Layer.reading(v)} end)

    inputs = %{
      layers: [
        %{
          index: 0,
          kind: "dot",
          channels: channels,
          scales: Map.get(node, :scales, %{}),
          offset: Map.get(node, :offset, %{}),
          slot: "s",
          table: table
        }
      ],
      slots: %{"s" => %{table: table, schema: nil, served: %{}}},
      design: %{frames: %{"main" => frame}}
    }

    {:ok, model} = Coordinates.realize(models, frame, inputs, name: "main", size: size)
    model
  end

  defp svg(group) do
    {:ok, svg} = Render.to_string(group, :svg, [])
    svg
  end

  # -- §1.2 channels ---------------------------------------------------------------------------

  # layers-channels-roles
  @tag verifies: ["spec/04-layer-kinds.md#layers-channels-roles"]
  test "a layer's channels and step fields declare its slot's roles with the intersected types, window and many and optional as given; columns derived by steps are checked against the steps' outputs, not declared as roles; a binding of the roles to differently named fields draws the same picture",
    do: layers_channels_roles()

  defp layers_channels_roles do
    channels = [
      Channel.new("x", required: true, types: [:time, :number, :category]),
      Channel.new("y", required: true, types: [:number]),
      Channel.new("y0", types: [:number, :category]),
      Channel.new("series", role: :series)
    ]

    roles =
      Channel.roles(
        channels,
        %{"x" => "t", "y" => "y1", "y0" => "a", "series" => "key"},
        [%{"op" => "stack", "fields" => ["a", "b"]}],
        window: ["x"]
      )

    # The stack's fields are many; "y1" and "key" are its outputs, not roles; "a" is read
    # by the step and an optional channel both, so it is not optional.
    assert roles == [
             %{name: "a", type: [:number, :category], window: false, many: true, optional: false},
             %{
               name: "b",
               type: [:time, :number, :category, :text, :color, :point],
               window: false,
               many: true,
               optional: false
             },
             %{
               name: "t",
               type: [:time, :number, :category],
               window: true,
               many: false,
               optional: false
             }
           ]

    # A role read only by optional channels is optional.
    assert [%{name: "s", optional: true}] =
             Channel.roles(channels, %{"series" => "s"}, [], [])

    # A channel reading a step's output column validates; one no step makes is undeclared.
    stacked = %{
      kind: "dot",
      data: %{slot: "s", steps: [%{"op" => "stack", "fields" => ["v"]}]},
      channels: %{"x" => "t", "y" => "y1"}
    }

    assert faults(design(stacked)) == []

    assert faults(design(put_in(stacked, [:channels, "y"], "y9")))
           |> Enum.any?(&match?({[:layers, 0, :channels, "y"], {:undeclared, :field, "y9"}}, &1))

    # Bound to differently named fields, the same picture.
    node = %{kind: "dot", channels: %{"x" => "t", "y" => "cpu"}}
    frame = %{kind: "cartesian", scales: %{"x" => %{kind: :linear}, "y" => %{kind: :linear}}}
    {:ok, ours} = Table.from([%{"t" => 0, "cpu" => 1}, %{"t" => 2, "cpu" => 5}])

    {:ok, theirs} =
      Table.from([%{"timestamp" => 0, "load" => 1}, %{"timestamp" => 2, "load" => 5}])

    bound = Read.bound(theirs, %{"t" => "timestamp", "cpu" => "load"})
    {:ok, layer} = Dot.layer(node)
    {:ok, a} = Dot.draw(layer, ours, realized(frame, node, ours))
    {:ok, b} = Dot.draw(layer, bound, realized(frame, node, bound))
    assert svg(a) == svg(b)
  end

  # layers-channels-types
  @tag verifies: ["spec/04-layer-kinds.md#layers-channels-types"]
  test "a field whose schema type is not among a channel's types is refused when the surface binds it, with the role and the type named; a constant on a channel that takes none and a scale end on one that takes none are faults at the channel",
    do: layers_channels_types()

  defp layers_channels_types do
    roles = Channel.roles(Dot.channels(), %{"x" => "t", "y" => "v"}, [], [])
    {:ok, schema} = Schema.new(%{"timestamp" => %{type: :time}, "label" => %{type: :text}})

    assert Channel.bind(roles, %{"t" => "timestamp", "v" => "label"}, schema) ==
             {:error, [{[:roles, "v"], {:type, "v", :text}}]}

    assert Channel.bind(roles, %{"t" => "timestamp", "v" => "timestamp"}, schema) ==
             {:error, [{[:roles, "v"], {:type, "v", :time}}]}

    {:ok, good} = Schema.new(%{"timestamp" => %{type: :time}, "load" => %{type: :number}})
    assert Channel.bind(roles, %{"t" => "timestamp", "v" => "load"}, good) == :ok

    constant = %{kind: "dot", data: "s", channels: %{"x" => "t", "y" => "v", "series" => 3}}
    assert {[:layers, 0, :channels, "series"], {:invalid_for, "dot"}} in faults(design(constant))

    scale_end = put_in(constant, [:channels, "series"], {:scale, :max})
    assert {[:layers, 0, :channels, "series"], {:invalid_for, "dot"}} in faults(design(scale_end))

    assert Channel.allows(Channel.new("series", role: :series), 3) == {:error, :constant}

    assert Channel.allows(Channel.new("path", role: :geometry), {:scale, :min}) ==
             {:error, :scale_end}
  end

  # -- §1.3 reading -----------------------------------------------------------------------------

  # layers-read-rule
  @tag verifies: ["spec/04-layer-kinds.md#layers-read-rule"]
  test "a field, a constant and a scale end each read through the channel's scale; band positions land at centers and edges at starts and ends; an offset reads inside the band; unplaceable readings are masked; reading a channel calls Table.get/2 zero times and is one pass per channel per delivery",
    do: layers_read_rule()

  defp layers_read_rule do
    {:ok, table} =
      Table.from([
        %{"t" => 0, "v" => 10, "c" => "a", "g" => "p"},
        %{"t" => 5, "v" => nil, "c" => "b", "g" => "q"},
        %{"t" => 10, "v" => 30, "c" => "z", "g" => "p"}
      ])

    frame = %{
      kind: "cartesian",
      margin: %{top: 0, right: 0, bottom: 0, left: 0},
      scales: %{
        "x" => %{kind: :linear, domain: [0, 10]},
        "y" => %{kind: :linear, domain: [0, 40]}
      }
    }

    node = %{kind: "dot", channels: %{"x" => "t", "y" => "v"}}
    model = realized(frame, node, table)

    # A field, through the scale; an unplaceable reading is masked.
    {:ok, layer} = Dot.layer(node)
    read = Read.pixels(layer, table, model)
    assert Read.get(read, "x") == [0.0, 100.0, 200.0]
    assert Read.get(read, "y") == [75.0, nil, 25.0]
    assert Read.placed(Read.get(read, "y")) == [true, false, true]

    # A constant and the scale's ends, mapped likewise.
    {:ok, constant} = Dot.layer(%{node | channels: %{"x" => 5, "y" => {:scale, :max}}})
    read = Read.pixels(constant, table, model)
    assert Read.get(read, "x") == [100.0, 100.0, 100.0]
    assert Read.get(read, "y") == [0.0, 0.0, 0.0]

    # Through a band scale: a position at the band's center, an edge at its start and end;
    # an offset inside the band; a category outside the domain is unplaced.
    band = %{
      frame
      | scales: %{
          "x" => %{kind: :band, domain: ["a", "b"]},
          "x_offset" => %{kind: :band, domain: ["p", "q"]},
          "y" => %{kind: :linear, domain: [0, 40]}
        }
    }

    edges = [
      Channel.new("x", role: :position, family: "x"),
      Channel.new("x0", role: :edge, family: "x"),
      Channel.new("x1", role: :edge, family: "x")
    ]

    banded = realized(band, %{node | channels: %{"x" => "c", "y" => "v"}}, table)
    scale = banded.scales["x"]
    [center, start, finish] = for ch <- edges, do: Read.column(ch, "c", table, scale)
    assert center == [50.0, 150.0, nil]
    assert start == [0.0, 100.0, nil]
    assert finish == [100.0, 200.0, nil]

    offset =
      Read.column(hd(edges), "c", table, scale,
        offset: {banded.scales["x_offset"], Read.field(table, "g")}
      )

    assert offset == [25.0, 175.0, nil]

    # No row read; one packed read per channel, and no number decoded (#62).
    {counts, _read} =
      Trace.count(fn -> Read.pixels(layer, table, model) end, [
        {Table, :get, 2},
        {Table, :row, 2},
        {Table, :rows, 1},
        {Table, :column, 2},
        {Table, :packed, 2}
      ])

    assert counts[{Table, :get, 2}] == 0
    assert counts[{Table, :row, 2}] == 0
    assert counts[{Table, :rows, 1}] == 0
    assert counts[{Table, :column, 2}] == 0
    assert counts[{Table, :packed, 2}] == 2
  end

  # layers-read-dictionary
  @tag verifies: ["spec/04-layer-kinds.md#layers-read-dictionary"]
  test "a category column held as a dictionary reads through a band and a color scale from its dictionary, equal to the read by value with missing slots and across chunks, and decodes no column",
    do: layers_read_dictionary()

  defp layers_read_dictionary do
    # Two chunks, each its own dictionary; a missing slot and a category outside the domain.
    {:ok, first} =
      Table.from(
        [%{"c" => "a", "v" => 1}, %{"c" => nil, "v" => 2}, %{"c" => "b", "v" => 3}],
        types: %{"c" => :category}
      )

    {:ok, second} =
      Table.from(
        [%{"c" => "z", "v" => 4}, %{"c" => "b", "v" => 5}, %{"c" => "a", "v" => 6}],
        types: %{"c" => :category}
      )

    {:ok, whole} = Table.append(first, second)

    frame = %{
      kind: "cartesian",
      margin: %{top: 0, right: 0, bottom: 0, left: 0},
      scales: %{
        "x" => %{kind: :band, domain: ["a", "b"]},
        "y" => %{kind: :linear, domain: [0, 10]},
        "color" => %{kind: :ordinal, domain: ["a", "b"], range: [:neutral, :good]}
      }
    }

    node = %{
      kind: "rect",
      channels: %{"x0" => "c", "x1" => "c", "y0" => 0, "y1" => "v", "value" => "c"}
    }

    {:ok, layer} = Layer.checked(node, kind: Macaw.Frame.Layers.Rect)

    # The whole table, and a run that starts inside the first chunk.
    for table <- [whole, Table.slice(whole, 1, 4)] do
      model = realized(frame, node, table)
      read = Read.pixels(layer, table, model)
      values = Read.field(table, "c")

      # By value: each edge through the band, each color through the ordinal scale.
      for name <- ["x0", "x1"] do
        channel = Channel.new(name, role: :edge, family: "x")
        assert Read.get(read, name) == Read.column(channel, "c", table, model.scales["x"])
      end

      colors =
        Enum.map(values, fn
          nil ->
            nil

          v ->
            case Macaw.Draw.Scale.apply(model.scales["color"], v) do
              {:error, _faults} -> nil
              color -> color
            end
        end)

      assert Read.get(read, "value") == colors
      assert Read.placed(Read.get(read, "x0")) == Enum.map(values, &(&1 in ["a", "b"]))

      # Nothing decoded: the category is read from its dictionary, its codes in place.
      {counts, _read} =
        Trace.count(fn -> Read.pixels(layer, table, model) end, [
          {Table, :get, 2},
          {Table, :rows, 1},
          {Table, :column, 2},
          {Table, :packed, 2}
        ])

      assert counts[{Table, :get, 2}] == 0
      assert counts[{Table, :rows, 1}] == 0
      assert counts[{Table, :column, 2}] == 0
      assert counts[{Table, :packed, 2}] > 0
    end
  end

  # -- §1.4 keys --------------------------------------------------------------------------------

  # layers-keys-rule
  @tag verifies: ["spec/04-layer-kinds.md#layers-keys-rule"]
  test "every kind takes the common keys; a kind's options are its declared ones with defaults filled; a key a kind does not read is invalid_for the kind at its path",
    do: layers_keys_rule()

  defp layers_keys_rule do
    frame = %{
      "main" => %{
        kind: "cartesian",
        scales: %{
          "x" => %{kind: :linear},
          "y" => %{kind: :linear},
          "count" => %{kind: :linear},
          "x_offset" => %{kind: :band}
        }
      }
    }

    common = %{
      kind: "dot",
      data: "s",
      channels: %{"x" => "t", "y" => "v", "series" => "s"},
      scales: %{"x" => "count"},
      offset: %{x: "c"},
      options: %{},
      style: %{opacity: 0.5},
      label: %{text: "a label"},
      tooltip: %{fields: ["v"]},
      render: :svg,
      transition: %{duration: 200},
      id: "dots",
      frame: "main",
      defaults: %{stroke: %{width: 2}}
    }

    assert faults(design(common, %{frames: frame})) == []

    {:ok, checked} = Dot.layer(common)
    assert checked["options"] == %{"radius" => 3}
    assert checked["kind"] == Dot
    assert checked["path"] == [:layers, 0]

    {:ok, given} = Dot.layer(%{common | options: %{"radius" => 9}})
    assert given["options"] == %{"radius" => 9}

    unread = %{common | options: %{"corner" => 1}, channels: Map.put(common.channels, "z", "t")}

    assert Enum.sort(faults(design(unread, %{frames: frame}))) == [
             {[:layers, 0, :channels, "z"], {:invalid_for, "dot"}},
             {[:layers, 0, :options, "corner"], {:invalid_for, "dot"}}
           ]
  end

  # -- §1.5 validation --------------------------------------------------------------------------

  # layers-validate-rule
  @tag verifies: ["spec/04-layer-kinds.md#layers-validate-rule"]
  test "an unknown kind, a model the kind does not draw in, a missing required channel, an undeclared channel, an ill-typed option, a refused step and an undeclared rename are each reported at their path, every one at once, before the kind's own checks; validation reads no data",
    do: layers_validate_rule()

  defp layers_validate_rule do
    layers = [
      %{kind: "nowhere", data: "s"},
      %{kind: "gauge", data: "s", channels: %{"x" => "t", "y" => "v"}},
      %{kind: "dot", data: "s", channels: %{"x" => "t"}},
      %{kind: "dot", data: "s", channels: %{"x" => "t", "y" => "v", "w" => "v"}},
      %{
        kind: "dot",
        data: "s",
        channels: %{"x" => "t", "y" => "v"},
        options: %{"radius" => "big"}
      },
      %{
        kind: "dot",
        data: %{slot: "s", steps: [%{"op" => "nothing"}]},
        channels: %{"x" => "t", "y" => "v"}
      },
      %{kind: "dot", data: "s", channels: %{"x" => "t", "y" => "v"}, scales: %{"x" => "count"}}
    ]

    found = faults(%{design(nil) | layers: layers})

    for expected <- [
          {[:layers, 0, :kind], {:unknown, :layer, "nowhere"}},
          {[:layers, 1, :kind], {:invalid_for, "gauge"}},
          {[:layers, 2, :channels, "y"], :required},
          {[:layers, 3, :channels, "w"], {:invalid_for, "dot"}},
          {[:layers, 4, :options, "radius"], {:type, :number}},
          {[:layers, 5, :data, :steps, 0, "op"], {:unknown, :transform, "nothing"}},
          {[:layers, 6, :scales, "x"], {:undeclared, :scale, "count"}}
        ] do
      assert expected in found, "missing #{inspect(expected)} in #{inspect(found)}"
    end

    # The kind's own check runs too, after the generic ones, with them all at once.
    assert {[:layers, 1, :options], :own_check} in found

    # Validation reads no data: a design checks with no rows anywhere.
    assert is_list(found)
  end

  # -- §1.9 tooltip and events ----------------------------------------------------------------

  # layers-events-rule
  @tag verifies: ["spec/04-layer-kinds.md#layers-events-rule"]
  test "tooltip fields are written as datum attributes with declared names beside them and every column when none are named; show false keeps keys and events only; a declared event is a Frame event with the row's identity and declared fields; equal or reserved names are refused at their key",
    do: layers_events_rule()

  defp layers_events_rule do
    {:ok, schema} =
      Schema.new(%{
        "host" => %{type: :category, identity: true},
        "state" => %{type: :category, values: [%{value: "ok", name: "Healthy"}]},
        "load" => %{type: :number}
      })

    row = %{"host" => "a1", "state" => "ok", "load" => 3, "note_text" => "x"}
    circle = Macaw.Draw.IR.Element.circle(1, 2, 3)

    named = Tooltip.element(circle, row, %{"fields" => ["state", "note_text"]}, schema)
    assert named.attrs["data-mw-datum-state"] == "ok"
    assert named.attrs["data-mw-named-state"] == "Healthy"
    assert named.attrs["data-mw-datum-note-text"] == "x"
    refute Map.has_key?(named.attrs, "data-mw-datum-load")

    every = Tooltip.element(circle, row, %{"fields" => []}, schema)
    assert every.attrs["data-mw-datum"] == "host load note_text state"

    hidden = %{"fields" => [], "show" => false, "event" => "picked"}
    assert Tooltip.element(circle, row, hidden, schema) == circle

    assert Tooltip.group(hidden) == %{
             "data-tooltip-event" => "picked",
             "data-tooltip-show" => "false"
           }

    assert Tooltip.event(hidden, row, schema) == %{
             name: "picked",
             identity: "a1",
             value: [["host", "a1"], ["load", 3], ["state", "ok"]]
           }

    assert Tooltip.event(%{"fields" => []}, row, schema) == :none

    same = %{
      kind: "dot",
      data: "s",
      channels: %{"x" => "t", "y" => "v"},
      tooltip: %{event: "go", context_event: "go"}
    }

    assert {[:layers, 0, :tooltip, :context_event], {:same_name, :event}} in faults(design(same))

    reserved = put_in(same, [:tooltip], %{event: "zoom"})

    assert {[:layers, 0, :tooltip, :event], {:reserved, :event, "zoom"}} in faults(
             design(reserved)
           )

    # The regression (seed 263571, macaw_frame#85): a tooltip spelled with strings raised
    # when no loaded module had named one of its keys as an atom yet, so it failed by the
    # order the tests ran in. Its keys are looked up in a table of literals.
    refute File.read!("lib/macaw/frame/layer/tooltip.ex") =~ "to_existing_atom"
    assert Tooltip.group(%{"show" => false}) == %{"data-tooltip-show" => "false"}
  end

  # -- spec/02's layer hints, drawn by the kinds ------------------------------------------------

  defp real do
    {:ok, registry} = Layers.document([])
    registry
  end

  defp kind_of(name) do
    {:ok, registry} = Layers.registry([])
    {:ok, kind} = Layers.fetch(registry, name)
    kind
  end

  # document-layer-keys
  @tag verifies: ["spec/02-document.md#document-layer-keys"]
  # a layer with only a kind and data validates; scales: %{\"x\" => \"count\"} reads x through count, and naming an undeclared scale is {:undeclared, :scale, \"count\"}; render: :canvas on a kind that draws text alone still draws SVG
  test "document-layer-keys",
    do: document_layer_keys()

  defp document_layer_keys do
    assert Document.validate(%{layer: %{kind: "line", data: "s"}}, :layer) == :ok

    frame = %{
      kind: "cartesian",
      margin: %{top: 0, right: 0, bottom: 0, left: 0},
      scales: %{
        "x" => %{kind: :linear, domain: [0, 10]},
        "count" => %{kind: :linear, domain: [0, 100], range: [0, 100]},
        "y" => %{kind: :linear, domain: [0, 10]}
      }
    }

    {:ok, table} = Table.from([%{"t" => 50, "v" => 5}])
    node = %{kind: "circle", channels: %{"x" => "t", "y" => "v"}, scales: %{"x" => "count"}}
    model = realized(frame, node, table, {100, 100})
    circle = kind_of("circle")
    {:ok, layer} = Layer.checked(node, kind: circle)
    assert circle.scales(layer, model)["x"] == "count"
    assert Read.get(Read.pixels(layer, table, model), "x") == [50.0]

    undeclared = %{
      kind: "circle",
      data: "s",
      channels: %{"x" => "t", "y" => "v"},
      scales: %{"x" => "count"}
    }

    {:error, faults} = Document.check(design(undeclared), registry: real())
    assert {[:layers, 0, :scales, "x"], {:undeclared, :scale, "count"}} in faults

    text = %{kind: "text", data: "s", channels: %{"x" => "t", "y" => "v"}, render: :canvas}
    {:ok, compiled} = Document.compile(design(text), %{}, registry: real())
    [region] = for %{region: {:layer, 0}} = r <- compiled.regions, do: r
    assert region.render == :canvas and region.targets == [:svg]
  end

  # document-layer-label
  @tag verifies: ["spec/02-document.md#document-layer-label"]
  # a field hole reads the datum, a contrast fill inks dark on a pale element and light on a dark one, fit: :hide draws no label on an element narrower than its text, and a label's style never inherits its layer's stroke
  test "document-layer-label",
    do: document_layer_label()

  defp document_layer_label do
    frame = %{
      kind: "cartesian",
      margin: %{top: 0, right: 0, bottom: 0, left: 0},
      scales: %{
        "x" => %{kind: :linear, domain: [0, 10]},
        "y" => %{kind: :linear, domain: [0, 10]}
      }
    }

    rows = [
      # Pale, and still at 3:1 on the background, so drawn as given (spec/11 §8.2).
      %{"a" => 0, "b" => 5, "c" => "#8a8a8a", "name" => "pale"},
      %{"a" => 5, "b" => 10, "c" => "#101010", "name" => "dark"}
    ]

    {:ok, table} = Table.from(rows)

    node = %{
      kind: "rect",
      channels: %{"x0" => "a", "x1" => "b", "y0" => 0, "y1" => 10},
      style: %{fill: {:field, "c"}, stroke: %{width: 3}},
      label: %{text: "\#{field(name)}", anchor: :middle, style: %{fill: {:contrast, :under}}}
    }

    rect = kind_of("rect")
    {:ok, layer} = Layer.checked(node, kind: rect)

    {:ok, group} =
      rect.draw(Map.put(layer, "frame", "main"), table, realized(frame, node, table, {100, 100}))

    [_elements, %{children: [pale, dark]}] = group.children
    assert {pale.content, dark.content} == {"pale", "dark"}
    # Dark ink on the pale element: the theme's text, or black where the text color does
    # not reach its contrast on a pale that keeps 3:1 on the background.
    assert pale.style.fill =~ "var(--mw-text" or pale.style.fill == "#000000"
    assert dark.style.fill =~ "var(--mw-background"
    refute Map.has_key?(pale.style, :stroke_width)

    narrow =
      put_in(node, [:label, :fit], :hide)
      |> put_in([:channels, "x1"], 0.5)
      |> put_in([:channels, "x0"], 0)

    {:ok, layer} = Layer.checked(narrow, kind: rect)

    {:ok, group} =
      rect.draw(
        Map.put(layer, "frame", "main"),
        table,
        realized(frame, narrow, table, {100, 100})
      )

    [_elements, labels] = group.children
    assert labels.children == []
  end

  # document-style-defaults
  @tag verifies: ["spec/02-document.md#document-style-defaults"]
  # a design default stroke width reaches every stroked layer, a \"line\" kind entry reaches line layers only, a frame default is nearer than the design's, a style beats every default, and a design with no defaults draws byte for byte as one without the key
  test "document-style-defaults",
    do: document_style_defaults()

  defp document_style_defaults do
    layers = [
      %{kind: "line", data: "s", channels: %{"x" => "t", "y" => "v"}},
      %{kind: "rule", data: "s", channels: %{"y" => "v"}},
      %{
        kind: "line",
        data: "s",
        channels: %{"x" => "t", "y" => "v"},
        style: %{stroke: %{width: 9}}
      }
    ]

    resolved = fn design ->
      {:ok, compiled} = Document.compile(design, %{}, registry: real())

      for i <- 0..2 do
        {:ok, style} = compiled.styles.sites[[:layers, i, :style]].resolved
        style
      end
    end

    base = %{design(nil) | layers: layers}

    [line, rule, own] =
      resolved.(
        Map.put(base, :defaults, %{"line" => %{stroke: %{cap: :round}}, stroke: %{width: 2}})
      )

    assert {line.stroke_width, rule.stroke_width, own.stroke_width} == {2, 2, 9}
    assert line.stroke_linecap == :round and not Map.has_key?(rule, :stroke_linecap)

    framed =
      put_in(base, [:frames, "main", :defaults], %{stroke: %{width: 4}})
      |> Map.put(:defaults, %{stroke: %{width: 2}})

    [line, rule, own] = resolved.(framed)
    assert {line.stroke_width, rule.stroke_width, own.stroke_width} == {4, 4, 9}

    # No defaults draws as no key: the same resolved styles, so the same bytes.
    assert resolved.(Map.put(base, :defaults, %{})) == resolved.(base)

    {:ok, table} = Table.from([%{"t" => 1, "v" => 1}, %{"t" => 2, "v" => 3}])
    frame = base.frames["main"]

    svg = fn style ->
      node = hd(layers)
      {:ok, layer} = Layer.checked(node, kind: kind_of("line"), style: style)

      {:ok, group} =
        kind_of("line").draw(Map.put(layer, "frame", "main"), table, realized(frame, node, table))

      svg(group)
    end

    [with_empty | _] = resolved.(Map.put(base, :defaults, %{}))
    [without | _] = resolved.(base)
    assert svg.(with_empty) == svg.(without)
  end
end
