defmodule Macaw.Frame.Document.Schema.Spec do
  @moduledoc """
  The key spec builder the schema's tables are written with (spec/02 §1.2–§1.5).

  `Macaw.Frame.Document.Schema.Design`, `.Frame` and `.Layer` write their tables with
  `spec/4`; `Macaw.Frame.Document.Schema` reads them once, at compile time, so none of
  them may depend on the schema module itself. A key spec is a map: the key, its type
  (§1.4), its facet (§1.3), its default, whether it is required, and its merge rule (§1.5).

      iex> Macaw.Frame.Document.Schema.Spec.spec(:gap, :number, :geometry, default: 0)
      %{key: :gap, type: :number, facet: :geometry, default: 0, required: false, merge: :override, range: nil}
  """

  @typedoc "One key of a node kind."
  @type t :: %{
          key: atom() | String.t(),
          type: atom() | tuple(),
          facet: :binding | :channel | :geometry | :style | :content,
          default: term(),
          required: boolean(),
          merge: :concat | :union | :deep | :override | {:type, :style},
          range: {number(), number(), number()} | nil
        }

  @doc "A key spec; `default:`, `required:` and `merge:` (`:override` when not given)."
  @spec spec(atom() | String.t(), atom() | tuple(), atom(), keyword()) :: t()
  def spec(key, type, facet, opts \\ []) do
    %{
      key: key,
      type: type,
      facet: facet,
      default: Keyword.get(opts, :default),
      required: Keyword.get(opts, :required, false),
      merge: Keyword.get(opts, :merge, :override),
      range: Keyword.get(opts, :range)
    }
  end

  @doc """
  The type a style site takes (§3.6): a reference, an inline node, a field binding whose
  value per datum names a style, a generator call whose result is a style, or a list of
  those, laid left to right.

      iex> {:one_of, alternatives} = Macaw.Frame.Document.Schema.Spec.style_stack()
      iex> {:ref, :style} in alternatives
      true
  """
  @spec style_stack() :: tuple()
  def style_stack do
    entry = [{:ref, :style}, {:node, :style}, :generator, :field_ref]
    {:one_of, entry ++ [{:list, {:one_of, entry}}]}
  end

  @doc """
  The type a `styles` entry takes (§2.6): a style node, a reference to another style, or a
  list of references and nodes stacked left to right. A field or generator entry is a
  site's alone.
  """
  @spec style_entry() :: tuple()
  def style_entry do
    entry = [{:node, :style}, {:ref, :style}]
    {:one_of, entry ++ [{:list, {:one_of, entry}}]}
  end

  @doc "Every member of every enumeration inside a type, nested types included."
  @spec enum_members(atom() | tuple()) :: [atom()]
  def enum_members({:enum, members}), do: members
  def enum_members({:list, type}), do: enum_members(type)
  def enum_members({:map, type}), do: enum_members(type)
  def enum_members({:one_of, types}), do: Enum.flat_map(types, &enum_members/1)
  def enum_members(_type), do: []
end
