defmodule Macaw.Frame.BaseNamesTest do
  # What every Macaw package shares is macaw_base's (spec/00 §1.1, #132,
  # dco-tek/macaw/macaw#478 step 3): names, vocabularies, faults, versions, the digest and
  # the optional-callback check moved out of macaw_layers, and the canonical encoding out of
  # its document module. Units and presentation moved out of macaw_data the same way
  # (#478 steps 4–5, #134): its Unit and Quantity are macaw_units' (Macaw.Units.*), its
  # Format and a quantity's presentation macaw_format's (Macaw.Format.*). No source here
  # names the old homes, read as text so a comment or a doc naming one fails too. The
  # patterns are built from parts, so this file does not name what it looks for.
  use ExUnit.Case, async: true

  @moved ~w(Names Vocabulary Fault Version Digest Callback)
  @encoding ~w(digest encode encoding_version)
  @moved_from_data ~w(Unit Quantity Format)

  defp patterns do
    layers = Regex.escape("Macaw" <> ".Layers")
    data = Regex.escape("Macaw" <> ".Data")
    moved = Enum.join(@moved, "|")
    from_data = Enum.join(@moved_from_data, "|")

    [
      Regex.compile!(layers <> "\\.(?:" <> moved <> ")\\b"),
      Regex.compile!(layers <> "\\.\\{[^}]*\\b(?:" <> moved <> ")\\b"),
      Regex.compile!("Layers\\.Document\\.(?:" <> Enum.join(@encoding, "|") <> ")\\b"),
      Regex.compile!(data <> "\\.(?:" <> from_data <> ")\\b"),
      Regex.compile!(data <> "\\.\\{[^}]*\\b(?:" <> from_data <> ")\\b")
    ]
  end

  defp hits(source) do
    for pattern <- patterns(),
        [match] <- Regex.scan(pattern, source),
        do: match
  end

  # overview-base-names (spec/00 §1.1). spec/00 is not among surfex's sources
  # (.surfex.exs), so, like GuardsTest's overview-deps, the hint is named here, not tagged:
  # a `verifies:` tag to it would be a broken relation.
  test "no file under lib/ or test/ names a module macaw_base holds now under Macaw.Layers, nor the layers document's digest or encoding, nor macaw_data's Unit, Quantity or Format that macaw_units and macaw_format hold now" do
    found =
      for file <- Path.wildcard("{lib,test}/**/*.{ex,exs}"),
          match <- hits(File.read!(file)),
          do: {file, match}

    assert found == []
  end

  # overview-base-names
  test "a planted old name fails the check, in code, an alias group, a comment or a doc; the new names do not" do
    layers = "Macaw" <> ".Layers"
    data = "Macaw" <> ".Data"

    planted = """
    defmodule Planted do
      @moduledoc "Faults are `#{layers}.Fault.t()`."
      alias #{layers}.{Color, Names}
      # #{layers}.Vocabulary.table/1
      def v, do: #{layers}.Version.check(%{}, __MODULE__)
      def d(x), do: #{layers}.Document.digest(x)
      def e(x), do: #{layers}.Document.encoding_version(x)
      @doc "A locale is a `#{data}.Format.Locale`."
      alias #{data}.{Schema, Unit}
      # #{data}.Quantity.label/1
      def f(x), do: #{data}.Format.number(x, 1)
    end
    """

    assert length(hits(planted)) == 10

    current = """
    alias Macaw.Base.{Fault, Names}
    alias #{layers}.{Color, Theme, Words}
    def d(x), do: Macaw.Base.Encoding.digest(x)
    def c(x), do: #{layers}.Document.check(x, :design)
    alias #{data}.{Schema, Table}
    alias Macaw.Units.{Quantity, Unit}
    def f(x), do: Macaw.Format.number(x, 1)
    def l(m), do: Macaw.Format.Quantity.label(m)
    def s(x), do: #{data}.Source.Order.instant(x)
    """

    assert hits(current) == []
  end
end
