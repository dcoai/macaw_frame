defmodule Macaw.Draw.Geo.Options do
  @moduledoc false
  # The option reader every geo module's `new` shares (spec/09 §1, spec/08 §1.1): a keyword
  # list or a map, each key an atom or the string of its spelling, every option checked and
  # every fault answered at once, each at its option's path, ordered by
  # `Macaw.Layers.Fault.sort/1`. No atom is made from a key: a key that spells no option is
  # `{[key], :unknown_key}` at the key as given.

  alias Macaw.Layers.{Fault, Vocabulary}

  @type fault :: Fault.t()
  @typedoc "An option's checker: the value read, or the reason it is refused."
  @type checker :: (term() -> {:ok, term()} | {:error, term()})

  # `opts` read against `table`, `[{key, default, checker}]`: a map of every key to its
  # value (the default where it is not given), or every fault.
  @spec read(term(), [{atom(), term(), checker()}]) :: {:ok, map()} | {:error, [fault()]}
  def read(opts, table) when is_list(opts) or (is_map(opts) and not is_struct(opts)) do
    if is_map(opts) or Enum.all?(opts, &match?({_, _}, &1)) do
      keys = Vocabulary.table(Enum.map(table, &elem(&1, 0)))

      {given, faults} =
        Enum.reduce(opts, {%{}, []}, fn {key, value}, {given, faults} ->
          case key(keys, key) do
            {:ok, option} -> {Map.put(given, option, value), faults}
            :error -> {given, [{[key], :unknown_key} | faults]}
          end
        end)

      {values, faults} =
        Enum.reduce(table, {%{}, faults}, fn {key, default, check}, {values, faults} ->
          case Map.fetch(given, key) do
            :error ->
              {Map.put(values, key, default), faults}

            {:ok, value} ->
              case check.(value) do
                {:ok, read} -> {Map.put(values, key, read), faults}
                {:error, {:at, path, reason}} -> {values, [{[key | path], reason} | faults]}
                {:error, reason} -> {values, [{[key], reason} | faults]}
              end
          end
        end)

      if faults == [], do: {:ok, values}, else: {:error, Fault.sort(faults)}
    else
      {:error, [{[], {:type, :options}}]}
    end
  end

  def read(_opts, _table), do: {:error, [{[], {:type, :options}}]}

  defp key(keys, key) when is_atom(key) do
    if Map.has_key?(keys, Atom.to_string(key)), do: {:ok, key}, else: :error
  end

  defp key(keys, key), do: Vocabulary.fetch(keys, key)

  # ── Checkers ────────────────────────────────────────────────────────────────────────

  @spec number(term()) :: {:ok, number()} | {:error, term()}
  def number(v) when is_number(v), do: {:ok, v}
  def number(_v), do: {:error, {:type, :number}}

  @spec positive_number(term()) :: {:ok, number()} | {:error, term()}
  def positive_number(v) when is_number(v) and v > 0, do: {:ok, v}
  def positive_number(_v), do: {:error, {:type, :positive_number}}

  @spec non_negative_number(term()) :: {:ok, number()} | {:error, term()}
  def non_negative_number(v) when is_number(v) and v >= 0, do: {:ok, v}
  def non_negative_number(_v), do: {:error, {:type, :non_negative_number}}

  @spec positive_integer(term()) :: {:ok, pos_integer()} | {:error, term()}
  def positive_integer(v) when is_integer(v) and v > 0, do: {:ok, v}
  def positive_integer(_v), do: {:error, {:type, :positive_integer}}

  @spec non_negative_integer(term()) :: {:ok, non_neg_integer()} | {:error, term()}
  def non_negative_integer(v) when is_integer(v) and v >= 0, do: {:ok, v}
  def non_negative_integer(_v), do: {:error, {:type, :non_negative_integer}}

  @spec boolean(term()) :: {:ok, boolean()} | {:error, term()}
  def boolean(v) when is_boolean(v), do: {:ok, v}
  def boolean(_v), do: {:error, {:type, :boolean}}

  # Two numbers, as a tuple or a two-element list (a document's form): the tuple.
  @spec pair(term()) :: {:ok, {number(), number()}} | {:error, term()}
  def pair({a, b}) when is_number(a) and is_number(b), do: {:ok, {a, b}}
  def pair([a, b]) when is_number(a) and is_number(b), do: {:ok, {a, b}}
  def pair(_v), do: {:error, {:type, :pair}}

  # Two positive numbers, as `pair/1` reads them.
  @spec positive_pair(term()) :: {:ok, {number(), number()}} | {:error, term()}
  def positive_pair(v) do
    case pair(v) do
      {:ok, {a, b}} when a > 0 and b > 0 -> {:ok, {a, b}}
      _other -> {:error, {:type, :positive_pair}}
    end
  end

  # An extent `[[x0, y0], [x1, y1]]` (or of tuples), its first corner below and west of
  # its second: `[[x0, y0], [x1, y1]]` of numbers.
  @spec extent(term()) :: {:ok, [[number()]]} | {:error, term()}
  def extent(v) do
    case corners(v) do
      {:ok, {{x0, y0}, {x1, y1}}} when x0 < x1 and y0 < y1 -> {:ok, [[x0, y0], [x1, y1]]}
      {:ok, _inverted} -> {:error, :inverted}
      :error -> {:error, {:type, :extent}}
    end
  end

  defp corners(v) do
    case pair_of_pairs(v) do
      {:ok, corners} -> {:ok, corners}
      :error -> :error
    end
  end

  # Two pairs, as `[[a, b], [c, d]]` or of tuples: `{{a, b}, {c, d}}`, or `:error`.
  @spec pair_of_pairs(term()) :: {:ok, {{number(), number()}, {number(), number()}}} | :error
  def pair_of_pairs([a, b]), do: pair_of_pairs({a, b})

  def pair_of_pairs({a, b}) do
    case {pair(a), pair(b)} do
      {{:ok, a}, {:ok, b}} -> {:ok, {a, b}}
      _other -> :error
    end
  end

  def pair_of_pairs(_v), do: :error

  # A member of `members`, by atom or by spelling: an unknown one is
  # `{:unknown, name, spelling}`.
  @spec member([atom()], atom()) :: checker()
  def member(members, name) do
    fn
      v when is_atom(v) and not is_nil(v) and not is_boolean(v) ->
        if v in members, do: {:ok, v}, else: {:error, {:unknown, name, Atom.to_string(v)}}

      v when is_binary(v) ->
        case Vocabulary.fetch(members, v) do
          {:ok, member} -> {:ok, member}
          :error -> {:error, {:unknown, name, v}}
        end

      _v ->
        {:error, {:type, name}}
    end
  end

  # `nil`, or what `check` reads.
  @spec nilable(checker()) :: checker()
  def nilable(check), do: fn v -> if is_nil(v), do: {:ok, nil}, else: check.(v) end
end
