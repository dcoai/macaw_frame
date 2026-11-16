defmodule Macaw.Frame.Test.ShapeTable do
  @moduledoc """
  The totality table of spec/07's modules (spec/06 §1.2, spec/00 `overview-draw-pure`):
  each public function with a valid argument list and, per position, the type it takes:
  `{type, path}` where a term of another type is a fault at `path`, or `:any` for a
  position that takes every term. `Macaw.Draw.TotalityTest` runs it beside spec/06's.
  """

  alias Macaw.Draw.IR.{Element, Path}
  alias Macaw.Draw.Shape

  alias Macaw.Draw.Shape.{
    Arc,
    Area,
    Band,
    Curve,
    Line,
    Needle,
    PercentileBand,
    Pie,
    Rose,
    Rule,
    Symbol,
    XBand
  }

  alias Macaw.Frame.Test.Generators

  @doc "The table's rows: `{module, function, [{valid, type}]}`."
  def table do
    path = {Path.new(), {:path, []}}
    n = fn i -> {0, {:number, [i]}} end
    points = {[{0, 0}, {1, 1}], {:list, []}}

    [
      {Path, :from_commands, [{[], {:list, []}}]},
      {Path, :curve_to, [path, n.(1), n.(2), n.(3), n.(4), n.(5), n.(6)]},
      {Path, :arc_to,
       [path, n.(1), n.(2), n.(3), {0, {:flag, [4]}}, {1, {:flag, [5]}}, n.(6), n.(7)]},
      {Element, :rect, [{0, {:number, []}}, n.(1), n.(2), n.(3), {%{}, {:map, [4]}}]},
      {Curve, :generate, [{:linear, :any}, {[], {:list, [1]}}]},
      {Curve, :generate, [{:linear, :any}, {[], {:list, [1]}}, {[], {:list, [2]}}]},
      {Curve, :linear, [points]},
      {Curve, :step, [points, {0.5, {:number, [1]}}]},
      {Curve, :basis, [points]},
      {Curve, :basis_closed, [points]},
      {Curve, :cardinal, [points, {0, {:number, [1]}}]},
      {Curve, :cardinal_closed, [points, {0, {:number, [1]}}]},
      {Curve, :catmull_rom, [points, {0.5, {:number, [1]}}]},
      {Curve, :monotone_x, [points]},
      {Curve, :monotone_y, [points]},
      {Curve, :natural, [points]}
    ] ++ generators() ++ facade()
  end

  # Per generator: its setters by the kind of value each takes, and its other functions.
  defp generators do
    data = {[], {:list, []}}
    datum = {nil, :any}

    specs = [
      {Line.new(), [x: :accessor, y: :accessor, defined: :predicate],
       [
         curve: [{:linear, :any}],
         curve: [{:linear, :any}, {[], {:list, [:opts]}}],
         generate: [data],
         generate_path: [data],
         runs_path: [{[], {:list, [1]}}]
       ]},
      {Area.new(),
       [
         x: :accessor,
         y: :accessor,
         x0: :accessor,
         x1: :accessor,
         y0: :accessor,
         y1: :accessor,
         defined: :predicate
       ],
       [
         curve: [{:linear, :any}],
         curve: [{:linear, :any}, {[], {:list, [:opts]}}],
         generate: [data],
         generate_path: [data],
         runs_path: [{[], {:list, [1]}}],
         parts: [{[], {:list, [1]}}, {&Function.identity/1, {:function, [2]}}]
       ]},
      {Arc.new(),
       [
         inner_radius: :accessor,
         outer_radius: :accessor,
         corner_radius: :accessor,
         start_angle: :accessor,
         end_angle: :accessor,
         pad_angle: :accessor,
         pad_radius: :optional
       ],
       [
         generate: [datum],
         generate_path: [datum],
         centroid: [datum],
         radii: [datum],
         angles: [datum]
       ]},
      {Pie.new(),
       [
         value: :accessor,
         sort: :comparator,
         sort_values: :comparator,
         start_angle: :angle,
         end_angle: :angle,
         pad_angle: :angle
       ], [generate: [data]]},
      {Symbol.new(), [size: :angle],
       [
         type: [{:circle, :any}],
         generate: [],
         generate: [datum],
         generate_path: [datum]
       ]},
      {Band.new(), [x0: :accessor, x1: :accessor, y: :accessor, height: :accessor, fill: :fill],
       [generate: [data], generate_path: [data]]},
      {Rule.new(),
       [x: :accessor, y0: :accessor, y1: :accessor, scale: :scale_or_nil, label: :label],
       [generate: [data]]},
      {XBand.new(),
       [
         x0: :accessor,
         x1: :accessor,
         y0: :accessor,
         y1: :accessor,
         scale: :scale_or_nil,
         fill: :fill,
         label: :label
       ], [generate: [data]]},
      {PercentileBand.new(),
       [x: :accessor, median: :optional, inner: :pair, outer: :pair, defined: :predicate],
       [
         curve: [{:linear, :any}],
         curve: [{:linear, :any}, {[], {:list, [:opts]}}],
         generate: [data],
         generate_path: [data]
       ]},
      {Rose.new(),
       [
         angle: :accessor,
         width: :accessor,
         inner_radius: :accessor,
         outer_radius: :accessor,
         pad_angle: :accessor,
         scale: :scale_or_nil
       ], [generate: [data], generate_path: [data]]},
      {Needle.new(),
       [
         angle: :accessor,
         length: :accessor,
         inner_radius: :accessor,
         width: :accessor,
         tail: :accessor,
         hub: :optional,
         scale: :scale_or_nil
       ],
       [
         cap: [{:point, :any}],
         generate: [data],
         generate_path: [data],
         hub_path: [datum]
       ]}
    ]

    rows =
      for {shape, setters, others} <- specs,
          module = shape.__struct__,
          row <-
            Enum.map(setters, fn {fun, kind} -> {fun, [{nil, {kind, []}}]} end) ++ others,
          {fun, args} = row,
          do: {module, fun, [{shape, {:shape, []}} | valid(args)]}

    [{Rose, :span, [{nil, :any}, {1.0, :any}, {0.5, :any}]} | rows]
  end

  # A setter's row with a value of its kind in place of the placeholder.
  defp valid(args), do: Enum.map(args, &valid_arg/1)

  defp valid_arg({nil, {kind, path}}), do: {example(kind), {kind, path}}
  defp valid_arg(arg), do: arg

  defp example(:accessor), do: :x
  defp example(:predicate), do: nil
  defp example(:optional), do: nil
  defp example(:comparator), do: nil
  defp example(:angle), do: 1
  defp example(:fill), do: nil
  defp example(:label), do: nil
  defp example(:scale_or_nil), do: nil
  defp example(:pair), do: nil

  defp facade do
    shapes = [
      Shape.line(),
      Shape.area(),
      Shape.arc(),
      Shape.pie(),
      Shape.symbol(),
      Shape.band(),
      Shape.rule(),
      Shape.x_band(),
      Shape.percentile_band(),
      Shape.rose(),
      Shape.needle(),
      Shape.stack()
    ]

    settings =
      ~w(x y x0 x1 y0 y1 height fill scale angle width label median inner outer defined
         inner_radius outer_radius corner_radius pad_radius start_angle end_angle pad_angle
         sort sort_values type size value keys order offset)a

    # The first generator that has each setting.
    for fun <- settings,
        shape = Enum.find(shapes, &has?(&1, fun)) do
      {Shape, fun, [{shape, {:shape, []}}, {nil, :any}]}
    end ++
      [
        {Shape, :curve, [{Shape.line(), {:shape, []}}, {:linear, :any}]},
        {Shape, :curve, [{Shape.line(), {:shape, []}}, {:linear, :any}, {[], :any}]},
        {Shape, :generate, [{Shape.line(), {:shape, []}}]},
        {Shape, :generate, [{Shape.line(), {:shape, []}}, {[], :any}]},
        {Shape, :generate_path, [{Shape.line(), {:shape, []}}]},
        {Shape, :generate_path, [{Shape.line(), {:shape, []}}, {[], :any}]}
      ]
  end

  defp has?(%Macaw.Data.Stack{}, fun), do: fun in [:value, :keys, :order, :offset]
  defp has?(%module{}, fun), do: function_exported?(module, fun, 2)

  @doc "A generated term that is not of `kind`."
  def wrong(:shape), do: Generators.any()
  def wrong(:flag), do: StreamData.filter(Generators.any(), &(&1 not in [0, 1]))

  def wrong(:accessor),
    do: StreamData.filter(Generators.any(), &(not (accessor?(&1) and &1 != nil)))

  def wrong(:optional), do: StreamData.filter(Generators.any(), &(not accessor?(&1)))

  def wrong(:predicate),
    do: StreamData.filter(Generators.any(), &(not (is_nil(&1) or is_function(&1, 1))))

  def wrong(:comparator),
    do: StreamData.filter(Generators.any(), &(not (is_nil(&1) or is_function(&1, 2))))

  def wrong(:angle),
    do: StreamData.filter(Generators.any(), &(not (is_number(&1) or is_function(&1, 1))))

  def wrong(:fill),
    do:
      StreamData.filter(
        Generators.any(),
        &(not (is_function(&1, 1) or is_atom(&1) or Macaw.Layers.Color.value?(&1)))
      )

  def wrong(:label),
    do:
      StreamData.filter(
        Generators.any(),
        &(not (is_function(&1, 1) or is_atom(&1) or is_binary(&1)))
      )

  def wrong(:scale_or_nil), do: StreamData.filter(Generators.any(), &(not is_nil(&1)))

  def wrong(:pair),
    do:
      StreamData.filter(Generators.any(), fn
        nil -> false
        {lo, hi} -> not (accessor?(lo) and accessor?(hi) and lo != nil and hi != nil)
        _other -> true
      end)

  def wrong(:function), do: StreamData.filter(Generators.any(), &(not is_function(&1)))

  defp accessor?(term),
    do: is_function(term, 1) or is_number(term) or is_binary(term) or is_atom(term)
end
