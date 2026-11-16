defmodule Macaw.Frame.Document.Coverage do
  @moduledoc """
  Coverage of a field's declared values (spec/02 §7.3, D-194): a mapping by a field — a
  layer's style stack holding `{:field, f}`, or a kind's own mapping named under `on` with
  its `cases` — is held to the field's declared `values` wherever the slot's schema
  declares them. Every value must name a style (the design's or the theme's palette) or a
  case, else `{:uncovered, f, missing}` at the layer's `style` or the kind's key, `missing`
  in declared order. A field with no declared values is not checked. Coverage is
  accessibility's too: a value with no style has no cue beyond hue (11 §7).

      iex> schema = Macaw.Data.Schema.new!(%{"health" => %{type: :category, values: ["good", "sick"]}})
      iex> design = %{slots: %{"s" => %{fields: ["health"]}},
      ...>   layers: [%{kind: "symbol", data: "s", style: [{:field, "health"}]}]}
      iex> Macaw.Frame.Document.Coverage.check(design, %{"s" => schema})
      {:error, [{[:layers, 0, :style], {:uncovered, "health", ["sick"]}}]}
  """

  alias Macaw.Data.Schema
  alias Macaw.Layers.Theme

  @doc """
  `:ok`, or every mapping that misses a declared value; `theme` the theme whose palette
  names are styles too (the default theme's when not given).
  """
  @spec check(term(), term(), term()) :: :ok | {:error, [Macaw.Layers.Fault.t(), ...]}
  def check(design, schemas, theme \\ Theme.default())

  def check(design, schemas, %Theme{} = theme) when is_map(design) and is_map(schemas) do
    styles = Map.keys(map(Map.get(design, :styles))) ++ Theme.style_names(theme)

    faults =
      for {%{} = layer, i} <- Enum.with_index(list(Map.get(design, :layers))),
          not is_struct(layer),
          %Schema{} = schema <- [Map.get(schemas, slot_of(Map.get(layer, :data)))],
          fault <- layer(layer, i, schema, styles),
          do: fault

    if faults == [], do: :ok, else: {:error, faults}
  end

  def check(_design, _schemas, _theme), do: {:error, [{[], {:type, :map}}]}

  defp layer(layer, i, schema, styles) do
    stack =
      for {:field, f} <- List.wrap(Map.get(layer, :style)),
          missing = missing(schema, f, styles),
          missing != [],
          do: {[:layers, i, :style], {:uncovered, f, missing}}

    choose =
      case {Map.get(layer, :on), Map.get(layer, :cases)} do
        {f, %{} = cases} when is_binary(f) ->
          case missing(schema, f, Enum.map(Map.keys(cases), &to_string/1)) do
            [] -> []
            missing -> [{[:layers, i, :on], {:uncovered, f, missing}}]
          end

        _none ->
          []
      end

    stack ++ choose
  end

  defp missing(schema, field, names) do
    case Schema.values(schema, field) do
      values when is_list(values) -> Enum.reject(values, &(to_string(&1) in names))
      _none -> []
    end
  end

  defp slot_of(slot) when is_binary(slot), do: slot
  defp slot_of(%{slot: slot}) when is_binary(slot), do: slot
  defp slot_of(_data), do: nil

  defp map(%{} = map) when not is_struct(map), do: map
  defp map(_other), do: %{}

  defp list(list) when is_list(list), do: list
  defp list(_other), do: []
end
