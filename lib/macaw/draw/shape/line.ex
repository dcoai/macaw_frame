defmodule Macaw.Draw.Shape.Line do
  @moduledoc """
  A line through points (spec/07 §3), copied from visualize's `Visualize.Shape.Line`.

  `new/0` reads tuple elements 0 and 1 as `x` and `y`, so `{x, y}` tuples need no
  configuration:

      iex> alias Macaw.Draw.Shape.Line
      iex> Line.new() |> Line.generate([{0, 0}, {10, 5}, {20, 2}])
      "M0,0L10,5L20,2"

  `generate_path/2` splits the data into defined runs (§1.2: a falsy `defined` and a
  coordinate that is no number each break the line), draws each run through the curve as
  its own subpath, and concatenates them in data order; no run of two points is the empty
  path. A layer whose pixels are columns hands `runs_path/2` its runs of `{x, y}` points
  instead, and reads no accessor (§1.4).

  An accessor is a 1-arity function, a field name read from a map datum by spelling (`:v`
  finds `"v"` and the other way round, as `Macaw.Data.Table.get/2` reads it), or a
  numeric constant (§1.1). A generator takes a list of data; any other term is
  `{:error, [{[], {:type, :list}}]}`.
  """

  alias Macaw.Draw.IR.Path
  alias Macaw.Draw.Scale.Check
  alias Macaw.Draw.Shape.{Accessor, Curve, Runs}

  defstruct x: nil, y: nil, defined: nil, curve: :linear, curve_opts: []

  @typedoc "An accessor: a 1-arity function, a field name, or a numeric constant (§1.1)."
  @type accessor :: (term() -> term()) | atom() | String.t() | number()
  @type t :: %__MODULE__{
          x: (term() -> term()) | nil,
          y: (term() -> term()) | nil,
          defined: (term() -> term()) | nil,
          curve: Curve.curve_type(),
          curve_opts: keyword()
        }
  @typedoc "A refusal: faults with their paths."
  @type error :: {:error, [Macaw.Layers.Fault.t()]}

  @doc "A line reading tuple elements 0 and 1."
  @spec new() :: t()
  def new, do: %__MODULE__{x: &Accessor.first/1, y: &Accessor.second/1}

  @doc "Sets the x accessor: a function, a field, or a number."
  @spec x(t(), accessor()) :: t() | error
  def x(%__MODULE__{} = line, accessor), do: Accessor.put(line, :x, accessor)
  def x(_line, _accessor), do: Check.bad(:line)

  @doc "Sets the y accessor: a function, a field, or a number."
  @spec y(t(), accessor()) :: t() | error
  def y(%__MODULE__{} = line, accessor), do: Accessor.put(line, :y, accessor)
  def y(_line, _accessor), do: Check.bad(:line)

  @doc "Sets the `defined` predicate (§1.2), a 1-arity function; `nil` clears it."
  @spec defined(t(), (term() -> term()) | nil) :: t() | error
  def defined(%__MODULE__{} = line, predicate), do: Accessor.put_predicate(line, predicate)
  def defined(_line, _predicate), do: Check.bad(:line)

  @doc "`curve(line, type, [])`."
  @spec curve(t(), term()) :: {:ok, t()} | error
  def curve(line, type), do: curve(line, type, [])

  @doc """
  Sets the curve type (§5) and its options: `{:ok, line}`, or `{:error, faults}` for an
  unknown type (`{[], {:unknown, :curve, spelling}}`) or an option of the wrong type.
  """
  @spec curve(t(), term(), keyword()) :: {:ok, t()} | error
  def curve(%__MODULE__{} = line, type, opts) do
    with {:ok, type, opts} <- Curve.check(type, opts),
         do: {:ok, %{line | curve: type, curve_opts: opts}}
  end

  def curve(_line, _type, _opts), do: Check.bad(:line)

  @doc "As `curve/3`, the line itself, raising `Macaw.Draw.Error` with its faults."
  @spec curve!(t(), term(), keyword()) :: t()
  def curve!(line, type, opts \\ []) do
    case curve(line, type, opts) do
      {:ok, line} -> line
      {:error, faults} -> raise Macaw.Draw.Error, reason: faults
    end
  end

  @doc "The SVG path data of `generate_path/2`."
  @spec generate(t(), [term()]) :: String.t() | error
  def generate(line, data) do
    with %Path{} = path <- generate_path(line, data), do: Path.to_string(path)
  end

  @doc """
  The line's `Macaw.Draw.IR.Path`: one subpath per defined run of two or more points, each
  through the curve, in data order (§3).
  """
  @spec generate_path(t(), [term()]) :: Path.t() | error
  def generate_path(%__MODULE__{} = line, data) when is_list(data) do
    if plain?(line) and Runs.points?(data),
      do: commands([data], line),
      else: data |> Runs.split(line.defined, point(line.x, line.y)) |> commands(line)
  end

  def generate_path(%__MODULE__{}, _data), do: {:error, [{[], {:type, :list}}]}
  def generate_path(_line, _data), do: Check.bad(:line)

  @doc """
  The path of runs already read (§1.4): each run a list of `{x, y}` points drawn through
  the curve as its own subpath, in order, as `generate_path/2` draws a run of defined data.
  A point that is no pair of numbers is `{[1, run, i], {:type, :point}}`.
  """
  @spec runs_path(t(), [[{number(), number()}]]) :: Path.t() | error
  def runs_path(%__MODULE__{} = line, runs) do
    with :ok <- Runs.check(runs, &Runs.point?/1), do: commands(runs, line)
  end

  def runs_path(_line, _runs), do: Check.bad(:line)

  defp commands(runs, %__MODULE__{curve: type, curve_opts: opts}),
    do: Path.from_commands(Enum.flat_map(runs, &Curve.path(type, &1, opts).commands))

  # The default accessors and no predicate: pairs of numbers are read as they are.
  defp plain?(%__MODULE__{x: x, y: y, defined: nil}),
    do: x == (&Accessor.first/1) and y == (&Accessor.second/1)

  defp plain?(_line), do: false

  # A datum's `{x, y}`, or nil when either coordinate is no number. The default accessors
  # take a pair of numbers as it is.
  defp point(x, y) do
    general = fn d ->
      case {x.(d), y.(d)} do
        {px, py} = p when is_number(px) and is_number(py) -> p
        _undefined -> nil
      end
    end

    if x == (&Accessor.first/1) and y == (&Accessor.second/1) do
      fn
        {px, py} = p when is_number(px) and is_number(py) -> p
        d -> general.(d)
      end
    else
      general
    end
  end
end
