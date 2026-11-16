defmodule Macaw.Draw.Shape do
  @moduledoc """
  The shape facade (spec/07 §2), copied from visualize's `Visualize.Shape`: constructors
  for every generator, and setters dispatched on the generator's struct.

      iex> alias Macaw.Draw.Shape
      iex> Shape.line() |> Shape.y(7) |> Shape.generate([{0, 1}, {10, 2}])
      "M0,7L10,7"

  A setter given a generator that lacks the setting answers
  `{:error, [{[], {:type, expected}}]}`, `expected` the list of generators that have it,
  never a clause error (spec/06 §1.2). A refusable setter (a curve type) answers through
  the facade as it does on its module, `{:ok, generator}` or `{:error, faults}`.

  The stack is `Macaw.Data.Stack`'s, called and never reimplemented (§8): `stack/0` is
  `Macaw.Data.Stack.new/0`, and `generate/2` of a stack is `Macaw.Data.Stack.generate/2`'s
  `{:ok, series}` or `{:error, faults}`.
  """

  alias Macaw.Data.Stack
  alias Macaw.Draw.Shape.{Area, Line}

  @typedoc "A refusal: faults with their paths."
  @type error :: {:error, [Macaw.Layers.Fault.t()]}
  @typedoc "Any of the generators the facade constructs."
  @type generator :: Line.t() | Area.t() | Stack.t()

  @doc "A line generator, `Macaw.Draw.Shape.Line.new/0`."
  @spec line() :: Line.t()
  def line, do: Line.new()

  @doc "An area generator, `Macaw.Draw.Shape.Area.new/0`."
  @spec area() :: Area.t()
  def area, do: Area.new()

  @doc "A stack generator, `Macaw.Data.Stack.new/0` (§8)."
  @spec stack() :: Stack.t()
  def stack, do: Stack.new()

  @doc "Sets the x accessor of a line or an area."
  @spec x(generator(), term()) :: generator() | error
  def x(%Line{} = shape, accessor), do: Line.x(shape, accessor)
  def x(%Area{} = shape, accessor), do: Area.x(shape, accessor)
  def x(_shape, _accessor), do: lacks([:line, :area])

  @doc "Sets the y accessor of a line or an area."
  @spec y(generator(), term()) :: generator() | error
  def y(%Line{} = shape, accessor), do: Line.y(shape, accessor)
  def y(%Area{} = shape, accessor), do: Area.y(shape, accessor)
  def y(_shape, _accessor), do: lacks([:line, :area])

  @doc "Sets the x0 accessor of an area."
  @spec x0(generator(), term()) :: generator() | error
  def x0(%Area{} = shape, accessor), do: Area.x0(shape, accessor)
  def x0(_shape, _accessor), do: lacks([:area])

  @doc "Sets the x1 accessor of an area."
  @spec x1(generator(), term()) :: generator() | error
  def x1(%Area{} = shape, accessor), do: Area.x1(shape, accessor)
  def x1(_shape, _accessor), do: lacks([:area])

  @doc "Sets the y0 accessor of an area."
  @spec y0(generator(), term()) :: generator() | error
  def y0(%Area{} = shape, accessor), do: Area.y0(shape, accessor)
  def y0(_shape, _accessor), do: lacks([:area])

  @doc "Sets the y1 accessor of an area."
  @spec y1(generator(), term()) :: generator() | error
  def y1(%Area{} = shape, accessor), do: Area.y1(shape, accessor)
  def y1(_shape, _accessor), do: lacks([:area])

  @doc "`curve(shape, type, [])`."
  @spec curve(generator(), term()) :: {:ok, generator()} | error
  def curve(shape, type), do: curve(shape, type, [])

  @doc "Sets the curve of a line or an area: `{:ok, shape}` or `{:error, faults}` (§5.1)."
  @spec curve(generator(), term(), keyword()) :: {:ok, generator()} | error
  def curve(%Line{} = shape, type, opts), do: Line.curve(shape, type, opts)
  def curve(%Area{} = shape, type, opts), do: Area.curve(shape, type, opts)
  def curve(_shape, _type, _opts), do: lacks([:line, :area])

  @doc "Sets the `defined` predicate of a line or an area (§1.2)."
  @spec defined(generator(), term()) :: generator() | error
  def defined(%Line{} = shape, predicate), do: Line.defined(shape, predicate)
  def defined(%Area{} = shape, predicate), do: Area.defined(shape, predicate)
  def defined(_shape, _predicate), do: lacks([:line, :area])

  @doc "Sets a stack's value function, a 2-arity function of the datum and the key."
  @spec value(generator(), term()) :: generator() | error
  def value(%Stack{} = shape, fun) when is_function(fun, 2), do: Stack.value(shape, fun)
  def value(%Stack{}, _fun), do: {:error, [{[], {:type, :function}}]}
  def value(_shape, _accessor), do: lacks([:stack])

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

  @doc "`generate(shape, nil)`."
  @spec generate(generator()) :: term()
  def generate(shape), do: generate(shape, nil)

  @doc """
  The generator's output (§2): path data for a line or an area, and
  `Macaw.Data.Stack.generate/2`'s `{:ok, series}` or `{:error, faults}` for a stack.
  """
  @spec generate(generator(), term()) :: term()
  def generate(%Line{} = shape, data), do: Line.generate(shape, data)
  def generate(%Area{} = shape, data), do: Area.generate(shape, data)
  def generate(%Stack{} = shape, data), do: Stack.generate(shape, data)
  def generate(_shape, _data), do: lacks([:line, :area, :stack])

  @doc "`generate_path(shape, nil)`."
  @spec generate_path(generator()) :: term()
  def generate_path(shape), do: generate_path(shape, nil)

  @doc "The `Macaw.Draw.IR.Path` of a line or an area; a stack has none."
  @spec generate_path(generator(), term()) :: term()
  def generate_path(%Line{} = shape, data), do: Line.generate_path(shape, data)
  def generate_path(%Area{} = shape, data), do: Area.generate_path(shape, data)
  def generate_path(_shape, _data), do: lacks([:line, :area])

  defp lacks(generators), do: {:error, [{[], {:type, generators}}]}
end
