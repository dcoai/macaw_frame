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
    ] ++ generators() ++ facade() ++ utilities() ++ builder()
  end

  # spec/07 §24–§25: the SVG builder and generators.
  defp builder do
    alias Macaw.Draw.{Generators, SVG}
    alias Macaw.Draw.SVG.{Element, Renderer}

    el = {Element.g(), {:element, []}}
    attrs = fn path -> {[], {:attrs, path}} end
    call = {:generate, "x", []}

    tags =
      ~w(svg g rect circle ellipse line polyline polygon path text tspan defs clipPath linearGradient radialGradient stop title)a

    for(tag <- tags, do: {Element, tag, [attrs.([])]}) ++
      for(
        fun <- [:new, :group, :rect, :circle, :line, :path, :polyline, :polygon],
        do: {SVG, fun, [attrs.([])]}
      ) ++
      [
        {Element, :new, [{:g, {:atom, []}}]},
        {Element, :new, [{:g, {:atom, []}}, attrs.([1])]},
        {Element, :attrs, [el, attrs.([1])]},
        {Element, :append, [el, {Element.g(), {:child, [1]}}]},
        {Element, :content, [el, {"a", {:string, [1]}}]},
        {Element, :from_ir, [{Macaw.Draw.IR.Element.group(), {:element, []}}]},
        {Renderer, :render, [el]},
        {Renderer, :render_to_string, [el]},
        {Renderer, :attribute_name, [{:x, {:key, []}}]},
        {SVG, :append, [el, {Element.g(), {:child, [1]}}]},
        {SVG, :append, [el, {:g, {:atom, [1]}}, attrs.([2])]},
        {SVG, :append_all, [el, {[], {:list, [1]}}]},
        {SVG, :translate, [{[], {:child, []}}, {0, {:number, [1]}}, {0, {:number, [2]}}]},
        {SVG, :render, [el]},
        {SVG, :to_string, [el]},
        {SVG, :text, [{"a", {:string, []}}]},
        {SVG, :text, [{"a", {:string, []}}, attrs.([1])]},
        {Generators, :generate, [{:x, {:name, [:name]}}]},
        {Generators, :generate, [{:x, {:name, [:name]}}, {[], {:list, [:args]}}]},
        {Generators, :registry, [{[], {:list, []}}]},
        {Generators, :lookup, [{%{}, {:map, []}}, {"x", :any}, {1, {:integer, [2]}}]},
        {Generators, :defines?, [{%{}, {:map, []}}, {"x", :any}]},
        {Generators, :check, [{%{}, {:map, []}}, {call, {:call, [1]}}]},
        {Generators, :call,
         [
           {%{}, {:map, []}},
           {call, {:call, [1]}},
           {&Function.identity/1, {:function1, [2]}},
           {%{}, {:map, [3]}}
         ]}
      ]
  end

  # spec/07 §17–§23: the drawing utilities.
  defp utilities do
    alias Macaw.Draw.{Ease, Interpolate, Polygon, Random, Text, Units}

    red = Macaw.Layers.Color.rgb(255, 0, 0)
    dt = ~U[2024-01-01 00:00:00Z]
    num = fn v, path -> {v, {:number, path}} end
    state = {Random.new(1), {:state, [:state]}}
    polygon = {[{0, 0}, {1, 0}, {0, 1}], {:list, []}}

    interpolate =
      for {fun, args} <- [
            number: [num.(0, []), num.(1, [1])],
            round: [num.(0, []), num.(1, [1])],
            discrete: [{[1], {:list, []}}],
            rgb: [{red, {:color, [0]}}, {red, {:color, [1]}}],
            hsl: [{red, {:color, [0]}}, {red, {:color, [1]}}],
            hsl_long: [{red, {:color, [0]}}, {red, {:color, [1]}}],
            array: [{[0], {:list, []}}, {[1], {:list, [1]}}],
            datetime: [{dt, {:datetime, []}}, {dt, {:datetime, [1]}}],
            date: [{~D[2024-01-01], {:date, []}}, {~D[2024-01-02], {:date, [1]}}],
            string: [{"a", {:string, []}}, {"b", {:string, [1]}}],
            transform: [{"a", {:string, []}}, {"b", {:string, [1]}}],
            basis: [{[0, 1], {:list, []}}],
            zoom: [{[0, 0, 1], {:view, [0]}}, {[1, 1, 1], {:view, [1]}}]
          ],
          do: {Interpolate, fun, args}

    ease =
      for(name <- Ease.names(), do: {Ease, name, [num.(0.5, [])]}) ++
        for(fun <- [:poly_in, :poly_out, :poly_in_out], do: {Ease, fun, [num.(0.5, [])]}) ++
        for(
          fun <- [:poly_in, :poly_out, :poly_in_out, :back_in, :back_out],
          do: {Ease, fun, [num.(0.5, []), num.(2, [1])]}
        ) ++
        [
          {Ease, :by_name, [{:linear, :any}]},
          {Ease, :frames, [{:linear, :any}, {3, {:integer, [1]}}]}
        ]

    random =
      [
        {Random, :new, [{1, {:integer, []}}]},
        {Random, :uniform_int, [{0, {:integer, [:min]}}, {1, {:integer, [:max]}}, state]},
        {Random, :binomial, [{1, {:integer, [:n]}}, num.(0.5, [:p]), state]},
        {Random, :geometric, [num.(0.5, [:p]), state]},
        {Random, :poisson, [num.(1, [:lambda]), state]},
        {Random, :beta, [num.(1, [:alpha]), num.(1, [:beta]), state]},
        {Random, :in_rect,
         [num.(0, [:x0]), num.(0, [:y0]), num.(1, [:x1]), num.(1, [:y1]), state]},
        {Random, :samples,
         [{&Random.uniform/1, {:function, [:fun]}}, {1, {:integer, [:n]}}, state]},
        {Random, :shuffle, [{[1], {:list, [:list]}}, state]},
        {Random, :sample, [{[1], {:list, [:list]}}, {1, {:integer, [:n]}}, state]},
        {Random, :pick, [{[1], {:list, [:list]}}, state]}
      ] ++
        for {fun, params} <- [
              uniform: [min: 0, max: 1],
              normal: [mean: 0, stddev: 1],
              log_normal: [mu: 0, sigma: 1],
              exponential: [lambda: 1],
              pareto: [alpha: 1],
              bernoulli: [p: 0.5],
              gamma: [shape: 1, scale: 1],
              weibull: [shape: 1, scale: 1],
              cauchy: [location: 0, scale: 1],
              in_circle: [cx: 0, cy: 0, radius: 1],
              on_circle: [cx: 0, cy: 0, radius: 1]
            ],
            n <- 0..length(params),
            fun not in [:gamma, :weibull] or n >= 1,
            do:
              {Random, fun,
               Enum.map(Enum.take(params, n), fn {name, v} -> num.(v, [name]) end) ++ [state]}

    units =
      for(fun <- [:px, :pt, :pc, :inch, :cm, :mm, :em, :pct], do: {Units, fun, [num.(1, [])]}) ++
        [
          {Units, :unit?, [{1, :any}]},
          {Units, :to_px, [{1, {:length, []}}]},
          {Units, :convert, [num.(1, []), {:pt, :any}, {:in, :any}]},
          {Units, :resolve, [{1, {:length, []}}, {%{}, {:map, [1]}}]},
          {Units, :to_meters, [num.(1, []), {:m, :any}]},
          {Units, :convert_length, [num.(1, []), {:m, :any}, {:km, :any}]}
        ]

    interpolate ++
      ease ++
      random ++
      units ++
      [
        {Text, :width, [{"a", {:string, []}}, num.(11, [1])]},
        {Text, :width, [{"a", {:string, []}}, num.(11, [1]), {[], {:list, [2]}}]},
        {Text, :measurer, [{[], {:list, []}}]},
        {Text, :estimate?, [{Text.estimate(), :any}]},
        {Text, :capacity, [num.(10, []), num.(11, [1])]},
        {Polygon, :contains?, [polygon, {{0, 0}, {:point, [1]}}]}
      ] ++
      for fun <- [:area, :centroid, :perimeter, :hull, :bounds, :path_length],
          do: {Polygon, fun, [polygon]}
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

  def wrong(:attrs),
    do:
      StreamData.filter(
        Generators.any(),
        &(not (is_map(&1) or (is_list(&1) and Keyword.keyword?(&1))))
      )

  def wrong(:child),
    do: StreamData.filter(Generators.any(), &(not (is_list(&1) or is_struct(&1))))

  def wrong(:element), do: Generators.any()
  def wrong(:key), do: StreamData.filter(Generators.any(), &(not (is_atom(&1) or is_binary(&1))))
  def wrong(:function1), do: StreamData.filter(Generators.any(), &(not is_function(&1, 1)))

  def wrong(:call),
    do: StreamData.filter(Generators.any(), &(not match?({:generate, _, a} when is_list(a), &1)))

  def wrong(:name),
    do:
      StreamData.filter(
        Generators.any(),
        &(not ((is_atom(&1) and &1 not in [nil, true, false] and
                  Atom.to_string(&1) =~ ~r/\A[a-z_][a-zA-Z0-9_]*\z/) or
                 (is_binary(&1) and &1 =~ ~r/\A[a-z_][a-zA-Z0-9_]*\z/)))
      )

  def wrong(:integer),
    do: StreamData.filter(Generators.any(), &(not is_integer(&1)))

  def wrong(:color),
    do: StreamData.filter(Generators.any(), &(not Macaw.Layers.Color.literal?(&1)))

  def wrong(:datetime), do: StreamData.filter(Generators.any(), &(not is_struct(&1, DateTime)))
  def wrong(:date), do: StreamData.filter(Generators.any(), &(not is_struct(&1, Date)))
  def wrong(:view), do: StreamData.filter(Generators.any(), &(not match?([_, _, _], &1)))
  def wrong(:state), do: StreamData.filter(Generators.any(), &(not is_tuple(&1)))

  def wrong(:point),
    do:
      StreamData.filter(
        Generators.any(),
        &(not match?({x, y} when is_number(x) and is_number(y), &1))
      )

  def wrong(:length),
    do:
      StreamData.filter(
        Generators.any(),
        &(not (is_number(&1) or match?({n, _} when is_number(n), &1)))
      )

  defp accessor?(term),
    do: is_function(term, 1) or is_number(term) or is_binary(term) or is_atom(term)
end
