defmodule Macaw.Frame.ColorType do
  @moduledoc false
  # `:color` is the Frame's own type for a design's variables (#123, #127): a variable may
  # hold a color, a style's fill bound to a page's state. macaw_data holds no color
  # (dco-tek/macaw/macaw_data#446, #447), so its `Macaw.Data.Parameter` has no `:color`
  # type. A `:color` variable is handed to it as a `:term` one, which takes any value, and
  # each value is judged a color here, `{:type, :color}` at its path when it isn't; unlike
  # a `:term` variable, it binds to state.
  #
  # A color is a color value a theme reads (macaw_layers 04 §1.3): a literal, or a theme's
  # color or a transform of one, each name one a theme may hold. Never a string.

  alias Macaw.Data.Parameter
  alias Macaw.Layers.Color

  @doc false
  @spec color?(term()) :: boolean()
  def color?(term), do: Color.value?(term) and Enum.all?(names(term), &Color.name?/1)

  defp names({:color, name}), do: [name]
  defp names({:ramp, name, _t}), do: [name]
  defp names({:blend, colors}), do: Enum.flat_map(colors, &names/1)
  defp names({:contrast, c}), do: names(c)
  defp names({_op, c, _t}), do: names(c)
  defp names(_literal_or_slot), do: []

  @doc false
  # A declaration as macaw_data judges it: a `:color` one as `:term`.
  @spec to_data(term()) :: term()
  def to_data(%{type: :color} = declaration), do: %{declaration | type: :term}
  def to_data(declaration), do: declaration

  @doc false
  # `Parameter.check/1`, a `:color` declaration's default and values judged as colors.
  @spec check(map()) :: :ok | {:error, [{list(), term()}, ...]}
  def check(%{type: :color} = declaration) do
    data =
      case Parameter.check(to_data(declaration)) do
        :ok -> []
        {:error, faults} -> faults
      end

    default =
      case Map.get(declaration, :default) do
        nil -> []
        value -> if color?(value), do: [], else: [{[:default], {:type, :color}}]
      end

    values =
      case Map.get(declaration, :values) do
        [_ | _] = values when length(values) >= 0 ->
          for {v, i} <- Enum.with_index(values),
              not color?(v),
              do: {[:values, i], {:type, :color}}

        _other ->
          []
      end

    case Enum.sort_by(data ++ default ++ values, &elem(&1, 0)) do
      [] -> :ok
      faults -> {:error, faults}
    end
  end

  def check(declaration) do
    case Parameter.check(declaration) do
      :ok ->
        :ok

      # A type the Frame takes beside macaw_data's: `:color` is named among them, where
      # macaw_data listed it before it held no color.
      {:error, faults} ->
        {:error,
         Enum.map(faults, fn
           {[:type], {:enum, types}} -> {[:type], {:enum, with_color(types)}}
           fault -> fault
         end)}
    end
  end

  defp with_color(types) do
    {before, rest} = Enum.split_while(types, &(&1 != :point))
    before ++ [:color | rest]
  end

  @doc false
  # `Parameter.validate/2`, each `:color` declaration's given value judged as a color.
  @spec validate(map(), map()) :: {:ok, map()} | {:error, [{list(), term()}, ...]}
  def validate(declarations, given) when is_map(declarations) and is_map(given) do
    data = Map.new(declarations, fn {name, d} -> {name, to_data(d)} end)

    colors =
      for {name, %{type: :color} = d} <- declarations,
          {:ok, value} <- [Map.fetch(given, name)],
          not (value == nil and Map.get(d, :default, :none) == nil),
          not color?(value),
          do: {[name], {:type, :color}}

    case {Parameter.validate(data, given), colors} do
      {{:ok, values}, []} -> {:ok, values}
      {{:ok, _values}, colors} -> {:error, colors}
      {{:error, faults}, colors} -> {:error, Enum.sort_by(faults ++ colors, &elem(&1, 0))}
    end
  end

  def validate(declarations, given), do: Parameter.validate(declarations, given)
end
