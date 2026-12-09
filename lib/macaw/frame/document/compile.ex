defmodule Macaw.Frame.Document.Compile do
  @moduledoc false
  # Compilation (spec/02 §12), copied from visualize's `Visualize.Chart.Compiled.new/3` and
  # `Visualize.Chart.compile/2`: the nine steps, each reporting every fault it finds and
  # stopping the steps after it, so a binding fault is never mixed with a validator fault.
  # Steps 1–5 run once per document change (`run/3`); steps 6–9 (`derive/1`) run again for
  # what a transition reaches (`bound/3`, `schema/3`); `size/2` is the size-dependent part.
  #
  # Layer kinds are the registry's `layers` entry, macaw_frame's own sixteen
  # (`Macaw.Frame.Layers`, spec/04) when the registry lists none.

  alias Macaw.Draw.Render.Motion
  alias Macaw.Frame.{Compiled, Coordinates, Style, Text, Writes}
  alias Macaw.Frame.Document
  alias Macaw.Frame.Document.{Apply, Choice, Facts, Migration, Schema}
  alias Macaw.Frame.Document.Validator.Generators
  alias Macaw.Frame.Style.{Defaults, Inherited, Parts}
  alias Macaw.Base.{Fault, Names}
  alias Macaw.Layers.{Theme, Var}

  @options [:vars, :fetch, :registry, :generators, :urls, :profile, :limits, :ceiling] ++
             [:motion, :themes]
  @default_ceiling 1000
  @default_size {600, 400}

  # -- steps 1–5 ---------------------------------------------------------------------------

  @doc false
  @spec run(term(), term(), term()) :: {:ok, Compiled.t()} | {:error, [Fault.t(), ...]}
  def run(design, context, opts) do
    with :ok <- options(opts),
         {:ok, context} <- context(context),
         {:ok, registry} <- registry(opts),
         {:ok, generators} <- Generators.options(opts),
         {:ok, flat, missing} <- flatten(design, Keyword.get(opts, :fetch)),
         {:ok, resolved, values, bound} <- Apply.variables(flat, Keyword.get(opts, :vars, %{})),
         {:ok, read} <- facts(resolved, context.schemas, context.colors),
         {:ok, theme} <- theme(read, context, Keyword.get(opts, :themes, %{})),
         {:ok, checked} <-
           validate(read, registry, Keyword.merge(opts, generators) ++ judged(context, theme)) do
      # The Frame's measurer, resolved once in the theme's font (spec/01 §2.4): every text
      # the Frame lays out measures on it.
      context = %{context | measurer: Text.in_font(context.measurer, theme.font_family)}

      compiled = %Compiled{
        design: checked,
        template: flat,
        values: values,
        bound: bound,
        missing: missing,
        theme: theme,
        contract: Facts.contract(resolved),
        versions: Map.new(context.schemas, fn {slot, schema} -> {slot, schema.version} end),
        context: context,
        options: %{
          ceiling: Keyword.get(opts, :ceiling, @default_ceiling),
          motion: Keyword.get(opts, :motion, :full),
          registry: Keyword.get(generators, :generators) || %{},
          kinds: Map.get(registry, :layers),
          models: registry.models,
          digests: %{
            layers: digest(Map.get(registry, :layers)),
            models: digest(registry.models),
            generators: digest(Keyword.get(generators, :generators))
          }
        }
      }

      with {:ok, compiled} <- derive(compiled), do: size(compiled, context.size)
    end
  end

  defp options(opts) when is_list(opts) do
    faults =
      Enum.flat_map(opts, fn
        {key, value} when key in @options -> option(key, value)
        {key, _value} when is_atom(key) -> [{[key], :unknown_key}]
        other -> [{[:opts], {:type, {:keyword, other}}}]
      end)

    if faults == [], do: :ok, else: {:error, Fault.sort(faults)}
  end

  defp options(_opts), do: {:error, [{[:opts], {:type, :keyword}}]}

  defp option(:vars, vars) when is_map(vars), do: []
  defp option(:vars, _vars), do: [{[:vars], {:type, :map}}]
  defp option(:fetch, fetch) when is_function(fetch, 1) or is_nil(fetch), do: []
  defp option(:fetch, _fetch), do: [{[:fetch], {:type, :function}}]
  defp option(:registry, registry) when is_map(registry) and not is_struct(registry), do: []
  defp option(:registry, _registry), do: [{[:registry], {:type, :registry}}]
  defp option(:ceiling, n) when is_integer(n) and n > 0, do: []
  defp option(:ceiling, _n), do: [{[:ceiling], {:type, :pos_integer}}]
  defp option(:motion, motion) when motion in [:full, :reduce], do: []
  defp option(:motion, _motion), do: [{[:motion], {:enum, [:full, :reduce]}}]
  defp option(:themes, themes) when is_map(themes), do: []
  defp option(:themes, _themes), do: [{[:themes], {:type, :map}}]
  defp option(_key, _value), do: []

  # The component context's fields compilation reads (a `Macaw.Component.Context` once
  # macaw_component joins with the Frame, #11): its theme, size, sync group, units, zone,
  # text measurer, each slot's schema, and whether the Frame draws standalone.
  defp context(%{} = context) do
    theme = Map.get(context, :theme)
    size = Map.get(context, :size, @default_size)
    schemas = Map.get(context, :schemas, %{})
    colors = Map.get(context, :colors, %{})

    {measurer, measurer_faults} =
      case Text.measurer(Map.get(context, :metrics), theme) do
        {:ok, measurer} -> {measurer, []}
        {:error, faults} -> {nil, for({path, reason} <- faults, do: {[:context | path], reason})}
      end

    faults =
      if(theme == nil or is_struct(theme, Theme),
        do: [],
        else: [{[:context, :theme], {:type, :theme}}]
      ) ++
        if(size?(size), do: [], else: [{[:context, :size], {:type, :size}}]) ++
        if(schemas?(schemas), do: [], else: [{[:context, :schemas], {:type, :schemas}}]) ++
        if(colors?(colors), do: [], else: [{[:context, :colors], {:type, :colors}}]) ++
        measurer_faults

    if faults == [] do
      {:ok,
       %{
         theme: theme || Theme.default(),
         themed: theme != nil,
         size: size,
         schemas: Names.keys(schemas),
         colors: Names.keys(colors),
         sync: Map.get(context, :sync),
         units: Map.get(context, :units),
         zone: Map.get(context, :zone),
         measurer: measurer,
         standalone: Map.get(context, :standalone, false) == true
       }}
    else
      {:error, faults}
    end
  end

  defp context(_context), do: {:error, [{[:context], {:type, :context}}]}

  defp size?({w, h}), do: is_number(w) and is_number(h) and w > 0 and h > 0
  defp size?(_size), do: false

  defp schemas?(schemas) when is_map(schemas),
    do: Enum.all?(schemas, fn {_slot, s} -> is_struct(s, Macaw.Data.Schema) end)

  defp schemas?(_schemas), do: false

  # The page's colors for a field's values, `%{field => %{value => color}}`, as the
  # component context carries them (macaw_component#101): a map of maps. Its colors were
  # judged by the context that carried them.
  defp colors?(colors) when is_map(colors) and not is_struct(colors),
    do: Enum.all?(colors, fn {_field, values} -> is_map(values) and not is_struct(values) end)

  defp colors?(_colors), do: false

  # The registry a Frame module fixes: its layer kinds and its models (macaw_frame's own
  # when it lists none), operations and the step context.
  defp registry(opts) do
    registry = Keyword.get(opts, :registry, %{})

    registry =
      if is_map(registry) and not Map.has_key?(registry, :layers) do
        {:ok, layers} = Macaw.Frame.Layers.registry([])
        Map.put(registry, :layers, layers.kinds)
      else
        registry
      end

    case Map.get(registry, :models) do
      nil ->
        {:ok, models} = Coordinates.registry([])
        {:ok, Map.put(registry, :models, models)}

      models when is_map(models) ->
        {:ok, registry}

      _other ->
        {:error, [{[:registry, :models], {:type, :registry}}]}
    end
  end

  defp digest(nil), do: nil
  defp digest(term), do: :erlang.phash2(term)

  # Step 1: a composite flattened through `fetch:`; any other fragment canonical.
  defp flatten(design, fetch) when is_map(design) and not is_struct(design) do
    fetch = fetch || fn _id -> :error end

    case Document.flatten(design, fetch) do
      {:ok, flat, %{missing: missing}} -> {:ok, flat, missing}
      {:error, {:cycle, chain}} -> {:error, [{[], {:cycle, chain}}]}
      {:error, faults} -> {:error, faults}
    end
  end

  defp flatten(_design, _fetch), do: {:error, [{[], {:type, {:node, :design}}}]}

  # Step 3: every fact read from the schema the context binds to its slot.
  defp facts(design, schemas, colors) do
    case Facts.facts(design) do
      [] -> {:ok, design}
      _some -> Facts.resolve(design, schemas, colors)
    end
  end

  # The theme a typed color's name is judged against: the one the design draws in, when
  # the context gives it. Without one (`Macaw.Frame.declarations/1`, a design read with no
  # context) the theme is the host's and unknown, so a well-formed name is not refused.
  defp judged(%{themed: true}, theme), do: [theme: theme]
  defp judged(_context, _theme), do: []

  # Step 4: the whole validated with the registries, the generator registry, the URL
  # policy, the profile and the theme it draws in (step 5, chosen first), so every typed
  # color's name is one that theme resolves (spec/02 §3.2): never a substituted color.
  defp validate(design, registry, opts) do
    Document.check(
      design,
      Keyword.take(opts, [:urls, :profile, :generators, :theme]) ++ [registry: registry]
    )
  end

  # Step 5: the theme it draws in. On a page the context's, the design's masked;
  # standalone the design's over the context's: a built-in or host-resolved name, or a
  # theme node merged over the context's theme.
  defp theme(design, %{standalone: false} = context, _themes) do
    _masked = Map.get(design, :theme)
    {:ok, context.theme}
  end

  defp theme(design, context, themes) do
    case Map.get(design, :theme) do
      nil ->
        {:ok, context.theme}

      name when is_binary(name) ->
        case Theme.builtin(name) || Map.get(themes, name) do
          %Theme{} = theme -> {:ok, theme}
          _none -> {:error, [{[:theme], {:unknown_theme, name}}]}
        end

      %{} = node ->
        case Theme.merge(context.theme, node) do
          {:ok, theme} -> {:ok, theme}
          {:error, faults} -> {:error, for({p, r} <- faults, do: {[:theme | p], r})}
        end
    end
  end

  # -- steps 6–9 ---------------------------------------------------------------------------

  @doc false
  # Kinds and models, styles, scales, regions and declarations from the compiled design.
  @spec derive(Compiled.t()) :: {:ok, Compiled.t()} | {:error, [Fault.t(), ...]}
  def derive(%Compiled{design: design} = compiled) do
    frames = Map.get(design, :frames, %{})

    with {:ok, model} <- models(frames, compiled.options.models) do
      layers = layers(design, frames, model, compiled.options.kinds)
      sites = sites(design, frames, layers, compiled.theme)
      scales = scales(design, frames, layers, model)

      {motion, motion_faults} = motion(sites)

      compiled = %{
        compiled
        | model: model,
          layers: layers,
          styles: %{sites: sites, paints: paints(design, sites), motion: motion},
          scales: scales,
          regions: regions(frames, layers, scales, compiled.options.ceiling),
          faults: motion_faults ++ resolution_faults(sites)
      }

      {:ok, compiled}
    end
  end

  # Step 6: each frame's model module from the registry by its kind's spelling.
  defp models(frames, registry) do
    {model, faults} =
      Enum.reduce(frames, {%{}, []}, fn {name, frame}, {acc, faults} ->
        case Coordinates.fetch(registry, Map.get(frame, :kind)) do
          {:ok, module} ->
            {Map.put(acc, name, %{module: module, name: Map.get(frame, :kind), node: frame}),
             faults}

          :error ->
            {acc,
             [{[:frames, name, :kind], {:unknown, :coordinates, Map.get(frame, :kind)}} | faults]}
        end
      end)

    if faults == [], do: {:ok, model}, else: {:error, Fault.sort(faults)}
  end

  # Step 6: each layer's kind module, its channels and the scale each reads through its
  # frame's model and its renames, its slot and checked steps.
  defp layers(design, frames, model, kinds) do
    one = if map_size(frames) == 1, do: frames |> Map.keys() |> hd()

    design
    |> Map.get(:layers, [])
    |> Enum.with_index()
    |> Enum.reject(fn {layer, _i} -> is_map(layer) and Map.get(layer, :show) == false end)
    |> Enum.map(fn {layer, i} ->
      frame = Map.get(layer, :frame) || one
      kind = Map.get(layer, :kind)
      module = if is_map(kinds), do: Map.get(kinds, kind)
      %{module: model_module} = Map.get(model, frame, %{module: nil})
      frame_node = Map.get(frames, frame, %{})
      renames = Map.get(layer, :scales) || %{}
      channels = Map.get(layer, :channels) || %{}

      %{
        index: i,
        frame: frame,
        kind: kind,
        module: module,
        channels: channels,
        scales:
          Map.new(channels, fn {channel, _reading} ->
            read_as =
              if channel in ["lo", "hi", "dimension"],
                do: Macaw.Frame.Layer.Channel.read_as(kind, channel, channels),
                else: channel

            {channel, channel_scale(model_module, read_as, kind, frame_node, renames)}
          end),
        slot: slot(Map.get(layer, :data)),
        steps: steps(Map.get(layer, :data)),
        offset: Map.get(layer, :offset) || %{},
        style: [:layers, i, :style],
        label: Map.get(layer, :label),
        tooltip: Map.get(layer, :tooltip),
        events: events(Map.get(layer, :tooltip)),
        render: Map.get(layer, :render) || :auto,
        budget: if(module && function_exported?(module, :budget, 2), do: :hint, else: nil),
        node: layer
      }
    end)
  end

  defp channel_scale(nil, _channel, _kind, _frame, _renames), do: nil

  defp channel_scale(module, channel, kind, frame, renames) do
    case module.channel_scale(channel, kind, frame) do
      :pixels -> :pixels
      family -> Map.get(renames, family, family)
    end
  end

  defp slot(slot) when is_binary(slot), do: slot
  defp slot(%{slot: slot}), do: slot
  defp slot(_data), do: nil

  defp steps(%{steps: steps}) when is_list(steps), do: steps
  defp steps(_data), do: []

  defp events(%{} = tooltip),
    do: Enum.filter([Map.get(tooltip, :event), Map.get(tooltip, :context_event)], &is_binary/1)

  defp events(_tooltip), do: []

  # Step 7: every site's stack laid over its containers' defaults (§3.5–§3.8) once, its
  # per-datum entries kept to run per row.
  defp sites(design, frames, layers, theme) do
    styles = Map.get(design, :styles) || %{}
    design_defaults = Map.get(design, :defaults)

    layer_sites =
      Enum.flat_map(layers, fn layer ->
        frame_defaults = frames |> Map.get(layer.frame, %{}) |> Map.get(:defaults)

        containers = [
          theme: theme.defaults,
          design: design_defaults,
          frame: frame_defaults,
          layer: Map.get(layer.node, :defaults)
        ]

        [{[:layers, layer.index, :style], Map.get(layer.node, :style), layer.kind, containers}] ++
          case layer.label do
            %{} = label ->
              [{[:layers, layer.index, :label, :style], Map.get(label, :style), nil, containers}]

            _none ->
              []
          end
      end)

    frame_sites =
      Enum.flat_map(frames, fn {name, frame} ->
        containers = [
          theme: theme.defaults,
          design: design_defaults,
          frame: Map.get(frame, :defaults)
        ]

        axes =
          for {axis, j} <- Enum.with_index(Map.get(frame, :axes) || []),
              do:
                {[:frames, name, :axes, j, :style], Map.get(axis, :style), nil,
                 containers ++ [axis: Map.get(axis, :defaults)]}

        legend =
          case Map.get(frame, :legend) do
            %{} = legend ->
              [{[:frames, name, :legend, :style], Map.get(legend, :style), nil, containers}]

            _none ->
              []
          end

        axes ++ legend
      end)

    label_sites =
      for {label, k} <- Enum.with_index(Map.get(design, :labels) || []) do
        frame_defaults = frames |> Map.get(Map.get(label, :frame), %{}) |> Map.get(:defaults)

        {[:labels, k, :style], Map.get(label, :style), nil,
         [
           theme: theme.defaults,
           design: design_defaults,
           frame: frame_defaults,
           label: Map.get(label, :defaults)
         ]}
      end

    Map.new(layer_sites ++ frame_sites ++ label_sites, fn {path, stack, kind, containers} ->
      {path, site(styles, stack, kind, containers, theme)}
    end)
  end

  defp site(styles, stack, kind, containers, theme) do
    inherited = %Inherited{
      style: Defaults.layer(for({_name, node} <- containers, node != nil, do: node), kind),
      theme: theme
    }

    # Per-datum entries lay nothing here: a generator is called per row, by `Compiled.site/4`.
    node = Style.stack(styles, stack, inherited, generators: %{})
    per_datum = Enum.filter(List.wrap(stack), &per_datum?/1)

    resolved =
      case Style.resolve(node, theme, :css) do
        {:ok, style} -> {:ok, style}
        {:error, faults} -> {:error, faults}
      end

    %{
      stack: stack,
      kind: kind,
      containers: Enum.reject(containers, fn {_name, node} -> is_nil(node) end),
      inherited: inherited,
      node: node,
      per_datum: per_datum,
      resolved: resolved
    }
  end

  defp per_datum?({:field, _field}), do: true
  defp per_datum?({:generate, _name, _args}), do: true
  defp per_datum?(_entry), do: false

  defp resolution_faults(sites) do
    for {path, %{resolved: {:error, faults}}} <- sites,
        {at, reason} <- faults,
        do: {path ++ at, reason}
  end

  # Paints written in place and the design's definitions, for the frame's definitions.
  defp paints(design, sites) do
    in_place =
      for {path, %{node: node}} <- sites,
          {part, %{} = value} <- node,
          part in [:fill, :stroke],
          match?(%{type: t} when t in [:linear, :radial, :hatch], Map.get(value, :paint, value)),
          into: %{},
          do: {path ++ [part], Map.get(value, :paint, value)}

    %{defs: Map.get(design, :defs) || %{}, in_place: in_place}
  end

  # Motion parts into the generated stylesheet (10 §5).
  defp motion(sites) do
    styles =
      for {_path, %{resolved: {:ok, style}}} <- sites, do: Macaw.Frame.Style.Motion.drawn(style)

    case Motion.sheet(styles) do
      {css, classes} when is_binary(css) ->
        {%{css: css, classes: classes}, []}

      {:error, faults} ->
        {%{css: "", classes: %{}}, for({p, r} <- faults, do: {[:styles | p], r})}
    end
  end

  # Step 8: each frame's scales: the node, whether its domain is fixed, the channels it reads.
  defp scales(design, frames, layers, model) do
    Map.new(frames, fn {name, frame} ->
      nodes =
        case Macaw.Frame.Scales.nodes(frame, design, [:frames, name]) do
          {:ok, nodes} -> nodes
          {:error, _faults} -> %{}
        end

      reads =
        for layer <- layers,
            layer.frame == name,
            {channel, scale} <- layer.scales,
            is_binary(scale),
            do: {scale, {layer.index, channel}}

      {name,
       Map.new(nodes, fn {scale, node} ->
         {scale,
          %{
            node: node,
            fixed: not Macaw.Frame.Scales.infers?(Map.get(node, :domain, :auto)),
            reads: for({^scale, read} <- reads, do: read),
            realized: nil,
            model: Map.get(model, name, %{}) |> Map.get(:name)
          }}
       end)}
    end)
  end

  # Step 9: the regions in drawing order, static or dynamic with the reason, and each
  # layer's target rule.
  defp regions(frames, layers, scales, ceiling) do
    Enum.flat_map(Coordinates.order(frames), fn name ->
      frame = Map.fetch!(frames, name)
      frame_scales = Map.get(scales, name, %{})
      inferring = for {s, %{fixed: false}} <- frame_scales, do: s
      axes = Map.get(frame, :axes) || []
      own = Enum.filter(layers, &(&1.frame == name))

      if Map.get(frame, :kind) == "facet" do
        [region(name, :panels, :facet)]
      else
        grid_scales = for(%{grid: true, scale: s} <- axes, s in inferring, do: s) |> Enum.uniq()

        layer_regions =
          own
          |> Enum.sort_by(&beneath/1)
          |> Enum.map(fn layer ->
            Map.merge(region(name, {:layer, layer.index}, :data), %{
              targets: targets(layer.module),
              render: layer.render,
              ceiling: ceiling
            })
          end)

        [region(name, :grid, inferred(grid_scales))] ++
          layer_regions ++
          for(
            {axis, j} <- Enum.with_index(axes),
            do:
              region(
                name,
                {:axis, j},
                inferred(Enum.filter([Map.get(axis, :scale)], &(&1 in inferring)))
              )
          ) ++
          legend_region(name, Map.get(frame, :legend), inferring)
      end
    end)
  end

  defp beneath(%{module: module}) when is_atom(module) and module != nil do
    if function_exported?(module, :order, 0) and module.order() == :beneath, do: 0, else: 1
  end

  defp beneath(_layer), do: 1

  defp targets(nil), do: [:svg]

  defp targets(module) do
    if function_exported?(module, :targets, 0), do: module.targets(), else: [:svg]
  end

  defp legend_region(name, %{scale: scale}, inferring),
    do: [region(name, :legend, inferred(Enum.filter([scale], &(&1 in inferring))))]

  defp legend_region(_name, _legend, _inferring), do: []

  defp inferred([]), do: nil
  defp inferred(scales), do: {:inferred, scales}

  defp region(frame, region, reason),
    do: %{frame: frame, region: region, dynamic: reason != nil, reason: reason}

  # -- the size-dependent part (§12.2) -------------------------------------------------------

  @doc false
  @spec size(Compiled.t(), {number(), number()}) ::
          {:ok, Compiled.t()} | {:error, [Fault.t(), ...]}
  def size(%Compiled{} = compiled, size) do
    with {:ok, models} <- realize(compiled, %{}, size) do
      scales =
        Map.new(compiled.scales, fn {frame, scales} ->
          realized = models |> Map.get(frame) |> then(&if(&1, do: &1.scales, else: %{}))

          {frame,
           Map.new(scales, fn {name, scale} ->
             {name, %{scale | realized: if(scale.fixed, do: Map.get(realized, name))}}
           end)}
        end)

      compiled = %{
        compiled
        | size: size,
          models: models,
          scales: scales,
          ticks: ticks(compiled.design, models)
      }

      {:ok, %{compiled | declarations: declarations(compiled, Map.get(compiled.context, :sync))}}
    end
  end

  @doc false
  # Every frame's model realized over the slots' tables (`%{slot => Macaw.Data.Table}`,
  # none for a realization without data) at `size`: what the theme sheet draws its
  # fixed samples from; a Frame's realization is #11's.
  # `view` is the Frame's bound view (spec/03 §8.4), a box every geographic frame shows.
  @spec realize(Compiled.t(), map(), {number(), number()}, map(), map() | nil) ::
          {:ok, %{String.t() => Coordinates.Model.t()}} | {:error, [Fault.t(), ...]}
  def realize(%Compiled{} = compiled, tables, size, served \\ %{}, view \\ nil) do
    registry =
      Map.new(compiled.model, fn {_name, %{name: kind, module: module}} -> {kind, module} end)

    opts = [
      size: size,
      theme: compiled.theme,
      layout: Map.get(compiled.design, :layout),
      sync: Map.get(compiled.context, :sync),
      units: Map.get(compiled.context, :units),
      zone: Map.get(compiled.context, :zone),
      measurer: Map.get(compiled.context, :measurer),
      styles: Map.get(compiled.design, :styles) || %{},
      # The models a facet resolves its inner model in: the Frame module's, as validated,
      # never a registry built again per realization.
      registry: compiled.options.models,
      view: view
    ]

    opts = Enum.reject(opts, fn {_key, value} -> is_nil(value) end)
    Coordinates.realize_all(registry, compiled.design, inputs(compiled, tables, served), opts)
  end

  # What a model realizes from: each frame's layers, each with its slot's table if given
  # (or the table its leading data steps made, keyed `{:layer, index}`), and each slot's
  # served facts (a scale following the window reads its served window, spec/05 §3.2).
  defp inputs(%Compiled{} = compiled, tables, served) do
    schemas = compiled.context |> Map.get(:schemas, %{})
    colors = compiled.context |> Map.get(:colors, %{})

    slots =
      for {slot, table} <- tables, not is_tuple(slot), into: %{} do
        {slot,
         %{
           table: table,
           schema: Map.get(schemas, slot),
           served: Map.get(served, slot, %{}),
           colors: colors
         }}
      end

    frames = compiled.design |> Map.get(:frames, %{}) |> Macaw.Base.Names.keys()

    compiled.layers
    |> Enum.group_by(& &1.frame)
    |> Map.new(fn {frame, layers} ->
      {frame,
       %{
         # The frame's scale nodes as compiled (step 8), so a realization resolves none.
         scale_nodes: %{
           frame: Map.get(frames, frame),
           nodes: Map.new(Map.get(compiled.scales, frame, %{}), fn {s, %{node: n}} -> {s, n} end)
         },
         layers:
           layers
           |> Enum.with_index()
           |> Enum.map(fn {layer, i} ->
             %{
               index: i,
               path: [:layers, layer.index],
               kind: layer.kind,
               channels: layer.channels,
               scales: Map.get(layer.node, :scales) || %{},
               offset: layer.offset,
               colors: colors(Map.get(compiled.styles.sites, layer.style)),
               slot: layer.slot,
               label: layer.label,
               table: Map.get(tables, {:layer, layer.index}, Map.get(tables, layer.slot))
             }
           end),
         slots: slots
       }}
    end)
  end

  defp colors(%{node: node}) do
    for part <- [:fill, :stroke],
        value = Map.get(node, part),
        field = color_field(value),
        field != nil,
        do: field
  end

  defp colors(_site), do: []

  defp color_field({:field, f}), do: f
  defp color_field(%{color: {:field, f}}), do: f
  defp color_field(_value), do: nil

  # Each axis's tick count: its own `ticks` when it gives a number, else derived from its
  # length on the realized plot (06 §17).
  defp ticks(design, models) do
    frames = Map.get(design, :frames, %{})

    Map.new(models, fn {name, model} ->
      axes = frames |> Map.get(name, %{}) |> Map.get(:axes) || []

      {name,
       axes
       |> Enum.with_index()
       |> Map.new(fn {axis, j} -> {j, tick_count(axis, model.plot)} end)}
    end)
  end

  defp tick_count(%{ticks: n}, _plot) when is_integer(n), do: n

  defp tick_count(axis, plot) do
    side = Map.get(axis, :side, :bottom)
    length = if side in [:top, :bottom], do: plot.width, else: plot.height

    case Macaw.Draw.Ticks.tick_count(length, side) do
      n when is_integer(n) -> n
      _fault -> nil
    end
  end

  # -- declarations (§12.3) ------------------------------------------------------------------

  @doc false
  # What the Frame declares from a compiled design at its size; `sync` the cell's group,
  # `nil` for none.
  @spec declarations(Compiled.t(), String.t() | nil) :: keyword()
  def declarations(%Compiled{design: design, models: models, layers: layers} = compiled, sync) do
    interaction = Map.get(design, :interaction) || %{}

    [
      slots: slots(design),
      writes: Writes.union(models),
      local: Macaw.Frame.Local.keys(models, interaction, sync),
      events: frame_events(interaction) ++ layer_events(layers),
      announces: ["point"],
      stylesheets:
        if(compiled.styles.motion.css == "", do: [], else: [compiled.styles.motion.css]),
      proxy_routes: layers |> Enum.flat_map(&routes/1) |> numbered(),
      isolation: :contained
    ]
  end

  defp slots(design) do
    design
    |> Map.get(:slots, %{})
    |> Map.new(fn {name, slot} ->
      types = Map.get(slot, :types) || %{}
      requires = Map.get(slot, :requires) || %{}

      roles =
        for field <- Map.get(slot, :fields) || [], into: %{} do
          required = Map.get(requires, field, [])

          {field,
           %{
             types:
               case Map.get(types, field) do
                 nil -> Schema.column_types()
                 type -> [type]
               end,
             identity: :identity in required,
             window: :window in required,
             optional: field in (Map.get(slot, :optional) || []),
             many: field in (Map.get(slot, :many) || [])
           }}
        end

      {name, %{roles: roles}}
    end)
  end

  defp frame_events(interaction) do
    brush? = Map.get(interaction, :brush) != nil
    zoom? = Map.get(interaction, :zoom) != nil

    Enum.flat_map(
      [
        {Map.get(interaction, :pick) == true, "pick"},
        # A click's position on a geographic frame (spec/01 §5.3, macaw_frame#164).
        {Map.get(interaction, :locate) == true, "locate"},
        {brush?, "brush"},
        {zoom?, "zoom"},
        # A geographic pan's double-click returns the map to its fit (spec/03 §8.4).
        {brush? or zoom? or Map.get(interaction, :pan) == true, "reset"},
        {Map.get(interaction, :pan) == true, "view"}
      ],
      fn {on?, event} -> if on?, do: [event], else: [] end
    )
  end

  defp layer_events(layers), do: layers |> Enum.flat_map(& &1.events) |> Enum.uniq()

  defp routes(%{module: module, node: node}) when is_atom(module) and module != nil do
    if function_exported?(module, :assets, 1) do
      module.assets(node) |> Map.get(:proxy_routes, [])
    else
      []
    end
  end

  defp routes(_layer), do: []

  # Routes of one name and different templates numbered in document order: `"tiles"`,
  # `"tiles-2"`, … (04-layer-kinds §4.16); one template declares one route.
  defp numbered(routes) do
    {named, _seen} =
      Enum.map_reduce(routes, %{}, fn %{name: name} = route, seen ->
        templates = Map.get(seen, name, [])

        cond do
          route.url in templates ->
            {nil, seen}

          templates == [] ->
            {route, Map.put(seen, name, [route.url])}

          true ->
            {%{route | name: "#{name}-#{length(templates) + 1}"},
             Map.put(seen, name, templates ++ [route.url])}
        end
      end)

    Enum.reject(named, &is_nil/1)
  end

  @doc false
  # `Macaw.Frame.Document.declarations/2`: the design compiled with every bindable variable
  # at its default, at the default size and in the default theme, its `local` keys named
  # under the placeholder group `"<group>"` the cell's `sync` setting names.
  @spec design_declarations(term(), term()) :: {:ok, keyword()} | {:error, [Fault.t(), ...]}
  def design_declarations(design, registry) when is_map(registry) and not is_struct(registry) do
    with {:ok, compiled} <- run(design, %{}, registry: registry) do
      {:ok, declarations(compiled, "<group>")}
    end
  end

  def design_declarations(_design, _registry), do: {:error, [{[:registry], {:type, :registry}}]}

  # -- transitions (§12.4) -------------------------------------------------------------------

  @doc false
  @spec bound(Compiled.t(), String.t(), term()) ::
          {:ok, Compiled.t()} | {:error, [Fault.t(), ...]}
  def bound(%Compiled{} = compiled, name, value) do
    values = Map.put(compiled.values, name, value)
    template = Migration.canonical(Map.delete(compiled.template, :vars))

    with {:ok, paths} <- bound_paths(compiled, name),
         :ok <- declared(compiled.design, name, value),
         {:ok, rebound} <- Choice.resolve(Var.bind(Document, template, values)) do
      design =
        Enum.reduce(paths, compiled.design, fn path, design ->
          put_at(design, path, get_at(rebound, path))
        end)

      if Enum.all?(paths, &mark_path?/1) do
        # A variable only a mark's channels read changes what the layer draws and nothing
        # its styles, scales or regions were derived from: the layers take the new nodes,
        # and nothing is derived again (spec/01 §3.5).
        layers =
          Enum.map(compiled.layers, fn layer ->
            node = get_at(design, [:layers, layer.index])
            %{layer | node: node, channels: Map.get(node, :channels) || %{}}
          end)

        {:ok, %{compiled | design: design, values: values, layers: layers}}
      else
        with {:ok, derived} <- derive(%{compiled | design: design, values: values}) do
          size(derived, compiled.size)
        end
      end
    end
  end

  defp mark_path?([:layers, i, :channels, _channel]) when is_integer(i), do: true
  defp mark_path?(_path), do: false

  defp bound_paths(%Compiled{bound: bound}, name) do
    case Map.fetch(bound, name) do
      {:ok, paths} -> {:ok, paths}
      :error -> {:error, [{[:vars, name], {:unknown, :var, name}}]}
    end
  end

  defp declared(design, name, value) do
    declaration =
      design
      |> Map.get(:vars, %{})
      |> Map.get(name, %{})
      |> Map.take([:type, :values, :legal_for])
      |> Map.put_new(:type, :term)

    case Macaw.Frame.ColorType.validate(%{name => declaration}, %{name => value}) do
      {:ok, _values} -> :ok
      {:error, faults} -> {:error, for({p, r} <- faults, do: {[:vars | p], r})}
    end
  end

  @doc false
  @spec schema(Compiled.t(), String.t(), Macaw.Data.Schema.t()) ::
          {:ok, Compiled.t()} | {:error, [Fault.t(), ...]}
  def schema(%Compiled{} = compiled, slot, schema) do
    if Map.get(compiled.versions, slot) == schema.version and
         Map.has_key?(compiled.context.schemas, slot) do
      {:ok, compiled}
    else
      schemas = Map.put(compiled.context.schemas, slot, schema)
      values = compiled.values

      with {:ok, resolved} <- Choice.resolve(Var.bind(Document, compiled.template, values)),
           {:ok, read} <- facts(resolved, schemas, Map.get(compiled.context, :colors, %{})),
           {:ok, checked} <-
             validate(read, %{layers: compiled.options.kinds, models: compiled.options.models},
               generators: compiled.options.registry
             ),
           {:ok, derived} <-
             derive(%{
               compiled
               | design: checked,
                 context: %{compiled.context | schemas: schemas},
                 versions: Map.put(compiled.versions, slot, schema.version)
             }) do
        size(derived, compiled.size)
      end
    end
  end

  # A value at a path of maps and lists, and one written there.
  defp get_at(term, []), do: term
  defp get_at(map, [key | rest]) when is_map(map), do: get_at(Map.get(map, key), rest)

  defp get_at(list, [i | rest]) when is_list(list) and is_integer(i),
    do: get_at(Enum.at(list, i), rest)

  defp get_at(_term, _path), do: nil

  defp put_at(_term, [], value), do: value

  defp put_at(map, [key | rest], value) when is_map(map),
    do: Map.put(map, key, put_at(Map.get(map, key), rest, value))

  defp put_at(list, [i | rest], value) when is_list(list) and is_integer(i),
    do: List.update_at(list, i, &put_at(&1, rest, value))

  defp put_at(term, _path, _value), do: term

  @doc false
  # Every part a site's laid node holds, for `Macaw.Frame.Style.explain/2`.
  @spec parts(map()) :: [atom()]
  def parts(node), do: node |> Parts.normalize() |> Map.keys()
end
