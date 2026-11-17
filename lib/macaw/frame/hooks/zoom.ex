defmodule Macaw.Frame.Hooks.Zoom do
  @moduledoc """
  The zoom transform helpers (spec/10 §7.6), visualize's `Visualize.Hooks.Zoom`: the
  transform `FrameZoom` writes on the drawing's zoom group, `translate(x,y) scale(k)`, as
  `%{k, x, y}`, so the server reads what the client did with the same arithmetic. The
  transform is client-side: it costs the server nothing; the hook emits `"zoom"` only
  when the view needs more detail, `"view"` when a geographic pan ends, `"reset"` on a
  double-click.

      iex> t = Macaw.Frame.Hooks.Zoom.scale_transform(Macaw.Frame.Hooks.Zoom.identity_transform(), 2, {10, 10})
      iex> Macaw.Frame.Hooks.Zoom.transform_point({10, 10}, t)
      {10, 10}
  """

  @typedoc "A zoom transform: scale `k` and translation `x`, `y`."
  @type t :: %{k: number(), x: number(), y: number()}

  @typedoc "A refusal: faults with their paths."
  @type error :: {:error, [Macaw.Layers.Fault.t()]}

  defguardp transform?(t)
            when is_map(t) and is_number(:erlang.map_get(:k, t)) and
                   is_number(:erlang.map_get(:x, t)) and is_number(:erlang.map_get(:y, t))

  defguardp point?(p)
            when is_tuple(p) and tuple_size(p) == 2 and is_number(elem(p, 0)) and
                   is_number(elem(p, 1))

  @doc "A point under the transform: `{x·k + tx, y·k + ty}`."
  @spec transform_point({number(), number()}, t()) :: {number(), number()} | error()
  def transform_point({x, y} = p, %{k: k, x: tx, y: ty} = t) when point?(p) and transform?(t),
    do: {x * k + tx, y * k + ty}

  def transform_point(p, t),
    do: faults([{point?(p), [], :point}, {transform?(t), [1], :transform}])

  @doc "The point the transform takes to `{x, y}`; a transform of scale zero answers a fault."
  @spec inverse_transform_point({number(), number()}, t()) :: {number(), number()} | error()
  def inverse_transform_point({x, y} = p, %{k: k, x: tx, y: ty} = t)
      when point?(p) and transform?(t) and k != 0,
      do: {(x - tx) / k, (y - ty) / k}

  def inverse_transform_point(p, t) when point?(p) and transform?(t),
    do: {:error, [{[1, :k], {:not_a_number, :k}}]}

  def inverse_transform_point(p, t),
    do: faults([{point?(p), [], :point}, {transform?(t), [1], :transform}])

  @doc "The identity: `%{k: 1, x: 0, y: 0}`."
  @spec identity_transform() :: t()
  def identity_transform, do: %{k: 1, x: 0, y: 0}

  @doc "The transform scaled by `scale` about `{cx, cy}`, which stays where it is."
  @spec scale_transform(t(), number(), {number(), number()}) :: t() | error()
  def scale_transform(%{k: k, x: tx, y: ty} = t, scale, {cx, cy} = c)
      when transform?(t) and is_number(scale) and point?(c),
      do: %{k: k * scale, x: cx - (cx - tx) * scale, y: cy - (cy - ty) * scale}

  def scale_transform(t, scale, c),
    do:
      faults([
        {transform?(t), [], :transform},
        {is_number(scale), [1], :number},
        {point?(c), [2], :point}
      ])

  @doc "The transform moved by `{dx, dy}`."
  @spec translate_transform(t(), number(), number()) :: t() | error()
  def translate_transform(%{k: k, x: tx, y: ty} = t, dx, dy)
      when transform?(t) and is_number(dx) and is_number(dy),
      do: %{k: k, x: tx + dx, y: ty + dy}

  def translate_transform(t, dx, dy),
    do:
      faults([
        {transform?(t), [], :transform},
        {is_number(dx), [1], :number},
        {is_number(dy), [2], :number}
      ])

  defp faults(checks), do: {:error, for({false, at, type} <- checks, do: {at, {:type, type}})}
end
