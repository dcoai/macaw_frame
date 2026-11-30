defmodule Macaw.Frame.Document.Choice do
  @moduledoc false
  # A value chosen by a parameter (spec/02 §7.5): `{:case, on, cases}`, written
  # `Macaw.Frame.Document.choose/2`, stands where a value can and is the value `cases`
  # gives `on` once `on` is resolved. It is how a catalog fragment's enumerated or boolean
  # parameter decides a value its parameter's own value is not (a legend position for
  # `"auto"`, a frame's model for a partition's shape, spec/13 §3).
  #
  # `on` is a variable until application; a literal there selects its case by spelling
  # (an atom's string, a string, a boolean, `nil`), and `:else` is the case of every value
  # no other case names. A case is a value, never a node: the map form
  # writes it under `$case` and reads it back as a value (§11.2). Before application the
  # validator reads a choice as the variable it is on, so a choice is typed where its
  # value stands once resolved, as a variable is (§7.1).

  alias Macaw.Base.Fault
  alias Macaw.Layers.Var

  @typedoc "A choice: the parameter it is on and the value of each of its values."
  @type t :: {:case, Var.t() | term(), map()}

  @doc false
  @spec choice?(term()) :: boolean()
  def choice?({:case, _on, cases}) when is_map(cases) and not is_struct(cases), do: true
  def choice?(_term), do: false

  @doc false
  # The variables a value holds inside its choices (the one it is on and those its cases
  # hold), the value itself a choice or a list of values; a map is walked by its owner.
  @spec vars(term()) :: [Var.t()]
  def vars({:case, on, cases} = choice) do
    if choice?(choice),
      do: Enum.uniq(within(on) ++ Enum.flat_map(Map.values(cases), &within/1)),
      else: []
  end

  def vars(list) when is_list(list), do: list |> Enum.flat_map(&vars/1) |> Enum.uniq()
  def vars(_value), do: []

  defp within(%Var{} = var), do: [var]
  defp within(%_{}), do: []
  defp within(list) when is_list(list), do: Enum.flat_map(list, &within/1)
  defp within(map) when is_map(map), do: map |> Map.values() |> Enum.flat_map(&within/1)

  defp within(tuple) when is_tuple(tuple),
    do: tuple |> Tuple.to_list() |> Enum.flat_map(&within/1)

  defp within(_leaf), do: []

  @doc false
  # The value with every choice on a variable read as that variable, and every choice on
  # a literal as its case: what the validator judges before application.
  @spec stand_in(term()) :: term()
  def stand_in(term) do
    walk(term, fn
      {:case, %Var{} = var, _cases} -> var
      choice -> chosen(choice)
    end)
  end

  @doc false
  # Every choice on a literal resolved to its case (§7.5): `{:ok, value}`, or a
  # `{:no_case, value}` fault at each choice whose value names no case. A choice still on
  # a variable stays, for the variable's own fault where it stands.
  @spec resolve(term()) :: {:ok, term()} | {:error, [Fault.t(), ...]}
  def resolve(term) do
    case faults(term, []) do
      [] -> {:ok, walk(term, &chosen/1)}
      faults -> {:error, Fault.sort(faults)}
    end
  end

  defp chosen({:case, %Var{}, _cases} = choice), do: choice

  defp chosen({:case, on, cases} = choice) do
    case pick(cases, on) do
      {:ok, value} -> value
      :error -> choice
    end
  end

  # The case of `on`: its own, its spelling's for an atom, else the `:else` case.
  defp pick(cases, on) do
    with :error <- Map.fetch(cases, on),
         :error <- spelled(cases, on) do
      Map.fetch(cases, :else)
    end
  end

  defp spelled(cases, on) when is_atom(on) and on not in [nil, true, false],
    do: Map.fetch(cases, Atom.to_string(on))

  defp spelled(_cases, _on), do: :error

  defp faults({:case, on, cases} = choice, path) do
    cond do
      not choice?(choice) -> []
      is_struct(on, Var) -> []
      pick(cases, on) == :error -> [{path, {:no_case, on}}]
      true -> faults(elem(pick(cases, on), 1), path)
    end
  end

  defp faults(%_{}, _path), do: []

  defp faults(map, path) when is_map(map),
    do: Enum.flat_map(map, fn {k, v} -> faults(v, path ++ [k]) end)

  defp faults(list, path) when is_list(list) do
    list |> Enum.with_index() |> Enum.flat_map(fn {v, i} -> faults(v, path ++ [i]) end)
  end

  defp faults(_leaf, _path), do: []

  # The term with `fun` applied to each choice, its result walked again.
  defp walk({:case, _on, cases} = choice, fun) when is_map(cases) do
    case fun.(choice) do
      ^choice -> choice
      other -> walk(other, fun)
    end
  end

  defp walk(%_{} = struct, _fun), do: struct
  defp walk(map, fun) when is_map(map), do: Map.new(map, fn {k, v} -> {k, walk(v, fun)} end)
  defp walk(list, fun) when is_list(list), do: Enum.map(list, &walk(&1, fun))
  defp walk(leaf, _fun), do: leaf
end
