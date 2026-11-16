defmodule Macaw.Frame.Document.FreeVars do
  @moduledoc ~S"""
  The variables a stack still demands (spec/02 §15.2): one entry per variable still open
  in a fragment or a stack of fragments, ordered by name, each
  `%{name, uses, parameter, expects}`: its uses as `Macaw.Layers.Var.free/2` answers them
  (each `%{path, layer}`), its declaration under the stack's `vars` (`nil` when none
  declares it), and the types the schema expects at the paths it stands at, the type a
  value given for it is held to once applied.

      iex> fragment = %{vars: %{"unit" => %{type: :text}},
      ...>   labels: [%{anchor: :title, text: "\#{var(unit)}"}], frames: %{"m" => %{z: %Macaw.Layers.Var{name: "z"}}}}
      iex> [unit, z] = Macaw.Frame.Document.FreeVars.free_vars(fragment)
      iex> {unit.name, unit.parameter, unit.expects, z.parameter, z.expects}
      {"unit", %{type: :text}, [:text], nil, [:integer]}
  """

  alias Macaw.Frame.Document
  alias Macaw.Frame.Document.{Migration, Schema}
  alias Macaw.Layers.Var

  @doc "The open variables of a fragment or a stack, `[]` for a term that is neither."
  @spec free_vars(term()) :: [map()]
  def free_vars(fragment) when is_map(fragment) and not is_struct(fragment),
    do: free_vars([fragment])

  def free_vars(layers) when is_list(layers) do
    if Enum.all?(layers, &layer?/1) do
      layers = Enum.map(layers, &canonical/1)
      stacked = Document.stack(layers)
      declared = declarations(stacked)

      for %{name: name, uses: uses} <- Var.free(Document, Enum.map(layers, &without_vars/1)) do
        %{
          name: name,
          uses: uses,
          parameter: Map.get(declared, name),
          expects: uses |> Enum.map(&type_at(&1.path)) |> Enum.reject(&is_nil/1) |> Enum.uniq()
        }
      end
    else
      []
    end
  end

  def free_vars(_other), do: []

  defp layer?({_name, fragment}), do: is_map(fragment) and not is_struct(fragment)
  defp layer?(fragment), do: is_map(fragment) and not is_struct(fragment)

  defp canonical({name, fragment}), do: {name, Migration.canonical(fragment)}
  defp canonical(fragment), do: Migration.canonical(fragment)

  defp without_vars({name, fragment}), do: {name, Map.delete(fragment, :vars)}
  defp without_vars(fragment), do: Map.delete(fragment, :vars)

  defp declarations(%{vars: %{} = vars}) when not is_struct(vars),
    do: for({name, %{} = decl} <- vars, not is_struct(decl), into: %{}, do: {name, decl})

  defp declarations(_stacked), do: %{}

  @doc """
  The type the schema gives the value at `path` from the design, or `nil` where the path
  leaves the schema (an open node's key, a term's inside).

      iex> Macaw.Frame.Document.FreeVars.type_at([:frames, "main", :margin])
      {:node, :margin}
  """
  @spec type_at(term()) :: Schema.type() | nil
  def type_at(path) when is_list(path), do: Enum.reduce_while(path, {:node, :design}, &step/2)
  def type_at(_path), do: nil

  defp step(key, {:node, kind}) do
    case Schema.key(kind, key) do
      %{type: type} -> {:cont, type}
      nil -> {:halt, nil}
    end
  end

  defp step(_name, {:map, type}), do: {:cont, type}
  defp step(i, {:list, type}) when is_integer(i), do: {:cont, type}

  defp step(key, {:one_of, types}) do
    Enum.find_value(types, {:halt, nil}, fn type ->
      case step(key, type) do
        {:cont, next} -> {:cont, next}
        {:halt, _} -> nil
      end
    end)
  end

  defp step(_key, _type), do: {:halt, nil}
end
