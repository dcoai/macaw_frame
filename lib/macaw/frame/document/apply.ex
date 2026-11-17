defmodule Macaw.Frame.Document.Apply do
  @moduledoc ~S"""
  Application (spec/02 §7): a design's variables resolved and its facts read, so what is
  left is a design with no hole in it.

  **Variables are parameters given at the use site** (§7.2). `bindings/2` judges what a
  site gives: a literal is checked against the declaration by
  `Macaw.Data.Parameter.validate/2`; `{:state, source}` binds the variable to a state
  source, which needs a default (`:bindable_without_default`) and a type (a `:term`
  variable is `{:not_bindable, "vars.<name>"}`). `apply/2` substitutes the values,
  defaults filling what is not given: resolution is single level, so a value that is
  itself a variable is `{:var_binding, name}` at every path the variable stood, and a
  variable with no value and no default is `{:unresolved, :var, name}` there. A bound
  variable is read at its default. Facts are then read from the schemas
  (`Macaw.Frame.Document.Facts`), and the result is judged whole, so a value is typed at
  the path where its variable stood.

      iex> design = %{vars: %{"unit" => %{type: :text, default: "ms"}},
      ...>   frames: %{"main" => %{kind: "cartesian"}},
      ...>   labels: [%{anchor: :title, text: "in \#{var(unit)}"}]}
      iex> {:ok, applied} = Macaw.Frame.Document.Apply.apply(design, vars: %{"unit" => "s"})
      iex> applied.labels
      [%{anchor: :title, text: "in s"}]
  """

  alias Macaw.Data.Parameter
  alias Macaw.Frame.Document
  alias Macaw.Frame.Document.{Facts, Migration}
  alias Macaw.Layers.{Fault, Var}

  @doc """
  The site's bindings of a design's variables judged (§2.4, §7.2): `{:ok, values}`, each
  variable's value (a state-bound one at its default), or every fault at the binding's
  name.
  """
  @spec bindings(term(), term()) :: {:ok, map()} | {:error, [Fault.t(), ...]}
  def bindings(design, given) when is_map(design) and is_map(given) do
    declarations = declarations(design)
    {state, literal} = Map.split_with(given, fn {_name, value} -> match?({:state, _}, value) end)

    state_faults =
      for {name, {:state, _source}} <- state,
          fault <- state_binding(name, Map.get(declarations, name)),
          do: fault

    literal_parameters = Map.drop(declarations, Map.keys(state))

    case {given_values(literal_parameters, literal), state_faults} do
      {{:ok, values}, []} ->
        {:ok,
         Map.merge(
           values,
           Map.new(state, fn {name, _} -> {name, default(declarations, name)} end)
         )}

      {{:ok, _values}, faults} ->
        {:error, Fault.sort(faults)}

      {{:error, faults}, more} ->
        {:error, Fault.sort(faults ++ more)}
    end
  end

  def bindings(_design, _given), do: {:error, [{[:vars], {:type, :map}}]}

  # The literals judged by their declarations; a variable given nothing and with no
  # default is no fault here, but `{:unresolved, :var, name}` where it stands.
  defp given_values(parameters, literal) do
    case Parameter.validate(parameters, literal) do
      {:ok, values} ->
        {:ok, values}

      {:error, faults} ->
        case Enum.reject(faults, &(elem(&1, 1) == :required)) do
          [] -> {:ok, Map.merge(defaults(parameters), literal)}
          faults -> {:error, faults}
        end
    end
  end

  defp defaults(parameters) do
    for {name, %{default: value}} <- parameters, into: %{}, do: {name, value}
  end

  defp state_binding(name, nil), do: [{[name], :unknown_param}]

  defp state_binding(name, declaration) do
    cond do
      Map.get(declaration, :type, :term) == :term -> [{[name], {:not_bindable, "vars.#{name}"}}]
      not Map.has_key?(declaration, :default) -> [{[name], :bindable_without_default}]
      true -> []
    end
  end

  defp default(declarations, name), do: declarations |> Map.get(name, %{}) |> Map.get(:default)

  # Each declaration in `Macaw.Data.Parameter`'s shape: its type `:term` when it says none.
  defp declarations(design) do
    case Map.get(Migration.canonical(design), :vars) do
      %{} = vars when not is_struct(vars) ->
        for {name, %{} = decl} <- vars, not is_struct(decl), into: %{} do
          {name,
           decl
           |> Map.take([:type, :default, :values, :legal_for, :doc])
           |> Map.put_new(:type, :term)}
        end

      _none ->
        %{}
    end
  end

  @doc """
  A design applied (§7): `vars:` the values a site or a host gives (`%{name => value}`,
  `{:state, source}` read at the variable's default), `schemas:` the schema bound to each
  slot (`%{slot => Macaw.Data.Schema.t()}`) its facts are read from, `opts` of
  `Macaw.Frame.Document.check/2` beside them. `{:ok, design}` with no variable or fact
  left, or every fault.
  """
  @spec apply(term(), term()) :: {:ok, map()} | {:error, [Fault.t(), ...]}
  def apply(design, opts \\ [])

  def apply(design, opts) when is_map(design) and not is_struct(design) and is_list(opts) do
    design = Migration.canonical(design)

    with {:ok, values} <- bindings(design, Keyword.get(opts, :vars, %{})),
         {:ok, bound} <- substitute(design, values),
         {:ok, read} <- facts(bound, Keyword.get(opts, :schemas)) do
      Document.check(read, Keyword.drop(opts, [:vars, :schemas]))
    end
  end

  def apply(_design, opts) when is_list(opts), do: {:error, [{[], {:type, {:node, :design}}}]}
  def apply(_design, _opts), do: {:error, [{[:opts], {:type, :keyword}}]}

  @doc """
  A design's variables resolved (§7.2, step 2 of compilation, §12.1): `{:ok, design,
  values, bound}`, the design with every variable replaced (its `vars` declarations
  kept), each variable's value, and each variable `given` binds to state with the paths it
  stood at (`%{name => [path]}`), which `Macaw.Frame.Compiled.bound/3` re-resolves; or
  every fault, `{:unresolved, :var, name}` and `{:var_binding, name}` at each path.
  """
  @spec variables(term(), term()) ::
          {:ok, map(), map(), %{String.t() => [list()]}} | {:error, [Fault.t(), ...]}
  def variables(design, given) when is_map(design) and not is_struct(design) and is_map(given) do
    design = Migration.canonical(design)

    with {:ok, values} <- bindings(design, given),
         {:ok, resolved} <- substitute(design, values) do
      state = for {name, {:state, _source}} <- given, into: MapSet.new(), do: name

      bound =
        for %{name: name, uses: uses} <- Var.free(Document, Map.delete(design, :vars)),
            MapSet.member?(state, name),
            into: %{},
            do: {name, Enum.map(uses, & &1.path)}

      {:ok, resolved, values, bound}
    end
  end

  def variables(design, _given) when is_map(design) and not is_struct(design),
    do: {:error, [{[:vars], {:type, :map}}]}

  def variables(_design, _given), do: {:error, [{[], {:type, {:node, :design}}}]}

  # Every variable the design uses given its value, single level: a value that is itself a
  # variable, or a variable with no value, is a fault at every path it stands.
  defp substitute(design, values) do
    free = Var.free(Document, Map.delete(design, :vars))

    faults =
      for %{name: name, uses: uses} <- free,
          reason <- [unresolved(values, name)],
          reason != nil,
          %{path: path} <- uses,
          do: {path, reason}

    case faults do
      [] ->
        bindings = Map.new(free, fn %{name: name} -> {name, Map.fetch!(values, name)} end)
        Macaw.Frame.Document.Choice.resolve(Var.bind(Document, design, bindings))

      faults ->
        {:error, Fault.sort(faults)}
    end
  end

  defp unresolved(values, name) do
    case Map.fetch(values, name) do
      {:ok, %Var{}} -> {:var_binding, name}
      {:ok, _value} -> nil
      :error -> {:unresolved, :var, name}
    end
  end

  defp facts(design, nil) do
    case Facts.facts(design) do
      [] -> {:ok, design}
      _some -> Facts.resolve(design, %{})
    end
  end

  defp facts(design, schemas), do: Facts.resolve(design, schemas)
end
