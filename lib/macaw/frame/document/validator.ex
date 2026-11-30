defmodule Macaw.Frame.Document.Validator do
  @moduledoc """
  Every fault of a frame document, by path (spec/02 §10).

  `validate/2` answers `:ok` or `{:error, faults}` with **every** fault, each
  `{path, reason}` (`Macaw.Base.Fault`), ordered by path. The path runs from the design
  to the value: `[:layers, 1, :channels, "y"]`, `[:styles, "series", :stroke]`. A key the
  type does not know stays its string.

  The value is judged in its canonical shape (`Macaw.Frame.Document.Migration.canonical/1`):
  names as strings, so an atom given in Elixir is read by its spelling and every path
  names a design's names as the map form does. For every node, in order: unknown keys;
  required keys; the type of every present value, recursing; enumerations; references
  (a scale against its frame's `scales`, a style against `styles` and the palette, a slot,
  a variable, a field, a paint, a theme slot); then what a node's keys owe each other.

  Options: `profile:` (`:roles`, or `:open` to allow literal colors, §1.6), `layers:` and
  `models:` (the registries a Frame passes, `%{name => module}`; without one a kind's or
  a model's name is not looked up), `generators:` (the host's generator modules, handed to
  `Macaw.Draw.Generators.registry/1`, or a registry it built; its faults are the read's,
  at `[:generators | path]`; without it a generator's name is not looked up, §3.13).

      iex> Macaw.Frame.Document.Validator.validate(%{})
      {:error, [{[:frames], :required}]}
      iex> Macaw.Frame.Document.Validator.validate(%{frames: %{main: %{kind: "cartesian"}}})
      :ok
  """

  alias Macaw.Frame.Document.{Migration, Schema}
  alias Macaw.Frame.Document.Validator.{Context, Cycles, Domain, Generators, Held, Kinds, Types}
  alias Macaw.Base.{Fault, Names}
  alias Macaw.Layers.Var

  @style_kinds [:style, :defaults, :kind_defaults, :paint, :stroke, :font, :text_layout] ++
                 [:effect, :marker, :curve]
  @sites [:meta, :label, :layer, :layer_label, :tooltip, :legend, :axis]

  @doc """
  `:ok`, or every fault of the design ordered by path; `opts` as the module says.
  """
  @spec validate(term(), keyword()) :: :ok | {:error, [Fault.t(), ...]}
  def validate(design, opts \\ [])

  def validate(design, opts) when is_map(design) and not is_struct(design) and is_list(opts) do
    design = design |> Macaw.Frame.Document.Choice.stand_in() |> Migration.canonical()

    with {:ok, opts} <- Generators.options(opts) do
      ctx = Context.design(design, opts)

      case settled(
             node(:design, design, [], ctx) ++ Cycles.faults(design) ++ Domain.faults(design, ctx)
           ) do
        [] -> :ok
        faults -> {:error, Fault.sort(Enum.uniq(faults))}
      end
    end
  end

  def validate(_design, opts) when is_list(opts), do: {:error, [{[], {:type, {:node, :design}}}]}
  def validate(_design, _opts), do: {:error, [{[:opts], {:type, :keyword}}]}

  @doc """
  `:ok`, or every fault of a fragment read as a kind of spec/02 §16.1, **per-kind
  validity**: a design is validated whole; any other kind is the body under its singular
  key (`%{style: node}`, `%{layer: node}`, `%{frames: %{name => node}}`), walked with that
  kind's schema and nothing around it, so no key is required and no reference is looked
  up. A fragment whose shape is not the kind's is `{:type, {:node, kind}}` at `[]`.

      iex> Macaw.Frame.Document.Validator.validate_kind(%{style: %{extends: "elsewhere"}}, :style)
      :ok
  """
  @spec validate_kind(term(), term(), keyword()) :: :ok | {:error, [Fault.t(), ...]}
  def validate_kind(fragment, kind, opts \\ [])

  def validate_kind(design, :design, opts), do: validate(design, opts)

  def validate_kind(%{composite: %{uses: uses}} = fragment, :composite, opts)
      when is_list(uses) and map_size(fragment) == 1 and is_list(opts) do
    composite = fragment.composite

    faults =
      for {use, i} <- Enum.with_index(uses),
          not is_struct(use, Macaw.Layers.Use),
          do: {[:composite, :uses, i], {:type, :use}}

    faults =
      faults ++
        Enum.flat_map(Map.drop(composite, [:uses, :vars, :defaults]), fn {k, _v} ->
          [{[:composite, k], :unknown_key}]
        end) ++
        case Map.get(composite, :defaults) do
          nil -> []
          defaults -> body(:defaults, defaults, [:composite, :defaults], opts)
        end

    if faults == [], do: :ok, else: {:error, Fault.sort(faults)}
  end

  def validate_kind(fragment, kind, opts)
      when is_map(fragment) and not is_struct(fragment) and is_atom(kind) and is_list(opts) do
    case wrapped(fragment, kind) do
      {:ok, key, body} ->
        case settled(body(kind, body, [key], opts)) do
          [] -> :ok
          faults -> {:error, Fault.sort(Enum.uniq(faults))}
        end

      :error ->
        {:error, [{[], {:type, {:node, kind}}}]}
    end
  end

  def validate_kind(_fragment, kind, _opts), do: {:error, [{[], {:type, {:node, kind}}}]}

  # A coordinate model's own checks overlap the document's (a color map on a band scale, a
  # fit with neither field): a model's fault is dropped where the document's own checks
  # already report a fault at its path or under it, so one problem is one fault.
  defp settled(faults) do
    {modeled, own} = Enum.split_with(faults, &match?({_path, {:__model__, _reason}}, &1))

    kept =
      for {path, {:__model__, reason}} <- modeled,
          not Enum.any?(own, fn {at, _reason} -> List.starts_with?(at, path) end),
          do: {path, reason}

    own ++ kept
  end

  # The body of a fragment of `kind`: the singular wrapper's value, or the design key that
  # holds it (`frames`, a name map of one, for a frame).
  defp wrapped(%{frames: frames} = fragment, :frame)
       when map_size(fragment) == 1 and is_map(frames) do
    case Map.to_list(frames) do
      [{name, node}] -> {:ok, [:frames, Names.name(name)], node}
      _other -> :error
    end
  end

  defp wrapped(fragment, kind) do
    case Map.to_list(fragment) do
      [{key, body}] -> if wrapper_kind(key) == kind, do: {:ok, key, body}, else: :error
      _other -> :error
    end
  end

  defp wrapper_kind(:layout), do: :grid
  defp wrapper_kind(key), do: key

  defp body(kind, body, path, opts) do
    path = List.flatten([path])
    ctx = Context.open(opts)

    case Schema.key(:design, kind) do
      %{type: type} when kind in [:theme, :budget, :meta, :interaction, :defaults] ->
        Types.check(type, Migration.canonical(%{kind => body}) |> Map.fetch!(kind), path, ctx)

      _other ->
        node_kind = if kind == :grid, do: :grid, else: kind

        if node_kind in Schema.kinds() and is_map(body) and not is_struct(body),
          do: node(node_kind, Migration.canonical(body, node_kind), path, ctx),
          else: [{path, {:type, {:node, kind}}}]
    end
  end

  # -- nodes --------------------------------------------------------------------------------

  @doc false
  # A node of `kind` at `path`: its unknown keys, its missing required ones, then each
  # present key's own faults.
  @spec node(atom(), map(), Fault.path(), map()) :: [Fault.t()]
  def node(kind, map, path, ctx) do
    ctx = if kind in @sites, do: %{ctx | site: kind}, else: ctx
    ctx = if kind in [:defaults, :kind_defaults], do: %{ctx | no_generators: true}, else: ctx
    specs = specs(kind, map, ctx)
    known = Map.new(specs, &{&1.key, &1})

    unknown =
      for k <- Map.keys(map),
          not Map.has_key?(known, k),
          not open_key?(kind, k),
          do: {path ++ [k], :unknown_key}

    missing =
      for s <- specs,
          s.required,
          not ctx.partial?,
          not Map.has_key?(map, s.key),
          do: {path ++ [s.key], :required}

    present =
      for {k, v} <- map,
          Map.has_key?(known, k),
          do: key(kind, Map.fetch!(known, k), v, path ++ [k], ctx)

    unknown ++
      missing ++
      List.flatten(present) ++ open(kind, map, path, ctx) ++ Held.held(kind, map, path, ctx)
  end

  # The key specs a node is judged by: its table, with the requirements a design's shape
  # adds (a layer's or label's `frame` when there are several frames, §5.1, §6.1).
  defp specs(kind, map, %{frames: frames} = ctx)
       when kind in [:layer, :label] and map_size(frames) > 1 and not ctx.partial? do
    for s <- specs(kind, map, %{ctx | frames: %{}}),
        do: if(s.key == :frame, do: %{s | required: true}, else: s)
  end

  defp specs(:layer, map, ctx), do: Schema.describe(:layer) ++ Kinds.own_specs(map, ctx)

  # A legend of declared values needs no scale (§4.5); an `r` axis placed by its spoke
  # `at` needs no side (§4.4).
  defp specs(:legend, %{values: values}, _ctx) when values != nil, do: optional(:legend, :scale)
  defp specs(:axis, %{at: at}, _ctx) when at != nil, do: optional(:axis, :side)
  defp specs(kind, _map, _ctx), do: Schema.describe(kind)

  defp optional(kind, key),
    do: for(s <- Schema.describe(kind), do: if(s.key == key, do: %{s | required: false}, else: s))

  # A key an open node's owner reads (a channel, an option, a step's option, a defaults
  # node's kind entry): judged by `open/4`, never unknown here.
  defp open_key?(kind, k) when kind in [:channels, :options, :step], do: is_binary(k)
  defp open_key?(kind, k) when kind in [:defaults], do: is_binary(k)
  defp open_key?(_kind, _k), do: false

  # What an open node holds: a channel is a `:channel`, a kind entry of defaults a
  # `:kind_defaults` node; a channel's or option's own key that is no string is unknown.
  defp open(:channels, map, path, ctx) do
    for {k, v} <- map,
        is_binary(k),
        fault <- Types.check(:channel, v, path ++ [k], ctx),
        do: fault
  end

  defp open(:defaults, map, path, ctx) do
    for {k, v} <- map, is_binary(k), fault <- kind_defaults(v, path ++ [k], ctx), do: fault
  end

  defp open(:options, map, path, ctx) do
    for {k, v} <- map, is_binary(k), fault <- Types.check(:term, v, path ++ [k], ctx), do: fault
  end

  defp open(_kind, _map, _path, _ctx), do: []

  defp kind_defaults(v, path, ctx), do: Types.check({:node, :kind_defaults}, v, path, ctx)

  # -- keys ---------------------------------------------------------------------------------

  # An optional node given `nil` is the node left out: what a choice resolves to where a
  # parameter leaves the node out (a map's fit with no slot to fit, §7.5).
  defp key(_kind, %{type: {:node, _node}, required: false, default: nil}, nil, _path, _ctx),
    do: []

  # A style value may be a field binding at any key of a part (§3.2).
  defp key(kind, _spec, {:field, f}, path, ctx) when kind in @style_kinds and is_binary(f),
    do: Types.check(:field_ref, {:field, f}, path, ctx)

  defp key(:design, %{key: :frames} = spec, frames, path, ctx)
       when is_map(frames) and not is_struct(frames) do
    Enum.flat_map(frames, fn
      {name, %{} = frame} when is_binary(name) and not is_struct(frame) ->
        node(:frame, frame, path ++ [name], Context.frame(ctx, name, frame))

      {name, value} ->
        Types.check(spec.type, %{name => value}, path, ctx)
    end)
  end

  defp key(:design, %{key: :layers} = spec, layers, path, ctx) when is_list(layers) do
    layers
    |> Enum.with_index()
    |> Enum.flat_map(fn
      {%{} = layer, i} when not is_struct(layer) ->
        node(:layer, layer, path ++ [i], layer_context(layer, ctx))

      {value, i} ->
        Types.check(spec.type, [value], path, ctx) |> reindex(path, i)
    end)
  end

  defp key(:design, %{key: :labels} = spec, labels, path, ctx) when is_list(labels) do
    labels
    |> Enum.with_index()
    |> Enum.flat_map(fn
      {%{} = label, i} when not is_struct(label) ->
        {name, frame} = Context.frame_of(ctx, label)
        node(:label, label, path ++ [i], Context.frame(ctx, name, frame))

      {value, i} ->
        Types.check(spec.type, [value], path, ctx) |> reindex(path, i)
    end)
  end

  defp key(:design, %{key: :vars} = spec, vars, path, ctx)
       when is_map(vars) and not is_struct(vars) do
    Types.check(spec.type, vars, path, ctx) ++
      for {name, %{} = decl} <- vars,
          not is_struct(decl),
          fault <- parameter(decl, path ++ [name]),
          do: fault
  end

  # A paint declared under `defs` takes no generator (§3.13).
  defp key(:design, %{key: :defs} = spec, defs, path, ctx),
    do: Types.check(spec.type, defs, path, %{ctx | no_generators: true})

  # A key given `nil` where its default is `nil` and nothing requires it is the key absent:
  # a parameter left unset reaches an optional key as `nil` (spec/02 §7.5).
  defp key(_kind, %{default: nil, required: false}, nil, _path, _ctx), do: []

  defp key(_kind, spec, v, path, ctx), do: Types.check(spec.type, v, path, ctx)

  # A variable declaration is a parameter's (§2.4): its type `:term` when it gives none, its
  # faults those of `Macaw.Data.Parameter.check/1` under the variable's path, a `:color`
  # one the Frame's own (`Macaw.Frame.ColorType`, #127). Its unknown keys are the schema's
  # to name.
  defp parameter(decl, path) do
    known = Map.take(decl, Enum.map(Schema.describe(:var), & &1.key))

    case Macaw.Frame.ColorType.check(Map.put_new(known, :type, :term)) do
      :ok -> []
      {:error, faults} -> for {at, reason} <- faults, do: {path ++ at, reason}
    end
  end

  # The context inside a layer (§5.1, §5.4): the frame it is drawn in, and the fields of
  # the slot it reads or its steps' outputs, `nil` when they cannot be known.
  defp layer_context(layer, ctx) do
    {name, frame} = Context.frame_of(ctx, layer)
    ctx = Context.frame(ctx, name, frame)
    Context.layer(ctx, %{fields: Kinds.fields(Map.get(layer, :data), ctx), node: layer})
  end

  defp reindex(faults, path, i) do
    n = length(path)

    for {at, reason} <- faults do
      case Enum.split(at, n) do
        {^path, [0 | rest]} -> {path ++ [i | rest], reason}
        _other -> {at, reason}
      end
    end
  end

  @doc false
  # Whether a value is a variable standing for a whole node (§1.7): accepted, nothing under
  # it examined.
  @spec var?(term()) :: boolean()
  def var?(value), do: is_struct(value, Var)
end
