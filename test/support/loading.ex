defmodule Macaw.Frame.Test.Loading do
  @moduledoc """
  The suites' code loading, kept off the code server once the tests run (spec/12 §1; visualize D-314).

  A test run is in interactive mode, so a module is loaded the first time something calls
  it, and every load goes through the one code server. Each load ends in
  `erlang:finish_loading/1`, which waits for a code barrier, and the barrier waits for
  every scheduler to pass a point of thread progress. On a host at load 50 that wait took
  270 to 400 ms on average and up to 1.5 s, so the code server finished about three loads a
  second (visualize #1129). While the test files were still loading, their own modules and the async
  tests' first calls into the library asked for more than that. The code server's queue
  held 20 to 30 requests for two to three minutes, and a test waiting behind them failed at
  its 60 s timeout in `:code_server.call/1`, whatever it had asked for.

  `preload/0` loads every module the tests call into before the test files load.
  `:code.ensure_modules_loaded/1` prepares the modules in parallel and finishes them in one
  `erlang:finish_loading/1`, so the set costs one code barrier rather than one each. The
  test helper calls it before `ExUnit.start/1`. A module that does not load fails there,
  by name, rather than as a timeout of whichever test calls it first.

  `fetch_docs/1` reads a loaded module's documentation from its `.beam` file, cover
  compiled or not. `Code.fetch_docs/1` given a module asks the code server for the object
  code, so a test that reads the docs of every module waited behind the loading test files
  once per module.
  """

  # The runtime the suites call into besides the project's own dependencies. Mix and Hex run
  # the suite and are not in it; Hex's modules are in an archive, not on the code path.
  @runtime [:kernel, :stdlib, :compiler, :elixir, :ex_unit, :logger, :eex]

  @doc """
  Loads every module of the project, its dependencies and the runtime in one code barrier;
  `:ok`, or raises naming the modules that do not load.
  """
  @spec preload() :: :ok
  def preload do
    case :code.ensure_modules_loaded(modules()) do
      :ok -> :ok
      {:error, failed} -> raise "modules that do not load: #{inspect(failed)}"
    end
  end

  @doc """
  The modules `preload/0` loads that aren't loaded: `[]` once it has run. A guard test
  asserts it, so the call can't fall out of the test helper unseen, as it once did
  (dco-tek/macaw/macaw#497: the weekly stress runs timed out in `:code_server.call/1`
  while this module sat unused).
  """
  @spec missing() :: [module()]
  def missing, do: Enum.reject(modules(), &:erlang.module_loaded/1)

  defp modules do
    apps = [Mix.Project.config()[:app] | Mix.Project.deps_apps()] ++ @runtime

    for app <- Enum.uniq(apps),
        module <- Application.spec(app, :modules),
        do: module
  end

  @doc """
  The documentation chunk of a loaded module, read from its `.beam` file, as
  `Code.fetch_docs/1` returns it. A module cover compiled (`mix test --cover`, as CI's
  `test` job runs) is read from the file its application was built to. A module that is
  neither raises.
  """
  @spec fetch_docs(module()) :: tuple() | {:error, term()}
  def fetch_docs(module) when is_atom(module) do
    case :code.which(module) do
      path when is_list(path) ->
        Code.fetch_docs(List.to_string(path))

      :cover_compiled ->
        {:ok, app} = :application.get_application(module)
        ebin = Path.join([Mix.Project.build_path(), "lib", Atom.to_string(app), "ebin"])
        Code.fetch_docs(Path.join(ebin, "#{module}.beam"))

      other ->
        raise ArgumentError, "#{inspect(module)} is not loaded from a file: #{inspect(other)}"
    end
  end
end
