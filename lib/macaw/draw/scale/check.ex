defmodule Macaw.Draw.Scale.Check do
  @moduledoc false
  # The checks every scale module shares (spec/06 §1.2, §2.2): a domain or a range of two
  # numbers, a boolean flag, a tick count read as a hint, and the type faults of the
  # arguments of a function, each at its path.

  @type fault :: Macaw.Layers.Fault.t()

  # A two-element list of numbers, or a two-tuple where `tuple?`: the list, or the faults.
  @spec pair(term(), boolean()) :: {:ok, [number()]} | {:error, [fault()]}
  def pair(value, tuple? \\ false)
  def pair({a, b}, true), do: pair([a, b], false)

  def pair([a, b], _tuple?) do
    case number_faults([a, b], 0) do
      [] -> {:ok, [a, b]}
      faults -> {:error, faults}
    end
  end

  def pair(_value, _tuple?), do: {:error, [{[], {:type, :pair}}]}

  # The faults of a list whose elements must be numbers, each at its index.
  @spec number_faults([term()], non_neg_integer()) :: [fault()]
  def number_faults(values, from) do
    values
    |> Enum.with_index(from)
    |> Enum.reject(fn {v, _i} -> is_number(v) end)
    |> Enum.map(fn {_v, i} -> {[i], {:type, :number}} end)
  end

  # Positional arguments that must all be numbers: the first is the subject, at `[]`, the
  # others at `[n]`. Always an error: called once a clause found one that is not.
  @spec numbers([term()]) :: {:error, [fault()]}
  def numbers(args), do: types(Enum.map(args, &{&1, :number}))

  # Positional arguments with their expected types: the faults of every one whose type
  # does not hold, the first at `[]`. A type `{:scale, module}` is a struct of the module,
  # its fault `{:type, :scale}`. When every argument has its type, the subject is a struct
  # built by hand whose fields the module cannot read, and that is its fault.
  @spec types([{term(), atom() | tuple()}]) :: {:error, [fault()]}
  def types(args) do
    faults =
      args
      |> Enum.with_index()
      |> Enum.reject(fn {{value, type}, _i} -> type?(value, type) end)
      |> Enum.map(fn {{_value, type}, i} -> {path(i), {:type, name(type)}} end)

    case faults do
      [] -> {:error, [{[], {:type, :scale}}]}
      faults -> {:error, faults}
    end
  end

  defp name({:scale, _module}), do: :scale
  defp name({:struct, _module, name}), do: name
  defp name(type), do: type

  defp path(0), do: []
  defp path(i), do: [i]

  @spec type?(term(), atom()) :: boolean()
  def type?(v, :number), do: is_number(v)
  def type?(v, :boolean), do: is_boolean(v)
  def type?(v, :flag), do: v in [0, 1]
  def type?(v, :integer), do: is_integer(v)
  def type?(v, :function), do: is_function(v)
  def type?({:generate, _name, args}, :call), do: is_list(args)
  def type?(v, :list), do: is_list(v)
  def type?(v, :count), do: is_number(v)
  def type?(v, :atom), do: is_atom(v)
  def type?(v, :map), do: is_map(v)
  def type?(v, :string), do: is_binary(v)
  def type?(v, {:scale, module}), do: is_struct(v, module)
  def type?(v, {:struct, module, _name}), do: is_struct(v, module)
  def type?(_v, _type), do: false

  # A tick count read as a hint (spec/06 §1.4): any positive number as it is, zero or
  # below as 1.
  @spec count(number()) :: number()
  def count(n) when n <= 0, do: 1
  def count(n), do: n

  # The fault of a subject that is not the scale a module takes.
  @spec not_scale() :: {:error, [fault()]}
  def not_scale, do: {:error, [{[], {:type, :scale}}]}

  # The fault of a setter's argument of the wrong type, at `[]`.
  @spec bad(atom()) :: {:error, [fault()]}
  def bad(type), do: {:error, [{[], {:type, type}}]}

  # Clamps `x` to `[lo, hi]`.
  @spec clamp(number(), number(), number()) :: number()
  def clamp(x, lo, hi), do: x |> max(lo) |> min(hi)
end
