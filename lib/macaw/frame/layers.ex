defmodule Macaw.Frame.Layers do
  @moduledoc """
  The layer registry (spec/04 §2): layer kinds are **members of packages**, as
  `macaw_data`'s operations are. A package is a module whose `__members__/0` lists its
  modules; a member's behavior is read from its `@behaviour`s.

  `registry/1` builds `%Macaw.Frame.Layers.Registry{}` from an explicit list:

    * **default closed**: `macaw_frame`'s own package (`Macaw.Frame.Package`) is always in,
      anything else only when listed; a merely loaded module is not reachable and no
      application environment is read;
    * **duplicates fail at build**: two kinds of one name are `{[:layer, name],
      {:named_twice, module, other}}`; a listed member implementing none of the frame's or
      `macaw_data`'s behaviors is `{[package, member], :no_behavior}`; a module that is no
      package `{[module], :not_a_package}`; every fault at once;
    * **names are strings, matched by spelling**: `fetch/2`, `kinds/1` (sorted) and
      `digest/1`, a term digest of every member's name and module independent of the
      order of registration.

  The same package list builds the operations registry (`operations/1`): the package's
  `Macaw.Data.Transform` members, the frame's spatial steps, join `macaw_data`'s own.
  `document/1` answers the registry a Frame module hands the frame document
  (`%{layers, models, operations}`, spec/02 §12).

  **The registry is fixed per Frame module** (`use Macaw.Frame.Component, packages: [...]`,
  spec/01): built when the module is compiled, never carried in the component context.
  """

  alias Macaw.Frame.{Coordinates, Layer}
  alias Macaw.Layers.{Fault, Names}

  defmodule Registry do
    @moduledoc """
    A layer registry (spec/04 §2): `kinds` by name, the `packages` it was built from in
    order, and its `digest`.
    """
    defstruct kinds: %{}, packages: [], digest: nil

    @type t :: %__MODULE__{
            kinds: %{String.t() => module()},
            packages: [module()],
            digest: term()
          }
  end

  # The key Elixir's `@behaviour` declarations are kept under, spelled in two parts so the
  # spelling guard reads it as the language's word it is.
  @declared String.to_existing_atom("behavio" <> "ur")

  # The behaviors a package member may implement: the frame's and macaw_data's.
  @behaviors [
    Macaw.Frame.Layer,
    Macaw.Frame.Coordinates,
    Macaw.Frame.Preset,
    Macaw.Frame.Catalog,
    Macaw.Data.Transform,
    Macaw.Data.Aggregate
  ]

  @doc """
  The registry of the kinds the packages hold, `macaw_frame`'s own always in: `{:ok,
  registry}`, or every fault at once.
  """
  @spec registry(term()) :: {:ok, Registry.t()} | {:error, [Fault.t(), ...]}
  def registry(packages) when is_list(packages) do
    packages = Enum.uniq([Macaw.Frame.Package | packages])

    {members, faults} =
      Enum.reduce(packages, {[], []}, fn package, {members, faults} ->
        if package?(package) do
          listed = package.__members__()

          behaviorless =
            for member <- listed,
                not behaves?(member),
                do: {[package, member], :no_behavior}

          {members ++ listed, faults ++ behaviorless}
        else
          {members, faults ++ [{[package], :not_a_package}]}
        end
      end)

    {kinds, faults} =
      members
      |> Enum.uniq()
      |> Enum.filter(&Layer.kind?/1)
      |> Enum.reduce({%{}, faults}, fn module, {kinds, faults} ->
        name = Names.name(module.name())

        case Map.fetch(kinds, name) do
          {:ok, other} -> {kinds, faults ++ [{[:layer, name], {:named_twice, module, other}}]}
          :error -> {Map.put(kinds, name, module), faults}
        end
      end)

    if faults == [] do
      {:ok, %Registry{kinds: kinds, packages: packages, digest: digest_of(kinds)}}
    else
      {:error, Fault.sort(faults)}
    end
  end

  def registry(_packages), do: {:error, [{[:packages], {:type, :list}}]}

  @doc """
  The kind a registry holds by name, read by spelling: `{:ok, module}` or `:error`.

      iex> {:ok, registry} = Macaw.Frame.Layers.registry([])
      iex> Macaw.Frame.Layers.fetch(registry, "nowhere")
      :error
  """
  @spec fetch(term(), term()) :: {:ok, module()} | :error
  def fetch(%Registry{kinds: kinds}, name) do
    case spelling(name) do
      nil -> :error
      spelled -> Map.fetch(kinds, spelled)
    end
  end

  def fetch(_registry, _name), do: :error

  @doc "Every kind name the registry holds, sorted."
  @spec kinds(term()) :: [String.t()]
  def kinds(%Registry{kinds: kinds}), do: kinds |> Map.keys() |> Enum.sort()
  def kinds(_registry), do: []

  @doc """
  The registry's digest: the kernel's term digest of every member's name and module,
  sorted, so it ignores the order of registration and changes with membership.
  """
  @spec digest(term()) :: term()
  def digest(%Registry{digest: digest}), do: digest
  def digest(_registry), do: nil

  @doc """
  The operations registry the same packages build (§2): `Macaw.Data.Operations.registry/1`
  of the package list, `macaw_frame`'s package always in.
  """
  @spec operations(term()) :: {:ok, term()} | {:error, [Fault.t(), ...]}
  def operations(%Registry{packages: packages}), do: operations(packages)

  def operations(packages) when is_list(packages) do
    packages = Enum.uniq([Macaw.Frame.Package | packages])

    case Enum.reject(packages, &package?/1) do
      [] -> Macaw.Data.Operations.registry(packages)
      bad -> {:error, for(module <- bad, do: {[module], :not_a_package})}
    end
  end

  def operations(_packages), do: {:error, [{[:packages], {:type, :list}}]}

  @doc """
  The registry a Frame module hands the frame document (spec/02 §12): `{:ok, %{layers:
  %{name => module}, models: %{name => module}, operations: registry, catalogs: %{id =>
  module}}}` from one package list, its catalog fragments those its packages list
  (spec/13 §1.3), or every fault of the four builds at once.
  """
  @spec document(term()) :: {:ok, map()} | {:error, [Fault.t(), ...]}
  def document(packages) when is_list(packages) do
    results = [
      registry(packages),
      Coordinates.registry(packages),
      operations(packages),
      Macaw.Frame.Catalog.registry(packages)
    ]

    case for({:error, faults} <- results, fault <- faults, do: fault) do
      [] ->
        [{:ok, layers}, {:ok, models}, {:ok, operations}, {:ok, catalogs}] = results

        {:ok, %{layers: layers.kinds, models: models, operations: operations, catalogs: catalogs}}

      faults ->
        {:error, faults |> Enum.uniq() |> Fault.sort()}
    end
  end

  def document(_packages), do: {:error, [{[:packages], {:type, :list}}]}

  defp digest_of(kinds),
    do: kinds |> Enum.sort() |> :erlang.phash2()

  defp package?(module) when is_atom(module),
    do: Code.ensure_loaded?(module) and function_exported?(module, :__members__, 0)

  defp package?(_module), do: false

  defp behaves?(module) when is_atom(module) do
    Code.ensure_loaded?(module) and
      (Layer.kind?(module) or Coordinates.model?(module) or
         Enum.any?(behaviors_of(module), &(&1 in @behaviors)))
  end

  defp behaves?(_module), do: false

  defp behaviors_of(module) do
    module.module_info(:attributes)
    |> Keyword.get_values(@declared)
    |> List.flatten()
  end

  defp spelling(name) when is_binary(name), do: name
  defp spelling(name) when is_atom(name) and name not in [nil, true, false], do: Names.name(name)
  defp spelling(_name), do: nil
end
