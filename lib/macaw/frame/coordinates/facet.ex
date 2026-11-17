defmodule Macaw.Frame.Coordinates.Facet do
  @moduledoc """
  The facet model (spec/03 §10): small multiples by a field, over any registered model.

  - **What it owns** (§10.1): `facet`, a node of `by` (a role every faceted slot binds),
    `columns` (at least 1, `nil` for one row) and `model` (the inner model's name,
    `"cartesian"` by default; a facet of a facet is `{:invalid_for, :facet}`).
  - **Panels** (§10.2): the distinct values of `by` over the layers' rows in order of
    first appearance, one panel with nothing delivered; they tile the plot in `columns`
    columns, each `w / columns` by `h / rows`. The inner model realizes once over the
    panel plot and **every layer's rows**, so every inferring scale's domain is shared and
    every panel is drawn to the same axes (a geographic inner model fits all panels'
    points once). Each panel is a group `class="mw-panel"` translated to its cell holding
    the inner model's grid, layers and axes, and its value at its top-left in the `label`
    style, by its declared name where the schema has one. The legend and the frame's
    labels are drawn once over the whole plot.
  - **Hit-testing, writes and summary** (§10.3): a point resolves to its panel by cell,
    then to the inner model at the panel's origin; writes and local keys are the inner
    model's, shared by every panel; the summary says "small multiples of" the inner kind.

  Copied from visualize's `Visualize.Chart.Frame` (`:facet`, `panels/4`), over any model.
  """

  @behaviour Macaw.Frame.Coordinates

  alias Macaw.Data.Operations.Option
  alias Macaw.Draw.IR.{Element, Transform}
  alias Macaw.Frame.{Clip, Coordinates, Furniture, Labels, Scales}
  alias Macaw.Frame.Furniture.Legend
  alias Macaw.Frame.Coordinates.{Common, Model}
  alias Macaw.Layers.Names

  @margin %{top: 20, right: 20, bottom: 30, left: 40}
  @zero %{top: 0, right: 0, bottom: 0, left: 0}

  @impl true
  def name, do: :facet

  @impl true
  def keys,
    do: [{"facet", %Option{type: :term, required: true, doc: "by, columns and the inner model"}}]

  @impl true
  def validate(frame, context) when is_map(frame) and is_map(context) do
    path = Map.get(context, :path, [])

    case Map.get(frame, :facet) do
      %{} = node when not is_struct(node) ->
        columns =
          case Map.get(node, :columns) do
            nil -> []
            n when is_integer(n) and n >= 1 -> []
            _other -> [{path ++ [:facet, :columns], {:type, :columns}}]
          end

        inner =
          case inner_name(node) do
            "facet" ->
              [{path ++ [:facet, :model], {:invalid_for, :facet}}]

            name ->
              case Coordinates.fetch(registry(context), name) do
                {:ok, module} -> module.validate(inner_frame(frame, name), context)
                :error -> [{path ++ [:facet, :model], {:unknown, :coordinates, name}}]
              end
          end

        columns ++ inner

      _absent ->
        []
    end
  end

  def validate(_frame, _context), do: []

  defp inner_name(node) do
    case Map.get(node, :model, "cartesian") do
      name when is_binary(name) -> name
      name when is_atom(name) and name not in [nil, true, false] -> Atom.to_string(name)
      _other -> "cartesian"
    end
  end

  # The registry a facet resolves its inner model in: the one given (a Frame module's),
  # else macaw_frame's own.
  defp registry(context) do
    case Map.get(context, :registry) do
      %{} = registry -> registry
      _none -> elem(Coordinates.registry([]), 1)
    end
  end

  defp inner_frame(frame, name) do
    frame
    |> Map.drop([:facet, :legend, :box, :cell, :span, :__inner__])
    |> Map.merge(%{kind: name, margin: @zero})
  end

  # -- scales: the inner model's (§2.2) ----------------------------------------------------

  @impl true
  def channel_scale(channel, kind, %{__inner__: module} = frame),
    do: module.channel_scale(channel, kind, frame)

  def channel_scale(channel, kind, frame),
    do: Coordinates.Cartesian.channel_scale(channel, kind, frame)

  @impl true
  def auto_range(name, node, %{__inner__: module} = plot), do: module.auto_range(name, node, plot)
  def auto_range(name, node, plot), do: Coordinates.Cartesian.auto_range(name, node, plot)

  # -- panels (§10.2) ----------------------------------------------------------------------

  @impl true
  def realize(frame, inputs, opts) when is_map(frame) and is_map(inputs) and is_list(opts) do
    node = Map.get(frame, :facet, %{})
    name = inner_name(node)

    with {:ok, module} <- inner(name, opts, Keyword.get(opts, :name)),
         outer = Map.put(frame, :__inner__, module),
         {:ok, model} <-
           Common.realize(
             __MODULE__,
             outer,
             Scales.carried(inputs, outer),
             opts,
             @margin,
             &prepare(frame, module, name, &1)
           ) do
      {:ok, %{model | node: frame}}
    end
  end

  def realize(frame, inputs, opts),
    do: Common.realize(__MODULE__, frame, inputs, opts, @margin, &{:ok, &1})

  defp inner("facet", _opts, frame),
    do: {:error, [{[:frames, frame, :facet, :model], {:invalid_for, :facet}}]}

  defp inner(name, opts, frame) do
    case Coordinates.fetch(registry(Map.new(opts)), name) do
      {:ok, module} -> {:ok, module}
      :error -> {:error, [{[:frames, frame, :facet, :model], {:unknown, :coordinates, name}}]}
    end
  end

  defp prepare(frame, module, name, ctx) do
    node = Map.get(frame, :facet, %{})
    by = node |> Map.get(:by) |> Names.name()
    layers = ctx.inputs |> Map.get(:layers, []) |> List.wrap() |> Enum.filter(&is_map/1)

    panels =
      case layers |> Enum.flat_map(&Scales.column(Map.get(&1, :table), by)) |> Enum.uniq() do
        [] -> [nil]
        values -> values
      end

    columns =
      case Map.get(node, :columns),
        do: (
          n when is_integer(n) and n >= 1 -> n
          _one_row -> length(panels)
        )

    rows = div(length(panels) + columns - 1, columns)
    panel = %{width: ctx.plot.width / columns, height: ctx.plot.height / rows}

    inner_opts =
      ctx.opts
      |> Keyword.drop([:layout, :reuse])
      |> Keyword.merge(size: {panel.width, panel.height})

    inner_frame = inner_frame(frame, name)

    with {:ok, inner} <-
           module.realize(inner_frame, Scales.carried(ctx.inputs, inner_frame), inner_opts) do
      {:ok,
       %{
         scale_plot: Map.put(panel, :__inner__, module),
         reads: inner.reads,
         domains: domains(inner),
         fields: %{
           panels: panels,
           inner: module.name(),
           panel_model: %{inner | frame: ctx.name},
           writes_from: Map.put(inner.writes_from, :columns, columns)
         }
       }}
    end
  end

  # The inner model's inferred extents, given to the facet's own scales so they agree.
  defp domains(%Model{scales: scales}),
    do: Map.new(scales, fn {name, scale} -> {name, Map.get(scale, :domain)} end)

  @doc """
  The panels in order (§10.2): each `%{value, x, y, width, height}`, its cell in the plot.
  """
  @spec panels(Model.t()) :: [map()]
  def panels(%Model{panels: panels, plot: plot, writes_from: from}) do
    columns = Map.get(from, :columns, max(length(panels), 1))
    rows = div(length(panels) + columns - 1, columns)
    {w, h} = {plot.width / columns, plot.height / max(rows, 1)}

    Enum.with_index(panels, fn value, i ->
      %{value: value, x: rem(i, columns) * w, y: div(i, columns) * h, width: w, height: h}
    end)
  end

  @doc """
  Each panel as a group `class="mw-panel"` translated to its cell (§10.2): the inner
  model's grid, the panel's layers (`layers` maps a panel's value to its layer elements,
  each culled and clipped to the panel when the frame clips), the inner axes, and the
  panel's value at its top-left, by its declared name (`opts[:names]`, value to name).
  """
  @spec panel_groups(Model.t(), map(), keyword()) :: {:ok, [Element.t()]} | {:error, list()}
  def panel_groups(%Model{panel_model: %Model{module: module} = inner} = model, layers, opts)
      when is_map(layers) do
    names = Keyword.get(opts, :names, %{})
    title_style = Map.put(Furniture.style("label", opts), :text_anchor, :start)

    with {:ok, parts} <- module.furniture(inner, Keyword.merge(opts, parts: true, labels: [])) do
      groups =
        for %{value: value, x: x, y: y, width: w, height: h} <- panels(model) do
          drawn =
            for el <- Map.get(layers, value, []),
                do: Clip.layer(%{inner | node: model.node}, el, {0, 0, w, h})

          title =
            if value == nil,
              do: [],
              else: [
                Element.text(title(value, names), x: 4, y: 4, dy: "0.71em", style: title_style)
              ]

          Element.group(parts.grid ++ drawn ++ parts.axes ++ title,
            attrs: %{class: "mw-panel"},
            transform: Transform.translate(x, y)
          )
        end

      {:ok, groups}
    end
  end

  def panel_groups(_model, _layers, _opts), do: {:error, [{[:model], {:type, :model}}]}

  defp title(value, names) do
    case Enum.find(names, fn {v, _name} -> Names.same?(v, value) end) do
      {_v, name} -> name
      nil -> to_string(value)
    end
  end

  # -- the model's answers -----------------------------------------------------------------

  @impl true
  def context(%Model{panel_model: %Model{module: module} = inner}), do: module.context(inner)

  def context(%Model{plot: plot}),
    do: %{
      frame: %{width: plot.width, height: plot.height, center: [plot.width / 2, plot.height / 2]}
    }

  @impl true
  def place(%Model{panel_model: %Model{module: module} = inner} = model, {panel, point})
      when is_tuple(point) do
    with %{x: x, y: y} <- Enum.find(panels(model), &Names.same?(&1.value, panel)),
         {px, py} <- module.place(inner, point),
         do: {x + px, y + py},
         else: (_ -> nil)
  end

  def place(%Model{} = model, point) when is_tuple(point) do
    case model.panels do
      [first | _] -> place(model, {first, point})
      [] -> nil
    end
  end

  def place(_model, _point), do: nil

  @impl true
  def bend(%Model{panel_model: %Model{module: module} = inner}, element),
    do: module.bend(inner, element)

  def bend(_model, element), do: element

  @impl true
  def furniture(%Model{} = model, opts) when is_list(opts) do
    with {:ok, groups} <- panel_groups(model, Keyword.get(opts, :panels, %{}), opts) do
      parts = %{
        grid: groups,
        axes: [],
        outer: [],
        legend: Legend.generate(model, opts),
        labels: Labels.generate(model, opts),
        origin: {0, 0}
      }

      Furniture.finish(parts, opts)
    end
  end

  def furniture(_model, _opts), do: {:error, [{[:model], {:type, :model}}]}

  @impl true
  def clip(%Model{} = model),
    do: for(p <- panels(model), do: {:rect, p.x, p.y, p.width, p.height})

  @doc """
  A plot pixel resolved to its panel by cell, then to the inner model at the panel's
  origin (§10.3): `{:ok, {panel_value, domain_point}}`, or `:none`.
  """
  @impl true
  def invert(%Model{panel_model: %Model{module: module} = inner} = model, {px, py})
      when is_number(px) and is_number(py) do
    with %{value: value, x: x, y: y} <-
           Enum.find(
             panels(model),
             &(px >= &1.x and px < &1.x + &1.width and py >= &1.y and py < &1.y + &1.height)
           ),
         {:ok, point} <- module.invert(inner, {px - x, py - y}) do
      {:ok, {value, point}}
    else
      _none -> :none
    end
  end

  def invert(_model, _pixel), do: :none

  @impl true
  def writes(%Model{panel_model: %Model{module: module} = inner}), do: module.writes(inner)
  def writes(_model), do: %{}

  @impl true
  def local(%Model{panel_model: %Model{module: module} = inner, sync: sync}),
    do: module.local(%{inner | sync: sync})

  def local(_model), do: %{}

  @impl true
  def gesture(%Model{panel_model: %Model{module: module} = inner, frame: frame}, gesture),
    do: module.gesture(%{inner | frame: frame}, gesture)

  def gesture(_model, _gesture), do: :none

  @impl true
  def summary(%Model{panel_model: %Model{module: module} = inner, node: node, panels: panels}) do
    %{
      kind: "small multiples of " <> Map.get(module.summary(inner), :kind, "charts"),
      by: node |> Map.get(:facet, %{}) |> Map.get(:by) |> Names.name(),
      panels: length(panels)
    }
  end

  def summary(_model), do: %{kind: "small multiples", by: nil, panels: 0}
end
