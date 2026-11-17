defmodule Macaw.Frame.Style do
  @moduledoc """
  The style grammar of the frame document (spec/02 §3, §13.3): a style declared once under
  `styles`, derived with `extends`, stacked at the site that uses it, defaulted by its
  containers, and resolved through the theme into what an element draws.

  - **Lookup** (`lookup/3`): a name resolves against the design's `styles` first and then
    the palette of the theme the Frame draws in (§3.3), each `extends` chain flattened
    first and a list stacked left to right by the merge rule (§3.5).
  - **The stack at a site** (`stack/4`, and `stacks/5` over a site's data): references,
    inline nodes, field entries naming a style per datum, generator entries, laid left to
    right over what the element inherits (§3.6, §3.7); `with_state/2` lays a view state
    where the library keeps it.
  - **Resolution** (`resolve/3`): one node, two outputs (§3.4): the parts projected onto
    the element keys, every theme name resolved in the target's mode, `:css`
    (`var(--mw-…, literal)`) or `:literal`, every size in user units; a field binding
    stays for `bind/4`, which reads it from a datum. A color is never dropped: a reading
    the color scale lacks is the scale's `unknown`, a missing one `:none`.

  **Generators (§3.13)** have one home, `Macaw.Draw.Generators`: a generator entry is
  called through `Macaw.Draw.Generators.call/4` with the registry and context the caller
  passes (`generators:`, `context:`), its field arguments read from the datum, and its
  result held to its type by `Macaw.Frame.Style.Generated`; over a site's data
  (`stacks/5`) each distinct `(name, arguments)` is called once, and a result that is no
  style applies nothing and is answered as a fault.

  Nothing raises: a variable reached at resolution is a fault, since variables resolve
  before it.

      iex> theme = Macaw.Layers.Theme.default()
      iex> {:ok, style} = Macaw.Frame.Style.resolve(%{stroke: %{type: :solid, color: {:color, "bad"}, width: {3, :pt}}}, theme, :css)
      iex> style
      %{stroke: "var(--mw-bad, #c23238)", stroke_width: 4.0}
  """

  alias Macaw.Frame.Style.{Generated, Inherited, Parts, Sizes}
  alias Macaw.Layers.{Color, Theme, Var}

  @color_keys [:fill, :stroke, :effect_color]
  @size_keys [:stroke_width, :font_size, :effect_radius]
  @length_lists [:stroke_dasharray, :effect_offset]

  @typedoc "A render target's mode (macaw_layers 04 §3.1)."
  @type mode :: :css | :literal

  @doc "A style node in its parts (§3.1), `Macaw.Frame.Style.Parts.normalize/1`."
  @spec normalize(term()) :: term()
  defdelegate normalize(node), to: Parts

  @doc "The merge rule (§3.5): `over` laid on `under`, a part merged key by key."
  @spec merge(term(), term()) :: term()
  defdelegate merge(under, over), to: Parts

  @doc "A node's parts as the flat element keys (§3.4)."
  @spec project(term()) :: map()
  defdelegate project(node), to: Parts

  @doc "A resolved style without the parts a layer kind does not draw (§3.8)."
  @spec drawn(term(), term()) :: map()
  defdelegate drawn(style, parts), to: Parts

  # -- lookup (§3.3, §3.5) ----------------------------------------------------------------

  @doc """
  The flat node a style name resolves to (§3.3, §3.5): the design's entry, else the
  theme's palette entry, `extends` flattened first and a list stacked left to right. A
  name neither declares, and a chain that returns to itself (a fault the validator
  reports), give `%{}`.

      iex> styles = %{"heavy" => %{extends: "axis", stroke: %{width: 2}}}
      iex> Macaw.Frame.Style.lookup(styles, "heavy", Macaw.Layers.Theme.default()).stroke.width
      2
  """
  @spec lookup(term(), term(), term()) :: map()
  def lookup(styles, name, %Theme{} = theme) when is_map(styles) and is_binary(name),
    do: named(styles, name, theme, MapSet.new())

  def lookup(_styles, _name, _theme), do: %{}

  defp named(styles, name, theme, seen) do
    cond do
      MapSet.member?(seen, name) ->
        %{}

      Map.has_key?(styles, name) ->
        entry(styles, Map.fetch!(styles, name), theme, MapSet.put(seen, name), name)

      true ->
        palette(theme, name)
    end
  end

  defp palette(theme, name) do
    case Theme.style(theme, name) do
      {:ok, %{} = entry} -> Parts.normalize(entry)
      _none -> %{}
    end
  end

  # An entry: a reference, a node with its own `extends`, or a list stacked.
  defp entry(styles, ref, theme, seen, _own) when is_binary(ref),
    do: named(styles, ref, theme, seen)

  defp entry(styles, list, theme, seen, own) when is_list(list),
    do: Enum.reduce(list, %{}, &Parts.merge(&2, entry(styles, &1, theme, seen, own)))

  defp entry(styles, %{} = node, theme, seen, own) when not is_struct(node) do
    parent =
      case Map.get(node, :extends) do
        nil -> %{}
        # A design entry of a palette name extending that name names itself: a cycle,
        # which lays no parent.
        extends -> entry(styles, extends, theme, seen, own)
      end

    Parts.merge(parent, Map.delete(node, :extends))
  end

  defp entry(_styles, _other, _theme, _seen, _own), do: %{}

  # -- the stack at a site (§3.6, §3.7) ------------------------------------------------------

  @doc """
  A site's stack laid into one node (§3.6): each entry left to right over `inherited` (a
  `Macaw.Frame.Style.Inherited` or a node), the later winning. Options: `pick:` a
  function from a field's name to the datum's value, which a field entry names a style
  by (`nil`, a name no style has, or a value of another type lays nothing), and which a
  generator's field arguments are read through (`nil` without one); `generators:` the
  `Macaw.Draw.Generators` registry a generator entry is looked up in (none: every
  generator is unregistered and lays nothing); `context:` the context map a generator is
  called with (`%{}`). A generator's result is laid when it is a style
  (`Macaw.Frame.Style.Generated.style/1`) and nothing otherwise.
  """
  @spec stack(term(), term(), term(), keyword()) :: map()
  def stack(styles, stack, inherited, opts \\ [])

  def stack(styles, stack, inherited, opts) when is_map(styles) and is_list(opts) do
    case inherited(inherited) do
      %Inherited{} = inherited ->
        {node, _calls} = laid(styles, stack, inherited, opts, %{calls: %{}, faults: []})
        node

      nil ->
        %{}
    end
  end

  def stack(_styles, _stack, _inherited, _opts), do: %{}

  @doc """
  A site's stack laid once per datum of `data` (§3.6, §3.13): `{nodes, faults}`, one node
  for each datum in order, every field entry and generator argument read from that datum
  (a map, by field name). A generator is called **once per distinct `(name, arguments)`**
  over the data, its result reused; a result that is no style, or a name the registry
  lacks, applies nothing and is a fault reason in `faults`, each once. Options as
  `stack/4`'s, but `pick:`, which each datum gives.

      iex> theme = Macaw.Layers.Theme.default()
      iex> {nodes, faults} = Macaw.Frame.Style.stacks(%{}, [%{opacity: 0.5}], theme, [%{}, %{}])
      iex> {length(nodes), faults}
      {2, []}
  """
  @spec stacks(term(), term(), term(), term(), keyword()) :: {[map()], [term()]}
  def stacks(styles, stack, inherited, data, opts \\ [])

  def stacks(styles, stack, inherited, data, opts)
      when is_map(styles) and is_list(data) and is_list(opts) do
    case inherited(inherited) do
      %Inherited{} = inherited ->
        {nodes, state} =
          Enum.map_reduce(data, %{calls: %{}, faults: []}, fn datum, state ->
            pick = fn field -> if is_map(datum), do: read(datum, field) end
            laid(styles, stack, inherited, Keyword.put(opts, :pick, pick), state)
          end)

        {nodes, state.faults |> Enum.reverse() |> Enum.uniq()}

      nil ->
        {Enum.map(data, fn _datum -> %{} end), []}
    end
  end

  def stacks(_styles, _stack, _inherited, data, _opts) when is_list(data),
    do: {Enum.map(data, fn _datum -> %{} end), []}

  def stacks(_styles, _stack, _inherited, _data, _opts), do: {[], [{:type, :list}]}

  defp inherited(%Inherited{theme: %Theme{}} = inherited), do: inherited
  defp inherited(%Theme{} = theme), do: %Inherited{theme: theme}
  defp inherited(_other), do: nil

  defp laid(styles, stack, %Inherited{style: base, theme: theme}, opts, state) do
    stack
    |> entries()
    |> Enum.reduce({Parts.normalize(base), state}, fn entry, {acc, state} ->
      {node, state} = lay(styles, entry, theme, opts, state)
      {Parts.merge(acc, node), state}
    end)
  end

  defp entries(nil), do: []
  defp entries(list) when is_list(list), do: list
  defp entries(entry), do: [entry]

  defp lay(styles, {:generate, name, args} = call, theme, opts, state) when is_list(args) do
    pick = Keyword.get(opts, :pick)
    read = if is_function(pick, 1), do: pick, else: fn _field -> nil end
    key = {name, Enum.map(args, &argument(&1, read))}

    {result, state} =
      case Map.fetch(state.calls, key) do
        {:ok, result} ->
          {result, state}

        :error ->
          result = generate(call, read, opts)
          {result, %{state | calls: Map.put(state.calls, key, result)}}
      end

    case result do
      {:ok, laid} ->
        {stack(styles, laid, theme, Keyword.drop(opts, [:generators, :pick])), state}

      {:error, reason} ->
        {%{}, %{state | faults: [reason | state.faults]}}
    end
  end

  defp lay(styles, entry, theme, opts, state), do: {lay(styles, entry, theme, opts), state}

  defp argument({:field, field}, read), do: read.(field)
  defp argument(literal, _read), do: literal

  # One generator call (§3.13): looked up and called through `Macaw.Draw.Generators`, its
  # result held to a style. A raise in the generator is the host's and passes through.
  defp generate(call, read, opts) do
    registry = Keyword.get(opts, :generators) || %{}
    context = Keyword.get(opts, :context, %{})

    with {:ok, result} <- Macaw.Draw.Generators.call(registry, call, read, context),
         {:ok, laid} <- Generated.style(result) do
      {:ok, laid}
    else
      {:error, [{_path, reason} | _]} -> {:error, reason}
      {:error, reason} -> {:error, reason}
    end
  end

  defp lay(styles, name, theme, _opts) when is_binary(name), do: lookup(styles, name, theme)

  defp lay(styles, %{} = node, theme, _opts) when not is_struct(node),
    do: entry(styles, Parts.normalize(node), theme, MapSet.new(), nil)

  defp lay(styles, {:field, field}, theme, opts) do
    case Keyword.get(opts, :pick) do
      pick when is_function(pick, 1) ->
        case pick.(field) do
          value when is_binary(value) ->
            if style?(styles, value, theme), do: lookup(styles, value, theme), else: %{}

          _no_style ->
            %{}
        end

      _no_datum ->
        %{}
    end
  end

  defp lay(_styles, _entry, _theme, _opts), do: %{}

  defp style?(styles, name, theme),
    do: Map.has_key?(styles, name) or name in Theme.style_names(theme)

  @doc """
  A stack with a view-state entry laid at its layer (§3.7): after its names, field and
  generator entries and before a trailing inline node, so feedback shows over what the
  data chose and the local edit stays above everything.

      iex> Macaw.Frame.Style.with_state(["series", {:field, "health"}, %{opacity: 1}], "selected")
      ["series", {:field, "health"}, "selected", %{opacity: 1}]
  """
  @spec with_state(term(), term()) :: list()
  def with_state(stack, state) do
    case Enum.reverse(entries(stack)) do
      [%{} = local | rest] when not is_struct(local) -> Enum.reverse([local, state | rest])
      reversed -> Enum.reverse([state | reversed])
    end
  end

  # -- explain (§15.3) -----------------------------------------------------------------------

  @doc """
  Where one element's look came from (§15.3): `explain(compiled, at: path, datum: datum,
  state: state)`, `at` the path of a layer, a layer's label, a label, an axis or a legend
  (or of its style site), `datum` the row a field or generator entry reads, `state` a view
  state laid at its layer. `{:ok, %{at, kind, state, parts}}`, for each part its resolved
  `value`, whether the kind `drawn` it, and its `chain` of contributions lowest first,
  each `%{layer, container, style, via, field, value, set, generators, reading}` with the
  layers of §3.7 (`:theme`, `:defaults`, `:kind`, `:palette`, `:style`, `:field`,
  `:generator`, `:state`, `:inline`, `:local`), `reading` the datum's value a field entry
  read. A generator is called as the Frame calls it; a result that applied nothing is
  `{:fault, reason}` in its entry's `generators`. A path compilation holds no site at is
  `{:unknown, :site, at}`.
  """
  @spec explain(term(), term()) :: {:ok, map()} | {:error, [Macaw.Layers.Fault.t(), ...]}
  def explain(%Macaw.Frame.Compiled{} = compiled, opts) when is_list(opts),
    do: Macaw.Frame.Style.Explain.explain(compiled, opts)

  def explain(compiled, opts) do
    {:error,
     if(is_struct(compiled, Macaw.Frame.Compiled),
       do: [],
       else: [{[:compiled], {:type, :compiled}}]
     ) ++
       if(is_list(opts), do: [], else: [{[:opts], {:type, :keyword}}])}
  end

  # -- resolution (§3.4) ---------------------------------------------------------------------

  @doc """
  A style node resolved in `mode` (§3.4): `{:ok, element_style}`, its parts projected and
  every theme name resolved, `var(--mw-<name>, <literal>)` under `:css` and the literal
  under `:literal`, every size in user units against `opts`' `font_size:`; a field binding
  is kept for `bind/4`. A variable still in it, a color the theme does not name, or a
  size in no unit is `{:error, faults}`, each at its element key.
  """
  @spec resolve(term(), term(), term(), keyword()) ::
          {:ok, map()} | {:error, [Macaw.Layers.Fault.t(), ...]}
  def resolve(node, theme, mode, opts \\ [])

  def resolve(%Var{name: name}, _theme, _mode, _opts),
    do: {:error, [{[], {:unresolved, :var, name}}]}

  def resolve(node, %Theme{} = theme, mode, opts)
      when is_map(node) and not is_struct(node) and mode in [:css, :literal] and is_list(opts) do
    context = %{font_size: Keyword.get(opts, :font_size, theme.font_size)}

    {style, faults} =
      node
      |> Parts.project()
      |> Enum.reduce({%{}, []}, fn {key, value}, {style, faults} ->
        case value(key, value, theme, mode, context) do
          {:ok, resolved} -> {Map.put(style, key, resolved), faults}
          {:error, reason} -> {style, [{[key], reason} | faults]}
        end
      end)

    if faults == [], do: {:ok, style}, else: {:error, Enum.sort(faults)}
  end

  def resolve(_node, %Theme{}, mode, _opts) when mode not in [:css, :literal],
    do: {:error, [{[:mode], {:enum, [:css, :literal]}}]}

  def resolve(node, theme, _mode, _opts) do
    faults =
      if(is_map(node) and not is_struct(node),
        do: [],
        else: [{[:node], {:type, {:node, :style}}}]
      ) ++
        if is_struct(theme, Theme), do: [], else: [{[:theme], {:type, :theme}}]

    {:error, faults}
  end

  defp value(_key, %Var{name: name}, _theme, _mode, _context),
    do: {:error, {:unresolved, :var, name}}

  defp value(_key, {:field, _f} = binding, _theme, _mode, _context), do: {:ok, binding}
  defp value(key, :none, _theme, _mode, _context) when key in @color_keys, do: {:ok, :none}

  defp value(key, {:paint, _} = paint, _theme, _mode, _context) when key in @color_keys,
    do: {:ok, paint}

  defp value(key, {:generate, _, _} = call, _theme, _mode, _context) when key in @color_keys,
    do: {:ok, call}

  defp value(key, color, theme, mode, _context) when key in @color_keys do
    case Color.resolve(color, theme, mode) do
      {:ok, resolved} -> {:ok, resolved}
      {:error, _faults} -> {:error, {:type, :color}}
    end
  end

  defp value(key, slot, theme, mode, _context)
       when (key in @size_keys or key == :font_family) and is_atom(slot) and
              slot not in [nil, true, false] do
    case Theme.resolve(theme, slot, mode) do
      {:ok, resolved} -> {:ok, resolved}
      {:error, _faults} -> {:error, {:undeclared, :slot, Atom.to_string(slot)}}
    end
  end

  defp value(key, {_n, _unit} = size, _theme, _mode, context) when key in @size_keys,
    do: Sizes.convert(size, key, context)

  defp value(key, list, _theme, _mode, context) when key in @length_lists and is_list(list) do
    Enum.reduce_while(list, {:ok, []}, fn member, {:ok, acc} ->
      case Sizes.convert(member, key, context) do
        {:ok, n} -> {:cont, {:ok, acc ++ [n]}}
        {:error, reason} -> {:halt, {:error, reason}}
      end
    end)
  end

  defp value(:marker, %{size: size} = marker, _theme, _mode, context) do
    with {:ok, area} <- Sizes.marker(size, context), do: {:ok, %{marker | size: area}}
  end

  defp value(_key, value, _theme, _mode, _context), do: {:ok, value}

  # -- binding (§3.2) ------------------------------------------------------------------------

  @doc """
  An element style with every field binding read from `datum` (§3.2, §3.4): a color key's
  reading passed through `scales`' `"color"` scale where it has one, a reading the scale's
  domain lacks drawing the scale's `unknown`, a missing reading `:none`; any other key's
  reading as it is. A literal color is written for `mode`.

      iex> scale = Macaw.Draw.Scale.new!(:ordinal, domain: ["ok"], range: [Macaw.Layers.Color.rgb(0, 128, 0)])
      iex> style = %{fill: {:field, "state"}, opacity: {:field, "o"}}
      iex> Macaw.Frame.Style.bind(style, %{"state" => "ok", "o" => 0.5}, %{"color" => scale}, :literal)
      %{fill: Macaw.Layers.Color.rgb(0, 128, 0), opacity: 0.5}
      iex> Macaw.Frame.Style.bind(style, %{"o" => 1}, %{"color" => scale}, :literal).fill
      :none
  """
  @spec bind(term(), term(), term(), term()) :: map()
  def bind(style, datum, scales, mode) when is_map(style) and is_map(datum) do
    scales = if is_map(scales), do: scales, else: %{}

    Map.new(style, fn
      {key, {:field, field}} ->
        {key, reading(key, read(datum, field), Map.get(scales, "color"), mode)}

      other ->
        other
    end)
  end

  def bind(style, _datum, _scales, _mode) when is_map(style), do: style
  def bind(_style, _datum, _scales, _mode), do: %{}

  defp read(datum, field) do
    case Map.fetch(datum, field) do
      {:ok, value} -> value
      :error -> nil
    end
  end

  defp reading(key, nil, _scale, _mode) when key in @color_keys, do: :none

  defp reading(key, value, scale, mode) when key in @color_keys and scale != nil do
    case Macaw.Draw.Scale.apply(scale, value) do
      nil -> :none
      {:error, _faults} -> :none
      color -> written(color, mode)
    end
  end

  defp reading(key, value, _scale, mode) when key in @color_keys, do: written(value, mode)
  defp reading(_key, value, _scale, _mode), do: value

  defp written(%Color{} = color, :css), do: Color.to_css(color)
  defp written(color, _mode), do: color
end
