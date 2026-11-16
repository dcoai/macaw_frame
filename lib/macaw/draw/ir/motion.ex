defmodule Macaw.Draw.IR.Motion do
  @moduledoc """
  The motion values every target writes (spec/10 §1.5, §5), copied from visualize's
  `Visualize.IR.Motion` (visualize spec/14 §3.10–§3.12, D-176).

  A style may carry `:transition`, a list of `{property, duration, easing}` (`property`
  `:fill`, `:stroke` or `:opacity`, `duration` in milliseconds, `easing` a
  `Macaw.Draw.Ease` name); `:animation`, `%{name, duration, easing, iterations, delay}`;
  and `:enter` and `:exit`, `%{name, duration, easing}`. A node that moves carries
  `"data-mw-id"`, the identity motion is keyed by.

  SVG writes motion as CSS (`css_easing/1`, `css_transition/1`, `css_properties/1`,
  `css_keyframes/1`, `css_animation/1`, `oklch/1`), a canvas as a span the hooks run
  (`span/3`, `json/1`, `transitions/1`), a leaving node as `exit_attribute/2`; all of them
  ease along the same 21 samples of one curve, `samples/1`, so **one curve** moves every
  target.

      iex> alias Macaw.Draw.IR.Motion
      iex> Motion.css_easing(:linear)
      "linear"
      iex> Motion.samples(:quad_in) |> Enum.take(3)
      [0, 0.0025, 0.01]
      iex> Motion.css_properties(:stroke)
      ["stroke", "stroke-width", "stroke-opacity"]
      iex> Motion.oklch("#ffffff")
      "oklch(1 0 0)"
      iex> Motion.oklch("var(--mw-red, #c23238)")
      "oklch(from var(--mw-red, #c23238) l c h / alpha)"

  An easing that names none is `{[], {:unknown, :ease, spelling}}`, a part of the wrong
  shape a type fault: every function answers a value.
  """

  alias Macaw.Draw.Ease
  alias Macaw.Draw.IR.{Element, Paint, Path, Transform}
  alias Macaw.Draw.Scale.Check
  alias Macaw.Layers.Color

  @typedoc "A property a transition moves."
  @type property :: :fill | :stroke | :opacity

  @typedoc "A resolved transition: what moves, for how long, along which curve."
  @type transition :: [{property(), number(), atom()}]

  @typedoc "A refusal: faults with their paths."
  @type error :: {:error, [Macaw.Layers.Fault.t()]}

  # The easing is sampled at t = 0, 0.05, …, 1: CSS's `linear()` and the hooks read the
  # same points (spec/10 §1.5).
  @steps 20

  # Every easing's samples, computed when the module compiles (visualize #812).
  @samples Map.new(Ease.names(), fn
             :linear ->
               {:linear, [0, 1]}

             easing ->
               {:ok, curve} = Ease.by_name(easing)

               {easing,
                for i <- 0..@steps do
                  rounded = Float.round(curve.(i / @steps) * 1.0, 4)
                  if rounded == trunc(rounded), do: trunc(rounded), else: rounded
                end}
           end)

  @samples_json Map.new(Map.values(@samples), fn samples ->
                  {samples, "[" <> Enum.map_join(samples, ",", &Path.format_number/1) <> "]"}
                end)

  # The values a keyframe may hold, in the order a span writes them.
  @properties [:opacity, :x, :y, :rotate, :scale]

  @doc """
  The easing's 21 values at `t = 0, 0.05, …, 1`, each rounded to 4 decimals; `[0, 1]` for
  `:linear`, which two points draw exactly. A name is an atom or its string.
  """
  @spec samples(atom() | String.t()) :: [number()] | error
  def samples(easing) do
    with {:ok, name} <- name(easing), do: Map.fetch!(@samples, name)
  end

  defp name(easing) when is_atom(easing) or is_binary(easing) do
    case Ease.by_name(easing) do
      {:ok, fun} -> {:ok, fun |> Function.info(:name) |> elem(1)}
      error -> error
    end
  end

  defp name(easing), do: Ease.by_name(easing)

  @doc "The easing as CSS: `linear`, or `linear()` of `samples/1`."
  @spec css_easing(atom() | String.t()) :: String.t() | error
  def css_easing(easing) do
    case samples(easing) do
      [0, 1] -> "linear"
      [_ | _] = s -> "linear(" <> Enum.map_join(s, ", ", &Path.format_number/1) <> ")"
      error -> error
    end
  end

  @doc """
  The CSS properties a property moves (spec/10 §1.5): `fill` → `fill`, `fill-opacity`;
  `stroke` → `stroke`, `stroke-width`, `stroke-opacity`; `opacity` → `opacity`; never
  `all`.
  """
  @spec css_properties(property()) :: [String.t()] | error
  def css_properties(:fill), do: ["fill", "fill-opacity"]
  def css_properties(:stroke), do: ["stroke", "stroke-width", "stroke-opacity"]
  def css_properties(:opacity), do: ["opacity"]
  def css_properties("fill"), do: css_properties(:fill)
  def css_properties("stroke"), do: css_properties(:stroke)
  def css_properties("opacity"), do: css_properties(:opacity)

  def css_properties(p) when is_atom(p) or is_binary(p),
    do: {:error, [{[], {:unknown, :property, spelling(p)}}]}

  def css_properties(_p), do: Check.bad(:property)

  @doc """
  The CSS `transition` value of a resolved transition: each CSS property a property
  moves, its duration and its easing, joined by commas.

      iex> Macaw.Draw.IR.Motion.css_transition([{:opacity, 300, :linear}])
      "opacity 300ms linear"
  """
  @spec css_transition(transition()) :: String.t() | error
  def css_transition(transition) when is_list(transition) do
    parts =
      Enum.with_index(transition, fn
        {property, duration, easing}, i when is_number(duration) ->
          with [_ | _] = props <- css_properties(property),
               ease when is_binary(ease) <- css_easing(easing) do
            Enum.map_join(props, ", ", &"#{&1} #{Path.format_number(duration)}ms #{ease}")
          else
            {:error, faults} -> {:error, at(faults, [i])}
          end

        _part, i ->
          {:error, [{[i], {:type, :transition}}]}
      end)

    joined(parts, ", ")
  end

  def css_transition(_transition), do: Check.bad(:list)

  @doc """
  A color as `oklch()`, so CSS interpolates it in OKLab (spec/10 §1.5): a color term, or a
  literal `Macaw.Layers.Color.parse/1` reads, as its coordinates; an `oklch(…)` as it is;
  any other string, a theme's `var(--mw-…, literal)` or a transform's `color-mix(…)`, as
  the relative color `oklch(from <value> l c h / alpha)`. `:none`, `:current_color`, a
  paint and any other term pass through.
  """
  @spec oklch(term()) :: term()
  def oklch("oklch(" <> _ = color), do: color
  def oklch("var(" <> _ = color), do: "oklch(from #{color} l c h / alpha)"
  def oklch(%Color{} = color), do: coordinates(color)

  def oklch(color) when is_binary(color) do
    case Color.parse(color) do
      %Color{} = parsed -> coordinates(parsed)
      nil -> "oklch(from #{color} l c h / alpha)"
    end
  end

  def oklch(other), do: other

  defp coordinates(color) do
    %{l: l, c: c, h: h, opacity: a} = Color.to_oklch(color)
    # A gray has no hue: `0`, which is what CSS reads a powerless hue as.
    {c, h} = if c < 1.0e-4, do: {0, 0}, else: {c, h}
    coords = Enum.map_join([tidy(l), tidy(c), tidy(Float.round(h * 1.0, 2))], " ", &num/1)
    if a < 1, do: "oklch(#{coords} / #{num(tidy(a))})", else: "oklch(#{coords})"
  end

  @doc """
  The arguments of a motion span: `[id, box, transitions, animation, enter, exit]` for a
  node that names its identity, drawn with `style`, its effective style (its own over its
  groups'), trailing absent parts left out. A node whose style moves nothing has a span
  too, with no transitions: a hook then knows what it shows when a later stream moves it.

      iex> rect = Macaw.Draw.IR.Element.rect(0, 0, 4, 2)
      iex> Macaw.Draw.IR.Motion.span("f.1.#1", rect, %{transition: [{:opacity, 200, :linear}]})
      ["f.1.#1", [0, 0, 4, 2], [["opacity", 200, [0, 1]]]]
  """
  @spec span(String.t(), Element.t(), map()) :: list() | error
  def span(id, %Element{} = node, style) when is_binary(id) and is_map(style) do
    with transitions when is_list(transitions) <-
           transitions(Map.get(style, :transition) || []),
         {:ok, animation} <- optional(style[:animation], &animation/1),
         {:ok, enter} <- optional(style[:enter], &presence(:enter, &1)),
         {:ok, exit} <- optional(style[:exit], &presence(:exit, &1)) do
      [id, box(node), transitions, animation, enter, exit]
      |> Enum.reverse()
      |> Enum.drop_while(&is_nil/1)
      |> Enum.reverse()
    end
  end

  def span(id, node, style),
    do: Check.types([{id, :string}, {node, {:struct, Element, :element}}, {style, :map}])

  defp optional(nil, _fun), do: {:ok, nil}

  defp optional(part, fun) do
    case fun.(part) do
      {:error, _} = error -> error
      value -> {:ok, value}
    end
  end

  # An entrance or an exit as the span carries it: the name, the duration, the samples and
  # a built-in's keyframes, `nil` for `:explode` and a host's.
  defp presence(kind, %{name: name, duration: duration, easing: easing}) do
    with [_ | _] = samples <- samples(easing),
         do: [to_string(name), duration, samples, wire_keyframes({kind, name})]
  end

  defp presence(kind, _part), do: {:error, [{[kind], {:type, :motion}}]}

  @doc """
  The text of `data-mw-exit` for `node` leaving with `exit` (spec/10 §5): the name, the
  duration, the samples, the node's box as drawn and a built-in's keyframes, as JSON.

      iex> exit = %{name: :fade, duration: 300, easing: :linear}
      iex> Macaw.Draw.IR.Motion.exit_attribute(exit, Macaw.Draw.IR.Element.rect(0, 0, 4, 2))
      ~s(["fade",300,[0,1],[0,0,4,2],[[0,1,null,null,null,null],[1,0,null,null,null,null]]])
  """
  @spec exit_attribute(map(), Element.t()) :: String.t() | error
  def exit_attribute(%{name: name, duration: duration, easing: easing}, %Element{} = node)
      when is_number(duration) do
    with [_ | _] = samples <- samples(easing) do
      json([to_string(name), duration, samples, box(node), wire_keyframes({:exit, name})])
    end
  end

  def exit_attribute(exit, node),
    do: Check.types([{exit, :exit}, {node, {:struct, Element, :element}}])

  # The node's tight box as drawn: its bounds mapped through its own transform, the
  # corners' bounds, in the user units the span opens in (visualize #677).
  defp box(%Element{transform: transform} = node) do
    case {Paint.bounds(node), transform} do
      {{x, y, w, h}, nil} ->
        [x, y, w, h]

      {{x, y, w, h}, %Transform{} = t} ->
        case Transform.to_matrix(t) do
          {_, _, _, _, _, _} = m ->
            {xs, ys} =
              [{x, y}, {x + w, y}, {x, y + h}, {x + w, y + h}]
              |> Enum.map(&Transform.apply_matrix(m, &1))
              |> Enum.unzip()

            {x0, x1} = Enum.min_max(xs)
            {y0, y1} = Enum.min_max(ys)

            if Transform.empty?(t), do: [x, y, w, h], else: [x0, y0, x1 - x0, y1 - y0]

          _faults ->
            nil
        end

      _none ->
        nil
    end
  end

  # A resolved animation as the span carries it: the keyframes' name, the duration, the
  # samples, the iterations (`nil` for infinite), the delay and a built-in's keyframes.
  defp animation(%{name: name, duration: d, easing: e, iterations: n, delay: delay}) do
    with [_ | _] = samples <- samples(e) do
      iterations = if n == :infinite, do: nil, else: n
      [to_string(name), d, samples, iterations, delay, wire_keyframes(name)]
    end
  end

  defp animation(_part), do: {:error, [{[:animation], {:type, :motion}}]}

  defp wire_keyframes(name) do
    case keyframes(name) do
      [_ | _] = frames ->
        for {offset, values} <- frames, do: [offset | Enum.map(@properties, &Map.get(values, &1))]

      _host ->
        nil
    end
  end

  @doc """
  A built-in's keyframes: offsets from `0` to `1`, each with the values there of
  `:opacity`, `:x`, `:y` (a translation in user units), `:rotate` (degrees, about the
  center of the node's box as drawn) and `:scale`. The animations are `:pulse`, `:blink`,
  `:shake` and `:spin`; the entrances `{:enter, :fade}` and `{:enter, :grow}`; the exits
  `{:exit, :fade}` and `{:exit, :shrink}` (`{:exit, :explode}` is drawn by the hooks).
  Any other name, a host's, is `{:error, [{[], {:unknown, :keyframes, spelling}}]}`.

      iex> Macaw.Draw.IR.Motion.keyframes(:pulse)
      [{0, %{opacity: 1}}, {0.5, %{opacity: 0.35}}, {1, %{opacity: 1}}]
  """
  @spec keyframes(atom() | {:enter | :exit, atom()}) :: [{number(), map()}] | error
  def keyframes(:pulse), do: [{0, %{opacity: 1}}, {0.5, %{opacity: 0.35}}, {1, %{opacity: 1}}]

  def keyframes(:blink),
    do: [{0, %{opacity: 1}}, {0.4999, %{opacity: 1}}, {0.5, %{opacity: 0}}, {1, %{opacity: 0}}]

  def keyframes(:shake) do
    for {offset, x} <- [{0, 0}, {0.2, -3}, {0.4, 3}, {0.6, -3}, {0.8, 3}, {1, 0}],
        do: {offset, %{x: x}}
  end

  def keyframes(:spin), do: [{0, %{rotate: 0}}, {1, %{rotate: 360}}]
  def keyframes({:enter, :fade}), do: [{0, %{opacity: 0}}, {1, %{opacity: 1}}]
  def keyframes({:enter, :grow}), do: [{0, %{scale: 0}}, {1, %{scale: 1}}]
  def keyframes({:exit, :fade}), do: [{0, %{opacity: 1}}, {1, %{opacity: 0}}]
  def keyframes({:exit, :shrink}), do: [{0, %{scale: 1}}, {1, %{scale: 0}}]
  def keyframes(name), do: {:error, [{[], {:unknown, :keyframes, spelling(name)}}]}

  @doc """
  A built-in's keyframes as CSS: `@keyframes mw-<name> { … }` (`mw-enter-<name>` for an
  entrance), each offset a percentage, `opacity` as itself, `x` and `y` as `translate`,
  `rotate` and `scale` as the individual transform properties, which compose with a
  node's transform.

      iex> Macaw.Draw.IR.Motion.css_keyframes(:spin)
      "@keyframes mw-spin { 0% { rotate: 0deg; } 100% { rotate: 360deg; } }"
  """
  @spec css_keyframes(atom() | {:enter | :exit, atom()}) :: String.t() | error
  def css_keyframes(name) do
    with [_ | _] = frames <- keyframes(name) do
      body =
        Enum.map_join(frames, " ", fn {offset, values} ->
          "#{num(tidy(offset * 100))}% { #{css_values(values)} }"
        end)

      "@keyframes #{keyframes_name(name)} { #{body} }"
    end
  end

  @doc false
  # The CSS name of a built-in's keyframes: `mw-<name>`, `mw-<kind>-<name>`.
  @spec keyframes_name(atom() | {atom(), atom()}) :: String.t()
  def keyframes_name({kind, name}), do: "mw-#{kind}-#{name}"
  def keyframes_name(name), do: "mw-#{name}"

  defp css_values(values) do
    [
      values[:opacity] && "opacity: #{num(values.opacity)};",
      (values[:x] || values[:y]) &&
        "translate: #{num(values[:x] || 0)}px #{num(values[:y] || 0)}px;",
      values[:rotate] && "rotate: #{num(values.rotate)}deg;",
      values[:scale] && "scale: #{num(values.scale)};"
    ]
    |> Enum.reject(&(&1 in [nil, false]))
    |> Enum.join(" ")
  end

  @doc """
  The CSS `animation` value of a resolved animation: the keyframes (`mw-<name>` for a
  built-in, a host's name as it is), the duration, the easing, the delay and the
  iterations.

      iex> Macaw.Draw.IR.Motion.css_animation(%{name: :pulse, duration: 1200, easing: :linear, iterations: :infinite, delay: 0})
      "mw-pulse 1200ms linear 0ms infinite"
  """
  @spec css_animation(map()) :: String.t() | error
  def css_animation(%{name: name, duration: d, easing: e, iterations: n, delay: delay})
      when is_number(d) and is_number(delay) and (is_atom(name) or is_binary(name)) do
    with ease when is_binary(ease) <- css_easing(e) do
      keyframes = if is_binary(name), do: name, else: keyframes_name(name)
      iterations = if n == :infinite, do: "infinite", else: num(n)
      "#{keyframes} #{num(d)}ms #{ease} #{num(delay)}ms #{iterations}"
    end
  end

  def css_animation(_animation), do: Check.bad(:animation)

  @doc """
  The resolved transition as the canvas encoders write it: `[[property, duration,
  samples], …]`.
  """
  @spec transitions(transition()) :: [list()] | error
  def transitions(transition) when is_list(transition) do
    parts =
      Enum.with_index(transition, fn
        {property, duration, easing}, i when property in [:fill, :stroke, :opacity] ->
          case samples(easing) do
            [_ | _] = s -> [Atom.to_string(property), duration, s]
            {:error, faults} -> {:error, at(faults, [i])}
          end

        _part, i ->
          {:error, [{[i], {:type, :transition}}]}
      end)

    case for({:error, faults} <- parts, do: faults) do
      [] -> parts
      faults -> {:error, List.flatten(faults)}
    end
  end

  def transitions(_transition), do: Check.bad(:list)

  @doc """
  A span's arguments as JSON text: lists, strings, numbers and `nil`, numbers formatted as
  path data is, every string escaped; the text the `:json` command and the binary record
  both carry. A term of no JSON form here (a map, a tuple) is written as its inspected
  string.

      iex> Macaw.Draw.IR.Motion.json(["a\\"b", 1.5, nil, [0, 1]])
      ~S(["a\\"b",1.5,null,[0,1]])
  """
  @spec json(term()) :: String.t()
  def json(value), do: value |> encode() |> IO.iodata_to_binary()

  defp encode(nil), do: "null"

  defp encode(list) when is_list(list) do
    case @samples_json do
      %{^list => json} -> json
      _other -> ["[", list |> Enum.map(&encode/1) |> Enum.intersperse(","), "]"]
    end
  end

  defp encode(n) when is_number(n), do: Path.format_number(n)
  defp encode(atom) when is_atom(atom), do: encode(Atom.to_string(atom))
  defp encode(string) when is_binary(string), do: ["\"", escape(string), "\""]
  defp encode(other), do: encode(inspect(other))

  # An identity with nothing to escape, nearly every one, is written as it is.
  defp escape(string) do
    if plain?(string), do: string, else: escaped(string)
  end

  defp plain?(<<c, _rest::binary>>) when c in [?", ?\\] or c < 0x20, do: false
  defp plain?(<<_c, rest::binary>>), do: plain?(rest)
  defp plain?(<<>>), do: true

  defp escaped(string) do
    for <<c::utf8 <- string>>, into: "" do
      case c do
        ?" -> ~S(\")
        ?\\ -> ~S(\\)
        c when c < 0x20 -> "\\u" <> String.pad_leading(Integer.to_string(c, 16), 4, "0")
        c -> <<c::utf8>>
      end
    end
  end

  defp joined(parts, separator) do
    case for({:error, faults} <- parts, do: faults) do
      [] -> Enum.join(parts, separator)
      faults -> {:error, List.flatten(faults)}
    end
  end

  defp at(faults, prefix), do: Enum.map(faults, fn {path, reason} -> {prefix ++ path, reason} end)

  defp spelling(name) when is_atom(name), do: Atom.to_string(name)
  defp spelling(name) when is_binary(name), do: name
  defp spelling(name), do: inspect(name)

  defp tidy(n) do
    rounded = Float.round(n * 1.0, 4)
    if rounded == trunc(rounded), do: trunc(rounded), else: rounded
  end

  defp num(n), do: Path.format_number(n)
end
