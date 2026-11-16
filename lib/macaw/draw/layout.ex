defmodule Macaw.Draw.Layout do
  @moduledoc """
  The conventions every layout shares (spec/08 §1): options checked once and every fault
  answered at once, vocabularies read by spelling, and output as columns.

  A layout assigns positions to things that have none of their own: the nodes of a
  hierarchy (`Hierarchy`, `Tree`, `Cluster`, `Pack`, `Partition`, `Treemap`), the nodes and
  links of a network (`Graph`, `Chord`, `Sankey`, `Force`) and the cells of a hexagonal
  binning (`Hexbin`). Every layout is a pure function of its options and its input.

  - **Options** (§1.1). A layout with options is built by `new/1`, which reads every
    option its table lists through `check/2`: a key given as a string is read by its
    spelling, an unknown key is `{[key], :unknown_key}`, and a bad value is a fault with
    the option as its path, every fault at once, ordered by `Macaw.Layers.Fault.sort/1`.
  - **Vocabularies** (§1.2). An enumerated option is one of the layout's own atoms, or the
    string of its spelling, read by `spell/2`; no atom is ever made from text.
  - **Columns** (§1.4). Each layout's `columns` function answers a map from column name,
    a string, to a list, every list of one length, with a `"row"` column naming the input
    row each output row came from and shapes as `Macaw.Draw.IR.Path` values under
    `"path"`. `columns/2` builds one from records.

  Input drawn from data never raises: a missing parent, an unknown node, a cycle, a zero
  or `nil` value each has a defined result or a fault in the answer.
  """

  alias Macaw.Draw.IR.Path
  alias Macaw.Layers.Fault

  @typedoc """
  The type of one option, as `check/2` reads it:

  - `:number`, `:non_negative_number`, `:positive_number`, `:non_negative_integer`,
    `:positive_integer`, `:boolean`: a value of that kind;
  - `:size`: two non-negative numbers, a tuple or a list, read as a tuple;
    `:positive_size` the same of positive numbers;
  - `{:function, arity}`: a function of that arity, its fault `{:type, :function<arity>}`;
  - `{:member, members}`: one of `members`, an atom or the string of its spelling;
  - `{:nil_or, type}`: `nil` or a value of `type`;
  - `{:either, [type], name}`: a value of any of the types, its fault `{:type, name}`;
  - `{:check, fun}`: `fun.(value)` answers `{:ok, value}`, `{:error, reason}` (one fault
    at the option) or `{:error, [{path, reason}]}` (faults below the option).
  """
  @type type ::
          :number
          | :non_negative_number
          | :positive_number
          | :non_negative_integer
          | :positive_integer
          | :boolean
          | :size
          | :positive_size
          | {:function, non_neg_integer()}
          | {:member, [atom()]}
          | {:nil_or, type()}
          | {:either, [type()], atom()}
          | {:check, (term() -> {:ok, term()} | {:error, term()})}

  @typedoc "A layout's option table: each option's key, default and type."
  @type schema :: [{atom(), term(), type()}]

  @typedoc "A refusal: faults with their paths."
  @type error :: {:error, [Fault.t()]}

  @doc """
  Reads `opts`, a keyword list or a map, against `schema` (§1.1): every option the schema
  lists, its default where it is not given, each value checked against its type.

  Answers `{:ok, values}`, a map from every schema key to its value, or
  `{:error, faults}`, every fault at once and sorted. A string key is read as the atom key
  of the same spelling; a key the schema does not list is `{[key], :unknown_key}`, the key
  as given. Options that are not a keyword list or a map are `{[], {:type, :options}}`.

      iex> schema = [{:padding, 0, :non_negative_number}, {:round, false, :boolean}]
      iex> Macaw.Draw.Layout.check(%{"padding" => 2}, schema)
      {:ok, %{padding: 2, round: false}}
      iex> Macaw.Draw.Layout.check([padding: -1, wat: 1], schema)
      {:error, [{[:padding], {:type, :non_negative_number}}, {[:wat], :unknown_key}]}
  """
  @spec check(keyword() | map(), schema()) :: {:ok, %{atom() => term()}} | error()
  def check(opts, schema) when (is_list(opts) or is_map(opts)) and is_list(schema) do
    if valid_schema?(schema), do: read(opts, schema), else: {:error, [{[1], {:type, :schema}}]}
  end

  def check(opts, schema) do
    faults =
      if(is_list(opts) or is_map(opts), do: [], else: [{[], {:type, :options}}]) ++
        if is_list(schema), do: [], else: [{[1], {:type, :schema}}]

    {:error, faults}
  end

  defp valid_schema?(schema),
    do: Enum.all?(schema, &match?({key, _default, _type} when is_atom(key), &1))

  defp read(opts, schema) do
    keys = Enum.map(schema, &elem(&1, 0))

    {given, faults} =
      Enum.reduce(Enum.to_list(opts), {%{}, []}, fn
        {key, value}, {given, faults} when is_atom(key) or is_binary(key) ->
          case known(key, keys) do
            {:ok, atom} -> {Map.put_new(given, atom, value), faults}
            :error -> {given, [{[key], :unknown_key} | faults]}
          end

        _entry, {given, faults} ->
          {given, [{[], {:type, :options}} | faults]}
      end)

    {values, faults} =
      Enum.reduce(schema, {%{}, faults}, fn {key, default, type}, {values, faults} ->
        case Map.fetch(given, key) do
          :error ->
            {Map.put(values, key, default), faults}

          {:ok, value} ->
            case value(value, type) do
              {:ok, read} -> {Map.put(values, key, read), faults}
              {:error, reasons} -> {values, at(key, reasons) ++ faults}
            end
        end
      end)

    case faults do
      [] -> {:ok, values}
      faults -> {:error, faults |> Enum.reverse() |> Enum.uniq() |> Fault.sort()}
    end
  end

  defp known(key, keys) when is_atom(key),
    do: if(key in keys, do: {:ok, key}, else: :error)

  defp known(key, keys), do: spell(key, keys)

  defp at(key, reasons) when is_list(reasons),
    do: Enum.map(reasons, fn {path, reason} -> {[key | path], reason} end)

  defp at(key, {:unknown, :member, value}), do: [{[key], {:unknown, key, value}}]
  defp at(key, reason), do: [{[key], reason}]

  # One value against its type: `{:ok, value}` or `{:error, reason | [{path, reason}]}`.
  defp value(v, :number) when is_number(v), do: {:ok, v}
  defp value(v, :non_negative_number) when is_number(v) and v >= 0, do: {:ok, v}
  defp value(v, :positive_number) when is_number(v) and v > 0, do: {:ok, v}
  defp value(v, :non_negative_integer) when is_integer(v) and v >= 0, do: {:ok, v}
  defp value(v, :positive_integer) when is_integer(v) and v > 0, do: {:ok, v}
  defp value(v, :boolean) when is_boolean(v), do: {:ok, v}
  defp value(v, {:function, arity}) when is_function(v, arity), do: {:ok, v}

  defp value({w, h}, :size) when is_number(w) and is_number(h) and w >= 0 and h >= 0,
    do: {:ok, {w, h}}

  defp value([w, h], :size), do: value({w, h}, :size)

  defp value({w, h}, :positive_size) when is_number(w) and is_number(h) and w > 0 and h > 0,
    do: {:ok, {w, h}}

  defp value([w, h], :positive_size), do: value({w, h}, :positive_size)
  defp value(nil, {:nil_or, _type}), do: {:ok, nil}
  defp value(v, {:nil_or, type}), do: value(v, type)

  defp value(v, {:member, members}) when is_atom(v) or is_binary(v) do
    case spell(v, members) do
      {:ok, atom} -> {:ok, atom}
      :error -> {:error, {:unknown, :member, v}}
    end
  end

  defp value(_v, {:member, _members}), do: {:error, {:type, :spelling}}

  defp value(v, {:either, types, name}) do
    case Enum.find_value(types, &ok(value(v, &1))) do
      nil -> {:error, {:type, name}}
      {read} -> {:ok, read}
    end
  end

  defp value(v, {:check, fun}) when is_function(fun, 1) do
    case fun.(v) do
      {:ok, read} -> {:ok, read}
      {:error, reason} -> {:error, reason}
    end
  end

  defp value(_v, {:function, arity}), do: {:error, {:type, :"function#{arity}"}}
  defp value(_v, type) when is_atom(type), do: {:error, {:type, type}}
  defp value(_v, _type), do: {:error, {:type, :option}}

  defp ok({:ok, read}), do: {read}
  defp ok(_error), do: nil

  @doc """
  Reads `value` against a vocabulary (§1.2): a member atom as it is, or a string that spells
  a member as that member. Answers `{:ok, atom}`, or `:error` for anything else, never
  making an atom from text.

      iex> Macaw.Draw.Layout.spell("slice_dice", [:squarify, :slice_dice])
      {:ok, :slice_dice}
      iex> Macaw.Draw.Layout.spell("spiral", [:squarify, :slice_dice])
      :error
  """
  @spec spell(term(), [atom()]) :: {:ok, atom()} | :error | error()
  def spell(value, members) when is_atom(value) and is_list(members),
    do: if(value in members, do: {:ok, value}, else: :error)

  def spell(value, members) when is_binary(value) and is_list(members) do
    case Enum.find(members, &(is_atom(&1) and Atom.to_string(&1) == value)) do
      nil -> :error
      atom -> {:ok, atom}
    end
  end

  def spell(_value, members) when is_list(members), do: :error
  def spell(_value, _members), do: {:error, [{[1], {:type, :list}}]}

  @doc """
  Output columns from records (§1.4): for each `{name, key}` of `fields`, the column
  `name`, a string, holding `Map.get(record, key)` of every record, in record order. Every
  column has one length, the records' count.

      iex> Macaw.Draw.Layout.columns([%{x: 1, y: 2}, %{x: 3, y: 4}], [{"x", :x}, {"y", :y}])
      %{"x" => [1, 3], "y" => [2, 4]}
  """
  @spec columns([map()], [{String.t(), term()}]) :: %{String.t() => [term()]} | error()
  def columns(records, fields) when is_list(records) and is_list(fields) do
    if Enum.all?(records, &is_map/1) and
         Enum.all?(fields, &match?({name, _} when is_binary(name), &1)),
       do: build(records, fields),
       else: {:error, [{if(Enum.all?(records, &is_map/1), do: [1], else: []), {:type, :list}}]}
  end

  def columns(records, fields) do
    {:error,
     if(is_list(records), do: [], else: [{[], {:type, :list}}]) ++
       if(is_list(fields), do: [], else: [{[1], {:type, :list}}])}
  end

  defp build(records, fields) do
    Map.new(fields, fn {name, key} -> {name, Enum.map(records, &Map.get(&1, key))} end)
  end

  # -- shared by the layouts --------------------------------------------------------------

  @doc false
  # A path from its commands in order, built once (spec/10 §1.2): a layout collects a
  # shape's commands and makes the path in one step. The commands are spec/10's tuples.
  @spec path([Path.command() | tuple()]) :: Path.t()
  def path(commands), do: %Path{commands: commands}

  @doc false
  # The input row a hierarchy node came from: its data when `stratify/3` built it (a row
  # index), otherwise none.
  @spec row(term()) :: non_neg_integer() | nil
  def row(data) when is_integer(data) and data >= 0, do: data
  def row(_data), do: nil

  @doc false
  # Options read as a keyword list or a map for a function's trailing `opts`: the map, or
  # the fault at `position`.
  @spec opts(term(), non_neg_integer()) :: {:ok, map()} | error()
  def opts(opts, _position) when is_map(opts), do: {:ok, opts}

  def opts(opts, position) when is_list(opts) do
    if Enum.all?(opts, &match?({k, _} when is_atom(k), &1)),
      do: {:ok, Map.new(opts)},
      else: {:error, [{[position], {:type, :list}}]}
  end

  def opts(_opts, position), do: {:error, [{[position], {:type, :list}}]}

  @doc false
  # The type faults of positional arguments, the first at `[]` and the others at `[i]`
  # (spec/06 §1.2): every argument whose type does not hold. Called once a clause found
  # one that does not, so the list is never empty but for a struct built by hand.
  @spec types([{term(), atom() | {atom(), module()}}]) :: error()
  def types(args) do
    faults =
      args
      |> Enum.with_index()
      |> Enum.reject(fn {{value, type}, _i} -> type?(value, type) end)
      |> Enum.map(fn {{_value, type}, i} ->
        {if(i == 0, do: [], else: [i]), {:type, name(type)}}
      end)

    case faults do
      [] -> {:error, [{[], {:type, name(elem(hd(args), 1))}}]}
      faults -> {:error, faults}
    end
  end

  defp name({name, _module}), do: name
  defp name(name), do: name

  defp type?(v, {_name, module}), do: is_struct(v, module)
  defp type?(v, :node), do: is_struct(v, Macaw.Draw.Layout.Hierarchy)
  defp type?(v, :graph), do: is_struct(v, Macaw.Draw.Layout.Graph)
  defp type?(v, :function1), do: is_function(v, 1)
  defp type?(v, :function1_or_nil), do: is_nil(v) or is_function(v, 1)
  defp type?(v, :function2), do: is_function(v, 2)
  defp type?(v, :list), do: is_list(v)
  defp type?(v, :map), do: is_map(v)
  defp type?(v, :number), do: is_number(v)
  defp type?(v, :positive_number), do: is_number(v) and v > 0
  defp type?(v, :non_negative_integer), do: is_integer(v) and v >= 0
  defp type?(v, :point), do: match?({x, y} when is_number(x) and is_number(y), v)
  defp type?(v, :spelling), do: is_atom(v) or is_binary(v)
  defp type?(v, :options), do: is_list(v) or is_map(v)
  defp type?(_v, :any), do: true
  defp type?(v, :size_pair), do: match?({w, h} when is_number(w) and is_number(h), v)
  defp type?(_v, _type), do: false
end
