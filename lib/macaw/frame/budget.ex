defmodule Macaw.Frame.Budget do
  @moduledoc """
  The Frame's `budget/3` and `budget/4` (spec/05 §2): each slot's rows from the pixels its
  layers are drawn in, copied from visualize's `Visualize.Board.Budget.slot/5` (its
  `feeds/5` and `slots/6`, a board's pooling, are the host's here and not carried over).

  - **The layers that read the slot** are those whose data names it, as the slot itself
    or as a source of their steps (a graph's `nodes`), each drawn in its frame; a layer's
    plot width `w` is its frame's plot at the given size, read from the compiled
    document's frames without drawing, rounded up to whole pixels and at least 1 (§2.1).
  - **Each layer needs rows by its kind** at `w`, its kind's budget hint
    (`Macaw.Frame.Layer.Budget`, §2.2), and **the slot's budget is the largest need**.
  - **A slot no layer reads by rows, or one a layer reads whole** (a sum, a bin, a stack,
    a layout) is `nil`, which the host reads at its ceiling.
  - **A document's own `budget` wins** (§2.3): `n` rows for every slot, `{:per_px, k}`
    `ceil(k × w)` over the widest plot of the slot's layers, at least 1. The host's
    ceiling still clamps both (§2.4): that is the host's, never the Frame's.
  - **Device pixels** (§2.5): `budget/4` is handed the instance's context, and `w` is the
    plot width times `context.ratio`, rounded up, so a line in a 500-pixel plot on a 2×
    display asks `4 × 1000` rows. macaw_component 0.12 carries the ratio
    (`Macaw.Frame.Contract`), so §2.5's fallback is the host's alone: a host calling
    `budget/3` reads ratio 1, CSS pixels.

  It reads the bindable parameters' and variables' current values in the settings, so a
  margin a variable gives is read at its value (§2.1). It compiles the document's frames
  and layers and applies nothing to data; its cost is pinned by
  `test/macaw/frame/data_budget_test.exs`.
  """

  alias Macaw.Component.Context
  alias Macaw.Frame.{Compiled, Layer, Slots, Value}
  alias Macaw.Frame.Layer.Budget, as: Hint

  @doc """
  The rows the Frame asks for `slot` at `size`, in CSS pixels (spec/05 §2.1): a positive
  integer, or `nil` for a slot read at the host's ceiling. Settings whose document does
  not compile, and a slot the document does not declare, answer `nil`.
  """
  @spec budget(term(), term(), term(), map()) :: pos_integer() | nil
  def budget(slot, settings, size, registry), do: budget(slot, settings, size, 1, registry)

  @doc """
  The rows the Frame asks for `slot` at `size` in `context` (spec/05 §2.1, §2.5): as
  `budget/4`, every plot width counted in device pixels by `context.ratio`. A number in
  place of the context is the ratio itself.
  """
  @spec budget(term(), term(), term(), Context.t() | number(), map()) :: pos_integer() | nil
  def budget(slot, settings, size, context_or_ratio, registry) do
    case compiled(settings, size, registry) do
      {:ok, compiled} when is_binary(slot) -> of(compiled, slot, ratio(context_or_ratio))
      _other -> nil
    end
  end

  @doc false
  # The settings' document compiled at `size` in the default theme, the frames and layers
  # the budget, the order and the reducer read: `{:ok, compiled}` or `:error`.
  @spec compiled(term(), term(), map()) :: {:ok, Compiled.t()} | :error
  def compiled(%{} = settings, {w, h} = size, registry)
      when is_number(w) and is_number(h) and w > 0 and h > 0 and is_map(registry) do
    context = %{
      theme: Macaw.Layers.Theme.default(),
      size: size,
      schemas: %{},
      preferences: %{},
      motion: :full
    }

    case Value.compile(settings, context, registry) do
      {:ok, compiled, _document} -> {:ok, compiled}
      {:error, _faults} -> :error
    end
  end

  def compiled(_settings, _size, _registry), do: :error

  @doc false
  # The pixel ratio a context or a number gives, `1` for anything else.
  @spec ratio(term()) :: number()
  def ratio(%Context{ratio: ratio}) when is_number(ratio) and ratio > 0, do: ratio
  def ratio(ratio) when is_number(ratio) and ratio > 0, do: ratio
  def ratio(_other), do: 1

  @doc false
  # The checked layers reading `slot`, each with its plot width in device pixels.
  @spec readers(Compiled.t(), String.t(), number()) :: [{map(), pos_integer()}]
  def readers(%Compiled{} = compiled, slot, ratio) do
    for layer <- compiled.layers,
        slot in Slots.read_by(layer),
        model = Map.get(compiled.models, layer.frame),
        model != nil,
        {:ok, checked} <- [Layer.checked(layer.node, kind: layer.module, theme: compiled.theme)],
        do: {checked, max(ceil(model.plot.width * ratio), 1)}
  end

  # A layer's need: its hint, or `:whole` for one passing its rows through a step that
  # needs every row; a triangulating step is whole below its cap and asks the cap
  # (spec/04 §1.10, spec/05 §2.2).
  defp need(checked, budget, :whole) do
    if Hint.triangulates?(checked) and is_integer(budget), do: budget, else: :whole
  end

  defp need(_checked, budget, _reducer), do: budget

  @doc false
  # The budget of `slot` in a compiled document at `ratio`: `budget/5` without compiling.
  @spec of(Compiled.t(), String.t(), number()) :: pos_integer() | nil
  def of(compiled, slot, ratio) do
    declared = Map.get(compiled.design, :budget)

    case {readers(compiled, slot, ratio), declared} do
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
              do: need(checked, budget, reducer)

        cond do
          :whole in needs -> nil
          Enum.all?(needs, &is_nil/1) -> nil
          true -> needs |> Enum.reject(&is_nil/1) |> Enum.max()
        end
    end
  end
end
