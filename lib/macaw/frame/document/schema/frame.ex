defmodule Macaw.Frame.Document.Schema.Frame do
  @moduledoc """
  The frame's node kinds of the frame document (spec/02 §4): the frame, its margin,
  scales, axes and their ticks and measures, legend, the model-specific nodes and the
  transition node.

  `Macaw.Frame.Document.Schema` builds the tables once, at compile time; read them
  through it. A model-specific node (`:projection`, `:fit`, `:layout`, `:facet`,
  `:viewport`) is its model's, validated by the model ([03-coordinates]); the table here
  is what spec/02 §4.6 gives of it.
  """

  import Macaw.Frame.Document.Schema.Spec, only: [spec: 3, spec: 4, style_stack: 0]

  alias Macaw.Frame.Document.Schema.Design

  @frame_kinds [
    :frame,
    :margin,
    :scale,
    :axis,
    :legend,
    :projection,
    :fit,
    :layout,
    :facet,
    :viewport,
    :transition,
    :ticks,
    :measure
  ]
  @scale_kinds [
    :linear,
    :log,
    :power,
    :sqrt,
    :symlog,
    :time,
    :ordinal,
    :band,
    :quantize,
    :quantile,
    :threshold,
    :sequential,
    :diverging,
    :radial
  ]
  @sides [:top, :right, :bottom, :left]
  @positions [:top_left, :top_right, :bottom_left, :bottom_right, :top, :bottom, :left, :right]

  @doc "The node kinds this module describes, in spec/02 §1.2's order."
  @spec kinds() :: [atom(), ...]
  def kinds, do: @frame_kinds

  @doc "The scale kinds of macaw_draw spec/06 a `:scale` node names (§4.3)."
  @spec scale_kinds() :: [atom(), ...]
  def scale_kinds, do: @scale_kinds

  @doc "The margin a frame draws with when it gives none (§4.1)."
  @spec margin() :: %{top: 20, right: 20, bottom: 30, left: 40}
  def margin, do: %{top: 20, right: 20, bottom: 30, left: 40}

  @doc """
  The key specs of a frame-level node kind, in the order of its table in spec/02;
  `{:error, [{[], {:enum, kinds}}]}` for a kind this module does not describe.

      iex> Enum.map(Macaw.Frame.Document.Schema.Frame.describe(:margin), & &1.key)
      [:top, :right, :bottom, :left]
  """
  @spec describe(term()) :: [Macaw.Frame.Document.Schema.Spec.t()] | {:error, list()}
  def describe(:frame) do
    [
      spec(:kind, :model, :geometry, required: true),
      spec(:box, {:list, :number}, :geometry, default: [0, 0, 1, 1]),
      spec(:cell, {:list, :integer}, :geometry),
      spec(:span, {:list, :integer}, :geometry),
      spec(:z, :integer, :geometry, default: 0),
      spec(:margin, {:node, :margin}, :geometry, default: margin()),
      spec(:scales, {:map, {:one_of, [{:node, :scale}, :adopted]}}, :geometry,
        default: %{},
        merge: :union
      ),
      spec(:axes, {:list, {:node, :axis}}, :geometry, default: [], merge: :concat),
      spec(:legend, {:node, :legend}, :geometry),
      spec(:projection, {:node, :projection}, :geometry),
      spec(:fit, {:node, :fit}, :binding),
      spec(:layout, {:node, :layout}, :geometry),
      spec(:facet, {:node, :facet}, :binding),
      spec(:viewport, {:node, :viewport}, :geometry),
      spec(:background, :color, :style),
      spec(:clip, :boolean, :geometry, default: false),
      spec(:defaults, {:node, :defaults}, :style)
    ]
  end

  def describe(:margin) do
    for side <- @sides, do: spec(side, :number, :geometry, default: 0)
  end

  def describe(:scale) do
    [
      spec(:kind, {:enum, @scale_kinds}, :geometry, required: true),
      spec(:domain, :extent, :geometry, default: :auto),
      spec(:range, {:one_of, [:range, :ramp, :color_map, :name]}, :geometry, default: :auto),
      spec(:nice, :boolean, :geometry, default: false),
      spec(:clamp, :boolean, :geometry, default: false),
      spec(:base, :number, :geometry, default: 10),
      spec(:exponent, :number, :geometry, default: 1),
      spec(:constant, :number, :geometry, default: 1),
      spec(:padding, :number, :geometry, default: 0),
      spec(:padding_inner, :number, :geometry),
      spec(:padding_outer, :number, :geometry),
      spec(:align, :number, :geometry, default: 0.5),
      spec(:round, :boolean, :geometry, default: false),
      spec(:unknown, :term, :geometry),
      spec(:polarity, {:enum, Macaw.Data.Schema.polarities()}, :geometry),
      spec(:transition, {:node, :transition}, :geometry),
      spec(:start, :number, :geometry, default: 0),
      spec(:sweep, :number, :geometry, default: 360),
      spec(:zone, :string, :geometry)
    ]
  end

  def describe(:axis) do
    [
      spec(:scale, {:ref, :scale}, :geometry, required: true),
      spec(:side, {:enum, @sides}, :geometry, required: true),
      spec(:ticks, {:one_of, [:integer, {:list, :term}, {:node, :ticks}]}, :geometry),
      spec(:format, {:one_of, [:string, {:enum, [:duration]}]}, :content),
      spec(:prefix, :string, :content),
      spec(:unit, :string, :content),
      spec(:measure, {:node, :measure}, :content),
      spec(:grid, :boolean, :geometry, default: false),
      spec(:offset, :number, :geometry, default: 0),
      spec(:radius, :number, :geometry),
      spec(:at, :number, :geometry),
      spec(:style, style_stack(), :style, default: "axis"),
      spec(:defaults, {:node, :defaults}, :style)
    ]
  end

  def describe(:ticks) do
    [
      spec(:count, :integer, :geometry),
      spec(:values, {:list, :term}, :geometry),
      spec(:size_inner, :number, :geometry, default: 6),
      spec(:size_outer, :number, :geometry, default: 6),
      spec(:padding, :number, :geometry, default: 3)
    ]
  end

  def describe(:measure) do
    [
      spec(:unit, :string, :content),
      spec(:quantity, {:enum, Macaw.Units.Quantity.all()}, :content)
    ]
  end

  def describe(:legend) do
    [
      spec(:scale, {:ref, :scale}, :geometry, required: true),
      spec(:values, {:list, :term}, :content),
      spec(:position, {:enum, @positions}, :geometry, default: :top_right),
      spec(:inside, :boolean, :geometry, default: true),
      spec(:title, :text, :content, default: ""),
      spec(:prefix, :string, :content),
      spec(:unit, :string, :content),
      spec(:style, style_stack(), :style, default: "label"),
      spec(:wrap, :boolean, :geometry, default: true),
      spec(:max_label, :integer, :geometry),
      spec(:min_entries, :integer, :geometry, default: 1),
      spec(:show, :boolean, :content, default: true)
    ]
  end

  def describe(:projection) do
    [
      spec(:type, :name, :geometry, required: true),
      spec(:scale, :number, :geometry),
      spec(:translate, {:list, :number}, :geometry),
      spec(:center, {:list, :number}, :geometry),
      spec(:rotate, {:list, :number}, :geometry),
      spec(:parallels, {:list, :number}, :geometry),
      spec(:clip_angle, :number, :geometry)
    ]
  end

  def describe(:fit) do
    [
      spec(:slot, {:ref, :slot}, :binding, required: true),
      spec(:fields, {:list, :field}, :binding),
      spec(:field, :field, :binding),
      spec(:padding, :number, :geometry, default: 0),
      spec(:min_span, :number, :geometry, default: 0)
    ]
  end

  # A layout names a registered layout; its own options are the layout's (§4.6).
  def describe(:layout), do: [spec(:kind, :name, :geometry, required: true)]

  def describe(:facet) do
    [
      spec(:by, :field, :binding, required: true),
      spec(:columns, :integer, :geometry),
      spec(:model, :model, :binding, default: "cartesian")
    ]
  end

  def describe(:viewport) do
    [
      spec(:scale, {:ref, :scale}, :geometry, required: true),
      spec(:span, :number, :geometry, required: true)
    ]
  end

  def describe(:transition) do
    [
      spec(:duration, :number, :geometry, default: 300),
      spec(:easing, {:enum, Design.eases()}, :geometry, default: :cubic_in_out),
      spec(:shrink_after, :number, :geometry, default: 0)
    ]
  end

  def describe(_kind), do: {:error, [{[], {:enum, @frame_kinds}}]}
end
