defmodule Macaw.Frame.Coordinates do
  @moduledoc """
  The coordinate-model behavior and the model registry (spec/03 §1).

  A frame places its layers through **one coordinate model**: the module that owns its
  scales (`Macaw.Frame.Scales`), its furniture, its clip, how it answers a pointer, and
  what it may write to the page's state. The Frame asks the model, never a `case` over
  model names. A model is a registered module implementing this behavior; the five of
  spec/03 are `macaw_frame`'s (`Macaw.Frame.Package`): `Cartesian`, `Polar`,
  `Geographic`, `Layout` and `Facet` under this namespace.

  **Every callback is pure** and answers every input: a refusal is `{:error, faults}`,
  each fault a `Macaw.Layers.Fault` with its path in the frame document; none raises.

  ## What a model realizes from

  `realize/3` takes the frame node (canonical, as `Macaw.Frame.Document` holds it), the
  **inputs** and options. The inputs are what the Frame has after the layers' data steps:

    * `:layers` - the frame's layers in design order, each a map: `:index` (its position
      among the frame's layers), `:kind` (the layer kind's name), `:channels` (channel to
      its reading: `{:field, f}`, a field's name, a number, `{:scale, :min | :max}`),
      `:scales` (the layer's renames), `:offset`, `:colors` (the fields its style binds
      to color), `:slot` (the slot it reads) or `:output` (a layout output it reads),
      `:table` (its rows after its data steps, a `Macaw.Data.Table`), `:label` (its
      inline label node) and `:order`;
    * `:slots` - each slot by name: `:table` (the delivery's rows before any step),
      `:schema` (its `Macaw.Data.Schema`) and `:served` (the delivery's served facts);
    * `:design` - the whole design, for scales adopted from other frames (§2.5) and the
      design's interaction.

  The options: `:name` (the frame's name), `:size` (`{width, height}` of the Frame
  component, `{600, 400}` by default), `:layout` (the design's grid), `:theme`, `:units`
  and `:zone` (the viewer's preferences), `:domains` (extents given in place of
  inference), `:sync` (the cell's group), `:operations` (the operations registry a layout
  runs through) and `:warm` (a layout's carried state).

  ## The registry

  Models are members of packages (§1.3): a package's `__members__/0` lists modules, and
  each one implementing this behavior is a model, named by `name/0`'s spelling.
  `registry/1` builds the registry of a list of packages, `macaw_frame`'s own always in;
  `fetch/2` reads it by spelling. The registry is the Frame module's, never the
  component context's.
  """

  alias Macaw.Draw.IR.Element
  alias Macaw.Frame.Coordinates.Model
  alias Macaw.Layers.{Fault, Names}

  @typedoc "A frame node of the frame document, canonical."
  @type frame :: map()
  @typedoc "What a model realizes from (see the module doc)."
  @type inputs :: map()
  @typedoc "A registry of models by name."
  @type registry :: %{String.t() => module()}
  @typedoc "A refusal: faults with their paths."
  @type error :: {:error, [Fault.t(), ...]}
  @typedoc "A clip: a rectangle in the plot group's own coordinates."
  @type clip :: {:rect, number(), number(), number(), number()}

  @doc "The model's name, unique in a registry: `:cartesian`, `:polar`, … (§1.1)."
  @callback name() :: atom()

  @doc "The frame keys the model reads beyond every frame's, each declared as an option."
  @callback keys() :: [{String.t(), Macaw.Data.Operations.Option.t()}]

  @doc "The model's own checks of a frame node: every fault at once, `[]` for a good one."
  @callback validate(frame(), map()) :: [Fault.t()]

  @doc "The scale family a layer's channel reads through (§2.2), `:pixels` for none."
  @callback channel_scale(String.t(), String.t() | atom(), frame()) :: String.t() | :pixels

  @doc "The range of a scale whose `range` is `:auto` (§2.4), `:none` for no default."
  @callback auto_range(String.t(), map(), map()) :: {:ok, list()} | :none

  @doc "The realized model (§1.2)."
  @callback realize(frame(), inputs(), keyword()) :: {:ok, Model.t()} | error()

  @doc "The spatial context the frame's spatial transforms run under."
  @callback context(Model.t()) :: map()

  @doc "A domain point to plot pixels, `nil` for one the model cannot place."
  @callback place(Model.t(), term()) :: {number(), number()} | nil

  @doc "A layer's scene element in the model's layout space, turned into plot pixels."
  @callback bend(Model.t(), Element.t()) :: Element.t()

  @doc "The grid, the axes, the legend and the labels as scene elements, placed (§3)."
  @callback furniture(Model.t(), keyword()) :: {:ok, [Element.t()]} | error()

  @doc "The plot's clip rectangle in the plot group's coordinates; a facet's, one a panel."
  @callback clip(Model.t()) :: clip() | [clip()]

  @doc "A plot pixel back to a domain point, where the position scales invert (§4.3)."
  @callback invert(Model.t(), {number(), number()}) :: {:ok, term()} | :none

  @doc "The standard state sources the realized model can write (§5.1)."
  @callback writes(Model.t()) :: %{String.t() => :identity | :window}

  @doc "The `:local` keys it shares under the cell's `sync` group (§5.2)."
  @callback local(Model.t()) :: %{String.t() => atom()}

  @doc "A finished gesture as the event the Frame emits (§5.3), `:none` for one not taken."
  @callback gesture(Model.t(), map()) :: {:ok, Macaw.Frame.Writes.event()} | :none

  @doc "The model's part of the text summary: its kind word and its axes' descriptions."
  @callback summary(Model.t()) :: map()

  @callbacks [
    name: 0,
    keys: 0,
    validate: 2,
    channel_scale: 3,
    auto_range: 3,
    realize: 3,
    context: 1,
    place: 2,
    bend: 2,
    furniture: 2,
    clip: 1,
    invert: 2,
    writes: 1,
    local: 1,
    gesture: 2,
    summary: 1
  ]

  @default_size {600, 400}

  @doc "The behavior's callbacks, `[{name, arity}]`."
  @spec callbacks() :: keyword(non_neg_integer())
  def callbacks, do: @callbacks

  @doc "The size a frame is realized at when none is given: `{600, 400}`."
  @spec default_size() :: {600, 400}
  def default_size, do: @default_size

  # -- the registry (§1.3) -----------------------------------------------------------------

  @doc """
  The registry of the models the packages hold, `macaw_frame`'s own (`Macaw.Frame.Package`)
  always in: `{:ok, %{name => module}}`, or every fault at once. Two members naming one
  model are `{[:coordinates, name], {:named_twice, module, other}}`; a module that is not a
  package `{[module], :not_a_package}`. A member that implements no model is skipped: it
  is another registry's (a layer kind, an operation).

      iex> {:ok, registry} = Macaw.Frame.Coordinates.registry([])
      iex> Macaw.Frame.Coordinates.names(registry)
      ["cartesian", "facet", "geographic", "layout", "polar"]
  """
  @spec registry(term()) :: {:ok, registry()} | error()
  def registry(packages) when is_list(packages) do
    packages = Enum.uniq([Macaw.Frame.Package | packages])

    {members, faults} =
      Enum.reduce(packages, {[], []}, fn package, {members, faults} ->
        if package?(package),
          do: {members ++ package.__members__(), faults},
          else: {members, faults ++ [{[package], :not_a_package}]}
      end)

    {registry, faults} =
      members
      |> Enum.uniq()
      |> Enum.filter(&model?/1)
      |> Enum.reduce({%{}, faults}, fn module, {registry, faults} ->
        name = Atom.to_string(module.name())

        case Map.fetch(registry, name) do
          {:ok, other} ->
            {registry, faults ++ [{[:coordinates, name], {:named_twice, module, other}}]}

          :error ->
            {Map.put(registry, name, module), faults}
        end
      end)

    if faults == [], do: {:ok, registry}, else: {:error, Fault.sort(faults)}
  end

  def registry(_packages), do: {:error, [{[:packages], {:type, :list}}]}

  @doc "Whether a module implements every callback of the behavior."
  @spec model?(term()) :: boolean()
  def model?(module) when is_atom(module) do
    Code.ensure_loaded?(module) and
      Enum.all?(@callbacks, fn {fun, arity} -> function_exported?(module, fun, arity) end)
  end

  def model?(_module), do: false

  defp package?(module) when is_atom(module),
    do: Code.ensure_loaded?(module) and function_exported?(module, :__members__, 0)

  defp package?(_module), do: false

  @doc """
  The model a registry holds by name, read by spelling: `{:ok, module}` or `:error`.

      iex> {:ok, registry} = Macaw.Frame.Coordinates.registry([])
      iex> Macaw.Frame.Coordinates.fetch(registry, :polar)
      {:ok, Macaw.Frame.Coordinates.Polar}
      iex> Macaw.Frame.Coordinates.fetch(registry, "geo")
      :error
  """
  @spec fetch(term(), term()) :: {:ok, module()} | :error
  def fetch(registry, name) when is_map(registry) do
    case spelling(name) do
      nil -> :error
      spelled -> Map.fetch(registry, spelled)
    end
  end

  def fetch(_registry, _name), do: :error

  @doc "The registry's model names, sorted."
  @spec names(term()) :: [String.t()]
  def names(registry) when is_map(registry), do: registry |> Map.keys() |> Enum.sort()
  def names(_registry), do: []

  defp spelling(name) when is_binary(name), do: name
  defp spelling(name) when is_atom(name) and name not in [nil, true, false], do: Names.name(name)
  defp spelling(_name), do: nil

  # -- realization -------------------------------------------------------------------------

  @doc """
  The frame realized by the model its `kind` names in the registry: the model's
  `realize/3`, or `{:unknown, :coordinates, name}` at the frame's `kind` (§1.1).
  """
  @spec realize(term(), term(), term(), term()) :: {:ok, Model.t()} | error()
  def realize(registry, frame, inputs, opts)
      when is_map(registry) and is_map(frame) and is_map(inputs) and is_list(opts) do
    path = [:frames, Keyword.get(opts, :name)]

    case fetch(registry, Map.get(frame, :kind)) do
      {:ok, module} -> module.realize(frame, inputs, opts)
      :error -> {:error, [{path ++ [:kind], {:unknown, :coordinates, kind_name(frame)}}]}
    end
  end

  def realize(registry, frame, inputs, opts),
    do:
      types(
        [{registry, :map, :registry}, {frame, :map, :frame}] ++
          [{inputs, :map, :inputs}, {opts, :list, :opts}]
      )

  defp kind_name(frame) do
    case Map.get(frame, :kind) do
      name when is_binary(name) -> name
      name when is_atom(name) and name not in [nil, true, false] -> Atom.to_string(name)
      other -> inspect(other)
    end
  end

  @doc """
  Every frame of a design realized, with its adopted scales shared (§2.5): `{:ok, %{name
  => model}}`, or every fault at once. `inputs` are each frame's by name (the design is
  added to each). Two passes: every frame realizes over its own layers, then each
  adoption group's domains are united (`Macaw.Frame.Scales.unite/1`) and its frames
  realize again with the union under `domains`, each keeping its own range. Adoption is
  within one design: two Frame components never share a scale.
  """
  @spec realize_all(term(), term(), term(), term()) :: {:ok, %{String.t() => Model.t()}} | error()
  def realize_all(registry, design, inputs, opts)
      when is_map(registry) and is_map(design) and is_map(inputs) and is_list(opts) do
    frames =
      design |> Map.get(:frames, %{}) |> then(&if(is_map(&1), do: Names.keys(&1), else: %{}))

    inputs = Names.keys(inputs)

    realize_one = fn name, domains ->
      given = Map.merge(Keyword.get(opts, :domains, %{}), domains)
      frame_inputs = inputs |> Map.get(name, %{}) |> Map.put(:design, design)
      opts = opts |> Keyword.put(:name, name) |> Keyword.put(:domains, given)
      realize(registry, Map.fetch!(frames, name), frame_inputs, opts)
    end

    with {:ok, models} <- each(order(frames), &realize_one.(&1, %{})) do
      groups = Macaw.Frame.Scales.adoptions(design)

      united =
        Enum.reduce(groups, %{}, fn {_owner, members}, acc ->
          domains =
            for {frame, scale} <- members,
                %Model{scales: %{^scale => realized}} <- [Map.get(models, frame)],
                do: Map.get(realized, :domain)

          domain = Macaw.Frame.Scales.unite(domains)

          Enum.reduce(members, acc, fn {frame, scale}, acc ->
            Map.update(acc, frame, %{scale => domain}, &Map.put(&1, scale, domain))
          end)
        end)

      with {:ok, again} <- each(Map.keys(united), &realize_one.(&1, Map.fetch!(united, &1))) do
        {:ok, Map.merge(models, again)}
      end
    end
  end

  def realize_all(registry, design, inputs, opts),
    do:
      types(
        [{registry, :map, :registry}, {design, :map, :design}] ++
          [{inputs, :map, :inputs}, {opts, :list, :opts}]
      )

  defp each(names, fun) do
    {models, faults} =
      Enum.reduce(names, {%{}, []}, fn name, {models, faults} ->
        case fun.(name) do
          {:ok, model} -> {Map.put(models, name, model), faults}
          {:error, found} -> {models, faults ++ found}
        end
      end)

    if faults == [], do: {:ok, models}, else: {:error, Fault.sort(faults)}
  end

  @doc """
  The model after a change (§1.2): `:init` and `:size` always realize; `{:delivery, slot}`
  realizes only when a scale the model infers reads the slot, its fit reads it or its
  layout does, and otherwise answers the model unchanged; `:render` never realizes. A
  realization reuses every fixed scale the model already holds.
  """
  @spec refresh(term(), term(), term(), term(), term()) :: {:ok, Model.t()} | error()
  def refresh(%Model{} = model, change, frame, inputs, opts)
      when is_map(frame) and is_map(inputs) and is_list(opts) do
    case change do
      :render ->
        {:ok, model}

      {:delivery, slot} ->
        if slot in model.reads, do: again(model, frame, inputs, opts), else: {:ok, model}

      change when change in [:init, :size] ->
        again(model, frame, inputs, opts)

      _other ->
        {:error, [{[:change], {:enum, [:init, :size, :delivery, :render]}}]}
    end
  end

  def refresh(model, _change, frame, inputs, opts),
    do:
      types(
        [{model, {:struct, Model}, :model}, {frame, :map, :frame}] ++
          [{inputs, :map, :inputs}, {opts, :list, :opts}]
      )

  defp again(%Model{module: module} = model, frame, inputs, opts),
    do: module.realize(frame, inputs, Keyword.put(opts, :reuse, model))

  # -- the frame's box (§1.4) --------------------------------------------------------------

  @doc """
  A frame's box as fractions of the Frame component's size (§1.4): its `box`, or the
  share of the document's `layout` grid its `cell` and `span` take, the weights
  normalized over their sum and the `gap` (pixels) taken out of the cells, never the
  grid's outer edges. The one place a cell becomes a box. `size` is `{width, height}`.

      iex> Macaw.Frame.Coordinates.box_of(%{box: [0.5, 0, 0.5, 1]}, nil, {600, 400})
      {:ok, [0.5, 0, 0.5, 1]}
      iex> Macaw.Frame.Coordinates.box_of(%{cell: [1, 0]}, %{columns: [3, 1]}, {600, 400})
      {:ok, [0.75, 0.0, 0.25, 1.0]}
  """
  @spec box_of(term(), term(), term()) :: {:ok, [number()]} | error()
  def box_of(frame, layout, {width, height} = size)
      when is_map(frame) and is_number(width) and is_number(height) and width > 0 and
             height > 0 and (is_map(layout) or is_nil(layout)) do
    case {Map.get(frame, :cell), Map.get(frame, :box, [0, 0, 1, 1])} do
      {[c, r], _box} when is_integer(c) and is_integer(r) ->
        span = Map.get(frame, :span) || [1, 1]
        cell([c, r], span, layout || %{}, size)

      {nil, [x, y, w, h]} when is_number(x) and is_number(y) and is_number(w) and is_number(h) ->
        {:ok, [x, y, w, h]}

      {nil, _other} ->
        {:error, [{[:box], {:type, :box}}]}

      {_cell, _box} ->
        {:error, [{[:cell], {:type, :cell}}]}
    end
  end

  def box_of(frame, layout, size),
    do: types([{frame, :map, :frame}, {layout, :layout, :layout}, {size, :size, :size}])

  defp cell([column, row], [across, down], layout, {width, height})
       when is_integer(across) and is_integer(down) do
    columns = weights(layout, :columns)
    rows = weights(layout, :rows)
    gap = Map.get(layout, :gap) || 0

    if column + across > length(columns) or row + down > length(rows) or column < 0 or row < 0 do
      {:error, [{[:cell], :outside}]}
    else
      {x, w} = share(columns, column, across, gap / width)
      {y, h} = share(rows, row, down, gap / height)
      {:ok, [x, y, w, h]}
    end
  end

  defp cell(_cell, _span, _layout, _size), do: {:error, [{[:span], {:type, :span}}]}

  defp weights(layout, key) do
    case Map.get(layout, key) do
      [_ | _] = weights ->
        if Enum.all?(weights, &(is_number(&1) and &1 > 0)), do: weights, else: [1]

      _other ->
        [1]
    end
  end

  # The share the cells `at … at + count − 1` take, less half the gap at each edge they
  # share with a neighbor: `{offset, size}` in fractions.
  defp share(weights, at, count, gap) do
    total = Enum.sum(weights)
    before = weights |> Enum.take(at) |> Enum.sum()
    taken = weights |> Enum.slice(at, count) |> Enum.sum()
    lead = if at == 0, do: 0.0, else: gap / 2
    trail = if at + count >= length(weights), do: 0.0, else: gap / 2
    {before / total + lead, taken / total - lead - trail}
  end

  @doc """
  The frames of a document in drawing order (§1.4): by `z`, ties by name.

      iex> Macaw.Frame.Coordinates.order(%{"b" => %{z: 1}, "a" => %{z: 1}, "c" => %{}})
      ["c", "a", "b"]
  """
  @spec order(term()) :: [String.t()]
  def order(frames) when is_map(frames) do
    frames
    |> Enum.map(fn {name, frame} -> {z(frame), to_string(name), name} end)
    |> Enum.sort()
    |> Enum.map(&elem(&1, 2))
  end

  def order(_frames), do: []

  defp z(%{z: z}) when is_integer(z), do: z
  defp z(_frame), do: 0

  # The type faults of the arguments that are not what they should be.
  @doc false
  @spec types([{term(), atom() | tuple(), atom()}]) :: error()
  def types(checks) do
    faults =
      for {value, type, key} <- checks,
          not type?(value, type),
          do: {[key], {:type, type_word(type)}}

    if faults == [], do: {:error, [{[], {:type, :arguments}}]}, else: {:error, faults}
  end

  defp type?(value, :map), do: is_map(value) and not is_struct(value)
  defp type?(value, :list), do: is_list(value)
  defp type?(value, :layout), do: is_nil(value) or (is_map(value) and not is_struct(value))

  defp type?({w, h}, :size), do: is_number(w) and is_number(h) and w > 0 and h > 0
  defp type?(_value, :size), do: false
  defp type?(value, {:struct, module}), do: is_struct(value, module)
  defp type?(value, :model), do: is_atom(value) and value not in [nil, true, false]
  defp type?(value, :number), do: is_number(value)
  defp type?(value, :string), do: is_binary(value)
  defp type?(value, :integer), do: is_integer(value) and value >= 0
  defp type?({x, y, w, h}, :rect), do: Enum.all?([x, y, w, h], &is_number/1)
  defp type?(value, :pair), do: match?({x, y} when is_number(x) and is_number(y), value)
  defp type?(_value, _type), do: false

  defp type_word({:struct, _module}), do: :model
  defp type_word(type), do: type
end
