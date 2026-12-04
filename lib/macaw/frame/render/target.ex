defmodule Macaw.Frame.Render.Target do
  @moduledoc """
  The budget picks each layer's renderer (spec/10 §2.7), copied from visualize's
  `Visualize.Chart.Compiled` targets (its spec/14 §12.3) and `.Compiled.Regions`.

  `choose(layer, frame, mode)` picks a layer's target **when the frame compiles** (a
  document, binding, budget or size change), never per delivery, so a layer's DOM is
  stable through a stream (visualize D-66). It reads what compilation knows, never a
  delivered row:

  1. **Outside live mode every layer is `:svg`** (macaw_component 02 §3): socketless,
     neutral and print draw no canvas.
  2. **A text layer, a tile layer and a facet's layer are `:svg`**, whatever they say: the
     binary stream carries no text, tiles are the backdrop, a facet's panels are SVG. A
     layer is a text or tile layer when its kind draws on `:svg` alone (its `targets/0`).
  3. **A layer's own `render:`** (`:svg`, `:canvas`, `:binary`) is taken as given in live
     mode, the document's override.
  3a. **The Frame's `backend` setting** (spec/01 §2) comes next: `"svg"` keeps every
     other layer `:svg`, budget, scrolling and rate notwithstanding; `"canvas"` draws every
     data layer that can be drawn on a canvas there, `:binary` (a scrolling plot keeps its
     own target); `"auto"`, the default, leaves the rules below to decide.
  4. **A scrolling plot is `:incremental`**: a frame whose viewport is a relative window
     (`%{scale: s, span: n}`, spec/03 §6.3) over a `:linear` or `:time` x scale, every
     other scale its layers read fixed. Any other moving scale makes every tick a full
     redraw, so the layer is `:binary` instead.
  5. **Otherwise the budget decides.** A layer whose slot's budget (`Macaw.Frame.Budget`,
     the rows its pixel extent allows) exceeds the **ceiling** (1,000 drawn points by
     default, the Frame's `ceiling:` option) is `:binary`, one at or under it `:svg`; and
     **a high-rate layer is `:binary` whatever its budget**, one whose slot's schema
     declares a field's continuity under 1 second (macaw_data 01).

  Choosing from the budget, not the delivered count, is the change from visualize: the
  first live render already draws on the target the stream keeps, and a page never flips
  a layer from SVG to canvas when its data fills. `targets(value)` reports
  `[{layer, target, budget}]` in layer order.
  """

  alias Macaw.Frame.{Budget, Compiled, Value}

  @typedoc "A layer's target."
  @type target :: :svg | :canvas | :binary | :incremental

  @typedoc """
  What compilation knows of a layer's frame and slot: whether it is a `facet`, whether
  it `scrolls` (`:incremental` for a relative window over a linear or time x with every
  other scale fixed, `:binary` for one with another moving scale, `nil` for none), the
  slot's `budget`, the `ceiling`, whether its source is `high_rate`, and the Frame's
  `backend` setting.
  """
  @type frame :: %{
          optional(:facet) => boolean(),
          optional(:scrolls) => :incremental | :binary | nil,
          optional(:budget) => pos_integer() | nil,
          optional(:ceiling) => pos_integer(),
          optional(:high_rate) => boolean(),
          optional(:backend) => String.t() | nil
        }

  @overrides [:svg, :canvas, :binary]
  @default_ceiling 1000

  @doc """
  The target of `layer` (a compiled layer: its `render` and its kind's `module`) in
  `frame` (`t:frame/0`) and `mode`, by the five rules above. A term of another shape is
  `:svg`, the target every mode draws.

      iex> layer = %{render: :auto, module: nil}
      iex> Macaw.Frame.Render.Target.choose(layer, %{budget: 5_000}, :live)
      :binary
      iex> Macaw.Frame.Render.Target.choose(layer, %{budget: 5_000}, :print)
      :svg
  """
  @spec choose(map(), frame(), atom()) :: target()
  def choose(layer, frame, mode) when is_map(layer) and is_map(frame) do
    cond do
      mode != :live -> :svg
      svg_only?(layer) or Map.get(frame, :facet, false) -> :svg
      Map.get(layer, :render) in @overrides -> Map.fetch!(layer, :render)
      Map.get(frame, :backend) == "svg" -> :svg
      Map.get(frame, :scrolls) in [:incremental, :binary] -> Map.fetch!(frame, :scrolls)
      Map.get(frame, :backend) == "canvas" -> :binary
      Map.get(frame, :high_rate, false) -> :binary
      over?(Map.get(frame, :budget), Map.get(frame, :ceiling, @default_ceiling)) -> :binary
      true -> :svg
    end
  end

  def choose(_layer, _frame, _mode), do: :svg

  defp svg_only?(%{module: module}) when is_atom(module) and module != nil do
    Code.ensure_loaded?(module) and function_exported?(module, :targets, 0) and
      module.targets() == [:svg]
  end

  defp svg_only?(_layer), do: false

  defp over?(budget, ceiling) when is_integer(budget) and is_integer(ceiling),
    do: budget > ceiling

  defp over?(_budget, _ceiling), do: false

  @doc """
  Each layer's target and the budget it was chosen from, in layer order: `[{index,
  target, budget}]`. A value with no compiled document reports none.
  """
  @spec targets(Value.t()) :: [{non_neg_integer(), target(), pos_integer() | nil}]
  def targets(%Value{compiled: %Compiled{} = compiled, context: context} = value)
      when context != nil do
    ratio = Budget.ratio(context)
    budgets = budgets(compiled, ratio)
    backend = Map.get(value.settings || %{}, "backend")

    for layer <- compiled.layers do
      frame = compiled |> frame(layer, budgets, context) |> Map.put(:backend, backend)
      {layer.index, choose(layer, frame, context.mode), frame.budget}
    end
  end

  def targets(_value), do: []

  @doc """
  What compilation knows of `layer`'s frame (`t:frame/0`), its slot's budget read from
  `budgets` (`%{slot => rows}`) and its schema from the context.
  """
  @spec frame(Compiled.t(), map(), map(), map()) :: frame()
  def frame(%Compiled{} = compiled, layer, budgets, context) do
    model = Map.get(compiled.model, layer.frame, %{})
    node = Map.get(model, :node, %{})

    %{
      facet: Map.get(model, :name) == :facet or Map.get(node, :kind) == "facet",
      scrolls: scrolls(compiled, layer.frame, node),
      budget: Map.get(budgets, layer.slot),
      ceiling: Map.get(compiled.options, :ceiling, @default_ceiling),
      high_rate: high_rate?(Map.get(Map.get(context, :schemas) || %{}, layer.slot))
    }
  end

  defp budgets(compiled, ratio) do
    slots = for layer <- compiled.layers, is_binary(layer.slot), uniq: true, do: layer.slot

    if compiled.models == %{} or compiled.models == nil,
      do: %{},
      else: Map.new(slots, &{&1, Budget.of(compiled, &1, ratio)})
  end

  # A relative window over a linear or time scale: incremental when every other scale the
  # frame's layers read is fixed, binary when another moves.
  defp scrolls(compiled, frame, %{viewport: %{scale: scale, span: span}}) when is_number(span) do
    scales = Map.get(compiled.scales, frame, %{})
    name = to_string(scale)

    case Map.get(scales, name) do
      %{node: node} ->
        kind = Map.get(node, :kind)

        read =
          for layer <- compiled.layers,
              layer.frame == frame,
              {_channel, s} <- layer.scales,
              is_binary(s),
              s != name,
              uniq: true,
              do: s

        others_fixed? = Enum.all?(read, &match?(%{fixed: true}, Map.get(scales, &1)))

        if kind in [:linear, :time, "linear", "time"] and others_fixed?,
          do: :incremental,
          else: :binary

      nil ->
        nil
    end
  end

  defp scrolls(_compiled, _frame, _node), do: nil

  # A source of continuity under a second redraws more often than the DOM settles.
  defp high_rate?(%Macaw.Data.Schema{fields: fields}) when is_map(fields) do
    Enum.any?(fields, fn
      {_field, %{continuity: c}} when is_number(c) -> c < 1
      _other -> false
    end)
  end

  defp high_rate?(_schema), do: false
end
