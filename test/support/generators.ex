defmodule Macaw.Frame.Test.Generators do
  @moduledoc """
  StreamData generators shared by the suites (spec/14 §9): numbers in and out of a
  domain, domains and ranges, degenerate inputs, and any term at all for the totality
  properties. Later steps add scenes, paths, documents and deliveries.
  """

  use ExUnitProperties

  @doc "A finite float or integer of moderate size."
  def number do
    one_of([integer(-1_000_000..1_000_000), float(min: -1.0e6, max: 1.0e6)])
  end

  @doc "A two-element numeric domain, possibly reversed or collapsed."
  def domain do
    gen(all(a <- number(), b <- number()), do: [a, b])
  end

  @doc "A strictly positive two-element domain (log scales)."
  def positive_domain do
    gen(all(a <- float(min: 1.0e-6, max: 1.0e6), b <- float(min: 1.0e-6, max: 1.0e6)),
      do: [a, b]
    )
  end

  @doc "A pixel range."
  def range do
    gen(all(a <- integer(0..2000), b <- integer(0..2000)), do: [a, b])
  end

  @doc """
  Any term, for totality: scalars, strings, atoms, lists, maps and tuples, nested, with
  the odd values a careless caller passes (nil, empty containers, NaN-free floats).
  """
  def any do
    one_of([
      constant(nil),
      constant([]),
      constant(%{}),
      boolean(),
      atom(:alphanumeric),
      string(:printable, max_length: 8),
      number(),
      term()
    ])
  end

  @doc "A coordinate in the ordinary pixel range (visualize's `PathGen.coord/0`)."
  def coord, do: float(min: -1000.0, max: 1000.0)

  @doc "One path command of any kind of spec/10 §1.2, absolute and relative, 0/1 arc flags."
  def command do
    radius = float(min: 1.0, max: 50.0)
    angle = float(min: 0.0, max: 180.0)
    flag = member_of([0, 1])

    one_of([
      tuple({constant(:M), coord(), coord()}),
      tuple({constant(:m), coord(), coord()}),
      tuple({constant(:L), coord(), coord()}),
      tuple({constant(:l), coord(), coord()}),
      tuple({constant(:H), coord()}),
      tuple({constant(:h), coord()}),
      tuple({constant(:V), coord()}),
      tuple({constant(:v), coord()}),
      tuple({constant(:C), coord(), coord(), coord(), coord(), coord(), coord()}),
      tuple({constant(:c), coord(), coord(), coord(), coord(), coord(), coord()}),
      tuple({constant(:S), coord(), coord(), coord(), coord()}),
      tuple({constant(:s), coord(), coord(), coord(), coord()}),
      tuple({constant(:Q), coord(), coord(), coord(), coord()}),
      tuple({constant(:q), coord(), coord(), coord(), coord()}),
      tuple({constant(:T), coord(), coord()}),
      tuple({constant(:t), coord(), coord()}),
      tuple({constant(:A), radius, radius, angle, flag, flag, coord(), coord()}),
      tuple({constant(:a), radius, radius, angle, flag, flag, coord(), coord()}),
      constant(:Z)
    ])
  end

  @doc "A `Macaw.Draw.IR.Path` of up to `max_length` generated commands."
  def path(max_length \\ 12),
    do: map(list_of(command(), max_length: max_length), &Macaw.Draw.IR.Path.from_commands/1)

  alias Macaw.Draw.IR.{Element, Transform}

  @doc "A style of a few of spec/10 §1.1's keys, colors as terms and as strings."
  def style do
    key_value =
      one_of([
        tuple({constant(:fill), member_of([:none, "#3b6fa8", Macaw.Layers.Color.rgb(1, 2, 3)])}),
        tuple({constant(:stroke), member_of([:none, :current_color, "var(--mw-axis, #666)"])}),
        tuple({constant(:stroke_width), float(min: 0.0, max: 4.0)}),
        tuple({constant(:opacity), float(min: 0.0, max: 1.0)}),
        tuple({constant(:stroke_linecap), member_of([:butt, :round, :square])}),
        tuple({constant(:class), member_of(["mark", ["a", "b"]])}),
        tuple({constant(:blend), member_of([:multiply, :color_dodge, :normal])})
      ])

    map(list_of(key_value, max_length: 3), &Map.new/1)
  end

  @doc "A well-formed leaf node of a geometric type, with a generated style and transform."
  def leaf do
    n = float(min: -500.0, max: 500.0)
    pos = float(min: 0.0, max: 200.0)

    node =
      one_of([
        map({n, n, pos, pos, style()}, fn {x, y, w, h, s} -> Element.rect(x, y, w, h, s) end),
        map({n, n, pos, style()}, fn {x, y, r, s} -> Element.circle(x, y, r, s) end),
        map({n, n, pos, pos, style()}, fn {x, y, a, b, s} -> Element.ellipse(x, y, a, b, s) end),
        map({n, n, n, n, style()}, fn {a, b, c, d, s} -> Element.line(a, b, c, d, s) end),
        map({list_of({n, n}, min_length: 1, max_length: 4), style()}, fn {p, s} ->
          Element.polygon(p, s)
        end),
        map({list_of({n, n}, min_length: 1, max_length: 4), style()}, fn {p, s} ->
          Element.polyline(p, s)
        end),
        map({path(6), style()}, fn {p, s} -> Element.path(p, s) end),
        map({string(:printable, max_length: 6), n, n, style()}, fn {t, x, y, s} ->
          Element.text(t, x, y, s)
        end)
      ])

    bind(node, fn node ->
      map(
        member_of([nil, Transform.translate(3, 4), Transform.rotate(15)]),
        &%{node | transform: &1}
      )
    end)
  end

  @doc "A well-formed scene: groups of generated leaves, nested up to two deep."
  def scene do
    nested(leaf(), fn children -> map(style(), &Element.group(children, style: &1)) end)
  end

  defp nested(leaf, group) do
    one_of([
      leaf,
      bind(list_of(leaf, max_length: 4), group),
      bind(list_of(bind(list_of(leaf, max_length: 3), group), max_length: 3), group)
    ])
  end

  @doc """
  A malformed scene and the faults its renderer answers (spec/10 §2.5): a group of
  well-formed leaves among which some are an unknown type, a rect missing its width, a
  circle whose `cx` is no number, or a path with a command of no shape, each fault at its
  child's path.
  """
  def malformed_scene do
    bad =
      one_of([
        constant({%Element{type: :blob}, {:unknown_type, :blob}}),
        constant(
          {%{Element.rect(0, 0, 1, 1) | attrs: %{x: 0, y: 0, height: 1}}, {:missing_attr, :width}}
        ),
        constant(
          {%{Element.circle(0, 0, 1) | attrs: %{cx: "a", cy: 0, r: 1}}, {:not_a_number, :cx}}
        ),
        constant(
          {Element.path(Macaw.Draw.IR.Path.from_commands([{:M, 0, 0}, {:Y, 1}])),
           {:bad_command, {:Y, 1}}}
        )
      ])

    child = one_of([map(leaf(), &{&1, nil}), bad])

    gen all(
          top <- list_of(child, min_length: 1, max_length: 5),
          inner <- list_of(child, max_length: 4),
          bad_one <- bad
        ) do
      inner_group = {Element.group(Enum.map(inner, &elem(&1, 0))), nil}
      children = top ++ [inner_group, bad_one]

      faults =
        for {{_node, fault}, i} <- Enum.with_index(children), fault != nil, do: {[i], fault}

      inner_at = length(top)

      inner_faults =
        for {{_node, fault}, j} <- Enum.with_index(inner),
            fault != nil,
            do: {[inner_at, j], fault}

      {Element.group(Enum.map(children, &elem(&1, 0))), Enum.sort(faults ++ inner_faults)}
    end
  end
end
