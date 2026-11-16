defmodule Macaw.Draw.Shape.Accessor do
  @moduledoc false
  # The accessors every shape generator takes (spec/07 §1.1): a 1-arity function, a field
  # name (an atom or a string, read from a map datum by spelling), or a numeric constant.
  # A field is read by `Macaw.Layers.Names.fetch/2`, which finds `:v` under `"v"` and the
  # other way round as `Macaw.Data.Table.get/2` does; a `Macaw.Draw` module references no
  # `Macaw.Data.Table` (spec/00 §1.1), and this read keeps no per-process memory. A
  # coordinate that is not a number is undefined (§1.1): `read/2` answers `nil` for it,
  # and the generators break a run or draw nothing there.

  alias Macaw.Layers.Names

  @type t :: (term() -> term())

  # The default accessors read tuple elements 0 and 1, and nothing from any other datum.
  @doc false
  @spec first(term()) :: term()
  def first(d) when is_tuple(d) and tuple_size(d) > 0, do: elem(d, 0)
  def first(_d), do: nil

  @doc false
  @spec second(term()) :: term()
  def second(d) when is_tuple(d) and tuple_size(d) > 1, do: elem(d, 1)
  def second(_d), do: nil

  @doc false
  @spec zero(term()) :: 0
  def zero(_d), do: 0

  @doc false
  @spec identity(term()) :: term()
  def identity(d), do: d

  # An accessor as a function: `{:ok, fun}`, or `:error` for a term that is none of the
  # three forms. `nil` is no field name.
  @spec normalize(term()) :: {:ok, t()} | :error
  def normalize(fun) when is_function(fun, 1), do: {:ok, fun}
  def normalize(n) when is_number(n), do: {:ok, fn _d -> n end}
  def normalize(nil), do: :error
  def normalize(field) when is_atom(field) or is_binary(field), do: {:ok, field(field)}
  def normalize(_other), do: :error

  # A field accessor: a map datum's field of either spelling, `nil` for any other datum.
  @spec field(atom() | String.t()) :: t()
  def field(name) do
    fn
      d when is_map(d) ->
        case Names.fetch(d, name) do
          {:ok, value} -> value
          :error -> nil
        end

      _d ->
        nil
    end
  end

  # `struct` with `key` set to the accessor, or the setter's fault at `[]`.
  @spec put(struct(), atom(), term()) :: struct() | {:error, [Macaw.Layers.Fault.t()]}
  def put(struct, key, accessor) do
    case normalize(accessor) do
      {:ok, fun} -> Map.put(struct, key, fun)
      :error -> {:error, [{[], {:type, :accessor}}]}
    end
  end

  # As `put/3`, `nil` clearing the setting.
  @spec put_or_clear(struct(), atom(), term()) :: struct() | {:error, [Macaw.Layers.Fault.t()]}
  def put_or_clear(struct, key, nil), do: Map.put(struct, key, nil)
  def put_or_clear(struct, key, accessor), do: put(struct, key, accessor)

  # A predicate setter's value: a 1-arity function, or `nil` clearing it.
  @spec put_predicate(struct(), term()) :: struct() | {:error, [Macaw.Layers.Fault.t()]}
  def put_predicate(struct, predicate) when is_function(predicate, 1) or is_nil(predicate),
    do: Map.put(struct, :defined, predicate)

  def put_predicate(_struct, _predicate), do: {:error, [{[], {:type, :predicate}}]}

  # The number an accessor gives for a datum, or `nil` when it gives anything else.
  @spec read(t(), term()) :: number() | nil
  def read(n, _d) when is_number(n), do: n
  def read(nil, _d), do: nil

  def read(fun, d) do
    case fun.(d) do
      n when is_number(n) -> n
      _other -> nil
    end
  end

  # A label or fill accessor (spec/07 §1.1): a function, an atom field, or a constant, a
  # string for a `:label` and a color value of macaw_layers for a `:fill`. `nil` clears it.
  @spec styled(term(), :label | :fill) :: {:ok, t() | nil} | :error
  def styled(nil, _kind), do: {:ok, nil}
  def styled(fun, _kind) when is_function(fun, 1), do: {:ok, fun}
  def styled(field, _kind) when is_atom(field), do: {:ok, field(field)}
  def styled(text, :label) when is_binary(text), do: {:ok, fn _d -> text end}

  def styled(color, :fill) do
    if Macaw.Layers.Color.value?(color), do: {:ok, fn _d -> color end}, else: :error
  end

  def styled(_other, _kind), do: :error

  # `struct` with `key` set to the label or fill accessor, or the setter's fault at `[]`.
  @spec put_styled(struct(), atom(), term(), :label | :fill) ::
          struct() | {:error, [Macaw.Layers.Fault.t()]}
  def put_styled(struct, key, value, kind) do
    case styled(value, kind) do
      {:ok, fun} -> Map.put(struct, key, fun)
      :error -> {:error, [{[], {:type, kind}}]}
    end
  end
end
