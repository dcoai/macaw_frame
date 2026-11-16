defmodule Macaw.Draw.Render.Motion do
  @moduledoc """
  The motion sheet of a drawing (spec/10 §5), copied from visualize's
  `Visualize.Chart.Frame.Motion`, taking resolved styles rather than a chart frame: SVG
  moves through CSS, and under the strict CSP that CSS is a **generated stylesheet**,
  never a `<style>` in the page (macaw spec/10 §1, rule 3).

  `sheet(styles)` answers `{css, classes}` for the motion parts of the resolved styles a
  document can draw: every distinct `:transition`, `:animation` and `:enter` part.

  - **Classes.** Each distinct part is one class, `mw-transition-<h>`, `mw-animation-<h>`
    or `mw-enter-<h>`, `<h>` the base-36 `:erlang.phash2/1` of the resolved part, so the
    same part has the same class in every sheet that holds it, a theme's included.
  - **Rules.** A transition: `.c, :where(.c) * { transition: … }`, each property as the
    CSS properties it moves, never `all`, the easing `linear()` of the samples. An
    animation: `.c { animation: <keyframes> <duration>ms <easing> <delay>ms <iterations>;
    transform-box: fill-box; transform-origin: center; }`, on a wrapper group of its own.
    An enter: `.c { animation: mw-enter-<name> <duration>ms <easing> 0ms 1; … }` on an
    outer wrapper. The built-ins' `@keyframes` for each one drawn; a host's keyframes
    name as it is, held to a CSS identifier.
  - **Reduced motion ends every sheet**, which a document cannot turn off.

  The SVG renderer (`Macaw.Draw.Render.SVG`) writes the classes in `:css` resolution:
  a node's transition class on the node, its fill and stroke as `oklch()` where a
  transition moves them, so CSS interpolates in OKLab; an animation and an enter as
  wrapper groups, so a spin turns about the node as drawn; and, on a node that names its
  identity, `data-mw-exit` for its exit (`Macaw.Draw.IR.Motion.exit_attribute/2`), which
  the motion hook plays. In `:literal` resolution nothing is written and the node draws
  its end state.
  """

  alias Macaw.Draw.IR.{Element, Motion, Path}
  alias Macaw.Draw.Scale.Check

  @typedoc "A motion part: its kind and its resolved value."
  @type part :: {:transition | :animation | :enter, term()}

  @typedoc "A refusal: faults with their paths."
  @type error :: {:error, [Macaw.Layers.Fault.t()]}

  @reduced ~s|@media (prefers-reduced-motion: reduce) { [class*="mw-transition-"], | <>
             ~s|[class*="mw-transition-"] * { transition: none !important } | <>
             ~s|[class*="mw-animation-"], [class*="mw-enter-"] { animation: none !important } }|

  @kinds [:transition, :animation, :enter]

  @doc ~S"""
  The generated stylesheet of `styles` and the class of each distinct motion part:
  `{css, %{part => class}}`. Styles that carry no motion answer `{"", %{}}`, a document
  that declares no sheet. A part of the wrong shape, or a host's keyframes name that is
  not a CSS identifier, is `{:error, [{[i, kind], reason}]}` at the style's index.

      iex> {css, classes} = Macaw.Draw.Render.Motion.sheet([%{transition: [{:opacity, 200, :linear}]}])
      iex> [class] = Map.values(classes)
      iex> String.starts_with?(css, ".#{class}, :where(.#{class}) * { transition: opacity 200ms linear; }")
      true
  """
  @spec sheet([map()]) :: {String.t(), %{part() => String.t()}} | error
  def sheet(styles) when is_list(styles) do
    found =
      for {style, i} <- Enum.with_index(styles),
          kind <- @kinds,
          is_map(style),
          value = Map.get(style, kind),
          value not in [nil, []],
          do: {i, kind, value}

    style_faults =
      for {style, i} <- Enum.with_index(styles), not is_map(style), do: {[i], {:type, :map}}

    faults =
      style_faults ++ Enum.flat_map(found, fn {i, kind, value} -> part_faults(i, kind, value) end)

    case faults do
      [] -> written(found |> Enum.map(fn {_i, kind, value} -> {kind, value} end) |> Enum.uniq())
      faults -> {:error, faults}
    end
  end

  def sheet(_styles), do: Check.bad(:list)

  defp written([]), do: {"", %{}}

  defp written(parts) do
    classes = Map.new(parts, &{&1, class(&1)})
    sorted = Enum.sort_by(parts, &Map.fetch!(classes, &1))

    rules = fn kind, fun ->
      for {^kind, value} = p <- sorted, do: fun.(Map.fetch!(classes, p), value)
    end

    keyframes =
      for {kind, %{name: name}} <- sorted,
          kind in [:animation, :enter],
          is_atom(name),
          css = Motion.css_keyframes(if kind == :enter, do: {:enter, name}, else: name),
          is_binary(css),
          uniq: true,
          do: css

    css =
      rules.(:transition, &transition_rule/2) ++
        keyframes ++
        rules.(:animation, &animation_rule/2) ++ rules.(:enter, &enter_rule/2) ++ [@reduced]

    {Enum.join(css, "\n"), classes}
  end

  defp transition_rule(class, transition),
    do: ".#{class}, :where(.#{class}) * { transition: #{Motion.css_transition(transition)}; }"

  defp animation_rule(class, animation),
    do:
      ".#{class} { animation: #{Motion.css_animation(animation)}; " <>
        "transform-box: fill-box; transform-origin: center; }"

  defp enter_rule(class, %{name: name, duration: duration, easing: easing}) do
    keyframes = if is_binary(name), do: name, else: Motion.keyframes_name({:enter, name})

    ".#{class} { animation: #{keyframes} #{Path.format_number(duration)}ms " <>
      "#{Motion.css_easing(easing)} 0ms 1; transform-box: fill-box; transform-origin: center; }"
  end

  # The faults of one part: its shape, its easings and a host's keyframes name.
  defp part_faults(i, :transition, value) do
    case Motion.css_transition(value) do
      {:error, faults} -> at(faults, [i, :transition])
      _css -> []
    end
  end

  defp part_faults(i, :animation, value) do
    with true <- is_map(value),
         css when is_binary(css) <- Motion.css_animation(value) do
      name_faults(i, :animation, value.name)
    else
      {:error, faults} -> at(faults, [i, :animation])
      false -> [{[i, :animation], {:type, :motion}}]
    end
  end

  defp part_faults(i, :enter, %{name: name, duration: d, easing: e}) when is_number(d) do
    case Motion.css_easing(e) do
      {:error, faults} -> at(faults, [i, :enter])
      _css -> name_faults(i, :enter, name)
    end
  end

  defp part_faults(i, :enter, _value), do: [{[i, :enter], {:type, :motion}}]

  defp name_faults(i, kind, name) when is_binary(name) do
    if identifier?(name), do: [], else: [{[i, kind], {:not_identifier, name}}]
  end

  defp name_faults(i, kind, name) when is_atom(name) do
    frames = if kind == :enter, do: {:enter, name}, else: name

    case Motion.keyframes(frames) do
      {:error, _} -> [{[i, kind], {:unknown, :keyframes, Atom.to_string(name)}}]
      _frames -> []
    end
  end

  defp name_faults(i, kind, _name), do: [{[i, kind], {:type, :name}}]

  defp at(faults, prefix), do: Enum.map(faults, fn {path, reason} -> {prefix ++ path, reason} end)

  @doc """
  The motion classes a resolved style carries, in the order the renderer writes them:
  its transition's, its animation's, its enter's. A style without motion has none.

      iex> Macaw.Draw.Render.Motion.classes(%{fill: "red"})
      []
  """
  @spec classes(map()) :: [String.t()] | error
  def classes(style) when is_map(style) do
    for kind <- @kinds,
        value = Map.get(style, kind),
        value not in [nil, []],
        do: class({kind, value})
  end

  def classes(_style), do: Check.bad(:map)

  @doc """
  The class of one part: `mw-<kind>-<h>`, `<h>` the base-36 `:erlang.phash2/1` of the
  resolved value.

      iex> Macaw.Draw.Render.Motion.class({:transition, [{:opacity, 200, :linear}]}) ==
      ...>   "mw-transition-" <> Macaw.Draw.IR.Element.hash([{:opacity, 200, :linear}])
      true
  """
  @spec class(part()) :: String.t() | error
  def class({kind, value}) when kind in @kinds, do: "mw-#{kind}-" <> Element.hash(value)
  def class(_part), do: Check.bad(:part)

  @doc """
  Whether a host's keyframes name is a CSS identifier, `-?[_a-zA-Z][_a-zA-Z0-9-]*`.

      iex> {Macaw.Draw.Render.Motion.identifier?("wobble-2"), Macaw.Draw.Render.Motion.identifier?("2x;}")}
      {true, false}
  """
  @spec identifier?(term()) :: boolean()
  def identifier?("-" <> name), do: start?(name)
  def identifier?(name) when is_binary(name), do: start?(name)
  def identifier?(_name), do: false

  defp start?(<<c, rest::binary>>) when c == ?_ or c in ?a..?z or c in ?A..?Z, do: rest?(rest)
  defp start?(_name), do: false

  defp rest?(<<c, rest::binary>>)
       when c in [?_, ?-] or c in ?a..?z or c in ?A..?Z or c in ?0..?9,
       do: rest?(rest)

  defp rest?(<<>>), do: true
  defp rest?(_rest), do: false
end
