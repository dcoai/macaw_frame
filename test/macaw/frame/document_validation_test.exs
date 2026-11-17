defmodule Macaw.Frame.DocumentValidationTest do
  # Validation of the frame document (spec/02 §10) and the per-node checks of §2, §4, §5
  # and §6, against the stand-in registry of test/support/kinds.ex.
  use ExUnit.Case, async: true

  alias Macaw.Frame.Document
  alias Macaw.Frame.Document.Schema
  alias Macaw.Frame.Test.Kinds
  alias Macaw.Layers.{Form, Url}

  @registry Kinds.registry()

  defp design(extra \\ %{}) do
    Map.merge(
      %{
        slots: %{"s" => %{fields: ["t", "v"]}},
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

  defp faults(design, opts \\ [registry: @registry]) do
    case Document.check(design, opts) do
      {:ok, _design} -> []
      {:error, faults} -> faults
    end
  end

  # document-validation-faults
  @tag verifies: ["spec/02-document.md#document-validation-faults"]
  test "a design with four faults in four nodes answers all four, ordered by path; format/1 words each as \"path: words\" with the root named design",
    do: document_validation_faults()

  defp document_validation_faults do
    bad =
      design(%{
        meta: %{name: 3},
        styles: %{"s" => %{blend: :glow}},
        labels: [%{anchor: :title}]
      })
      |> put_in([:frames, "main", :z], "top")

    assert {:error, faults} = Document.check(bad, registry: @registry)

    assert faults == [
             {[:frames, "main", :z], {:type, :integer}},
             {[:labels, 0, :text], :required},
             {[:meta, :name], {:type, :text}},
             {[:styles, "s", :blend],
              {:enum, [:normal, :multiply, :screen, :overlay, :darken, :lighten]}}
           ]

    assert Enum.map(faults, &Document.format/1) |> hd() =~ ~r/^frames\.main\.z: /
    assert Document.format({[], :required}) == "design: is required"
    assert Document.format({[:layers, 0, :kind], {:unknown, :layer, "x"}}) =~ "layers[0].kind: "
  end

  # document-validation-untrusted
  @tag verifies: ["spec/02-document.md#document-validation-untrusted"]
  test "a font family holding a brace is {:unsafe, :font_family}, a class with a dot {:unsafe, :class}; a tiles url reads under a policy allowing its host and is {:url, :host} under the empty policy, the fault naming no URL",
    do: document_validation_untrusted()

  defp document_validation_untrusted do
    styles = %{"s" => %{font: %{family: "Inter{}"}, class: "a.b"}}

    assert faults(design(%{styles: styles})) == [
             {[:styles, "s", :class], {:unsafe, :class}},
             {[:styles, "s", :font, :family], {:unsafe, :font_family}}
           ]

    {:ok, url} = Url.new("https://tile.example/{z}/{x}/{y}.png")

    tiles = %{
      frames: %{"map" => %{kind: "geographic", projection: %{type: "mercator"}}},
      layers: [%{kind: "tiles", tiles: %{url: url, attribution: "OSM"}}]
    }

    {:ok, json} = Form.to_json(tiles, Document)
    {:ok, allowing} = Url.Policy.new(schemes: ["https"], hosts: ["tile.example"])
    {:ok, other} = Url.Policy.new(schemes: ["https"], hosts: ["elsewhere.example"])

    assert {:ok, _design} = Document.read(json, registry: @registry, urls: allowing)
    refused = Document.read(json, registry: @registry, urls: other)
    assert refused == {:error, [{[:layers, 0, :tiles, :url], {:url, :host}}]}
    refute inspect(refused) =~ "tile.example"

    # The empty policy allows no scheme, so it refuses the URL before its host.
    assert {:error, [{[:layers, 0, :tiles, :url], {:url, _reason}}]} =
             Document.read(json, registry: @registry)
  end

  # document-design-keys-rule
  @tag verifies: ["spec/02-document.md#document-design-keys-rule"]
  test "a design with only frames validates and reads every other key at its default; a key of the table given the wrong type is {:type, type} at [key]; marks and sources are :unknown_key; a layout weight of 0 is {:weight, :columns}",
    do: document_design_keys()

  defp document_design_keys do
    only = %{frames: %{"main" => %{kind: "cartesian"}}}
    assert {:ok, ^only} = Document.check(only, registry: @registry)

    assert Schema.default(:design, :layers) == []
    assert Schema.default(:design, :slots) == %{}
    assert Schema.default(:design, :layout) == %{}
    assert Schema.default(:design, :theme) == nil

    for spec <- Schema.describe(:design), spec.key not in [:theme, :budget, :frames] do
      assert {[spec.key], {:type, spec.type}} in faults(Map.put(only, spec.key, 3)),
             "#{spec.key} takes 3"
    end

    assert faults(Map.merge(only, %{marks: [], sources: %{}})) == [
             {[:marks], :unknown_key},
             {[:sources], :unknown_key}
           ]

    assert faults(Map.put(only, :layout, %{columns: [1, 0]})) == [
             {[:layout], {:weight, :columns}}
           ]
  end

  # document-styles-rule
  @tag verifies: ["spec/02-document.md#document-styles-rule"]
  test "a styles entry may be a node, a reference or a list; a list entry stacks left to right; an entry that reaches itself through references, lists or extends is :cycle at [:styles, name]",
    do: document_styles()

  defp document_styles do
    good = %{
      "bad" => %{fill: {:color, "bad"}},
      "bold" => %{font: %{weight: :bold}},
      "bad_bold" => ["bad", "bold"],
      "alert" => "bad",
      "loud" => ["bad", %{opacity: 0.5}]
    }

    assert faults(design(%{styles: good})) == []

    cyclic = %{
      "a" => "b",
      "b" => ["c"],
      "c" => %{extends: "a"},
      "warning" => %{extends: "warning"},
      "fine" => "a"
    }

    assert faults(design(%{styles: cyclic})) == [
             {[:styles, "a"], :cycle},
             {[:styles, "b"], :cycle},
             {[:styles, "c"], :cycle},
             {[:styles, "warning"], :cycle}
           ]
  end

  # document-defs-rule
  @tag verifies: ["spec/02-document.md#document-defs-rule"]
  test "a declared gradient needs a type and two stops, a hatch needs neither stops nor center, and a {:paint, name} naming no defs entry is {:undeclared, :paint, name} at its name",
    do: document_defs()

  defp document_defs do
    defs = %{
      "fade" => %{
        type: :linear,
        stops: [%{at: 0, color: {:color, "red"}}, %{at: 1, color: {:color, "blue"}}]
      },
      "lines" => %{type: :hatch, color: {:color, "axis"}}
    }

    assert faults(design(%{defs: defs, styles: %{"s" => %{fill: {:paint, "fade"}}}})) == []

    bad = %{
      "untyped" => %{stops: []},
      "short" => %{type: :radial, stops: [%{at: 0, color: {:color, "red"}}]},
      "bare" => %{type: :linear}
    }

    assert faults(design(%{defs: bad, styles: %{"s" => %{fill: {:paint, "nope"}}}})) == [
             {[:defs, "bare", :stops], :required},
             {[:defs, "short", :stops], {:type, :stops}},
             {[:defs, "untyped", :type], :required},
             {[:styles, "s", :fill, :name], {:undeclared, :paint, "nope"}}
           ]
  end

  # document-frame-keys
  @tag verifies: ["spec/02-document.md#document-frame-keys"]
  test "a frame of each first-cut model validates with only its kind; an unknown model is {:unknown, :coordinates, name} at [:frames, f, :kind]; a projection on a cartesian frame is {:invalid_for, \"cartesian\"} at its path; a frame giving box and cell is :both",
    do: document_frame_keys()

  defp document_frame_keys do
    for model <- ~w(cartesian polar) do
      assert faults(%{frames: %{"f" => %{kind: model}}}) == []
    end

    # The geographic model requires its projection's type (spec/03 §8).
    assert faults(%{frames: %{"f" => %{kind: "geographic", projection: %{type: "mercator"}}}}) ==
             []

    assert faults(%{frames: %{"f" => %{kind: "layout", layout: %{kind: "tree"}}}}) == []
    assert faults(%{frames: %{"f" => %{kind: "facet", facet: %{by: "g"}}}}) == []

    assert faults(%{frames: %{"f" => %{kind: "sphere"}}}) == [
             {[:frames, "f", :kind], {:unknown, :coordinates, "sphere"}}
           ]

    assert faults(%{frames: %{"f" => %{kind: "cartesian", projection: %{type: "mercator"}}}}) ==
             [{[:frames, "f", :projection], {:invalid_for, "cartesian"}}]

    assert faults(%{frames: %{"f" => %{kind: "cartesian", box: [0, 0, 1, 1], cell: [0, 0]}}}) == [
             {[:frames, "f"], :both}
           ]

    assert faults(%{frames: %{"f" => %{kind: "cartesian", cell: [1, 0]}}}) == [
             {[:frames, "f"], :outside}
           ]
  end

  # document-frame-model-nodes
  @tag verifies: ["spec/02-document.md#document-frame-model-nodes"]
  test "a fit with neither fields nor field is :required at fields and with both {:invalid_for, :fit} at field; a facet with no by is :required; a viewport naming an undeclared scale is {:undeclared, :scale, name}",
    do: document_frame_model_nodes()

  defp document_frame_model_nodes do
    geo = fn fit ->
      %{
        slots: %{"pts" => %{fields: ["lon", "lat", "geo"]}},
        frames: %{"m" => %{kind: "geographic", projection: %{type: "mercator"}, fit: fit}}
      }
    end

    assert faults(geo.(%{slot: "pts", fields: ["lon", "lat"]})) == []
    assert faults(geo.(%{slot: "pts"})) == [{[:frames, "m", :fit, :fields], :required}]

    assert faults(geo.(%{slot: "pts", fields: ["lon", "lat"], field: "geo"})) == [
             {[:frames, "m", :fit, :field], {:invalid_for, :fit}}
           ]

    assert faults(%{frames: %{"f" => %{kind: "facet", facet: %{columns: 2}}}}) == [
             {[:frames, "f", :facet, :by], :required}
           ]

    viewport = %{
      frames: %{
        "f" => %{
          kind: "cartesian",
          scales: %{"x" => %{kind: :time}},
          viewport: %{scale: "t", span: 60}
        }
      }
    }

    assert faults(viewport) == [{[:frames, "f", :viewport, :scale], {:undeclared, :scale, "t"}}]
  end

  # document-layer-kind-name
  @tag verifies: ["spec/02-document.md#document-layer-kind-name"]
  test "kind: :line reads as \"line\" and resolves through the registry; \"my_charts.candlestick\" resolves only when its package is listed; an unlisted name is {:unknown, :layer, name} at [:layers, i, :kind] and makes no atom",
    do: document_layer_kind_name()

  defp document_layer_kind_name do
    atom_kind = put_in(design(), [:layers, Access.at(0), :kind], :line)
    assert {:ok, %{layers: [%{kind: "line"}]}} = Document.check(atom_kind, registry: @registry)

    candle = %{
      kind: "my_charts.candlestick",
      data: "c",
      channels: Map.new(~w(x open close low high), &{&1, &1})
    }

    with_candle =
      design(%{slots: %{"c" => %{fields: ~w(x open close low high)}}, layers: [candle]})

    assert faults(with_candle, registry: Kinds.with_package()) == []

    assert faults(with_candle) == [
             {[:layers, 0, :kind], {:unknown, :layer, "my_charts.candlestick"}}
           ]

    fresh = "kind_never_an_atom_#{System.unique_integer([:positive])}"
    {:ok, json} = Form.to_json(put_in(design(), [:layers, Access.at(0), :kind], fresh), Document)

    assert Document.read(json, registry: @registry) ==
             {:error, [{[:layers, 0, :kind], {:unknown, :layer, fresh}}]}

    assert_raise ArgumentError, fn -> String.to_existing_atom(fresh) end
  end

  # document-layer-kind-keys
  @tag verifies: ["spec/02-document.md#document-layer-kind-keys"]
  test "a line layer with a value channel is {:invalid_for, \"line\"} at the channel; a tiles layer's url and attribution are validated by the tiles kind; a needle in a cartesian frame is the needle kind's fault at its type; a key neither common nor the kind's is :unknown_key",
    do: document_layer_kind_keys()

  defp document_layer_kind_keys do
    valued = put_in(design(), [:layers, Access.at(0), :channels, "value"], "v")
    assert faults(valued) == [{[:layers, 0, :channels, "value"], {:invalid_for, "line"}}]

    tiles = %{
      frames: %{"map" => %{kind: "geographic", projection: %{type: "mercator"}}},
      layers: [%{kind: "tiles", tiles: %{url: "not a url"}}]
    }

    assert faults(tiles) == [
             {[:layers, 0, :tiles, :attribution], :required},
             {[:layers, 0, :tiles, :url], {:type, :url}}
           ]

    needle =
      put_in(design(), [:layers, Access.at(0)], %{
        kind: "needle",
        data: "s",
        channels: %{"x" => "v"}
      })

    assert faults(needle) == [{[:layers, 0, :kind], {:invalid_for, "needle"}}]

    stray = put_in(design(), [:layers, Access.at(0), :cases], %{})
    assert faults(stray) == [{[:layers, 0, :cases], :unknown_key}]
  end

  # document-layer-data
  @tag verifies: ["spec/02-document.md#document-layer-data"]
  test "a data node's steps validate through the operations registry with faults re-rooted at [:layers, i, :data, :steps, j, key]; a treemap step without a frame context is {:needs, :frame}; a channel reading a step's output column validates and one reading a column no step makes is {:undeclared, :field, f}",
    do: document_layer_data()

  defp document_layer_data do
    stacked = fn channels, steps ->
      %{
        slots: %{"s" => %{fields: ["t", "a", "b"]}},
        frames: %{"main" => %{kind: "cartesian"}},
        layers: [%{kind: "area", data: %{slot: "s", steps: steps}, channels: channels}]
      }
    end

    stack = [%{"op" => "stack", "fields" => ["a", "b"]}]
    assert faults(stacked.(%{"x" => "t", "y" => "y1", "y0" => "y0"}, stack)) == []

    assert faults(stacked.(%{"x" => "t", "y" => "height"}, stack)) ==
             [{[:layers, 0, :channels, "y"], {:undeclared, :field, "height"}}]

    assert [{[:layers, 0, :data, :steps, 0, "op"], :required}] =
             faults(stacked.(%{"x" => "t", "y" => "a"}, [%{"fields" => ["a"]}]))

    assert [{[:layers, 0, :data, :steps, 0, "fields"], _reason}] =
             faults(stacked.(%{"x" => "t", "y" => "a"}, [%{"op" => "stack", "fields" => 3}]))

    # The registry's operations hold macaw_frame's own spatial steps, the treemap among them.
    spatial = @registry
    treemap = stacked.(%{"x" => "t", "y" => "a"}, [%{"op" => "treemap"}])

    assert faults(treemap, registry: spatial) == [
             {[:layers, 0, :data, :steps, 0, "op"], {:needs, :frame}}
           ]

    assert faults(treemap,
             registry: Map.put(spatial, :step_context, %{frame: %{width: 600, height: 400}})
           ) == []
  end

  # document-label-keys
  @tag verifies: ["spec/02-document.md#document-label-keys"]
  test "a label at {:axis, \"y\"} validates against the frame's scales and at {:axis, \"nope\"} is {:undeclared, :scale, \"nope\"}; a label's default style is \"title\" at :title and \"label\" elsewhere",
    do: document_label_keys()

  defp document_label_keys do
    assert faults(design(%{labels: [%{anchor: {:axis, "y"}, text: "ms"}]})) == []

    assert faults(design(%{labels: [%{anchor: {:axis, "nope"}, text: "ms"}]})) ==
             [{[:labels, 0, :anchor, :axis], {:undeclared, :scale, "nope"}}]

    assert Schema.default(:label, :style, %{anchor: :title, text: "T"}) == "title"
    assert Schema.default(:label, :style, %{anchor: {:axis, "y"}, text: "ms"}) == "label"
  end
end
