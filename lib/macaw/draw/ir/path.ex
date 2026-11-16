defmodule Macaw.Draw.IR.Path do
  @moduledoc """
  A path as data: a list of drawing commands and its SVG path string (spec/10 §1.2).

  This is the core the axes and the shapes need, copied from visualize's
  `Visualize.IR.Path`: the absolute moves, lines, cubic curves and arcs, closing,
  `from_commands/1` and `to_string/1`; the relative builders, `expand_smooth/1`,
  `absolute/1` and the transforms join it with the rest of the scene (proposal #7). A
  command is a tuple tagged with its SVG letter, absolute upper-case and relative
  lower-case: `{:M, x, y}`, `{:L, x, y}`, `{:H, x}`, `{:V, y}`,
  `{:C, x1, y1, x2, y2, x, y}`, `{:S, x2, y2, x, y}`, `{:Q, x1, y1, x, y}`, `{:T, x, y}`,
  `{:A, rx, ry, rotation, large_arc, sweep, x, y}` (and their lower-case forms) or `:Z`.
  `metadata` is the producer's and is never written.

      iex> alias Macaw.Draw.IR.Path
      iex> Path.new() |> Path.move_to(10, 20) |> Path.line_to(100, 200.5) |> Path.to_string()
      "M10,20L100,200.5"

  A coordinate that is no number is the fault `{[n], {:type, :number}}` at its position.
  """

  alias Macaw.Draw.Scale.Check

  defstruct commands: [], metadata: %{}

  @typedoc "One drawing command."
  @type command ::
          {:M, number(), number()}
          | {:L, number(), number()}
          | {:H, number()}
          | {:V, number()}
          | {:C, number(), number(), number(), number(), number(), number()}
          | {:A, number(), number(), number(), 0 | 1, 0 | 1, number(), number()}
          | tuple()
          | :Z

  @type t :: %__MODULE__{commands: [command()], metadata: map()}
  @typedoc "A refusal: faults with their paths."
  @type error :: {:error, [Macaw.Layers.Fault.t()]}

  @doc "An empty path."
  @spec new() :: t()
  def new, do: %__MODULE__{}

  @doc """
  A path of the commands given, in the order given (spec/10 §1.2; visualize spec/02 §2.2,
  #414): a producer drawing one command per datum collects its commands and makes the path
  once, so a path of n commands is built in work linear in n.

      iex> Macaw.Draw.IR.Path.from_commands([{:M, 0, 0}, {:L, 10, 5}]).commands
      [{:M, 0, 0}, {:L, 10, 5}]
  """
  @spec from_commands([command()]) :: t() | error
  def from_commands(commands) when is_list(commands), do: %__MODULE__{commands: commands}
  def from_commands(_commands), do: Check.bad(:list)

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

  @doc "A cubic Bézier curve through the controls `(x1, y1)` and `(x2, y2)` to `(x, y)`."
  @spec curve_to(t(), number(), number(), number(), number(), number(), number()) ::
          t() | error
  def curve_to(%__MODULE__{} = path, x1, y1, x2, y2, x, y)
      when is_number(x1) and is_number(y1) and is_number(x2) and is_number(y2) and
             is_number(x) and is_number(y),
      do: push(path, {:C, x1, y1, x2, y2, x, y})

  def curve_to(path, x1, y1, x2, y2, x, y),
    do:
      Check.types([
        {path, {:struct, __MODULE__, :path}}
        | Enum.map([x1, y1, x2, y2, x, y], &{&1, :number})
      ])

  @doc """
  An elliptical arc to `(x, y)`: radii `rx`, `ry`, the ellipse's rotation in degrees, and
  the `large_arc` and `sweep` flags, each `0` or `1`.
  """
  @spec arc_to(t(), number(), number(), number(), 0 | 1, 0 | 1, number(), number()) ::
          t() | error
  def arc_to(%__MODULE__{} = path, rx, ry, rotation, large_arc, sweep, x, y)
      when is_number(rx) and is_number(ry) and is_number(rotation) and large_arc in [0, 1] and
             sweep in [0, 1] and is_number(x) and is_number(y),
      do: push(path, {:A, rx, ry, rotation, large_arc, sweep, x, y})

  def arc_to(path, rx, ry, rotation, large_arc, sweep, x, y),
    do:
      Check.types([
        {path, {:struct, __MODULE__, :path}},
        {rx, :number},
        {ry, :number},
        {rotation, :number},
        {large_arc, :flag},
        {sweep, :flag},
        {x, :number},
        {y, :number}
      ])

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

  defp command({letter, x1, y1, x2, y2, x, y}) when letter in [:C, :c],
    do: [Atom.to_string(letter) | numbers([x1, y1, x2, y2, x, y])]

  defp command({letter, x2, y2, x, y}) when letter in [:S, :s, :Q, :q],
    do: [Atom.to_string(letter) | numbers([x2, y2, x, y])]

  defp command({letter, rx, ry, rot, large, sweep, x, y}) when letter in [:A, :a],
    do: [Atom.to_string(letter) | numbers([rx, ry, rot, large, sweep, x, y])]

  defp command({letter, x, y}) when letter in [:m, :l, :T, :t],
    do: [Atom.to_string(letter) | numbers([x, y])]

  defp command({letter, v}) when letter in [:h, :v],
    do: [Atom.to_string(letter), format_number(v)]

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

  defp numbers(values), do: values |> Enum.map(&format_number/1) |> Enum.intersperse(",")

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
