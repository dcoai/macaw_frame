defmodule Macaw.Frame.Test.Golden do
  @moduledoc """
  Golden files: a rendering compared byte for byte with the file recorded under
  `test/support/golden/` (spec/14 §2).

  A mismatch fails with the first line that differs, both sides of it and the line
  number, so a reviewer sees the change, not a wall of text. A golden is regenerated
  deliberately, never by a passing run: with `MACAW_FRAME_GOLDEN_WRITE=1` set, `assert/2`
  writes the file and passes, and the diff is reviewed in the merge request.
  """

  import ExUnit.Assertions

  @dir "test/support/golden"

  @doc "The path of the golden `name`."
  @spec path(String.t()) :: String.t()
  def path(name) when is_binary(name), do: Path.join(@dir, name)

  @doc """
  Asserts `actual` is the golden `name` byte for byte, or writes it when regeneration is
  asked for.
  """
  @spec assert(String.t(), iodata()) :: :ok
  def assert(name, actual) do
    actual = IO.iodata_to_binary(actual)
    file = path(name)

    if System.get_env("MACAW_FRAME_GOLDEN_WRITE") == "1" do
      File.mkdir_p!(Path.dirname(file))
      File.write!(file, actual)
      :ok
    else
      case File.read(file) do
        {:ok, ^actual} ->
          :ok

        {:ok, expected} ->
          flunk(difference(name, expected, actual))

        {:error, reason} ->
          flunk(
            "golden #{name} can't be read (#{inspect(reason)}); " <>
              "record it with MACAW_FRAME_GOLDEN_WRITE=1"
          )
      end
    end
  end

  @doc "The first line where `expected` and `actual` differ, as a failure message."
  @spec difference(String.t(), String.t(), String.t()) :: String.t()
  def difference(name, expected, actual) do
    e = String.split(expected, "\n")
    a = String.split(actual, "\n")
    n = max(length(e), length(a))

    index =
      Enum.find(0..(n - 1)//1, n, fn i -> Enum.at(e, i) != Enum.at(a, i) end)

    "golden #{name} differs at line #{index + 1}:\n" <>
      "  recorded: #{inspect(Enum.at(e, index))}\n" <>
      "  rendered: #{inspect(Enum.at(a, index))}\n" <>
      "(#{length(e)} recorded lines, #{length(a)} rendered)"
  end
end
