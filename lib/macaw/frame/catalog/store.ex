defmodule Macaw.Frame.Catalog.Store do
  @moduledoc """
  The catalog store (spec/13 §1.3): a registry's catalog modules as a read-only
  `Macaw.Layers.Store` of frame document fragments, its context the registry
  (`%{id => module}`, `Macaw.Frame.Catalog.registry/1`). Reach it through
  `Macaw.Frame.Catalog.store/1`.

  An entry's id is the fragment's catalog id (`"charts.line"`), so a use site `ref`s it as
  it would any stored fragment; its name is the id too. `list/1` answers each id with its
  doc, parameters and slots beside the store's summary keys. `put/2`, `delete/2` and
  `import/2` are refused with `:read_only`: a host layers its own store over this one to
  hold a variant under its own id.

      iex> {:ok, store} = Macaw.Frame.Catalog.store([])
      iex> Macaw.Layers.Store.put(store, %{id: nil, name: "mine", fragment: %{}})
      {:error, :read_only}
  """

  @behaviour Macaw.Layers.Store

  @doc "The fragment type the store holds: the frame document."
  @impl Macaw.Layers.Store
  @spec types(term()) :: [module()]
  def types(_registry), do: [Macaw.Frame.Document]

  @doc """
  Every entry's summary, by id: `%{id, name, kind, doc, parameters, slots}`, its `kind`
  the fragment's (`:design`), its parameters in order.
  """
  @impl Macaw.Layers.Store
  @spec list(term()) :: {:ok, [map()]} | {:error, term()}
  def list(registry) when is_map(registry) do
    {:ok,
     registry
     |> Enum.sort()
     |> Enum.map(fn {id, module} ->
       %{
         id: id,
         name: id,
         kind: Macaw.Layers.Fragment.kind(Macaw.Frame.Document, module.fragment()),
         doc: module.doc(),
         parameters: module.parameters(),
         slots: module.slots()
       }
     end)}
  end

  def list(_registry), do: {:error, {:type, :registry}}

  @doc "The entry of an id: `{:ok, %{id, name, fragment}}`, or `{:error, :not_found}`."
  @impl Macaw.Layers.Store
  @spec get(term(), term()) :: {:ok, map()} | {:error, :not_found | term()}
  def get(id, registry) when is_map(registry) do
    case Map.fetch(registry, id) do
      {:ok, module} -> {:ok, %{id: id, name: id, fragment: module.fragment()}}
      :error -> {:error, :not_found}
    end
  end

  def get(_id, _registry), do: {:error, {:type, :registry}}

  @doc "Refused: the catalog is read-only."
  @impl Macaw.Layers.Store
  @spec put(term(), term()) :: {:error, :read_only}
  def put(_entry, _registry), do: {:error, :read_only}

  @doc "Refused: the catalog is read-only."
  @impl Macaw.Layers.Store
  @spec delete(term(), term()) :: {:error, :read_only}
  def delete(_id, _registry), do: {:error, :read_only}

  @doc "Refused: the catalog is read-only."
  @impl Macaw.Layers.Store
  @spec import(term(), term()) :: {:error, [Macaw.Layers.Fault.t(), ...]}
  def import(_bundle, _registry), do: {:error, [{[], :read_only}]}
end
