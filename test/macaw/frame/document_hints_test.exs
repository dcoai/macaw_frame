defmodule Macaw.Frame.DocumentHintsTest do
  # The frame document's hints that read the validator's reasons table, the text forms,
  # and a frame's scales and legend as the realized models answer them (spec/02 §4.3,
  # §4.5, §10.2, §11.3). It traces call counts, so it runs alone.
  use ExUnit.Case, async: false
  use ExUnitProperties

  alias Macaw.Data.Schema
  alias Macaw.Frame.{Coordinates, Document, TextForm}
  alias Macaw.Frame.Furniture.Legend
  alias Macaw.Frame.Document.{Apply, Coverage, Facts}
  alias Macaw.Frame.Test.{Inputs, Kinds, TextForms, Total}
  alias Macaw.Layers.{Color, Form, Url, Use, Var}

  defmodule Tones do
    @moduledoc false
    use Macaw.Draw.Generators

    defgenerator(tone(value, _ctx), do: value)
  end

  @registry Kinds.registry()

  defp design(extra \\ %{}) do
    Map.merge(
      %{
        slots: %{"s" => %{fields: ["t", "v", "c"]}},
        frames: %{
          "main" => %{
            kind: "cartesian",
            scales: %{"x" => %{kind: :time}, "y" => %{kind: :linear}}
          }
        },
        layers: [%{kind: "line", data: "s", channels: %{"x" => "t", "y" => "v"}}]
      },
      extra
    )
  end

  defp layer(extra),
    do:
      design(%{
        layers: [
          Map.merge(%{kind: "symbol", data: "s", channels: %{"x" => "t", "y" => "v"}}, extra)
        ]
      })

  defp scale(node), do: put_in(design(), [:frames, "main", :scales, "color"], node)

  defp checked(value, opts \\ []) do
    case Document.check(value, [registry: @registry, generators: [Tones]] ++ opts) do
      {:ok, _design} -> []
      {:error, faults} -> faults
    end
  end

  defp errors({:error, faults}), do: faults
  defp errors(_ok), do: []

  # One fixture per reason of §10.2, `{reason, path, faults}`: the faults the fixture
  # answers, among which the reason is at its path.
  defp reasons do
    only = %{frames: %{"f" => %{kind: "cartesian"}}}
    red = Color.rgb(200, 30, 30)
    margin = put_in(design(), [:frames, "main", :margin], Var.new("margin"))

    declared =
      Map.put(margin, :vars, %{"margin" => %{type: :term}, "other" => %{type: :term}})

    schema =
      Schema.new!(%{
        "t" => %{type: :time},
        "v" => %{type: :number, label: "Value"},
        "c" => %{type: :category, values: ["good", "sick"]}
      })

    fact = fn key -> design(%{labels: [%{anchor: :title, text: "\#{fact(s, v, #{key})}"}]}) end
    {:ok, url} = Url.new("https://tile.example/{z}/{x}/{y}.png")

    tiles = %{
      frames: %{"map" => %{kind: "geographic", projection: %{type: "mercator"}}},
      layers: [%{kind: "tiles", tiles: %{url: url, attribution: "OSM"}}]
    }

    {:ok, tiles_json} = Form.to_json(tiles, Document)
    {:ok, elsewhere} = Url.Policy.new(schemes: ["https"], hosts: ["elsewhere.example"])

    [
      {{:undeclared, :style, "nope"}, [:layers, 0, :style], checked(layer(%{style: "nope"}))},
      {{:undeclared, :generator, "nope"}, [:layers, 0, :style, 0],
       checked(layer(%{style: [{:generate, "nope", []}]}))},
      {{:unknown, :layer, "blob"}, [:layers, 0, :kind], checked(layer(%{kind: "blob"}))},
      {{:unknown, :coordinates, "sphere"}, [:frames, "f", :kind],
       checked(%{frames: %{"f" => %{kind: "sphere"}}})},
      {{:cycle, :scale, "x"}, [:frames, "a", :scales, "x"],
       checked(%{
         frames: %{
           "a" => %{kind: "cartesian", scales: %{"x" => {:frame, "b", "x"}}},
           "b" => %{kind: "cartesian", scales: %{"x" => {:frame, "a", "x"}}}
         }
       })},
      {{:weight, :columns}, [:layout], checked(Map.put(only, :layout, %{columns: [1, 0]}))},
      {:both, [:frames, "f"],
       checked(%{frames: %{"f" => %{kind: "cartesian", box: [0, 0, 1, 1], cell: [0, 0]}}})},
      {:outside, [:frames, "f"],
       checked(%{frames: %{"f" => %{kind: "cartesian", cell: [1, 0]}}})},
      {{:invalid_for, :meta}, [:meta, :name], checked(design(%{meta: %{name: "\#{field(v)}"}}))},
      {{:ref_kind, :style, :scale}, [:layers, 0, :style], checked(layer(%{style: {:scale, 4}}))},
      {:cycle, [:styles, "a"],
       checked(design(%{styles: %{"a" => %{extends: "b"}, "b" => %{extends: "a"}}}))},
      {:conflict, [:styles, "series"],
       errors(
         Document.compose(
           %{styles: %{"series" => %{opacity: 0.5}}},
           %{styles: %{"series" => %{opacity: 1}}}
         )
       )},
      {{:color_map, :band}, [:frames, "main", :scales, "color", :range],
       checked(scale(%{kind: :band, domain: ["a"], range: %{"a" => {:color, "bad"}}}))},
      {{:polarity, :range}, [:frames, "main", :scales, "color", :polarity],
       checked(
         scale(%{
           kind: :ordinal,
           domain: ["a"],
           range: [{:color, "bad"}],
           polarity: :higher_is_better
         })
       )},
      {{:ramp, :kind}, [:frames, "main", :scales, "color", :range],
       checked(scale(%{kind: :quantize, domain: [0, 1], range: {:ramp, "thermal"}}))},
      {:zone, [:frames, "main", :scales, "x", :zone],
       checked(put_in(design(), [:frames, "main", :scales, "x", :zone], "Nowhere/Land"))},
      {{:brush, :model, "polar"}, [:interaction, :brush],
       checked(
         design(%{interaction: %{brush: :x}})
         |> put_in([:frames, "main"], %{kind: "polar"})
         |> Map.put(:layers, [])
       )},
      {{:zoom, :x_scale, :band}, [:interaction, :zoom],
       checked(
         put_in(design(%{interaction: %{zoom: :x}}), [:frames, "main", :scales, "x"], %{
           kind: :band
         })
       )},
      {{:feeds_domain, "x", 0}, [:layers, 0, :channels, "x"],
       checked(
         put_in(
           design(%{
             layers: [
               %{kind: "text", data: "s", channels: %{"x" => 0, "y" => "v", "value" => "c"}}
             ]
           }),
           [:frames, "main", :scales, "x"],
           %{kind: :linear}
         )
       )},
      {{:outside_domain, "color", 3}, [:layers, 0, :channels, "series"],
       checked(
         put_in(
           layer(%{channels: %{"x" => "t", "y" => "v", "series" => 3}}),
           [:frames, "main", :scales, "color"],
           %{kind: :ordinal, domain: ["a", "b"]}
         )
       )},
      {:unit, [:frames, "main", :axes, 0, :measure, :unit],
       checked(
         put_in(design(), [:frames, "main", :axes], [
           %{scale: "y", side: :left, measure: %{unit: "bogus{"}}
         ])
       )},
      {{:quantity, :duration, "By"}, [:frames, "main", :axes, 0, :measure, :unit],
       checked(
         put_in(design(), [:frames, "main", :axes], [
           %{scale: "y", side: :left, measure: %{unit: "By", quantity: :duration}}
         ])
       )},
      {{:no_box, :width}, [:styles, "s", :stroke, :width],
       checked(design(%{styles: %{"s" => %{stroke: %{width: {50, :pct}}}}}))},
      {{:no_unit, :opacity}, [:styles, "s", :opacity],
       checked(design(%{styles: %{"s" => %{opacity: {1, :pt}}}}))},
      {:negative, [:styles, "s", :transition, :fill, :duration],
       checked(design(%{styles: %{"s" => %{transition: %{fill: %{duration: -1}}}}}))},
      {{:arity, :generator, "tone", 0}, [:layers, 0, :style, 0],
       checked(layer(%{style: [{:generate, "tone", []}]}))},
      {{:type, :generator}, [:layers, 0, :style, 0],
       checked(layer(%{style: [{:generate, "tone", 3}]}))},
      {{:template, :unterminated}, [:labels, 0, :text],
       checked(design(%{labels: [%{anchor: :title, text: "\#{var("}]}))},
      {{:unresolved, :var, "u"}, [:labels, 0, :text],
       errors(
         Apply.apply(
           design(%{
             vars: %{"u" => %{type: :text}},
             labels: [%{anchor: :title, text: "\#{var(u)}"}]
           })
         )
       )},
      {{:var_binding, "margin"}, [:frames, "main", :margin],
       errors(Apply.apply(declared, vars: %{"margin" => Var.new("other")}))},
      {{:undeclared_field, "s", "nope"}, [:labels, 0, :text],
       checked(design(%{labels: [%{anchor: :title, text: "\#{fact(s, nope, label)}"}]}))},
      {{:no_schema, "s"}, [:slots, "s"], errors(Facts.check(fact.("label"), %{}))},
      {{:missing_attribute, "s", "v", :unit}, [:labels, 0, :text],
       errors(Apply.apply(fact.("unit"), schemas: %{"s" => schema}))},
      {{:schema_type, "v", :category, :number}, [:slots, "s", :types, "v"],
       errors(
         Facts.check(put_in(design(), [:slots, "s", :types], %{"v" => :category}), %{
           "s" => schema
         })
       )},
      {{:uncovered, "c", ["sick"]}, [:layers, 0, :style],
       errors(
         Coverage.check(
           Map.put(layer(%{style: [{:field, "c"}]}), :styles, %{"good" => %{opacity: 1}}),
           %{"s" => schema}
         )
       )},
      {{:reserved, :event, "brush"}, [:layers, 0, :tooltip, :event],
       checked(layer(%{tooltip: %{event: "brush"}}))},
      {{:same_name, :event}, [:layers, 0, :tooltip, :context_event],
       checked(layer(%{tooltip: %{event: "go", context_event: "go"}}))},
      {{:literal_color, red}, [:styles, "hot", :fill, :color],
       checked(design(%{styles: %{"hot" => %{fill: %{type: :solid, color: red}}}}))},
      {{:unsafe, :class}, [:styles, "s", :class],
       checked(design(%{styles: %{"s" => %{class: "a.b"}}}))},
      {{:url, :host}, [:layers, 0, :tiles, :url],
       errors(Document.read(tiles_json, registry: @registry, urls: elsewhere))}
    ]
  end

  # document-validation-reasons
  @tag verifies: ["spec/02-document.md#document-validation-reasons"]
  test "each reason of the table is produced by a fixture design at the documented path, and format/1 words every one without falling back to inspect/1",
    do: document_validation_reasons()

  defp document_validation_reasons do
    # `{:unknown_theme, name}` is a reason of compilation (§12.1 step 5).
    unknown = Map.put(design(), :theme, "nowhere")
    {:ok, models} = Coordinates.registry([])

    assert Document.compile(unknown, %{standalone: true}, registry: %{@registry | models: models}) ==
             {:error, [{[:theme], {:unknown_theme, "nowhere"}}]}

    rows = reasons()

    for {reason, path, faults} <- rows do
      found =
        Enum.find(faults, fn
          {^path, ^reason} -> true
          {^path, {^reason, _name, _why}} when is_atom(reason) -> true
          _other -> false
        end)

      assert found, "#{inspect(reason)} at #{inspect(path)}: #{inspect(faults)}"

      line = Document.format(found)
      refute line =~ "is at fault:", line
      assert String.starts_with?(line, Macaw.Layers.Fault.format_path(path, root: "design"))
    end

    refute Document.format({[], {:unknown_theme, "nope"}}) =~ "is at fault:"
  end

  # document-forms-text
  @tag verifies: ["spec/02-document.md#document-forms-text"]
  test "a registered test form reads a text into a fragment and its source map; a syntax error is {[:text, line, column], reason}; a validator fault of the read fragment is re-rooted at the line and column its path was written at; an unregistered first word is {:unknown, :text_form, name}; over generated texts read/3 answers a value and makes no atom",
    do: document_forms_text()

  defp document_forms_text do
    {:ok, registry} = TextForm.registry([TextForms])
    assert registry == %{"kv" => TextForms}

    text = "kv\nslot s t v\nframe main cartesian\nlayer line s x=t y=v"

    assert {:ok, fragment, map} = TextForms.parse(text, [])
    assert fragment.layers == [%{kind: "line", data: "s", channels: %{"x" => "t", "y" => "v"}}]
    assert map[[:layers, 0, :data]] == {4, 12, 1}
    assert map[[:frames, "main", :kind]] == {3, 12, 9}

    assert TextForm.read(text, registry, registry: @registry) ==
             Document.check(fragment, registry: @registry)

    # A syntax error at its line and column.
    assert TextForm.read("kv\nslot s t\n  bogus x", registry) ==
             {:error, [{[:text, 3, 3], {:statement, "bogus"}}]}

    # A validator fault at the position its path was written at.
    unread = "kv\nslot s t v\nframe main cartesian\nlayer line nope x=t y=v"

    assert TextForm.read(unread, registry, registry: @registry) ==
             {:error,
              [{[:text, 4, 12], {:at, [:layers, 0, :data], {:undeclared, :slot, "nope"}}}]}

    assert TextForm.read("flow\nA --> B", registry) ==
             {:error, [{[:text, 1, 1], {:unknown, :text_form, "flow"}}]}

    check all(body <- StreamData.string(:printable, max_length: 60), max_runs: 100) do
      read = Total.assert_total(&TextForm.read/3, ["kv\n" <> body, registry, []])
      assert match?({:ok, _}, read) or match?({:error, [_ | _]}, read)
    end

    fresh = "never_an_atom_#{System.unique_integer([:positive])}"
    TextForm.read("kv\nslot #{fresh} #{fresh}_f\nframe #{fresh}_m #{fresh}_k", registry)

    for word <- [fresh, "#{fresh}_f", "#{fresh}_m", "#{fresh}_k"],
        do: assert_raise(ArgumentError, fn -> String.to_existing_atom(word) end)
  end

  # -- realization -------------------------------------------------------------------------

  defp realized(frame, layers, slots \\ %{}) do
    {:ok, models} = Coordinates.registry([])

    Coordinates.realize(models, frame, Inputs.inputs(layers, slots),
      name: "main",
      size: {600, 400}
    )
  end

  # document-frame-scales
  @tag verifies: ["spec/02-document.md#document-frame-scales"]
  test "an :auto linear domain infers the bound column's extent, a fixed domain reads no column, a ramp range on an ordinal scale spreads its domain over the ramp, a color map on a band scale is {:color_map, :band}, and a text layer at x: 0 on an inferred x is {:feeds_domain, \"x\", 0}",
    do: document_frame_scales()

  defp document_frame_scales do
    columns = [
      {"t", :number, [3, 1, 7]},
      {"v", :number, [2, 9, 4]},
      {"c", :category, ["a", "b", "c"]}
    ]

    line = Inputs.layer("line", %{"x" => "t", "y" => "v", "series" => "c"}, columns)

    inferred = %{
      kind: "cartesian",
      scales: %{
        "x" => %{kind: :linear},
        "y" => %{kind: :linear, domain: [0, 10]},
        "color" => %{kind: :ordinal, range: {:ramp, "status"}}
      }
    }

    {:ok, model} = realized(inferred, [line])
    assert model.scales["x"].domain == [1, 7]

    assert model.scales["color"].range == [
             {:ramp, "status", 0.0},
             {:ramp, "status", 0.5},
             {:ramp, "status", 1.0}
           ]

    # A fixed domain reads no column: realized with every scale fixed, no column is read.
    fixed = %{
      kind: "cartesian",
      scales: %{"x" => %{kind: :linear, domain: [0, 1]}, "y" => %{kind: :linear, domain: [0, 1]}}
    }

    Code.ensure_loaded!(Macaw.Data.Table)
    column = {Macaw.Data.Table, :column, 2}
    1 = :erlang.trace_pattern(column, true, [:call_count])
    {:ok, _model} = realized(fixed, [Inputs.layer("line", %{"x" => "t", "y" => "v"}, columns)])
    {:call_count, read} = :erlang.trace_info(column, :call_count)
    :erlang.trace_pattern(column, false, [:call_count])
    assert read == 0

    assert checked(scale(%{kind: :band, domain: ["a"], range: %{"a" => {:color, "bad"}}})) == [
             {[:frames, "main", :scales, "color", :range], {:color_map, :band}}
           ]

    text = %{kind: "text", data: "s", channels: %{"x" => 0, "y" => "v", "value" => "c"}}

    assert checked(
             put_in(design(%{layers: [text]}), [:frames, "main", :scales, "x"], %{kind: :linear})
           ) == [{[:layers, 0, :channels, "x"], {:feeds_domain, "x", 0}}]
  end

  # document-frame-legend
  @tag verifies: ["spec/02-document.md#document-frame-legend"]
  test "a legend below min_entries is omitted with reason :min_entries and takes no margin; a legend of values labels each by its declared name; max_label: 0 is {:type, :pos_integer}",
    do: document_frame_legend()

  defp document_frame_legend do
    values = %{c: %{type: :category, values: [%{value: "a", name: "Alpha"}, "b"]}}
    margin = %{top: 20, right: 20, bottom: 30, left: 40}

    frame = fn legend ->
      %{
        kind: "cartesian",
        margin: margin,
        scales: %{
          "x" => %{kind: :linear, domain: [0, 10]},
          "y" => %{kind: :linear, domain: [0, 5]},
          "color" => %{kind: :ordinal, domain: ["a", "b"]}
        },
        legend: Map.merge(%{scale: "color", position: :bottom, inside: false}, legend)
      }
    end

    line =
      Inputs.layer("line", %{"x" => "t", "y" => "v", "series" => "c"}, [
        {"t", :number, [1, 2]},
        {"v", :number, [1, 2]},
        {"c", :category, ["a", "b"]}
      ])

    slots = %{"s" => Inputs.slot(nil, values)}

    {:ok, few} = realized(frame.(%{min_entries: 3}), [line], slots)
    assert few.legend_fit == %{status: :omitted, reason: :min_entries, entries: 2}
    assert few.margin == margin
    assert Legend.generate(few, []) == []
    assert Legend.extent(few) == %{width: 0, height: 0}

    {:ok, named} = realized(frame.(%{values: ["a", "b"]}), [line], slots)
    [legend] = Legend.generate(named, schemas: %{"s" => Schema.new!(values)})
    assert texts(legend) == ["Alpha", "b"]

    assert checked(put_in(design(), [:frames, "main", :legend], %{scale: "y", max_label: 0})) ==
             [{[:frames, "main", :legend, :max_label], {:type, :pos_integer}}]
  end

  # document-composition-hooks
  @tag verifies: ["spec/02-document.md#document-composition-hooks"]
  # stack of stroke: {:color, \"red\"} under stroke: %{width: 2} merges into one solid red stroke of width 2; a dashed stroke under a linear-gradient stroke keeps its width and its dash, which no stroke type decides (§3.5); a composite's defaults reach each placed layer under the layer's own
  test "document-composition-hooks",
    do: document_composition_hooks()

  defp document_composition_hooks do
    alias Macaw.Frame.Style.Parts
    theme = Macaw.Layers.Theme.default()

    red = {:color, "red"}

    assert Macaw.Frame.Style.stack(%{}, [%{stroke: red}, %{stroke: %{width: 2}}], theme) ==
             %{stroke: %{type: :solid, color: red, width: 2}}

    dashed = %{type: :solid, color: red, width: 3, dash: [4, 2]}
    gradient = %{type: :linear, stops: [%{at: 0, color: red}, %{at: 1, color: {:color, "blue"}}]}
    assert Parts.under(:stroke, dashed, gradient) == %{width: 3, dash: [4, 2]}

    assert Parts.merge(%{stroke: dashed}, %{stroke: gradient}) ==
             %{stroke: Map.merge(gradient, %{width: 3, dash: [4, 2]})}

    uses = [
      %Use{id: {:use, 1}, local: %{frames: %{"main" => %{kind: "polar"}}}},
      %Use{id: {:use, 2}, local: %{layer: %{kind: "arc", id: "ring"}}},
      %Use{
        id: {:use, 3},
        local: %{layer: %{kind: "needle", id: "needle", defaults: %{stroke: %{width: 1}}}}
      }
    ]

    composite = %{composite: %{uses: uses, defaults: %{stroke: %{width: 2, cap: :round}}}}
    {:ok, flat, _report} = Document.flatten(composite, fn _ -> :error end)
    assert [ring, needle] = flat.layers
    assert ring.defaults == %{stroke: %{width: 2, cap: :round}}
    assert needle.defaults == %{stroke: %{width: 1, cap: :round}}
  end

  defp texts(%{type: :text, content: content}), do: [content]
  defp texts(%{children: children}), do: Enum.flat_map(children, &texts/1)
end
