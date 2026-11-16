defmodule Macaw.Frame.Document.Validator.Bindings do
  @moduledoc false
  # A binding is read where a datum is (spec/02 §3.2, §3.6): a frame label's, an axis's
  # and a legend's style site has no datum, so a field entry in its stack, or a field
  # binding in an inline node of it, is `{:invalid_for, kind}` at the path that holds it.

  @datumless [:label, :axis, :legend]

  @doc false
  @spec datumless() :: [atom(), ...]
  def datumless, do: @datumless

  @doc false
  @spec faults(atom(), map(), list(), map()) :: [Macaw.Layers.Fault.t()]
  def faults(kind, %{style: stack}, path, _ctx) when kind in @datumless,
    do: bound(stack, path ++ [:style], kind)

  def faults(_kind, _map, _path, _ctx), do: []

  defp bound({:field, _f}, path, kind), do: [{path, {:invalid_for, kind}}]

  defp bound(list, path, kind) when is_list(list) do
    list
    |> Enum.with_index()
    |> Enum.flat_map(fn {entry, i} -> bound(entry, path ++ [i], kind) end)
  end

  defp bound(%{} = node, path, kind) when not is_struct(node) do
    Enum.flat_map(node, fn
      {key, {:field, _f}} -> [{path ++ [key], {:invalid_for, kind}}]
      {key, %{} = part} when not is_struct(part) -> bound(part, path ++ [key], kind)
      _other -> []
    end)
  end

  defp bound(_value, _path, _kind), do: []
end
