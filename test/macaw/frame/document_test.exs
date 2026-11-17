defmodule Macaw.Frame.DocumentTest do
  # The frame document type (spec/02 §1, §9, §13.2): its behaviors, kinds, facets, types,
  # merge rules, color profile and version line, over the fixture designs.
  use ExUnit.Case, async: true

  alias Macaw.Frame.{Document, Fact}
  alias Macaw.Frame.Document.{Migration, Schema}
  alias Macaw.Frame.Test.{Designs, Work}
  alias Macaw.Layers.{Color, Fragment, Var}

  @design %{frames: %{"main" => %{kind: "cartesian"}}}

  defp at(path, value), do: put_in(base(), Enum.map(path, &access/1), value)

  defp access(i) when is_integer(i), do: Access.at(i)
  defp access(key), do: Access.key(key, %{})

  defp base do
    %{
      slots: %{"s" => %{fields: ["t", "v"]}},
      vars: %{"u" => %{type: :number, default: 1}},
      frames: %{"main" => %{kind: "cartesian", scales: %{"x" => %{kind: :linear}}}},
      layers: [%{kind: "line", data: "s", channels: %{"x" => "t"}}]
    }
  end

  defp faults(design) do
    case Document.check(design) do
      {:ok, _design} -> []
      {:error, faults} -> faults
    end
  end

  # document-behaviors
  @tag verifies: ["spec/02-document.md#document-behaviors"]
  test "Macaw.Frame.Document implements Macaw.Layers.Document, Version, Fragment and Form, its root/0 is :design, and Document.check/2 of a valid design built in Elixir is {:ok, design} with no form written",
    do: document_behaviors()

  defp document_behaviors do
    # Each behavior's callbacks, the optional ones this type answers among them; the
    # compiler's @impl checks hold every one to its behavior.
    callbacks = [
      validate: 1,
      current: 0,
      step: 2,
      root: 0,
      key: 2,
      identity: 2,
      kinds: 0,
      wrapper: 1,
      place: 3,
      holes: 3,
      bind_holes: 4,
      merge: 3,
      normalize: 4,
      under: 3,
      tags: 0,
      keys: 0,
      atoms: 0,
      encode_value: 1,
      decode_value: 2,
      name_map?: 1
    ]

    {:module, Document} = Code.ensure_loaded(Document)
    for {name, arity} <- callbacks, do: assert(function_exported?(Document, name, arity))

    assert Document.root() == :design

    for {_name, design} <- Designs.all() do
      assert Macaw.Layers.Document.check(design, Document) == {:ok, design}
    end
  end

  # document-kinds
  @tag verifies: ["spec/02-document.md#document-kinds"]
  test "Schema.kinds/0 lists every node kind of the table, :design first, and describe/1 answers a key spec for every key of every kind",
    do: document_kinds()

  defp document_kinds do
    kinds = Schema.kinds()
    assert hd(kinds) == :design

    for kind <-
          [:meta, :slot, :var, :theme, :style, :paint, :defaults, :grid, :interaction] ++
            [:frame, :layer, :label, :margin, :scale, :axis, :legend, :projection, :fit] ++
            [:facet, :layout, :viewport, :data, :channels, :layer_scales, :layer_offset] ++
            [:options, :layer_label, :tooltip, :stroke, :font, :text_layout, :effect] ++
            [:marker, :curve, :stop, :style_transition, :part_transition] ++
            [:style_animation, :style_enter, :style_exit, :kind_defaults, :transition] ++
            [:ticks, :measure, :step] do
      assert kind in kinds
    end

    for kind <- kinds, spec <- Schema.describe(kind) do
      assert Map.keys(spec) |> Enum.sort() == [
               :default,
               :facet,
               :key,
               :merge,
               :range,
               :required,
               :type
             ]

      assert Schema.key(kind, spec.key) == spec
    end

    assert Schema.describe(:nope) == {:error, [{[], {:enum, kinds}}]}
  end

  # document-facets-rule
  @tag verifies: ["spec/02-document.md#document-facets-rule"]
  test "every key spec carries exactly one of the five facets, and Schema.keys/2 answers a kind's keys of a facet in table order",
    do: document_facets()

  defp document_facets do
    for kind <- Schema.kinds(), spec <- Schema.describe(kind) do
      assert spec.facet in [:binding, :channel, :geometry, :style, :content]
    end

    for kind <- Schema.kinds(), facet <- Schema.facets() do
      in_order = for spec <- Schema.describe(kind), spec.facet == facet, do: spec.key
      assert Schema.keys(kind, facet) == in_order
    end

    assert Schema.keys(:design, :binding) == [:slots, :vars, :interaction, :budget]
    assert Schema.keys(:design, :style) == [:theme, :styles, :defs, :defaults]
  end

  # document-types-rule
  @tag verifies: ["spec/02-document.md#document-types-rule"]
  test "each type of the table accepts its examples and refuses a value of another type with {:type, type} at its path; a variable and a fact are accepted at every position before application",
    do: document_types()

  defp document_types do
    # {path into base/0, a good value, a bad value, the type refused}
    cases = [
      {[:frames, "main", :z], 2, "two", :integer},
      {[:layout, :gap], 1.5, "wide", :number},
      {[:frames, "main", :clip], true, 1, :boolean},
      {[:frames, "main", :axes], [%{scale: "x", side: :bottom, prefix: "$"}], nil, nil},
      {[:layers, 0, :id], "first", 3, :name},
      {[:layout, :columns], [1, 2], 3, {:list, :number}},
      {[:frames, "main", :margin], %{top: 1}, 3, {:node, :margin}},
      {[:frames, "main", :kind], "polar", 3, :model},
      {[:budget], 500, -1, :budget},
      {[:budget], {:per_px, 0.5}, {:per_px, 0}, :budget},
      {[:meta, :name], "ok", 3, :text},
      {[:frames, "main", :background], {:color, "red"}, 3, :color},
      {[:frames, "main", :scales, "x", :domain], [0, :auto], 3, :extent},
      {[:frames, "main", :scales, "y"], {:frame, "main", "x"}, 3,
       {:one_of, [{:node, :scale}, :adopted]}},
      {[:styles, "s", :stroke, :width], {2, :pt}, {2, :parsec}, :size},
      {[:styles, "s", :stroke, :dash], [{1, :mm}, 2], nil, nil},
      {[:styles, "s", :font, :family], "Inter", 3, :font},
      {[:frames, "main", :scales, "x", :unknown], %{"any" => [1]}, nil, nil},
      {[:interaction, :brush], :x, :y, nil}
    ]

    for {path, good, bad, type} <- cases do
      assert faults(at(path, good)) == [], "#{inspect(path)} refused #{inspect(good)}"

      if type,
        do:
          assert(
            {path, {:type, type}} in faults(at(path, bad)),
            "#{inspect(path)} #{inspect(bad)}"
          )

      # A variable and a fact stand at every position before application.
      assert faults(at(path, Var.new("u"))) == []
      assert faults(at(path, %Fact{slot: "s", field: "v", key: :unit})) == []
    end

    assert {[:interaction, :brush], {:enum, [:x]}} in faults(at([:interaction, :brush], :y))
    dash = [:styles, "s", :stroke, :dash]
    assert {dash ++ [0], {:type, :length}} in faults(at(dash, [:font_size]))
    assert {[:layers, 0, :kind], {:type, :layer_kind}} in faults(at([:layers, 0, :kind], 3))
  end

  # document-merge-rule
  @tag verifies: ["spec/02-document.md#document-merge-rule"]
  test "key/2 answers the rule of the table for every key; two fragments each giving part of frames.main compose into one frame, their scales united and their axes concatenated",
    do: document_merge()

  defp document_merge do
    for kind <- Schema.kinds(), spec <- Schema.describe(kind) do
      assert %{merge: merge} = Document.key(kind, spec.key)
      assert merge == spec.merge
    end

    assert Document.key(:design, :layers).merge == :concat
    assert Document.key(:design, :slots).merge == :union
    assert Document.key(:design, :frames).merge == :deep
    assert Document.key(:design, :theme).merge == :override
    assert Document.key(:style, :stroke).merge == {:type, :style}

    a = %{
      frames: %{
        "main" => %{
          kind: "cartesian",
          scales: %{"x" => %{kind: :time}},
          axes: [%{scale: "x", side: :bottom}]
        }
      }
    }

    b = %{
      frames: %{
        "main" => %{scales: %{"y" => %{kind: :linear}}, axes: [%{scale: "y", side: :left}]}
      }
    }

    assert {:ok, %{frames: %{"main" => frame}}} = Document.compose(a, b)
    assert frame.kind == "cartesian"
    assert Map.keys(frame.scales) |> Enum.sort() == ["x", "y"]
    assert frame.axes == [%{scale: "x", side: :bottom}, %{scale: "y", side: :left}]
  end

  # document-profile-rule
  @tag verifies: ["spec/02-document.md#document-profile-rule"]
  test "a design holding a literal %Color{} in a fill validates under profile: :open and is {:literal_color, value} at that path under the default :roles",
    do: document_profile()

  defp document_profile do
    red = Color.rgb(200, 30, 30)
    design = Map.put(@design, :styles, %{"hot" => %{fill: %{type: :solid, color: red}}})

    assert {:ok, _design} = Document.check(design, profile: :open)

    assert Document.check(design) ==
             {:error, [{[:styles, "hot", :fill, :color], {:literal_color, red}}]}
  end

  # document-struct-leaf
  @tag verifies: ["spec/02-document.md#document-struct-leaf"]
  test "a variable standing for a whole node is never merged, validated inside or encoded as a map by compose, stack, validate or the forms",
    do: document_struct_leaf()

  defp document_struct_leaf do
    margin = Var.new("margin")
    lower = %{frames: %{"main" => %{kind: "cartesian", margin: %{top: 1}}}}
    higher = %{frames: %{"main" => %{margin: margin}}}

    assert %{frames: %{"main" => %{margin: ^margin}}} = Document.stack([lower, higher])

    assert {:ok, %{frames: %{"main" => %{margin: ^margin}}}} =
             Document.compose(%{frames: %{"main" => %{kind: "polar"}}}, higher)

    design =
      lower
      |> put_in([:frames, "main", :margin], margin)
      |> Map.put(:vars, %{"margin" => %{type: :term, default: %{top: 4}}})

    assert {:ok, ^design} = Document.check(design)
    assert {:ok, map} = Macaw.Layers.Form.to_map(design, Document)
    assert map["frames"]["main"]["margin"] == %{"$var" => "margin"}
    assert Macaw.Layers.Form.from_map(map, Document) == {:ok, design}
  end

  # document-meta-rule
  @tag verifies: ["spec/02-document.md#document-meta-rule"]
  test "meta's name and description accept a text with a variable hole, and a field hole there is {:invalid_for, :meta}",
    do: document_meta()

  defp document_meta do
    design = Map.merge(@design, %{vars: %{"host" => %{type: :text, default: "a"}}})

    good =
      Map.put(design, :meta, %{name: "Uptime \#{var(host)}", description: "for \#{var(host)}"})

    assert {:ok, _design} = Document.check(good)

    bad = Map.put(design, :meta, %{name: "\#{field(host)}", description: "\#{field(v)}"})

    assert Document.check(bad) ==
             {:error,
              [
                {[:meta, :description], {:invalid_for, :meta}},
                {[:meta, :name], {:invalid_for, :meta}}
              ]}
  end

  # document-versions-line
  @tag verifies: ["spec/02-document.md#document-versions-line"]
  test "current/0 is 1; an unstamped document reads as current; a stamp of 2 is {[], {:newer_schema, 2, 1}} with no other fault; canonical/1 turns atom names into strings and shorthands into parts, and is idempotent",
    do: document_versions_line()

  defp document_versions_line do
    assert Document.current() == 1
    json = ~s({"frames": {"main": {"kind": "cartesian"}}})
    assert Document.read(json) == {:ok, @design}

    assert Document.read(~s({"$version": 2, "frames": 7, "marks": []})) ==
             {:error, [{[], {:newer_schema, 2, 1}}]}

    elixir = %{frames: %{main: %{kind: :cartesian}}, styles: %{bad: %{fill: :red, curve: :step}}}
    canonical = Migration.canonical(elixir)

    assert canonical == %{
             frames: %{"main" => %{kind: "cartesian"}},
             styles: %{
               "bad" => %{fill: %{type: :solid, color: {:color, "red"}}, curve: %{type: :step}}
             }
           }

    assert Migration.canonical(canonical) == canonical

    for {_name, design} <- Designs.all() do
      assert Migration.canonical(design) == design
    end
  end

  # document-versions-limits
  @tag verifies: ["spec/02-document.md#document-versions-limits"]
  test "an axis asking 5,000 ticks is {:limit, :ticks, 1000, 5000} at its ticks; limits: [ticks: 100] tightens it; {:raise, 5_000} admits it; every gallery design passes the defaults",
    do: document_versions_limits()

  defp document_versions_limits do
    design = put_in(base(), [:frames, "main", :axes], [%{scale: "x", side: :bottom, ticks: 5000}])
    {:ok, json} = Macaw.Layers.Form.to_json(design, Document)
    at = [:frames, "main", :axes, 0, :ticks]

    assert Document.read(json) == {:error, [{at, {:limit, :ticks, 1000, 5000}}]}

    small = put_in(design, [:frames, "main", :axes, Access.at(0), :ticks], 500)
    {:ok, small_json} = Macaw.Layers.Form.to_json(small, Document)

    assert Document.read(small_json, limits: [ticks: 100]) ==
             {:error, [{at, {:limit, :ticks, 100, 500}}]}

    assert {:ok, _design} = Document.read(json, limits: [ticks: {:raise, 5_000}])

    # The gallery: the fixture designs and the catalog's fixtures (spec/13, spec/14 §1).
    catalogs = for f <- Macaw.Frame.Fixtures.catalog(), do: {f.name, f.settings["design"]}

    # Read with the Frame's registry, whose spatial steps the catalog names, and a host's
    # URL policy admitting the tile fixture's provider (§10.3).
    {:ok, urls} = Macaw.Layers.Url.Policy.new(schemes: ["https"], hosts: ["*.example.org"])
    opts = [registry: Macaw.Frame.__registry__(), urls: urls]

    for {_name, design} <- Designs.all() ++ catalogs do
      {:ok, json} = Macaw.Layers.Form.to_json(design, Document)
      assert {:ok, ^design} = Document.read(json, opts)
    end
  end

  # document-versions-atoms
  @tag verifies: ["spec/02-document.md#document-versions-atoms"]
  test "reading 2,000 documents with fresh key, kind, op, generator and category spellings makes no atom; an unknown key stays its string and is :unknown_key at its spelling",
    do: document_versions_atoms()

  # "Makes no atom" is checked on the input's own spellings, never the node's atom count,
  # which every process on the node moves: each spelling is fresh, and none exists after.
  defp document_versions_atoms do
    tag = "never_an_atom_#{System.unique_integer([:positive])}"
    words = fn n -> for part <- ~w(key kind model op gen cat), do: "#{part}_#{tag}_#{n}" end

    for n <- 1..2_000 do
      [key, kind, model, op, gen, cat] = words.(n)

      answer =
        Document.read(~s({"frames": {"main": {"kind": "#{model}"}}, "#{key}": 1,
              "slots": {"s": {"fields": ["#{cat}"]}},
              "layers": [{"kind": "#{kind}", "data": {"slot": "s", "steps": [{"op": "#{op}"}]},
                          "style": {"$generate": ["#{gen}", ["#{cat}"]]},
                          "channels": {"x": "#{cat}"}}]}))

      if n == 1, do: assert({[key], :unknown_key} in elem(answer, 1))
    end

    for n <- [1, 1_000, 2_000], word <- words.(n) do
      assert_raise ArgumentError, fn -> String.to_existing_atom(word) end
    end
  end

  # document-functions-schema
  @tag verifies: ["spec/02-document.md#document-functions-schema"]
  @tag :gate
  test "describe/1 answers every kind's specs in table order with the documented fields, and key/2 is a table lookup that builds no table per call",
    do: document_functions_schema()

  defp document_functions_schema do
    assert Enum.map(Schema.describe(:grid), & &1.key) == [:columns, :rows, :gap]
    assert hd(Schema.describe(:frame)).key == :kind
    assert Schema.default(:frame, :margin) == %{top: 20, right: 20, bottom: 30, left: 40}
    assert Schema.default(:frame, :kind) == nil
    assert Schema.column_types() == [:time, :number, :category, :text, :color, :point]

    assert Schema.style_sites() == [
             layer: :style,
             label: :style,
             axis: :style,
             legend: :style,
             layer_label: :style
           ]

    # A lookup costs the same whichever key: no table is built per call.
    {one, _spec} = Work.gate(fn -> Schema.key(:design, :frames) end)
    {other, _spec} = Work.gate(fn -> Schema.key(:scale, :zone) end)
    {missing, nil} = Work.gate(fn -> Schema.key(:scale, :nope) end)
    # Measured 2026-11-16: 76 reductions for each. A lookup builds nothing, whichever key.
    assert one <= 100 and other <= 100 and missing <= 100
  end

  # document-vars-text
  @tag verifies: ["spec/02-document.md#document-vars-text"]
  test ~S"parse/1 and unparse/1 are inverses over generated texts with every hole kind and escaped #{; Var.free reports a text's variable once at its key; an unclosed hole is {:template, :unterminated}",
    do: document_vars_text()

  defp document_vars_text do
    alias Macaw.Frame.Text

    texts = [
      "plain",
      "a \#{var(x)} b",
      "\#{field(f)}\#{fact(s, f, unit)}",
      "cost \\\#{literal} and \#{var(y)}",
      "two\nlines \#{var(x)}"
    ]

    for text <- texts do
      {:ok, parts} = Text.parse(text)
      assert Text.unparse(parts) == text
      assert Text.parse(Text.unparse(parts)) == {:ok, parts}
    end

    design =
      Map.merge(@design, %{
        vars: %{"x" => %{type: :text, default: "a"}},
        labels: [%{anchor: :title, text: "\#{var(x)} and \#{var(x)} again"}]
      })

    assert [%{name: "x", uses: [%{path: [:labels, 0, :text]}]}] = Var.free(Document, design)

    broken = Map.put(design, :labels, [%{anchor: :title, text: "open \#{var(x)"}])
    assert Document.check(broken) == {:error, [{[:labels, 0, :text], {:template, :unterminated}}]}
  end

  test "Fragment.kind/2 of the type reads the singular wrappers and the design keys" do
    assert Fragment.kind(Document, %{style: %{fill: :none}}) == :style
    assert Fragment.kind(Document, %{layer: %{kind: "line"}}) == :layer
    assert Fragment.kind(Document, %{budget: 500}) == :budget
    assert Fragment.kind(Document, %{layout: %{gap: 2}}) == :grid
  end

  # document-vars-choices
  @tag verifies: ["spec/02-document.md#document-vars-choices"]
  test "a choice on a variable resolves to the case of its value, its else case for any other and {:no_case, value} where none names it; its variables are free at its key and bound with the rest; it round-trips through the map and JSON forms; a layer, a label or a legend with show false draws nothing and its layer reads no rows; a string at an enumeration's place reads as the member it spells",
    do: document_vars_choices()

  defp document_vars_choices do
    alias Macaw.Frame.Document.Apply

    design = %{
      vars: %{
        "shape" => %{type: :category, values: ["a", "b", "c"], default: "a"},
        "curve" => %{type: :category, default: "step"},
        "points" => %{type: :term, default: false}
      },
      slots: %{"s" => %{fields: ["t", "v"]}},
      styles: %{"trace" => %{curve: %{type: Document.var(:curve)}}},
      frames: %{
        "main" => %{
          kind: "cartesian",
          scales: %{
            "x" => %{kind: :linear},
            "y" => %{
              kind: :linear,
              domain: Document.choose(:shape, %{"a" => [0, 10], :else => :auto})
            },
            "color" => %{kind: :ordinal}
          },
          legend: %{scale: "color", show: Document.choose(:shape, %{"b" => false, :else => true})}
        }
      },
      layers: [
        %{kind: "line", data: "s", channels: %{"x" => "t", "y" => "v"}, style: "trace"},
        %{
          kind: "circle",
          data: "s",
          channels: %{"x" => "t", "y" => "v"},
          show: Document.var(:points)
        }
      ],
      labels: [
        %{
          anchor: :title,
          text: "T",
          show: Document.choose(:shape, %{"c" => false, :else => true})
        }
      ]
    }

    # Resolved by the value, its else case, and a fault where no case names it.
    {:ok, a} = Apply.apply(design)
    assert a.frames["main"].scales["y"].domain == [0, 10]
    {:ok, b} = Apply.apply(design, vars: %{"shape" => "b"})
    assert b.frames["main"].scales["y"].domain == :auto
    assert b.frames["main"].legend.show == false

    strict =
      put_in(
        design,
        [:frames, "main", :scales, "y", :domain],
        Document.choose(:shape, %{"a" => [0, 1]})
      )

    assert Apply.apply(strict, vars: %{"shape" => "b"}) ==
             {:error, [{[:frames, "main", :scales, "y", :domain], {:no_case, "b"}}]}

    # Free at its key, bound with the rest.
    uses = for %{name: "shape", uses: uses} <- Document.free_vars(design), u <- uses, do: u.path
    assert [:frames, "main", :scales, "y", :domain] in uses
    assert [:labels, 0, :show] in uses

    # The forms.
    {:ok, map} = Macaw.Layers.Form.to_map(design, Document)
    assert Macaw.Layers.Form.from_map(map, Document) == {:ok, Migration.canonical(design)}
    {:ok, json} = Macaw.Layers.Form.to_json(design, Document)
    assert json =~ "$case"
    assert Document.read(json) == {:ok, Migration.canonical(design)}

    # The curve's string reads as its member.
    assert a.styles["trace"].curve.type == :step

    # Shown parts: no label, no legend, no points layer reading rows.
    # Socketless, so every layer draws as SVG whatever its budget (spec/10 §2.7).
    rows = for i <- 0..4, do: %{"t" => i, "v" => i}
    hidden = Macaw.Frame.Test.A11y.value(design, %{"s" => rows}, mode: :socketless)
    assert [%{kind: "line"}] = hidden.compiled.layers
    refute hidden.drawing.svg =~ "<circle"

    shown = %{design | vars: put_in(design.vars, ["points", :default], true)}

    assert Macaw.Frame.Test.A11y.value(shown, %{"s" => rows}, mode: :socketless).drawing.svg =~
             "<circle"

    c = %{design | vars: put_in(design.vars, ["shape", :default], "c")}
    c_value = Macaw.Frame.Test.A11y.value(c, %{"s" => rows})
    assert Macaw.Frame.Labels.shown(c_value.compiled.design.labels) == []
  end
end
