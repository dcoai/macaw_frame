defmodule Macaw.Frame.Document.Validator.Units do
  @moduledoc false
  # Sizes in units (spec/02 §3.9): a `pct` has a box only at a font size, a text offset
  # and a marker size, so at a stroke width, an effect's radius or offset, a dash member or
  # a hatch's sizes it is `{:no_box, key}`; an opacity takes no unit, `{:no_unit, key}`.

  @no_box %{
    stroke: [:width, :dash],
    effect: [:radius, :offset],
    paint: [:spacing, :width]
  }
  @opacities %{
    style: [:opacity],
    defaults: [:opacity],
    kind_defaults: [:opacity],
    paint: [:opacity],
    stroke: [:opacity],
    stop: [:opacity]
  }

  @doc false
  @spec faults(atom(), map(), list()) :: [Macaw.Layers.Fault.t()]
  def faults(kind, map, path) do
    boxless =
      for key <- Map.get(@no_box, kind, []),
          {value, at} <- members(Map.get(map, key), path ++ [key]),
          match?({_n, :pct}, value),
          do: {at, {:no_box, key}}

    unitless =
      for key <- Map.get(@opacities, kind, []),
          match?({n, unit} when is_number(n) and is_atom(unit), Map.get(map, key)),
          do: {path ++ [key], {:no_unit, key}}

    boxless ++ unitless
  end

  defp members(list, path) when is_list(list),
    do: list |> Enum.with_index() |> Enum.map(fn {v, i} -> {v, path ++ [i]} end)

  defp members(value, path), do: [{value, path}]
end
