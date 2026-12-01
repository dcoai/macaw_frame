defmodule Macaw.Frame.Style.Generated do
  @moduledoc """
  Generator results at a style site (spec/02 §3.13): what a host's generator returned,
  held to the type its position needs. A generator in a stack returns a style (a name, a
  node or a list of them, with no generator and no gradient written in place); one at a
  `:color` position returns a typed color or `:none`. A result of another type is a
  **fault at that site that applies nothing**, the layers under it showing through; it
  never fails the render. A generator that raises is a host bug and surfaces as one:
  nothing here rescues it (visualize's three `rescue` sites are not carried over).

  Calling a generator is `Macaw.Draw.Generators.call/4`'s, its registry
  `Macaw.Draw.Generators.registry/1` (macaw_draw spec/07 §25); `Macaw.Frame.Style.stack/4` calls it and
  hands the result here.

      iex> Macaw.Frame.Style.Generated.style(["warning", %{opacity: 0.5}])
      {:ok, ["warning", %{opacity: 0.5}]}
      iex> Macaw.Frame.Style.Generated.style(42)
      {:error, {:generated, :style, 42}}
      iex> Macaw.Frame.Style.Generated.color({:color, "bad"})
      {:ok, {:color, "bad"}}
  """

  alias Macaw.Layers.Color.Typed

  @doc """
  A generator's result at a style stack: `{:ok, stack}` for a style name, a style node or
  a list of them holding no generator and no gradient in place; `{:error, {:generated,
  :style, result}}` for anything else.
  """
  @spec style(term()) :: {:ok, term()} | {:error, {:generated, :style, term()}}
  def style(result) do
    if style?(result), do: {:ok, result}, else: {:error, {:generated, :style, result}}
  end

  defp style?(name) when is_binary(name), do: name != ""
  defp style?(list) when is_list(list), do: list != [] and Enum.all?(list, &entry?/1)
  defp style?(node), do: entry?(node)

  defp entry?(name) when is_binary(name), do: name != ""

  defp entry?(%{} = node) when not is_struct(node) do
    not Enum.any?(node, fn {_key, value} -> generated?(value) or in_place?(value) end)
  end

  defp entry?(_other), do: false

  defp generated?({:generate, _name, _args}), do: true

  defp generated?(%{} = map) when not is_struct(map),
    do: Enum.any?(Map.values(map), &generated?/1)

  defp generated?(_value), do: false

  defp in_place?(%{type: type}) when type in [:linear, :radial, :hatch], do: true
  defp in_place?(_value), do: false

  @doc """
  A generator's result at a `:color` position: `{:ok, color}` for a typed color, a literal
  `%Macaw.Layers.Color{}` or `:none`; `{:error, {:generated, :color, result}}` otherwise.
  """
  @spec color(term()) :: {:ok, term()} | {:error, {:generated, :color, term()}}
  def color(:none), do: {:ok, :none}
  def color(%Macaw.Layers.Color{} = color), do: {:ok, color}

  def color(result) do
    if Typed.value?(result), do: {:ok, result}, else: {:error, {:generated, :color, result}}
  end
end
