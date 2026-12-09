defmodule Macaw.Frame.Document.Schema.Design do
  @moduledoc """
  The design-level node kinds of the frame document (spec/02 §2, §3, §6): the design, its
  meta, slots, variables, theme, styles and their parts, paints, defaults, layout grid,
  interaction and labels.

  `Macaw.Frame.Document.Schema` builds every kind's table from this module,
  `Schema.Frame` and `Schema.Layer` once, at compile time; read the tables through it.
  """

  import Macaw.Frame.Document.Schema.Spec,
    only: [spec: 3, spec: 4, style_stack: 0, style_entry: 0]

  @curve_types [
    :linear,
    :step,
    :step_before,
    :step_after,
    :basis,
    :cardinal,
    :catmull_rom,
    :monotone_x,
    :monotone_y,
    :natural,
    :cardinal_closed,
    :basis_closed
  ]
  @symbol_types [:arrow, :circle, :cross, :diamond, :square, :star, :triangle, :wye]
  @weights [:light, :normal, :medium, :bold]
  @blends [:normal, :multiply, :screen, :overlay, :darken, :lighten]
  # macaw_data's types: it holds no color, so a column of colors is `:term` (#127).
  @field_types [:time, :number, :category, :text, :point, :term]
  @eases [:linear, :quad_in, :quad_out, :quad_in_out, :cubic_in, :cubic_out, :cubic_in_out] ++
           [:sin_in, :sin_out, :sin_in_out, :exp_in, :exp_out, :exp_in_out, :circle_in] ++
           [:circle_out, :circle_in_out, :elastic_in, :elastic_out, :elastic_in_out, :back_in] ++
           [:back_out, :back_in_out, :bounce_in, :bounce_out, :bounce_in_out]
  @rotate {:one_of, [:number, {:enum, [:tangent, :radial]}]}

  @design_kinds [
    :design,
    :meta,
    :slot,
    :var,
    :theme,
    :style,
    :paint,
    :defaults,
    :grid,
    :interaction,
    :label,
    :stroke,
    :font,
    :text_layout,
    :effect,
    :marker,
    :curve,
    :stop,
    :style_transition,
    :part_transition,
    :style_animation,
    :style_enter,
    :style_exit,
    :kind_defaults
  ]

  @parts [:fill, :stroke, :font, :text, :effect, :marker, :curve] ++
           [:transition, :animation, :enter, :exit]

  @doc "The node kinds this module describes, in spec/02 §1.2's order."
  @spec kinds() :: [atom(), ...]
  def kinds, do: @design_kinds

  @doc "The curve types of macaw_draw spec/07 a `curve` part names."
  @spec curve_types() :: [atom(), ...]
  def curve_types, do: @curve_types

  @doc "The symbol types of macaw_draw spec/07 a `marker` part names."
  @spec symbol_types() :: [atom(), ...]
  def symbol_types, do: @symbol_types

  @doc "The six data-model types a slot's `types` may name (§2.3)."
  @spec field_types() :: [atom(), ...]
  def field_types, do: @field_types

  @doc "The easing curves of macaw_draw spec/07's ease a motion part names (§3.10)."
  @spec eases() :: [atom(), ...]
  def eases, do: @eases

  @doc "A style's parts: the keys merged by §3.5's rule rather than replaced (§1.5)."
  @spec parts() :: [atom(), ...]
  def parts, do: @parts

  @doc "The type of a label's and a layer label's `rotate` (§5.5, §6.1)."
  @spec rotate_type() :: tuple()
  def rotate_type, do: @rotate

  @doc """
  The key specs of a design-level node kind, in the order of its table in spec/02;
  `{:error, [{[], {:enum, kinds}}]}` for a kind this module does not describe.

      iex> [first | _] = Macaw.Frame.Document.Schema.Design.describe(:design)
      iex> first.key
      :meta
  """
  @spec describe(term()) :: [Macaw.Frame.Document.Schema.Spec.t()] | {:error, list()}
  def describe(:design) do
    [
      spec(:meta, {:node, :meta}, :content, default: %{}),
      spec(:slots, {:map, {:node, :slot}}, :binding, default: %{}, merge: :union),
      spec(:vars, {:map, {:node, :var}}, :binding, default: %{}, merge: :union),
      spec(:theme, {:one_of, [:name, {:node, :theme}]}, :style),
      spec(:styles, {:map, style_entry()}, :style, default: %{}, merge: :union),
      spec(:defs, {:map, {:node, :paint}}, :style, default: %{}, merge: :union),
      spec(:defaults, {:node, :defaults}, :style),
      spec(:interaction, {:node, :interaction}, :binding, default: %{}),
      spec(:budget, :budget, :binding),
      spec(:layout, {:node, :grid}, :geometry, default: %{}),
      spec(:frames, {:map, {:node, :frame}}, :geometry, required: true, merge: :deep),
      spec(:layers, {:list, {:node, :layer}}, :channel, default: [], merge: :concat),
      spec(:labels, {:list, {:node, :label}}, :content, default: [], merge: :concat)
    ]
  end

  def describe(:meta) do
    [
      spec(:name, :text, :content),
      spec(:description, :text, :content, default: "")
    ]
  end

  def describe(:slot) do
    [
      spec(:fields, {:list, :name}, :binding, required: true),
      spec(:types, {:map, {:enum, @field_types}}, :binding, default: %{}),
      spec(:requires, {:map, {:list, {:enum, Macaw.Frame.Fact.keys()}}}, :binding, default: %{}),
      spec(:optional, {:list, :name}, :binding, default: []),
      spec(:many, {:list, :name}, :binding, default: []),
      spec(:rows, {:list, :term}, :content),
      spec(:doc, :string, :content)
    ]
  end

  # A parameter declaration without `bindable` (§2.4): its type and default are checked by
  # `Macaw.Data.Parameter.check/1`, so they are terms here.
  def describe(:var) do
    [
      spec(:type, :term, :binding, default: :term),
      spec(:default, :term, :binding),
      spec(:values, {:list, :term}, :binding),
      spec(:legal_for, :term, :binding),
      spec(:doc, :string, :content)
    ]
  end

  # An inline theme is macaw_layers 04 §2's node, checked by its own rules (§2.5).
  def describe(:theme) do
    for field <- Macaw.Layers.Theme.Words.fields(), do: spec(field, :term, :style)
  end

  def describe(:style) do
    [spec(:extends, {:one_of, [{:ref, :style}, {:list, {:ref, :style}}]}, :style)] ++
      part_keys() ++ [spec(:class, :string, :style)]
  end

  # A paint: a `fill`, a `stroke`'s paint and a `defs` entry (§2.7, §3.1).
  def describe(:paint), do: paint_keys(true)

  def describe(:stroke) do
    paint_keys(false) ++
      [
        spec(:width, :size, :style),
        spec(:dash, {:one_of, [:string, {:list, :length}, :field_ref]}, :style),
        spec(:join, {:enum, [:miter, :round, :bevel]}, :style),
        spec(:cap, {:enum, [:butt, :round, :square]}, :style),
        spec(:placement, {:enum, [:center, :inside, :outside, :double]}, :style),
        spec(:non_scaling, :boolean, :style)
      ]
  end

  def describe(:stop) do
    [
      spec(:at, :number, :style, required: true),
      spec(:color, :color, :style, required: true),
      spec(:opacity, :size, :style, default: 1)
    ]
  end

  def describe(:font) do
    [
      spec(:family, :font, :style),
      spec(:size, :size, :style),
      spec(:weight, {:one_of, [:integer, {:enum, @weights}]}, :style),
      spec(:style, {:enum, [:normal, :italic]}, :style),
      spec(:line_height, :number, :style)
    ]
  end

  def describe(:text_layout) do
    [
      spec(:anchor, {:enum, [:start, :middle, :end]}, :style),
      spec(:baseline, {:enum, [:top, :middle, :baseline, :bottom]}, :style),
      spec(:offset, {:list, :length}, :style),
      spec(:angle, :number, :style)
    ]
  end

  def describe(:effect) do
    [
      spec(:type, {:enum, [:none, :shadow, :blur]}, :style),
      spec(:radius, :size, :style),
      spec(:offset, {:list, :length}, :style),
      spec(:color, {:one_of, [:color, :generator]}, :style)
    ]
  end

  def describe(:marker) do
    [
      spec(:shape, {:one_of, [{:enum, @symbol_types}, :field_ref]}, :style),
      spec(:size, :size, :style)
    ]
  end

  def describe(:curve) do
    [
      spec(:type, {:enum, @curve_types}, :style),
      spec(:tension, :number, :style),
      spec(:alpha, :number, :style)
    ]
  end

  def describe(:style_transition) do
    part_transition_keys() ++
      for property <- [:fill, :stroke, :opacity],
          do: spec(property, {:node, :part_transition}, :style)
  end

  def describe(:part_transition), do: part_transition_keys()

  def describe(:style_animation) do
    [
      spec(:name, {:one_of, [{:enum, [:pulse, :blink, :shake, :spin]}, :string]}, :style),
      spec(:duration, :number, :style),
      spec(:easing, {:enum, @eases}, :style),
      spec(:iterations, {:one_of, [:number, {:enum, [:infinite]}]}, :style),
      spec(:delay, :number, :style)
    ]
  end

  def describe(:style_enter), do: presence_keys([:fade, :grow])
  def describe(:style_exit), do: presence_keys([:fade, :shrink, :explode])

  # A style's parts and, under a string key, a registered layer kind's entry (§3.8): the
  # kind entries are not in the table, since the registry, not the schema, lists kinds.
  def describe(:defaults), do: part_keys()
  def describe(:kind_defaults), do: describe(:defaults)

  def describe(:grid) do
    [
      spec(:columns, {:list, :number}, :geometry, default: [1]),
      spec(:rows, {:list, :number}, :geometry, default: [1]),
      spec(:gap, :number, :geometry, default: 0)
    ]
  end

  def describe(:interaction) do
    [
      spec(:frame, :name, :binding),
      spec(:brush, {:enum, [:x]}, :binding),
      spec(:zoom, {:enum, [:x]}, :binding),
      spec(:pan, :boolean, :binding, default: false),
      spec(:pick, :boolean, :binding, default: false),
      spec(:locate, :boolean, :binding, default: false),
      spec(:hover, :boolean, :binding, default: true)
    ]
  end

  def describe(:label) do
    [
      spec(:anchor, :anchor, :content, required: true),
      spec(:text, :text, :content, required: true),
      spec(:style, style_stack(), :style, default: "label"),
      spec(:dx, :number, :geometry, default: 0),
      spec(:dy, :number, :geometry, default: 0),
      spec(:rotate, @rotate, :geometry),
      spec(:id, :name, :content),
      spec(:frame, :name, :binding),
      spec(:defaults, {:node, :defaults}, :style),
      spec(:show, :boolean, :content, default: true)
    ]
  end

  def describe(_kind), do: {:error, [{[], {:enum, @design_kinds}}]}

  # The parts of a style, a style's and a defaults node's alike (§3.1, §3.8): every part
  # merges by the style rule (§1.5), every other key is overridden.
  defp part_keys do
    part = [merge: {:type, :style}]

    [
      spec(:fill, {:node, :paint}, :style, part),
      spec(:stroke, {:node, :stroke}, :style, part),
      spec(:font, {:node, :font}, :style, part),
      spec(:text, {:node, :text_layout}, :style, part),
      spec(:effect, {:node, :effect}, :style, part),
      spec(:opacity, :size, :style),
      spec(:blend, {:enum, @blends}, :style),
      spec(:marker, {:node, :marker}, :style, part),
      spec(:curve, {:node, :curve}, :style, part),
      spec(:transition, {:node, :style_transition}, :style, part),
      spec(:animation, {:node, :style_animation}, :style, part),
      spec(:enter, {:node, :style_enter}, :style, part),
      spec(:exit, {:node, :style_exit}, :style, part)
    ]
  end

  defp presence_keys(names) do
    [
      spec(:name, {:one_of, [{:enum, names}, :string]}, :style),
      spec(:duration, :number, :style),
      spec(:easing, {:enum, @eases}, :style)
    ]
  end

  defp part_transition_keys do
    [
      spec(:duration, :number, :style),
      spec(:easing, {:enum, @eases}, :style)
    ]
  end

  # A paint's keys (§2.7, §3.1): `type` decides which of the others it reads. A stroke's
  # paint has no hatch. A `defs` entry is a paint whose type is a gradient or a hatch.
  defp paint_keys(hatch?) do
    types = [:none, :solid, :linear, :radial] ++ if(hatch?, do: [:hatch], else: []) ++ [:paint]

    [
      spec(:type, {:enum, types}, :style),
      spec(:color, {:one_of, [:color, :generator]}, :style),
      spec(:stops, {:list, {:node, :stop}}, :style),
      spec(:angle, :number, :geometry, default: 180),
      spec(:center, {:list, :number}, :geometry, default: [0.5, 0.5]),
      spec(:radius, :number, :geometry, default: 0.5),
      spec(:name, {:ref, :paint}, :style),
      spec(:opacity, :size, :style)
    ] ++ if(hatch?, do: hatch_keys(), else: [])
  end

  defp hatch_keys do
    [
      spec(:pattern, {:enum, [:lines, :crosshatch, :dots]}, :style, default: :lines),
      spec(:spacing, :size, :style, default: 6),
      spec(:width, :size, :style, default: 1),
      spec(:background, :color, :style)
    ]
  end
end
