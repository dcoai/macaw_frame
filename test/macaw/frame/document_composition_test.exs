defmodule Macaw.Frame.DocumentCompositionTest do
  # Variables, facts, composition, typed fragments and the forms of the frame document
  # (spec/02 §7, §8, §11.1, §16; spec/14 §4, §9).
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Macaw.Data.Schema
  alias Macaw.Frame.{Document, Fact, TextForm}
  alias Macaw.Frame.Document.Apply
  alias Macaw.Frame.Test.{Designs, DocumentGen, Total}
  alias Macaw.Layers.{Bundle, Form, Store, Use, Var}

  @frame %{
    frames: %{
      "main" => %{kind: "cartesian", scales: %{"x" => %{kind: :linear}, "y" => %{kind: :linear}}}
    }
  }

  defp fetch_from(entries), do: fn id -> Map.fetch(entries, id) end

  # document-vars-term
  @tag verifies: ["spec/02-document.md#document-vars-term"]
  test "an undeclared variable is {:undeclared, :var, name}; a variable whose value is a variable is {:var_binding, name} at every use; a variable standing for a whole margin node takes a map value typed as a margin",
    do: document_vars_term()

  defp document_vars_term do
    margin = Var.new("margin")
    design = put_in(@frame, [:frames, "main", :margin], margin)

    assert Document.check(design) ==
             {:error, [{[:frames, "main", :margin], {:undeclared, :var, "margin"}}]}

    declared = Map.put(design, :vars, %{"margin" => %{type: :term}, "other" => %{type: :term}})
    twice = Map.put(declared, :labels, [%{anchor: :title, text: "\#{var(margin)}"}])

    assert Apply.apply(twice, vars: %{"margin" => Var.new("other")}) ==
             {:error,
              [
                {[:frames, "main", :margin], {:var_binding, "margin"}},
                {[:labels, 0, :text], {:var_binding, "margin"}}
              ]}

    assert {:ok, applied} = Apply.apply(declared, vars: %{"margin" => %{top: 4, left: 8}})
    assert applied.frames["main"].margin == %{top: 4, left: 8}

    assert Apply.apply(declared, vars: %{"margin" => %{top: "wide"}}) ==
             {:error, [{[:frames, "main", :margin, :top], {:type, :number}}]}
  end

  # document-vars-rule
  @tag verifies: ["spec/02-document.md#document-vars-rule"]
  test "a var declaration is checked by Parameter.check/1 under [:vars, name]; binding a var without a default to state is :bindable_without_default, and a :term var {:not_bindable, \"vars.<name>\"}",
    do: document_vars_rule()

  defp document_vars_rule do
    bad =
      Map.put(@frame, :vars, %{"n" => %{type: :number, default: "five"}, "k" => %{type: :lever}})

    assert Document.check(bad) ==
             {:error,
              [
                {[:vars, "k", :type],
                 {:enum, [:time, :number, :category, :text, :color, :point, :term]}},
                {[:vars, "n", :default], {:type, :number}}
              ]}

    design =
      Map.put(@frame, :vars, %{
        "unit" => %{type: :text},
        "any" => %{default: 1},
        "bins" => %{type: :number, default: 5}
      })

    assert Apply.bindings(design, %{"unit" => {:state, "u"}, "any" => {:state, "a"}}) ==
             {:error,
              [{["any"], {:not_bindable, "vars.any"}}, {["unit"], :bindable_without_default}]}

    assert Apply.bindings(design, %{"bins" => {:state, "b"}, "unit" => "ms"}) ==
             {:ok, %{"bins" => 5, "unit" => "ms", "any" => 1}}
  end

  # document-vars-facts
  @tag verifies: ["spec/02-document.md#document-vars-facts"]
  test "a label reading fact(\"primary\", \"latency\", :label) draws the schema's label; a fact of an undeclared field is {:undeclared_field, slot, field}; a list fact in a text is {:invalid_for, :text}; a schema without the attribute is {:missing_attribute, …}; a category field on a linear scale is {:invalid_for, :category} at the channel; a style mapping missing a declared value is {:uncovered, f, missing}",
    do: document_vars_facts()

  defp document_vars_facts do
    schema =
      Schema.new!(%{
        "t" => %{type: :category},
        "latency" => %{type: :number, label: "Latency"},
        "health" => %{type: :category, values: ["good", "sick"]}
      })

    design =
      Map.merge(@frame, %{
        slots: %{"primary" => %{fields: ["t", "latency", "health"]}},
        labels: [%{anchor: :title, text: "\#{fact(primary, latency, label)}"}]
      })

    assert {:ok, applied} = Apply.apply(design, schemas: %{"primary" => schema})
    assert [%{text: "Latency"}] = applied.labels

    undeclared =
      put_in(design, [:labels], [%{anchor: :title, text: "\#{fact(primary, nope, label)}"}])

    assert Document.check(undeclared) ==
             {:error, [{[:labels, 0, :text], {:undeclared_field, "primary", "nope"}}]}

    listed =
      put_in(design, [:labels], [%{anchor: :title, text: "\#{fact(primary, health, values)}"}])

    assert Document.check(listed) == {:error, [{[:labels, 0, :text], {:invalid_for, :text}}]}

    unit =
      put_in(design, [:labels], [%{anchor: :title, text: "\#{fact(primary, latency, unit)}"}])

    assert Apply.apply(unit, schemas: %{"primary" => schema}) ==
             {:error, [{[:labels, 0, :text], {:missing_attribute, "primary", "latency", :unit}}]}

    assert Macaw.Frame.Document.Facts.check(unit, %{"primary" => schema}) ==
             {:error,
              [
                {[:slots, "primary", :requires, "latency"],
                 {:missing_attribute, "primary", "latency", :unit}}
              ]}

    layered =
      Map.put(design, :layers, [
        %{
          kind: "symbol",
          data: "primary",
          channels: %{"x" => "t", "y" => "latency"},
          style: [{:field, "health"}]
        }
      ])

    assert Document.check_types(layered, %{"primary" => schema}) ==
             {:error, [{[:layers, 0, :channels, "x"], {:invalid_for, :category}}]}

    assert Macaw.Frame.Document.Coverage.check(layered, %{"primary" => schema}) ==
             {:error, [{[:layers, 0, :style], {:uncovered, "health", ["sick"]}}]}
  end

  # document-composition-ops
  @tag verifies: ["spec/02-document.md#document-composition-ops"]
  test "compose of two fragments declaring style \"series\" differently is :conflict at [:styles, \"series\"]; stack of the same two takes the higher; neither validates, and check/2 of the stacked result reports its faults by path",
    do: document_composition_ops()

  defp document_composition_ops do
    a = %{styles: %{"series" => %{opacity: 0.5}}}
    b = %{styles: %{"series" => %{opacity: 2, blend: :glow}}}

    assert Document.compose(a, b) == {:error, [{[:styles, "series"], :conflict}]}
    stacked = Document.stack([a, b])
    assert stacked == b

    assert Document.check(Map.merge(stacked, @frame)) ==
             {:error,
              [
                {[:styles, "series", :blend],
                 {:enum, [:normal, :multiply, :screen, :overlay, :darken, :lighten]}}
              ]}
  end

  # document-composition-use
  @tag verifies: ["spec/02-document.md#document-composition-use"]
  test "a site referencing a style with a local opacity, a mask of stroke and vars renaming color draws the referenced style's fill at the local opacity with the lower layer's stroke showing through; a missing ref is reported and its local still applies",
    do: document_composition_use()

  defp document_composition_use do
    entries = %{
      {:style, 1} => %{
        style: %{fill: %{type: :solid, color: Var.new("color")}, stroke: %{width: 4}}
      }
    }

    lower = %{style: %{stroke: %{type: :solid, color: {:color, "axis"}, width: 1}}}

    site = %Use{
      id: {:use, 1},
      ref: {:style, 1},
      local: %{style: %{opacity: 0.4}},
      mask: [[:style, :stroke]],
      vars: %{"color" => Var.new("hue")}
    }

    {:ok, placed, %{missing: []}} =
      Document.flatten(%{composite: %{uses: [site]}}, fetch_from(entries))

    stacked = Document.stack([lower, placed])

    assert stacked.style == %{
             fill: %{type: :solid, color: Var.new("hue")},
             opacity: 0.4,
             stroke: %{type: :solid, color: {:color, "axis"}, width: 1}
           }

    missing = %{site | ref: {:style, 9}}
    {:ok, alone, report} = Document.flatten(%{composite: %{uses: [missing]}}, fetch_from(entries))
    assert report.missing == [{{:style, 9}, {:use, 1}}]
    assert alone == %{style: %{opacity: 0.4}}
  end

  # document-composition-identity
  @tag verifies: ["spec/02-document.md#document-composition-identity"]
  test "a higher layer with a lower layer's id replaces it in place; an axis on the same scale and side replaces the lower axis; layers without ids append; grouping the stack differently gives the same list",
    do: document_composition_identity()

  defp document_composition_identity do
    a = %{
      layers: [%{kind: "line", id: "l"}, %{kind: "rule"}],
      frames: %{"main" => %{axes: [%{scale: "x", side: :bottom, ticks: 4}]}}
    }

    b = %{
      layers: [%{kind: "area", id: "l"}, %{kind: "text"}],
      frames: %{"main" => %{axes: [%{scale: "x", side: :bottom, ticks: 8}]}}
    }

    c = %{layers: [%{kind: "band"}]}

    stacked = Document.stack([a, b, c])
    assert Enum.map(stacked.layers, & &1.kind) == ["area", "rule", "text", "band"]
    assert stacked.frames["main"].axes == [%{scale: "x", side: :bottom, ticks: 8}]
    assert Document.stack([Document.stack([a, b]), c]) == stacked
    assert Document.stack([a, Document.stack([b, c])]) == stacked
  end

  # document-fragments-kinds
  @tag verifies: ["spec/02-document.md#document-fragments-kinds"]
  test "%{style: node} is :style, %{layer: node} :layer, %{composite: %{uses: []}} :composite, a whole design :design, and %{theme: t, styles: s} no kind; validate/2 of a style fragment with a reference to an undeclared style passes",
    do: document_fragments_kinds()

  defp document_fragments_kinds do
    kind = &Macaw.Layers.Fragment.kind(Document, &1)

    assert kind.(%{style: %{opacity: 1}}) == :style
    assert kind.(%{layer: %{kind: "line"}}) == :layer
    assert kind.(%{composite: %{uses: []}}) == :composite
    assert kind.(%{theme: "dark", styles: %{}}) == nil
    assert kind.(Designs.design("line")) == nil

    assert Document.validate(%{style: %{extends: "elsewhere", opacity: 0.5}}, :style) == :ok
    assert Document.validate(Designs.design("line"), :design) == :ok
  end

  # document-fragments-ids
  @tag verifies: ["spec/02-document.md#document-fragments-ids"]
  test "an id {:style, 3} at a layer's style validates and {:scale, 4} there is {:ref_kind, :style, :scale}; a deleted entry's id masks at its site and is reported in missing",
    do: document_fragments_ids()

  defp document_fragments_ids do
    layer = fn style -> Map.put(@frame, :layers, [%{kind: "line", style: style}]) end

    assert {:ok, _design} = Document.check(layer.({:style, 3}))

    assert Document.check(layer.({:scale, 4})) ==
             {:error, [{[:layers, 0, :style], {:ref_kind, :style, :scale}}]}

    site = %Use{id: {:use, 1}, local: layer.([{:style, 3}, %{opacity: 0.5}])}
    {:ok, flat, report} = Document.flatten(%{composite: %{uses: [site]}}, fn _id -> :error end)
    assert report.missing == [{{:style, 3}, [:layers, 0, :style, 0]}]
    assert flat.layers == [%{kind: "line", style: [%{opacity: 0.5}]}]
  end

  # document-fragments-store
  @tag verifies: ["spec/02-document.md#document-fragments-store"]
  test "a bundle exported with a composite and its referenced style and scale imports into a second memory store with every id relocated and the composite flattening to the same design",
    do: document_fragments_store()

  defp document_fragments_store do
    {:ok, first} = Store.Memory.start_link(types: [Document])
    {:ok, second} = Store.Memory.start_link(types: [Document])
    one = {Store.Memory, first}
    two = {Store.Memory, second}

    {:ok, style} =
      Store.put(one, %{id: nil, name: "bold", fragment: %{style: %{stroke: %{width: 3}}}})

    {:ok, scale} = Store.put(one, %{id: nil, name: "time", fragment: %{scale: %{kind: :time}}})

    composite = %{
      composite: %{
        uses: [
          %Use{id: {:use, 1}, local: %{frames: %{"main" => %{kind: "cartesian"}}}},
          %Use{id: {:use, 2}, ref: scale, key: "x"},
          %Use{id: {:use, 3}, local: %{layer: %{kind: "line", style: style}}}
        ]
      }
    }

    {:ok, root} = Store.put(one, %{id: nil, name: "chart", fragment: composite})

    fetch = fn store ->
      fn id ->
        with {:ok, entry} <- Store.get(store, id), do: {:ok, entry.fragment}, else: (_ -> :error)
      end
    end

    {:ok, before, %{missing: []}} = Document.flatten(composite, fetch.(one))

    {:ok, json} = Bundle.to_json(Bundle.export(one, root, "first"), [Document])
    {:ok, bundle} = Bundle.from_json(json, [Document])
    {:ok, %{ids: ids}} = Store.import(two, bundle)

    assert Map.keys(ids) |> Enum.sort() == Enum.sort([root, style, scale])
    {:ok, %{fragment: moved}} = Store.get(two, Map.fetch!(ids, root))
    {:ok, after_import, %{missing: []}} = Document.flatten(moved, fetch.(two))

    assert after_import == before
    assert before.frames["main"].scales == %{"x" => %{kind: :time}}
    assert [%{style: %{stroke: %{width: 3}}}] = before.layers
  end

  # document-fragments-composites
  @tag verifies: ["spec/02-document.md#document-fragments-composites"]
  test "a composite of a frame site, two layer sites and a keyed style site flattens to a design with the frame, both layers and styles[key]; a keyless style site is reported; a composite's defaults reach both layers; two copies of one design placed under keys a and b keep both sets of layers",
    do: document_fragments_composites()

  defp document_fragments_composites do
    uses = [
      %Use{id: {:use, 1}, local: %{frames: %{"main" => %{kind: "polar"}}}},
      %Use{id: {:use, 2}, local: %{layer: %{kind: "arc", id: "ring"}}},
      %Use{
        id: {:use, 3},
        local: %{layer: %{kind: "needle", id: "needle", defaults: %{stroke: %{width: 1}}}}
      },
      %Use{id: {:use, 4}, local: %{style: %{opacity: 0.5}}, key: "soft"},
      %Use{id: {:use, 5}, local: %{style: %{opacity: 0.2}}}
    ]

    composite = %{composite: %{uses: uses, defaults: %{stroke: %{width: 2, cap: :round}}}}
    {:ok, flat, report} = Document.flatten(composite, fn _ -> :error end)

    assert flat.frames["main"].kind == "polar"
    assert Enum.map(flat.layers, & &1.id) == ["ring", "needle"]
    assert flat.styles == %{"soft" => %{opacity: 0.5}}
    assert report.keyless == [{:use, 5}]
    assert [ring, needle] = flat.layers
    assert ring.defaults == %{stroke: %{width: 2, cap: :round}}
    assert needle.defaults == %{stroke: %{width: 1, cap: :round}}

    gauge = %{frames: %{"main" => %{kind: "polar"}}, layers: [%{kind: "needle", id: "needle"}]}

    copies = [
      %Use{id: {:use, 1}, local: gauge, key: "a"},
      %Use{id: {:use, 2}, local: gauge, key: "b"}
    ]

    {:ok, both, _report} = Document.flatten(%{composite: %{uses: copies}}, fn _ -> :error end)

    assert Map.keys(both.frames) |> Enum.sort() == ["a", "b"]

    assert both.layers == [
             %{kind: "needle", id: "a_needle", frame: "a"},
             %{kind: "needle", id: "b_needle", frame: "b"}
           ]
  end

  # document-forms-map-json
  @tag verifies: ["spec/02-document.md#document-forms-map-json"]
  property "over generated designs and fragments of every kind, Form.from_map(to_map(v)) is {:ok, v} and Form.read(to_json(v)) is {:ok, v}; a name map holding a style named \"fill\" round-trips as its string" do
    check all(value <- one_of([DocumentGen.design(), DocumentGen.fragment()]), max_runs: 60) do
      assert {:ok, map} = Form.to_map(value, Document)
      assert Form.from_map(map, Document) == {:ok, value}
      assert {:ok, json} = Form.to_json(value, Document)

      assert {:ok, ^value} =
               Form.gates(json, Document)
               |> then(fn {:ok, m} -> Form.from_map(Map.delete(m, "$version"), Document) end)
    end

    fill = Map.put(@frame, :styles, %{"fill" => %{opacity: 1}})
    {:ok, map} = Form.to_map(fill, Document)
    assert Map.keys(map["styles"]) == ["fill"]
    {:ok, json} = Form.to_json(fill, Document)
    assert Form.read(json, Document) == {:ok, fill}
  end

  # document-no-raise
  @tag verifies: ["spec/02-document.md#document-no-raise"]
  property "over generated malformed designs, fragments, bindings and options, every public function of Macaw.Frame.Document and Macaw.Frame.TextForm answers {:ok, _}, :ok or {:error, faults}, never a raise" do
    check all(value <- DocumentGen.mutated(), other <- term(), max_runs: 80) do
      calls = [
        {&Document.check/1, [value]},
        {&Document.check/2, [value, other]},
        {&Document.read/2, [value, other]},
        {&Document.validate/1, [value]},
        {&Document.validate/2, [value, other]},
        {&Document.compose/2, [value, other]},
        {&Document.stack/1, [[value, other]]},
        {&Document.flatten/2, [value, fn _ -> :error end]},
        {&Document.contract/1, [value]},
        {&Document.check_types/2, [value, other]},
        {&Document.free_vars/1, [value]},
        {&Document.var/1, [other]},
        {&Document.fact/3, [other, other, other]},
        {&Document.format/1, [other]},
        {&Apply.apply/2, [value, [vars: other]]},
        {&Apply.bindings/2, [value, other]},
        {&TextForm.read/3, [other, other, []]},
        {&TextForm.registry/1, [other]},
        {&TextForm.format/1, [other]}
      ]

      for {fun, args} <- calls, do: Total.assert_total(fun, args)
    end
  end

  # conformance-round-trip-fixtures
  # verifies spec/14-conformance.md#conformance-round-trip-fixtures once spec/14 joins the sources
  test "decompose then flatten answers the canonical document for every fixture, and every catalog fragment's stack survives a second decompose and flatten unchanged",
    do: conformance_round_trip_fixtures()

  # The fixture designs and every catalog fixture's document; each catalog fragment's
  # stack at a use site with its parameters at their defaults (spec/14 §4).
  defp conformance_round_trip_fixtures do
    catalogs = for f <- Macaw.Frame.Fixtures.catalog(), do: {f.name, f.settings["design"]}

    {:ok, store} = Macaw.Frame.Catalog.store([])

    # A fragment placed in another's site (a map layer in a map) is in its fixture alone.
    defaults =
      for module <- Macaw.Frame.Package.catalogs(),
          Map.get(hd(module.fixtures()), :site) == nil,
          required =
            for({name, p} <- module.parameters(), not Map.has_key?(p, :default), do: name),
          bind = Map.take(hd(module.fixtures()).bind, required),
          {:ok, design} =
            Macaw.Frame.Catalog.place(%{"ref" => module.id(), "bind" => bind}, store),
          do: {module.id(), design}

    for {_name, design} <- Designs.all() ++ catalogs ++ defaults do
      composite = %{composite: %{uses: Document.decompose(design)}}

      assert {:ok, ^design, %{missing: [], keyless: []}} =
               Document.flatten(composite, fn _ -> :error end)

      again = %{composite: %{uses: Document.decompose(design)}}
      assert {:ok, ^design, _report} = Document.flatten(again, fn _ -> :error end)
    end
  end

  # conformance-round-trip-forms
  # verifies spec/14-conformance.md#conformance-round-trip-forms once spec/14 joins the sources
  test "every fixture document written to its map and JSON forms reads back equal, names as strings and no atom made",
    do: conformance_round_trip_forms()

  defp conformance_round_trip_forms do
    catalogs = for f <- Macaw.Frame.Fixtures.catalog(), do: {f.name, f.settings["design"]}

    for {_name, design} <- Designs.all() ++ catalogs do
      {:ok, map} = Form.to_map(design, Document)
      assert Form.from_map(map, Document) == {:ok, design}
      {:ok, json} = Form.to_json(design, Document)
      assert Document.read(json, read_options()) == {:ok, design}
    end
  end

  # conformance-never-raise-documents
  # verifies spec/14-conformance.md#conformance-never-raise-documents once spec/14 joins the sources
  property "generated valid and mutated frame documents validate to a value or faults with paths, never a raise, and reading them makes no atom" do
    check all(value <- DocumentGen.mutated(), max_runs: 100) do
      case Total.assert_total(&Document.check/1, [value]) do
        {:ok, _design} ->
          :ok

        {:error, faults} ->
          assert Enum.all?(faults, &match?({path, _reason} when is_list(path), &1))
      end

      case DocumentGen.utf8?(value) && Form.to_json(value, Document) do
        {:ok, json} -> Total.assert_total(&Document.read/1, [json])
        _no_json -> :ok
      end
    end

    fresh = "never_an_atom_#{System.unique_integer([:positive])}"
    Document.read(~s({"frames": {"#{fresh}": {"kind": "#{fresh}_k"}}, "#{fresh}_key": 1}))

    for word <- [fresh, "#{fresh}_k", "#{fresh}_key"],
        do: assert_raise(ArgumentError, fn -> String.to_existing_atom(word) end)
  end

  test "a fact names its slot and field as strings" do
    assert Document.fact(:p, :f, :unit) == %Fact{slot: "p", field: "f", key: :unit}
  end

  # The examples in the moduledocs and docs of the document's modules.
  doctest Macaw.Frame.Document
  doctest Macaw.Frame.Document.Schema
  doctest Macaw.Frame.Document.Schema.Spec
  doctest Macaw.Frame.Document.Schema.Design
  doctest Macaw.Frame.Document.Schema.Frame
  doctest Macaw.Frame.Document.Schema.Layer
  doctest Macaw.Frame.Document.Migration
  doctest Macaw.Frame.Document.Words
  doctest Macaw.Frame.Document.Tags
  doctest Macaw.Frame.Document.Limits
  doctest Macaw.Frame.Document.Validator
  doctest Macaw.Frame.Document.Composite
  doctest Macaw.Frame.Document.Facts
  doctest Macaw.Frame.Document.Types
  doctest Macaw.Frame.Document.Coverage
  doctest Macaw.Frame.Document.Apply
  doctest Macaw.Frame.Document.FreeVars
  doctest Macaw.Frame.Fact
  doctest Macaw.Frame.Text
  doctest Macaw.Frame.TextForm
  doctest Macaw.Frame.Style.Parts

  # What a design read from elsewhere is judged with (spec/02 §9.2, §10.3): the Frame's
  # registry, whose spatial steps the catalog's designs name, and a host's URL policy
  # admitting the tile fixture's provider.
  defp read_options do
    {:ok, urls} = Macaw.Layers.Url.Policy.new(schemes: ["https"], hosts: ["*.example.org"])
    [registry: Macaw.Frame.__registry__(), urls: urls]
  end
end
