defmodule Macaw.Draw.IR.Path do
  @moduledoc """
  A path as data: a list of drawing commands and its SVG path string (spec/10 §1.2).

  This is the core the axes need, copied from visualize's `Visualize.IR.Path`: the absolute
  moves and lines, closing, and `to_string/1`; the curves, arcs, relative commands and
  transforms join it with the rest of the scene (proposal #7). A command is a tuple:
  `{:M, x, y}`, `{:L, x, y}`, `{:H, x}`, `{:V, y}`, the elliptical arc
  `{:A, rx, ry, rotation, large_arc, sweep, x, y}` (a geo path's point, spec/09 §4.2) or `:Z`.

      iex> alias Macaw.Draw.IR.Path
      iex> Path.new() |> Path.move_to(10, 20) |> Path.line_to(100, 200.5) |> Path.to_string()
      "M10,20L100,200.5"

  A coordinate that is no number is the fault `{[n], {:type, :number}}` at its position.
  """

  alias Macaw.Draw.Scale.Check

  defstruct commands: []

  @typedoc "One drawing command."
  @type command ::
          {:M, number(), number()}
          | {:L, number(), number()}
          | {:H, number()}
          | {:V, number()}
          | {:A, number(), number(), number(), 0 | 1, 0 | 1, number(), number()}
          | :Z

  @type t :: %__MODULE__{commands: [command()]}
  @typedoc "A refusal: faults with their paths."
  @type error :: {:error, [Macaw.Layers.Fault.t()]}

  @doc "An empty path."
  @spec new() :: t()
  def new, do: %__MODULE__{}

  @doc "Moves the pen to `(x, y)`."
  @spec move_to(t(), number(), number()) :: t() | error
  def move_to(%__MODULE__{} = path, x, y) when is_number(x) and is_number(y),
    do: push(path, {:M, x, y})

  def move_to(path, x, y),
    do: Check.types([{path, {:struct, __MODULE__, :path}}, {x, :number}, {y, :number}])

  @doc "A line to `(x, y)`."
  @spec line_to(t(), number(), number()) :: t() | error
  def line_to(%__MODULE__{} = path, x, y) when is_number(x) and is_number(y),
    do: push(path, {:L, x, y})

  def line_to(path, x, y),
    do: Check.types([{path, {:struct, __MODULE__, :path}}, {x, :number}, {y, :number}])

  @doc "A horizontal line to `x`."
  @spec horizontal_to(t(), number()) :: t() | error
  def horizontal_to(%__MODULE__{} = path, x) when is_number(x), do: push(path, {:H, x})

  def horizontal_to(path, x),
    do: Check.types([{path, {:struct, __MODULE__, :path}}, {x, :number}])

  @doc "A vertical line to `y`."
  @spec vertical_to(t(), number()) :: t() | error
  def vertical_to(%__MODULE__{} = path, y) when is_number(y), do: push(path, {:V, y})
  def vertical_to(path, y), do: Check.types([{path, {:struct, __MODULE__, :path}}, {y, :number}])

  @doc """
  An elliptical arc to `(x, y)` with radii `rx`, `ry`, the ellipse turned `rotation`
  degrees, and the SVG `large_arc` and `sweep` flags, each 0 or 1 (visualize's
  `Visualize.IR.Path.arc_to/8`).
  """
  @spec arc_to(t(), number(), number(), number(), 0 | 1, 0 | 1, number(), number()) ::
          t() | error
  def arc_to(%__MODULE__{} = path, rx, ry, rotation, large_arc, sweep, x, y)
      when is_number(rx) and is_number(ry) and is_number(rotation) and large_arc in [0, 1] and
             sweep in [0, 1] and is_number(x) and is_number(y),
      do: push(path, {:A, rx, ry, rotation, large_arc, sweep, x, y})

  def arc_to(path, rx, ry, rotation, large_arc, sweep, x, y) do
    checks = [
      {is_struct(path, __MODULE__), :path},
      {is_number(rx), :number},
      {is_number(ry), :number},
      {is_number(rotation), :number},
      {large_arc in [0, 1], :flag},
      {sweep in [0, 1], :flag},
      {is_number(x), :number},
      {is_number(y), :number}
    ]

    faults =
      for {{false, type}, i} <- Enum.with_index(checks),
          do: {if(i == 0, do: [], else: [i]), {:type, type}}

    {:error, faults}
  end

  @doc "Closes the current subpath."
  @spec close(t()) :: t() | error
  def close(%__MODULE__{} = path), do: push(path, :Z)
  def close(_path), do: Check.bad(:path)

  @doc """
  The SVG path data, every number written by `format_number/1`, in work linear in the
  commands (spec/10 §1.2).
  """
  @spec to_string(t()) :: String.t() | error
  def to_string(%__MODULE__{commands: commands}) when is_list(commands),
    do: commands |> Enum.map(&command/1) |> IO.iodata_to_binary()

  def to_string(_path), do: Check.bad(:path)

  defp command({:M, x, y}), do: ["M", format_number(x), ",", format_number(y)]
  defp command({:L, x, y}), do: ["L", format_number(x), ",", format_number(y)]
  defp command({:H, x}), do: ["H", format_number(x)]
  defp command({:V, y}), do: ["V", format_number(y)]

  defp command({:A, rx, ry, rotation, large, sweep, x, y}) do
    [
      "A",
      format_number(rx),
      ",",
      format_number(ry),
      ",",
      format_number(rotation),
      ",",
      format_number(large),
      ",",
      format_number(sweep),
      ",",
      format_number(x),
      ",",
      format_number(y)
    ]
  end

  defp command(:Z), do: "Z"
  defp command(_other), do: []

  @doc """
  The number formatter every serializer shares (visualize D-12, D-32): an integer verbatim;
  a float with at most four decimals, trailing zeros and point trimmed, never in exponent
  notation, and never `-0`. A term that is no number is written by `Kernel.to_string/1`
  where it can be, else inspected.

      iex> Macaw.Draw.IR.Path.format_number(1.5)
      "1.5"
      iex> Macaw.Draw.IR.Path.format_number(1.0e20)
      "100000000000000000000"
      iex> Macaw.Draw.IR.Path.format_number(-0.00001)
      "0"
  """
  @spec format_number(term()) :: String.t()
  def format_number(n) when is_integer(n), do: Integer.to_string(n)

  def format_number(n) when is_float(n) do
    rounded = Float.round(n, 4)
    whole = trunc(rounded)

    if rounded == whole,
      do: Integer.to_string(whole),
      else: rounded |> :erlang.float_to_binary(decimals: 4) |> trim_zeros()
  end

  def format_number(other) when is_binary(other), do: other
  def format_number(other) when is_atom(other), do: Atom.to_string(other)
  def format_number(other), do: inspect(other)

  defp trim_zeros(text) do
    case byte_size(text) - 1 do
      last when binary_part(text, last, 1) == "0" -> trim_zeros(binary_part(text, 0, last))
      _last -> text
    end
  end

  defp push(%__MODULE__{commands: commands} = path, command) when is_list(commands),
    do: %{path | commands: commands ++ [command]}

  defp push(path, command), do: %{path | commands: [command]}
end
