defmodule Macaw.Frame.Document.Schema.Layer do
  @moduledoc """
  The layer's node kinds of the frame document (spec/02 §5): the layer's common keys, its
  data and steps, channels, scale renames, offset, options, inline label and tooltip.

  **Nothing here lists a kind's channels or options** (§5.2, §5.3): a layer kind declares
  its own, and the validator reads them through the registry. The `:channels`, `:options`
  and `:step` nodes are therefore open, keyed by strings: their keys are the kind's and
  the operation's. `Macaw.Frame.Document.Schema` builds the tables once, at compile time.
  """

  import Macaw.Frame.Document.Schema.Spec, only: [spec: 3, spec: 4, style_stack: 0]

  alias Macaw.Frame.Document.Schema.Design

  @layer_kinds [
    :layer,
    :data,
    :channels,
    :layer_scales,
    :layer_offset,
    :options,
    :layer_label,
    :tooltip,
    :step
  ]
  @scale_names ~w(x y angle r color x_offset y_offset)
  @anchors [:top, :bottom, :left, :right, :start, :middle, :end] ++
             [:x0, :x1, :y0, :y1, :outward, :inward]

  @doc "The node kinds this module describes, in spec/02 §1.2's order."
  @spec kinds() :: [atom(), ...]
  def kinds, do: @layer_kinds

  @doc "The node kinds whose keys are their owner's strings, not the schema's (§5.3, §5.4)."
  @spec open() :: [atom(), ...]
  def open, do: [:channels, :options, :step]

  @doc "The model's scale names a layer's `scales` renames (§5.1)."
  @spec scale_names() :: [String.t(), ...]
  def scale_names, do: @scale_names

  @doc """
  The key specs of a layer-level node kind, in the order of its table in spec/02;
  `{:error, [{[], {:enum, kinds}}]}` for a kind this module does not describe. An open
  node answers only the keys every owner shares (a step's `"op"`).

      iex> Macaw.Frame.Document.Schema.Layer.describe(:channels)
      []
  """
  @spec describe(term()) :: [Macaw.Frame.Document.Schema.Spec.t()] | {:error, list()}
  def describe(:layer) do
    [
      spec(:kind, :layer_kind, :channel, required: true),
      spec(:data, {:one_of, [{:ref, :slot}, {:node, :data}]}, :binding),
      spec(:channels, {:node, :channels}, :channel, default: %{}),
      spec(:scales, {:node, :layer_scales}, :channel, default: %{}),
      spec(:offset, {:node, :layer_offset}, :channel, default: %{}),
      spec(:options, {:node, :options}, :geometry, default: %{}),
      spec(:style, style_stack(), :style),
      spec(:label, {:node, :layer_label}, :content),
      spec(:tooltip, {:node, :tooltip}, :content),
      spec(:render, {:enum, [:auto, :svg, :canvas, :binary]}, :geometry, default: :auto),
      spec(:transition, {:node, :transition}, :geometry),
      spec(:id, :name, :content),
      spec(:frame, :name, :binding),
      spec(:defaults, {:node, :defaults}, :style),
      spec(:show, :boolean, :content, default: true)
    ]
  end

  def describe(:data) do
    [
      spec(:slot, {:ref, :slot}, :binding, required: true),
      spec(:steps, {:list, {:node, :step}}, :binding, default: [], merge: :concat)
    ]
  end

  def describe(:step), do: [spec("op", :name, :binding, required: true)]
  def describe(:channels), do: []
  def describe(:options), do: []

  def describe(:layer_scales) do
    for name <- @scale_names, do: spec(name, {:ref, :scale}, :channel)
  end

  def describe(:layer_offset) do
    for key <- [:x, :y], do: spec(key, :field, :channel)
  end

  def describe(:layer_label) do
    [
      spec(:text, :text, :content, required: true),
      spec(:anchor, {:enum, @anchors}, :geometry, default: :top),
      spec(:style, style_stack(), :style, default: "label"),
      spec(:dx, :number, :geometry, default: 0),
      spec(:dy, :number, :geometry, default: 0),
      spec(:dr, :number, :geometry, default: 0),
      spec(:rotate, Design.rotate_type(), :geometry),
      spec(:fit, {:enum, [:none, :truncate, :hide]}, :geometry, default: :none)
    ]
  end

  def describe(:tooltip) do
    [
      spec(:fields, {:list, :field}, :binding, default: []),
      spec(:template, :string, :content),
      spec(:event, :name, :binding),
      spec(:context_event, :name, :binding),
      spec(:show, :boolean, :content, default: true)
    ]
  end

  def describe(_kind), do: {:error, [{[], {:enum, @layer_kinds}}]}
end
