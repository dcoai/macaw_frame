defmodule Macaw.Frame.Preset do
  @moduledoc """
  Presets as registered fragments (spec/02 §14), replacing visualize's
  `Visualize.Chart.Presets` and its function components: a preset is a stored composite
  or design fragment with its variables declared as parameters, found by name and placed
  as any fragment is. Nothing is a function component.

  A preset is a module implementing this behavior. **The registry is explicit and default
  closed** (`registry/1`), built from the packages a host lists, each package's
  `__members__/0` read for the modules implementing it; a name two presets claim is a
  fault of the registry, and every preset's fragment is checked with its kind's per-kind
  validity (`Macaw.Frame.Document.validate/2`), each fault under the preset's name.

  **A preset is used by its fragment** (`fetch/2`): a host stacks it under a design's own
  layers, binds its variables at a site (`Macaw.Layers.Use` with `vars:`), or copies it
  into its store. It is never referenced by name from inside a document. visualize's ten
  presets become registered presets with the catalog's designs (spec/13); none is
  registered in macaw_frame's package until then.

      iex> Macaw.Frame.Preset.registry([])
      {:ok, %{}}
      iex> Macaw.Frame.Preset.fetch(%{}, "bar_chart")
      :error
  """

  alias Macaw.Frame.Document
  alias Macaw.Layers.Fault

  @doc "The preset's name, unique in a registry (`\"line_chart\"`)."
  @callback name() :: String.t()

  @doc "The fragment: a composite, or a design, with its variables and slots declared."
  @callback fragment() :: map()

  @doc "What it draws, for a person and a catalog."
  @callback doc() :: String.t()

  @typedoc "A registry of presets by name."
  @type registry :: %{String.t() => module()}

  @doc """
  The registry of the presets the packages hold: `{:ok, %{name => module}}`, or every
  fault at once: a module that is no package `{[:packages, i], :not_a_package}`; a name
  two presets claim `{[:presets, name], {:named_twice, module, other}}`; a preset's
  fragment that no kind fits `{[:presets, name], {:type, :fragment}}`, and its per-kind
  validity's faults under `[:presets, name | path]`.
  """
  @spec registry(term()) :: {:ok, registry()} | {:error, [Fault.t(), ...]}
  def registry(packages) when is_list(packages) do
    {members, faults} =
      packages
      |> Enum.with_index()
      |> Enum.reduce({[], []}, fn {package, i}, {members, faults} ->
        if package?(package),
          do: {members ++ package.__members__(), faults},
          else: {members, faults ++ [{[:packages, i], :not_a_package}]}
      end)

    {registry, faults} =
      members
      |> Enum.uniq()
      |> Enum.filter(&preset?/1)
      |> Enum.reduce({%{}, faults}, fn module, {registry, faults} ->
        name = module.name()

        case Map.fetch(registry, name) do
          {:ok, other} ->
            {registry, faults ++ [{[:presets, name], {:named_twice, module, other}}]}

          :error ->
            {Map.put(registry, name, module), faults ++ validity(name, module.fragment())}
        end
      end)

    if faults == [], do: {:ok, registry}, else: {:error, Fault.sort(faults)}
  end

  def registry(_packages), do: {:error, [{[:packages], {:type, :list}}]}

  @doc "Whether a module implements every callback of the behavior."
  @spec preset?(term()) :: boolean()
  def preset?(module) when is_atom(module) do
    Code.ensure_loaded?(module) and function_exported?(module, :name, 0) and
      function_exported?(module, :fragment, 0) and function_exported?(module, :doc, 0) and
      is_binary(module.name())
  end

  def preset?(_module), do: false

  @doc """
  A preset's fragment by name, read by spelling: `{:ok, fragment}` or `:error`.
  """
  @spec fetch(term(), term()) :: {:ok, map()} | :error
  def fetch(registry, name) when is_map(registry) do
    spelled =
      if is_atom(name) and name not in [nil, true, false], do: Atom.to_string(name), else: name

    case Map.fetch(registry, spelled) do
      {:ok, module} -> {:ok, module.fragment()}
      :error -> :error
    end
  end

  def fetch(_registry, _name), do: :error

  @doc "The registry's preset names, sorted."
  @spec names(term()) :: [String.t()]
  def names(registry) when is_map(registry), do: registry |> Map.keys() |> Enum.sort()
  def names(_registry), do: []

  defp package?(module) when is_atom(module),
    do: Code.ensure_loaded?(module) and function_exported?(module, :__members__, 0)

  defp package?(_module), do: false

  # A preset's fragment held to its kind's per-kind validity (§16.1).
  defp validity(name, fragment) when is_map(fragment) and not is_struct(fragment) do
    case kind(fragment) do
      nil ->
        [{[:presets, name], {:type, :fragment}}]

      kind ->
        case Document.validate(fragment, kind) do
          :ok -> []
          {:error, faults} -> for {path, reason} <- faults, do: {[:presets, name | path], reason}
        end
    end
  end

  defp validity(name, _fragment), do: [{[:presets, name], {:type, :fragment}}]

  # A fragment of several keys holding frames is a whole design; any other its derived kind.
  defp kind(fragment) do
    case Macaw.Layers.Fragment.kind(Document, fragment) do
      nil ->
        if Map.has_key?(Macaw.Frame.Document.Migration.canonical(fragment), :frames), do: :design

      kind ->
        kind
    end
  end
end
