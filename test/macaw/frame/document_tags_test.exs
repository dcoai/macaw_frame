defmodule Macaw.Frame.DocumentTagsTest do
  # The frame document's `$` tag table (spec/02 §11.2): every value of the table writes
  # its tag in the map form and reads back equal; an unknown tag is refused at its path.
  use ExUnit.Case, async: true

  alias Macaw.Frame.{Document, Fact}
  alias Macaw.Layers.{Color, Form, Var}

  defp held(value), do: %{vars: %{"v" => %{type: :term, default: value}}}

  # document-forms-tags
  @tag verifies: ["spec/02-document.md#document-forms-tags"]
  test "each value of the table writes its tag and reads back equal; an unknown $feild object is {:unknown_tag, \"$feild\"} at its path; a data map key \"$price\" round-trips escaped",
    do: document_forms_tags()

  defp document_forms_tags do
    table = [
      {{:field, "sha"}, "$field"},
      {%Fact{slot: "primary", field: "latency", key: :unit}, "$fact"},
      {{:generate, "tenant_style", [1, "a"]}, "$generate"},
      {{:series, 3}, "$series"},
      {{:scale, :min}, "$scale"},
      {{:paint, "fade"}, "$paint"},
      {{:color, "red"}, "$color"},
      {{:lighten, {:color, "red"}, 0.2}, "$lighten"},
      {{:darken, {:color, "red"}, 0.2}, "$darken"},
      {{:alpha, {:color, "red"}, 0.5}, "$alpha"},
      {{:intensity, {:series, 1}, 0.5}, "$intensity"},
      {{:saturate, {:color, "red"}, 0.5}, "$saturate"},
      {{:blend, [{:color, "red"}, {:color, "blue"}]}, "$blend"},
      {{:contrast, {:color, "red"}}, "$contrast"},
      {{:contrast, :under}, "$contrast"},
      {{:shade, {:color, "red"}, 500}, "$shade"},
      {Color.rgb(10, 20, 30), "$rgb"},
      {{:ramp, "status", 0.5}, "$ramp"},
      {{:ramp, "status"}, "$ramp"},
      {%{2 => {:color, "good"}, true => {:color, "bad"}}, "$pairs"},
      {{12, :pt}, "$unit"},
      {{:axis, "y"}, "$axis"},
      {{:frame, :top_left}, "$frame"},
      {{:data, [1, 2]}, "$data"},
      {{:per_px, 0.5}, "$per_px"},
      {{:frame, "year", "y"}, "$adopted"},
      {{:keys, ["pop", "rock"]}, "$keys"},
      {{:state, "agg"}, "$state"},
      {Var.new("x"), "$var"},
      {{:style, 3}, "$id"}
    ]

    for {value, tag} <- table do
      assert {:ok, map} = Form.to_map(held(value), Document), "#{inspect(value)} has no map form"
      assert %{^tag => _payload} = map["vars"]["v"]["default"]
      assert Form.from_map(map, Document) == {:ok, held(value)}, "#{inspect(value)} reads back"
      assert tag in Macaw.Frame.Document.Tags.live()
    end

    assert Form.from_map(%{"vars" => %{"v" => %{"default" => %{"$feild" => "sha"}}}}, Document) ==
             {:error, [{["vars", "v", "default"], {:unknown_tag, "$feild"}}]}

    data = held(%{"$price" => 3})
    assert {:ok, map} = Form.to_map(data, Document)
    assert map["vars"]["v"]["default"] == %{"$$price" => 3}
    assert Form.from_map(map, Document) == {:ok, data}
  end
end
