defmodule Macaw.Frame.Test.Surface do
  @moduledoc """
  A test surface's standard state (spec/01 §5.1): `selection` and `window`, both starting
  `nil`, written by a component's events as the core's one rule writes them (macaw
  spec/03 §1.2, `Macaw.State.apply/2`): an event with a non-`nil` identity writes
  `selection`, from a component declaring `writes` of it; an event with no identity whose
  value is `nil` or a map writes `window`, from a component declaring it, `nil` clearing
  it and a map that is no window `{:type, :window}` at `[:state, "window"]`, the state
  unchanged.

  macaw's core is no dependency of this package, so the rule is restated here from its
  spec, the one place a test applies an event, until a test host of the core's exists.
  """

  alias Macaw.Component.{Declarations, State}
  alias Macaw.Data.Event

  @doc "A surface's standard state at its start."
  @spec new() :: %{String.t() => term()}
  def new, do: %{"selection" => nil, "window" => nil}

  @doc """
  The state after `event` from a component of `declarations`: `{:ok, state}`, or
  `{:error, faults}` for a window value of no window shape.
  """
  @spec apply(map(), Declarations.t(), Event.t()) :: {:ok, map()} | {:error, list()}
  def apply(state, %Declarations{writes: writes}, %Event{identity: identity, value: value}) do
    cond do
      identity != nil and Map.has_key?(writes, "selection") ->
        {:ok, Map.put(state, "selection", identity)}

      identity == nil and window_value?(value) and Map.has_key?(writes, "window") ->
        if State.conforms?(:window, value),
          do: {:ok, Map.put(state, "window", value)},
          else: {:error, [{[:state, "window"], {:type, :window}}]}

      true ->
        {:ok, state}
    end
  end

  defp window_value?(nil), do: true
  defp window_value?(%{} = value), do: not is_struct(value)
  defp window_value?(_value), do: false
end
