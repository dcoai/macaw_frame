defmodule Macaw.Draw.Generators do
  @moduledoc """
  Styles and colors a design names and the frame computes at render (spec/07 §25;
  visualize spec/14 §3.13, D-177), copied from visualize's `Visualize.Generators`: the
  stored call, the host module's macro, and the registry.

  A design stores **`{:generate, name, args}`** where a style or a color goes: `name` the
  generator's name as a string, `args` a list of literal terms or field bindings
  `{:field, f}`, read per datum.

      iex> Macaw.Draw.Generators.generate(:tenant_style, [{:field, "tenant"}])
      {:ok, {:generate, "tenant_style", [{:field, "tenant"}]}}

  A host defines generators as ordinary, tested Elixir:

      defmodule MyApp.Generators do
        use Macaw.Draw.Generators

        defgenerator tenant_style(tenant_id, ctx) do
          MyApp.Tenants.theme(tenant_id, ctx.assigns.viewer).message_style
        end
      end

  `use Macaw.Draw.Generators` imports `defgenerator/2` and compiles `__generators__/0`,
  the `{name, arity}` of every generator in definition order, each once. The last
  parameter is the context, `%{theme: theme, params: params, assigns: assigns}`. A
  generator must be pure in its arguments and context; **one that raises is a bug and
  surfaces as one**: nothing rescues it.

  **Registration is by module, from an explicit list** (`registry/1`); no application
  environment is read. A design's name is matched by spelling (`lookup/3`, `check/2`), and
  no atom is made from it. `call/4` resolves a stored call through a field reader the
  caller supplies, so the library never sees a row's shape.
  """

  alias Macaw.Draw.Scale.Check

  @typedoc "A stored generator call."
  @type call :: {:generate, String.t(), [term()]}
  @typedoc "Each generator `{name, arity}` by the module that defines it."
  @type registry :: %{{atom(), arity()} => module()}
  @typedoc "A refusal: faults with their paths."
  @type error :: {:error, [Macaw.Layers.Fault.t()]}

  # A plain word: what a design may name a generator.
  @word ~r/\A[a-z_][a-zA-Z0-9_]*\z/

  @doc false
  defmacro __using__(_opts) do
    quote do
      import Macaw.Draw.Generators, only: [defgenerator: 2]
      Module.register_attribute(__MODULE__, :macaw_generators, accumulate: true)
      @before_compile Macaw.Draw.Generators
    end
  end

  @doc false
  defmacro __before_compile__(env) do
    generators =
      env.module
      |> Module.get_attribute(:macaw_generators)
      |> Enum.reverse()
      |> Enum.uniq()

    quote do
      @doc false
      def __generators__, do: unquote(Macro.escape(generators))
    end
  end

  @doc """
  A generator: `defgenerator name(arg, …, ctx) do … end` is a public `def` of that head,
  recorded under the module's `__generators__/0`. The last parameter is the context. A
  generator of several clauses is defined clause by clause and listed once. A head
  without at least the context parameter is a `CompileError`.
  """
  defmacro defgenerator(head, body) do
    call = with {:when, _meta, [call, _guard]} <- head, do: call

    case call do
      {name, _meta, [_ | _] = args} when is_atom(name) ->
        quote do
          @macaw_generators {unquote(name), unquote(length(args))}
          def unquote(head), unquote(body)
        end

      _bare ->
        raise CompileError,
          file: __CALLER__.file,
          line: __CALLER__.line,
          description:
            "defgenerator needs a head with at least the context parameter, " <>
              "`name(arg, ..., ctx)`; got #{Macro.to_string(head)}"
    end
  end

  @doc "`generate(name, [])`."
  @spec generate(atom() | String.t()) :: {:ok, call()} | error
  def generate(name), do: generate(name, [])

  @doc """
  The stored call `{:generate, name, args}` of an atom or string name, held as its string:
  `{:ok, call}`, or `{[:name], {:type, :name}}` for a name that is not a plain word and
  `{[:args], {:type, :list}}` for arguments that are no list.
  """
  @spec generate(atom() | String.t(), [term()]) :: {:ok, call()} | error
  def generate(name, args) do
    faults =
      if(word?(name), do: [], else: [{[:name], {:type, :name}}]) ++
        if is_list(args), do: [], else: [{[:args], {:type, :list}}]

    if faults == [], do: {:ok, {:generate, spelling(name), args}}, else: {:error, faults}
  end

  defp word?(name) when is_atom(name) and name not in [nil, true, false],
    do: word?(Atom.to_string(name))

  defp word?(name) when is_binary(name), do: Regex.match?(@word, name)
  defp word?(_name), do: false

  defp spelling(name) when is_atom(name), do: Atom.to_string(name)
  defp spelling(name), do: name

  @doc """
  The registry of `modules`: `{:ok, registry}`, each `{name, arity}` by the module that
  defines it, or `{:error, faults}`: `{[i], {:not_generators, module}}` for a module that
  is not loaded or defines no `__generators__/0`, and `{[i], {:duplicate, name, arity,
  other}}` for a generator two modules define, at the later module's index.
  """
  @spec registry([module()]) :: {:ok, registry()} | error
  def registry(modules) when is_list(modules) do
    {registry, faults} =
      modules
      |> Enum.with_index()
      |> Enum.reduce({%{}, []}, fn {module, i}, {registry, faults} ->
        case generators(module) do
          {:ok, generators} ->
            Enum.reduce(generators, {registry, faults}, &register(&1, &2, module, i))

          :error ->
            {registry, [{[i], {:not_generators, module}} | faults]}
        end
      end)

    if faults == [], do: {:ok, registry}, else: {:error, Enum.reverse(faults)}
  end

  def registry(_modules), do: Check.bad(:list)

  defp generators(module) do
    with true <- is_atom(module) and Code.ensure_loaded?(module),
         true <- function_exported?(module, :__generators__, 0),
         list when is_list(list) <- module.__generators__() do
      {:ok, list}
    else
      _none -> :error
    end
  end

  defp register({name, arity} = key, {registry, faults}, module, i) do
    case Map.fetch(registry, key) do
      :error -> {Map.put(registry, key, module), faults}
      {:ok, ^module} -> {registry, faults}
      {:ok, other} -> {registry, [{[i], {:duplicate, name, arity, other}} | faults]}
    end
  end

  @doc """
  The generator whose atom's string is `name` at `arity`: `{:ok, {atom, module}}`, or
  `:error`. No atom is made from `name`.
  """
  @spec lookup(registry(), atom() | String.t(), arity()) ::
          {:ok, {atom(), module()}} | :error | error
  def lookup(registry, name, arity) when is_map(registry) and is_integer(arity) do
    spelled = if is_atom(name), do: Atom.to_string(name), else: name

    Enum.find_value(registry, :error, fn
      {{atom, ^arity}, module} -> if Atom.to_string(atom) == spelled, do: {:ok, {atom, module}}
      _other -> nil
    end)
  end

  def lookup(registry, _name, arity) do
    {:error,
     if(is_map(registry), do: [], else: [{[], {:type, :map}}]) ++
       if(is_integer(arity), do: [], else: [{[2], {:type, :integer}}])}
  end

  @doc "Whether the registry defines a generator of the name, by spelling, at any arity."
  @spec defines?(registry(), atom() | String.t()) :: boolean() | error
  def defines?(registry, name) when is_map(registry) do
    spelled = if is_atom(name), do: Atom.to_string(name), else: name
    Enum.any?(Map.keys(registry), fn {atom, _arity} -> Atom.to_string(atom) == spelled end)
  end

  def defines?(_registry, _name), do: Check.bad(:map)

  @doc """
  What the document's validator asks of a stored call: `:ok`, `{:error, {:undeclared,
  :generator, name}}` for a name the registry lacks, or `{:error, {:arity, :generator,
  name, n}}` for one registered at another arity, `n` the arguments given (the context
  counts one more).
  """
  @spec check(registry(), call()) :: :ok | {:error, tuple()} | error
  def check(registry, {:generate, _name, args} = call) when is_map(registry) and is_list(args) do
    case resolve(registry, call) do
      {:ok, _found} -> :ok
      {:error, _reason} = error -> error
    end
  end

  def check(registry, call),
    do: Check.types([{registry, :map}, {call, :call}])

  @doc """
  Resolves a stored call: each `{:field, f}` argument given to `read`, a 1-arity function
  reading a field of the datum being drawn, each literal as it is, the context last; the
  generator's result as `{:ok, result}`, or `check/2`'s `{:error, reason}`. The generator
  is called as it is: a raise is its own and passes through.
  """
  @spec call(registry(), call(), (term() -> term()), map()) :: {:ok, term()} | {:error, term()}
  def call(registry, {:generate, _name, args} = call, read, context)
      when is_map(registry) and is_list(args) and is_function(read, 1) and is_map(context) do
    with {:ok, {atom, module}} <- resolve(registry, call) do
      values =
        Enum.map(args, fn
          {:field, f} -> read.(f)
          literal -> literal
        end)

      {:ok, apply(module, atom, values ++ [context])}
    end
  end

  def call(registry, call, read, context) do
    {:error,
     for(
       {ok?, fault} <- [
         {is_map(registry), {[], {:type, :map}}},
         {Check.type?(call, :call), {[1], {:type, :call}}},
         {is_function(read, 1), {[2], {:type, :function}}},
         {is_map(context), {[3], {:type, :map}}}
       ],
       not ok?,
       do: fault
     )}
  end

  defp resolve(registry, {:generate, name, args}) do
    n = length(args)

    case lookup(registry, name, n + 1) do
      {:ok, found} ->
        {:ok, found}

      :error ->
        if defines?(registry, name),
          do: {:error, {:arity, :generator, name, n}},
          else: {:error, {:undeclared, :generator, name}}
    end
  end
end
