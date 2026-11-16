defmodule Macaw.Draw.Shape do
  @moduledoc """
  The shape facade (spec/07 §2), copied from visualize's `Visualize.Shape`: constructors
  for every generator, and setters dispatched on the generator's struct.

      iex> alias Macaw.Draw.Shape
      iex> Shape.line() |> Shape.y(7) |> Shape.generate([{0, 1}, {10, 2}])
      "M0,7L10,7"

  A setter given a generator that lacks the setting answers
  `{:error, [{[], {:type, expected}}]}`, `expected` the list of generators that have it,
  never a clause error (spec/06 §1.2). A refusable setter (a curve type, a symbol type, a
  needle cap) answers through the facade as it does on its module, `{:ok, generator}` or
  `{:error, faults}`.

  The stack is `Macaw.Data.Stack`'s, called and never reimplemented (§8): `stack/0` is
  `Macaw.Data.Stack.new/0`, and `generate/2` of a stack is `Macaw.Data.Stack.generate/2`'s
  `{:ok, series}` or `{:error, faults}`.
  """

  alias Macaw.Data.Stack

  alias Macaw.Draw.Shape.{
    Arc,
    Area,
    Band,
    Line,
    Needle,
    PercentileBand,
    Pie,
    Rose,
    Rule,
    Symbol,
    XBand
  }

  @typedoc "A refusal: faults with their paths."
  @type error :: {:error, [Macaw.Layers.Fault.t()]}
  @typedoc "Any of the generators the facade constructs."
  @type generator ::
          Line.t()
          | Area.t()
          | Arc.t()
          | Pie.t()
          | Symbol.t()
          | Band.t()
          | Rule.t()
          | XBand.t()
          | PercentileBand.t()
          | Rose.t()
          | Needle.t()
          | Stack.t()

  # The generators by struct, as a setter's fault names them.
  @kinds %{
    Line => :line,
    Area => :area,
    Arc => :arc,
    Pie => :pie,
    Symbol => :symbol,
    Band => :band,
    Rule => :rule,
    XBand => :x_band,
    PercentileBand => :percentile_band,
    Rose => :rose,
    Needle => :needle,
    Stack => :stack
  }

  @doc "A line generator, `Macaw.Draw.Shape.Line.new/0`."
  @spec line() :: Line.t()
  def line, do: Line.new()

  @doc "An area generator, `Macaw.Draw.Shape.Area.new/0`."
  @spec area() :: Area.t()
  def area, do: Area.new()

  @doc "An arc generator, `Macaw.Draw.Shape.Arc.new/0`."
  @spec arc() :: Arc.t()
  def arc, do: Arc.new()

  @doc "A pie layout, `Macaw.Draw.Shape.Pie.new/0`."
  @spec pie() :: Pie.t()
  def pie, do: Pie.new()

  @doc "A symbol generator, `Macaw.Draw.Shape.Symbol.new/0`."
  @spec symbol() :: Symbol.t()
  def symbol, do: Symbol.new()

  @doc "A band (state timeline) generator, `Macaw.Draw.Shape.Band.new/0`."
  @spec band() :: Band.t()
  def band, do: Band.new()

  @doc "A rule generator, `Macaw.Draw.Shape.Rule.new/0`."
  @spec rule() :: Rule.t()
  def rule, do: Rule.new()

  @doc "An x-band generator, `Macaw.Draw.Shape.XBand.new/0`."
  @spec x_band() :: XBand.t()
  def x_band, do: XBand.new()

  @doc "A percentile-band generator, `Macaw.Draw.Shape.PercentileBand.new/0`."
  @spec percentile_band() :: PercentileBand.t()
  def percentile_band, do: PercentileBand.new()

  @doc "A rose generator, `Macaw.Draw.Shape.Rose.new/0`."
  @spec rose() :: Rose.t()
  def rose, do: Rose.new()

  @doc "A needle generator, `Macaw.Draw.Shape.Needle.new/0`."
  @spec needle() :: Needle.t()
  def needle, do: Needle.new()

  @doc "A stack generator, `Macaw.Data.Stack.new/0` (§8)."
  @spec stack() :: Stack.t()
  def stack, do: Stack.new()

  # Each setting: the generators that have it, dispatched to the module's function.
  @settings [
    x: [Line, Area, Rule, PercentileBand],
    y: [Line, Area, Band],
    x0: [Area, Band, XBand],
    x1: [Area, Band, XBand],
    y0: [Area, Rule, XBand],
    y1: [Area, Rule, XBand],
    height: [Band],
    fill: [Band, XBand],
    scale: [Rule, XBand, Rose, Needle],
    angle: [Rose, Needle],
    width: [Rose, Needle],
    label: [Rule, XBand],
    median: [PercentileBand],
    inner: [PercentileBand],
    outer: [PercentileBand],
    defined: [Line, Area, PercentileBand],
    inner_radius: [Arc, Rose],
    outer_radius: [Arc, Rose],
    corner_radius: [Arc],
    pad_radius: [Arc],
    start_angle: [Arc, Pie],
    end_angle: [Arc, Pie],
    pad_angle: [Arc, Pie, Rose],
    sort: [Pie],
    sort_values: [Pie],
    type: [Symbol],
    size: [Symbol]
  ]

  for {setting, modules} <- @settings do
    names = Enum.map(modules, &Map.fetch!(@kinds, &1))

    @doc "Sets `#{setting}` on #{Enum.map_join(names, ", ", &"a `#{&1}`")}."
    @spec unquote(setting)(generator(), term()) :: term()
    for module <- modules do
      def unquote(setting)(%unquote(module){} = shape, value),
        do: unquote(module).unquote(setting)(shape, value)
    end

    def unquote(setting)(_shape, _value), do: lacks(unquote(names))
  end

  @doc "`curve(shape, type, [])`."
  @spec curve(generator(), term()) :: {:ok, generator()} | error
  def curve(shape, type), do: curve(shape, type, [])

  @doc "Sets the curve of a line, an area or a percentile band: `{:ok, shape}` or `{:error, faults}` (§5.1)."
  @spec curve(generator(), term(), keyword()) :: {:ok, generator()} | error
  def curve(%Line{} = shape, type, opts), do: Line.curve(shape, type, opts)
  def curve(%Area{} = shape, type, opts), do: Area.curve(shape, type, opts)
  def curve(%PercentileBand{} = shape, type, opts), do: PercentileBand.curve(shape, type, opts)
  def curve(_shape, _type, _opts), do: lacks([:line, :area, :percentile_band])

  @doc "Sets the value accessor of a pie, or a stack's 2-arity value function."
  @spec value(generator(), term()) :: generator() | error
  def value(%Pie{} = shape, accessor), do: Pie.value(shape, accessor)
  def value(%Stack{} = shape, fun) when is_function(fun, 2), do: Stack.value(shape, fun)
  def value(%Stack{}, _fun), do: {:error, [{[], {:type, :function}}]}
  def value(_shape, _accessor), do: lacks([:pie, :stack])

  @doc "Sets a stack's keys, a list."
  @spec keys(generator(), term()) :: generator() | error
  def keys(%Stack{} = shape, keys) when is_list(keys), do: Stack.keys(shape, keys)
  def keys(%Stack{}, _keys), do: {:error, [{[], {:type, :list}}]}
  def keys(_shape, _keys), do: lacks([:stack])

  @stack_orders [:none, :ascending, :descending, :reverse, :insideout]
  @stack_offsets [:none, :expand, :diverging, :silhouette, :wiggle]

  @doc "Sets a stack's order (macaw_data spec/04 §4.8); another is `{:unknown, :order, o}`."
  @spec order(generator(), term()) :: generator() | error
  def order(%Stack{} = shape, order) when order in @stack_orders, do: Stack.order(shape, order)

  def order(%Stack{} = shape, {:keys, keys} = order) when is_list(keys),
    do: Stack.order(shape, order)

  def order(%Stack{}, order), do: {:error, [{[], {:unknown, :order, order}}]}
  def order(_shape, _order), do: lacks([:stack])

  @doc "Sets a stack's offset (macaw_data spec/04 §4.8); another is `{:unknown, :offset, o}`."
  @spec offset(generator(), term()) :: generator() | error
  def offset(%Stack{} = shape, offset) when offset in @stack_offsets,
    do: Stack.offset(shape, offset)

  def offset(%Stack{}, offset), do: {:error, [{[], {:unknown, :offset, offset}}]}
  def offset(_shape, _offset), do: lacks([:stack])

  @generators [Line, Area, Arc, Pie, Symbol, Band, Rule, XBand, PercentileBand, Rose, Needle]
  @pathed [Line, Area, Arc, Symbol, Band, PercentileBand, Rose, Needle]

  @doc "`generate(shape, nil)`: meaningful for a symbol."
  @spec generate(generator()) :: term()
  def generate(shape), do: generate(shape, nil)

  @doc """
  The generator's output (§2): path data for a line, an area, an arc and a symbol; arc
  data for a pie; elements for a band, a rule and an x-band; a path map for a percentile
  band; path data lists for a rose and a needle; and `Macaw.Data.Stack.generate/2`'s
  `{:ok, series}` or `{:error, faults}` for a stack.
  """
  @spec generate(generator(), term()) :: term()
  for module <- @generators do
    def generate(%unquote(module){} = shape, data), do: unquote(module).generate(shape, data)
  end

  def generate(%Stack{} = shape, data), do: Stack.generate(shape, data)

  def generate(_shape, _data),
    do: lacks(Enum.map(@generators ++ [Stack], &Map.fetch!(@kinds, &1)))

  @doc "`generate_path(shape, nil)`: meaningful for a symbol."
  @spec generate_path(generator()) :: term()
  def generate_path(shape), do: generate_path(shape, nil)

  @doc """
  The generator's `Macaw.Draw.IR.Path` (a list of them for a rose and a needle, a map for
  a percentile band); a pie, a stack, a rule and an x-band have none.
  """
  @spec generate_path(generator(), term()) :: term()
  for module <- @pathed do
    def generate_path(%unquote(module){} = shape, data),
      do: unquote(module).generate_path(shape, data)
  end

  def generate_path(_shape, _data), do: lacks(Enum.map(@pathed, &Map.fetch!(@kinds, &1)))

  defp lacks(generators), do: {:error, [{[], {:type, generators}}]}
end
