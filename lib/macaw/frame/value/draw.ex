defmodule Macaw.Frame.Value.Draw do
  @moduledoc false
  # The Frame's realization (spec/01 §3.3, spec/03, spec/04, spec/05 §5): every frame's
  # model realized over the slots' tables, each layer's steps run through the value's
  # pipeline in its frame's context, each layer drawn by its kind into its model and
  # clipped, the frame's furniture composed around its layers (`Macaw.Frame.Furniture`),
  # and the frames placed by their boxes into one scene, written as SVG once here so a
  # render only reads it (§3.7). Copied from visualize's `Visualize.Visual` draw step and
  # `Visualize.Chart.Frame`'s composition.

  alias Macaw.Data.Table
  alias Macaw.Draw.IR.{Element, Transform}
  alias Macaw.Draw.Render
  alias Macaw.Frame.{Clip, Columns, Events, Furniture, Layer, Pipeline}
  alias Macaw.Frame.Document.Compile
  alias Macaw.Frame.Coordinates.{Facet, Model}
  alias Macaw.Frame.Layer.{Budget, Read}
  alias Macaw.Frame.Value

  @doc false
  @spec draw(Value.t()) :: Value.t()
  def draw(%Value{compiled: nil} = value), do: value
  def draw(%Value{slots: slots} = value) when map_size(slots) == 0, do: value

  def draw(%Value{compiled: compiled, context: context} = value) do
    # Each slot's held table read through the cell's binding of its roles.
    tables =
      Map.new(value.slots, fn {slot, %{table: table}} ->
        {slot, Columns.bound(table, Map.get(context.bindings, slot, %{}))}
      end)

    kept = Enum.reject(value.faults, fn {path, _} -> match?(["design" | _], path) end)

    case Compile.realize(compiled, tables, context.size) do
      {:ok, models} ->
        {layers, pipeline, faults} = layers(value, models, tables)
        {frames, more} = frames(value, models, layers)
        root = Element.group(frames, attrs: %{class: "mw-frame-scene"})

        {drawing, unrendered} =
          case Render.to_string(root, :svg, []) do
            {:ok, svg} ->
              {%{
                 scene: root,
                 svg: IO.iodata_to_binary(svg),
                 size: context.size,
                 models: models,
                 layers: layers,
                 capped: Enum.any?(layers, & &1.capped)
               }, []}

            {:error, found} ->
              {value.drawing, for({path, reason} <- found, do: {[:drawing | path], reason})}
          end

        all = faults ++ more ++ unrendered

        %{
          value
          | drawing: drawing,
            token: token(value, pipeline.prepared),
            cache: pipeline,
            layouts: pipeline.prepared,
            faults: kept ++ for({path, reason} <- all, do: {["design" | path], reason})
        }

      {:error, faults} ->
        %{value | faults: kept ++ for({path, reason} <- faults, do: {["design" | path], reason})}
    end
  end

  # Each delivered layer's steps run, in its frame's context, then drawn.
  defp layers(%Value{compiled: compiled, context: context} = value, models, tables) do
    delivered = Enum.filter(compiled.layers, &Map.has_key?(tables, &1.slot))

    runs =
      for layer <- delivered do
        model = Map.fetch!(models, layer.frame)

        %{
          steps: layer.steps,
          table: Map.fetch!(tables, layer.slot),
          context:
            model.module.context(model)
            |> Map.put(:schema, Map.get(context.schemas, layer.slot))
        }
      end

    # A step reads another slot's table only by naming it (a graph's `nodes`), so the
    # sources it is given are those slots alone: a delivery to any other slot leaves the
    # step's key, and its held result, as they were (spec/08 §1.4).
    named =
      for layer <- delivered,
          %{} = step <- layer.steps,
          slot = Map.get(step, "nodes"),
          is_binary(slot),
          Map.has_key?(tables, slot),
          uniq: true,
          do: slot

    base = %{now: context.now, sources: Map.take(tables, named)}

    case Pipeline.run(value.cache, runs, base) do
      {answers, %Pipeline{} = pipeline} ->
        {drawn, faults} =
          delivered
          |> Enum.zip(answers)
          |> Enum.map_reduce([], fn {layer, answer}, faults ->
            case answer do
              {:ok, table} ->
                case drawn(value, layer, table, Map.fetch!(models, layer.frame)) do
                  {:ok, entry} -> {entry, faults}
                  {:error, found} -> {nil, faults ++ found}
                end

              {:error, found} ->
                {nil, faults ++ found}
            end
          end)

        {Enum.reject(drawn, &is_nil/1), pipeline, faults}

      {:error, faults} ->
        {[], value.cache, faults}
    end
  end

  defp drawn(%Value{compiled: compiled, context: context} = value, layer, table, model) do
    slot = Map.get(value.slots, layer.slot)

    opts = [
      kind: layer.module,
      index: layer.index,
      path: [:layers, layer.index],
      theme: compiled.theme,
      styles: Map.get(compiled.design, :styles) || %{},
      schema: slot && slot.schema,
      served: slot && slot.delivery.served,
      resolution: context.ratio,
      mode: :css
    ]

    with {:ok, checked} <- Layer.checked(layer.node, opts),
         checked = Map.put(checked, "frame", layer.frame),
         {table, capped?} = Budget.capped(checked, table),
         {:ok, group} <- group(layer, checked, table, model, picked(value, layer)) do
      {:ok,
       %{
         index: layer.index,
         frame: layer.frame,
         slot: layer.slot,
         kind: layer.kind,
         layer: checked,
         table: table,
         group: group,
         order: layer.module.order(),
         capped: capped?
       }}
    else
      {:error, faults} -> {:error, for({path, reason} <- faults, do: {at(layer, path), reason})}
    end
  end

  # A layer's group in its model: in a facet, one group per panel over the panel's rows,
  # drawn in the inner model (spec/03 §10.2), by panel value.
  # What a pickable layer's items carry into the drawing (spec/01 §5.3), `nil` for a layer
  # nothing picks.
  defp picked(%Value{compiled: compiled, context: context, slots: slots}, layer) do
    if Events.pickable?(compiled, layer) do
      %{
        frame: layer.frame,
        layer: layer.index,
        schema: with(%{schema: schema} <- Map.get(slots, layer.slot), do: schema),
        bindings: Map.get(context.bindings, layer.slot, %{})
      }
    end
  end

  defp written(group, _table, nil), do: group
  defp written(group, table, about), do: Events.write(group, table, about)

  defp group(layer, checked, table, %Model{module: Facet} = model, picked) do
    by = model.node |> Map.get(:facet, %{}) |> Map.get(:by)
    values = Read.field(table, by)

    Enum.reduce_while(Facet.panels(model), {:ok, {:panels, %{}}}, fn %{value: value},
                                                                     {:ok, {:panels, acc}} ->
      indices = for {v, i} <- Enum.with_index(values), v == value, do: i
      rows = Read.rows_at(table, indices)

      with {:ok, subset} <- Table.from(rows),
           {:ok, group} <- layer.module.draw(checked, subset, model.panel_model) do
        group = written(group, subset, picked)
        {:cont, {:ok, {:panels, Map.put(acc, value, [group])}}}
      else
        {:error, faults} -> {:halt, {:error, faults}}
      end
    end)
  end

  defp group(layer, checked, table, model, picked) do
    with {:ok, group} <- layer.module.draw(checked, table, model) do
      case Clip.layer(model, written(group, table, picked)) do
        %Element{} = clipped -> {:ok, clipped}
        {:error, faults} -> {:error, faults}
      end
    end
  end

  defp at(layer, [:layers | _] = path) when is_map(layer), do: path
  defp at(layer, path), do: [:layers, layer.index | path]

  # Each frame's furniture around its layers, placed at its box in the component.
  defp frames(%Value{compiled: compiled, context: context}, models, layers) do
    labels = Map.get(compiled.design, :labels) || []

    models
    |> Enum.sort_by(fn {name, _model} -> name end)
    |> Enum.map_reduce([], fn {name, model}, faults ->
      mine = for l <- layers, l.frame == name, do: l
      groups = for %{group: %Element{} = group, order: order} <- mine, do: {group, order}

      panels =
        Enum.reduce(mine, %{}, fn
          %{group: {:panels, by}}, acc ->
            Map.merge(acc, by, fn _value, a, b -> a ++ b end)

          _layer, acc ->
            acc
        end)

      opts = [
        panels: panels,
        theme: compiled.theme,
        mode: :css,
        styles: Map.get(compiled.design, :styles) || %{},
        labels: Enum.filter(labels, &(Map.get(&1, :frame) in [nil, name])),
        schemas: context.schemas,
        bindings: context.bindings
      ]

      case Furniture.compose(model, groups, opts) do
        {:ok, elements} ->
          [x, y | _] = model.box

          {Element.group(elements,
             attrs: %{class: "mw-frame-plot", "data-frame": name},
             transform: Transform.translate(x + model.margin.left, y + model.margin.top)
           ), faults}

        {:error, found} ->
          {Element.group([], attrs: %{class: "mw-frame-plot", "data-frame": name}),
           faults ++ found}
      end
    end)
  end

  # The drawing's token (§4.4): the first twelve hex digits of a digest of what it is drawn
  # from — each slot's table by content (never its chunking), the size, the document, the
  # variables, the selection and the warm layouts a tick moves.
  defp token(%Value{} = value, layouts) do
    of = %{
      "tables" => Map.new(value.slots, fn {slot, %{table: t}} -> {slot, Table.digest(t)} end),
      "size" => Tuple.to_list(value.context.size),
      "document" => value.compiled_for.digest,
      "variables" => hashed(value.compiled.values),
      "selection" => hashed(value.selection),
      "layouts" => hashed(layouts)
    }

    case Macaw.Layers.Document.digest(of) do
      {:ok, digest} -> binary_part(digest, 0, 12)
      {:error, _faults} -> value.token
    end
  end

  defp hashed(term),
    do: :sha256 |> :crypto.hash(:erlang.term_to_binary(term)) |> Base.encode16(case: :lower)
end
