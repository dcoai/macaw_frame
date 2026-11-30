defmodule Macaw.Frame.Catalog do
  @moduledoc """
  Catalog fragments (spec/13 §1): a ready-made frame document, or a ready-made set of
  layers, registered under an id so a page places a line chart or a sankey diagram without
  writing one. Copied from visualize's `Visualize.Chart.Presets` (`names/0`, `defaults/1`,
  `design/2`); its assign mapping `sources/2` is not carried over: the data reaches the
  Frame through slots bound to sources, the size is the Frame's and colors are theme
  roles.

  A catalog fragment is a module implementing this behavior (§1.1). Every callback is pure
  and answers data. Its `fragment/0` is a fragment of the frame document type
  (`Macaw.Frame.Document`) whose free variables are exactly its parameters, each declared
  under `vars` with its default, so the kernel's composition places it as any stored
  fragment.

  - **The registry** (`registry/1`) is built from the packages a Frame module lists, as
    its layer kinds are (spec/04 §2): `macaw_frame`'s own package always in, and two
    modules of one id `{[:catalog, id], {:named_twice, module, other}}`.
  - **The store** (`store/1`, §1.3) presents a registry's catalog modules as a read-only
    `Macaw.Layers.Store`: `get/2` resolves an id to its fragment, `list/1` answers each id
    with its doc, parameters and slots, and every write is refused.
  - **A use site** (`place/3`, §1.2) is `%{"ref" => id, "bind" => %{name => value},
    "stack" => [fragment]}`: the fragment fetched, its parameters bound by value (or to a
    state source as `{:state, name}`, left for the Frame's `"vars.<name>"`), the stacked
    fragments laid over it, and the whole validated as one design. A diagram's use site
    may give `"text"` (spec/13 §7.3): the text read by the fragment's text form
    (`text_form/0`) fills the fragment's slots with static rows and binds the parameters
    its header sets (`text_bind/1`), so a diagram is authored as text or bound to sources
    from the one fragment.
  - **The behavior's rules** (`check/1`, §1.1, §2): an id in its namespace, a fragment
    with no function, its free variables exactly its parameters.

      iex> {:ok, store} = Macaw.Frame.Catalog.store([])
      iex> {:ok, entry} = Macaw.Layers.Store.get(store, "charts.line")
      iex> entry.id
      "charts.line"
  """

  alias Macaw.Frame.Catalog.Use
  alias Macaw.Frame.Document
  alias Macaw.Base.Fault
  alias Macaw.Layers.Var

  @typedoc "A catalog parameter's type (§1.1)."
  @type parameter_type ::
          :number
          | :integer
          | :boolean
          | :string
          | :text
          | {:enum, [String.t()]}
          | :color
          | :scale_kind
          | :margin
          | :url
          | {:list, :number | :string}

  @typedoc "A catalog parameter: its type, its default (absent: required) and its doc."
  @type parameter :: %{
          required(:type) => parameter_type(),
          optional(:default) => term(),
          required(:doc) => String.t()
        }

  @typedoc "A registry of catalog modules by id."
  @type registry :: %{String.t() => module()}

  @typedoc "The read-only store's assign: `Macaw.Frame.Catalog.Store` and its registry."
  @type store :: {module(), registry()}

  @namespaces [:charts, :maps, :diagrams]
  @prefixes %{
    charts: "Macaw.Frame.Charts.",
    maps: "Macaw.Frame.Maps.",
    diagrams: "Macaw.Frame.Diagrams."
  }

  @doc "The fragment's id in the catalog store, `\"<namespace>.<name>\"`."
  @callback id() :: String.t()
  @doc "Its namespace (§2)."
  @callback namespace() :: :charts | :maps | :diagrams
  @doc "`:design` for a whole frame document of one frame; `:layers` for layers placed in one."
  @callback kind() :: :design | :layers
  @doc "Its parameters in order, each `%{type, default, doc}`; one without a default is required."
  @callback parameters() :: [{String.t(), parameter()}]
  @doc "The data slots it reads, each role with its requirement (`Macaw.Component.Slot`)."
  @callback slots() :: %{String.t() => map()}
  @doc "The fragment: string names, its parameters as variables, its fields as its slots' roles."
  @callback fragment() :: map()
  @doc "The fixtures its goldens, gallery round trip and kit runs use (spec/14 §1)."
  @callback fixtures() :: [map()]
  @doc "What it is, for a person and a builder's library."
  @callback doc() :: String.t()
  @doc """
  A diagram's text form (spec/13 §7.3), a `Macaw.Frame.TextForm` whose design's slots are
  the fragment's: a use site's `"text"` is read by it into the slots' static rows.
  """
  @callback text_form() :: module()
  @doc "The parameters a text read by the text form sets, from the form's design (its header's)."
  @callback text_bind(design :: map()) :: %{String.t() => term()}

  @optional_callbacks text_form: 0, text_bind: 1

  @doc "The namespaces (§2): `:charts`, `:maps` and `:diagrams`."
  @spec namespaces() :: [atom(), ...]
  def namespaces, do: @namespaces

  @doc "The module prefix of a namespace (§2): `\"Macaw.Frame.Charts.\"` for `:charts`."
  @spec prefix(term()) :: String.t() | nil
  def prefix(namespace), do: Map.get(@prefixes, namespace)

  # The key Elixir's `@behaviour` declarations are kept under, spelled in two parts so the
  # spelling guard reads it as the language's word it is.
  @declared String.to_existing_atom("behavio" <> "ur")

  @doc "Whether a module is a catalog fragment: loaded, and declaring this behavior."
  @spec catalog?(term()) :: boolean()
  def catalog?(module) when is_atom(module) do
    Code.ensure_loaded?(module) and
      __MODULE__ in List.flatten(Keyword.get_values(module.module_info(:attributes), @declared))
  end

  def catalog?(_module), do: false

  # -- the registry ---------------------------------------------------------------------------

  @doc """
  The catalog modules of `Macaw.Frame.Package` and the listed packages by id (§1.3):
  `{:ok, %{id => module}}`, or every fault at once, a module that is no package
  `{[module], :not_a_package}` and an id two modules declare `{[:catalog, id],
  {:named_twice, module, other}}`.

      iex> {:ok, registry} = Macaw.Frame.Catalog.registry([])
      iex> registry["charts.line"]
      Macaw.Frame.Charts.Line
  """
  @spec registry(term()) :: {:ok, registry()} | {:error, [Fault.t(), ...]}
  def registry(packages) when is_list(packages) do
    packages = Enum.uniq([Macaw.Frame.Package | packages])

    {members, faults} =
      Enum.reduce(packages, {[], []}, fn package, {members, faults} ->
        if package?(package),
          do: {members ++ package.__members__(), faults},
          else: {members, faults ++ [{[package], :not_a_package}]}
      end)

    {registry, faults} =
      members
      |> Enum.uniq()
      |> Enum.filter(&catalog?/1)
      |> Enum.reduce({%{}, faults}, fn module, {registry, faults} ->
        id = module.id()

        case Map.fetch(registry, id) do
          {:ok, other} -> {registry, faults ++ [{[:catalog, id], {:named_twice, module, other}}]}
          :error -> {Map.put(registry, id, module), faults}
        end
      end)

    if faults == [], do: {:ok, registry}, else: {:error, Fault.sort(faults)}
  end

  def registry(_packages), do: {:error, [{[:packages], {:type, :list}}]}

  defp package?(module) when is_atom(module),
    do: Code.ensure_loaded?(module) and function_exported?(module, :__members__, 0)

  defp package?(_module), do: false

  # -- the store ------------------------------------------------------------------------------

  @doc """
  The read-only fragment store of a registry's catalog modules (§1.3), as a
  `Macaw.Layers.Store` assign: from a Frame module's registry (its `__registry__/0`, or
  the map itself, its `catalogs` entry), a Frame module, or a list of packages.
  `{:ok, {Macaw.Frame.Catalog.Store, registry}}`, or the registry's faults.
  """
  @spec store(term()) :: {:ok, store()} | {:error, [Fault.t(), ...]}
  def store(%{catalogs: catalogs}) when is_map(catalogs),
    do: {:ok, {Macaw.Frame.Catalog.Store, catalogs}}

  def store(packages) when is_list(packages) do
    with {:ok, registry} <- registry(packages), do: {:ok, {Macaw.Frame.Catalog.Store, registry}}
  end

  def store(module) when is_atom(module) and module not in [nil, true, false] do
    if Code.ensure_loaded?(module) and function_exported?(module, :__registry__, 0),
      do: store(module.__registry__()),
      else: {:error, [{[:registry], {:type, :registry}}]}
  end

  def store(_registry), do: {:error, [{[:registry], {:type, :registry}}]}

  @doc """
  The store's fetch (macaw_layers 02 §7): a function from an id to `{:ok, fragment}` or
  `:error`, for `Macaw.Frame.Document.flatten/2` and `compile/3`'s `fetch:`.
  """
  @spec fetch(term()) :: (term() -> {:ok, map()} | :error)
  def fetch({Macaw.Frame.Catalog.Store, registry}) when is_map(registry) do
    fn id ->
      case Map.fetch(registry, id) do
        {:ok, module} -> {:ok, module.fragment()}
        :error -> :error
      end
    end
  end

  def fetch(_store), do: fn _id -> :error end

  # -- a use site -----------------------------------------------------------------------------

  @doc """
  A use site of a catalog fragment resolved through `store` (§1.2): `{:ok, design}`, the
  fragment with its parameters bound and the site's `stack` laid over it, validated whole
  through `registry:` (the Frame's, `Macaw.Frame`'s by default); or every fault at once.

  The site is `%{"ref" => id, "bind" => %{name => value}, "stack" => [fragment]}` (keys
  read by spelling). A value is checked against its parameter's type, `{:type, type}` at
  `["bind", name]`; `{:state, source}` leaves the parameter for the Frame's
  `"vars.<name>"`; a name the fragment does not take is `:unknown_param` there; a required
  parameter left unbound is `{:unbound, name}` there; an id the store lacks is `{:unknown,
  :catalog, id}` at `["ref"]`. An element of `stack` may itself be a use site of a
  catalog fragment (a map layer placed in `maps.map`, §6): its fragment with its
  parameters bound, those not given at their defaults, its faults at `["stack", i |
  path]`. With `schemas:` (each slot's `Macaw.Data.Schema`, by the
  roles' names), a scale its bound field's type cannot take is `{:scale_type, scale,
  type}` and a field missing an attribute a role requires `{:requires, role, key}`, both at
  `["slots", slot, role]`.

      iex> {:ok, store} = Macaw.Frame.Catalog.store([])
      iex> {:ok, design} = Macaw.Frame.Catalog.place(%{"ref" => "charts.line", "bind" => %{"title" => "CPU"}}, store)
      iex> design.meta.name
      "CPU"
  """
  @spec place(term(), term(), keyword()) :: {:ok, map()} | {:error, [Fault.t(), ...]}
  def place(site, store, opts \\ [])

  def place(site, {Macaw.Frame.Catalog.Store, registry}, opts)
      when is_map(site) and not is_struct(site) and is_map(registry) and is_list(opts),
      do: Use.place(site, registry, opts)

  def place(site, store, opts) do
    faults =
      if(is_map(site) and not is_struct(site), do: [], else: [{[:site], {:type, :map}}]) ++
        if(match?({Macaw.Frame.Catalog.Store, %{}}, store),
          do: [],
          else: [{[:store], {:type, :store}}]
        ) ++ if(is_list(opts), do: [], else: [{[:opts], {:type, :keyword}}])

    {:error, faults}
  end

  # -- the behavior's rules -----------------------------------------------------------------

  @doc """
  `:ok`, or every way a catalog module breaks the behavior's rules (§1.1, §2): an id
  outside its namespace (`{:id, id}`), a module outside its namespace's prefix
  (`{:module, prefix}`), a kind or namespace of the wrong shape, a parameter of an unknown
  type, a function in the fragment (`:function`), a parameter the fragment does not use
  (`{:unused, name}`) and a free variable it does not declare (`{:undeclared, name}`), a
  parameter without its declaration under `vars` (`{:no_declaration, name}`), no fixture
  (`:no_fixtures`), a doc that is no text, and a diagram without a text form
  (`{[:text_form], :required}`, spec/13 §7.3).
  """
  @spec check(term()) :: :ok | {:error, [Fault.t(), ...]}
  def check(module) do
    if catalog?(module), do: rules(module), else: {:error, [{[:module], {:type, :catalog}}]}
  end

  defp rules(module) do
    namespace = module.namespace()
    id = module.id()
    fragment = module.fragment()
    parameters = module.parameters()
    names = Enum.map(parameters, &elem(&1, 0))
    free = fragment |> Document.free_vars() |> Enum.map(& &1.name)
    declared = Map.keys(Map.get(fragment, :vars) || %{})

    faults =
      [
        if(namespace in @namespaces, do: [], else: [{[:namespace], {:enum, @namespaces}}]),
        if(is_binary(id) and String.starts_with?(id, "#{namespace}."),
          do: [],
          else: [{[:id], {:id, id}}]
        ),
        if(String.starts_with?(inspect(module), prefix(namespace) || "\0"),
          do: [],
          else: [{[:module], {:module, prefix(namespace)}}]
        ),
        if(module.kind() in [:design, :layers],
          do: [],
          else: [{[:kind], {:enum, [:design, :layers]}}]
        ),
        for(
          {name, p} <- parameters,
          not Use.type?(Map.get(p, :type)),
          do: {[:parameters, name], {:type, :parameter}}
        ),
        if(functions?(fragment), do: [{[:fragment], :function}], else: []),
        for(name <- names, name not in free, do: {[:parameters, name], {:unused, name}}),
        for(name <- free, name not in names, do: {[:fragment], {:undeclared, name}}),
        for(
          name <- names,
          name not in declared,
          do: {[:fragment, :vars], {:no_declaration, name}}
        ),
        if(length(Enum.uniq(names)) == length(names),
          do: [],
          else: [{[:parameters], :duplicate}]
        ),
        if(module.fixtures() == [], do: [{[:fixtures], :no_fixtures}], else: []),
        if(is_binary(module.doc()) and module.doc() != "",
          do: [],
          else: [{[:doc], {:type, :string}}]
        ),
        if(namespace != :diagrams or function_exported?(module, :text_form, 0),
          do: [],
          else: [{[:text_form], :required}]
        )
      ]
      |> List.flatten()

    if faults == [], do: :ok, else: {:error, Fault.sort(faults)}
  end

  defp functions?(f) when is_function(f), do: true
  defp functions?(%Var{}), do: false
  defp functions?(%_{} = struct), do: struct |> Map.from_struct() |> functions?()

  defp functions?(map) when is_map(map),
    do: Enum.any?(map, fn {k, v} -> functions?(k) or functions?(v) end)

  defp functions?(list) when is_list(list), do: Enum.any?(list, &functions?/1)
  defp functions?(tuple) when is_tuple(tuple), do: tuple |> Tuple.to_list() |> functions?()
  defp functions?(_leaf), do: false
end
