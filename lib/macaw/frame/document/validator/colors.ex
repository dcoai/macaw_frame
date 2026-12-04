defmodule Macaw.Frame.Document.Validator.Colors do
  @moduledoc false
  # A color position's value (spec/02 §1.4 `:color`, §1.6, §3.2): `:none`; a typed color
  # of macaw_layers 04 §1.3 (`{:color, name}`, `{:series, i}`, `{:ramp, name, t}`, a
  # transform, the contrast ink) whose names the theme's tables hold; a literal
  # `%Macaw.Layers.Color{}` only under the `:open` profile, else `{:literal_color, value}`.

  alias Macaw.Layers.{Color, Theme, Var}
  alias Macaw.Layers.Color.Typed

  @unary [:intensity, :alpha, :lighten, :darken, :saturate]

  @doc false
  @spec check(term(), list(), map()) :: [Macaw.Base.Fault.t()]
  def check(:none, _path, _ctx), do: []
  def check(%Var{}, _path, _ctx), do: []

  def check(%Color{} = literal, path, %{profile: profile}) do
    cond do
      not Color.literal?(literal) -> [{path, {:type, :color}}]
      profile == :open -> []
      true -> [{path, {:literal_color, literal}}]
    end
  end

  def check({:color, name}, path, ctx) when is_binary(name) and name != "" do
    cond do
      not ctx.refs? -> []
      Map.get(ctx, :colors?, true) -> declared(name, path, ctx)
      Color.name?(name) -> []
      true -> [{path, {:type, :color}}]
    end
  end

  def check({:series, i}, _path, _ctx) when is_integer(i) and i >= 1, do: []

  def check({:ramp, name, t}, path, ctx)
      when is_binary(name) and is_number(t) and t >= 0 and t <= 1,
      do: ramp(name, path, ctx)

  def check({:contrast, :under}, _path, _ctx), do: []
  def check({:contrast, c}, path, ctx), do: check(c, path, ctx)

  def check({op, c, t}, path, ctx) when op in @unary and is_number(t) and t >= 0 and t <= 1,
    do: check(c, path, ctx)

  def check({:shade, c, n}, path, ctx) when is_number(n) and n >= 0 and n <= 1000,
    do: check(c, path, ctx)

  def check({:blend, [_ | _] = list}, path, ctx), do: Enum.flat_map(list, &check(&1, path, ctx))

  def check(value, path, _ctx) do
    if Typed.value?(value), do: [], else: [{path, {:type, :color}}]
  end

  defp declared(name, path, ctx) do
    if Theme.color_name?(ctx.theme, name),
      do: [],
      else: [{path, {:undeclared, :color, name}}]
  end

  @doc false
  # A ramp the theme has (§1.4 `:ramp`, §4.3).
  @spec ramp(String.t(), list(), map()) :: [Macaw.Base.Fault.t()]
  def ramp(name, path, ctx) do
    if not ctx.refs? or Map.has_key?(ctx.theme.ramps, name),
      do: [],
      else: [{path, {:undeclared, :ramp, name}}]
  end
end
