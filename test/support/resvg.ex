defmodule Macaw.Frame.Test.Resvg do
  @moduledoc """
  The resvg binary the raster tests use (spec/14 §6): the one `MACAW_FRAME_RESVG` names,
  passed to every raster test as the `:resvg` option, since the raster reads no
  application environment; unset, the option is left out and the `PATH`'s binary is
  used. `test/test_helper.exs` stops the suite when the variable names nothing
  executable, and excludes the `:resvg` tests with one line when no binary exists.
  """

  @variable "MACAW_FRAME_RESVG"

  @doc "The binary the variable names, or `nil` when it is unset."
  @spec named() :: String.t() | nil
  def named do
    case System.get_env(@variable) do
      nil -> nil
      "" -> nil
      path -> Path.expand(path)
    end
  end

  @doc "The binary the tests run: the variable's, else the `PATH`'s, else `nil`."
  @spec path() :: String.t() | nil
  def path, do: named() || System.find_executable("resvg")

  @doc "The raster options naming the binary: `[resvg: path]` when the variable is set, else `[]`."
  @spec opts() :: keyword()
  def opts do
    case named() do
      nil -> []
      path -> [resvg: path]
    end
  end

  @doc """
  What the test helper does about the binary: `:ok` when one is found, `{:exclude, line}`
  when none is, `{:stop, line}` when the variable names nothing executable.
  """
  @spec setup() :: :ok | {:exclude, String.t()} | {:stop, String.t()}
  def setup do
    case {named(), path()} do
      {nil, nil} ->
        {:exclude, "no resvg: the :resvg tests are excluded (set #{@variable} to run them)"}

      {nil, _found} ->
        :ok

      {named, _} ->
        if System.find_executable(named) == named,
          do: :ok,
          else: {:stop, "#{@variable}=#{named} names no executable; the suite stops"}
    end
  end
end
