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
  alias Macaw.Frame.{Clip, Columns, Events, Furniture, Keyboard, Layer, Pipeline, Placements}
  alias Macaw.Frame.{Selection, Slots, Summary}
  alias Macaw.Frame.Document.Compile
  alias Macaw.Frame.Coordinates.{Facet, Model}
  alias Macaw.Frame.Layer.Budget
  alias Macaw.Frame.Render.Target
  alias Macaw.Frame.Value.Chain
  alias Macaw.Draw.Render.Segments
  alias Macaw.Frame.Value

  @empty Table.new!([])

  @doc false
  # The realization; `resolve: :literal` draws every layer and the furniture with the
  # theme's colors as literals and no motion class, what a standalone file draws (spec/10
  # §10.2).
  @spec draw(Value.t(), keyword()) :: Value.t()
  def draw(value, opts \\ [])
  def draw(%Value{compiled: nil} = value, _opts), do: value
  def draw(%Value{slots: slots} = value, _opts) when map_size(slots) == 0, do: value

  def draw(%Value{compiled: compiled, context: context} = value, opts) do
    resolve = if Keyword.get(opts, :resolve) == :literal, do: :literal, else: :css
    # Each slot's held table read through the cell's binding of its roles.
    tables =
      Map.new(value.slots, fn {slot, %{table: table}} ->
        {slot, Columns.bound(table, Map.get(context.bindings, slot, %{}))}
      end)

    kept = Enum.reject(value.faults, fn {path, _} -> match?(["design" | _], path) end)

    served = Map.new(value.slots, fn {slot, %{delivery: delivery}} -> {slot, delivery.served} end)

    {stepped, pipeline} = stepped(value, tables)
    value = if pipeline, do: %{value | cache: pipeline}, else: value

    case Compile.realize(compiled, Map.merge(tables, stepped), context.size, served, view(value)) do
      {:ok, models} ->
        targets = targets(value)
        chosen = Map.new(targets, fn {index, target, _budget} -> {index, target} end)
        {layers, pipeline, faults} = layers(value, models, tables, chosen, resolve)

        {models, layers, late_faults} =
          late(
            %{value | cache: pipeline},
            models,
            layers,
            Map.merge(tables, stepped),
            served,
            resolve
          )

        faults = faults ++ late_faults
        layers = selected(layers, compiled)
        {frames, more} = frames(value, models, layers, resolve)
        root = Element.group(frames, attrs: %{class: "mw-frame-scene"})

        {drawing, unrendered} =
          case Render.to_string(root, :svg, resolve: resolve) do
            {:ok, svg} ->
              {%{
                 scene: root,
                 svg: svg |> IO.iodata_to_binary() |> scoped(context.instance),
                 size: context.size,
                 models: models,
                 layers: layers,
                 capped: Enum.any?(layers, & &1.capped),
                 targets: targets,
                 targets_for: targets_for(value),
                 looks: looks(compiled, value.drawing),
                 canvases: canvases(value.drawing, models, layers, context),
                 backdrop: backdrop(models, layers, context.instance)
               }
               |> with_items(value.drawing), []}

            {:error, found} ->
              {value.drawing, for({path, reason} <- found, do: {[:drawing | path], reason})}
          end

        warned = for %{warnings: found} <- layers, fault <- found, do: fault
        all = faults ++ more ++ unrendered ++ warned

        # A step refusing its input is a fault the value holds, drawn invalid over the
        # drawing it held (spec/05 §5.2): the held drawing and token stay; with none held
        # the layers that could draw are drawn.
        {drawing, token} =
          if faults != [] and value.drawing != nil,
            do: {value.drawing, value.token},
            else: tokened(drawing, value.drawing, token(value, pipeline.prepared))

        drawn = %{
          value
          | drawing: drawing,
            token: token,
            cache: pipeline,
            layouts: pipeline.prepared,
            faults: kept ++ for({path, reason} <- all, do: {["design" | path], reason})
        }

        drawn
        |> summarized(value.drawing)
        |> then(&Keyboard.follow(value, &1))
        |> Keyboard.rearm()

      {:error, faults} ->
        %{value | faults: kept ++ for({path, reason} <- faults, do: {["design" | path], reason})}
    end
  end

  # The drawing's summary and what it reads (spec/11 §2.1): derived once per realization
  # that draws anew, so a render, a hover and a move read it and never derive it.
  defp summarized(%Value{drawing: drawing} = value, held) when drawing == held, do: value
  defp summarized(%Value{drawing: nil} = value, _held), do: value

  defp summarized(%Value{drawing: drawing} = value, _held) do
    entries = Macaw.Frame.Summary.Layers.entries(value)
    read = %{value | drawing: Map.put(drawing, :entries, entries)}
    summary = Summary.derive(read)
    %{read | drawing: Map.put(read.drawing, :summary, summary)}
  end

  # Each delivered layer's steps run, in its frame's context, then drawn.
  @doc false
  # The value's pipeline with every layer's steps checked in the context a delivery runs
  # them in (spec/05 §5.2): done when the value is made, so a delivery checks nothing.
  @spec checked(Value.t()) :: Pipeline.t()
  def checked(%Value{
        compiled: %{models: models} = compiled,
        context: context,
        cache: %Pipeline{} = pipeline
      }) do
    layers =
      for layer <- compiled.layers,
          model = Map.get(models || %{}, layer.frame),
          model != nil,
          do: %{steps: layer.steps, context: run_context(model, context, layer)}

    # Each layer's leading data steps too, as `stepped/2` runs them before realization.
    data =
      for layer <- compiled.layers,
          {steps, run} = data_run(pipeline, context, layer, compiled),
          steps != [],
          do: %{steps: steps, context: run}

    # The context's keys are a delivery's (`layers/3`): what a check is held under.
    Pipeline.check(pipeline, layers ++ data, %{now: context.now, sources: %{}})
  end

  def checked(%Value{cache: pipeline}), do: pipeline

  # A frame with a viewport over a `:time` scale (spec/05 §8.2) reads only the rows of its
  # span: a layer whose `x` reads that scale over a field of its slot's rows takes them
  # through `window`, as of the newest reading the viewport found, so its cost follows the
  # chunks the span touches (a binary search over a table sorted by the field), never the
  # rows held.
  defp viewport(layer, %Model{node: %{viewport: %{scale: scale, span: span}}} = model, table)
       when is_number(span) do
    name = to_string(scale)

    with ^name <- Map.get(layer.scales || %{}, "x"),
         field when is_binary(field) <- Layer.Channel.field(Map.get(layer.channels, "x")),
         true <- field in Table.names(table),
         [_lo, %DateTime{} = hi] <- Map.get(model.domains || %{}, name) do
      {[%{"op" => "window", "field" => field, "from" => [span, :second]}], %{now: hi}}
    else
      _other -> {[], %{}}
    end
  end

  defp viewport(_layer, _model, _table), do: {[], %{}}

  defp run_context(model, context, layer),
    do:
      model.module.context(model)
      |> Map.put(:measurer, model.measurer)
      |> Map.put(:schema, Map.get(Value.by_role(context.schemas, context.bindings), layer.slot))

  # Each layer's target (spec/10 §2.7), chosen when the frame compiles: a drawing reuses
  # the targets its held drawing chose under the same document, size, mode and ratio, so a
  # delivery never chooses again.
  defp targets(%Value{drawing: %{targets: targets, targets_for: key}} = value)
       when is_list(targets) do
    if key == targets_for(value), do: targets, else: Target.targets(value)
  end

  defp targets(value), do: Target.targets(value)

  defp targets_for(%Value{compiled_for: compiled_for, context: context, settings: settings}),
    do:
      {compiled_for, context.size, context.mode, context.ratio, context.bindings,
       Map.get(settings || %{}, "backend")}

  # The hover and focus looks the hooks read (spec/10 §7.2), resolved once per theme and
  # document styles, never per tick: a drawing reuses its held drawing's while the
  # compiled theme and the document's styles are the same terms, so a delivery resolves
  # no look (spec/12 §7). Not compiled with the document, since the budget compiles it
  # too and reads no look.
  defp looks(%{theme: theme, design: design}, held) do
    key = {theme, Map.get(design, :styles)}

    case held do
      %{looks: %{for: ^key} = looks} -> looks
      _other -> Map.put(Macaw.Frame.Hooks.States.looks(theme, design), :for, key)
    end
  end

  # The canvases of a drawing (spec/10 §2.6): one per plot and target, each the layers of
  # that plot drawn on it in layer order, placed at the plot's origin.
  defp canvases(held, models, layers, context) do
    held =
      for %{frame: f, target: t} = c <- Map.get(held || %{}, :canvases) || [],
          into: %{},
          do: {{f, t}, c}

    for {name, model} <- Enum.sort_by(models, &elem(&1, 0)),
        target <- [:canvas, :binary, :incremental],
        mine = for(%{frame: ^name, target: ^target, group: %Element{} = g} <- layers, do: g),
        mine != [] do
      [x, y | _] = model.box

      scene =
        Element.group(mine,
          attrs: %{class: "mw-frame-plot", "data-frame": name},
          transform: Transform.translate(x + model.margin.left, y + model.margin.top)
        )

      before = Map.get(held, {name, target})

      {stream, kept} =
        stream(
          target,
          scene,
          before,
          model,
          {x + model.margin.left, y + model.margin.top},
          context
        )

      %{
        frame: name,
        target: target,
        plot: {model.plot.width, model.plot.height},
        scene: scene,
        stream: stream,
        kept: kept,
        markup: if(target == :canvas, do: markup(stream, "data-k", before)),
        text: text_layer(target, scene, context.instance)
      }
    end
  end

  # A canvas's stream, written once when the value draws (spec/10 §6, §4.9): the canvas
  # commands and the binary stream as keyed segments, the held canvas's segment cache
  # read so an unchanged node is not written again; the incremental canvas as its chain of
  # records (`Macaw.Frame.Value.Chain`). `{entries, kept}`, `kept` what the next draw reads.
  # The commands are text, written into markup; the binary pieces and records are raw
  # bytes the value hands the runtime (`Macaw.Frame.Value.Segments`, macaw_frame#63).
  defp stream(:canvas, scene, before, _model, _origin, _context) do
    case Segments.json(scene, cache(before)) do
      {segments, cache} when is_list(segments) -> {segments, cache}
      {:error, _faults} -> {[], %{}}
    end
  end

  defp stream(:binary, scene, before, _model, _origin, _context) do
    case Segments.binary(scene, cache(before)) do
      {segments, cache} when is_list(segments) -> {segments, cache}
      {:error, _faults} -> {[], %{}}
    end
  end

  defp stream(:incremental, scene, before, model, {px, py}, context) do
    mapping = mapping(model, {px, py})
    held = with %{kept: %{chain: _} = kept} <- before, do: kept
    chain = Chain.next(if(is_map(held), do: held), scene, mapping, context.size)
    {chain.chain, chain}
  end

  defp cache(%{kept: kept}) when is_map(kept), do: kept
  defp cache(_before), do: %{}

  @doc false
  # The entries of a stream or a hit index as the render writes them, `<i data-c="…"
  # name="key">`, each escaped once: an entry whose key and text the held drawing wrote
  # reuses that markup, so a move escapes only what it changed (spec/10 §6).
  @spec markup([{String.t(), String.t()}], String.t(), map() | nil) ::
          [{String.t(), String.t(), binary()}]
  def markup(entries, name, held) do
    written = for {key, text, html} <- markup_of(held), into: %{}, do: {key, {text, html}}

    for {key, text} <- entries do
      case written do
        %{^key => {^text, html}} ->
          {key, text, html}

        _other ->
          {:safe, attrs} = Phoenix.HTML.attributes_escape([{"data-c", text}, {name, key}])
          {key, text, IO.iodata_to_binary(["<i", attrs, "></i>"])}
      end
    end
  end

  defp markup_of(%{markup: markup}) when is_list(markup), do: markup
  defp markup_of(_held), do: []

  # How the plot maps its window (spec/10 §4.9): the viewport scale's pixels per unit
  # `k`, its domain's low end `d0` in the same units, and the plot's rectangle, so a tick
  # reads its offset as `(d0' − d0)·k`. A frame with no window maps nothing.
  defp mapping(%Model{node: %{viewport: %{scale: scale}}, scales: scales, plot: plot}, {px, py}) do
    with %{} = realized <- Map.get(scales || %{}, to_string(scale)),
         [lo, hi] <- Map.get(realized, :domain),
         {a, b} when is_number(a) and is_number(b) <-
           {Macaw.Draw.Scale.apply(realized, lo), Macaw.Draw.Scale.apply(realized, hi)},
         span when span != 0 <- unit(hi) - unit(lo) do
      %{k: (b - a) / span, d0: unit(lo), viewport: {px, py, plot.width, plot.height}}
    else
      _none -> nil
    end
  end

  defp mapping(_model, _origin), do: nil

  defp unit(%DateTime{} = t), do: DateTime.to_unix(t, :microsecond) / 1_000_000
  defp unit(n) when is_number(n), do: n
  defp unit(_other), do: 0

  # The backdrop of a drawing with a canvas (spec/10 §2.6, §8): its tile layers' images,
  # SVG beneath every other layer, placed at their plots; their attribution's texts are the
  # text layer's, over the data. `nil` with no canvas or no tile layer.
  defp backdrop(models, layers, instance) do
    tiles = for %{kind: "tiles", target: :svg, group: %Element{}} = l <- layers, do: l

    if tiles != [] and Enum.any?(layers, &(&1.target != :svg)) do
      placed =
        for %{frame: name, group: group} <- tiles,
            model = Map.fetch!(models, name),
            [x, y | _] = model.box do
          Element.group([without_texts(group)],
            transform: Transform.translate(x + model.margin.left, y + model.margin.top)
          )
        end

      attribution =
        for %{frame: name, group: group} <- tiles,
            kept = texts(group),
            kept != nil,
            model = Map.fetch!(models, name),
            [x, y | _] = model.box do
          Element.group([kept],
            transform: Transform.translate(x + model.margin.left, y + model.margin.top)
          )
        end

      svg =
        case Render.to_string(Element.group(placed), :svg, []) do
          {:ok, svg} -> svg |> IO.iodata_to_binary() |> scoped(scope_prefix(instance, "backdrop"))
          {:error, _faults} -> ""
        end

      text =
        case attribution do
          [] ->
            nil

          kept ->
            with {:ok, written} <- Render.to_string(Element.group(kept), :svg, []) do
              written |> IO.iodata_to_binary() |> scoped(scope_prefix(instance, "attribution"))
            end
        end

      %{svg: svg, text: text}
    end
  end

  defp scope_prefix(instance, kind) when is_binary(instance) and instance != "",
    do: "#{instance}-#{kind}"

  defp scope_prefix(_instance, kind), do: kind

  defp without_texts(%Element{children: children} = node),
    do: %{
      node
      | children: for(%Element{type: type} = c <- children, type != :text, do: without_texts(c))
    }

  # A canvas drawing's hit index (spec/10 §7.3) as keyed pieces, built from the scenes its
  # canvases draw: what the tooltip reads where no element carries an item.
  defp with_items(%{canvases: [_ | _] = canvases} = drawing, held) do
    scene = Element.group(for(%{scene: scene} <- canvases, do: scene))
    cache = with %{items_kept: %{} = kept} <- held || %{}, do: kept

    {pieces, kept} =
      Macaw.Frame.Hooks.Items.pieces(scene, if(is_map(cache), do: cache, else: %{}))

    held_markup = with %{items_markup: m} <- held || %{}, do: %{markup: m}
    markup = markup(pieces, "data-k", held_markup)
    Map.merge(drawing, %{items: pieces, items_kept: kept, items_markup: markup})
  end

  defp with_items(drawing, _held),
    do: Map.merge(drawing, %{items: [], items_kept: %{}, items_markup: []})

  # The text layer of a binary canvas (spec/10 §2.6, §4.6): the stream carries no text, so
  # the canvas's texts are SVG over it, each where the canvas places it, its groups'
  # transforms and styles kept and every other node left out; `nil` when it has none.
  defp text_layer(:canvas, _scene, _instance), do: nil

  defp text_layer(_target, scene, instance) do
    case texts(scene) do
      nil ->
        nil

      kept ->
        case Render.to_string(kept, :svg, resolve: :literal) do
          {:ok, svg} -> svg |> IO.iodata_to_binary() |> scoped(scope_prefix(instance, "text"))
          {:error, _faults} -> nil
        end
    end
  end

  defp texts(%Element{type: :text} = text), do: text

  defp texts(%Element{type: type, children: children} = node) when type in [:group, :root] do
    case Enum.flat_map(children, &List.wrap(texts(&1))) do
      [] -> nil
      kept -> %{node | children: kept}
    end
  end

  defp texts(_node), do: nil

  defp layers(
         %Value{compiled: compiled, context: context} = value,
         models,
         tables,
         chosen,
         resolve
       ) do
    # A layer reading no slot (a basemap's tiles, assets never data, spec/05 §6.4) draws
    # beside the delivered ones over no rows.
    delivered = Enum.filter(compiled.layers, &(Map.has_key?(tables, &1.slot) or &1.slot == nil))
    tables = Map.put_new(tables, nil, @empty)

    runs =
      for layer <- delivered do
        model = Map.fetch!(models, layer.frame)
        table = Map.fetch!(tables, layer.slot)
        {windowed, now} = viewport(layer, model, table)

        %{
          steps: windowed ++ layer.steps,
          table: table,
          context: Map.merge(run_context(model, context, layer), now)
        }
      end

    # A step reads another slot's table only by naming it (a graph's `nodes`, a diagram's
    # `edges`), so the sources it is given are those slots alone: a delivery to any other
    # slot leaves the step's key, and its held result, as they were (macaw_draw spec/08 §1.4).
    named =
      for layer <- delivered,
          %{} = step <- layer.steps,
          key <- ["nodes", "edges"],
          slot = Map.get(step, key),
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
                target = Map.get(chosen, layer.index, :svg)

                case drawn(value, layer, table, Map.fetch!(models, layer.frame), target, resolve) do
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

  # A layer on a canvas is drawn in `:literal` resolution, its theme's colors as literals,
  # since a canvas reads no stylesheet (spec/10 §4.4).
  defp drawn(
         %Value{compiled: compiled, context: context} = value,
         layer,
         table,
         model,
         target,
         resolve
       ) do
    slot = Map.get(value.slots, layer.slot)

    opts = [
      kind: layer.module,
      index: layer.index,
      path: [:layers, layer.index],
      theme: compiled.theme,
      styles: Map.get(compiled.design, :styles) || %{},
      # The slot's schema read by the layer's roles, as its table's columns are (its gaps,
      # its tooltip's declared names).
      schema:
        slot && Map.get(Value.by_role(%{layer.slot => slot.schema}, context.bindings), layer.slot),
      served: slot && slot.delivery.served,
      resolution: context.ratio,
      mode: if(target == :svg, do: resolve, else: :literal)
    ]

    with {:ok, checked} <- Layer.checked(layer.node, opts),
         checked = checked |> Map.put("frame", layer.frame) |> proxied(value, layer),
         {table, capped?} = Budget.capped(checked, table),
         checked = placed(checked, table, model),
         {:ok, group} <- group(layer, checked, table, model, picked(value, layer), value.cache) do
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
         target: target,
         capped: capped?,
         selected: Selection.column(table, value.selection),
         warnings:
           for(
             {path, reason} <- Layer.Draw.data_color_faults(checked, table, model),
             do: {at(layer, path), reason}
           )
       }}
    else
      {:error, faults} -> {:error, for({path, reason} <- faults, do: {at(layer, path), reason})}
    end
  end

  # A layer drawing media through a proxy route writes the Frame's same-origin path for it
  # (spec/10 §8, §8.1): `Macaw.Component.Proxy.path/3` under the Frame's name and the
  # route as the Frame declares it, so the page, a standalone SVG and a print all keep the
  # proxy path, never the provider's URL or an inlined image.
  # A layer of a cartesian frame placed once, as it is drawn (spec/11 §5.5): its kind
  # draws from the placement, and its summary and the keyboard read it
  # (`Macaw.Frame.Placements`). A facet places per panel, and another model bends or
  # projects, so neither is placed here.
  defp placed(checked, table, %Model{name: :cartesian, module: module} = model)
       when module != Facet,
       do: Placements.place(checked, table, model)

  defp placed(checked, _table, _model), do: checked

  defp proxied(checked, %Value{compiled: compiled, component: component}, layer) do
    routes = Keyword.get(compiled.declarations || [], :proxy_routes, [])

    own =
      if function_exported?(layer.module, :assets, 1),
        do: layer.module.assets(layer.node),
        else: %{}

    with [%{url: url} | _] <- Map.get(own, :proxy_routes, []),
         %{name: name} = route <- Enum.find(routes, &(&1.url == url)) do
      proxy = fn _name, values ->
        case Macaw.Component.Proxy.path(component, route, values) do
          {:ok, path} -> path
          {:error, _reason} -> ""
        end
      end

      update_in(checked, ["context"], &Map.merge(&1, %{route: name, proxy: proxy}))
    else
      _none -> checked
    end
  end

  # The selection drawn (spec/05 §7.1): when a row of any layer holds it, every data
  # layer's keyed elements take the view state of their row, `"selected"` or `"muted"`,
  # resolved through the design's styles and the theme's palette; a layer whose rows name
  # none of its fields is muted throughout. With no row holding it, nothing changes.
  defp selected(layers, compiled) do
    if Enum.any?(layers, &Selection.shown?(&1.selected)) do
      styles = Map.get(compiled.design, :styles) || %{}
      looks = Map.new(["selected", "muted"], &{&1, look(styles, &1, compiled.theme)})

      Enum.map(layers, fn
        %{group: %Element{} = group, selected: column} = layer ->
          states = column |> Selection.states() |> List.to_tuple()
          %{layer | group: stated(group, states, looks)}

        layer ->
          layer
      end)
    else
      layers
    end
  end

  defp look(styles, name, theme) do
    case Macaw.Frame.Style.resolve(Macaw.Frame.Style.lookup(styles, name, theme), theme, :css) do
      {:ok, style} -> style
      {:error, _faults} -> %{}
    end
  end

  defp stated(%Element{attrs: %{"data-row" => row}} = element, states, looks) do
    state =
      case Integer.parse(row) do
        {i, ""} when i < tuple_size(states) -> elem(states, i)
        _other -> "muted"
      end

    element
    |> Element.set_style(Map.fetch!(looks, state))
    |> Element.put_attr("data-mw-state", state)
    |> Map.update!(:children, fn children -> Enum.map(children, &stated(&1, states, looks)) end)
  end

  defp stated(%Element{children: children} = element, states, looks),
    do: %{element | children: Enum.map(children, &stated(&1, states, looks))}

  defp stated(other, _states, _looks), do: other

  # A layer's group in its model: in a facet, one group per panel over the panel's rows,
  # drawn in the inner model (spec/03 §10.2), by panel value.
  # What a pickable layer's items carry into the drawing (spec/01 §5.3), `nil` for a layer
  # nothing picks.
  # A layer whose graph step answers its nodes names them by the nodes slot's declared
  # identity, so a pick on a node and on a table row of that source write one selection
  # (spec/05 §1.4).
  defp picked(%Value{compiled: compiled, context: context, slots: slots}, layer) do
    if Events.pickable?(compiled, layer) do
      named = Slots.identity_slot(layer)

      %{
        frame: layer.frame,
        layer: layer.index,
        schema: with(%{schema: schema} <- Map.get(slots, named), do: schema),
        bindings: Map.get(context.bindings, named, %{})
      }
    end
  end

  defp written(group, _table, nil), do: group
  defp written(group, table, about), do: Events.write(group, table, about)

  # Each panel's rows are the table's rows holding its value, kept by the `filter` step
  # over the packed columns (spec/12 §3), never gathered as rows and packed again.
  defp group(layer, checked, table, %Model{module: Facet} = model, picked, pipeline) do
    by = model.node |> Map.get(:facet, %{}) |> Map.get(:by)

    Enum.reduce_while(Facet.panels(model), {:ok, {:panels, %{}}}, fn %{value: value},
                                                                     {:ok, {:panels, acc}} ->
      with {:ok, subset} <- panel(pipeline, table, by, value),
           {:ok, group} <- layer.module.draw(checked, subset, model.panel_model) do
        group = written(group, subset, picked)
        {:cont, {:ok, {:panels, Map.put(acc, value, [group])}}}
      else
        {:error, faults} -> {:halt, {:error, faults}}
      end
    end)
  end

  defp group(layer, checked, table, model, picked, _pipeline) do
    with {:ok, group} <- layer.module.draw(checked, table, model) do
      case Clip.layer(model, written(group, table, picked)) do
        %Element{} = clipped -> {:ok, clipped}
        {:error, faults} -> {:error, faults}
      end
    end
  end

  # Each layer whose channels read a column its steps make has its leading data steps
  # (those that need no frame and no projection) run over its slot's table before the
  # frames are realized, keyed `{:layer, index}`, so a scale
  # inferring its domain reads the columns those steps make: a stack's `y0` and `y1`, a
  # bin's edges (spec/03 §2.3, spec/05 §5.1). They run through the value's pipeline,
  # checked when the value was made (`checked/1`), so a delivery checks nothing, and its
  # cache holds their chunk parts for the layer's whole run after realization.
  defp stepped(%Value{cache: %Pipeline{} = pipeline, compiled: compiled} = value, tables) do
    layers =
      for layer <- compiled.layers,
          table = Map.get(tables, layer.slot),
          table != nil,
          made?(layer, table),
          {steps, context} = data_run(pipeline, value.context, layer, compiled),
          steps != [],
          do: {layer, %{steps: steps, table: table, context: context}}

    case layers do
      [] ->
        {%{}, pipeline}

      _some ->
        base = %{now: value.context.now, sources: %{}}

        case Pipeline.run(pipeline, Enum.map(layers, &elem(&1, 1)), base) do
          {answers, %Pipeline{} = run} ->
            stepped =
              for {{layer, _run}, {:ok, table}} <- Enum.zip(layers, answers),
                  into: %{},
                  do: {{:layer, layer.index}, table}

            {stepped,
             %{pipeline | checked: Map.merge(pipeline.checked, run.checked), cache: run.cache}}

          {:error, _faults} ->
            {%{}, pipeline}
        end
    end
  end

  defp stepped(_value, _tables), do: {%{}, nil}

  # The bound view a geographic frame shows (spec/03 §8.4), `nil` for the fit or a setting
  # that is no box (its fault is `bound/3`'s).
  defp view(%Value{settings: settings}) do
    case Macaw.Frame.Coordinates.Geographic.view_box(Map.get(settings || %{}, "view")) do
      {:ok, box} -> box
      :error -> nil
    end
  end

  # Whether a layer's channels read a column its slot's table lacks: one its steps make.
  defp made?(layer, table) do
    names = Table.names(table)

    Enum.any?(layer.channels, fn {_channel, reading} ->
      case Layer.Channel.field(reading) do
        field when is_binary(field) -> field not in names
        _constant -> false
      end
    end)
  end

  # The drawing's clip and mask definitions scoped to the Frame's instance, each written
  # once (spec/01 §4.1, macaw_component 02: an id in a component's markup is its
  # instance's): the renderer names a clip by its shape's hash (spec/10 §3.1), so two
  # clipped layers of one frame name one clip, and two Frames on a page clipping equal
  # plots would share it.
  defp scoped(svg, instance) when is_binary(instance) and instance != "" do
    if clips?(svg), do: scoped_ids(svg, instance), else: svg
  end

  defp scoped(svg, _instance), do: svg

  defp scoped_ids(svg, instance) do
    prefixed = Regex.replace(~r/\bmw-(clip|mask)-/, svg, "#{instance}-mw-\\1-")

    {kept, _seen} =
      ~r/<(clipPath|mask) id="([^"]+)".*?<\/\1>/s
      |> Regex.split(prefixed, include_captures: true)
      |> Enum.map_reduce(MapSet.new(), fn part, seen ->
        case Regex.run(~r/\A<(?:clipPath|mask) id="([^"]+)"/, part, capture: :all_but_first) do
          [id] -> if MapSet.member?(seen, id), do: {"", seen}, else: {part, MapSet.put(seen, id)}
          nil -> {part, seen}
        end
      end)

    IO.iodata_to_binary(kept)
  end

  # Whether the markup names a clip or a mask at all: a drawing that names none is
  # handed on as it is, so a draw scans its markup once and compiles no pattern.
  defp clips?(svg), do: :binary.match(svg, ["mw-clip-", "mw-mask-"]) != :nomatch

  # A layer whose spatial steps make a column a scale reads (a hexbin's count, a layout's
  # branch, spec/04 §7) is known only once its steps ran in its frame: the frames are
  # realized again over those layers' tables, keyed `{:layer, index}`, so a scale
  # inferring its domain reads them (a hexbin's count through its color scale), and the
  # layers are drawn again in the models realized; their steps do not run again. A frame's
  # plot and projection follow from its slots, never from these columns, so the steps'
  # pixels stay where they were drawn.
  defp late(
         %Value{compiled: compiled, cache: %Pipeline{registry: registry}} = value,
         models,
         layers,
         tables,
         served,
         resolve
       ) do
    by_index = Map.new(compiled.layers, &{&1.index, &1})

    late =
      for entry <- layers,
          layer = Map.fetch!(by_index, entry.index),
          table = Map.get(tables, layer.slot),
          table != nil,
          spatial?(registry, layer.steps),
          scaled_made?(compiled, layer, table),
          into: %{},
          do: {{:layer, entry.index}, entry.table}

    if late == %{} do
      {models, layers, []}
    else
      case Compile.realize(
             compiled,
             Map.merge(tables, late),
             value.context.size,
             served,
             view(value)
           ) do
        {:ok, models} ->
          {drawn, faults} =
            Enum.map_reduce(layers, [], fn entry, faults ->
              layer = Map.fetch!(by_index, entry.index)

              case drawn(
                     value,
                     layer,
                     entry.table,
                     Map.fetch!(models, entry.frame),
                     entry.target,
                     resolve
                   ) do
                {:ok, again} -> {again, faults}
                {:error, found} -> {entry, faults ++ found}
              end
            end)

          {models, drawn, faults}

        {:error, faults} ->
          {models, layers, faults}
      end
    end
  end

  defp late(_value, models, layers, _tables, _served, _resolve), do: {models, layers, []}

  # Whether a layer reads a column its slot's table lacks through a scale: a channel that
  # is no pixel, or its style's color bound to a field.
  defp scaled_made?(compiled, layer, table) do
    names = Table.names(table)

    channels =
      for {channel, reading} <- layer.channels,
          Map.get(layer.scales, channel) not in [nil, :pixels],
          field = Layer.Channel.field(reading),
          is_binary(field),
          do: field

    node = get_in(compiled.styles, [:sites, layer.style, :node]) || %{}

    colors =
      for part <- [:fill, :stroke],
          field <- [color_field(Map.get(node, part))],
          is_binary(field),
          do: field

    Enum.any?(channels ++ colors, &(&1 not in names))
  end

  defp color_field({:field, f}), do: f
  defp color_field(%{color: {:field, f}}), do: f
  defp color_field(_value), do: nil

  defp spatial?(registry, steps) do
    Enum.any?(steps, fn
      %{"op" => op} ->
        case Macaw.Data.Operations.transform(registry, op) do
          {:ok, module} -> module.needs() != []
          _unknown -> false
        end

      _other ->
        false
    end)
  end

  # A layer's leading data steps and the context they run in: its slot's schema read by
  # its roles, and nothing of a frame, so a step bound to the plot's width ends them. In
  # a layout frame a hierarchy, sankey or chord step runs too, over a nominal frame: what
  # a scale infers from its rows (a node's `id`, a `branch`, a flow's `source`) does not
  # depend on the plot, while every position a layout frame reads is pixels (spec/03 §9.3);
  # so does one in any frame that gives the step its own `size` (a sunburst's angles and
  # depths).
  @nominal %{width: 100, height: 100, center: [50, 50]}
  @laid ~w(tree cluster pack partition treemap sankey chord)

  defp data_run(%Pipeline{registry: registry}, context, layer, compiled) do
    layout? = layout_frame?(compiled, layer.frame)

    steps =
      Enum.take_while(layer.steps, fn
        %{"op" => op} = step ->
          case Macaw.Data.Operations.transform(registry, op) do
            {:ok, module} ->
              (module.needs() == [] or (op in @laid and (layout? or sized?(step)))) and
                "plot" not in Map.values(step)

            _unknown ->
              false
          end

        _other ->
          false
      end)

    schema = context.schemas |> Value.by_role(context.bindings) |> Map.get(layer.slot)
    laid? = Enum.any?(steps, &(&1["op"] in @laid))
    # A step laid out here sizes its boxes by the Frame's measurer, as one run over a model does.
    run = %{schema: schema, measurer: Map.get(compiled.context, :measurer)}
    {steps, if(laid?, do: Map.put(run, :frame, @nominal), else: run)}
  end

  # A layout step given its own `size` lays out the same in any frame.
  defp sized?(%{"size" => [w, h]}) when is_number(w) and is_number(h), do: true
  defp sized?(_step), do: false

  defp layout_frame?(%{model: %{} = model}, frame) do
    case Map.get(model, frame) do
      %{name: name} -> Macaw.Base.Names.name(name) == "layout"
      _none -> false
    end
  end

  defp layout_frame?(_compiled, _frame), do: false

  defp panel(%Pipeline{registry: registry}, table, by, value) do
    node = %{"op" => "filter", "field" => to_string(by), "test" => :eq, "value" => value}

    case Macaw.Data.Operations.apply(registry, [node], table, %{}) do
      {:ok, subset} -> {:ok, subset}
      {:error, faults} -> {:error, for({path, reason} <- faults, do: {[:facet | path], reason})}
    end
  end

  defp at(layer, [:layers | _] = path) when is_map(layer), do: path
  defp at(layer, path), do: [:layers, layer.index | path]

  # Each frame's furniture around its layers, placed at its box in the component.
  defp frames(%Value{compiled: compiled, context: context}, models, layers, resolve) do
    labels = Macaw.Frame.Labels.shown(Map.get(compiled.design, :labels))

    models
    |> Enum.sort_by(fn {name, _model} -> name end)
    |> Enum.map_reduce([], fn {name, model}, faults ->
      mine = for l <- layers, l.frame == name, do: l

      # With a layer on a canvas, a tile layer is the backdrop beneath it (spec/10 §2.6, §8),
      # drawn apart from the SVG over the canvases.
      layered? = Enum.any?(layers, &(&1.target != :svg))

      groups =
        for %{group: %Element{} = group, order: order, target: :svg} = l <- mine,
            not (layered? and l.kind == "tiles"),
            do: {group, order}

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
        mode: resolve,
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

  # A new drawing's binary segments tokened (`Macaw.Frame.Value.Segments`): a segment the
  # held drawing carried with the same bytes keeps its token.
  defp tokened(drawing, held, token),
    do: {Macaw.Frame.Value.Segments.tokened(drawing, held, token), token}

  # The drawing's token (§4.4): the first twelve hex digits of a digest of what it is drawn
  # from — each slot's table by content (never its chunking), the size, the document, the
  # variables, the selection and the warm layouts a tick moves.
  defp token(%Value{} = value, layouts) do
    of = %{
      # A table's canonical term: equal exactly when its content is, and of whole
      # canonical chunks read from the digests they keep, so a long holding costs its
      # chunks, not its rows (spec/05 §8.2).
      "tables" =>
        Map.new(value.slots, fn {slot, %{table: t}} -> {slot, hashed(Table.canonical(t))} end),
      "size" => Tuple.to_list(value.context.size),
      "document" => value.compiled_for.digest,
      "variables" => hashed(value.compiled.values),
      "selection" => hashed(value.selection),
      "layouts" => hashed(layouts)
    }

    case Macaw.Base.Encoding.digest(of) do
      {:ok, digest} -> binary_part(digest, 0, 12)
      {:error, _faults} -> value.token
    end
  end

  defp hashed(term),
    do:
      :sha256
      |> :crypto.hash(:erlang.term_to_binary(term, [:deterministic]))
      |> Base.encode16(case: :lower)
end
