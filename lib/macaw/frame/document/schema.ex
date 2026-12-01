defmodule Macaw.Frame.Document.Schema do
  @moduledoc """
  The frame document's schema as data (spec/02 §1.2–§1.5, §13.2).

  Every node kind of the design map (§1.2) is a list of key specs, each with a type
  (§1.4), a facet (§1.3), a default, whether it is required and a merge rule (§1.5). The
  validator, the forms, the merge rules of composition and any tool that groups keys read
  them here, so a key added to a table reaches every consumer at once. The tables are
  written in `Schema.Design`, `Schema.Frame` and `Schema.Layer` and built once, when the
  library compiles.

  Names in a design are strings; the keys of these tables and the members of their
  enumerations are the library's own vocabulary, atoms, read from a document only by
  lookup (spec/02 §9.3). Three node kinds are **open** (`open?/1`): a layer's `channels`
  and `options` and a data step, whose string keys are their layer kind's and their
  operation's to declare.

      iex> Macaw.Frame.Document.Schema.key(:layer, :style).facet
      :style
      iex> Macaw.Frame.Document.Schema.default(:frame, :margin)
      %{top: 20, right: 20, bottom: 30, left: 40}
      iex> hd(Macaw.Frame.Document.Schema.kinds())
      :design
  """

  alias Macaw.Frame.Document.Schema.{Design, Frame, Layer, Spec}

  @typedoc "What a key is about (§1.3)."
  @type facet :: :binding | :channel | :geometry | :style | :content

  @typedoc "A node kind of the design map (§1.2)."
  @type kind :: atom()

  @typedoc "A type term of §1.4."
  @type type :: atom() | tuple()

  @typedoc "One key of a node kind."
  @type key_spec :: Spec.t()

  @facets [:binding, :channel, :geometry, :style, :content]

  # The node kinds of §1.2's table, level by level.
  @kinds [:design] ++
           [:meta, :slot, :var, :theme, :style, :paint, :defaults, :grid, :interaction] ++
           [:frame, :layer, :label] ++
           [:margin, :scale, :axis, :legend, :projection, :fit, :facet, :layout, :viewport] ++
           [:data, :channels, :layer_scales, :layer_offset, :options, :layer_label, :tooltip] ++
           [:stroke, :font, :text_layout, :effect, :marker, :curve, :stop] ++
           [:style_transition, :part_transition, :style_animation, :style_enter, :style_exit] ++
           [:kind_defaults, :transition] ++
           [:ticks, :measure, :step]

  @owners Map.new(Design.kinds(), &{&1, Design})
          |> Map.merge(Map.new(Frame.kinds(), &{&1, Frame}))
          |> Map.merge(Map.new(Layer.kinds(), &{&1, Layer}))

  if Enum.sort(Map.keys(@owners)) != Enum.sort(@kinds) do
    raise CompileError,
      description:
        "the schema's kinds and its tables disagree: #{inspect(Map.keys(@owners) -- @kinds)}, " <>
          "#{inspect(@kinds -- Map.keys(@owners))}"
  end

  @tables Map.new(@kinds, &{&1, Map.fetch!(@owners, &1).describe(&1)})
  @by_key Map.new(@tables, fn {kind, specs} -> {kind, Map.new(specs, &{&1.key, &1})} end)

  for {kind, specs} <- @tables, spec <- specs, spec.facet not in @facets do
    raise CompileError, description: "#{kind}.#{spec.key} carries no facet of #{inspect(@facets)}"
  end

  @key_names @tables
             |> Map.values()
             |> List.flatten()
             |> Enum.map(& &1.key)
             |> Enum.filter(&is_atom/1)
             |> Enum.uniq()
  @enum_members @tables
                |> Map.values()
                |> List.flatten()
                |> Enum.flat_map(&Spec.enum_members(&1.type))
                |> Enum.uniq()
  @style_stack Spec.style_stack()
  @style_sites for kind <- @kinds,
                   spec <- Map.fetch!(@tables, kind),
                   spec.type == @style_stack,
                   do: {kind, spec.key}

  @doc "Every node kind of §1.2, `:design` first, level by level."
  @spec kinds() :: [kind(), ...]
  def kinds, do: @kinds

  @doc """
  The key specs of a node kind, in the order of its table in spec/02;
  `{:error, [{[], {:enum, kinds}}]}` for a term that is no kind.
  """
  @spec describe(term()) :: [key_spec()] | {:error, [Macaw.Base.Fault.t(), ...]}
  def describe(kind) do
    case @tables do
      %{^kind => specs} -> specs
      %{} -> {:error, [{[], {:enum, @kinds}}]}
    end
  end

  @doc "The spec of one key of a node kind, or `nil` when the kind has no such key."
  @spec key(term(), term()) :: key_spec() | nil
  def key(kind, key) do
    case @by_key do
      %{^kind => %{^key => spec}} -> spec
      %{} -> nil
    end
  end

  @doc """
  The default of a key: `nil` when it has none, is required, or is no key of the kind.
  """
  @spec default(term(), term()) :: term()
  def default(kind, key) do
    case key(kind, key) do
      nil -> nil
      spec -> spec.default
    end
  end

  @doc """
  The default of a key in a given node, where the node decides it: a label's `style` is
  `"title"` at the `:title` anchor and `"label"` elsewhere (§6.1), a frame's `span` is
  `[1, 1]` with a `cell` (§4.1); every other key's is `default/2`'s.

      iex> Macaw.Frame.Document.Schema.default(:label, :style, %{anchor: :title})
      "title"
      iex> Macaw.Frame.Document.Schema.default(:label, :style, %{anchor: :caption})
      "label"
  """
  @spec default(term(), term(), term()) :: term()
  def default(:label, :style, %{anchor: :title}), do: "title"
  def default(:frame, :span, %{cell: cell}) when is_list(cell), do: [1, 1]
  def default(kind, key, _node), do: default(kind, key)

  @doc """
  Every `{kind, key}` pair carrying the facet, over every node kind in `kinds/0` order;
  `[]` for a term that is no facet.
  """
  @spec keys(term()) :: [{kind(), atom() | String.t()}]
  def keys(facet) do
    for kind <- @kinds,
        spec <- Map.fetch!(@tables, kind),
        spec.facet == facet,
        do: {kind, spec.key}
  end

  @doc """
  The keys of one node kind carrying the facet, in table order (§1.3); `[]` for a kind or
  facet the schema does not have.

      iex> Macaw.Frame.Document.Schema.keys(:grid, :geometry)
      [:columns, :rows, :gap]
  """
  @spec keys(term(), term()) :: [atom() | String.t()]
  def keys(kind, facet) do
    for spec <- Map.get(@tables, kind, []), spec.facet == facet, do: spec.key
  end

  @doc "The five facets of §1.3."
  @spec facets() :: [facet(), ...]
  def facets, do: @facets

  @doc """
  Whether a node kind's keys are their owner's (§5.3, §5.4): a layer's `channels` and
  `options` are its kind's, a step's keys its operation's.
  """
  @spec open?(term()) :: boolean()
  def open?(kind), do: kind in Layer.open()

  @doc """
  The type a style site takes (§3.6): a reference, an inline node, a field binding, a
  generator call, or a list of them.
  """
  @spec style_stack() :: type()
  def style_stack, do: @style_stack

  @doc "The type a `styles` entry takes (§2.6)."
  @spec style_entry() :: type()
  defdelegate style_entry(), to: Spec

  @doc """
  Every style site of the schema (§3.6): each `{kind, key}` whose type is the style stack,
  in `kinds/0` order, derived from the tables. A layer kind's own site (a choice's
  `style`) is the kind's to declare.

      iex> Macaw.Frame.Document.Schema.style_sites()
      [layer: :style, label: :style, axis: :style, legend: :style, layer_label: :style]
  """
  @spec style_sites() :: [{kind(), atom()}, ...]
  def style_sites, do: @style_sites

  @doc "The style names every design can name without declaring them (§3.3)."
  @spec furniture() :: [String.t(), ...]
  def furniture, do: ~w(axis grid label title)

  @doc "The scale kinds of macaw_draw spec/06 a `:scale` node names (§4.3)."
  @spec scale_kinds() :: [atom(), ...]
  defdelegate scale_kinds(), to: Frame

  @doc "The six data-model types a slot's `types` may name (§2.3)."
  @spec field_types() :: [atom(), ...]
  defdelegate field_types(), to: Design

  @doc "The six data-model types a slot's `types` may name, `field_types/0` (§13.2)."
  @spec column_types() :: [atom(), ...]
  defdelegate column_types(), to: Design, as: :field_types

  @doc "A style's parts, the keys merged by §3.5's rule (§1.5)."
  @spec parts() :: [atom(), ...]
  defdelegate parts(), to: Design

  @doc "Every atom key of every node kind, once each: the words a document's keys are read in (§9.3)."
  @spec key_names() :: [atom(), ...]
  def key_names, do: @key_names

  @doc """
  The alternative of a `{:one_of, types}` whose shape a value has, or `nil` (§1.4): what
  the validator judges the value as, and what canonicalization reads it by. A map is the
  first node or name map admitted, a list the first list, a tagged tuple the type that
  tags it.

      iex> Macaw.Frame.Document.Schema.select([:name, {:node, :theme}], %{name: "x"})
      {:node, :theme}
      iex> Macaw.Frame.Document.Schema.select([{:ref, :style}, :field_ref], {:field, "f"})
      :field_ref
  """
  @spec select(term(), term()) :: type() | nil
  def select(types, value) when is_list(types), do: Enum.find(types, &shape?(&1, value))
  def select(_types, _value), do: nil

  defp shape?({:node, _}, v), do: is_map(v) and not is_struct(v)
  defp shape?({:map, _}, v), do: is_map(v) and not is_struct(v)
  defp shape?(:color_map, v), do: is_map(v) and not is_struct(v)
  defp shape?({:list, _}, v), do: is_list(v)
  defp shape?(:range, v), do: is_list(v)
  defp shape?(:extent, v), do: v in [:auto, :window] or is_list(v)
  defp shape?(:integer, v), do: is_integer(v)
  defp shape?(:number, v), do: is_number(v)
  defp shape?(:boolean, v), do: is_boolean(v)
  defp shape?(:string, v), do: is_binary(v)
  defp shape?(:text, v), do: is_binary(v) or is_list(v)
  defp shape?({:enum, _}, v), do: is_atom(v) and v not in [nil, true, false]
  defp shape?(:name, v), do: is_binary(v) or (is_atom(v) and v not in [nil, true, false])
  defp shape?({:ref, _}, {kind, n}) when is_atom(kind) and is_integer(n), do: true
  defp shape?({:ref, _}, v), do: shape?(:name, v)
  defp shape?(:field_ref, v), do: match?({:field, _}, v)
  defp shape?(:generator, v), do: match?({:generate, _, _}, v)
  defp shape?(:adopted, v), do: match?({:frame, _, _}, v)
  defp shape?(:ramp, v), do: match?({:ramp, _}, v)
  defp shape?(:color, {:generate, _, _}), do: false
  defp shape?(:color, v), do: not is_map(v) or is_struct(v)
  defp shape?(:term, _v), do: true
  defp shape?(_other, v), do: not is_map(v) or is_struct(v)

  @doc "Every member of every enumeration of the schema (§9.3)."
  @spec enum_members() :: [atom(), ...]
  def enum_members, do: @enum_members
end
