defmodule Macaw.Draw.Shape.Area do
  @moduledoc """
  A closed area between two edges (spec/07 §4), copied from visualize's
  `Visualize.Shape.Area`.

  `new/0` reads `x` from tuple element 0, `y1` from element 1, and sets the baseline `y0`
  to the constant `0`:

      iex> alias Macaw.Draw.Shape.Area
      iex> Area.new() |> Area.generate([{0, 0}, {10, 5}])
      "M0,0L10,5L10,0L0,0Z"

  The effective accessors are `x0 || x`, `x1 || x`, `y0 || y` and `y1 || y`; `x/2` sets
  `x`, `x0` and `x1` together and `y/2` sets `y`, `y0` and `y1` together, so `y/2` after
  `new/0` makes the area zero-height. Each defined run of two or more points (§1.2) is one
  closed ring: the top edge `(x1, y1)` forward, a line to the bottom edge `(x0, y0)`
  reversed, both through the same curve, then `Z`.

  `runs_path/2` takes runs already read, each a list of `{{x1, y1}, {x0, y0}}` top and
  bottom pairs (§1.4), and `parts/3` cuts each run's ring in two along a boundary without
  changing its curve (visualize D-274).
  """

  alias Macaw.Draw.IR.Path
  alias Macaw.Draw.Scale.Check
  alias Macaw.Draw.Shape.{Accessor, Curve, Runs}

  defstruct x: nil,
            x0: nil,
            x1: nil,
            y: nil,
            y0: nil,
            y1: nil,
            defined: nil,
            curve: :linear,
            curve_opts: []

  @type accessor :: Macaw.Draw.Shape.Line.accessor()
  @type t :: %__MODULE__{
          x: (term() -> term()) | nil,
          x0: (term() -> term()) | nil,
          x1: (term() -> term()) | nil,
          y: (term() -> term()) | nil,
          y0: (term() -> term()) | nil,
          y1: (term() -> term()) | nil,
          defined: (term() -> term()) | nil,
          curve: Curve.curve_type(),
          curve_opts: keyword()
        }
  @typedoc "A run's points as `runs_path/2` takes them: `{{x1, y1}, {x0, y0}}`, top and bottom."
  @type pair :: {{number(), number()}, {number(), number()}}
  @typedoc "A refusal: faults with their paths."
  @type error :: {:error, [Macaw.Layers.Fault.t()]}

  @doc "An area with `x` from tuple element 0, `y1` from element 1 and the baseline `y0 = 0`."
  @spec new() :: t()
  def new, do: %__MODULE__{x: &Accessor.first/1, y0: &Accessor.zero/1, y1: &Accessor.second/1}

  @doc "Sets `x`, `x0` and `x1` together."
  @spec x(t(), accessor()) :: t() | error
  def x(%__MODULE__{} = area, accessor), do: both(area, [:x, :x0, :x1], accessor)
  def x(_area, _accessor), do: Check.bad(:area)

  @doc "Sets `y`, `y0` and `y1` together: the area is then zero-height."
  @spec y(t(), accessor()) :: t() | error
  def y(%__MODULE__{} = area, accessor), do: both(area, [:y, :y0, :y1], accessor)
  def y(_area, _accessor), do: Check.bad(:area)

  @doc "Sets the bottom edge's x accessor."
  @spec x0(t(), accessor()) :: t() | error
  def x0(%__MODULE__{} = area, accessor), do: Accessor.put(area, :x0, accessor)
  def x0(_area, _accessor), do: Check.bad(:area)

  @doc "Sets the top edge's x accessor."
  @spec x1(t(), accessor()) :: t() | error
  def x1(%__MODULE__{} = area, accessor), do: Accessor.put(area, :x1, accessor)
  def x1(_area, _accessor), do: Check.bad(:area)

  @doc "Sets the bottom edge's (the baseline's) y accessor."
  @spec y0(t(), accessor()) :: t() | error
  def y0(%__MODULE__{} = area, accessor), do: Accessor.put(area, :y0, accessor)
  def y0(_area, _accessor), do: Check.bad(:area)

  @doc "Sets the top edge's y accessor."
  @spec y1(t(), accessor()) :: t() | error
  def y1(%__MODULE__{} = area, accessor), do: Accessor.put(area, :y1, accessor)
  def y1(_area, _accessor), do: Check.bad(:area)

  @doc "Sets the `defined` predicate (§1.2), a 1-arity function; `nil` clears it."
  @spec defined(t(), (term() -> term()) | nil) :: t() | error
  def defined(%__MODULE__{} = area, predicate), do: Accessor.put_predicate(area, predicate)
  def defined(_area, _predicate), do: Check.bad(:area)

  @doc "`curve(area, type, [])`."
  @spec curve(t(), term()) :: {:ok, t()} | error
  def curve(area, type), do: curve(area, type, [])

  @doc """
  Sets the curve of both edges and its options: `{:ok, area}`, or `{:error, faults}` for
  an unknown type or an option of the wrong type (§5.1).
  """
  @spec curve(t(), term(), keyword()) :: {:ok, t()} | error
  def curve(%__MODULE__{} = area, type, opts) do
    with {:ok, type, opts} <- Curve.check(type, opts),
         do: {:ok, %{area | curve: type, curve_opts: opts}}
  end

  def curve(_area, _type, _opts), do: Check.bad(:area)

  @doc "As `curve/3`, the area itself, raising `Macaw.Draw.Error` with its faults."
  @spec curve!(t(), term(), keyword()) :: t()
  def curve!(area, type, opts \\ []) do
    case curve(area, type, opts) do
      {:ok, area} -> area
      {:error, faults} -> raise Macaw.Draw.Error, reason: faults
    end
  end

  @doc "The SVG path data of the closed area."
  @spec generate(t(), [term()]) :: String.t() | error
  def generate(area, data) do
    with %Path{} = path <- generate_path(area, data), do: Path.to_string(path)
  end

  @doc "The closed `Macaw.Draw.IR.Path`: one ring per defined run of two or more points."
  @spec generate_path(t(), [term()]) :: Path.t() | error
  def generate_path(%__MODULE__{} = area, data) when is_list(data) do
    if plain?(area) and Runs.points?(data) do
      %__MODULE__{curve: type, curve_opts: opts} = area
      top = Curve.path(type, data, opts).commands
      bottom = Curve.path(type, baseline(data, []), opts).commands
      Path.from_commands(ring(top, bottom))
    else
      data |> Runs.split(area.defined, pair(area)) |> rings(area)
    end
  end

  def generate_path(%__MODULE__{}, _data), do: {:error, [{[], {:type, :list}}]}
  def generate_path(_area, _data), do: Check.bad(:area)

  # `new/0`'s accessors and no predicate: pairs of numbers are the top edge as they are.
  defp plain?(%__MODULE__{x: x, x0: x0, x1: x1, y: nil, y0: y0, y1: y1, defined: nil}),
    do:
      x == (&Accessor.first/1) and x0 in [nil, x] and x1 in [nil, x] and
        y0 == (&Accessor.zero/1) and y1 == (&Accessor.second/1)

  defp plain?(_area), do: false

  # The baseline `y0 = 0` under each point, reversed: the bottom edge as it is drawn.
  defp baseline([{x, _y} | rest], acc), do: baseline(rest, [{x, 0} | acc])
  defp baseline([], acc), do: acc

  @doc """
  The path of runs already read (§1.4): each run a list of `{{x1, y1}, {x0, y0}}` pairs
  made one closed ring, in order, as `generate_path/2` makes a run of defined data.
  """
  @spec runs_path(t(), [[pair()]]) :: Path.t() | error
  def runs_path(%__MODULE__{} = area, runs) do
    with :ok <- Runs.check(runs, &Runs.pair?/1), do: rings(runs, area)
  end

  def runs_path(_area, _runs), do: Check.bad(:area)

  @doc """
  The rings of `runs_path/2` in two parts, `{settled, provisional}` (§4; visualize D-274).

  `cut` is a 1-arity function from one edge's commands to `{settled, provisional}` command
  lists. Each run's edges are generated whole, the top forward and the bottom reversed,
  then cut: both wholly provisional makes the run's ring provisional; both cut into two
  non-empty parts closes the settled heads into one ring and the provisional tails into
  another; anything else keeps the whole ring settled.
  """
  @spec parts(t(), [[pair()]], (list() -> {list(), list()})) :: {Path.t(), Path.t()} | error
  def parts(%__MODULE__{} = area, runs, cut) when is_function(cut, 1) do
    with :ok <- Runs.check(runs, &Runs.pair?/1) do
      {settled, provisional} =
        runs
        |> Enum.map(&part(area, &1, cut))
        |> Enum.unzip()

      {Path.from_commands(Enum.concat(settled)), Path.from_commands(Enum.concat(provisional))}
    end
  end

  def parts(%__MODULE__{}, _runs, _cut), do: {:error, [{[2], {:type, :function}}]}
  def parts(_area, _runs, _cut), do: Check.bad(:area)

  defp part(area, run, cut) do
    {top, bottom} = edges(area, run)

    case {cut.(top), cut.(bottom)} do
      {{[], [_ | _]}, {[], [_ | _]}} ->
        {[], ring(top, bottom)}

      {{[_ | _] = top_head, [_ | _] = top_tail}, {[_ | _] = low_head, [_ | _] = low_tail}} ->
        {ring(top_head, low_head), ring(top_tail, low_tail)}

      _whole ->
        {ring(top, bottom), []}
    end
  end

  defp rings(runs, area) do
    Path.from_commands(
      Enum.flat_map(runs, fn run ->
        {top, bottom} = edges(area, run)
        ring(top, bottom)
      end)
    )
  end

  # A run's two edges through the curve: the top forward, the bottom reversed.
  defp edges(area, run) do
    {tops, bottoms} = Enum.unzip(run)
    edges(area, tops, bottoms)
  end

  defp edges(%__MODULE__{curve: type, curve_opts: opts}, tops, bottoms),
    do:
      {Curve.path(type, tops, opts).commands,
       Curve.path(type, Enum.reverse(bottoms), opts).commands}

  # One closed ring (step 4): the top's commands, a line to the bottom's first point, the
  # bottom's commands without their `M`, `Z`. A run that draws nothing is no commands.
  defp ring([], _bottom), do: []
  defp ring(top, [{:M, x, y} | bottom]), do: top ++ [{:L, x, y} | bottom] ++ [:Z]
  defp ring(top, bottom), do: top ++ bottom ++ [:Z]

  # A datum's `{{x1, y1}, {x0, y0}}`, or nil when a coordinate is no number.
  defp pair(area) do
    x0 = area.x0 || area.x
    x1 = area.x1 || area.x
    y0 = area.y0 || area.y
    y1 = area.y1 || area.y
    fallback = fn _d -> nil end
    {x0, x1, y0, y1} = {x0 || fallback, x1 || fallback, y0 || fallback, y1 || fallback}

    fn d ->
      case {x1.(d), y1.(d), x0.(d), y0.(d)} do
        {a, b, c, e} when is_number(a) and is_number(b) and is_number(c) and is_number(e) ->
          {{a, b}, {c, e}}

        _undefined ->
          nil
      end
    end
  end

  defp both(area, keys, accessor) do
    case Accessor.normalize(accessor) do
      {:ok, fun} -> Enum.reduce(keys, area, &Map.put(&2, &1, fun))
      :error -> {:error, [{[], {:type, :accessor}}]}
    end
  end
end
