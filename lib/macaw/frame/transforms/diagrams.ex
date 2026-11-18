defmodule Macaw.Frame.Transforms.Diagrams do
  @moduledoc false
  # What the diagram steps share (spec/04 §5.2, §7.2): `layered`, `swimlanes`, `sequence`,
  # `gantt` and `radial` size each box from its label by the Frame's measurer
  # (`Macaw.Draw.Text.width/3`, the estimate by default), read another slot's table by naming it (a graph's
  # `nodes` or `edges`), center their drawing in the plot, and answer the ends and
  # bearings an `edge` layer draws its markers at, so no kind reads a path to place one.

  alias Macaw.Data.Operations.Option
  alias Macaw.Data.Table
  alias Macaw.Draw.IR.Path
  alias Macaw.Draw.Text
  alias Macaw.Layers.Names

  # A line's height as a share of the font size.
  @leading 1.2

  @doc false
  # The text options every diagram step reads.
  @spec text_options() :: [{String.t(), Option.t()}]
  def text_options do
    [
      {"font_size",
       %Option{type: :positive, default: 12, doc: "the labels' font size a box is sized for"}},
      {"padding",
       %Option{type: :number, default: 8, doc: "the space inside a box around its label"}}
    ]
  end

  @doc false
  # A label's lines: its text split at each line break, `[""]` for none.
  @spec lines(term()) :: [String.t()]
  def lines(nil), do: [""]
  def lines(text) when is_binary(text), do: String.split(text, "\n")
  def lines(text) when is_number(text) or is_atom(text), do: [to_string(text)]
  def lines(_text), do: [""]

  @doc false
  # A label's text as a string.
  @spec text(term()) :: String.t()
  def text(label), do: Enum.join(lines(label), "\n")

  @doc false
  # The box a label needs, `{width, height}`: its widest line and its lines' height with
  # `padding` around them, made square for a circle, widened for a diamond and a hexagon
  # and tallened for an actor's figure.
  @spec box(term(), term(), number(), number(), Macaw.Layers.Text.Measurer.t()) ::
          {float(), float()}
  def box(label, shape, font_size, padding, measure) do
    lines = lines(label)
    widest = lines |> Enum.map(&Text.width(&1, font_size, measure)) |> Enum.max(fn -> 0.0 end)
    w = max(widest + 2 * padding, 2 * font_size)
    h = length(lines) * font_size * @leading + 2 * padding

    case shape do
      "circle" -> {max(w, h) * 1.0, max(w, h) * 1.0}
      "diamond" -> {w * 1.5, h * 1.5}
      "hexagon" -> {w + h / 2, h * 1.0}
      "parallelogram" -> {w + h / 2, h * 1.0}
      "actor" -> {max(w, 3 * font_size) * 1.0, h + 3 * font_size}
      "cylinder" -> {w * 1.0, h + font_size}
      _box -> {w * 1.0, h * 1.0}
    end
  end

  @doc false
  # The box of an edge's label, `nil` without one.
  @spec label_box(term(), number(), number(), Macaw.Layers.Text.Measurer.t()) ::
          {float(), float()} | nil
  def label_box(label, _font_size, _padding, _measure) when label in [nil, ""], do: nil

  def label_box(label, font_size, padding, measure),
    do: box(label, nil, font_size, padding / 2, measure)

  @doc false
  # The resolved measurer a step sizes its boxes with: the Frame's, which the step's
  # context carries as `measurer` (macaw_layers#63), in the theme's font; the estimate
  # without one.
  @spec measure(map()) :: Macaw.Layers.Text.Measurer.t()
  def measure(context), do: Macaw.Frame.Text.measure(context, nil)

  @doc false
  # The table of a slot another step's option names, read from the context's `sources`:
  # `{:ok, table}`, or the fault at `key`.
  @spec source(String.t(), term(), map()) :: {:ok, Table.t()} | {:error, {String.t(), term()}}
  def source(key, name, context) do
    sources = Map.get(context, :sources) || %{}

    case Enum.find(sources, fn {slot, _source} -> Names.same?(slot, name) end) do
      {_slot, %Table{} = table} ->
        {:ok, table}

      {_slot, source} ->
        case Table.from(source) do
          {:ok, table} -> {:ok, table}
          {:error, _faults} -> {:error, {key, :not_a_table}}
        end

      nil ->
        {:error, {key, {:unknown, :source, Names.name(name)}}}
    end
  end

  @doc false
  # The offset that centers a drawing of `width` × `height` in the plot, `{0, 0}` along an
  # axis it does not fit.
  @spec centered({number(), number()}, number(), number()) :: {float(), float()}
  def centered({w, h}, width, height), do: {max(0.0, (w - width) / 2), max(0.0, (h - height) / 2)}

  @doc false
  # A path moved by `{dx, dy}`.
  @spec moved(term(), {number(), number()}) :: term()
  def moved(%Path{} = path, {dx, dy}) when dx == 0 and dy == 0, do: path
  def moved(%Path{} = path, {dx, dy}), do: Path.transform(path, {1, 0, 0, 1, dx, dy})
  def moved(other, _offset), do: other

  @doc false
  # A number moved by `d`, `nil` kept.
  @spec plus(term(), number()) :: term()
  def plus(n, d) when is_number(n), do: n + d
  def plus(other, _d), do: other

  @doc false
  # Where a path starts and its bearing there, out of the path (radians, 0 along +x, y
  # down): `{x, y, angle}`, or `{nil, nil, nil}` for a path of fewer than two points. A
  # tail marker sits there pointing back along the edge.
  @spec start(term()) :: {number() | nil, number() | nil, number() | nil}
  def start(%Path{commands: [{:M, x, y} | rest]}) do
    case next_point(rest, {x, y}) do
      {nx, ny} -> {x, y, :math.atan2(y - ny, x - nx)}
      nil -> {x, y, nil}
    end
  end

  def start(_path), do: {nil, nil, nil}

  @doc false
  # Where a path ends and its bearing into the end, as `start/1` answers its start.
  @spec finish(term()) :: {number() | nil, number() | nil, number() | nil}
  def finish(%Path{commands: commands}) when is_list(commands) and commands != [] do
    points = points(commands, {0, 0}, [])

    case Enum.reverse(points) do
      [{x, y}, {px, py} | _] -> {x, y, :math.atan2(y - py, x - px)}
      [{x, y}] -> {x, y, nil}
      [] -> {nil, nil, nil}
    end
  end

  def finish(_path), do: {nil, nil, nil}

  # The first point after the start a path heads for: a line's end or a curve's first
  # control point, skipping any that coincide with the start.
  defp next_point([], _from), do: nil

  defp next_point([command | rest], from) do
    case first_point(command, from) do
      nil -> next_point(rest, from)
      ^from -> next_point(rest, from)
      point -> point
    end
  end

  defp first_point({:L, x, y}, _from), do: {x, y}
  defp first_point({:H, x}, {_fx, fy}), do: {x, fy}
  defp first_point({:V, y}, {fx, _fy}), do: {fx, y}
  defp first_point({:C, x1, y1, _x2, _y2, _x, _y}, _from), do: {x1, y1}
  defp first_point({:Q, x1, y1, _x, _y}, _from), do: {x1, y1}
  defp first_point(_command, _from), do: nil

  @doc false
  # A path's points in order, a curve by its control points and end: what a midpoint and
  # an end's bearing are read from.
  @spec points(list(), {number(), number()}, list()) :: [{number(), number()}]
  def points([], _at, acc), do: Enum.reverse(acc)
  def points([{:M, x, y} | rest], _at, acc), do: points(rest, {x, y}, [{x, y} | acc])
  def points([{:L, x, y} | rest], _at, acc), do: points(rest, {x, y}, [{x, y} | acc])
  def points([{:H, x} | rest], {_x, y}, acc), do: points(rest, {x, y}, [{x, y} | acc])
  def points([{:V, y} | rest], {x, _y}, acc), do: points(rest, {x, y}, [{x, y} | acc])

  def points([{:C, x1, y1, x2, y2, x, y} | rest], from, acc),
    do: points(rest, {x, y}, Enum.reverse(cubic(from, {x1, y1}, {x2, y2}, {x, y})) ++ acc)

  def points([{:Q, x1, y1, x, y} | rest], from, acc),
    do: points(rest, {x, y}, Enum.reverse(quad(from, {x1, y1}, {x, y})) ++ acc)

  def points([_command | rest], at, acc), do: points(rest, at, acc)

  # A curve sampled at eight steps after its start.
  defp cubic({x0, y0}, {x1, y1}, {x2, y2}, {x3, y3}) do
    for k <- 1..8 do
      t = k / 8
      u = 1 - t

      {u * u * u * x0 + 3 * u * u * t * x1 + 3 * u * t * t * x2 + t * t * t * x3,
       u * u * u * y0 + 3 * u * u * t * y1 + 3 * u * t * t * y2 + t * t * t * y3}
    end
  end

  defp quad({x0, y0}, {x1, y1}, {x2, y2}) do
    for k <- 1..8 do
      t = k / 8
      u = 1 - t
      {u * u * x0 + 2 * u * t * x1 + t * t * x2, u * u * y0 + 2 * u * t * y1 + t * t * y2}
    end
  end

  @doc false
  # A value read as a string, `nil` kept, for a category column.
  @spec name(term()) :: String.t() | nil
  def name(nil), do: nil
  def name(value) when is_binary(value), do: value
  def name(value) when is_number(value) or is_atom(value), do: to_string(value)
  def name(_value), do: nil

  @doc false
  # The columns of an output: `fixed` (each `{name, type}`) when the input lacks the node's
  # own table, else the input's columns merged with `added`.
  @spec columns([{Table.name(), Table.type()}], [{String.t(), Table.type()}]) ::
          [{Table.name(), Table.type()}]
  def columns(base, added), do: Macaw.Frame.Transforms.merged(base, added)
end
