defmodule Macaw.Frame.Text do
  @moduledoc ~S"""
  A text as one string with holes (spec/02 §7.4): `"Uptime for #{var(host)}"`.

  A `:text` (a label's `text`, a legend's `title`, `meta.name`) is a string in which
  `#{var(name)}` stands for a variable, `#{field(name)}` for a datum's field (inline
  labels and tooltips only) and `#{fact(slot, field, key)}` for a scalar fact of a slot's
  schema. A literal `#{` is written `\#{`. `parse/1` reads the string into its parts and
  `unparse/1` writes parts back; the two are inverse. A hole's names are words
  (`[A-Za-z_][A-Za-z0-9_]*`), and a fact's key is looked up among the fact keys, never
  made an atom.

      iex> Macaw.Frame.Text.parse("Uptime for \#{var(host)} over 24h")
      {:ok, ["Uptime for ", %Macaw.Layers.Var{name: "host"}, " over 24h"]}

      iex> Macaw.Frame.Text.parse("cost \\\#{literal}")
      {:ok, ["cost \#{literal}"]}

      iex> Macaw.Frame.Text.unparse(["u: ", %Macaw.Layers.Var{name: "unit"}])
      "u: \#{var(unit)}"

      iex> Macaw.Frame.Text.parse("open \#{var(x")
      {:error, :unterminated}
  """

  alias Macaw.Frame.Fact
  alias Macaw.Layers.{Var, Vocabulary}

  @fact_keys Vocabulary.table(Fact.keys())
  @word ~r/\A[a-zA-Z_][a-zA-Z0-9_]*\z/

  @typedoc "One part of a text: a string, a variable, a datum's field, or a schema's fact."
  @type part :: String.t() | Var.t() | {:field, String.t()} | Fact.t()

  @doc ~S"""
  The parts of a text: `{:ok, parts}`, empty strings dropped; `{:error, :unterminated}` for
  a `#{` never closed, `{:error, {:hole, text}}` for a hole naming none of the three. A
  list is parts already and is answered as it is; any other term is
  `{:error, {:type, :text}}`.
  """
  @spec parse(term()) :: {:ok, [part()]} | {:error, :unterminated | {:hole, String.t()} | tuple()}
  def parse(parts) when is_list(parts), do: {:ok, parts}

  def parse(string) when is_binary(string) do
    case read(string, "", []) do
      {:ok, parts} -> {:ok, parts |> Enum.reject(&(&1 == "")) |> Enum.reverse()}
      {:error, _} = error -> error
    end
  end

  def parse(_other), do: {:error, {:type, :text}}

  @doc ~S"""
  The string form of parts: a variable as `#{var(name)}`, a field as `#{field(name)}`, a
  fact as `#{fact(slot, field, key)}`, a literal `#{` escaped; a resolved number or atom
  with `to_string/1`. A string is answered as it is.
  """
  @spec unparse(String.t() | [term()]) :: String.t()
  def unparse(string) when is_binary(string), do: string

  def unparse(parts) when is_list(parts) do
    Enum.map_join(parts, "", fn
      %Var{name: name} -> "\#{var(#{name})}"
      {:field, name} -> "\#{field(#{name})}"
      %Fact{slot: s, field: f, key: k} -> "\#{fact(#{s}, #{f}, #{k})}"
      string when is_binary(string) -> String.replace(string, "\#{", "\\\#{")
      other -> words(other)
    end)
  end

  def unparse(other), do: words(other)

  defp words(value) when is_number(value) or is_atom(value), do: to_string(value)
  defp words(value), do: inspect(value)

  @doc ~S"""
  Whether a string carries a hole.

      iex> Macaw.Frame.Text.template?("a \#{var(x)}")
      true
      iex> Macaw.Frame.Text.template?(:title)
      false
  """
  @spec template?(term()) :: boolean()
  def template?(string) when is_binary(string), do: String.contains?(string, "\#{")
  def template?(_other), do: false

  @doc ~S"""
  Parts as lines, split at every newline of a string part; `[[]]` for no parts. A string
  is parsed first; one that does not parse is a single line of itself.

      iex> Macaw.Frame.Text.lines(["Uptime\n24 h ", %Macaw.Layers.Var{name: "unit"}])
      [["Uptime"], ["24 h ", %Macaw.Layers.Var{name: "unit"}]]
      iex> Macaw.Frame.Text.lines([])
      [[]]
  """
  @spec lines(term()) :: [[part()]]
  def lines(string) when is_binary(string) do
    case parse(string) do
      {:ok, parts} -> lines(parts)
      {:error, _reason} -> [[string]]
    end
  end

  def lines(parts) when is_list(parts) do
    parts
    |> Enum.reduce([[]], fn
      string, [line | done] when is_binary(string) ->
        [first | rest] = String.split(string, "\n")
        Enum.reduce(rest, [[first | line] | done], fn piece, acc -> [[piece] | acc] end)

      part, [line | done] ->
        [[part | line] | done]
    end)
    |> Enum.map(fn line -> line |> Enum.reverse() |> Enum.reject(&(&1 == "")) end)
    |> Enum.reverse()
  end

  def lines(_other), do: [[]]

  @doc """
  The estimated width of a text at a font size: `Macaw.Draw.Text.width/2`, the estimate a
  Frame measures by without a measurer, which layout and the raster target share (spec/07
  §20).

      iex> Macaw.Frame.Text.width("Wednesday", 11)
      59.4
  """
  @spec width(term(), term()) :: float() | {:error, [Macaw.Layers.Fault.t(), ...]}
  defdelegate width(text, size), to: Macaw.Draw.Text

  @doc """
  The width of a text at a font size by the measurer `opts` name: `Macaw.Draw.Text.width/3`,
  `metrics:` the Frame's measurer (macaw_layers' `Macaw.Layers.Text.Metrics`, the estimate
  by default) and `font:` the family measured; `measure/2` builds them.

      iex> Macaw.Frame.Text.width("Wednesday", 11, Macaw.Frame.Text.measure(nil, nil))
      59.4
  """
  @spec width(term(), term(), keyword()) :: number() | {:error, [Macaw.Layers.Fault.t(), ...]}
  defdelegate width(text, size, opts), to: Macaw.Draw.Text

  @doc """
  The measuring options of a text laid out over `source`: its measurer (a realized
  `Macaw.Frame.Coordinates.Model`'s `metrics`, a context map's or keyword's `:metrics`, or
  the module itself; `nil` the estimate) and, from `theme`, the font family it is set in.

      iex> Macaw.Frame.Text.measure(nil, Macaw.Layers.Theme.default())
      [metrics: nil, font: "sans-serif"]
  """
  @spec measure(term(), term()) :: [metrics: module() | nil, font: String.t() | nil]
  def measure(source, theme), do: [metrics: metrics(source), font: family(theme)]

  defp metrics(%Macaw.Frame.Coordinates.Model{metrics: metrics}), do: metrics
  defp metrics(source) when is_map(source), do: metrics(Map.get(source, :metrics))
  defp metrics(source) when is_list(source), do: metrics(Keyword.get(source, :metrics))
  defp metrics(module) when is_atom(module), do: module
  defp metrics(_source), do: nil

  defp family(%Macaw.Layers.Theme{font_family: family}) when is_binary(family), do: family
  defp family(_theme), do: nil

  # -- reading ----------------------------------------------------------------------------

  defp read("", acc, parts), do: {:ok, [acc | parts]}
  defp read("\\\#{" <> rest, acc, parts), do: read(rest, acc <> "\#{", parts)

  defp read("\#{" <> rest, acc, parts) do
    case String.split(rest, "}", parts: 2) do
      [hole, rest] ->
        case hole(String.trim(hole)) do
          {:ok, part} -> read(rest, "", [part, acc | parts])
          :error -> {:error, {:hole, hole}}
        end

      [_unterminated] ->
        {:error, :unterminated}
    end
  end

  defp read(<<c::utf8, rest::binary>>, acc, parts), do: read(rest, acc <> <<c::utf8>>, parts)
  defp read(<<_byte, rest::binary>>, acc, parts), do: read(rest, acc, parts)

  defp hole("var(" <> name), do: one(name, &%Var{name: &1})
  defp hole("field(" <> name), do: one(name, &{:field, &1})
  defp hole("fact(" <> args), do: fact(args)
  defp hole(_other), do: :error

  defp one(args, wrap) do
    with [name] <- args(args), do: {:ok, wrap.(name)}, else: (_ -> :error)
  end

  defp fact(args) do
    with [slot, field, key] <- args(args),
         {:ok, key} <- Vocabulary.fetch(@fact_keys, key) do
      {:ok, %Fact{slot: slot, field: field, key: key}}
    else
      _other -> :error
    end
  end

  # The words of a hole's argument list, a leading colon allowed; anything else is no hole.
  defp args(args) do
    with true <- String.ends_with?(args, ")"),
         names = args |> String.trim_trailing(")") |> String.split(",") |> Enum.map(&word/1),
         false <- :error in names do
      names
    else
      _other -> :error
    end
  end

  defp word(name) do
    name = name |> String.trim() |> String.trim_leading(":")
    if Regex.match?(@word, name), do: name, else: :error
  end
end
