defmodule Macaw.Frame.Document.Validator.Motion do
  @moduledoc false
  # A style's motion parts (spec/02 §3.10–§3.12): a duration, a delay or a count of
  # iterations is never negative, `:negative`; a host's keyframes named by a string are
  # one CSS identifier, else `{:unsafe, :animation}`.

  alias Macaw.Layers.Untrusted

  @motion [:style_transition, :part_transition, :style_animation, :style_enter, :style_exit]

  @doc false
  @spec faults(atom(), map(), list()) :: [Macaw.Layers.Fault.t()]
  def faults(kind, map, path) when kind in @motion do
    negative =
      for key <- [:duration, :delay, :iterations],
          value <- [Map.get(map, key)],
          is_number(value) and value < 0,
          do: {path ++ [key], :negative}

    unsafe =
      case Map.get(map, :name) do
        name when is_binary(name) ->
          if Untrusted.identifier?(name), do: [], else: [{path ++ [:name], {:unsafe, :animation}}]

        _other ->
          []
      end

    negative ++ unsafe
  end

  def faults(_kind, _map, _path), do: []
end
