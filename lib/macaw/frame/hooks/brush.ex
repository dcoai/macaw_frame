defmodule Macaw.Frame.Hooks.Brush do
  @moduledoc """
  The brush's selection helpers (spec/10 §7.5), visualize's `Visualize.Hooks.Brush`
  `selection_to_domain/2`: `FrameBrush` emits `"brush"` with a window in domain units it
  worked out in the browser; `window(selection, frame)` is the server's inverse, a pixel
  selection of the frame's plot (`%{x0, x1}`, and `%{y0, y1}` for a `y` or `xy` brush) read
  back through the frame's continuous scales, `{:ok, %{"from" => lo, "to" => hi}}` with
  `lo ≤ hi` (and `"y_from"`, `"y_to"` for the y edges), or `{:error, :no_scale}` for a
  frame with no continuous scale on the brushed axis. visualize raised on a missing
  scale.
  """

  alias Macaw.Draw.Scale
  alias Macaw.Frame.Coordinates.Model

  @continuous [Scale.Linear, Scale.Log, Scale.Power, Scale.Symlog, Scale.Time, Scale.Radial]

  @doc "The window a pixel selection of `frame`'s plot stands for."
  @spec window(map(), Model.t()) :: {:ok, map()} | {:error, :no_scale | [Macaw.Layers.Fault.t()]}
  def window(selection, %Model{scales: scales}) when is_map(selection) do
    axes =
      for {p0, p1, name, from, to} <- [
            {:x0, :x1, "x", "from", "to"},
            {:y0, :y1, "y", "y_from", "y_to"}
          ],
          a = edge(selection, p0),
          b = edge(selection, p1),
          a != nil and b != nil,
          do: {a, b, Map.get(scales || %{}, name), from, to}

    cond do
      axes == [] ->
        {:error, [{[], {:missing, :x0}}]}

      Enum.any?(axes, fn {_a, _b, scale, _f, _t} -> not continuous?(scale) end) ->
        {:error, :no_scale}

      true ->
        {:ok,
         Enum.reduce(axes, %{}, fn {a, b, scale, from, to}, acc ->
           [lo, hi] = Enum.sort_by([Scale.invert(scale, a), Scale.invert(scale, b)], &order/1)
           Map.merge(acc, %{from => lo, to => hi})
         end)}
    end
  end

  def window(selection, frame) do
    {:error,
     for(
       {false, at, type} <- [
         {is_map(selection), [], :map},
         {is_struct(frame, Model), [1], :model}
       ],
       do: {at, {:type, type}}
     )}
  end

  defp edge(selection, key) do
    case Map.get(selection, key, Map.get(selection, Atom.to_string(key))) do
      n when is_number(n) -> n
      _none -> nil
    end
  end

  defp continuous?(scale), do: is_struct(scale) and scale.__struct__ in @continuous

  defp order(%DateTime{} = t), do: DateTime.to_unix(t, :microsecond)
  defp order(n) when is_number(n), do: n
  defp order(_other), do: 0
end
