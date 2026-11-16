defmodule Macaw.Draw.IR.Transform do
  @moduledoc """
  A node's transform (spec/10 §1.3), at the scope the axes use: a translation, written
  `translate(x,y)` by `to_string/1` with `Macaw.Draw.IR.Path.format_number/1`. The rest of
  the transforms join it with the scene (proposal #7).

      iex> Macaw.Draw.IR.Transform.translate(22.5, 0) |> Macaw.Draw.IR.Transform.to_string()
      "translate(22.5,0)"
  """

  alias Macaw.Draw.IR.Path
  alias Macaw.Draw.Scale.Check

  defstruct translate: {0, 0}

  @type t :: %__MODULE__{translate: {number(), number()}}
  @typedoc "A refusal: faults with their paths."
  @type error :: {:error, [Macaw.Layers.Fault.t()]}

  @doc "A translation by `(x, y)`."
  @spec translate(number(), number()) :: t() | error
  def translate(x, y) when is_number(x) and is_number(y), do: %__MODULE__{translate: {x, y}}
  def translate(x, y), do: Check.numbers([x, y])

  @doc "The SVG `transform` attribute's text."
  @spec to_string(t()) :: String.t() | error
  def to_string(%__MODULE__{translate: {x, y}}),
    do: "translate(#{Path.format_number(x)},#{Path.format_number(y)})"

  def to_string(_transform), do: Check.bad(:transform)
end
