defmodule Macaw.Draw.Scale.Behaviour do
  @moduledoc """
  The protocol every scale module implements, and `normalize/3` (spec/06 §2.3).

  `Macaw.Draw.Scale` dispatches each of these operations to the module the scale struct
  names (`scale.__struct__`). A module that declares this behavior and omits a callback
  fails to compile under `--warnings-as-errors`, which is what keeps the facade total: no
  scale reaches `Macaw.Draw.Scale.apply/2` without an `apply/2` of its own.

  Operations that do not apply to a scale kind are still defined and behave as identity
  (`nice/1`, `padding/2`, `clamp/2`), answer `nil` (`invert/2`) or answer `0`
  (`bandwidth/1`). The discretizing scales answer their thresholds from `ticks/2`.

  Every callback answers `{:error, faults}` for an argument of the wrong type (spec/06
  §1.2); a refusable setter answers `{:ok, scale}` or `{:error, faults}` for one of the
  right type, and a setter that cannot refuse answers the struct.
  """

  @typedoc "Any scale struct."
  @type scale :: struct()

  @typedoc "A refusal: faults with their paths."
  @type error :: {:error, [Macaw.Layers.Fault.t()]}

  @doc "Sets the input domain; the argument's shape is the module's own."
  @callback domain(scale, term()) :: {:ok, scale} | error | scale

  @doc "Sets the output range; the argument's shape is the module's own."
  @callback range(scale, term()) :: {:ok, scale} | error | scale

  @doc "Maps a domain value to a range value; total, `nil` for a value it cannot place."
  @callback apply(scale, term()) :: term() | nil

  @doc "Maps a range value back to the domain; `nil` where the scale is not invertible."
  @callback invert(scale, term()) :: term() | nil

  @doc "Representative domain values; `count` is a hint, never a guarantee (spec/06 §1.4)."
  @callback ticks(scale, number()) :: [term()] | error

  @doc "Extends the domain outward to round values; identity where that has no meaning."
  @callback nice(scale) :: scale | error

  @doc "Sets band padding; identity for every scale but `Band`."
  @callback padding(scale, number()) :: {:ok, scale} | error | scale

  @doc "The band width; `0` for every scale but `Band`."
  @callback bandwidth(scale) :: number() | error

  @doc "Enables or disables clamping; identity where the scale never extrapolates."
  @callback clamp(scale, boolean()) :: scale | error

  @doc """
  The position of `value` between `a` and `b` as a fraction, `0.5` when `a == b`.

  d3-scale's `normalize`: a collapsed domain maps every value to the middle of the range
  and a collapsed range inverts to the middle of the domain, instead of dividing by zero
  (visualize D-49). Every continuous scale's `apply/2` and `invert/2` compute it. A
  non-number in any position is a type fault at its path.

      iex> Macaw.Draw.Scale.Behaviour.normalize(5, 0, 10)
      0.5
      iex> Macaw.Draw.Scale.Behaviour.normalize(3, 7, 7)
      0.5
  """
  @spec normalize(number(), number(), number()) :: float() | error
  def normalize(value, a, b) when is_number(value) and is_number(a) and is_number(b) and a == b,
    do: 0.5

  def normalize(value, a, b) when is_number(value) and is_number(a) and is_number(b),
    do: (value - a) / (b - a)

  def normalize(value, a, b), do: Macaw.Draw.Scale.Check.numbers([value, a, b])
end
