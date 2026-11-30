defmodule Macaw.Draw.BoundaryTest do
  # Draw's boundary (spec/00 §1.1, spec/07 §8, macaw_frame#124): Macaw.Draw is to be a
  # package of its own, on macaw_layers, macaw_format, macaw_units and macaw_base, never on
  # macaw_data's tables or sources, nor on macaw_component or the Frame. Until the package
  # map moves them (dco-tek/macaw/macaw#478), Draw reads Format, Quantity and Unit from
  # macaw_data.
  use ExUnit.Case, async: true

  @allowed ~w(Format Quantity Unit)

  # Names a line's code gives, doc text and comments left out: a `Macaw.Data.X`, a
  # `Macaw.Component...` or a `Macaw.Frame...` outside backticks and `#`.
  defp code_names(source) do
    source
    |> strip_docs()
    |> String.split("\n")
    |> Enum.reject(&String.match?(&1, ~r/^\s*#/))
    |> Enum.flat_map(fn line ->
      line
      |> String.replace(~r/`[^`]*`/, "")
      |> then(&Regex.scan(~r/Macaw\.(?:Data\.[A-Z]\w*|Component\b|Frame\b)/, &1))
      |> List.flatten()
    end)
  end

  defp strip_docs(source),
    do: Regex.replace(~r/@(?:module)?doc\s+(?:~S)?"""[\s\S]*?"""/, source, "")

  defp offending(names) do
    Enum.reject(names, fn name ->
      case name do
        "Macaw.Data." <> rest -> rest in @allowed
        _other -> false
      end
    end)
  end

  @tag verifies: "spec/07-draw-shapes.md#draw-boundary"
  test "no module under lib/macaw/draw names macaw_data's tables or sources, macaw_component or the Frame in code" do
    found =
      for file <- Path.wildcard("lib/macaw/draw/**/*.ex"),
          name <- offending(code_names(File.read!(file))),
          do: {file, name}

    assert found == []
  end

  @tag verifies: "spec/07-draw-shapes.md#draw-boundary"
  test "a planted name fails the check, and doc text does not" do
    planted = """
    defmodule Macaw.Draw.Planted do
      @moduledoc \"\"\"
      Reads like `Macaw.Data.Table.get/2` and Macaw.Data.Delivery in prose.
      \"\"\"
      # Macaw.Component in a comment
      alias Macaw.Data.Table
      def f(x), do: Macaw.Component.Proxy.path(x, "a", "b")
      def g(x), do: Macaw.Data.Format.number(x, 1)
    end
    """

    assert offending(code_names(planted)) == ["Macaw.Data.Table", "Macaw.Component"]
  end
end
