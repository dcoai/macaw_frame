defmodule Macaw.Frame.Document.Limits do
  @moduledoc """
  The frame document's own limits (spec/02 §9.2): what rendering a design read from
  elsewhere can be made to cost, checked over the migrated value.

  | Limit | Default | What it bounds |
  |---|---|---|
  | `ticks` | `1_000` | an axis's tick count |
  | `iterations` | `10_000` | a layout's iterations: a force step's `ticks` |
  | `counts` | `1_000_000` | every other count a step reads: thresholds, samples, `n`, `width`, a grid's dimensions |

  A host tightens a limit with a plain value, or raises one only by naming the raise,
  `{:raise, max}`, through `limits:` as the kernel's (`Macaw.Layers.Limits`) are; the
  kernel's `bytes`, `depth` and `items` are its own. A value over a limit is
  `{path, {:limit, name, max, given}}`. A variable is not a literal and is not checked.

      iex> design = %{frames: %{"main" => %{kind: "cartesian", axes: [%{scale: "x", side: :bottom, ticks: 5000}]}}}
      iex> Macaw.Frame.Document.Limits.counts(design, [])
      [{[:frames, "main", :axes, 0, :ticks], {:limit, :ticks, 1000, 5000}}]
  """

  alias Macaw.Layers.Fault

  @defaults %{ticks: 1_000, iterations: 10_000, counts: 1_000_000}
  @kernel Map.keys(Macaw.Layers.Limits.defaults())
  @count_keys ~w(thresholds samples n width size count)

  @typedoc "A limit of this type."
  @type name :: :ticks | :iterations | :counts

  @doc "The type's sanity values."
  @spec defaults() :: %{name() => pos_integer()}
  def defaults, do: @defaults

  @doc """
  The limits a reader applies, `given` over `defaults/0`: `{:ok, limits}`, or every fault
  by name. The kernel's own names are left to it; any other name is `:unknown_key`, a
  value neither a positive integer nor `{:raise, max}` is `{:limit_value, default}`, a
  plain value above the default `{:limit_loosened, default}` and a raise not above it
  `{:limit_not_raised, default}`.

      iex> Macaw.Frame.Document.Limits.new(ticks: 100, bytes: 10)
      {:ok, %{ticks: 100, iterations: 10_000, counts: 1_000_000}}
      iex> Macaw.Frame.Document.Limits.new(ticks: 5_000)
      {:error, [{[:ticks], {:limit_loosened, 1000}}]}
  """
  @spec new(term()) :: {:ok, %{name() => pos_integer()}} | {:error, [Fault.t(), ...]}
  def new(given) when is_map(given) and not is_struct(given), do: given |> Map.to_list() |> new()

  def new(given) when is_list(given) do
    if Enum.all?(given, &match?({_, _}, &1)) do
      {limits, faults} =
        Enum.reduce(given, {@defaults, []}, fn {name, value}, {limits, faults} ->
          case limit(name, value) do
            :kernel -> {limits, faults}
            {:ok, max} -> {Map.put(limits, name, max), faults}
            {:error, reason} -> {limits, faults ++ [{[name], reason}]}
          end
        end)

      if faults == [], do: {:ok, limits}, else: {:error, Fault.sort(faults)}
    else
      {:error, [{[], {:type, :keyword}}]}
    end
  end

  def new(_other), do: {:error, [{[], {:type, :keyword}}]}

  defp limit(name, _value) when name in @kernel, do: :kernel

  defp limit(name, value) when is_map_key(@defaults, name) do
    default = Map.fetch!(@defaults, name)

    case value do
      n when is_integer(n) and n > 0 and n <= default -> {:ok, n}
      n when is_integer(n) and n > default -> {:error, {:limit_loosened, default}}
      {:raise, n} when is_integer(n) and n > default -> {:ok, n}
      {:raise, n} when is_integer(n) and n > 0 -> {:error, {:limit_not_raised, default}}
      _other -> {:error, {:limit_value, default}}
    end
  end

  defp limit(_name, _value), do: {:error, :unknown_key}

  @doc """
  Every count of a design over its limit, by path (§9.2): `limits` as `new/1` takes them,
  or the limits it answers. A `limits` that does not read answers its own faults under
  `[:limits]`.
  """
  @spec counts(term(), term()) :: [Fault.t()]
  def counts(design, limits) when is_list(limits) or (is_map(limits) and not is_struct(limits)) do
    case new(limits) do
      {:ok, limits} -> design |> walk(limits) |> Fault.sort()
      {:error, faults} -> for {path, reason} <- faults, do: {[:limits | path], reason}
    end
  end

  def counts(_design, _limits), do: [{[:limits], {:type, :keyword}}]

  defp walk(%{} = design, limits) when not is_struct(design) do
    axes(Map.get(design, :frames), limits) ++ layers(Map.get(design, :layers), limits)
  end

  defp walk(_design, _limits), do: []

  defp axes(frames, limits) when is_map(frames) and not is_struct(frames) do
    for {name, %{axes: axes}} <- frames,
        is_list(axes),
        {axis, i} <- Enum.with_index(axes),
        fault <- ticks(axis, [:frames, name, :axes, i, :ticks], limits),
        do: fault
  end

  defp axes(_frames, _limits), do: []

  defp ticks(%{ticks: n}, path, limits) when is_integer(n), do: over(:ticks, n, path, limits)

  defp ticks(%{ticks: values}, path, limits) when is_list(values),
    do: over(:ticks, length(values), path, limits)

  defp ticks(%{ticks: %{} = node}, path, limits) when not is_struct(node) do
    count = Map.get(node, :count)
    values = Map.get(node, :values)

    if(is_integer(count), do: over(:ticks, count, path ++ [:count], limits), else: []) ++
      if is_list(values), do: over(:ticks, length(values), path ++ [:values], limits), else: []
  end

  defp ticks(_axis, _path, _limits), do: []

  defp layers(layers, limits) when is_list(layers) do
    for {%{data: %{steps: steps}}, i} <- Enum.with_index(layers),
        is_list(steps),
        {step, j} <- Enum.with_index(steps),
        is_map(step) and not is_struct(step),
        {key, value} <- step,
        fault <- step_count(spell(key), value, [:layers, i, :data, :steps, j, key], limits),
        do: fault
  end

  defp layers(_layers, _limits), do: []

  defp step_count("ticks", n, path, limits) when is_integer(n),
    do: over(:iterations, n, path, limits)

  defp step_count(key, n, path, limits) when key in @count_keys and is_integer(n),
    do: over(:counts, n, path, limits)

  defp step_count(key, list, path, limits) when key in @count_keys and is_list(list) do
    case key do
      "thresholds" ->
        over(:counts, length(list), path, limits)

      _dimensions ->
        for {n, k} <- Enum.with_index(list),
            is_integer(n),
            f <- over(:counts, n, path ++ [k], limits),
            do: f
    end
  end

  defp step_count(_key, _value, _path, _limits), do: []

  defp over(name, given, path, limits) do
    max = Map.fetch!(limits, name)
    if given > max, do: [{path, {:limit, name, max, given}}], else: []
  end

  defp spell(key) when is_atom(key), do: Atom.to_string(key)
  defp spell(key), do: key
end
