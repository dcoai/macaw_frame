defmodule Macaw.Frame.Document.Validator.Generators do
  @moduledoc false
  # Where a generator call may stand (spec/02 §3.13): in a style stack, and in a solid
  # paint's or an effect's `color`. Anywhere else it is that position's type fault: under
  # `defs` and in a defaults node a paint's or an effect's generator color is
  # `{:type, :color}`, and a gradient's stops, a theme and a scale's range refuse one by
  # their own types.
  #
  # Checking a call's name and arity against the registry the read is given is
  # `Macaw.Draw.Generators.check/2`'s (spec/07 §25), wired with proposal #4; until then a
  # name is a string and is not looked up.

  @colored [:paint, :stroke, :effect]

  @doc false
  @spec faults(atom(), map(), list(), map()) :: [Macaw.Layers.Fault.t()]
  def faults(kind, %{color: {:generate, _name, _args}}, path, %{no_generators: true})
      when kind in @colored,
      do: [{path ++ [:color], {:type, :color}}]

  def faults(_kind, _map, _path, _ctx), do: []
end
