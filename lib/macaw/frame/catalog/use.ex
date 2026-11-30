defmodule Macaw.Frame.Catalog.Use do
  @moduledoc false
  # A use site of a catalog fragment (spec/13 §1.2): `Macaw.Frame.Catalog.place/3`'s work,
  # and the catalog's parameter types (§1.1) with their checks and their declarations as
  # frame document variables (spec/02 §2.4).

  alias Macaw.Frame.Document
  alias Macaw.Frame.Document.{Apply, Choice, Facts}
  alias Macaw.Base.{Fault, Names}
  alias Macaw.Layers.Var

  @scalars [:number, :integer, :boolean, :string, :text, :color, :scale_kind, :margin, :url]
  @scale_kinds ~w(linear log power sqrt symlog time ordinal band quantize quantile threshold) ++
                 ~w(sequential diverging radial)

  # -- types ----------------------------------------------------------------------------------

  @doc false
  @spec type?(term()) :: boolean()
  def type?(type) when type in @scalars, do: true

  def type?({:enum, values}) when is_list(values),
    do: values != [] and Enum.all?(values, &is_binary/1)

  def type?({:list, item}) when item in [:number, :string], do: true
  def type?(_type), do: false

  @doc false
  # Whether a value is one of a parameter type's: `nil` only where the default is `nil`.
  @spec value?(term(), term()) :: boolean()
  def value?(:number, v), do: is_number(v)
  def value?(:integer, v), do: is_integer(v)
  def value?(:boolean, v), do: is_boolean(v)
  def value?(type, v) when type in [:string, :text], do: is_binary(v)
  def value?({:enum, values}, v) when is_binary(v), do: v in values

  def value?({:enum, values}, v) when is_atom(v) and v not in [nil, true, false],
    do: Atom.to_string(v) in values

  def value?(:color, {:color, name}), do: is_binary(name)
  def value?(:color, {:series, i}), do: is_integer(i)
  def value?(:color, v), do: is_binary(v) and v != ""
  def value?(:scale_kind, v) when is_binary(v), do: v in @scale_kinds
  def value?(:scale_kind, v) when is_atom(v), do: Atom.to_string(v) in @scale_kinds

  def value?(:margin, %{} = m) when not is_struct(m),
    do: Enum.all?(m, fn {k, v} -> k in [:top, :right, :bottom, :left] and is_number(v) end)

  def value?(:url, %Macaw.Layers.Url{}), do: true

  def value?(:url, v) when is_binary(v),
    do:
      match?({:ok, _}, Macaw.Layers.Url.new(v, subdomains: ["a"])) or
        match?({:ok, _}, Macaw.Layers.Url.new(v))

  def value?({:list, :number}, v) when is_list(v), do: Enum.all?(v, &is_number/1)
  def value?({:list, :string}, v) when is_list(v), do: Enum.all?(v, &is_binary/1)
  def value?(_type, _v), do: false

  @doc false
  # A parameter declared as a frame document variable (spec/02 §2.4): the nearest
  # `Macaw.Data.Parameter` type, a closed list of values for an enumeration, and `:term`
  # for what no data-model type holds (a boolean, a color term, a margin, a list), which a
  # placement gives as a literal.
  @spec declaration(map()) :: map()
  def declaration(%{type: type} = parameter) do
    base =
      case type do
        t when t in [:number, :integer] -> %{type: :number}
        t when t in [:string, :text] -> %{type: :text}
        {:enum, values} -> %{type: :category, values: values}
        :scale_kind -> %{type: :category, values: @scale_kinds}
        _other -> %{type: :term}
      end

    base
    |> then(
      &if(Map.has_key?(parameter, :default),
        do: Map.put(&1, :default, parameter.default),
        else: &1
      )
    )
    |> then(
      &if(is_binary(Map.get(parameter, :doc)), do: Map.put(&1, :doc, parameter.doc), else: &1)
    )
  end

  # -- placing --------------------------------------------------------------------------------

  @doc false
  @spec place(map(), map(), keyword()) :: {:ok, map()} | {:error, [Fault.t(), ...]}
  def place(site, registry, opts) do
    ref = field(site, "ref")
    bind = field(site, "bind") || %{}
    stack = field(site, "stack") || []

    with {:ok, module} <- module(registry, ref),
         :ok <- shapes(bind, stack),
         {:ok, {set, rows}} <- text(module, field(site, "text")),
         bind = Map.merge(set, Map.new(bind, fn {k, v} -> {Names.name(k), v} end)),
         :ok <- bindings(module.parameters(), bind),
         {:ok, stack} <- stacked(stack, registry) do
      {state, literal} = Map.split_with(bind, fn {_k, v} -> match?({:state, _}, v) end)

      with {:ok, bound} <-
             Choice.resolve(Var.bind(Document, module.fragment(), urls(module, literal))),
           bound = with_rows(bound, rows),
           stacked when is_map(stacked) <- Document.stack([bound | stack]),
           registry_opts = [registry: Keyword.get(opts, :registry, Macaw.Frame.__registry__())],
           {:ok, design} <- Document.check(stacked, registry_opts),
           {:ok, applied} <- applied(design, state, Keyword.get(opts, :schemas), registry_opts),
           :ok <- schemas(applied, Keyword.get(opts, :schemas)) do
        {:ok, design}
      end
    end
  end

  # A diagram's text (spec/13 §7.3): read by the fragment's text form into the parameters
  # its header sets and each slot's static rows, `{:ok, {%{}, %{}}}` for a site of none;
  # a syntax fault at `["text", line, column]`.
  defp text(_module, nil), do: {:ok, {%{}, %{}}}

  defp text(module, text) when is_binary(text) do
    if function_exported?(module, :text_form, 0) do
      form = module.text_form()

      case form.parse(text, []) do
        {:ok, design, _source_map} ->
          set =
            if function_exported?(module, :text_bind, 1), do: module.text_bind(design), else: %{}

          rows =
            for {slot, %{rows: rows}} <- Map.get(design, :slots, %{}),
                is_list(rows),
                into: %{},
                do: {slot, rows}

          {:ok, {set, rows}}

        {:error, faults} ->
          {:error, for({[:text | at], reason} <- faults, do: {["text" | at], reason})}
      end
    else
      {:error, [{["text"], {:no_text_form, module.id()}}]}
    end
  end

  defp text(_module, _text), do: {:error, [{["text"], {:type, :string}}]}

  # The fragment's slots holding a text's static rows.
  defp with_rows(fragment, rows) when rows == %{}, do: fragment

  defp with_rows(%{slots: slots} = fragment, rows) do
    %{
      fragment
      | slots:
          Map.new(slots, fn {slot, node} ->
            case Map.fetch(rows, slot) do
              {:ok, given} -> {slot, Map.put(node, :rows, given)}
              :error -> {slot, node}
            end
          end)
    }
  end

  # The site's stack, each element a fragment or a use site of a catalog fragment (a map
  # layer stacked into `maps.map`, spec/13 §6): a site's fragment with its parameters
  # bound, those it is not given at their defaults, so two stacked fragments never share
  # a variable by name. A parameter bound to a state source stays a variable with its
  # declaration. Faults are at `["stack", i | path]`.
  defp stacked(stack, registry) do
    {fragments, faults} =
      stack
      |> Enum.with_index()
      |> Enum.map_reduce([], fn {element, i}, faults ->
        case field(element, "ref") do
          nil ->
            {element, faults}

          _ref ->
            case nested(element, registry) do
              {:ok, fragment} -> {fragment, faults}
              {:error, found} -> {nil, faults ++ for({p, r} <- found, do: {["stack", i | p], r})}
            end
        end
      end)

    if faults == [], do: {:ok, fragments}, else: {:error, Fault.sort(faults)}
  end

  defp nested(site, registry) do
    bind = field(site, "bind") || %{}

    with {:ok, module} <- module(registry, field(site, "ref")),
         :ok <- shapes(bind, []),
         :ok <- bindings(module.parameters(), bind) do
      bind = Map.new(bind, fn {k, v} -> {Names.name(k), v} end)
      {state, literal} = Map.split_with(bind, fn {_k, v} -> match?({:state, _}, v) end)

      defaults =
        for {name, %{default: default}} <- module.parameters(),
            not Map.has_key?(bind, name),
            into: %{},
            do: {name, default}

      fragment = module.fragment()
      vars = fragment |> Map.get(:vars, %{}) |> Map.take(Map.keys(state))
      fragment = if vars == %{}, do: Map.delete(fragment, :vars), else: %{fragment | vars: vars}

      Choice.resolve(Var.bind(Document, fragment, urls(module, Map.merge(defaults, literal))))
    end
  end

  # A `:url` parameter given as text is read as the URL it names, so a host's URL policy
  # judges it (spec/02 §10.3); a template's `{s}` hosts rotate over the fragment's
  # `subdomains` parameter, given or at its default.
  defp urls(module, values) do
    parameters = Map.new(module.parameters())

    subdomains =
      Map.get(values, "subdomains") || get_in(parameters, ["subdomains", :default]) || []

    Map.new(values, fn {name, value} ->
      with %{type: :url} <- Map.get(parameters, name),
           true <- is_binary(value),
           {:ok, url} <- Macaw.Layers.Url.new(value, subdomains: subdomains) do
        {name, url}
      else
        _other -> {name, value}
      end
    end)
  end

  # The design applied at its defaults and validated whole: its facts read from the
  # schemas when given, else left for the Frame's context to answer.
  defp applied(design, state, nil, registry_opts) do
    with {:ok, resolved, _values, _bound} <- Apply.variables(design, state),
         {:ok, _checked} <- Document.check(resolved, registry_opts),
         do: {:ok, resolved}
  end

  defp applied(design, state, schemas, registry_opts) do
    case Apply.apply(design, [vars: state, schemas: schemas] ++ registry_opts) do
      {:ok, applied} -> {:ok, applied}
      {:error, faults} -> {:error, faults |> Enum.map(&required/1) |> Enum.uniq() |> Fault.sort()}
    end
  end

  # A fact the bound schema lacks is a requirement of the role it reads, at its binding.
  defp required({_path, {:missing_attribute, slot, field, key}}),
    do: {["slots", slot, field], {:requires, field, key}}

  defp required(fault), do: fault

  defp field(site, key) do
    case Names.fetch(site, key) do
      {:ok, value} -> value
      :error -> nil
    end
  end

  defp module(registry, ref) do
    case is_binary(ref) && Map.fetch(registry, ref) do
      {:ok, module} -> {:ok, module}
      _missing -> {:error, [{["ref"], {:unknown, :catalog, ref}}]}
    end
  end

  defp shapes(bind, stack) do
    faults =
      if(is_map(bind) and not is_struct(bind), do: [], else: [{["bind"], {:type, :map}}]) ++
        if(is_list(stack) and Enum.all?(stack, &(is_map(&1) and not is_struct(&1))),
          do: [],
          else: [{["stack"], {:type, {:list, :fragment}}}]
        )

    if faults == [], do: :ok, else: {:error, faults}
  end

  # Each binding against its parameter, and every required parameter bound.
  defp bindings(parameters, bind) do
    declared = Map.new(parameters)
    given = Map.new(bind, fn {k, v} -> {spelling(k), v} end)

    faults =
      Enum.flat_map(given, fn {name, value} ->
        case Map.fetch(declared, name) do
          :error ->
            [{["bind", name], :unknown_param}]

          {:ok, _p} when is_tuple(value) and elem(value, 0) == :state ->
            state(name, declared[name], value)

          {:ok, p} ->
            typed(name, p, value)
        end
      end) ++
        for {name, p} <- parameters,
            not Map.has_key?(p, :default),
            not Map.has_key?(given, name),
            do: {["bind", name], {:unbound, name}}

    if faults == [], do: :ok, else: {:error, Fault.sort(faults)}
  end

  defp typed(name, p, value) do
    cond do
      value == nil and Map.get(p, :default, :absent) == nil -> []
      value?(p.type, value) -> []
      true -> [{["bind", name], {:type, p.type}}]
    end
  end

  # A parameter bound to a state source: a source's name, and a parameter a state can hold
  # (spec/02 §2.4): a default and a data-model type.
  defp state(name, p, {:state, source}) do
    cond do
      not is_binary(source) -> [{["bind", name], {:type, :state}}]
      not Map.has_key?(p, :default) -> [{["bind", name], :bindable_without_default}]
      declaration(p).type == :term -> [{["bind", name], {:not_bindable, "vars.#{name}"}}]
      true -> []
    end
  end

  defp state(name, _p, _value), do: [{["bind", name], {:type, :state}}]

  defp spelling(k) when is_atom(k), do: Names.name(k)
  defp spelling(k), do: k

  # The applied design held to the schemas a surface binds (§1.2): each read through a
  # scale its field's type cannot take, and each attribute a role requires.
  defp schemas(_applied, nil), do: :ok

  defp schemas(applied, schemas) when is_map(schemas) do
    types =
      case Document.check_types(applied, schemas) do
        :ok -> []
        {:error, faults} -> Enum.flat_map(faults, &scale_type(applied, &1))
      end

    required =
      case Facts.check(applied, schemas) do
        :ok ->
          []

        {:error, faults} ->
          for {_path, {:missing_attribute, slot, field, key}} <- faults,
              do: {["slots", slot, field], {:requires, field, key}}
      end

    case types ++ required do
      [] -> :ok
      faults -> {:error, Fault.sort(Enum.uniq(faults))}
    end
  end

  defp schemas(_applied, _schemas), do: {:error, [{[:schemas], {:type, :map}}]}

  defp scale_type(design, {[:layers, i, :channels, channel], {:invalid_for, type}}) do
    layer = design |> Map.get(:layers, []) |> Enum.at(i, %{})
    role = layer |> Map.get(:channels, %{}) |> Map.get(channel)
    slot = slot_of(Map.get(layer, :data))
    scale = layer |> Map.get(:scales, %{}) |> Map.get(family(channel), family(channel))
    [{["slots", slot, role], {:scale_type, scale, type}}]
  end

  defp scale_type(_design, fault), do: [fault]

  defp slot_of(slot) when is_binary(slot), do: slot
  defp slot_of(%{slot: slot}), do: slot
  defp slot_of(_data), do: nil

  defp family(channel) do
    case channel do
      "x" <> _ -> "x"
      "y" <> _ -> "y"
      other -> other
    end
  end
end
