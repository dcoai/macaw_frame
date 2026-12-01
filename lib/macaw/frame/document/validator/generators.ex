defmodule Macaw.Frame.Document.Validator.Generators do
  @moduledoc false
  # Where a generator call may stand and what it names (spec/02 §3.13): in a style stack,
  # and in a solid paint's or an effect's `color`. Anywhere else it is that position's type
  # fault: under `defs` and in a defaults node a paint's or an effect's generator color is
  # `{:type, :color}`, and a gradient's stops, a theme and a scale's range refuse one by
  # their own types.
  #
  # A call's name and arity are checked against the registry the read was given by
  # `Macaw.Draw.Generators.check/2` (macaw_draw spec/07 §25): `{:undeclared, :generator, name}`,
  # `{:arity, :generator, name, n}`. A fragment validated alone, or a read given no
  # `generators:`, does not look a name up.

  alias Macaw.Draw.Generators

  @colored [:paint, :stroke, :effect]

  @doc false
  # The reader's `generators:` option as a registry: a list of modules handed to
  # `Macaw.Draw.Generators.registry/1`, whose faults are the read's under `[:generators]`;
  # a registry it built (a map) as it is; none, `nil`.
  @spec options(keyword()) :: {:ok, keyword()} | {:error, [Macaw.Base.Fault.t(), ...]}
  def options(opts) do
    case Keyword.get(opts, :generators) do
      nil ->
        {:ok, opts}

      registry when is_map(registry) and not is_struct(registry) ->
        {:ok, opts}

      modules when is_list(modules) ->
        case Generators.registry(modules) do
          {:ok, registry} ->
            {:ok, Keyword.put(opts, :generators, registry)}

          {:error, faults} ->
            {:error, for({path, reason} <- faults, do: {[:generators | path], reason})}
        end

      _other ->
        {:error, [{[:generators], {:type, :list}}]}
    end
  end

  @doc false
  # A stored call at a position that takes one: looked up when the walk has a registry and
  # looks references up.
  @spec call(Generators.call(), list(), map()) :: [Macaw.Base.Fault.t()]
  def call(call, path, %{refs?: true, generators: registry}) when is_map(registry) do
    case Generators.check(registry, call) do
      :ok -> []
      {:error, reason} when is_tuple(reason) -> [{path, reason}]
      {:error, _faults} -> [{path, {:type, :generator}}]
    end
  end

  def call(_call, _path, _ctx), do: []

  @doc false
  @spec faults(atom(), map(), list(), map()) :: [Macaw.Base.Fault.t()]
  def faults(kind, %{color: {:generate, _name, _args}}, path, %{no_generators: true})
      when kind in @colored,
      do: [{path ++ [:color], {:type, :color}}]

  def faults(_kind, _map, _path, _ctx), do: []
end
