defmodule Macaw.Draw.BoundaryTest do
  # Draw's boundary (spec/00 §1.1, spec/07 §8, macaw_frame#124): Macaw.Draw is to be a
  # package of its own, on macaw_layers, macaw_format, macaw_units and macaw_base, never on
  # macaw_data, macaw_component or the Frame. Since the package map moved units and formats
  # out of macaw_data (dco-tek/macaw/macaw#478 steps 4–5, #134), no `Macaw.Data` name is
  # left that Draw may read.
  use ExUnit.Case, async: true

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

  @tag verifies: "spec/07-draw-shapes.md#draw-boundary"
  test "no module under lib/macaw/draw names macaw_data, macaw_component or the Frame in code" do
    found =
      for file <- Path.wildcard("lib/macaw/draw/**/*.ex"),
          name <- code_names(File.read!(file)),
          do: {file, name}

    assert found == []
  end

  @tag verifies: "spec/07-draw-shapes.md#draw-boundary"
  test "a planted name fails the check, a unit or a format of macaw_data's old homes too, and doc text and macaw_units' and macaw_format's names do not" do
    # The old home is built from parts, so Macaw.Frame.BaseNamesTest does not find it here.
    old = "Macaw" <> ".Data.Format"

    planted = """
    defmodule Macaw.Draw.Planted do
      @moduledoc \"\"\"
      Reads like `Macaw.Data.Table.get/2` and Macaw.Data.Delivery in prose.
      \"\"\"
      # Macaw.Component in a comment
      alias Macaw.Data.Table
      def f(x), do: Macaw.Component.Proxy.path(x, "a", "b")
      def g(x), do: #{old}.number(x, 1)
      def h(x), do: Macaw.Format.number(x, 1)
      def k(x), do: Macaw.Units.Unit.symbol(x)
    end
    """

    assert code_names(planted) == ["Macaw.Data.Table", "Macaw.Component", old]
  end
end
