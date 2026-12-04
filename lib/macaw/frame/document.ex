defmodule Macaw.Frame.Document do
  @moduledoc """
  The frame document: the `macaw_layers` document type a Frame draws (spec/02).

  A **design** is a BEAM term that names its data slots, its frames and their coordinate
  models, its layers and its labels, without a function anywhere in it (§1.1). This module
  is its type, implementing four behaviors:

  | Behavior | What it supplies | spec/02 |
  |---|---|---|
  | `Macaw.Layers.Document` | `validate/1`: every fault of a value, ordered by path | §10 |
  | `Macaw.Base.Version` | `current/0` and `step/2`, the type's own version line, from 1 | §9 |
  | `Macaw.Layers.Fragment` | the merge rules, identities, kinds and placement of its fragments | §8, §16 |
  | `Macaw.Layers.Form` | its tags, keys and atoms and its values' map form | §11 |

  The root kind is `:design`. A value built in Elixir is judged by `check/2`, with no
  encoding and no limit; a document from elsewhere is read by `read/2` through the
  kernel's gates. The value carries no `version` key: the version is the kernel's
  `"$version"` stamp. **Nothing raises on input**: every public function answers
  `{:ok, value}`, `:ok` or `{:error, faults}`, every fault by path.

      iex> design = %{frames: %{"main" => %{kind: "cartesian"}}}
      iex> Macaw.Frame.Document.check(design)
      {:ok, %{frames: %{"main" => %{kind: "cartesian"}}}}
      iex> Macaw.Frame.Document.root()
      :design
  """

  @behaviour Macaw.Layers.Document
  @behaviour Macaw.Base.Version
  @behaviour Macaw.Layers.Fragment
  @behaviour Macaw.Layers.Form

  alias Macaw.Frame.Document.{Limits, Migration, Schema, Validator, Words}
  alias Macaw.Frame.{Fact, Text}
  alias Macaw.Frame.Style.Parts
  alias Macaw.Base.{Fault, Names}
  alias Macaw.Layers.{Form, Fragment, Url, Var}

  @typedoc "A frame document: a `:design` node."
  @type design :: map()

  @typedoc "A fragment of the type: a design, or a part of one (§16)."
  @type fragment :: map()

  @typedoc "A fault: the path to the value, and why (`Macaw.Base.Fault`)."
  @type fault :: Fault.t()

  @kinds [:design, :composite, :frame, :layer, :label, :axis, :scale, :style, :paint] ++
           [:slot, :var, :theme, :meta, :interaction, :defaults, :budget, :grid]
  @wrappers %{
    composite: :composite,
    layer: :layer,
    label: :label,
    axis: :axis,
    scale: :scale,
    style: :style,
    paint: :paint,
    slot: :slot,
    var: :var,
    theme: :theme,
    meta: :meta,
    interaction: :interaction,
    defaults: :defaults,
    budget: :budget,
    layout: :grid
  }
  @kernel_limits Map.keys(Macaw.Layers.Limits.defaults())
  @read_options [:limits, :urls, :profile, :vocabulary, :registry, :generators]

  # -- reading and judging ------------------------------------------------------------------

  @doc """
  A design from elsewhere, its JSON text or its map form, read through the kernel's gates
  and judged, then canonical (§9.2, §11.1, §13.1). Options: `limits:` (the kernel's
  `bytes`, `depth` and `items` and this type's `ticks`, `iterations` and `counts`),
  `urls:` (the host's `Macaw.Layers.Url.Policy`, closed when not given), `profile:`,
  `vocabulary:`, `registry:` and `generators:`, as `check/2` takes them.

      iex> Macaw.Frame.Document.read(~s({"frames": {"main": {"kind": "cartesian"}}}))
      {:ok, %{frames: %{"main" => %{kind: "cartesian"}}}}
      iex> Macaw.Frame.Document.read(~s({"$version": 2, "frames": {}}))
      {:error, [{[], {:newer_schema, 2, 1}}]}
  """
  @spec read(term(), term()) :: {:ok, design()} | {:error, [fault(), ...]}
  def read(input, opts \\ [])

  def read(input, opts)
      when (is_binary(input) or (is_map(input) and not is_struct(input))) and is_list(opts) do
    with :ok <- options(opts, @read_options),
         [] <- map_form(input, []),
         {kernel, own} = split_limits(Keyword.get(opts, :limits, [])),
         {:ok, map} <- Form.gates(input, __MODULE__, limits: kernel),
         {:ok, value} <-
           Form.from_map(Map.delete(map, "$version"), __MODULE__,
             vocabulary: Keyword.get(opts, :vocabulary, %{})
           ),
         [] <- Limits.counts(value, own),
         {:ok, design} <- check(value, Keyword.drop(opts, [:limits, :vocabulary])) do
      case Url.Policy.check(design, Keyword.get(opts, :urls, %Url.Policy{})) do
        [] -> {:ok, design}
        faults -> {:error, faults}
      end
    else
      [_ | _] = faults -> {:error, Fault.sort(faults)}
      {:error, _faults} = error -> error
    end
  end

  def read(_input, opts) when is_list(opts), do: {:error, [{[], {:type, :document}}]}
  def read(_input, _opts), do: {:error, [{[:opts], {:type, :keyword}}]}

  # A map given to `read/2` is a document's map form, what JSON decodes to: string keys,
  # and strings, numbers, booleans, `nil`, lists and maps of those. Any other term is a
  # value built in Elixir, `check/2`'s to judge, refused here at its path.
  defp map_form(text, _path) when is_binary(text), do: []
  defp map_form(n, _path) when is_number(n) or is_boolean(n) or is_nil(n), do: []

  defp map_form(list, path) when is_list(list) do
    if proper?(list),
      do: list |> Enum.with_index() |> Enum.flat_map(fn {v, i} -> map_form(v, path ++ [i]) end),
      else: [{path, {:type, :map_form}}]
  end

  defp map_form(%{} = map, path) when not is_struct(map) do
    Enum.flat_map(map, fn
      {k, v} when is_binary(k) -> map_form(v, path ++ [k])
      {k, _v} -> [{path ++ [k], {:type, :map_form}}]
    end)
  end

  defp map_form(_other, path), do: [{path, {:type, :map_form}}]

  defp proper?([]), do: true
  defp proper?([_ | tail]), do: proper?(tail)
  defp proper?(_improper), do: false

  defp split_limits(limits) when is_list(limits) or is_map(limits) do
    limits = Enum.to_list(limits)

    {Enum.filter(limits, &kernel_limit?/1), Enum.reject(limits, &kernel_limit?/1)}
  end

  defp split_limits(other), do: {other, []}

  defp kernel_limit?({name, _value}), do: name in @kernel_limits
  defp kernel_limit?(_other), do: false

  @doc """
  A value built in Elixir canonicalized (`Macaw.Frame.Document.Migration.canonical/1`)
  and judged (§13.1): `{:ok, design}` in its canonical shape, or every fault by path.
  Options: `profile:` (`:roles` by default, `:open` to allow literal colors, §1.6),
  `registry:` (`%{layers: %{name => module}, models: %{name => module}, operations:
  registry, step_context: map}`, the registries the Frame module fixes, and the context
  its spatial steps run under; without `layers` or `models` a kind's or a model's name is
  not looked up, without `operations` steps go through `macaw_data`'s own package),
  `generators:`, `urls:`, and `theme:`, the theme the design draws in, which every typed
  color's name must resolve in (§3.2): without it a name is judged against the design's own
  theme, built-in or inline, and a design that carries none only needs well-formed names.

      iex> Macaw.Frame.Document.check(%{frames: %{main: %{kind: :cartesian}}})
      {:ok, %{frames: %{"main" => %{kind: "cartesian"}}}}
      iex> Macaw.Frame.Document.check(%{layers: []})
      {:error, [{[:frames], :required}]}
  """
  @spec check(term(), term()) :: {:ok, design()} | {:error, [fault(), ...]}
  def check(value, opts \\ [])

  def check(value, opts) when is_list(opts) do
    with :ok <- options(opts, (@read_options -- [:limits, :vocabulary]) ++ [:theme]) do
      case Validator.validate(value, validator_options(opts)) do
        :ok -> {:ok, Migration.canonical(value)}
        {:error, _faults} = error -> error
      end
    end
  end

  def check(_value, _opts), do: {:error, [{[:opts], {:type, :keyword}}]}

  defp validator_options(opts) do
    registry = Keyword.get(opts, :registry, %{})
    registry = if is_map(registry), do: registry, else: %{}

    [
      profile: Keyword.get(opts, :profile, :roles),
      layers: Map.get(registry, :layers),
      models: Map.get(registry, :models),
      operations: Map.get(registry, :operations),
      step_context: Map.get(registry, :step_context, %{}),
      generators: Keyword.get(opts, :generators)
    ] ++ Keyword.take(opts, [:theme])
  end

  defp options(opts, known) do
    faults =
      Enum.flat_map(opts, fn
        {key, value} when is_atom(key) -> option(key, value, known)
        other -> [{[:opts], {:type, {:keyword, other}}}]
      end)

    if faults == [], do: :ok, else: {:error, Fault.sort(faults)}
  end

  defp option(key, value, known) do
    if key in [:limits | known], do: option(key, value), else: [{[key], :unknown_key}]
  end

  defp option(:profile, profile) when profile in [:roles, :open], do: []
  defp option(:profile, _profile), do: [{[:profile], {:enum, [:roles, :open]}}]
  defp option(:urls, %Url.Policy{}), do: []
  defp option(:urls, _urls), do: [{[:urls], {:type, :url_policy}}]
  defp option(:registry, registry) when is_map(registry) and not is_struct(registry), do: []
  defp option(:registry, _registry), do: [{[:registry], {:type, :registry}}]
  defp option(:theme, %Macaw.Layers.Theme{}), do: []
  defp option(:theme, _theme), do: [{[:theme], {:type, :theme}}]
  defp option(_key, _value), do: []

  @doc """
  The type's `validate/1` (§10): `:ok`, or every fault of the value by path, under the
  default profile and with no registry. `check/2` takes the reader's options.
  """
  @impl Macaw.Layers.Document
  @spec validate(term()) :: :ok | {:error, [fault(), ...]}
  def validate(value), do: Validator.validate(value)

  @doc """
  Per-kind validity (§16.1): a fragment of `kind` validated alone, needing no key and
  looking up no reference. `kind` is one of `kinds/0`.

      iex> Macaw.Frame.Document.validate(%{style: %{extends: "nowhere"}}, :style)
      :ok
  """
  @spec validate(term(), term()) :: :ok | {:error, [fault(), ...]}
  def validate(fragment, kind) when kind in @kinds, do: Validator.validate_kind(fragment, kind)
  def validate(_fragment, _kind), do: {:error, [{[:kind], {:enum, @kinds}}]}

  @doc """
  One fault as a line a person reads, the root named `design` (§10.1).

      iex> Macaw.Frame.Document.format({[:layers, 0, :kind], :required})
      "layers[0].kind: is required"
  """
  @spec format(term()) :: String.t()
  def format({path, _reason} = fault) when is_list(path),
    do: Fault.format(fault, root: "design", words: Validator.Words.all())

  def format(other), do: "design: #{inspect(other)}"

  # -- the terms ------------------------------------------------------------------------------

  @doc """
  A variable (§7.1): `%Macaw.Layers.Var{name: name}`, its name a string. A name that is no
  name answers `{:error, faults}`.

      iex> Macaw.Frame.Document.var(:unit)
      %Macaw.Layers.Var{name: "unit"}
  """
  @spec var(term()) :: Var.t() | {:error, [fault(), ...]}
  def var(name) do
    if Names.name?(name),
      do: Var.new(Names.name(name)),
      else: {:error, [{[:name], {:type, :name}}]}
  end

  @doc """
  A value chosen by a parameter (§7.5): `{:case, var(name), cases}`, the value `cases`
  gives the variable's value once it is resolved, each case a value read by its spelling.
  Arguments that are no name and no map of cases answer `{:error, faults}`.

      iex> Macaw.Frame.Document.choose(:shape, %{"pie" => 0, "donut" => 0.6})
      {:case, %Macaw.Layers.Var{name: "shape"}, %{"donut" => 0.6, "pie" => 0}}
  """
  @spec choose(term(), term()) :: {:case, Var.t(), map()} | {:error, [fault(), ...]}
  def choose(name, cases) when is_map(cases) and not is_struct(cases) do
    case var(name) do
      %Var{} = var -> {:case, var, cases}
      {:error, _faults} = error -> error
    end
  end

  def choose(name, _cases) do
    faults = if Names.name?(name), do: [], else: [{[:name], {:type, :name}}]
    {:error, faults ++ [{[:cases], {:type, :map}}]}
  end

  @doc """
  A fact (§7.3): `%Macaw.Frame.Fact{}`, the attribute `key` of `field` in the schema bound
  to `slot`; `{:error, faults}` for arguments that are none.

      iex> Macaw.Frame.Document.fact("primary", :latency, :unit)
      %Macaw.Frame.Fact{slot: "primary", field: "latency", key: :unit}
  """
  @spec fact(term(), term(), term()) :: Fact.t() | {:error, [fault(), ...]}
  def fact(slot, field, key) do
    case Fact.new(slot, field, key) do
      {:ok, fact} -> fact
      {:error, _faults} = error -> error
    end
  end

  # -- the contract and the facts (§7.3) --------------------------------------------------------

  @doc """
  A design's contract (§7.3): `%{slot => %{field => [key, …]}}`, each slot's `requires`
  and every attribute a fact of it reads, keys in `Macaw.Frame.Fact.keys/0` order.
  """
  @spec contract(term()) :: %{String.t() => %{String.t() => [atom()]}}
  def contract(design), do: Macaw.Frame.Document.Facts.contract(Migration.canonical(design))

  @doc """
  The type check of a design's bindings against its slots' schemas (§7.3): a field read
  through a scale its schema type cannot take is `{:invalid_for, type}` at the channel.
  """
  @spec check_types(term(), term()) :: :ok | {:error, [fault(), ...]}
  def check_types(design, schemas),
    do: Macaw.Frame.Document.Types.check_types(Migration.canonical(design), schemas)

  # -- compilation (§12) ----------------------------------------------------------------------

  @doc """
  A design compiled once per document change (§12.1): `{:ok, %Macaw.Frame.Compiled{}}`,
  what the Frame's `init/2` holds, sized at the context's size; or the faults of the first
  step that found any, so a binding fault is never mixed with a validator fault.

  `context` is the component context's fields compilation reads (a
  `Macaw.Component.Context` when macaw_component joins with the Frame, #11): `theme:`
  (the page's, the default theme without one), `size:` (`{width, height}`, `{600, 400}`),
  `schemas:` (each slot's `Macaw.Data.Schema`, its facts read from it), `standalone:`
  (`true` when the Frame draws alone, so the design's theme applies), `sync:` (the cell's
  group), `units:`, `zone:` and `metrics:` (the text measurer, a module implementing
  `Macaw.Layers.Text.Metrics`, resolved once with the theme's font; the estimate without one, any other module
  `{:type, :metrics}` at `[:context, :metrics]`). Options: `vars:` (each variable's value, `{:state,
  source}` for one bound to state), `fetch:` (a store's fetch, for a composite's
  references), `registry:` (`%{layers: %{name => module}, models: %{name => module},
  operations: registry, step_context: map}`; macaw_frame's models when it gives none;
  layer kinds join macaw_frame's package with #10), `generators:`, `urls:`, `profile:`,
  `limits:`, `ceiling:` (`1000`), `motion:` (`:full` or `:reduce`) and `themes:` (the
  host's themes by name).

  The steps (§12.1): flatten, resolve variables, resolve facts, validate the whole,
  resolve the theme, resolve kinds and models, resolve styles, set up the scales, plan
  regions and declarations.

      iex> design = %{frames: %{"main" => %{kind: "cartesian"}}}
      iex> {:ok, compiled} = Macaw.Frame.Document.compile(design, %{size: {300, 200}})
      iex> compiled.models["main"].plot
      %{width: 240, height: 150}
  """
  @spec compile(term(), term(), term()) ::
          {:ok, Macaw.Frame.Compiled.t()} | {:error, [fault(), ...]}
  def compile(design, context, opts \\ []),
    do: Macaw.Frame.Document.Compile.run(design, context, opts)

  @doc """
  What a Frame drawing `design` declares (§12.3), without a context, every bindable
  variable at its default: `slots`, `writes`, `local`, `events`, `announces`,
  `stylesheets`, `proxy_routes` and `isolation`. The `local` keys are named under the
  placeholder group `"<group>"`, which the cell's `sync` setting names; `registry` as
  `compile/3`'s.

      iex> {:ok, declared} = Macaw.Frame.Document.declarations(%{frames: %{"main" => %{kind: "cartesian"}}}, %{})
      iex> {declared[:announces], declared[:events]}
      {["point"], []}
  """
  @spec declarations(term(), term()) :: {:ok, keyword()} | {:error, [fault(), ...]}
  defdelegate declarations(design, registry),
    to: Macaw.Frame.Document.Compile,
    as: :design_declarations

  # -- inspecting a stack (§15) ---------------------------------------------------------------

  @doc """
  Provenance (§15.1): `Macaw.Layers.Fragment.explain/2` with this type, for the layers of
  a stack (each a fragment, or `{name, fragment}`), one entry per leaf of the stacked
  result, `%{path, value, layer, overrode}`, recomputed by `stack/1`'s own merge. A term
  that is no list of fragments answers `[]`.

      iex> [entry] = Macaw.Frame.Document.explain([{"house", %{meta: %{name: "a"}}}, {"mine", %{meta: %{name: "b"}}}])
      iex> {entry.path, entry.value, entry.layer, entry.overrode}
      {[:meta, :name], "b", "mine", ["house"]}
  """
  @spec explain(term()) :: [map()]
  def explain(layers) when is_list(layers) do
    if Enum.all?(layers, &layer?/1),
      do: Fragment.explain(__MODULE__, Enum.map(layers, &canonical_layer/1)),
      else: []
  end

  def explain(_layers), do: []

  @doc """
  The variables a fragment or a stack still demands (§15.2), each with its uses, its
  parameter declaration and the types expected where it stands.
  """
  @spec free_vars(term()) :: [map()]
  defdelegate free_vars(fragment), to: Macaw.Frame.Document.FreeVars

  # -- composition (§8) -----------------------------------------------------------------------

  @doc """
  The union of two fragments meant to be disjoint (§8.1): `Macaw.Layers.Fragment.compose/3`
  with this type; a name the two declare differently is `:conflict` at its path.
  """
  @spec compose(term(), term()) :: {:ok, fragment()} | {:error, [fault(), ...]}
  def compose(a, b) when is_map(a) and not is_struct(a) and is_map(b) and not is_struct(b),
    do: Fragment.compose(__MODULE__, Migration.canonical(a), Migration.canonical(b))

  def compose(a, b) do
    faults =
      for {name, v} <- [a: a, b: b],
          not (is_map(v) and not is_struct(v)),
          do: {[name], {:type, :fragment}}

    {:error, faults}
  end

  @doc """
  The cascade of fragments meant to overlap (§8.1): `Macaw.Layers.Fragment.stack/2` with
  this type, the higher layer's word winning; a layer may be named, `{name, fragment}`.
  A term that is no list of fragments answers `{:error, faults}`.
  """
  @spec stack(term()) :: fragment() | {:error, [fault(), ...]}
  def stack(layers) when is_list(layers) do
    faults =
      for {layer, i} <- Enum.with_index(layers), not layer?(layer), do: {[i], {:type, :fragment}}

    if faults == [],
      do: Fragment.stack(__MODULE__, Enum.map(layers, &canonical_layer/1)),
      else: {:error, faults}
  end

  def stack(_layers), do: {:error, [{[], {:type, :layers}}]}

  defp layer?({_name, fragment}), do: is_map(fragment) and not is_struct(fragment)
  defp layer?(fragment), do: is_map(fragment) and not is_struct(fragment)

  defp canonical_layer({name, fragment}), do: {name, Migration.canonical(fragment)}
  defp canonical_layer(fragment), do: Migration.canonical(fragment)

  @doc """
  A composite flattened through `fetch` (§16.4): `Macaw.Layers.Composite.flatten/3` with
  this type, `{:ok, design, %{missing: [...], keyless: [...]}}`, a missing reference
  masked at its site and reported, or `{:error, {:cycle, chain}}`. A fragment that is no
  composite flattens to itself, canonical.
  """
  @spec flatten(term(), term()) ::
          {:ok, design(), %{missing: list(), keyless: list()}}
          | {:error, {:cycle, list()} | [fault(), ...]}
  def flatten(fragment, fetch)
      when is_map(fragment) and not is_struct(fragment) and is_function(fetch, 1) do
    Macaw.Layers.Composite.flatten(__MODULE__, canonical_fragment(fragment), fn id ->
      case fetch.(id) do
        {:ok, body} when is_map(body) -> {:ok, canonical_fragment(body)}
        _missing -> :error
      end
    end)
  end

  def flatten(fragment, fetch) do
    faults =
      if(is_map(fragment) and not is_struct(fragment),
        do: [],
        else: [{[:fragment], {:type, :fragment}}]
      ) ++
        if is_function(fetch, 1), do: [], else: [{[:fetch], {:type, :function}}]

    {:error, faults}
  end

  # A composite's sites read in their canonical shape, each site's local as the fragment
  # it is; any other fragment canonical as a design.
  defp canonical_fragment(%{composite: %{uses: uses} = composite} = fragment)
       when map_size(fragment) == 1 and is_list(uses) do
    uses =
      Enum.map(uses, fn
        %Macaw.Layers.Use{local: local} = use when is_map(local) ->
          %{use | local: canonical_fragment(local)}

        other ->
          other
      end)

    %{composite: %{composite | uses: uses}}
  end

  defp canonical_fragment(fragment), do: Migration.canonical(fragment)

  # -- Macaw.Base.Version --------------------------------------------------------------------

  @doc "The type's current version (§9.1): `1`."
  @impl Macaw.Base.Version
  @spec current() :: pos_integer()
  defdelegate current(), to: Migration

  @doc "The step from one version to the next (§9.1); the line has none yet."
  @impl Macaw.Base.Version
  @spec step(term(), term()) :: {:ok, map()} | {:error, [fault(), ...]}
  defdelegate step(document, from), to: Migration

  # -- Macaw.Layers.Fragment -----------------------------------------------------------------

  @doc "The root kind: `:design` (§1.1)."
  @impl Macaw.Layers.Fragment
  @spec root() :: :design
  def root, do: :design

  @doc """
  A key's merge rule in the kernel's terms (§1.5): its rule, the node kind of a node-valued
  key, and the node kind of a list's or a name map's members; `nil` for a key the kind
  does not have. `budget` is a kind of its own at the design (§16.1).

      iex> Macaw.Frame.Document.key(:design, :layers)
      %{merge: :concat, node: nil, element: :layer}
      iex> Macaw.Frame.Document.key(:style, :fill)
      %{merge: {:type, :style}, node: :paint, element: nil}
  """
  @impl Macaw.Layers.Fragment
  @spec key(term(), term()) :: Fragment.spec() | nil
  def key(:design, :budget), do: %{merge: :override, node: :budget, element: nil}

  def key(kind, key) do
    case Schema.key(kind, key) do
      %{merge: merge, type: type} ->
        %{merge: merge, node: node_kind(type), element: element(type)}

      nil ->
        nil
    end
  end

  defp node_kind({:node, kind}), do: kind
  defp node_kind({:one_of, types}), do: Enum.find_value(types, &node_kind/1)
  defp node_kind(_type), do: nil

  defp element({:list, inner}), do: node_kind(inner)
  defp element({:map, inner}), do: node_kind(inner)
  defp element(_type), do: nil

  @doc """
  The identity of an element of a `:concat` list (§8.3): a layer's and a label's `id`, an
  axis's `{scale, side}`, and `nil` for anything else, which appends.
  """
  @impl Macaw.Layers.Fragment
  @spec identity(term(), term()) :: term()
  def identity(:axis, %{scale: scale, side: side}), do: {scale, side}
  def identity(kind, %{id: id}) when kind in [:layer, :label], do: id
  def identity(_kind, _element), do: nil

  @doc "The kinds of a fragment (§16.1), `:design` first."
  @impl Macaw.Layers.Fragment
  @spec kinds() :: [atom(), ...]
  def kinds, do: @kinds

  @doc """
  The kind a singular wrapper key names (§16.1), or `nil`.

      iex> Macaw.Frame.Document.wrapper(:layer)
      :layer
      iex> Macaw.Frame.Document.wrapper(:frames)
      nil
  """
  @impl Macaw.Layers.Fragment
  @spec wrapper(term()) :: atom() | nil
  def wrapper(key), do: Map.get(@wrappers, key)

  @doc """
  Where a site's contribution of `kind` lands in a design (§16.4): a layer or a label
  appended to its list, an axis to the frame `"main"`'s axes and a scale under its key
  there, a name-keyed kind under the site's key (`:keyless` without one), a frame merged
  as a node, the rest under its design key.
  """
  @impl Macaw.Layers.Fragment
  @spec place(term(), term(), term()) :: {:ok, map()} | :keyless
  def place(kind, contribution, key) when is_map(contribution) and not is_struct(contribution) do
    case Map.to_list(contribution) do
      [{wrapper, body}] when is_map_key(@wrappers, wrapper) ->
        wrapped(kind, body, Names.name(key))

      _design_keys ->
        {:ok, contribution}
    end
  end

  def place(_kind, _contribution, _key), do: :keyless

  defp wrapped(:layer, body, _key), do: {:ok, %{layers: [body]}}
  defp wrapped(:label, body, _key), do: {:ok, %{labels: [body]}}
  defp wrapped(:axis, body, _key), do: {:ok, %{frames: %{"main" => %{axes: [body]}}}}
  defp wrapped(:composite, body, _key), do: {:ok, %{composite: body}}

  defp wrapped(kind, body, key) when kind in [:style, :paint, :slot, :var, :scale] do
    if is_binary(key) do
      case kind do
        :style -> {:ok, %{styles: %{key => body}}}
        :paint -> {:ok, %{defs: %{key => body}}}
        :slot -> {:ok, %{slots: %{key => body}}}
        :var -> {:ok, %{vars: %{key => body}}}
        :scale -> {:ok, %{frames: %{"main" => %{scales: %{key => body}}}}}
      end
    else
      :keyless
    end
  end

  defp wrapped(:grid, body, _key), do: {:ok, %{layout: body}}
  defp wrapped(kind, body, _key), do: {:ok, %{kind => body}}

  @doc """
  The variables a value of the type's own syntax holds (§7.4, §7.5): a text's variable
  holes, and the variables a choice holds (the one it is on and those of its cases), at
  the key the text or the choice stands at; `[]` elsewhere.
  """
  @impl Macaw.Layers.Fragment
  @spec holes(term(), term(), term()) :: [Var.t()]
  def holes(kind, key, value) when is_binary(value) do
    if text?(kind, key) and Text.template?(value) do
      case Text.parse(value) do
        {:ok, parts} -> parts |> Enum.filter(&is_struct(&1, Var)) |> Enum.uniq()
        {:error, _reason} -> []
      end
    else
      []
    end
  end

  def holes(_kind, _key, value), do: Macaw.Frame.Document.Choice.vars(value)

  @doc """
  A text with its variable holes substituted by `bindings` (§7.4), written back as a
  string: a literal value written into the text, a variable renaming the hole. Any other
  value as it is.
  """
  @impl Macaw.Layers.Fragment
  @spec bind_holes(term(), term(), term(), term()) :: term()
  def bind_holes(kind, key, value, bindings) when is_binary(value) and is_map(bindings) do
    with true <- text?(kind, key) and Text.template?(value),
         {:ok, parts} <- Text.parse(value) do
      parts
      |> Enum.map(fn
        %Var{name: name} = var -> Map.get(bindings, name, var)
        part -> part
      end)
      |> Text.unparse()
    else
      _plain -> value
    end
  end

  def bind_holes(_kind, _key, value, _bindings), do: value

  defp text?(kind, key) do
    case Schema.key(kind, key) do
      %{type: :text} -> true
      _other -> false
    end
  end

  @doc """
  Two values of a style's part laid by the merge rule (§3.5), for the `{:type, :style}`
  rule: key by key, or the later whole but for what no type decides when the two name
  different types (a paint's `opacity`, a stroke's `width`, `dash`, `join`, `cap`,
  `placement`).
  """
  @impl Macaw.Layers.Fragment
  @spec merge(term(), term(), term()) :: term()
  def merge(:style, lower, higher), do: Parts.merge_part(part_of(lower, higher), lower, higher)
  def merge(_rule, _lower, higher), do: higher

  # Which part two values are, read off their keys: a stroke has keys no fill has.
  defp part_of(lower, higher) do
    keys = keys(lower) ++ keys(higher)

    cond do
      Enum.any?(keys, &(&1 in [:dash, :join, :cap, :placement, :non_scaling])) -> :stroke
      :width in keys and :hatch not in [type(lower), type(higher)] -> :stroke
      true -> :fill
    end
  end

  defp keys(map) when is_map(map) and not is_struct(map), do: Map.keys(map)
  defp keys(_value), do: []

  defp type(%{type: type}), do: type
  defp type(_value), do: nil

  @doc """
  A style part written as a shorthand on one side and as a part on the other, both as the
  part (§3.1), so the two merge key by key (§8.4).
  """
  @impl Macaw.Layers.Fragment
  @spec normalize(term(), term(), term(), term()) :: {term(), term()}
  def normalize(kind, k, lower, higher)
      when kind in [:style, :defaults, :kind_defaults] and k in [:fill, :stroke, :curve, :effect] do
    if node_map?(lower) != node_map?(higher),
      do: {Parts.part(k, lower), Parts.part(k, higher)},
      else: {lower, higher}
  end

  def normalize(_kind, _k, lower, higher), do: {lower, higher}

  defp node_map?(v), do: is_map(v) and not is_struct(v)

  @doc """
  What of a lower part a higher one keeps (§3.5, §8.4): a part whose `type` changes keeps
  only what no type decides.
  """
  @impl Macaw.Layers.Fragment
  @spec under(term(), term(), term()) :: term()
  defdelegate under(kind, lower, higher), to: Parts

  @doc """
  A site's contribution with its composite's `defaults` under what it places, the
  composite's farther and each node's nearer (§8.4, D-174).
  """
  @impl Macaw.Layers.Fragment
  @spec scope(term(), term(), term()) :: term()
  defdelegate scope(composite, contribution, key), to: Macaw.Frame.Document.Composite

  @doc """
  A keyed whole-design contribution placed under its key (§8.4, §16.4): its frames as the
  key, its layers and labels retargeted, their ids prefixed by the key.
  """
  @impl Macaw.Layers.Fragment
  @spec place_whole(term(), term()) :: {:ok, map()}
  def place_whole(contribution, key),
    do: Macaw.Frame.Document.Composite.place_whole(contribution, Names.name(key))

  @doc """
  The ids left at reference sites resolved through the fetch (§8.4, D-103): a style
  inlined, a scale or slot declared under a synthesized key, a missing one reported.
  """
  @impl Macaw.Layers.Fragment
  @spec inline(term(), term()) :: {map(), [{term(), list()}]}
  defdelegate inline(design, fetch), to: Macaw.Frame.Document.Composite

  @doc "A whole design as inline sites, one kind each, keyed where the design keyed them (§8.4)."
  @impl Macaw.Layers.Fragment
  @spec decompose(term()) :: [Macaw.Layers.Use.t()]
  defdelegate decompose(design), to: Macaw.Frame.Document.Composite

  # -- Macaw.Layers.Form ---------------------------------------------------------------------

  @doc "The type's tag table (§11.2), `Macaw.Frame.Document.Tags`."
  @impl Macaw.Layers.Form
  @spec tags() :: module()
  def tags, do: Macaw.Frame.Document.Tags

  @doc "The keys a fragment's map form reads as atoms (§11.1)."
  @impl Macaw.Layers.Form
  @spec keys() :: Macaw.Base.Vocabulary.table()
  defdelegate keys(), to: Words

  @doc "The atoms a `$atom` may spell (§9.3)."
  @impl Macaw.Layers.Form
  @spec atoms() :: Macaw.Base.Vocabulary.table()
  defdelegate atoms(), to: Words

  @doc """
  A value's own map form (§11.2), `:default` for anything the kernel writes.

      iex> Macaw.Frame.Document.encode_value({12, :pt})
      {:ok, %{"$unit" => [12, "pt"]}}
      iex> Macaw.Frame.Document.encode_value({:field, "sha"})
      {:ok, %{"$field" => "sha"}}
  """
  @impl Macaw.Layers.Form
  @spec encode_value(term()) :: {:ok, term()} | :default
  defdelegate encode_value(term), to: Macaw.Frame.Document.Form

  @doc """
  The value under one of the type's tags, its payload read; `:default` for a payload the
  type does not read, which the reader refuses at its path.

      iex> Macaw.Frame.Document.decode_value("$unit", [12, "pt"])
      {:ok, {12, :pt}}
      iex> Macaw.Frame.Document.decode_value("$unit", [12, "parsec"])
      :default
  """
  @impl Macaw.Layers.Form
  @spec decode_value(term(), term()) :: {:ok, term()} | :default
  def decode_value(tag, payload) when is_binary(tag),
    do: Macaw.Frame.Document.Form.decode_value(tag, payload)

  def decode_value(_tag, _payload), do: :default

  @doc """
  Whether the map at `path` is keyed by names (§11.1).

      iex> Macaw.Frame.Document.name_map?([:frames, "main", :scales])
      true
      iex> Macaw.Frame.Document.name_map?([:frames, "main"])
      false
  """
  @impl Macaw.Layers.Form
  @spec name_map?(term()) :: boolean()
  def name_map?(path) when is_list(path), do: Macaw.Frame.Document.Form.name_map?(path)
  def name_map?(_path), do: false
end
