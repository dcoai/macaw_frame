defmodule Macaw.Frame.Style.Defaults do
  @moduledoc """
  Defaults inherited by container and layer kind (spec/02 §3.8): what a style does not say
  comes from the containers the element sits in.

  An element's defaults are its containers' in order, farthest first (the theme's root,
  the design, the frame, the element's own `defaults`); for each, its part defaults, then
  its entry for the element's layer kind; the site's stack is laid over the result. A
  label, an axis and a legend take the part defaults alone. **The base is never written
  onto an element** (`base/0`): it is what the backends already draw when a key is
  absent.

      iex> design = %{"line" => %{stroke: %{cap: :round}}, stroke: %{width: 2}}
      iex> frame = %{stroke: %{width: 3}}
      iex> Macaw.Frame.Style.Defaults.layer([design, frame], "line")
      %{stroke: %{width: 3, cap: :round}}
      iex> Macaw.Frame.Style.Defaults.layer([design, frame], "area")
      %{stroke: %{width: 3}}
  """

  alias Macaw.Frame.Style.Parts

  @base %{
    fill: %{opacity: 1},
    stroke: %{opacity: 1, width: 1, join: :miter, cap: :butt, placement: :center},
    font: %{
      family: :font_family,
      size: :font_size,
      weight: :normal,
      style: :normal,
      line_height: 1.2
    },
    text: %{offset: [0, 0], angle: 0},
    effect: %{type: :none, radius: 3},
    marker: %{shape: :circle, size: 64},
    curve: %{type: :linear},
    opacity: 1,
    blend: :normal
  }

  @doc "The theme's root defaults: every part, defined (§3.8)."
  @spec base() :: map()
  def base, do: @base

  @doc """
  The defaults an element of layer kind `kind` inherits from `containers`, farthest first:
  each container's parts, then its entry for the kind; with `kind` `nil` (a label, an
  axis, a legend) the parts alone. A container that is no map gives nothing.
  """
  @spec layer(term(), term()) :: map()
  def layer(containers, kind) when is_list(containers) do
    Enum.reduce(containers, %{}, fn container, acc ->
      acc |> Parts.merge(parts(container)) |> Parts.merge(entry(container, kind))
    end)
  end

  def layer(_containers, _kind), do: %{}

  @doc "A container's part defaults: its node without its kind entries."
  @spec parts(term()) :: map()
  def parts(%{} = container) when not is_struct(container),
    do: Map.reject(container, fn {key, _value} -> is_binary(key) end)

  def parts(_container), do: %{}

  @doc "A container's entry for a layer kind, `%{}` when it has none."
  @spec entry(term(), term()) :: map()
  def entry(%{} = container, kind) when is_binary(kind) and not is_struct(container) do
    case Map.get(container, kind) do
      %{} = entry when not is_struct(entry) -> entry
      _none -> %{}
    end
  end

  def entry(_container, _kind), do: %{}
end
