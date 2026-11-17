defmodule Macaw.Frame.Style.Motion do
  @moduledoc """
  A style's motion parts resolved (spec/02 §3.10–§3.12): its transition, its animation,
  and how an element enters and exits, each with its defaults in place. Motion is a
  generated stylesheet, never a `<style>` element in the drawing: each distinct resolved
  part is a class whose rule goes into the Frame's generated stylesheet (spec/10).

      iex> Macaw.Frame.Style.Motion.transition(%{fill: %{duration: 400}})
      [%{property: :fill, duration: 400, easing: :cubic_in_out}]
      iex> Macaw.Frame.Style.Motion.animation(%{name: :pulse})
      %{name: :pulse, duration: 1000, easing: :linear, iterations: :infinite, delay: 0}
  """

  @properties [:fill, :stroke, :opacity]
  @keyframes %{
    pulse: [{0, %{opacity: 1}}, {0.5, %{opacity: 0.35}}, {1, %{opacity: 1}}],
    blink: [{0, %{opacity: 1}}, {0.4999, %{opacity: 1}}, {0.5, %{opacity: 0}}, {1, %{opacity: 0}}],
    shake: Enum.zip([0, 0.2, 0.4, 0.6, 0.8, 1], Enum.map([0, -3, 3, -3, 3, 0], &%{x: &1})),
    spin: [{0, %{rotate: 0}}, {1, %{rotate: 360}}]
  }
  @presence %{
    enter: %{duration: 400, easing: :cubic_out, names: [:fade, :grow]},
    exit: %{duration: 400, easing: :cubic_out, names: [:fade, :shrink, :explode]}
  }

  @doc "The motion parts of a style."
  @spec keys() :: [atom(), ...]
  def keys, do: [:transition, :animation, :enter, :exit]

  @doc "Whether a style carries a motion part, so its elements carry their rows' identity (§3.10)."
  @spec moves?(term()) :: boolean()
  def moves?(style) when is_map(style), do: Enum.any?(keys(), &Map.has_key?(style, &1))
  def moves?(_style), do: false

  @doc """
  A resolved style's motion parts in the form `Macaw.Draw.IR.Motion` draws them (spec/10
  §1.5, §5): `:transition` as `[{property, duration, easing}]`, `:animation` as
  `%{name, duration, easing, iterations, delay}`, `:enter` and `:exit` as `%{name,
  duration, easing}`, each with its defaults in place; a part that moves nothing (a
  transition of duration `0`, an animation of `0` iterations) and one that does not read
  are left out. The generated stylesheet and the SVG renderer's motion classes are both
  written from these.

      iex> Macaw.Frame.Style.Motion.drawn(%{transition: %{fill: %{duration: 400}}, fill: "red"})
      %{transition: [{:fill, 400, :cubic_in_out}]}
      iex> Macaw.Frame.Style.Motion.drawn(%{transition: %{duration: 0}})
      %{}
  """
  @spec drawn(term()) :: %{optional(atom()) => term()}
  def drawn(style) when is_map(style) and not is_struct(style) do
    transition =
      for %{property: p, duration: d, easing: e} <- transition(Map.get(style, :transition)),
          do: {p, d, e}

    presence =
      for side <- [:enter, :exit],
          %{} = node <- [Map.get(style, side)],
          {:ok, part} <- [presence(node, side)],
          into: %{},
          do: {side, part}

    %{}
    |> put_part(:transition, if(transition == [], do: nil, else: transition))
    |> put_part(:animation, animation(Map.get(style, :animation)))
    |> Map.merge(presence)
  end

  def drawn(_style), do: %{}

  defp put_part(map, _key, nil), do: map
  defp put_part(map, key, value), do: Map.put(map, key, value)

  @doc """
  A transition part as the properties it moves (§3.10): the part's own `duration` and
  `easing` move all three, an entry per property moves that one alone; `300` ms and
  `:cubic_in_out` when absent. A duration of `0` moves nothing.
  """
  @spec transition(term()) :: [%{property: atom(), duration: number(), easing: atom()}]
  def transition(node) when is_map(node) and not is_struct(node) do
    own = Map.take(node, [:duration, :easing])
    entries = for property <- @properties, is_map(Map.get(node, property)), do: property

    properties = if entries == [] and own != %{}, do: @properties, else: entries

    for property <- properties,
        part = Map.merge(own, Map.get(node, property, %{})),
        duration = Map.get(part, :duration, 300),
        is_number(duration) and duration > 0,
        do: %{
          property: property,
          duration: duration,
          easing: Map.get(part, :easing, :cubic_in_out)
        }
  end

  def transition(_node), do: []

  @doc """
  An animation part with its defaults (§3.11): `1000` ms, `:linear`, `:infinite`, no
  delay; `nil` for a part with no name, or with `0` iterations, which runs nothing.
  """
  @spec animation(term()) :: map() | nil
  def animation(%{name: name} = node) when not is_struct(node) and name != nil do
    part =
      Map.merge(
        %{duration: 1000, easing: :linear, iterations: :infinite, delay: 0},
        Map.take(node, [:duration, :easing, :iterations, :delay])
      )

    if part.iterations == 0, do: nil, else: Map.put(part, :name, name)
  end

  def animation(_node), do: nil

  @doc """
  The keyframes of a built-in animation (§3.11), each `{offset, properties}`; `:error` for
  a host's keyframes, which the host's stylesheet holds.

      iex> Macaw.Frame.Style.Motion.keyframes(:pulse)
      {:ok, [{0, %{opacity: 1}}, {0.5, %{opacity: 0.35}}, {1, %{opacity: 1}}]}
  """
  @spec keyframes(term()) :: {:ok, list()} | :error
  def keyframes(name), do: Map.fetch(@keyframes, name)

  @doc """
  An enter or exit part with its defaults (§3.12): `400` ms and `:cubic_out`;
  `{:error, [{[:name], {:enum, names}}]}` for a name that is no built-in and no string.
  """
  @spec presence(term(), term()) :: {:ok, map()} | {:error, list()}
  def presence(%{} = node, side) when side in [:enter, :exit] and not is_struct(node) do
    %{names: names} = defaults = Map.fetch!(@presence, side)
    name = Map.get(node, :name)

    if name in names or is_binary(name) do
      {:ok, Map.merge(Map.drop(defaults, [:names]), Map.take(node, [:name, :duration, :easing]))}
    else
      {:error, [{[:name], {:enum, names}}]}
    end
  end

  def presence(_node, _side), do: {:error, [{[], {:type, :node}}]}

  @doc """
  The pieces of an explosion (§3.12): the element's box cut into a 4 × 4 grid, piece `i`
  flying outward from the box's center to `(0.6 + 0.4·hᵢ)·(1.5·max(w, h) + 20)` with
  `hᵢ = ((7·i) mod 16) / 15`, turning by `((37·i) mod 90) − 45` degrees, so an explosion
  is the same on every run and backend.

      iex> [first | _] = Macaw.Frame.Style.Motion.explode(10, 10)
      iex> {first.distance, first.turn}
      {21.0, -45}
  """
  @spec explode(term(), term()) ::
          [%{piece: 0..15, distance: float(), turn: integer()}] | {:error, list()}
  def explode(w, h) when is_number(w) and is_number(h) do
    for i <- 0..15 do
      hi = rem(7 * i, 16) / 15
      %{piece: i, distance: (0.6 + 0.4 * hi) * (1.5 * max(w, h) + 20), turn: rem(37 * i, 90) - 45}
    end
  end

  def explode(_w, _h), do: {:error, [{[], {:type, :number}}]}
end
