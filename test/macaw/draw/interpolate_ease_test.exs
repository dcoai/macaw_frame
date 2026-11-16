defmodule Macaw.Draw.InterpolateEaseTest do
  # Interpolators and easing (spec/07 §17, §18), and color's one home (§19).
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Macaw.Draw.{Ease, Interpolate}
  alias Macaw.Layers.Color

  doctest Interpolate
  doctest Ease

  # visualize's Visualize.Interpolate.rgb/2 for two color terms, the oracle the factories
  # are held to (visualize lib/visualize/interpolate.ex, after #1006).
  defp visualize_rgb(a, b, t) do
    {r0, g0, b0} = Color.to_rgb(a)
    {r1, g1, b1} = Color.to_rgb(b)
    c = fn x0, x1 -> (x0 + (x1 - x0) * t) |> Kernel.round() |> max(0) |> min(255) end
    Color.rgb(c.(r0, r1), c.(g0, g1), c.(b0, b1))
  end

  # visualize's hsl/2 and hsl_long/2 at a hue the blend lands on whole: its own HSL
  # arithmetic, which keeps a fractional hue that Macaw.Layers.Color.hsl/4 truncates.
  defp visualize_hsl(a, b, t, arc) do
    %{h: h0, s: s0, l: l0} = Color.to_hsl(a)
    %{h: h1, s: s1, l: l1} = Color.to_hsl(b)
    dh = h1 - h0

    dh =
      case arc do
        :short ->
          if dh > 180, do: dh - 360, else: if(dh < -180, do: dh + 360, else: dh)

        :long ->
          if dh > 0 and dh < 180,
            do: dh - 360,
            else: if(dh < 0 and dh > -180, do: dh + 360, else: dh)
      end

    h = h0 + dh * t
    h = if h < 0, do: h + 360, else: if(h >= 360, do: h - 360, else: h)
    {r, g, bl} = hsl_to_rgb(h / 360, (s0 + (s1 - s0) * t) / 100, (l0 + (l1 - l0) * t) / 100)
    Color.rgb(r, g, bl)
  end

  defp hsl_to_rgb(_h, s, l) when s == 0, do: {round(l * 255), round(l * 255), round(l * 255)}

  defp hsl_to_rgb(h, s, l) do
    q = if l < 0.5, do: l * (1 + s), else: l + s - l * s
    p = 2 * l - q

    {round(hue(p, q, h + 1 / 3) * 255), round(hue(p, q, h) * 255),
     round(hue(p, q, h - 1 / 3) * 255)}
  end

  defp hue(p, q, t) do
    t = if t < 0, do: t + 1, else: if(t > 1, do: t - 1, else: t)

    cond do
      t < 1 / 6 -> p + (q - p) * 6 * t
      t < 1 / 2 -> q
      t < 2 / 3 -> p + (q - p) * (2 / 3 - t) * 6
      true -> p
    end
  end

  defp channel, do: integer(0..255)

  defp color,
    do: map(tuple({channel(), channel(), channel()}), fn {r, g, b} -> Color.rgb(r, g, b) end)

  # shapes-interpolate-rule
  @tag verifies: [
         "spec/07-draw-shapes.md#shapes-interpolate-rule",
         "spec/07-draw-shapes.md#shapes-interpolate"
       ]
  test "each factory's function answers its formula at 0, 0.5, 1 and outside; rgb, hsl and hsl_long answer opaque 8-bit literals equal to visualize's for the same endpoints and t, written lower-case #rrggbb by to_css; hsl takes the short arc and hsl_long the long; string blends embedded numbers taking b's text; transform blends translate, scale and rotate and drops identities; basis hits its ends; zoom changes only w for coincident centers; a non-color endpoint, an empty discrete, unequal arrays and a short basis are faults",
    do: shapes_interpolate_rule()

  defp shapes_interpolate_rule do
    number = Interpolate.number!(10, 20)
    assert Enum.map([0, 0.5, 1, 2], number) == [10, 15.0, 20, 30]
    assert Enum.map([0, 0.26, 1.5], Interpolate.round!(0, 10)) == [0, 3, 15]

    assert Enum.map([0, 0.25, 0.99, 1, -1], Interpolate.discrete!([:a, :b, :c, :d])) == [
             :a,
             :b,
             :d,
             :d,
             :a
           ]

    assert Interpolate.array!([0, 0], [100, 200]).(0.5) == [50.0, 100.0]
    assert Interpolate.date!(~D[2024-01-01], ~D[2024-01-11]).(0.5) == ~D[2024-01-06]

    assert Interpolate.datetime!(~U[2024-01-01 00:00:00Z], ~U[2024-01-01 00:00:10Z]).(0.25) ==
             ~U[2024-01-01 00:00:02.500Z]

    check all(a <- color(), b <- color(), t <- float(min: -0.5, max: 1.5)) do
      blend = Interpolate.rgb!(a, b).(t)
      assert blend == visualize_rgb(a, b, t)
      assert Color.literal?(blend) and blend.opacity == 1.0
      assert Color.to_css(blend) =~ ~r/\A#[0-9a-f]{6}\z/
    end

    # Endpoints and t whose blended hue is whole, where visualize's fractional hue and
    # Macaw.Layers.Color.hsl/4's agree.
    named = [red: {255, 0, 0}, yellow: {255, 255, 0}, green: {0, 255, 0}, blue: {0, 0, 255}]

    for {_, a} <- named, {_, b} <- named, t <- [0, 0.25, 0.5, 0.75, 1], arc <- [:short, :long] do
      [a, b] = Enum.map([a, b], fn {r, g, bl} -> Color.rgb(r, g, bl) end)
      fun = if arc == :short, do: Interpolate.hsl!(a, b), else: Interpolate.hsl_long!(a, b)
      assert fun.(t) == visualize_hsl(a, b, t, arc), "#{arc} #{inspect({a, b, t})}"
    end

    red = Color.rgb(255, 0, 0)
    blue = Color.rgb(0, 0, 255)
    # Red (0°) to blue (240°): the short arc passes magenta (300°), the long one green (120°).
    assert Color.to_css(Interpolate.hsl!(red, blue).(0.5)) == "#ff00ff"
    assert Color.to_css(Interpolate.hsl_long!(red, blue).(0.5)) == "#00ff00"
    assert Color.to_css(Interpolate.rgb!(red, blue).(0.5)) == "#800080"

    assert Interpolate.string!("10px solid 3", "20px solid 7.5").(0.5) == "15px solid 5.25"
    assert Interpolate.string!("a", "x 4 y 8").(0.5) == "x 2 y 4"
    assert Interpolate.string!("1 2 3", "9").(1) == "9"

    transform =
      Interpolate.transform!(
        "translate(0, 0) rotate(0)",
        "translate(100, 50) rotate(90) scale(2)"
      )

    assert transform.(0.5) == "translate(50, 25) scale(2, 2) rotate(45)"
    assert transform.(0) == "scale(2, 2)"
    assert Interpolate.transform!("translate(4)", "translate(0, 0)").(1) == ""
    assert Interpolate.transform!("rotate(30, 5, 5)", "rotate(90, 5, 5)").(0.5) == ""

    basis = Interpolate.basis!([0, 10, 5, 20])
    assert {basis.(0), basis.(1), basis.(-3), basis.(9)} == {0.0, 20.0, 0.0, 20.0}

    [cx, cy, w] = Interpolate.zoom!([5, 5, 100], [5, 5, 25]).(0.5)
    assert {cx, cy} == {5, 5}
    assert_in_delta w, 50, 1.0e-9
    assert [x, y, _] = Interpolate.zoom!([0, 0, 100], [500, 300, 50]).(1)
    assert_in_delta x, 500, 1.0e-6
    assert_in_delta y, 300, 1.0e-6

    assert Interpolate.rgb(red, "#0000ff") == {:error, [{[1], {:type, :color}}]}
    assert Interpolate.hsl({:series, 1}, red) == {:error, [{[0], {:type, :color}}]}
    assert Interpolate.discrete([]) == {:error, [{[], {:type, :non_empty}}]}
    assert Interpolate.array([1, 2], [1]) == {:error, [{[], {:lengths, 2, 1}}]}
    assert Interpolate.basis([1]) == {:error, [{[], {:type, :values}}]}
    assert Interpolate.zoom([0, 0, 0], [1, 1, 1]) == {:error, [{[0, 2], {:not_positive, 0}}]}

    assert %Macaw.Draw.Error{reason: [{[], {:type, :non_empty}}]} =
             catch_error(Interpolate.discrete!([]))
  end

  @c1 1.70158
  @c2 @c1 * 1.525

  # The formulas of spec/07 §18's table, written independently of the module.
  defp formula(:linear, t), do: t
  defp formula(:quad_in, t), do: t * t
  defp formula(:quad_out, t), do: t * (2 - t)
  defp formula(:quad_in_out, t), do: if(t < 0.5, do: 2 * t * t, else: -1 + (4 - 2 * t) * t)
  defp formula(:cubic_in, t), do: t * t * t
  defp formula(:cubic_out, t), do: :math.pow(t - 1, 3) + 1

  defp formula(:cubic_in_out, t),
    do: if(t < 0.5, do: 4 * t * t * t, else: :math.pow(2 * t - 2, 3) / 2 + 1)

  defp formula(:sin_in, t), do: 1 - :math.cos(:math.pi() * t / 2)
  defp formula(:sin_out, t), do: :math.sin(:math.pi() * t / 2)
  defp formula(:sin_in_out, t), do: -(:math.cos(:math.pi() * t) - 1) / 2
  defp formula(:exp_in, t), do: :math.pow(2, 10 * (t - 1))
  defp formula(:exp_out, t), do: 1 - :math.pow(2, -10 * t)

  defp formula(:exp_in_out, t),
    do: if(t < 0.5, do: :math.pow(2, 20 * t - 10) / 2, else: (2 - :math.pow(2, -20 * t + 10)) / 2)

  defp formula(:circle_in, t), do: 1 - :math.sqrt(1 - t * t)
  defp formula(:circle_out, t), do: :math.sqrt(1 - (t - 1) * (t - 1))

  defp formula(:circle_in_out, t),
    do:
      if(t < 0.5,
        do: (1 - :math.sqrt(1 - 4 * t * t)) / 2,
        else: (:math.sqrt(1 - :math.pow(-2 * t + 2, 2)) + 1) / 2
      )

  defp formula(:elastic_in, t),
    do: -:math.pow(2, 10 * t - 10) * :math.sin((10 * t - 10.75) * (2 * :math.pi() / 3))

  defp formula(:elastic_out, t),
    do: :math.pow(2, -10 * t) * :math.sin((10 * t - 0.75) * (2 * :math.pi() / 3)) + 1

  defp formula(:elastic_in_out, t) do
    c5 = 2 * :math.pi() / 4.5

    if t < 0.5,
      do: -:math.pow(2, 20 * t - 10) * :math.sin((20 * t - 11.125) * c5) / 2,
      else: :math.pow(2, -20 * t + 10) * :math.sin((20 * t - 11.125) * c5) / 2 + 1
  end

  defp formula(:back_in, t), do: (@c1 + 1) * t * t * t - @c1 * t * t
  defp formula(:back_out, t), do: 1 + (@c1 + 1) * :math.pow(t - 1, 3) + @c1 * :math.pow(t - 1, 2)

  defp formula(:back_in_out, t),
    do:
      if(t < 0.5,
        do: :math.pow(2 * t, 2) * ((@c2 + 1) * 2 * t - @c2) / 2,
        else: (:math.pow(2 * t - 2, 2) * ((@c2 + 1) * (2 * t - 2) + @c2) + 2) / 2
      )

  defp formula(:bounce_in, t), do: 1 - formula(:bounce_out, 1 - t)

  defp formula(:bounce_out, t) do
    {n1, d1} = {7.5625, 2.75}

    cond do
      t < 1 / d1 -> n1 * t * t
      t < 2 / d1 -> n1 * :math.pow(t - 1.5 / d1, 2) + 0.75
      t < 2.5 / d1 -> n1 * :math.pow(t - 2.25 / d1, 2) + 0.9375
      true -> n1 * :math.pow(t - 2.625 / d1, 2) + 0.984375
    end
  end

  defp formula(:bounce_in_out, t),
    do:
      if(t < 0.5,
        do: (1 - formula(:bounce_out, 1 - 2 * t)) / 2,
        else: (1 + formula(:bounce_out, 2 * t - 1)) / 2
      )

  # shapes-ease-rule
  @tag verifies: ["spec/07-draw-shapes.md#shapes-ease-rule", "spec/07-draw-shapes.md#shapes-ease"]
  test "each easing matches its formula at generated t; the exact clauses fire for integer 0 and 1 only; poly and back take their parameters; names lists 25 in order; by_name reads an atom or a string and refuses an unknown name as a value; frames samples evenly and is [1.0] for one",
    do: shapes_ease_rule()

  defp shapes_ease_rule do
    assert length(Ease.names()) == 25

    check all(t <- float(min: 0.0, max: 1.0), name <- member_of(Ease.names())) do
      assert_in_delta apply(Ease, name, [t]), formula(name, t), 1.0e-9
      assert {:ok, fun} = Ease.by_name(Atom.to_string(name))
      assert fun.(t) == apply(Ease, name, [t])
    end

    assert {Ease.exp_in(0), Ease.exp_in(0.0)} == {0.0, :math.pow(2, -10)}
    assert {Ease.exp_out(1), Ease.exp_out(1.0)} == {1.0, 1 - :math.pow(2, -10)}

    for name <- [:elastic_in, :elastic_out, :elastic_in_out, :exp_in_out] do
      assert {apply(Ease, name, [0]), apply(Ease, name, [1])} == {0.0, 1.0}
    end

    assert Ease.poly_in(0.5, 2) == Ease.quad_in(0.5)
    assert Ease.poly_in(0.5) == 0.125
    assert Ease.poly_out(0.5, 4) == 1 - :math.pow(0.5, 4)
    assert Ease.poly_in_out(0.25) == 4 * :math.pow(0.25, 3)
    assert_in_delta Ease.back_in(0.5, 2), 3 * 0.125 - 2 * 0.25, 1.0e-12
    assert_in_delta Ease.back_out(0.5, @c1), Ease.back_out(0.5), 1.0e-12

    assert Ease.by_name(:wobble) == {:error, [{[], {:unknown, :ease, "wobble"}}]}
    assert Ease.by_name("wobble") == {:error, [{[], {:unknown, :ease, "wobble"}}]}
    assert Ease.frames(:linear, 5) == [0.0, 0.25, 0.5, 0.75, 1.0]
    assert Ease.frames(&Ease.quad_in/1, 3) == [0.0, 0.25, 1.0]
    assert Ease.frames("cubic_in", 1) == [1.0]
    assert Ease.frames(:linear, 0) == [1.0]
    assert Ease.frames(:nope, 4) == {:error, [{[], {:unknown, :ease, "nope"}}]}

    # Outside [0, 1]: a value where the curve is defined, a fault where it is not.
    assert Ease.quad_in(2) == 4.0
    assert Ease.circle_in(2) == {:error, [{[], {:domain, 2}}]}
    assert Ease.exp_in(1.0e6) == {:error, [{[], {:domain, 1.0e6}}]}
    assert Ease.quad_in("t") == {:error, [{[], {:type, :number}}]}
  end

  # shapes-color-one-home
  @tag verifies: [
         "spec/07-draw-shapes.md#shapes-color-one-home",
         "spec/07-draw-shapes.md#shapes-color"
       ]
  test "no Macaw.Draw module defines a color struct, parser, conversion or transform; every color Macaw.Draw answers is a Macaw.Layers.Color literal or a typed color of macaw_layers",
    do: shapes_color_one_home()

  @color_functions ~w(parse to_css to_hex to_rgb to_hsl to_lab to_hcl to_oklab to_oklch brighter
                      darker desaturate grayscale with_opacity luminance lighten darken)a

  defp shapes_color_one_home do
    {:ok, modules} = :application.get_key(:macaw_frame, :modules)
    draw = Enum.filter(modules, &String.starts_with?(inspect(&1), "Macaw.Draw"))

    for module <- draw do
      refute function_exported?(module, :__struct__, 0) and
               Map.has_key?(module.__struct__(), :r) and Map.has_key?(module.__struct__(), :g),
             "#{inspect(module)} defines a color struct"

      exported = for {f, _a} <- module.__info__(:functions), f in @color_functions, do: f
      assert exported == [], "#{inspect(module)} defines #{inspect(exported)}"
    end

    # No source under lib/macaw/draw converts or parses a color of its own.
    for file <- Path.wildcard("lib/macaw/draw/**/*.ex") do
      source = File.read!(file)

      refute source =~
               ~r/defp? (rgb_to_hsl|hsl_to_rgb|hue_to_rgb|parse_color|named_color|parse_hex)\b/,
             file
    end

    red = Color.rgb(255, 0, 0)
    blue = Color.rgb(0, 0, 255)

    for fun <- [&Interpolate.rgb!/2, &Interpolate.hsl!/2, &Interpolate.hsl_long!/2],
        t <- [0, 0.3, 1],
        do: assert(Color.literal?(fun.(red, blue).(t)))

    [group] = Macaw.Draw.Shape.XBand.generate(Macaw.Draw.Shape.XBand.new(), [{0, 1}])
    assert Color.literal?(hd(group.children).style.fill)

    scale = Macaw.Draw.Scale.new!(:sequential, interpolator: :viridis, domain: [0, 1])
    assert Color.literal?(Macaw.Draw.Scale.apply(scale, 0.5))
  end
end
