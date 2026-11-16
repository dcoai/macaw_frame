defmodule Macaw.Draw.Shape.Needle do
  @moduledoc """
  A gauge's or compass's pointer (spec/07 §16), copied from visualize's
  `Visualize.Shape.Needle`: one filled pointer per datum from the hub to its angle.

  `angle/2` is in the radial scale's domain units, radians without one; `length/2`,
  `inner_radius/2`, `width/2` and `tail/2` are pixel accessors; `hub/2` is the hub
  circle's radius, the width when `nil`; `cap/2` is `:point`, `:round` or `:flat`, read by
  spelling, another `{[], {:unknown, :cap, spelling}}`.

      iex> alias Macaw.Draw.Shape.Needle
      iex> Needle.generate(Needle.new(), [{0, 100}])
      ["M3,0L-3,0L0,-100Z"]

  With `a` the angle clockwise from 12 o'clock, `u = (sin a, −cos a)` the ray and
  `p = (cos a, sin a)` across it, each path runs from the base corner
  `(inner_radius − tail)·u + (width/2)·p`, to the other corner, then to the tip by its cap,
  and closes. A datum with a coordinate that is no number draws the empty path, so the
  list stays one path a datum.
  """

  alias Macaw.Draw.IR.Path
  alias Macaw.Draw.Scale.Check
  alias Macaw.Draw.Shape.{Accessor, Annotation}

  defstruct angle: nil,
            length: nil,
            scale: nil,
            inner_radius: 0,
            width: 6,
            tail: 0,
            hub: nil,
            cap: :point

  @caps [:point, :round, :flat]
  @cap_names Map.new(@caps, &{Atom.to_string(&1), &1})

  @type accessor :: (term() -> term()) | atom() | String.t() | number()
  @type cap :: :point | :round | :flat
  @type t :: %__MODULE__{
          angle: (term() -> term()) | nil,
          length: (term() -> term()) | nil,
          scale: struct() | nil,
          inner_radius: (term() -> term()) | number(),
          width: (term() -> term()) | number(),
          tail: (term() -> term()) | number(),
          hub: (term() -> term()) | nil,
          cap: cap()
        }
  @typedoc "A refusal: faults with their paths."
  @type error :: {:error, [Macaw.Layers.Fault.t()]}

  @doc "A needle reading tuple elements 0 and 1 as angle and length."
  @spec new() :: t()
  def new, do: %__MODULE__{angle: &Accessor.first/1, length: &Accessor.second/1}

  for {key, what} <- [
        angle: "angle, in the scale's domain units (radians without one),",
        length: "tip's radius, in pixels,",
        inner_radius: "pointer's start, in pixels (default `0`),",
        width: "base width, in pixels (default `6`),",
        tail: "length behind the hub, in pixels (default `0`),"
      ] do
    @doc "Sets the #{what} accessor: a function, a field, or a number."
    @spec unquote(key)(t(), accessor()) :: t() | error
    def unquote(key)(%__MODULE__{} = needle, accessor),
      do: Accessor.put(needle, unquote(key), accessor)

    def unquote(key)(_needle, _accessor), do: Check.bad(:needle)
  end

  @doc "Sets the hub circle's radius accessor; `nil` means the width."
  @spec hub(t(), accessor() | nil) :: t() | error
  def hub(%__MODULE__{} = needle, accessor), do: Accessor.put_or_clear(needle, :hub, accessor)
  def hub(_needle, _accessor), do: Check.bad(:needle)

  @doc "Sets the radial scale the angles map through; `nil` means radians."
  @spec scale(t(), struct() | nil) :: t() | error
  def scale(%__MODULE__{} = needle, scale), do: Annotation.put_scale(needle, scale)
  def scale(_needle, _scale), do: Check.bad(:needle)

  @doc "Sets the tip, `:point`, `:round` or `:flat` by spelling: `{:ok, needle}` or `{:error, faults}`."
  @spec cap(t(), term()) :: {:ok, t()} | error
  def cap(%__MODULE__{} = needle, cap) when cap in @caps, do: {:ok, %{needle | cap: cap}}

  def cap(%__MODULE__{} = needle, cap) when is_binary(cap) do
    case Map.fetch(@cap_names, cap) do
      {:ok, cap} -> {:ok, %{needle | cap: cap}}
      :error -> {:error, [{[], {:unknown, :cap, cap}}]}
    end
  end

  def cap(%__MODULE__{}, cap) when is_atom(cap),
    do: {:error, [{[], {:unknown, :cap, Atom.to_string(cap)}}]}

  def cap(%__MODULE__{}, cap), do: {:error, [{[], {:unknown, :cap, inspect(cap)}}]}
  def cap(_needle, _cap), do: Check.bad(:needle)

  @doc "As `cap/2`, the needle itself, raising `Macaw.Draw.Error` with its faults."
  @spec cap!(t(), term()) :: t()
  def cap!(needle, cap) do
    case cap(needle, cap) do
      {:ok, needle} -> needle
      {:error, faults} -> raise Macaw.Draw.Error, reason: faults
    end
  end

  @doc "The pointers as SVG path data, one per datum."
  @spec generate(t(), [term()]) :: [String.t()] | error
  def generate(needle, data) do
    with paths when is_list(paths) <- generate_path(needle, data),
         do: Enum.map(paths, &Path.to_string/1)
  end

  @doc "One `Macaw.Draw.IR.Path` pointer per datum, in data order."
  @spec generate_path(t(), [term()]) :: [Path.t()] | error
  def generate_path(%__MODULE__{} = needle, data) when is_list(data),
    do: Enum.map(data, &pointer(needle, &1))

  def generate_path(%__MODULE__{}, _data), do: {:error, [{[], {:type, :list}}]}
  def generate_path(_needle, _data), do: Check.bad(:needle)

  @doc "The hub circle about the origin for a datum, radius `hub` (the width when `nil`)."
  @spec hub_path(t(), term()) :: Path.t() | error
  def hub_path(%__MODULE__{} = needle, datum) do
    case Accessor.read(needle.hub || needle.width, datum) do
      r when is_number(r) ->
        Path.from_commands([
          {:M, crisp(-r), 0.0},
          {:A, r, r, 0, 1, 1, crisp(r), 0.0},
          {:A, r, r, 0, 1, 1, crisp(-r), 0.0},
          :Z
        ])

      nil ->
        Path.new()
    end
  end

  def hub_path(_needle, _datum), do: Check.bad(:needle)

  defp pointer(needle, d) do
    with a when is_number(a) <- Annotation.position(needle.scale, call(needle.angle, d)),
         length when is_number(length) <- Accessor.read(needle.length, d),
         inner when is_number(inner) <- Accessor.read(needle.inner_radius, d),
         width when is_number(width) <- Accessor.read(needle.width, d),
         tail when is_number(tail) <- Accessor.read(needle.tail, d) do
      Path.from_commands(commands(needle.cap, a, length, inner - tail, width / 2))
    else
      _undefined -> Path.new()
    end
  end

  defp call(fun, d) when is_function(fun, 1), do: fun.(d)
  defp call(value, _d), do: value

  defp commands(cap, a, length, base, half) do
    {ux, uy} = {:math.sin(a), -:math.cos(a)}
    {px, py} = {:math.cos(a), :math.sin(a)}

    at = fn along, across ->
      {crisp(along * ux + across * px), crisp(along * uy + across * py)}
    end

    {x0, y0} = at.(base, half)
    {x1, y1} = at.(base, -half)

    tip =
      case cap do
        :point ->
          {tx, ty} = at.(length, 0)
          [{:L, tx, ty}]

        :flat ->
          {fx0, fy0} = at.(length, -half)
          {fx1, fy1} = at.(length, half)
          [{:L, fx0, fy0}, {:L, fx1, fy1}]

        :round ->
          {fx0, fy0} = at.(length, -half)
          {fx1, fy1} = at.(length, half)
          [{:L, fx0, fy0}, {:A, half, half, 0, 0, 1, fx1, fy1}]
      end

    [{:M, x0, y0}, {:L, x1, y1}] ++ tip ++ [:Z]
  end

  # Six decimals, negative zero folded (visualize D-6), as every polar coordinate prints.
  defp crisp(x) do
    case Float.round(x * 1.0, 6) do
      r when r == 0 -> 0.0
      r -> r
    end
  end
end
