defmodule Macaw.Frame.Document.Validator.Cycles do
  @moduledoc false
  # A style that reaches itself (spec/02 §2.6, §3.5): through `extends`, a reference or a
  # list entry, a `styles` entry that leads back to its own name is `:cycle` at
  # `[:styles, name]`, every entry on the loop reported. A palette name the design does
  # not declare ends a chain, since a palette entry is flat.

  alias Macaw.Layers.Var

  @doc false
  @spec faults(map()) :: [Macaw.Layers.Fault.t()]
  def faults(%{styles: %{} = styles}) when not is_struct(styles) do
    for {name, _entry} <- styles, reaches?(styles, name), do: {[:styles, name], :cycle}
  end

  def faults(_design), do: []

  defp reaches?(styles, name), do: walk(styles, refs(Map.get(styles, name)), name, MapSet.new())

  defp walk(_styles, [], _target, _seen), do: false

  defp walk(styles, [ref | rest], target, seen) do
    cond do
      ref == target -> true
      MapSet.member?(seen, ref) -> walk(styles, rest, target, seen)
      true -> walk(styles, refs(Map.get(styles, ref)) ++ rest, target, MapSet.put(seen, ref))
    end
  end

  # The names an entry leads to: a reference, each name of a list, an `extends`.
  defp refs(name) when is_binary(name), do: [name]
  defp refs(list) when is_list(list), do: Enum.flat_map(list, &refs/1)
  defp refs(%Var{}), do: []
  defp refs(%{extends: extends}), do: refs(extends)
  defp refs(_other), do: []
end
