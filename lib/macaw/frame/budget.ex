defmodule Macaw.Frame.Budget do
  @moduledoc """
  The Frame's `budget/3` (spec/05 §2): each slot's rows from the pixels its layers are
  drawn in, copied from visualize's `Visualize.Board.Budget.slot/5`.

  - **The layers that read the slot** are those whose data names it, each drawn in its
    frame; a layer's plot width `w` is its frame's plot at the given size, rounded up to
    whole pixels and at least 1 (§2.1).
  - **Each layer needs rows by its kind** at `w`, its kind's budget hint
    (`Macaw.Frame.Layer.Budget`, §2.2), and **the slot's budget is the largest need**.
  - **A slot no layer reads by rows, or one a layer reads whole** (a sum, a bin, a stack,
    a layout) is `nil`, which the host reads at its ceiling.
  - **A document's own `budget` wins** (§2.3): `n` rows for every slot, `{:per_px, k}`
    `ceil(k × w)` over the widest plot of the slot's layers, at least 1.
  - **Resolution 1** (§2.5): the size is CSS pixels, so a 2× display reads at the CSS
    width until a component reads the context's ratio (`budget/5`).

  It reads the bindable parameters' and variables' current values in the settings, so a
  margin a variable gives is read at its value.
  """

  alias Macaw.Frame.{Layer, Value}
  alias Macaw.Frame.Layer.Budget, as: Hint

  @doc """
  The rows the Frame asks for `slot` at `size` (spec/05 §2.1): a positive integer, or
  `nil` for a slot read at the host's ceiling. Settings whose document does not compile,
  and a slot the document does not declare, answer `nil`.
  """
  @spec budget(term(), term(), term(), map(), number()) :: pos_integer() | nil
  def budget(slot, settings, size, registry, ratio \\ 1)

  def budget(slot, %{} = settings, {w, h} = size, registry, ratio)
      when is_binary(slot) and is_number(w) and is_number(h) and w > 0 and h > 0 and
             is_number(ratio) and ratio > 0 do
    context = %{
      theme: Macaw.Layers.Theme.default(),
      size: size,
      schemas: %{},
      preferences: %{},
      motion: :full
    }

    case Value.compile(settings, context, registry) do
      {:ok, compiled, _document} -> of(compiled, slot, ratio)
      {:error, _faults} -> nil
    end
  end

  def budget(_slot, _settings, _size, _registry, _ratio), do: nil

  defp of(compiled, slot, ratio) do
    declared = Map.get(compiled.design, :budget)

    readers =
      for layer <- compiled.layers,
          layer.slot == slot,
          model = Map.get(compiled.models, layer.frame),
          model != nil,
          {:ok, checked} <- [Layer.checked(layer.node, kind: layer.module, theme: compiled.theme)],
          do: {checked, max(ceil(model.plot.width * ratio), 1)}

    case {readers, declared} do
      {[], _declared} ->
        nil

      {_readers, n} when is_integer(n) and n > 0 ->
        n

      {readers, {:per_px, k}} when is_number(k) and k > 0 ->
        widest = readers |> Enum.map(&elem(&1, 1)) |> Enum.max()
        max(ceil(k * widest), 1)

      {readers, _derived} ->
        needs =
          for {checked, w} <- readers,
              %{budget: budget, reducer: reducer} = Hint.slot([checked], w),
              do: if(reducer == :whole, do: :whole, else: budget)

        cond do
          :whole in needs -> nil
          Enum.all?(needs, &is_nil/1) -> nil
          true -> needs |> Enum.reject(&is_nil/1) |> Enum.max()
        end
    end
  end
end
