defmodule Macaw.Frame.ColorTypeTest do
  # `:color` is the Frame's own variable type (spec/02 §2.4, #123, #127): macaw_data holds
  # no color, so a `:color` variable is a `:term` one to it, judged a color here.
  use ExUnit.Case, async: true

  import Macaw.Layers.Color, only: [sigil_RGB: 2]

  alias Macaw.Frame.ColorType

  @tag verifies: "document-vars-color"
  test "a :color var takes colors and refuses a string at its default, values and value" do
    assert ColorType.check(%{type: :color, default: {:color, "info"}}) == :ok

    assert ColorType.check(%{type: :color, default: ~RGB"#3b6fa8", values: [~RGB"#3b6fa8"]}) ==
             :ok

    assert ColorType.check(%{type: :color, default: "red"}) ==
             {:error, [{[:default], {:type, :color}}]}

    assert {:error, faults} = ColorType.check(%{type: :color, values: ["#000", {:color, "bad"}]})
    assert {[:values, 0], {:type, :color}} in faults

    declarations = %{"fill" => %{type: :color, default: {:color, "info"}}}

    assert ColorType.validate(declarations, %{"fill" => {:color, "good"}}) ==
             {:ok, %{"fill" => {:color, "good"}}}

    assert ColorType.validate(declarations, %{"fill" => "#ff0000"}) ==
             {:error, [{["fill"], {:type, :color}}]}
  end

  @tag verifies: "document-vars-color"
  test "an unknown type names :color among the types; macaw_data takes no :color" do
    assert {:error, [{[:type], {:enum, types}}]} = ColorType.check(%{type: :pixels})
    assert :color in types and :term in types

    assert {:error, [{[:type], {:enum, data_types}}]} =
             Macaw.Data.Parameter.check(%{type: :color})

    refute :color in data_types
    assert {:error, _faults} = Macaw.Data.Schema.new(%{"c" => %{type: :color}})
  end

  @tag verifies: "document-vars-color"
  test "a :color var binds to state, as a :term var does not" do
    design = fn type ->
      %{
        vars: %{"fill" => %{type: type, default: {:color, "info"}}},
        slots: %{"s" => %{fields: ["x"]}}
      }
    end

    assert Macaw.Frame.Document.Apply.bindings(design.(:color), %{"fill" => {:state, "tint"}})
           |> elem(0) == :ok

    assert {:error, [{["fill"], {:not_bindable, "vars.fill"}}]} =
             Macaw.Frame.Document.Apply.bindings(design.(:term), %{"fill" => {:state, "tint"}})
  end

  @tag verifies: "document-vars-color"
  test "no module of macaw_frame reads a schema's colors" do
    for file <- Path.wildcard("lib/**/*.ex") do
      text = File.read!(file)
      refute text =~ "value_colors", file
      refute text =~ "Schema.color?", file
    end
  end
end
